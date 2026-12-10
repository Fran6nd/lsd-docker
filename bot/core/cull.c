/* cull.c -- Removing what a destroy left floating. See cull.h.
 * Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
 *
 * A port of lsd/src/libpvx2/src/cull.c. The shape of the original is kept
 * (same arrays, same order of visits, same early exits) so that a reader
 * can hold the two side by side; only the compiler builtins are replaced.
 */
#include "cull.h"

#include <string.h>

/* the widest mass bc_cull_holding walks, in columns: a hall of 90 by 90 */
enum { HOLDING_COLUMNS = 8192 };

#define Z_GROUND_BIT ((uint64_t)1 << (BC_MAP_Z - 2))
#define Z_BOTTOM_BITS ((uint64_t)3 << (BC_MAP_Z - 2))

static int clz64(uint64_t v)
{
	int n = 0;
	if (v == 0)
		return 64;
	if (!(v >> 32)) { n += 32; v <<= 32; }
	if (!(v >> 48)) { n += 16; v <<= 16; }
	if (!(v >> 56)) { n += 8; v <<= 8; }
	if (!(v >> 60)) { n += 4; v <<= 4; }
	if (!(v >> 62)) { n += 2; v <<= 2; }
	if (!(v >> 63)) { n += 1; }
	return n;
}

static int popcount64(uint64_t v)
{
	int n = 0;

	for (; v; v &= v - 1)
		n++;
	return n;
}

static uint64_t low_bits(int len)
{
	return len >= 64 ? ~(uint64_t)0 : (((uint64_t)1 << len) - 1);
}

/* The run of solid voxels that contains z (which must be solid). */
static uint64_t isolate_col(uint64_t col, int z)
{
	int bits_le_z = clz64(~(col << ((BC_MAP_Z - 1) - z)));
	int bits_ge_z = bc_ctz64(~(col >> z));
	int bits_lt_z = bits_le_z - 1;
	int top = z - bits_lt_z;
	int len = bits_lt_z + bits_ge_z;

	return low_bits(len) << top;
}

/* Every run of `test` that has a voxel in `adjacent`. */
static uint64_t isolate_neighbors(uint64_t adjacent, uint64_t test)
{
	uint64_t checked = 0;

	for (;;) {
		int next = bc_ctz64(adjacent);

		if (next == BC_MAP_Z)
			break;
		checked |= isolate_col(test, next);
		adjacent &= ~checked;
	}
	return checked;
}

void bc_cull_init(bc_cull *c)
{
	memset(c, 0, sizeof *c);
}

void bc_cull_end(bc_cull *c)
{
	int32_t p = c->grnd_ptr;

	while (p-- > 0)
		c->grounded[c->grounded_xy[p]] = 0;
	c->grnd_ptr = 0;
}

static int unwind_floating(bc_map *m, bc_cull *c, int32_t trvr_ptr, bc_map_change *chg)
{
	int removed = 0;

	while (trvr_ptr-- > 0) {
		int32_t xy = c->traversed_xy[trvr_ptr];
		uint64_t gone = m->col[xy] & c->traversed[xy];
		uint64_t g;

		for (g = gone; g; g &= g - 1) {
			removed++;
			if (chg)
				bc_map_change_add(chg, xy % BC_MAP_X, xy / BC_MAP_X, bc_ctz64(g),
				                  BC_CELL_COLLAPSED);
		}
		m->col[xy] &= ~c->traversed[xy];
		c->traversed[xy] = 0;
	}
	if (removed)
		m->rev++;
	return removed;
}

static void unwind_grounded(bc_cull *c, int32_t base, int32_t trvr_ptr)
{
	while (trvr_ptr-- > base) {
		int32_t xy = c->traversed_xy[trvr_ptr];

		c->visiting[xy / 8] = 0;
		c->grounded[xy] |= c->traversed[xy];
		c->traversed[xy] = 0;
	}
}

/* Look at the column next door from a column whose traversed runs are
 * `col`. 1: the mass is grounded, stop everything. */
