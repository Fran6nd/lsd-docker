/* babel_world.h -- babel as babel_plus lays it, on the simulated server
 * (brain_sim.h), for the tests that play it whole (perf_test,
 * babel_up_test, babel_game_test).
 *
 * A generated terrain of hills (no map is in the repository); babel's
 * platform at z 1 over columns 206..305 x 240..271; and WHAT THE REAL MODE
 * TELLS THE BOTS AND REFUSES, rewritten here from catalog/gamemodes/babel/
 * babel_plus.lua, catalog/libs/stairs/lib_stairs.lua and upstream's
 * babel.lua and babel_protect.lua:
 *   - the settings: routes that dig, the zones; each team's stairs as
 *     blueprints, step k at (205 - k, row, 2 + k) for team 1 and
 *     (306 + k, ...) for team 2, each step (said a floor) and its riser,
 *     bottom first: the
 *     FIRST on row 255, the SECOND (a team of six bots or more) on 253.
 *     Straight (babel_stairs=straight): what WIDENS the first on 256.
 *     Corridor (bw_lay_kind): with each step its walls on the rows either
 *     side, from its level to three over it, and nothing to widen; the
 *     second on 251, a row apart from the first's walls. The row BETWEEN
 *     the two (254; a corridor's, 253) is a straight band told with what
 *     widens the first (bw_lay_between). And once a second
 *     (bw_tell) the places and the facts as the stairs stand;
 *   - the refusals (bw_may_edit): nobody breaks the platform, a grenade by
 *     it does nothing, nobody digs in his own tower area or builds in the
 *     other's.
 *
 * THIS IS HELD TO THE LUA, both ways: babel_parity_test writes down what
 * this file says, state by state (tests/babel_world.fixture, which must be
 * up to date: `make fixture`), and tests/babel_world_test.lua runs the real
 * scripts on the same ground and stairs and compares every key and every
 * refusal. The sim was wrong four times before (a tree not loaded, long
 * settings dropped, the second stair missing, the platform blown up): a
 * change of either side fails one of the two tests.
 *
 * Not the mode's: `tree=babel` (the server's own setting), and a first
 * stair built before the game starts (bw_lay, `built`).
 * One intel, on the platform's middle, carried home to the carrier's own
 * tent (s->one_intel). */
#ifndef BABEL_WORLD_H
#define BABEL_WORLD_H
#include "brain_sim.h"
#include <stdarg.h>

enum { BW_G = 56, BW_ROW = 255, BW_WIDE = 256, BW_ROW2 = 253, BW_ROW2_CORRIDOR = 251, BW_STEPS = 60, BW_WANTED_SECS = 60,
       BW_CELLS = 10 * BW_STEPS };

/* a team's stairs as laid: [team - 1][0: the first, 1: the second] */
typedef struct {
	int corridor;                       /* the kind laid (babel_stairs): 0 straight, 1 corridor */
	int n[2][2];                        /* steps: k = 0 the top .. n - 1 the lowest */
	int16_t cell[2][3][BW_CELLS][4];    /* the blueprints, in lib_stairs' order, x y z and 1 for a step (a floor); [2]: what widens the first */
	int ncell[2][3];
	int foot[2][2][3];                  /* where a body climbs on from: x, y, the ground's z */
	uint8_t seen[2][2][BW_STEPS];       /* steps seen built */
	double cut_at[2];                   /* when one of the team's was last cut (-1e9: never) */
} bw_stairs;

static inline void bw_say(bs_sim *s, const char *fmt, ...)
{
	char t[16384];
	va_list ap;

	va_start(ap, fmt);
	vsnprintf(t, sizeof t, fmt, ap);
	va_end(ap);
	bs_set(s, BL_NO_PLAYER, t);
}

/* HILLS FROM A SEED: two waves and a short one, from 20 to BW_G - 1 (z
 * down), their heights, lengths and phases drawn from the seed -- the
 * same on both sides, mirrored about the platform's middle as the stairs,
 * the spawns and the zones are (x and 511 - x): neither team has the
 * better ground (until 2026-12-09 team 1's stair was 38 steps and team 2's
 * 33, and team 2 had the only whole stair in 16 games of 21 that had one;
 * and every game was played on that one ground). Seed 0 is the fixed
 * ground the tests use (bw_hills). */
