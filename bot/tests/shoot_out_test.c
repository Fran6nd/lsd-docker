/* shoot_out_test.c -- `shoot_out`: a structure of the other team's broken
 * with the gun from where the bot stands (item 51; the owner, 15 Dec:
 * "smg is useful to destroy tower: decide where to cut it").
 *
 * Of the blocks of their blueprint in its sight, the one whose loss drops
 * the most -- the server's collapse, run on the bot's map -- is shot at
 * until it breaks (a round wears a block as the client's does: 100, an
 * SMG's 34, so 3 of them: round_block_test.c).
 *
 *   - their tower stands on one block, their loose blocks on the ground
 *     drop nothing, and its own team's tower beside it would drop more:
 *     the tower's foot is shot out, in 3 rounds, and all of it falls; its
 *     own team's and the loose ones stand;
 *   - with nothing of theirs in sight that drops anything, it gives up at
 *     once: no round fired. */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 50, TX = 140, TY = 100, OX = 140, OY = 92, LX = 130, LY = 108 };

/* a box of blocks a team built (0: the map's), and its cells for a blueprint */
static int box(bs_sim *s, int x0, int y0, int z0, int x1, int y1, int z1, int team, char *bp, int len, size_t size)
{
	int x, y, z;

	for (z = z0; z <= z1; z++)
		for (y = y0; y <= y1; y++)
			for (x = x0; x <= x1; x++) {
				bc_map_set(s->truth, x, y, z, 1);
				bs_built(s, x, y, z, team);
				if (bp)
					len += snprintf(bp + len, size - (size_t)len, "%s%d %d %d", bp[len - 1] == '=' ? "" : "; ", x, y, z);
			}
	return len;
}

static int solid_in(const bs_sim *s, int x0, int y0, int z0, int x1, int y1, int z1)
{
	int x, y, z, n = 0;

	for (z = z0; z <= z1; z++)
		for (y = y0; y <= y1; y++)
			for (x = x0; x <= x1; x++) n += bc_map_solid(s->truth, x, y, z);
	return n;
}

/* the scene: their tower (a column 8 high, a slab 5 x 5 on it), their
 * three loose blocks; its own team's taller tower; the SMG bot on the
 * ground before them */
static bs_sim *scene(int tower, char *theirs, size_t tsize)
{
	bs_sim *s = bs_new(G, 4);
	static char ours[8192];
	int lt, lo;

	lt = snprintf(theirs, tsize, "blueprint.stair@2=");
	lo = snprintf(ours, sizeof ours, "blueprint.stair@1=");
	if (tower) {
		lt = box(s, TX, TY, G - 8, TX, TY, G - 1, 2, theirs, lt, tsize);                    /* the column */
		lt = box(s, TX - 2, TY - 2, G - 9, TX + 2, TY + 2, G - 9, 2, theirs, lt, tsize);    /* the slab */
	}
	lt = box(s, LX, LY, G - 1, LX + 2, LY, G - 1, 2, theirs, lt, tsize);                    /* loose, on the ground */
	lo = box(s, OX, OY, G - 12, OX, OY, G - 1, 1, ours, lo, sizeof ours);                  /* its own team's: taller */
	lo = box(s, OX - 2, OY - 3, G - 13, OX + 2, OY + 1, G - 13, 1, ours, lo, sizeof ours);
	(void)lt; (void)lo;
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, theirs);
	bs_set(s, BL_NO_PLAYER, ours);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo shoot_out stair\n\twait 60\n");
	bs_add(s, 0, 1, 1, 10, BL_GUN_SMG, 7, (float)TX - 24.5f, (float)TY + 0.5f, 1, 0);
	return s;
}

static void test_tower(void)
{
	static char theirs[8192];
	bs_sim *s = scene(1, theirs, sizeof theirs);
	int i, before_ours, broke = -1, foot = -1;

	printf("shoot_out: their tower on one block, loose blocks of theirs, ours beside it\n");
	foot = bc_cull_would_drop(s->truth, s->cull, TX, TY, G - 1, -1, -1, -1);
	before_ours = solid_in(s, OX - 2, OY - 3, G - 13, OX + 2, OY + 1, G - 1);
	for (i = 0; i < 60 * 10; i++) {
		bs_step(s);
		if (broke < 0 && !bc_map_solid(s->truth, TX, TY, G - 1)) broke = s->p[0].shots;
	}
	printf("  its foot would drop %d; broken after %d rounds; their tower left %d, ours %d of %d, loose %d of 3; rounds broke %d of the other team's, %d nobody's\n",
	       foot, broke, solid_in(s, TX - 2, TY - 2, G - 9, TX + 2, TY + 2, G - 1),
	       solid_in(s, OX - 2, OY - 3, G - 13, OX + 2, OY + 1, G - 1), before_ours,
	       solid_in(s, LX, LY, G - 1, LX + 2, LY, G - 1), s->round_breaks[1], s->round_breaks[0]);
	CHECK(foot == 32);                                  /* the column above it and the slab */
	CHECK(broke >= 3 && broke <= 5);                    /* 3 at 34 that meet it, a stray or two */
	CHECK(solid_in(s, TX - 2, TY - 2, G - 9, TX + 2, TY + 2, G - 1) == 0);
	CHECK(solid_in(s, OX - 2, OY - 3, G - 13, OX + 2, OY + 1, G - 1) == before_ours);
	CHECK(solid_in(s, LX, LY, G - 1, LX + 2, LY, G - 1) == 3);
	CHECK(s->round_breaks[0] == 0);                     /* nothing but theirs */
	bs_free(s);
}

static void test_nothing_drops(void)
{
	static char theirs[8192];
	bs_sim *s = scene(0, theirs, sizeof theirs);
	int i;

	printf("shoot_out: nothing of theirs in sight that drops anything\n");
	for (i = 0; i < 60 * 3; i++) bs_step(s);
	printf("  rounds fired %d, loose blocks left %d of 3\n", s->p[0].shots, solid_in(s, LX, LY, G - 1, LX + 2, LY, G - 1));
	CHECK(s->p[0].shots == 0);
	CHECK(solid_in(s, LX, LY, G - 1, LX + 2, LY, G - 1) == 3);
	bs_free(s);
}

int main(void)
{
	test_tower();
	test_nothing_drops();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
