/* built_test.c -- who built each voxel, as the engine keeps it from the
 * block events (bc_block_team), against the server's own record
 * (lib_block_filter's block_team, which brain_sim.h keeps as bs_block_team).
 *
 *   - the cases one by one: a block and a line built by a man of each
 *     team; one dug is nobody's, and built again by the other team his;
 *     one the server puts is nobody's; a column that falls when its foot
 *     is dug is nobody's; what was on the map when it came, and all of it
 *     after a new map, is nobody's;
 *   - babel played (six a team, the stairs built by the bots, cut, shot
 *     out and fallen): the engine's record is the server's, voxel for
 *     voxel, about the towers, every two seconds. */
#include "babel_world.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 50 };

/* a line built by `by`, as the server announces it */
static void line(bs_sim *s, int by, int x1, int y1, int z1, int x2, int y2, int z2)
{
	bl_ev_line e;
	int k, n = 1 + abs(x2 - x1) + abs(y2 - y1) + abs(z2 - z1);
	int dx = (x2 > x1) - (x2 < x1), dy = (y2 > y1) - (y2 < y1), dz = (z2 > z1) - (z2 < z1);

	for (k = 0; k < n; k++)
		if (!bc_map_solid(s->truth, x1 + dx * k, y1 + dy * k, z1 + dz * k))
			bs_built(s, x1 + dx * k, y1 + dy * k, z1 + dz * k, by == BL_NO_PLAYER ? 0 : s->p[by].team);
	bc_map_line(s->truth, x1, y1, z1, x2, y2, z2, NULL);
	memset(&e, 0, sizeof e);
	e.x1 = (int16_t)x1; e.y1 = (int16_t)y1; e.z1 = (int16_t)z1;
	e.x2 = (int16_t)x2; e.y2 = (int16_t)y2; e.z2 = (int16_t)z2;
	e.by = (uint8_t)by;
	bs_push(s, BL_EV_LINE, by, &e, sizeof e);
}

/* a block built by `by` (the server: BL_NO_PLAYER), as announced */
static void put(bs_sim *s, int by, int x, int y, int z)
{
	if (!bc_map_solid(s->truth, x, y, z))
		bs_built(s, x, y, z, by == BL_NO_PLAYER ? 0 : s->p[by].team);
	bs_block(s, by, x, y, z, BL_B_BUILD);
}

static void steps(bs_sim *s, int n)
{
	while (n-- > 0) bs_step(s);
}

/* voxels in a box where the engine's record is not the server's */
static int off_in(const bs_sim *s, int x0, int y0, int z0, int x1, int y1, int z1)
{
	int x, y, z, n = 0;

	for (z = z0; z <= z1; z++)
		for (y = y0; y <= y1; y++)
			for (x = x0; x <= x1; x++)
				n += bc_block_team(s->e, x, y, z) != bs_block_team(s, x, y, z);
	return n;
}

