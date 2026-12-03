/* zombie_tower_test.c -- the zombies' reach: a man they have no way up to is
 * brought down, or got at (bot/trees/zombie.bt, the gamemode zombie), or
 * stands when the mode does not let them dig.
 *
 * The horde and what the man stands on are zombie_scene.h's: a pillar of 3
 * to 20, towers 2 and 3 wide, a house, a thick wall, a deck on legs he
 * cannot be seen on from below, a plateau. He is a person and does nothing.
 *
 *   dig on    every one of them: down or hit within REACHED s
 *   dig off   nothing is cut: he is up there as long as the test watches
 *   kept      the server keeps what he is on (its filter says no): the
 *             horde finds out, and does not dig at it for ever
 *   ground    a man on the ground is hit as before: dead in a few s
 *
 * One horde a scene here; many, with how long each took: tools/hordegames.c. */
#include "zombie_scene.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { REACHED = 40, WATCHED = 30, RUNNER_LIMIT = 12 };

static void reached(void)
{
	int i;

	printf("digging allowed, %d zombies:\n", ZS_HORDE);
	for (i = 0; i < ZS_SCENES_N; i++) {
		bs_sim *s = zs_new(&ZS_SCENES[i], ZS_HORDE, 1, 1);
		zs_result r = zs_play(s, (double)REACHED);

		printf("  %-20s down or hit at %.1f s, dead at %.1f s, %d voxels gone\n", ZS_SCENES[i].name, r.down, r.dead, r.gone);
		CHECK(r.down >= 0.0 && r.dead >= 0.0);
		CHECK(s->p[ZS_MAN].shots == 0 && s->vis_refused == 0);
		if (ZS_SCENES[i].h == 0) CHECK(r.gone == 0);
		bs_free(s);
	}
}

static const zs_scene *scene(const char *name)
{
	int i;

	for (i = 0; i < ZS_SCENES_N; i++)
		if (!strcmp(ZS_SCENES[i].name, name)) return &ZS_SCENES[i];
	printf("  no scene \"%s\"\n", name);
	exit(1);
}

static void safe(const char *name)
{
	bs_sim *s = zs_new(scene(name), ZS_HORDE, 0, 1);
	zs_result r = zs_play(s, (double)WATCHED);

	printf("digging not allowed, %s: %d voxels gone, %s\n", name, r.gone, r.down < 0.0 ? "he stands" : "he was got at");
	CHECK(r.down < 0.0 && r.gone == 0 && r.edits == 0);
	bs_free(s);
}

/* the tower is the server's to keep, and it says nothing */
static int asked;
static int keeps(bs_sim *s, int by, int x, int y, int z, int action)
{
	(void)s; (void)by; (void)action;
	if (z >= ZS_G || abs(x - ZS_X) > 2 || abs(y - ZS_Y) > 2) return 1;
	asked++;
	return 0;
}

static void kept(void)
{
	bs_sim *s = zs_new(scene("tower 2x2, 10 high"), ZS_HORDE, 1, 1);
	zs_result r;
	int first;

	s->may_edit = keeps;
	zs_play(s, 60.0);
	first = asked;
	asked = 0;
	r = zs_play(s, 60.0);
	printf("a tower the server keeps: asked for %d times in the first minute, %d in the second\n", first, asked);
	CHECK(s->p[ZS_MAN].hp == 100 && r.dead < 0.0);
	CHECK(first > 0 && asked < first / 4);
	bs_free(s);
}

/* a man on the ground, standing or running; the time the horde takes to
 * kill him (-1: not in `limit` s) */
static double ground_kill(int runs, double limit)
{
	bs_sim *s = bs_new(ZS_G, 16);
	double at = -1.0;
	int i;

	bs_start(s);
	bs_add(s, ZS_MAN, 0, 1, 5, BL_GUN_RIFLE, 1, 300.5f, 256.5f, runs ? 1 : -1, 0);
	for (i = 1; i <= 3; i++) {
		bs_add(s, i, 1, 2, 10, BL_GUN_RIFLE, 100u + (unsigned)i, 325.5f, 250.5f + (float)i * 3.0f, -1, 0);
		bs_set(s, i, "tree=zombie");
		bs_set(s, i, "knows=1");
	}
	bs_set(s, BL_NO_PLAYER, "zombie_dig=on");
	for (i = 0; i < (int)(60 * limit) && at < 0.0; i++) {
		/* he runs west for 4 s, then north for 4 s, and stops (an arena's width) */
		if (runs) {
			double t = s->time;

			s->p[ZS_MAN].ori.x = t < 4.0 ? -1.0f : 0.0f;
			s->p[ZS_MAN].ori.y = t < 4.0 ? 0.0f : -1.0f;
			s->p[ZS_MAN].script_keys = t < 8.0 ? BL_K_FORWARD : 0;
		}
		zs_step(s);
		if (!s->p[ZS_MAN].alive) at = s->time;
	}
	CHECK(s->edits == 0 || !runs);
	bs_free(s);
	return at;
}

static void ground(void)
{
	double still = ground_kill(0, 40.0), runner = ground_kill(1, 60.0);

	printf("a man on the ground: standing, dead after %.1f s; running, after %.1f s\n", still, runner);
	CHECK(still > 0.0 && still < 4.5);      /* as before the dig: 3.5 s */
	CHECK(runner > 0.0 && runner < RUNNER_LIMIT);
}

int main(void)
{
	reached();
	safe("platform 10 high");
	safe("pillar 6 high");
	safe("house roof, 8 high");
	safe("plateau, 6 high");
	kept();
	ground();
	printf("%d checks, %d failed\n", checks, failed);
	return failed ? 1 : 0;
}