static int visitf(bc_cull *c, const bc_map *m, uint64_t col, int32_t xy,
                  int32_t *tovi_ptr, int32_t *trvr_ptr, int32_t *grnd_ptr)
{
	uint64_t travr = c->traversed[xy];
	uint64_t grnd = c->grounded[xy];
	uint64_t solid = m->col[xy];
	uint64_t untravr = solid & ~travr;
	uint64_t untravr_adjacent = untravr & col;
	uint64_t new_travr;

	if (!untravr_adjacent)
		return 0;
	if (col & grnd)
		return 1;

	new_travr = travr | isolate_neighbors(untravr_adjacent, solid);
	c->traversed[xy] = new_travr;

	if (travr == 0) {
		c->traversed_xy[(*trvr_ptr)++] = xy;
		if (grnd == 0)
			c->grounded_xy[(*grnd_ptr)++] = xy;
	}

	if (new_travr & Z_GROUND_BIT)
		return 1;

	if (c->visiting[xy / 8] & (1 << (xy & 7)))
		return 0;

	c->visiting[xy / 8] |= (uint8_t)(1 << (xy & 7));
	c->to_visit_xy[(*tovi_ptr)++] = xy;
	return 0;
}

/* The flood from a solid voxel (in the map), its runs noted in
 * traversed[] at traversed_xy[*trvr_ptr] on. 1: it reached the ground (what
 * it walked is unwound into grounded[], *trvr_ptr back where it was); 0:
 * the mass floats, and is left in traversed[] (*trvr_ptr past it). */
static int flood(const bc_map *m, bc_cull *c, int x, int y, int z, int32_t *trvr_ptr)
{
	int32_t base = *trvr_ptr;
	int32_t grnd_ptr = c->grnd_ptr;
	int32_t tovi_ptr = 0;
	int32_t xy = y * BC_MAP_X + x;
	uint64_t col = isolate_col(m->col[xy], z);

	c->traversed[xy] = col;
	c->traversed_xy[(*trvr_ptr)++] = xy;
	if (c->grounded[xy] == 0)
		c->grounded_xy[grnd_ptr++] = xy;
	if (col & Z_BOTTOM_BITS)
		goto grounded;

	for (;;) {
		if (xy % BC_MAP_X > 0 &&
		    visitf(c, m, col, xy - 1, &tovi_ptr, trvr_ptr, &grnd_ptr))
			goto grounded;
		if (xy % BC_MAP_X < BC_MAP_X - 1 &&
		    visitf(c, m, col, xy + 1, &tovi_ptr, trvr_ptr, &grnd_ptr))
			goto grounded;
		if (xy >= BC_MAP_X &&
		    visitf(c, m, col, xy - BC_MAP_X, &tovi_ptr, trvr_ptr, &grnd_ptr))
			goto grounded;
		if (xy < BC_MAP_XY - BC_MAP_X &&
		    visitf(c, m, col, xy + BC_MAP_X, &tovi_ptr, trvr_ptr, &grnd_ptr))
			goto grounded;

		if (tovi_ptr == 0)
			break;

		xy = c->to_visit_xy[--tovi_ptr];
		col = c->traversed[xy];
		c->visiting[xy / 8] &= (uint8_t)~(1 << (xy & 7));
	}
	return 0;

grounded:
	c->grnd_ptr = grnd_ptr;
	unwind_grounded(c, base, *trvr_ptr);
	*trvr_ptr = base;
	return 1;
}

int bc_cull_voxel(bc_map *m, bc_cull *c, int x, int y, int z, bc_map_change *chg)
{
	int32_t trvr_ptr = 0;

	if (!bc_map_in(x, y, z) || !(m->col[y * BC_MAP_X + x] & ((uint64_t)1 << z)))
		return 0;
	if (flood(m, c, x, y, z, &trvr_ptr))
		return 0;
	return unwind_floating(m, c, trvr_ptr, chg);
}

int bc_cull_would_drop(bc_map *m, bc_cull *c, int x, int y, int z, int also_x, int also_y, int also_z)
{
	return bc_cull_would_drop_on(m, c, x, y, z, also_x, also_y, also_z, NULL, 0, NULL);
}