static void test_cases(void)
{
	bs_sim *s = bs_new(G, 2);
	int ok_map, x;

	printf("built: the cases one by one\n");
	bc_map_set(s->truth, 120, 120, G - 1, 1);           /* on the map when it comes */
	bs_start(s);
	bs_add(s, 0, 0, 1, 5, BL_GUN_RIFLE, 1, 100.5f, 100.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 2, 104.5f, 100.5f, -1, 0);
	steps(s, 10);
	put(s, 0, 110, 110, G - 1);
	line(s, 1, 112, 110, G - 1, 112, 110, G - 4);       /* a column of 4 */
	line(s, 0, 112, 111, G - 1, 112, 111, G - 3);
	put(s, BL_NO_PLAYER, 114, 110, G - 1);
	steps(s, 2);
	CHECK(bc_block_team(s->e, 110, 110, G - 1) == 1);
	CHECK(bc_block_team(s->e, 112, 110, G - 4) == 2);
	CHECK(bc_block_team(s->e, 112, 111, G - 2) == 1);
	CHECK(bc_block_team(s->e, 114, 110, G - 1) == 0);
	CHECK(bc_block_team(s->e, 120, 120, G - 1) == 0);
	CHECK(bc_block_team(s->e, 110, 110, G - 2) == 0);   /* air */
	/* dug, then built again by the other team */
	bs_block(s, 1, 110, 110, G - 1, BL_B_DESTROY);
	steps(s, 2);
	CHECK(bc_block_team(s->e, 110, 110, G - 1) == 0);
	put(s, 1, 110, 110, G - 1);
	steps(s, 2);
	CHECK(bc_block_team(s->e, 110, 110, G - 1) == 2);
	/* a line over a block already there: that one stays its builder's */
	line(s, 1, 109, 110, G - 1, 111, 110, G - 1);
	steps(s, 2);
	CHECK(bc_block_team(s->e, 109, 110, G - 1) == 2);
	/* the column of 4 hangs on its foot beside the other: its foot and
	 * the other's dug, the rest of both falls */
	bs_block(s, 0, 112, 111, G - 1, BL_B_DESTROY);
	bs_block(s, 0, 112, 110, G - 1, BL_B_DESTROY);
	steps(s, 2);
	CHECK(!bc_map_solid(s->truth, 112, 110, G - 4));
	CHECK(bc_block_team(s->e, 112, 110, G - 4) == 0);
	CHECK(off_in(s, 100, 100, G - 8, 125, 125, G - 1) == 0);
	/* a new map: nobody's, all of it */
	for (x = 0; x < 3; x++) put(s, 0, 116 + x, 110, G - 1);
	steps(s, 2);
	CHECK(bc_block_team(s->e, 117, 110, G - 1) == 1);
	{
		unsigned char *buf = malloc((size_t)BC_MAP_XY * 40);    /* (as bs_start) */
		size_t n = bs_write_vxl(s->truth, buf);

		ok_map = bc_engine_map(s->e, buf, n, 2);
		free(buf);
	}
	CHECK(ok_map);
	CHECK(bc_block_team(s->e, 117, 110, G - 1) == 0);
	bs_free(s);
}

static void test_babel(void)
{
	enum { TEAM = 6, SECS = 150 };
	bs_sim *s = bs_new(BW_G, 2 * TEAM);
	bw_stairs st;
	int i, k, off = 0, looks = 0, x, y, z, by_team[3] = { 0, 0, 0 };

	printf("built: babel played, the engine's record against the server's\n");
	bw_hills(s);
	bw_lay(s, 0, &st);
	bs_start(s);
	bw_settings(s, &st);
	bw_tell(s, &st);
	s->respawn = 5.0;
	for (i = 0; i < 2 * TEAM; i++) {
		int team = i < TEAM ? 1 : 2;

		bs_add(s, i, 1, team, 10, i % 3 == 2 ? BL_GUN_SMG : BL_GUN_RIFLE, 500u + (uint32_t)i,
		       team == 1 ? 150.5f + (float)(i % 3) * 3.0f : 361.5f - (float)(i % 3) * 3.0f,
		       244.5f + (float)(i / 3 % 2) * 8.0f, team == 1 ? 1.0f : -1.0f, 0.0f);
	}
	for (k = 0; k < 60 * SECS; k++) {
		for (i = 0; i < 2 * TEAM; i++) s->p[i].blocks = 50;
		if (k % 60 == 0) bw_tell(s, &st);
		bs_step(s);
		if (k % 120 == 119) {
			looks++;
			off += off_in(s, 140, 200, 0, 372, 312, BW_G - 1);
		}
	}
	for (z = 0; z < BW_G; z++)
		for (y = 200; y <= 312; y++)
			for (x = 140; x <= 372; x++) by_team[bs_block_team(s, x, y, z)]++;
	printf("  %d looks, %d voxels off; standing at the end built by team 1 %d, team 2 %d; edits %d, lines %d, rounds broke %d\n",
	       looks, off, by_team[1], by_team[2], s->edits, s->lines, s->round_breaks[0] + s->round_breaks[1]);
	CHECK(off == 0);
	CHECK(by_team[1] > 20 && by_team[2] > 20);          /* (something was built, by both) */
	bs_free(s);
}

int main(void)
{
	test_cases();
	test_babel();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
