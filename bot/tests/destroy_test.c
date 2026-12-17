/* destroy_test.c -- `destroy <place>`: a structure of the other team's
 * taken down, all of it (the owner, 17 Dec: "ability to ask team to
 * destroy a structure").
 *
 *   - a bunker of theirs standing on the ground, against a wall of its own
 *     team's and a block of the map's: an SMG shoots it out to nothing,
 *     block by block; the wall and the map's block stand;
 *   - a tower of theirs on one block: its foot first, and all of it falls,
 *     in a few rounds;
 *   - a bunker of its own team's: nothing done, at once;
 *   - their bunker beyond where a shotgun's pellets land on a block: it
 *     goes nearer and shoots it out;
 *   - with no round left: it goes to it and digs it down with the spade. */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 50, X = 130, Y = 100, THEM = 2, US = 3 };

/* a box of blocks built by `by`, as the server announces each */
static void box(bs_sim *s, int by, int x0, int y0, int z0, int x1, int y1, int z1)
{
	int x, y, z;

	for (z = z1; z >= z0; z--)                  /* from the ground up */
		for (y = y0; y <= y1; y++)
			for (x = x0; x <= x1; x++) {
				bs_built(s, x, y, z, s->p[by].team);
				bs_block(s, by, x, y, z, BL_B_BUILD);
			}
}

static int solid_in(const bs_sim *s, int x0, int y0, int z0, int x1, int y1, int z1)
{
	int x, y, z, n = 0;

	for (z = z0; z <= z1; z++)
		for (y = y0; y <= y1; y++)
			for (x = x0; x <= x1; x++) n += bc_map_solid(s->truth, x, y, z);
	return n;
}

/* the bot of that gun at (bx, by); a man of each team far off, who build;
 * the place on the west face of (X, Y, G - 1) */
static bs_sim *scene(int gun, float bx, float by)
{
	bs_sim *s = bs_new(G, 4);
	char place[80];

	bc_map_set(s->truth, X - 1, Y + 3, G - 1, 1);       /* the map's own */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	snprintf(place, sizeof place, "place.spot=%.2f %.2f %.2f", (float)X, (float)Y + 0.5f, (float)G - 0.5f);
	bs_set(s, BL_NO_PLAYER, place);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nseq\n\tdo destroy @spot\n\twait 600\n");
	bs_add(s, THEM, 0, 2, 5, BL_GUN_RIFLE, 2, 480.5f, 480.5f, -1, 0);
	bs_add(s, US, 0, 1, 5, BL_GUN_RIFLE, 3, 20.5f, 480.5f, 1, 0);
	bs_add(s, 0, 1, 1, 10, gun, 7, bx, by, 1, 0);
	bs_step(s);
	return s;
}

static void play(bs_sim *s, double secs, int rounds)
{
	int i;

	for (i = 0; i < (int)(secs * 60.0); i++) {
		s->p[0].grenades = 0;                   /* (its gun and its spade) */
		if (!rounds) s->p[0].mag = s->p[0].reserve = 0;
		bs_step(s);
	}
}

static void test_bunker(void)
{
	bs_sim *s = scene(BL_GUN_SMG, (float)X - 19.5f, (float)Y + 0.5f);

	printf("destroy: their bunker on the ground, against our wall and a block of the map's\n");
	box(s, THEM, X, Y - 1, G - 2, X + 2, Y + 1, G - 1);        /* 18 */
	box(s, US, X + 3, Y - 1, G - 2, X + 3, Y + 1, G - 1);      /* 6, touching it */
	play(s, 120.0, 1);
	printf("  theirs left %d of 18, ours %d of 6, the map's %d of 1; %d rounds; its errand %s\n",
	       solid_in(s, X, Y - 1, G - 2, X + 2, Y + 1, G - 1), solid_in(s, X + 3, Y - 1, G - 2, X + 3, Y + 1, G - 1),
	       solid_in(s, X - 1, Y + 3, G - 1, X - 1, Y + 3, G - 1), s->p[0].shots, bc_engine_bot(s->e, 0)->dst.on ? "on" : "over");
	CHECK(solid_in(s, X, Y - 1, G - 2, X + 2, Y + 1, G - 1) == 0);
	CHECK(solid_in(s, X + 3, Y - 1, G - 2, X + 3, Y + 1, G - 1) == 6);
	CHECK(solid_in(s, X - 1, Y + 3, G - 1, X - 1, Y + 3, G - 1) == 1);
	CHECK(s->p[0].shots > 0);
	CHECK(!bc_engine_bot(s->e, 0)->dst.on);
	bs_free(s);
}

