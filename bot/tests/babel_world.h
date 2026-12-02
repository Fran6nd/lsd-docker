/* babel_world.h -- babel as babel_plus lays it, on the simulated server
 * (brain_sim.h), for the tests that play it whole (perf_test,
 * babel_up_test, babel_game_test).
 *
 * A generated terrain of hills (no map is in the repository); babel's
 * platform at z 1 over columns 206..305 x 240..271; its zones (the
 * platform's columns, its no-build ring one voxel round it on its layer,
 * each tower area's rules); routes that dig (edit=dig); each team's stair
 * as a blueprint -- the straight stair lib_stairs lays, step k at
 * (205 - k, 255, 2 + k) for team 1 and (306 + k, ...) for team 2, each
 * step and its riser, bottom first, down to the ground --, built already
 * if asked; and what babel_plus tells the bots once a second: the places
 * (the platform's edges, each stair's top and foot, their stair's weakest
 * stretch, the intel and its home) and the facts (stair whole,
 * how high, worth breaking). One intel, on the platform's middle, carried
 * home to the carrier's own tent (s->one_intel). */
#ifndef BABEL_WORLD_H
#define BABEL_WORLD_H
#include "brain_sim.h"
#include <stdarg.h>

enum { BW_G = 56, BW_ROW = 255 };

static inline void bw_say(bs_sim *s, const char *fmt, ...)
{
	char t[16384];
	va_list ap;

	va_start(ap, fmt);
	vsnprintf(t, sizeof t, fmt, ap);
	va_end(ap);
	bs_set(s, BL_NO_PLAYER, t);
}

/* hills: two waves and a short one, from 20 to BW_G - 1 (z down) */
static inline void bw_hills(bs_sim *s)
{
	int x, y;

	for (y = 150; y < 362; y++)
		for (x = 100; x < 412; x++) {
			double h = 40.0 + 9.0 * sin(x / 23.0) * cos(y / 31.0) + 4.0 * sin((x + y) / 11.0);
			int top = (int)h;

			if (top < BW_G - 1) bs_box(s, x, y, top, x, y, BW_G - 1, 1);
		}
}

static inline int bw_step_x(int team, int k) { return team == 1 ? 205 - k : 306 + k; }

/* the stair's steps: k = 0 (its top, a voxel under the platform's level,
 * beside the ring) down to the last whose riser stands on the ground */
static inline int bw_steps(const bs_sim *s, int team)
{
	int k;

	for (k = 0; k < 60; k++)
		if (bc_map_solid(s->truth, bw_step_x(team, k), BW_ROW, 2 + k)) break;
	return k;
}

/* a stair's top as it stands: the highest step with every one under it
 * there (-1: none) -- babel_plus's stair_state */
static inline int bw_top(const bs_sim *s, int team, int steps)
{
	int k;

	for (k = steps - 1; k >= 0; k--)
		if (!bc_map_solid(s->truth, bw_step_x(team, k), BW_ROW, 2 + k)) return k + 1 < steps ? k + 1 : -1;
	return 0;
}

/* the world, before bs_start: the platform, and each stair (built, or
 * not); `steps` gets each team's number of steps */
static inline void bw_lay(bs_sim *s, int built, int steps[2])
{
	int t, k;

	s->have_tents = 1;
	s->tent[0].x = 150.5f; s->tent[0].y = 256.5f;
	s->tent[0].z = (float)bc_map_floor_at_or_below(s->truth, 150, 256, 0) - 2.25f;
	s->tent[1].x = 361.5f; s->tent[1].y = 256.5f;
	s->tent[1].z = (float)bc_map_floor_at_or_below(s->truth, 361, 256, 0) - 2.25f;
	for (t = 1; t <= 2; t++) {
		steps[t - 1] = bw_steps(s, t);
		for (k = 0; built && k < steps[t - 1]; k++)
			bs_box(s, bw_step_x(t, k), BW_ROW, 2 + k, bw_step_x(t, k), BW_ROW, 3 + k, 1);
	}
	bs_box(s, 206, 240, 1, 305, 271, 1, 1);              /* the platform */
	s->ctf = 1;
	s->one_intel = 1;
	s->intel_zone[0][0] = 256; s->intel_zone[0][1] = 256; s->intel_zone[0][2] = 256; s->intel_zone[0][3] = 256;
	bs_intel_home(s, 0);
	s->intel[1].x = 1e6f; s->intel[1].y = 1e6f; s->intel_holder[1] = -1;
}

/* the settings babel_plus sends once, after bs_start */
static inline void bw_settings(bs_sim *s, const int steps[2])
{
	static char t[16384];
	int team, k, len;

	bw_say(s, "edit=dig");
	bw_say(s, "zone=206 240 305 271; 205 239 306 272 z 1 1 nobuild; 128 240 225 271 nodig team 1; "
	          "128 240 225 271 nobuild team 2; 287 240 383 271 nodig team 2; 287 240 383 271 nobuild team 1");
	for (team = 1; team <= 2; team++) {
		len = snprintf(t, sizeof t, "blueprint.stair@%d=", team);
		for (k = steps[team - 1] - 1; k >= 0 && len < (int)sizeof t - 40; k--)
			len += snprintf(t + len, sizeof t - (size_t)len, "%d %d %d; %d %d %d; ", bw_step_x(team, k), BW_ROW, 3 + k,
			                bw_step_x(team, k), BW_ROW, 2 + k);
		bs_set(s, BL_NO_PLAYER, t);
		bw_say(s, "place.platform_edge@%d=%.2f 256.50 -1.25", team, team == 1 ? 206.5 : 305.5);
		bw_say(s, "place.platform_watch@%d=%.2f 256.50 -1.25", team, team == 1 ? 304.5 : 207.5);
		bw_say(s, "place.stair_foot@%d=%.2f %.2f %.2f", team, bw_step_x(team, steps[team - 1] - 1) + 0.5, BW_ROW + 0.5,
		       (double)(3 + steps[team - 1]) - 2.25);
	}
	bw_say(s, "place.intel_home=256.50 256.50 -1.25");
	bw_say(s, "tree=babel");
}

/* what babel_plus tells the bots once a second: the stairs as they are,
 * the intel where it is */
static inline void bw_tell(bs_sim *s, const int steps[2])
{
	int team;

	for (team = 1; team <= 2; team++) {
		int top = bw_top(s, team, steps[team - 1]), them = 3 - team;
		int whole = top == 0;

		if (top >= 0)
			bw_say(s, "place.stair_top@%d=%.2f %.2f %.2f", team, bw_step_x(team, top) + 0.5, BW_ROW + 0.5, (double)(2 + top) - 2.25);
		bw_say(s, "fact.stair_done@%d=%d", team, whole);
		bw_say(s, "fact.stair_high@%d=%.2f", team, top < 0 ? 0.0 : 1.0 - (double)top / steps[team - 1]);
		bw_say(s, "fact.breach@%d=1", team);
		bw_say(s, "place.breach@%d=%.2f %.2f %.2f", team, bw_step_x(them, steps[them - 1] / 2) + 0.5, BW_ROW + 0.5,
		       (double)(2 + steps[them - 1] / 2) + 0.5);
	}
	if (s->intel_holder[0] >= 0)
		bw_say(s, "place.intel=pid %d", s->intel_holder[0]);
	else
		bw_say(s, "place.intel=%.2f %.2f %.2f", s->intel[0].x, s->intel[0].y, s->intel[0].z - 2.25);
}

#endif
