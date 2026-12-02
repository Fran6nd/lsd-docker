/* babel_up_test.c -- babel: from their stair's top, they go up onto the
 * platform and do there what the game is.
 *
 * The owner (2026-12-01): "they must JUMP on the platform"; "bots that can
 * jump on the platform, if no one is shooting at them and no visible
 * enemies, go up [...]: pick the flag, kill others, destroy their
 * stairs". In babel nothing is built on the platform's layer round it: a
 * stair ends a voxel under the platform, beside the ring, and the last
 * move is a step up onto it. Measured (2026-12-02): 18 of the 20 go up,
 * by their own roles -- what was asked; this holds it.
 *
 * The world: babel_world.h, both stairs built whole. TEAM bots of team 1
 * stand on their stair's top step, nobody of team 2 about. Within
 * UP_SECS:
 *   - at least UP_MIN of them have stood on the platform;
 *   - the intel is picked up;
 *   - a step of the other stair's top three is broken;
 *   - none stood at the top all the while (from 5 s on), none of those
 *     on the platform at the end runs nothing ("idle");
 *   - none dies: nobody of theirs is about, and a stretch of a stair is
 *     not broken while a team-mate stands on what would fall (2026-12-02:
 *     four of the twenty, gone down the other stair, fell with it when
 *     a team-mate cut it under them). */
#include "babel_world.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { TEAM = 20, UP_SECS = 40 };
static const double UP_MIN = 0.5;

static int on_platform(const bs_sim *s, int i)
{
	return s->p[i].alive && bc_body_feet(&s->p[i].body) < 1.5f &&
	       s->p[i].body.pos.x > 205.5f && s->p[i].body.pos.x < 306.0f;
}

static int at_top(const bs_sim *s, int i)
{
	return s->p[i].alive && fabsf(s->p[i].body.pos.x - 205.5f) < 1.5f && bc_body_feet(&s->p[i].body) < 2.5f &&
	       bc_body_feet(&s->p[i].body) > 1.5f;
}

int main(void)
{
	bs_sim *s = bs_new(BW_G, TEAM + 1);
	int steps[2], i, k, up = 0, stayed_top = 0, broken = 0, idle_up = 0, dead = 0;
	int was_up[TEAM], top_all[TEAM];
	char d[300];

	printf("babel: %d bots on their stair's top, nobody about -- up onto the platform\n", TEAM);
	bw_hills(s);
	bw_lay(s, 1, steps);
	bs_start(s);
	bw_settings(s, steps);
	bw_tell(s, steps);
	for (i = 0; i < TEAM; i++) {
		bs_add(s, i, 1, 1, 10, BL_GUN_RIFLE, 9100u + (uint32_t)i * 7u, 205.5f, 255.5f, 1.0f, 0.0f);
		was_up[i] = 0;
		top_all[i] = 1;
	}
	for (k = 0; k < 60 * UP_SECS; k++) {
		for (i = 0; i < TEAM; i++) s->p[i].blocks = 50;
		if (k % 60 == 0) bw_tell(s, steps);
		bs_step(s);
		for (i = 0; i < TEAM; i++) {
			was_up[i] |= on_platform(s, i);
			if (k > 60 * 5) top_all[i] &= at_top(s, i);
		}
		for (i = 0; i < 3; i++)
			if (!bc_map_solid(s->truth, bw_step_x(2, i), BW_ROW, 2 + i)) { broken = 1; break; }
	}
	for (i = 0; i < TEAM; i++) {
		up += was_up[i];
		dead += !s->p[i].alive;
		stayed_top += !was_up[i] && top_all[i];
		if (on_platform(s, i) && bc_engine_describe(s->e, i, d, sizeof d) && strstr(d, "idle"))
			idle_up++;
	}
	if (getenv("BS_VERBOSE"))
		for (i = 0; i < TEAM; i++)
			if (bc_engine_describe(s->e, i, d, sizeof d))
				printf("    #%d %s %s\n", i, was_up[i] ? "up  " : "down", d);
	printf("  up %d of %d; the intel picked %d; their top broken %d; stood at the top all the while %d; idle up there %d; dead %d\n",
	       up, TEAM, s->pickups[1], broken, stayed_top, idle_up, dead);
	CHECK(up >= UP_MIN * TEAM);
	CHECK(s->pickups[1] >= 1);
	CHECK(broken);
	CHECK(stayed_top == 0);
	CHECK(idle_up == 0);
	CHECK(dead == 0);
	bs_free(s);
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