static inline void bw_hills_seed(bs_sim *s, uint32_t seed)
{
	double a = 9.0, wx = 23.0, wy = 31.0, b = 4.0, w = 11.0, px = 0.0, py = 0.0, pw = 0.0;
	int x, y;

	if (seed) {
		bc_rng r;

		bc_rng_seed(&r, seed, 0x68696c6c);       /* "hill" */
		a = bc_rng_range(&r, 6.0f, 12.0f);
		wx = bc_rng_range(&r, 16.0f, 32.0f);
		wy = bc_rng_range(&r, 22.0f, 44.0f);
		b = bc_rng_range(&r, 2.0f, 6.0f);
		w = bc_rng_range(&r, 8.0f, 15.0f);
		px = bc_rng_range(&r, 0.0f, 6.2832f);
		py = bc_rng_range(&r, 0.0f, 6.2832f);
		pw = bc_rng_range(&r, 0.0f, 6.2832f);
	}
	for (y = 150; y < 362; y++)
		for (x = 100; x < 412; x++) {
			int mx = x < 256 ? x : 511 - x;
			double h = 40.0 + a * sin(mx / wx + px) * cos(y / wy + py) + b * sin((mx + y) / w + pw);
			int top = (int)h;

			if (top < BW_G - 1) bs_box(s, x, y, top, x, y, BW_G - 1, 1);
		}
}

/* the fixed ground: what the tests that need one ground use */
static inline void bw_hills(bs_sim *s)
{
	bw_hills_seed(s, 0);
}

static inline int bw_step_x(int team, int k) { return team == 1 ? 205 - k : 306 + k; }
static inline int bw_row(const bw_stairs *st, int which)
{
	return which == 0 ? BW_ROW : which == 1 ? (st->corridor ? BW_ROW2_CORRIDOR : BW_ROW2) : BW_WIDE;
}
static inline int bw_solid(const bs_sim *s, int x, int y, int z) { return z >= 0 && bc_map_solid(s->truth, x, y, z); }

/* the top of the ground in a column: of the solid run that goes down to the
 * bottom of the map (babel_plus, ground_at) */
static inline int bw_ground(const bs_sim *s, int x, int y)
{
	int z = 62;

	while (z > 0 && bc_map_solid(s->truth, x, y, z - 1)) z--;
	return bc_map_solid(s->truth, x, y, 62) ? z : 63;
}

/* how many of a stair's steps stand */
static inline int bw_built(const bs_sim *s, int team, int which, const bw_stairs *st)
{
	int k, n = 0;

	for (k = 0; k < st->n[team - 1][which]; k++) n += bw_solid(s, bw_step_x(team, k), bw_row(st, which), 2 + k);
	return n;
}

/* its top as it stands: the highest step with every one under it there
 * (-1: not even the lowest) */
static inline int bw_top(const bs_sim *s, int team, int which, const bw_stairs *st)
{
	int n = st->n[team - 1][which], k = n - 1;

	while (k >= 0 && bw_solid(s, bw_step_x(team, k), bw_row(st, which), 2 + k)) k--;
	return k + 1 < n ? k + 1 : -1;
}

static inline int bw_whole(const bs_sim *s, int team, int which, const bw_stairs *st)
{
	return bw_built(s, team, which, st) == st->n[team - 1][which];
}

/* the team's best stair, the further up, its first on a tie (team_state) */
static inline int bw_best(const bs_sim *s, int team, const bw_stairs *st)
{
	const int *n = st->n[team - 1];

	return bw_built(s, team, 1, st) * n[0] > bw_built(s, team, 0, st) * n[1];
}

/* a voxel of one of a team's blueprints (w: 0 its first, 1 its second, 2
 * what widens the first) */
static inline int bw_cell(const bw_stairs *st, int team, int w, int x, int y, int z)
{
	int i;

	for (i = 0; i < st->ncell[team - 1][w]; i++) {
		const int16_t *c = st->cell[team - 1][w][i];

		if (c[0] == x && c[1] == y && c[2] == z) return 1;
	}
	return 0;
}

static inline void bw_put(bw_stairs *st, int team, int w, int x, int y, int z, int floor)
{
	int16_t *c = st->cell[team - 1][w][st->ncell[team - 1][w]++];

	c[0] = (int16_t)x; c[1] = (int16_t)y; c[2] = (int16_t)z; c[3] = (int16_t)floor;
}

/* a voxel no stair may take (babel_plus, stair_spec's refuse): off the
 * rows a stair may take, on the platform, or in its own layer one round
 * it but at its corners */
static inline int bw_refused(int x, int y, int z)
{
	return y < 241 || y > 270 || (x >= 206 && x <= 305 && y >= 240 && y <= 271) ||
	       (z == 1 && x >= 205 && x <= 306 && y >= 239 && y <= 272 && !((x == 205 || x == 306) && (y == 239 || y == 272)));
}

/* a corridor's wall voxel (lib_stairs, LAY.corridor) goes on what is put
 * before it, or the ground */
