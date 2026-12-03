/* babel_world.h -- babel as babel_plus lays it, on the simulated server
 * (brain_sim.h), for the tests that play it whole (perf_test,
 * babel_up_test, babel_game_test).
 *
 * A generated terrain of hills (no map is in the repository); babel's
 * platform at z 1 over columns 206..305 x 240..271; its zones (the
 * platform's columns, its no-build ring one voxel round it on its layer,
 * each tower area's rules); routes that dig (edit=dig); each team's
 * stairs as blueprints -- the straight ones lib_stairs lays, step k at
 * (205 - k, row, 2 + k) for team 1 and (306 + k, ...) for team 2, each
 * step and its riser, bottom first, down to the ground: the FIRST on row
 * 255, what WIDENS it beside it on 256, and the SECOND a team of six bots
 * or more gets, on 253 (the rows of every live run's log, 20 a team) --,
 * the first built already if asked; and what babel_plus tells the bots
 * once a second: the places (the platform's edges, the best stair's top
 * and foot, the middle of what stands of the other team's best, the intel
 * and its home) and the facts (a stair whole -- any of them --, how high
 * the best, something left to widen, worth breaking). Not here:
 * stairs_wanted (a leader's extra stair after a cut), and the breach is
 * the middle of what stands, not the longest stretch nothing holds. One intel, on the platform's middle, carried
 * home to the carrier's own tent (s->one_intel). And what the server
 * REFUSES (bw_may_edit): nobody breaks the platform, a grenade by it does
 * nothing, nobody digs in his own tower area or builds in the other's --
 * the platform floats: one voxel out of it and the collapse takes it all
 * (it did, until 2026-12-03: whole games with nothing to climb onto). */
#ifndef BABEL_WORLD_H
#define BABEL_WORLD_H
#include "brain_sim.h"
#include <stdarg.h>

enum { BW_G = 56, BW_ROW = 255, BW_WIDE = 256, BW_ROW2 = 253 };

/* each team's stairs, by [team - 1][0: the first, 1: the second]: how many
 * steps (bw_steps) */
typedef struct { int n[2][2]; } bw_stairs;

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
static inline int bw_row(int which) { return which ? BW_ROW2 : BW_ROW; }

/* a stair's steps: k = 0 (its top, a voxel under the platform's level,
 * beside the ring) down to the last whose riser stands on the ground */
static inline int bw_steps(const bs_sim *s, int team, int row)
{
	int k;

	for (k = 0; k < 60; k++)
		if (bc_map_solid(s->truth, bw_step_x(team, k), row, 2 + k)) break;
	return k;
}

/* a stair's top as it stands: the highest step with every one under it
 * there (-1: none) */
static inline int bw_top(const bs_sim *s, int team, int row, int steps)
{
	int k;

	for (k = steps - 1; k >= 0; k--)
		if (!bc_map_solid(s->truth, bw_step_x(team, k), row, 2 + k)) return k + 1 < steps ? k + 1 : -1;
	return 0;
}

/* how many of its steps stand */
static inline int bw_built(const bs_sim *s, int team, int row, int steps)
{
	int k, n = 0;

	for (k = 0; k < steps; k++) n += bc_map_solid(s->truth, bw_step_x(team, k), row, 2 + k);
	return n;
}

/* the team's best stair, the further up, its first on a tie (babel_plus's
 * team_state): 0 or 1 */
static inline int bw_best(const bs_sim *s, int team, const bw_stairs *st)
{
	const int *n = st->n[team - 1];

	return bw_built(s, team, BW_ROW2, n[1]) * n[0] > bw_built(s, team, BW_ROW, n[0]) * n[1];
}

/* what babel refuses (upstream's babel.lua, legal_pos; babel_plus.lua,
 * may_edit_block): platform 206..305 x 240..271 at z 1, the tower areas
 * of babel_protect_zones */