int bc_cull_would_drop_on(bc_map *m, bc_cull *c, int x, int y, int z, int also_x, int also_y, int also_z,
                          int (*on)[3], int n_on, int *on_dropped)
{
	int cut[2][3];

	if (on_dropped)
		*on_dropped = 0;
	/* (the first voxel is the cut: not one, nothing) */
	if (!bc_map_in(x, y, z) || z >= BC_MAP_GROUND_Z || !(m->col[y * BC_MAP_X + x] & ((uint64_t)1 << z)))
		return 0;
	cut[0][0] = x; cut[0][1] = y; cut[0][2] = z;
	cut[1][0] = also_x; cut[1][1] = also_y; cut[1][2] = also_z;
	return bc_cull_would_drop_set(m, c, (const int (*)[3])cut, 2, on, n_on, on_dropped);
}

int bc_cull_would_drop_set(bc_map *m, bc_cull *c, const int (*set)[3], int n_set, int (*on)[3], int n_on, int *on_dropped)
{
	static const int8_t d[6][3] = { {1,0,0}, {-1,0,0}, {0,1,0}, {0,-1,0}, {0,0,1}, {0,0,-1} };
	/* (one map, one mind at a time: the scratch is the caller's cull's) */
	static int cut[BC_CULL_SET_MAX][3], at[6 * BC_CULL_SET_MAX][3];
	static uint8_t was[BC_FLOORS_SET_MAX];
	int n_cut = 0, n_at = 0, k, i, q, dropped = 0, over = 0;

	if (on_dropped)
		*on_dropped = 0;
	/* which floors are there before */
	for (q = 0; q < n_on && q < BC_FLOORS_SET_MAX; q++)
		was[q] = bc_map_in(on[q][0], on[q][1], on[q][2]) &&
		         ((m->col[on[q][1] * BC_MAP_X + on[q][0]] >> on[q][2]) & 1);
	/* the cut: its solid voxels (not the map's ground) taken out of the
	 * map, put back at the end */
	for (k = 0; k < n_set; k++) {
		if (!bc_map_in(set[k][0], set[k][1], set[k][2]) || set[k][2] >= BC_MAP_GROUND_Z ||
		    !(m->col[set[k][1] * BC_MAP_X + set[k][0]] & ((uint64_t)1 << set[k][2])))
			continue;
		if (n_cut == BC_CULL_SET_MAX) {
			over = 1;
			break;
		}
		m->col[set[k][1] * BC_MAP_X + set[k][0]] &= ~((uint64_t)1 << set[k][2]);
		cut[n_cut][0] = set[k][0]; cut[n_cut][1] = set[k][1]; cut[n_cut][2] = set[k][2];
		n_cut++;
	}
	/* a body's floor taken by the cut itself: there before, not now */
	for (q = 0; q < n_on && q < BC_FLOORS_SET_MAX && on_dropped; q++)
		if (was[q] && !((m->col[on[q][1] * BC_MAP_X + on[q][0]] >> on[q][2]) & 1))
			*on_dropped = 1;
	if (over && on_dropped)
		*on_dropped = 1;
	/* what stands beside it */
	for (k = 0; k < n_cut; k++)
		for (i = 0; i < 6; i++) {
			int nx = cut[k][0] + d[i][0], ny = cut[k][1] + d[i][1], nz = cut[k][2] + d[i][2];

			if (!bc_map_in(nx, ny, nz) || !(m->col[ny * BC_MAP_X + nx] & ((uint64_t)1 << nz)))
				continue;
			at[n_at][0] = nx; at[n_at][1] = ny; at[n_at][2] = nz;
			n_at++;
		}
	/* each neighbour's mass, as the server floods it, one at a time: what
	 * floats is counted, the neighbours in the same mass are done with it,
	 * and the scratch is clean for the next. Only the cut was ever out of
	 * the map (masses taken out and put back by their columns lost a run
	 * where two of them share one: the engine's map then had holes) */
	for (k = 0; k < n_at; k++) {
		int32_t trvr_ptr = 0;

		if (at[k][2] < 0 || flood(m, c, at[k][0], at[k][1], at[k][2], &trvr_ptr))
			continue;
		for (i = k + 1; i < n_at; i++)
			if (at[i][2] >= 0 && (c->traversed[at[i][1] * BC_MAP_X + at[i][0]] >> at[i][2]) & 1)
				at[i][2] = -1;
		for (q = 0; q < n_on && on_dropped; q++)
			if (bc_map_in(on[q][0], on[q][1], on[q][2]) && (c->traversed[on[q][1] * BC_MAP_X + on[q][0]] >> on[q][2]) & 1)
				*on_dropped = 1;
		while (trvr_ptr-- > 0) {
			int32_t xy = c->traversed_xy[trvr_ptr];

			dropped += popcount64(c->traversed[xy]);
			c->traversed[xy] = 0;
		}
	}
	for (k = 0; k < n_cut; k++)
		m->col[cut[k][1] * BC_MAP_X + cut[k][0]] |= (uint64_t)1 << cut[k][2];
	bc_cull_end(c);
	return dropped;
}