static inline int bw_rests(const bs_sim *s, const bw_stairs *st, int team, int w, int x, int y, int z)
{
	return z + 1 >= bw_ground(s, x, y) || bw_cell(st, team, w, x + 1, y, z) || bw_cell(st, team, w, x - 1, y, z) ||
	       bw_cell(st, team, w, x, y + 1, z) || bw_cell(st, team, w, x, y - 1, z) || bw_cell(st, team, w, x, y, z + 1) ||
	       bw_cell(st, team, w, x, y, z - 1);
}

/* a stair laid: its steps down to the first that rests on the ground; its
 * blueprint, bottom first -- each step's riser and floor (lib_stairs, band:
 * those under the ground left out), and a corridor's walls beside it, each
 * from the step's level up, those in the ground, refused or resting on
 * nothing left out; a straight first's widening, the same band on BW_WIDE --;
 * and its foot (lib_stairs: LAY.straight, LAY.corridor, foot_of) */
static inline void bw_lay_one(const bs_sim *s, int team, int which, bw_stairs *st)
{
	static const int D[5][2] = { { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } };
	int t = team - 1, row = bw_row(st, which), k, i, bx, bz, side, z;

	for (k = 0; k < BW_STEPS; k++)
		if (2 + k >= bw_ground(s, bw_step_x(team, k), row) - 1) { k++; break; }
	st->n[t][which] = k;
	for (k = st->n[t][which] - 1; k >= 0; k--) {
		int x = bw_step_x(team, k), g = bw_ground(s, x, row), gw = bw_ground(s, x, BW_WIDE);

		if (3 + k < g) bw_put(st, team, which, x, row, 3 + k, 0);
		if (2 + k < g) bw_put(st, team, which, x, row, 2 + k, 1);
		if (which == 0 && !st->corridor) {
			if (3 + k < gw) bw_put(st, team, 2, x, BW_WIDE, 3 + k, 0);
			if (2 + k < gw) bw_put(st, team, 2, x, BW_WIDE, 2 + k, 0);
		}
		for (side = -1; st->corridor && side <= 1; side += 2)
			for (z = 2 + k; z >= k - 1; z--)
				if (z >= 0 && z < bw_ground(s, x, row + side) && !bw_refused(x, row + side, z) &&
				    bw_rests(s, st, team, which, x, row + side, z))
					bw_put(st, team, which, x, row + side, z, 0);
	}
	k = st->n[t][which];
	bx = bw_step_x(team, k - 1); bz = 1 + k;
	for (i = 0; i < 5; i++) {
		int x = i == 0 ? bw_step_x(team, k) : bx + D[i][0], y = row + D[i][1], g = bw_ground(s, x, y), clear = g - bz <= 1;

		if (y < 241 || y > 270 || (x >= 206 && x <= 305)) continue;
		for (z = g - 3; z < g; z++) clear &= !bw_cell(st, team, which, x, y, z) && !(which == 0 && bw_cell(st, team, 2, x, y, z));
		if (!clear) continue;
		st->foot[t][which][0] = x; st->foot[t][which][1] = y; st->foot[t][which][2] = g;
		break;
	}
}

/* THE ROWS BETWEEN a team's two stairs (babel_plus, between): a straight
 * stair's band on each row between the nearest rows of the two -- the
 * whatever is laid on them (rows_of) --, its steps said floors, put after
 * what widens the first */
static inline void bw_lay_between(const bs_sim *s, int team, bw_stairs *st)
{
	int lo = bw_row(st, 1) + (st->corridor ? 1 : 0), hi = bw_row(st, 0) - (st->corridor ? 1 : 0), row, k, n;

	for (row = lo + 1; row < hi; row++) {
		for (n = 0; n < BW_STEPS; n++)
			if (2 + n >= bw_ground(s, bw_step_x(team, n), row) - 1) { n++; break; }
		for (k = n - 1; k >= 0; k--) {
			int x = bw_step_x(team, k), g = bw_ground(s, x, row);

			if (3 + k < g) bw_put(st, team, 2, x, row, 3 + k, 0);
			if (2 + k < g) bw_put(st, team, 2, x, row, 2 + k, 1);
		}
	}
}

/* what babel refuses: of an action where it is made, and of each voxel a
 * spade or a grenade takes, asked as a BL_B_DESTROY (babel.lua and
 * babel_protect.lua, legal_pos; babel_plus.lua, may_edit_block) */