static void test_tower(void)
{
	bs_sim *s = scene(BL_GUN_SMG, (float)X - 19.5f, (float)Y + 0.5f);

	printf("destroy: their tower on one block\n");
	box(s, THEM, X, Y, G - 6, X, Y, G - 1);                    /* the column */
	box(s, THEM, X - 1, Y - 1, G - 7, X + 1, Y + 1, G - 7);    /* a slab on it */
	play(s, 60.0, 1);
	printf("  left %d of 15, after %d rounds\n", solid_in(s, X - 1, Y - 1, G - 7, X + 1, Y + 1, G - 1), s->p[0].shots);
	CHECK(solid_in(s, X - 1, Y - 1, G - 7, X + 1, Y + 1, G - 1) == 0);
	CHECK(s->p[0].shots <= 8);                  /* its foot: 3 that meet it, a stray or two */
	bs_free(s);
}

static void test_ours(void)
{
	bs_sim *s = scene(BL_GUN_SMG, (float)X - 19.5f, (float)Y + 0.5f);

	printf("destroy: a bunker of its own team's\n");
	box(s, US, X, Y - 1, G - 2, X + 2, Y + 1, G - 1);
	play(s, 20.0, 1);
	printf("  left %d of 18, %d rounds\n", solid_in(s, X, Y - 1, G - 2, X + 2, Y + 1, G - 1), s->p[0].shots);
	CHECK(solid_in(s, X, Y - 1, G - 2, X + 2, Y + 1, G - 1) == 18);
	CHECK(s->p[0].shots == 0);
	bs_free(s);
}

static void test_far(void)
{
	bs_sim *s = scene(BL_GUN_SHOTGUN, (float)X - 69.5f, (float)Y + 0.5f);

	printf("destroy: their bunker beyond where a shotgun's pellets land on a block\n");
	box(s, THEM, X, Y, G - 2, X + 1, Y, G - 1);                /* 4 */
	play(s, 120.0, 1);
	printf("  left %d of 4; it stands %.0f off; %d rounds, %d edits\n", solid_in(s, X, Y, G - 2, X + 1, Y, G - 1),
	       sqrtf((s->p[0].body.pos.x - X) * (s->p[0].body.pos.x - X) + (s->p[0].body.pos.y - Y) * (s->p[0].body.pos.y - Y)),
	       s->p[0].shots, s->edits);
	CHECK(solid_in(s, X, Y, G - 2, X + 1, Y, G - 1) == 0);
	bs_free(s);
}

static void test_spade(void)
{
	bs_sim *s = scene(BL_GUN_SMG, (float)X - 29.5f, (float)Y + 0.5f);

	printf("destroy: no round left: the spade\n");
	box(s, THEM, X, Y, G - 2, X + 1, Y, G - 1);                /* 4 */
	play(s, 120.0, 0);
	printf("  left %d of 4; %d rounds, %d edits\n", solid_in(s, X, Y, G - 2, X + 1, Y, G - 1), s->p[0].shots, s->edits);
	CHECK(solid_in(s, X, Y, G - 2, X + 1, Y, G - 1) == 0);
	CHECK(s->p[0].shots == 0);
	CHECK(s->edits > 0);
	bs_free(s);
}

int main(void)
{
	test_bunker();
	test_tower();
	test_ours();
	test_far();
	test_spade();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