static inline int bw_may_edit(bs_sim *s, int by, int x, int y, int z, int action)
{
	static const int area[2][2] = { { 128, 225 }, { 287, 383 } };
	int team = by >= 0 && by < BL_MAX_PLAYERS && s->p[by].used ? s->p[by].team : 0, t;
	int on = x >= 206 && x <= 305 && y >= 240 && y <= 271;
	int by_it = x >= 205 && x <= 306 && y >= 239 && y <= 272;
	int corner = (x == 205 || x == 306) && (y == 239 || y == 272);

	if (action == BL_B_GRENADE) return !(by_it && z <= 2);
	if (action == BL_B_SPADE) return !(on && z <= 2);
	if (action == BL_B_BUILD && ((z == 1 && by_it && !corner) || (on && z <= 2))) return 0;
	if (action == BL_B_DESTROY && on && z == 1) return 0;
	for (t = 1; t <= 2; t++)
		if ((action == BL_B_BUILD ? team != t : team == t || !team) && x >= area[t - 1][0] && x <= area[t - 1][1] && y >= 240 && y <= 271)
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

/* the world, before bs_start: the platform, and each first stair (built,
 * or not); `st` gets the stairs' steps */
static inline void bw_lay(bs_sim *s, int built, bw_stairs *st)
{
	int t, k, w;

	s->have_tents = 1;
	s->tent[0].x = 150.5f; s->tent[0].y = 256.5f;
	s->tent[0].z = (float)bc_map_floor_at_or_below(s->truth, 150, 256, 0) - 2.25f;
	s->tent[1].x = 361.5f; s->tent[1].y = 256.5f;
	s->tent[1].z = (float)bc_map_floor_at_or_below(s->truth, 361, 256, 0) - 2.25f;
	for (t = 1; t <= 2; t++) {
		for (w = 0; w < 2; w++) st->n[t - 1][w] = bw_steps(s, t, bw_row(w));
		for (k = 0; built && k < st->n[t - 1][0]; k++)
			bs_box(s, bw_step_x(t, k), BW_ROW, 2 + k, bw_step_x(t, k), BW_ROW, 3 + k, 1);
	}
	bs_box(s, 206, 240, 1, 305, 271, 1, 1);              /* the platform */
	s->may_edit = bw_may_edit;
	s->ctf = 1;
	s->one_intel = 1;
	s->intel_zone[0][0] = 256; s->intel_zone[0][1] = 256; s->intel_zone[0][2] = 256; s->intel_zone[0][3] = 256;
	bs_intel_home(s, 0);
	s->intel[1].x = 1e6f; s->intel[1].y = 1e6f; s->intel_holder[1] = -1;
}

/* a straight band on a row, bottom first: each step's riser, then it
 * (lib_stairs, band) -- what is solid already is built */
static inline void bw_say_band(bs_sim *s, const char *name, int team, int row, int steps)
{
	static char t[16384];
	int k, len = snprintf(t, sizeof t, "blueprint.%s@%d=", name, team);

	for (k = steps - 1; k >= 0 && len < (int)sizeof t - 40; k--)
		len += snprintf(t + len, sizeof t - (size_t)len, "%d %d %d; %d %d %d; ", bw_step_x(team, k), row, 3 + k,
		                bw_step_x(team, k), row, 2 + k);
	bs_set(s, BL_NO_PLAYER, t);
}

/* the settings babel_plus sends once, after bs_start */
static inline void bw_settings(bs_sim *s, const bw_stairs *st)
{
	int team;

	bw_say(s, "edit=dig");
	bw_say(s, "zone=206 240 305 271; 205 239 306 272 z 1 1 nobuild; 128 240 225 271 nodig team 1; "
	          "128 240 225 271 nobuild team 2; 287 240 383 271 nodig team 2; 287 240 383 271 nobuild team 1");
	for (team = 1; team <= 2; team++) {
		bw_say_band(s, "stair", team, BW_ROW, st->n[team - 1][0]);
		bw_say_band(s, "stair2", team, BW_ROW2, st->n[team - 1][1]);
		bw_say_band(s, "widen", team, BW_WIDE, st->n[team - 1][0]);
		bw_say(s, "place.platform_edge@%d=%.2f 256.50 -1.25", team, team == 1 ? 206.5 : 305.5);
		bw_say(s, "place.platform_watch@%d=%.2f 256.50 -1.25", team, team == 1 ? 304.5 : 207.5);
	}
	bw_say(s, "place.intel_home=256.50 256.50 -1.25");
	bw_say(s, "tree=babel");
}

/* what babel_plus tells the bots once a second: the stairs as they are,
 * the intel where it is */
static inline void bw_tell(bs_sim *s, const bw_stairs *st)
{
	int team, k;

	for (team = 1; team <= 2; team++) {
		const int *n = st->n[team - 1];
		int w = bw_best(s, team, st), row = bw_row(w), top = bw_top(s, team, row, n[w]);
		int them = 3 - team, tw = bw_best(s, them, st), tn = st->n[them - 1][tw], ttop = bw_top(s, them, bw_row(tw), tn);
		int whole = bw_built(s, team, BW_ROW, n[0]) == n[0] || bw_built(s, team, BW_ROW2, n[1]) == n[1];
		int mid = ttop < 0 ? tn - 1 : (ttop + tn - 1) / 2, widen = 0;

		for (k = 0; k < n[0] && !widen; k++)
			widen = !bc_map_solid(s->truth, bw_step_x(team, k), BW_WIDE, 2 + k) ||
			        !bc_map_solid(s->truth, bw_step_x(team, k), BW_WIDE, 3 + k);
		bw_say(s, "place.stair_foot@%d=%.2f %.2f %.2f", team, bw_step_x(team, n[w] - 1) + 0.5, row + 0.5,
		       (double)(3 + n[w]) - 2.25);
		if (top >= 0)
			bw_say(s, "place.stair_top@%d=%.2f %.2f %.2f", team, bw_step_x(team, top) + 0.5, row + 0.5, (double)(2 + top) - 2.25);
		else    /* nothing of it yet: its foot */
			bw_say(s, "place.stair_top@%d=%.2f %.2f %.2f", team, bw_step_x(team, n[w] - 1) + 0.5, row + 0.5,
			       (double)(3 + n[w]) - 2.25);
		bw_say(s, "fact.stair_done@%d=%d", team, whole);
		bw_say(s, "fact.stair_high@%d=%.2f", team, (double)bw_built(s, team, row, n[w]) / n[w]);
		bw_say(s, "fact.widen@%d=%d", team, widen);
		bw_say(s, "fact.breach@%d=%d", team, bw_built(s, them, bw_row(tw), tn) >= 3);
		bw_say(s, "place.breach@%d=%.2f %.2f %.2f", team, bw_step_x(them, mid) + 0.5, bw_row(tw) + 0.5, (double)(2 + mid) + 0.5);
	}
	if (s->intel_holder[0] >= 0)
		bw_say(s, "place.intel=pid %d", s->intel_holder[0]);
	else
		bw_say(s, "place.intel=%.2f %.2f %.2f", s->intel[0].x, s->intel[0].y, s->intel[0].z - 2.25);
}

#endif