static inline int bw_may_edit(bs_sim *s, int by, int x, int y, int z, int action)
{
	static const int area[2][2] = { { 128, 225 }, { 286, 383 } };
	int team = by >= 0 && by < BL_MAX_PLAYERS && s->p[by].used ? s->p[by].team : 0, t;
	int on = x >= 206 && x <= 305 && y >= 240 && y <= 271;
	int by_it = x >= 205 && x <= 306 && y >= 239 && y <= 272;
	int corner = (x == 205 || x == 306) && (y == 239 || y == 272), r = action == BL_B_GRENADE;

	if (action == BL_B_GRENADE && by_it && z <= 2) return 0;
	if (action == BL_B_SPADE && on && z <= 2) return 0;
	if (action == BL_B_BUILD && ((z == 1 && by_it && !corner) || (on && z <= 2))) return 0;
	if (action == BL_B_DESTROY && on && z == 1) return 0;
	for (t = 1; t <= 2; t++)
		if ((action == BL_B_BUILD ? team != t : team == t || (!team && !r)) && x >= area[t - 1][0] - r && x <= area[t - 1][1] + r &&
		    y >= 240 - r && y <= 271 + r)
			return 0;
	return 1;
}

/* the platform's voxels that stand: BW_PLATFORM, always */
enum { BW_PLATFORM = 100 * 32 };
static inline int bw_platform(const bs_sim *s)
{
	int x, y, n = 0;

	for (y = 240; y <= 271; y++)
		for (x = 206; x <= 305; x++) n += bc_map_solid(s->truth, x, y, 1);
	return n;
}

/* the world, before bs_start: the platform, the stairs laid out on the
 * ground as it is -- straight, or corridors -- and each first stair built,
 * or not */
static inline void bw_lay_kind(bs_sim *s, int built, int corridor, bw_stairs *st)
{
	int t, k, w;

	s->have_tents = 1;
	s->tent[0].x = 150.5f; s->tent[0].y = 256.5f;
	s->tent[0].z = (float)bc_map_floor_at_or_below(s->truth, 150, 256, 0) - 2.25f;
	s->tent[1].x = 361.5f; s->tent[1].y = 256.5f;
	s->tent[1].z = (float)bc_map_floor_at_or_below(s->truth, 361, 256, 0) - 2.25f;
	memset(st, 0, sizeof *st);
	st->corridor = corridor;
	for (t = 1; t <= 2; t++) {
		st->cut_at[t - 1] = -1e9;
		for (w = 0; w < 2; w++) bw_lay_one(s, t, w, st);
		bw_lay_between(s, t, st);
		for (k = 0; built && k < st->ncell[t - 1][0]; k++) {
			const int16_t *c = st->cell[t - 1][0][k];

			bs_box(s, c[0], c[1], c[2], c[0], c[1], c[2], 1);
		}
	}
	bs_box(s, 206, 240, 1, 305, 271, 1, 1);              /* the platform */
	s->may_edit = bw_may_edit;
	s->ctf = 1;
	s->one_intel = 1;
	s->intel_zone[0][0] = 256; s->intel_zone[0][1] = 256; s->intel_zone[0][2] = 256; s->intel_zone[0][3] = 256;
	bs_intel_home(s, 0);
	s->intel[1].x = 1e6f; s->intel[1].y = 1e6f; s->intel_holder[1] = -1;
}

static inline void bw_lay(bs_sim *s, int built, bw_stairs *st)
{
	bw_lay_kind(s, built, 0, st);
}

/* a blueprint as babel_plus says it: its voxels in their order, its steps
 * said floors */
static inline void bw_say_band(bs_sim *s, const char *name, int team, int which, const bw_stairs *st)
{
	static char t[16384];
	int i, len = snprintf(t, sizeof t, "blueprint.%s@%d=", name, team);

	for (i = 0; i < st->ncell[team - 1][which] && len < (int)sizeof t - 40; i++) {
		const int16_t *c = st->cell[team - 1][which][i];

		len += snprintf(t + len, sizeof t - (size_t)len, "%s%d %d %d%s", i ? "; " : "", c[0], c[1], c[2], c[3] ? " floor" : "");
	}
	bs_set(s, BL_NO_PLAYER, t);
}

/* the settings babel_plus sends once, after bs_start (and the tree, the
 * server's own) */
