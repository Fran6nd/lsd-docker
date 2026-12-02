/* zombie_tower_test.c -- the zombies' reach: a man on a tower they have no
 * way up is cut down (bot/trees/zombie.bt, the gamemode zombie), or stands
 * when the mode does not let them dig.
 *
 * The horde as the server makes it: bots of the tree zombie, no round in
 * the gun or beside it (the server's doing, kept here each tick), the
 * mode's `zombie_dig` told to the tree. The man is a person on a pillar
 * (one block wide, 10 to 20 high, with a platform on it or without) and
 * does nothing.
 *
 *   dig on   the pillar is cut and he comes down, within COME_DOWN s
 *   dig off  nothing is cut: he is on it as long as the test watches
 *   ground   a man on the ground is hit as before: dead in a few s
 *
 * NOT covered, because dig_weakest does not cut it: a wall two blocks wide
 * or a solid tower (the cut it finds -- a block, or two -- drops nothing
 * there; see WORK.md). */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 40, MAN = 0, ZOMBIES = 6, COME_DOWN = 30 };

/* a pillar `h` high, a platform on it or not, the man on it, the horde
 * 22 voxels off */
static bs_sim *field(int h, int platform, int dig)
{
	bs_sim *s = bs_new(G, 16);
	int i;

	bs_box(s, 300, 256, G - h, 300, 256, G - 1, 1);
	if (platform)
		bs_box(s, 299, 255, G - h, 301, 257, G - h, 1);
	bs_start(s);
	bs_add(s, MAN, 0, 1, 5, BL_GUN_RIFLE, 1, 300.5f, 256.5f, 1, 0);
	for (i = 0; i < ZOMBIES; i++) {
		int pid = 1 + i;

		bs_add(s, pid, 1, 2, 10, BL_GUN_RIFLE, 100u + (unsigned)i, 322.5f + (float)(i % 3) * 2.0f, 250.5f + (float)(i / 3) * 3.0f, -1, 0);
		bs_set(s, pid, "tree=zombie");
		bs_set(s, pid, dig ? "edit=dig" : "edit=none");
	}
	bs_set(s, BL_NO_PLAYER, dig ? "zombie_dig=on" : "zombie_dig=off");
	return s;
}

/* a tick, the horde kept weaponless (the server's doing) */
static void step(bs_sim *s)
{
	int i;

	for (i = 1; i <= ZOMBIES; i++) {
		s->p[i].mag = s->p[i].reserve = 0;
		s->p[i].grenades = 0;
		s->p[i].blocks = 0;
	}
	bs_step(s);
}

static float feet(const bs_sim *s, int pid) { return s->p[pid].body.pos.z; }

static void tower(int h, int platform, int dig)
{
	bs_sim *s = field(h, platform, dig);
	float top = feet(s, MAN);
	double down_at = -1.0;
	int i, solid0 = 0, solid1 = 0, x, y, z;

	printf("a man on a pillar %d high%s, digging %s\n", h, platform ? " with a platform" : "", dig ? "allowed" : "not allowed");
	for (z = 0; z < G; z++) for (y = 250; y < 262; y++) for (x = 295; x < 306; x++) solid0 += bc_map_solid(s->truth, x, y, z);
	for (i = 0; i < 60 * (dig ? COME_DOWN : 60); i++) {
		step(s);
		if (down_at < 0.0 && feet(s, MAN) > top + 2.0f)
			down_at = s->time;
		if (dig && down_at >= 0.0)
			break;
	}
	for (z = 0; z < G; z++) for (y = 250; y < 262; y++) for (x = 295; x < 306; x++) solid1 += bc_map_solid(s->truth, x, y, z);
	printf("  came down at %.1f s; %d solid blocks round the tower, %d after; %d edits\n", down_at, solid0, solid1, s->edits);
	if (dig) {
		CHECK(down_at >= 0.0 && down_at < (double)COME_DOWN);
		CHECK(solid1 < solid0);
	} else {
		CHECK(down_at < 0.0);
		CHECK(solid1 == solid0 && s->edits == 0);
	}
	CHECK(s->p[MAN].shots == 0);
	bs_free(s);
}

static void ground(void)
{
	bs_sim *s = bs_new(G, 16);
	int i, dead_at = -1;

	printf("a man on the ground\n");
	bs_start(s);
	bs_add(s, MAN, 0, 1, 5, BL_GUN_RIFLE, 1, 300.5f, 256.5f, 1, 0);
	for (i = 1; i <= 3; i++) {
		bs_add(s, i, 1, 2, 10, BL_GUN_RIFLE, 100u + (unsigned)i, 325.5f, 250.5f + (float)i * 3.0f, -1, 0);
		bs_set(s, i, "tree=zombie");
	}
	bs_set(s, BL_NO_PLAYER, "zombie_dig=on");
	for (i = 0; i < 60 * 40 && dead_at < 0; i++) {
		int z;

		for (z = 1; z <= 3; z++) s->p[z].mag = s->p[z].reserve = s->p[z].grenades = 0;
		bs_step(s);
		if (!s->p[MAN].alive) dead_at = i;
	}
	printf("  dead after %.1f s; %d edits\n", dead_at / 60.0, s->edits);
	CHECK(dead_at > 0 && dead_at < 60 * 30);
	CHECK(s->p[MAN].deaths == 1);
	bs_free(s);
}

int main(void)
{
	tower(10, 1, 1);
	tower(20, 0, 1);
	tower(10, 1, 0);
	tower(20, 0, 0);
	ground();
	printf("%d checks, %d failed\n", checks, failed);
	return failed ? 1 : 0;
}