/* a column of the mass: its runs over the level that touch `adjacent`, and
 * the voxel at the level under them, if it is solid. 0: one too many */
static int holding_column(const bc_map *m, bc_cull *c, int32_t xy, uint64_t adjacent, int z, int32_t *tovi_ptr,
                          int32_t *trvr_ptr, int (*out)[3], int most, int *n)
{
	uint64_t over = m->col[xy] & low_bits(z), was = c->traversed[xy], now;

	adjacent &= over & ~was;
	if (!adjacent)
		return 1;
	now = was | isolate_neighbors(adjacent, over);
	if (was == 0) {
		if (*trvr_ptr == HOLDING_COLUMNS)
			return 0;
		c->traversed_xy[(*trvr_ptr)++] = xy;
	}
	c->traversed[xy] = now;
	if (((now & ~was) >> (z - 1)) & (m->col[xy] >> z) & 1) {
		if (*n == most)
			return 0;
		out[*n][0] = xy % BC_MAP_X; out[*n][1] = xy / BC_MAP_X; out[*n][2] = z;
		(*n)++;
	}
	if (!(c->visiting[xy / 8] & (1 << (xy & 7)))) {
		c->visiting[xy / 8] |= (uint8_t)(1 << (xy & 7));
		c->to_visit_xy[(*tovi_ptr)++] = xy;
	}
	return 1;
}

int bc_cull_holding(const bc_map *m, bc_cull *c, int (*on)[3], int n_on, int z, int (*out)[3], int most)
{
	int32_t tovi_ptr = 0, trvr_ptr = 0;
	int n = 0, i, whole = 1;

	if (z < 1 || z >= BC_MAP_GROUND_Z)
		return 0;
	for (i = 0; i < n_on && whole; i++)
		if (bc_map_in(on[i][0], on[i][1], on[i][2]) && on[i][2] < z)
			whole = holding_column(m, c, on[i][1] * BC_MAP_X + on[i][0], (uint64_t)1 << on[i][2], z, &tovi_ptr, &trvr_ptr, out, most, &n);
	while (whole && tovi_ptr > 0) {
		int32_t xy = c->to_visit_xy[--tovi_ptr];
		uint64_t col = c->traversed[xy];

		c->visiting[xy / 8] &= (uint8_t)~(1 << (xy & 7));
		whole = (xy % BC_MAP_X == 0 || holding_column(m, c, xy - 1, col, z, &tovi_ptr, &trvr_ptr, out, most, &n)) &&
		        (xy % BC_MAP_X == BC_MAP_X - 1 || holding_column(m, c, xy + 1, col, z, &tovi_ptr, &trvr_ptr, out, most, &n)) &&
		        (xy < BC_MAP_X || holding_column(m, c, xy - BC_MAP_X, col, z, &tovi_ptr, &trvr_ptr, out, most, &n)) &&
		        (xy >= BC_MAP_XY - BC_MAP_X || holding_column(m, c, xy + BC_MAP_X, col, z, &tovi_ptr, &trvr_ptr, out, most, &n));
	}
	while (trvr_ptr-- > 0) {
		c->visiting[c->traversed_xy[trvr_ptr] / 8] = 0;
		c->traversed[c->traversed_xy[trvr_ptr]] = 0;
	}
	return whole ? n : 0;
}