static inline void bw_settings(bs_sim *s, const bw_stairs *st)
{
	int team;

	bw_say(s, "edit=dig");
	bw_say(s, "zone=206 240 305 271; 205 239 306 272 z 1 1 nobuild; 128 240 225 271 nodig team 1; "
	          "128 240 225 271 nobuild team 2; 286 240 383 271 nodig team 2; 286 240 383 271 nobuild team 1");
	for (team = 1; team <= 2; team++) {
		bw_say_band(s, "stair", team, 0, st);
		bw_say_band(s, "stair2", team, 1, st);
		bw_say_band(s, "widen", team, 2, st);
		bw_say(s, "place.platform_edge@%d=%.2f %.2f -1.25", team, team == 1 ? 206.5 : 305.5,
		       (double)floorf(s->tent[team - 1].y) + 0.5);
		bw_say(s, "place.platform_watch@%d=%.2f 256.50 -1.25", team, team == 1 ? 304.5 : 207.5);
	}
	bw_say(s, "place.intel_home=256.50 256.50 -1.25");
	bw_say(s, "tree=babel");
}

/* where a stair is weakest: the middle of its longest stretch held by
 * nothing but the stair under it (weakest_stretch); -1 for none */
static inline int bw_weakest(const bs_sim *s, int team, int which, const bw_stairs *st)
{
	int n = st->n[team - 1][which], i, best = 0, run = 0, from = 0, mid = -1, y = bw_row(st, which);

	for (i = 1; i <= n; i++) {                  /* bottom first, as lib_stairs' steps */
		int k = n - i, x = bw_step_x(team, k), z = 2 + k;

		if (!bw_solid(s, x, y, z) || z + 2 >= bw_ground(s, x, y) || bw_ground(s, x - 1, y) <= z || bw_ground(s, x + 1, y) <= z ||
		    bw_ground(s, x, y - 1) <= z || bw_ground(s, x, y + 1) <= z) {
			run = 0;
			continue;
		}
		if (run++ == 0) from = i;
		if (run > best) {
			best = run;
			mid = n - (from + i) / 2;
		}
	}
	return mid;
}

/* what babel_plus tells the bots once a second (tell_bots): the stairs as
 * they are, the intel where it is */
static inline void bw_tell(bs_sim *s, bw_stairs *st)
{
	int team, w, k, best[2];

	for (team = 1; team <= 2; team++)
		for (w = 0; w < 2; w++)
			for (k = 0; k < st->n[team - 1][w]; k++) {
				int there = bw_solid(s, bw_step_x(team, k), bw_row(st, w), 2 + k);

				if (!there && st->seen[team - 1][w][k]) st->cut_at[team - 1] = s->time;
				st->seen[team - 1][w][k] = (uint8_t)there;
			}
	best[0] = bw_best(s, 1, st);
	best[1] = bw_best(s, 2, st);
	for (team = 1; team <= 2; team++) {
		int t = team - 1, them = 3 - team, tw = best[them - 1], top = bw_top(s, team, best[t], st), widen = 0, weak;
		const int *foot = st->foot[t][best[t]];

		w = best[t];
		for (k = 0; k < st->ncell[t][2]; k++)
			widen |= !bw_solid(s, st->cell[t][2][k][0], st->cell[t][2][k][1], st->cell[t][2][k][2]);
		bw_say(s, "place.stair_foot@%d=%.2f %.2f %.2f", team, foot[0] + 0.5, foot[1] + 0.5, foot[2] - 2.25);
		if (top >= 0)
			bw_say(s, "place.stair_top@%d=%.2f %.2f %.2f", team, bw_step_x(team, top) + 0.5, bw_row(st, w) + 0.5, 2 + top - 2.25);
		else
			bw_say(s, "place.stair_top@%d=%.2f %.2f %.2f", team, foot[0] + 0.5, foot[1] + 0.5, foot[2] - 2.25);
		bw_say(s, "fact.stair_done@%d=%d", team, bw_whole(s, team, 0, st) || bw_whole(s, team, 1, st));
		bw_say(s, "fact.stair_high@%d=%.14g", team, (double)bw_built(s, team, w, st) / st->n[t][w]);
		bw_say(s, "fact.stairs_wanted@%d=%d", team, s->time - st->cut_at[t] < BW_WANTED_SECS);
		bw_say(s, "fact.widen@%d=%d", team, widen);
		weak = bw_weakest(s, them, tw, st);
		if (weak < 0) weak = st->n[them - 1][tw] - 1;
		bw_say(s, "place.breach@%d=%.2f %.2f %.2f", team, bw_step_x(them, weak) + 0.5, bw_row(st, tw) + 0.5, 2 + weak + 0.5);
		bw_say(s, "fact.breach@%d=%d", team, bw_built(s, them, tw, st) >= 3);
	}
	if (s->intel_holder[0] >= 0)
		bw_say(s, "place.intel=pid %d", s->intel_holder[0]);
	else
		bw_say(s, "place.intel=%.2f %.2f %.2f", s->intel[0].x, s->intel[0].y, s->intel[0].z - 2.25);
}

#endif
