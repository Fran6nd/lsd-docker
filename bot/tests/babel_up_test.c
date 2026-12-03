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
 *   - and it is cut from the platform with a grenade, before anybody has
 *     gone down there (2026-12-03, the owner: stairs broken "from a
 *     distance"; until then no raider ever cut one in a game: they went
 *     down to it and were shot on the way);
 *   - none stood at the top all the while (from 5 s on), none of those
 *     on the platform at the end runs nothing ("idle");
 *   - none dies: nobody of theirs is about, and a stretch of a stair is
 *     not broken while a team-mate stands on what would fall (2026-12-02:
 *     four of the twenty, gone down the other stair, fell with it when
 *     a team-mate cut it under them);
 *   - ONE CAMPER AT MOST at its stair's top (the owner, live 2026-12-02:
 *     "3 green bots on top of stairs doing nothing ... all of them should
 *     either go after the flag, or spawn-kill enemies / destroy their
 *     stairs. One can still camp there, but like not 3"): of the bots,
 *     at most one stands CAMP_SECS or more without moving 2 voxels
 *     within TOP_R of the stair's top (its last steps, the platform's
 *     edge over it). */
#include "babel_world.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { TEAM = 20, UP_SECS = 40, CAMP_SECS = 10, TOP_R = 6 };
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

/* about its stair's top: its last steps, the platform's edge over it */
static int about_top(const bs_sim *s, int i)
{
	return s->p[i].alive && fabsf(s->p[i].body.pos.x - 205.5f) < TOP_R && fabsf(s->p[i].body.pos.y - 255.5f) < TOP_R &&
	       bc_body_feet(&s->p[i].body) < 2.0f + TOP_R;
}

int main(void)
{
	bs_sim *s = bs_new(BW_G, TEAM + 1);
	bw_stairs st;
	int had = 0, nade_cut = 0, down = 0;
	int i, k, up = 0, stayed_top = 0, broken = 0, idle_up = 0, dead = 0;
	int was_up[TEAM], top_all[TEAM], campers = 0;
	bc_v3 anchor[TEAM];
	double still_since[TEAM], camped[TEAM];
	char d[300], camp_why[TEAM][300];

	printf("babel: %d bots on their stair's top, nobody about -- up onto the platform\n", TEAM);
	bw_hills(s);
	bw_lay(s, 1, &st);
	bs_start(s);
	bw_settings(s, &st);
	bw_tell(s, &st);
	for (i = 0; i < TEAM; i++) {
		bs_add(s, i, 1, 1, 10, BL_GUN_RIFLE, 9100u + (uint32_t)i * 7u, 205.5f, 255.5f, 1.0f, 0.0f);
		was_up[i] = 0;
		top_all[i] = 1;
		anchor[i] = s->p[i].body.pos;
		still_since[i] = 0.0;
		camped[i] = 0.0;
		camp_why[i][0] = 0;
	}
	for (k = 0; k < 60 * UP_SECS; k++) {
		for (i = 0; i < TEAM; i++) s->p[i].blocks = 50;
		if (k % 60 == 0) bw_tell(s, &st);
		bs_step(s);
		for (i = 0; i < TEAM; i++) {
			was_up[i] |= on_platform(s, i);
			if (k > 60 * 5) top_all[i] &= at_top(s, i);
			{
				/* a stretch without moving 2 voxels, about the top */
				float dx = s->p[i].body.pos.x - anchor[i].x, dy = s->p[i].body.pos.y - anchor[i].y;
				float dz = s->p[i].body.pos.z - anchor[i].z;

				if (!about_top(s, i) || dx * dx + dy * dy + dz * dz > 4.0f) {
					anchor[i] = s->p[i].body.pos;
					still_since[i] = s->time;
				} else if (s->time - still_since[i] > camped[i]) {
					camped[i] = s->time - still_since[i];
					if (k % 60 == 0) bc_engine_describe(s->e, i, camp_why[i], sizeof camp_why[i]);
				}
			}
		}
		{
			/* five steps or more gone at once to a grenade, nobody having
			 * set foot past the platform's edge on their side */
			int now = bw_built(s, 2, 0, &st);

			for (i = 0; i < TEAM; i++) down |= s->p[i].body.pos.x > 306.5f;
			if (had - now >= 5 && s->time - s->nade_at < 1.0 && !down) nade_cut = 1;
			had = now;
		}
		for (i = 0; i < 3; i++)
			if (!bc_map_solid(s->truth, bw_step_x(2, i), BW_ROW, 2 + i)) { broken = 1; break; }
	}
	for (i = 0; i < TEAM; i++) {
		up += was_up[i];
		dead += !s->p[i].alive;
		stayed_top += !was_up[i] && top_all[i];
		if (camped[i] >= CAMP_SECS) {
			campers++;
			printf("    camped at the top %.0f s: #%d %s\n", camped[i], i, camp_why[i]);
		}
		if (on_platform(s, i) && bc_engine_describe(s->e, i, d, sizeof d) && strstr(d, "idle"))
			idle_up++;
	}
	if (getenv("BS_VERBOSE"))
		for (i = 0; i < TEAM; i++)
			if (bc_engine_describe(s->e, i, d, sizeof d))
				printf("    #%d %s %s\n", i, was_up[i] ? "up  " : "down", d);
	printf("  up %d of %d; the intel picked %d; their top broken %d; stood at the top all the while %d; idle up there %d; dead %d; "
	       "camped at the top %d\n", up, TEAM, s->pickups[1], broken, stayed_top, idle_up, dead, campers);
	CHECK(up >= UP_MIN * TEAM);
	CHECK(s->pickups[1] >= 1);
	CHECK(broken);
	CHECK(nade_cut);
	CHECK(stayed_top == 0);
	CHECK(idle_up == 0);
	CHECK(dead == 0);
	CHECK(campers <= 1);
	bs_free(s);
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
