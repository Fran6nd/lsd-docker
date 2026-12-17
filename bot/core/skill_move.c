/* skill_move.c -- Going somewhere: one goal, the shared planner, the follower
 * Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
 *
 * See skills.h (who owns the head) and nav.h (what the follower
 * promises). What this file adds to nav:
 *
 *  - ONE GOAL A BOT. A skill asks to be somewhere (bc_move_to); asking
 *    again for the same place costs nothing. A new place means a new
 *    plan, and while that waits its turn the old route is walked on if
 *    it leads nearly there (a chase), else the bot brakes.
 *  - THE SEARCHES ARE LENT. The engine has a few (6 MiB each); a bot
 *    holds one only while its plan runs. Who gets expansions first is
 *    who has waited longest (bc_movers_plan).
 *  - ONE SEARCH FOR A TEAM GOING THE SAME WAY (routes.h): before a bot is
 *    lent a search, the route board is asked -- a team-mate's fresh route
 *    to the same goal from near here is joined by a local search onto it;
 *    a team-mate's search for it under way is waited on; else the bot's
 *    own search is a claim, and what it finds goes up for the others.
 *  - WHAT THE FOLLOWER SAYS IS OBEYED AS nav.h PRESCRIBES: a failed step
 *    goes in the shared failure memory (30 s) and the route is planned
 *    again from where the body is; a refused edit protects the voxel,
 *    and twice refused the bot stops editing for a minute (aosbot gave
 *    up digging after a run of refusals: each one costs three seconds);
 *    a stale route or a body off it are planned again.
 *  - EDITS GO THROUGH THE SERVER'S CHECKS (lib_botlink do_block): the
 *    spade in hand to dig and the blocks to build, within 5 of the eye,
 *    never faster than it allows (0.25 s a dig, 0.1 s a block, 0.5 s a
 *    line) -- and slower by level, aosbot's cadence: a dig every 0.70 s
 *    at level 1 down to 0.30, a block every 0.85 down to 0.55. A straight
 *    run of single-block bridge steps whose far end touches something
 *    goes as ONE line (the server wants both ends attached).
 *  - A goal that cannot be reached is left alone for 5 s (aosbot): the
 *    search that proves it is the most expensive there is.
 *  - SHUT IN. A bot in a place with no way out of it (a closed cube, a pit)
 *    found no way to one goal, was given another by its tree, found no
 *    way to that, and so on: a search to the end every few seconds, for
 *    ever, and the bot standing meanwhile (CubeMaze: 240 of 1251 plans,
 *    one bot idle a minute). Now: three searches in a row that find no way
 *    (to whatever goals, within BC_UNREACH_SECS -- 30 s, the team's memory of a
 *    goal with no way -- no route found between) and the bot
 *    is SHUT IN for 15 s: bc_move_to answers FAILED without a search, and
 *    the engine has it pace and look about where it is (engine.c, decide).
 *    Then one search is let through; if that finds no way it is shut in
 *    again. So: at most about 4 searches a minute from a shut-in bot. With
 *    digging allowed the searches find a way (they dig) and none of this
 *    happens. A goal where it stands is ARRIVED while shut in (hold and
 *    camp work), and the condition `stranded` tells the tree, which decides
 *    what a bot with nowhere to go does (2026-11-25: hold and watch, shoot
 *    from there); the engine's pacing is only for a tree that says nothing.
 *  - NEVER A LOOP (nav.h). Another route to the SAME goal is started with
 *    bc_nav_follow_again, so the follower can count what it has reported
 *    for that goal; when it answers GIVE_UP the goal FAILS, and is
 *    remembered as given up for 20 s (the last four such goals), so the
 *    tree picks something else and does not come straight back.
 */
#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "brain.h"
#include "lsd_core.h"

static const double FAIL_TTL = 30.0;
static const double UNREACHABLE_SECS = 5.0;
static const double GIVE_UP_SECS = 20.0;

void bc_body_of(const bl_player *p, bc_body *body)
{
	memset(body, 0, sizeof *body);
	body->pos.x = p->pos.x; body->pos.y = p->pos.y; body->pos.z = p->pos.z;
	body->vel.x = p->vel.x; body->vel.y = p->vel.y; body->vel.z = p->vel.z;
	body->keys = p->keys;
	if (p->flags & BL_F_CROUCH) body->keys |= BC_K_CROUCH;
	else body->keys &= (uint8_t)~BC_K_CROUCH;
	body->airborne = (p->flags & BL_F_AIRBORNE) != 0;
	body->wade = (p->flags & BL_F_WADING) != 0;
	body->scoped = (p->flags & BL_F_SCOPED) != 0 && p->tool == BL_TOOL_GUN;
}

void bc_mover_reset(bc_bot *b)
{
	bc_engine_search_release(b->e, b);
	b->mv.state = BC_MV_IDLE;
	b->mv.has_route = 0;
	b->mv.goal_set = 0;
	b->mv.noway = 0;
	b->mv.shut_until = b->mv.stranded_until = 0.0;
	b->mv.out = 0;
	b->mv.nocap = 0;
	b->mv.again = 0;
	b->mv.gave_n = 0;
	memset(b->mv.gave_until, 0, sizeof b->mv.gave_until);
	b->mv.partial_tries = b->mv.restarts = 0;
	b->mv.braking = 0;
	b->mv.refusals = 0;
	b->mv.retry_at = b->mv.edit_at = b->mv.noedit_until = b->mv.tool_grace = 0.0;
	b->mv.edit_tool = BL_TOOL_GUN;
	b->mv.search = -1;
	b->mv.join = 0;
	b->mv.solo = 0;
	memset(&b->mv.cmd, 0, sizeof b->mv.cmd);
}

void bc_move_stop(bc_bot *b)
{
	/* The route is kept: a skill that is asked again next decision (a
	 * pick that chose the same thing) goes on without a new plan. It is
	 * dropped by the next different goal. */
	b->wish.move = BC_MOVE_NONE;
}

static void replan(bc_bot *b, int brake)
{
	bc_engine *e = b->e;

	bc_engine_search_release(e, b);
	b->mv.state = BC_MV_PLANNING;
	b->mv.plan_since = e->now;
	b->mv.has_route = 0;
	b->mv.braking = (uint8_t)brake;
	b->mv.again = 1;
	e->stats.replans++;
}

static int move_to(bc_bot *b, bl_vec3 pos, float radius, int raw, int out);

/* A NO-WAY, counted toward SHUT IN: a search that found none -- or the
 * team's memory that there is none from about here (bc_unreach_until),
 * which is the same proof without the search (2026-12-09, babel: a man on
 * a perch with no way off asked for stand after stand, each answered from
 * that memory, for 63 s; never counted, he was never stranded, and his
 * tree's `stranded` never chose) */
static void no_way_counted(bc_bot *b)
{
	bc_engine *e = b->e;
	bc_mover *mv = &b->mv;

	if (e->now - mv->noway_at > BC_UNREACH_SECS) mv->noway = 0;     /* (as long as the team remembers one) */
	mv->noway_at = e->now;
	if (++mv->noway >= 3) {
		mv->noway = 2;          /* the next one that fails shuts it in again */
		/* shut in again while still stranded: twice as long */
		mv->shut_until = e->now + (e->now < mv->stranded_until ? 30.0 : 15.0);
		mv->stranded_until = e->now + 45.0;
		e->stats.shut_in++;
	}
}

int bc_move_to(bc_bot *b, bl_vec3 pos, float radius)
{
	return move_to(b, pos, radius, 0, 0);
}

/* The place's own column and floor (the voxel under an eye at `pos`),
 * not the nearest place to stand to it: a floor that is not there yet,
 * for a route that builds it (build_at). */
int bc_move_to_raw(bc_bot *b, bl_vec3 pos, float radius)
{
	return move_to(b, pos, radius, 1, 0);
}

/* ...and that floor laid by this move itself, if it is not there, whatever
 * the routes may do (`edit`): the floor is the word's, as a block it puts
 * (build_part's next part, build_perch's next step); nothing else is
 * built on the way, whatever `edit` allows */
int bc_move_onto(bc_bot *b, bl_vec3 pos)
{
	return move_to(b, pos, 0.0f, 2, 0);
}

int bc_move_out(bc_bot *b, bl_vec3 pos, float radius)
{
	return move_to(b, pos, radius, 0, 1);
}

int bc_move_getting_out(const bc_bot *b)
{
	const bc_mover *mv = &b->mv;
	int i;

	if (!mv->out || !mv->goal_set)
		return 0;
	if (mv->state == BC_MV_PLANNING)
		return 1;
	if (mv->state != BC_MV_FOLLOWING || !mv->has_route)
		return 0;
	for (i = mv->cmd.step < 0 ? 0 : mv->cmd.step; i < mv->route.n; i++)
		if (mv->route.steps[i].kind == BC_NAV_DIG || mv->route.steps[i].kind == BC_NAV_BUILD || mv->route.steps[i].kind == BC_NAV_PILLAR)
			return 1;
	return 0;
}

/* CROWDS (NAV-STATUS (todo 4): nav is per bot and knows nothing of other
 * bodies). Two bodies are in each other when their boxes overlap: less
 * than a body's width (0.9) apart across, on one floor. */
static const float BODY_W = 0.9f;

static int mate_body_near(const bc_bot *b, bl_vec3 at, float within)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	int i;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bl_player *p = &e->w.players[i];
		float dx = p->pos.x - at.x, dy = p->pos.y - at.y;

		if (i == b->pid || p->state != BL_ALIVE || p->team != me->team || fabsf(p->pos.z - at.z) >= 1.5f)
			continue;
		if (dx * dx + dy * dy < within * within)
			return 1;
	}
	return 0;
}

int bc_crowd_away(const bc_bot *b, float *mx, float *my)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	float ax = 0.0f, ay = 0.0f, l;
	int i, n = 0, k;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bl_player *p = &e->w.players[i];
		float dx = me->pos.x - p->pos.x, dy = me->pos.y - p->pos.y, d2 = dx * dx + dy * dy;

		if (i == b->pid || p->state != BL_ALIVE || p->team != me->team || fabsf(p->pos.z - me->pos.z) >= 1.5f ||
		    d2 >= BODY_W * BODY_W)
			continue;
		n++;
		if (d2 > 1e-6f) {
			ax += dx / sqrtf(d2);
			ay += dy / sqrtf(d2);
		}
	}
	if (!n)
		return 0;
	l = sqrtf(ax * ax + ay * ay);
	if (l < 1e-3f) {
		/* in the very same place: each its own way, by who it is */
		float a = (float)b->pid * 2.3999632f;

		ax = cosf(a); ay = sinf(a); l = 1.0f;
	}
	ax /= l; ay /= l;
	/* that way, or a quarter round either side: wherever it is safe */
	for (k = 0; k < 3; k++) {
		float rx = k == 0 ? ax : k == 1 ? -ay : ay, ry = k == 0 ? ay : k == 1 ? ax : -ax;

		if (bc_walk_safe(b, rx, ry)) {
			*mx = rx; *my = ry;
			return 1;
		}
	}
	return 0;
}

/* ENCLOSED: the body stands where a body has no room -- a notch two
 * high, crouched; a corner of a tunnel with a voxel in its head (babel's
 * spawns at the foot of a sea cliff, 2026-11-26: bots held there for ten
 * minutes, the planner finding no start or the wrong one). A player digs
 * the voxel over his head, or in his way, and stands. So does the bot,
 * before any route: the solid voxels of the three over its floor, in its
 * own column, dug one at a time with the spade, from the top -- what it
 * sees from inside (its face toward the eye: lib_botlink's rule), where
 * the team may dig. 1 while it digs (the caller waits), 0 standing room
 * or nothing it may dig. */
static int dig_out(bc_bot *b)
{
	bc_engine *e = b->e;
	bc_mover *mv = &b->mv;
	const bl_player *me = bc_me(b);
	bc_body body;
	bc_nav_node floor;
	int x, y, z, dig = e->may_dig, team = me->team;
	float eye[3];

	if (b->edit >= 0)
		dig = b->edit & 1;
	/* (on a route it is the route's to say where a body crouches: a
	 * passage two high is walked crouched, not dug) */
	if (!dig || e->now < mv->noedit_until || !e->have_map || mv->has_route || mv->state == BC_MV_FOLLOWING)
		return 0;
	bc_body_of(me, &body);
	if (body.airborne)
		return 0;
	x = (int)floorf(me->pos.x); y = (int)floorf(me->pos.y);
	floor.x = (int16_t)x; floor.y = (int16_t)y;
	floor.z = (int16_t)bc_map_floor_at_or_below(e->map, x, y, (int)floorf(bc_body_feet(&body) + 0.1f));
	if (floor.z >= BC_MAP_WATER_Z || floor.z < 3)
		return 0;
	for (z = floor.z - 3; z < floor.z; z++) {
		if (!bc_map_solid(e->map, x, y, z))
			continue;
		if (z < 1 || bc_nav_protect_has(&e->protect, x, y, z))
			return 0;

		if (bc_nav_zoned(e->zones, e->nzones, team, x, y, z, 1))
			return 0;
		eye[0] = me->pos.x; eye[1] = me->pos.y; eye[2] = me->pos.z;
		if (!bc_nav_sees_edit_from(e->map, floor, eye, x, y, z, 0))
			return 0;
		/* not out through what holds the team's structure up (brain.h, A
		 * DIG): the way out is then the routes' -- crouched, or a step
		 * aside, as a player gets out from under his own stair */
		if (bc_dig_drops_team(b, x, y, z))
			return 0;
		b->wish.move = BC_MOVE_NONE;
		b->wish.tool = BL_TOOL_SPADE;
		b->wish.look = BC_LOOK_POINT;
		b->wish.look_at.x = (float)x + 0.5f; b->wish.look_at.y = (float)y + 0.5f; b->wish.look_at.z = (float)z + 0.5f;
		if (me->tool == BL_TOOL_SPADE && e->now >= mv->edit_at && bc_send_dig(b, x, y, z, 1, BC_DIG_KEEP))
			mv->edit_at = e->now + 0.4;
		return 1;
	}
	return 0;
}

static int move_to(bc_bot *b, bl_vec3 pos, float radius, int raw, int out)
{
	bc_engine *e = b->e;
	bc_mover *mv = &b->mv;
	bc_nav_node n;
	int r = (int)(radius + 0.5f);

	b->wish.move = BC_MOVE_GOTO;
	b->wish.goal = pos;
	b->wish.radius = radius;
	if (!e->have_map)
		return BC_MV_FAILED;
	{
		/* where it stands is reached, without a search (`hold self`
		 * asked a plan of nothing every few seconds, and a plan that
		 * finds the way told a shut-in bot it was free again) -- and while
		 * shut in, nothing farther is asked for */
		const bl_player *me = bc_me(b);
		float dx = pos.x - me->pos.x, dy = pos.y - me->pos.y;
		bc_body body;

		bc_body_of(me, &body);
		/* an exact goal (raw) is that floor, not one a voxel off it: a
		 * pillar's next block is one up from where the body stands. (The
		 * floor under its FEET: a crouched body's eye is 0.9 lower, and one
		 * crouched at its goal was told it was a floor off it, for ever) */
		if (dx * dx + dy * dy <= (radius + 0.75f) * (radius + 0.75f) &&
		    (raw ? (int)floorf(pos.z + 2.25f + 0.5f) == (int)floorf(bc_body_feet(&body) + 0.5f)
		         : fabsf(pos.z - me->pos.z) < 1.5f) &&
		    !(mv->goal_set && mv->state == BC_MV_FOLLOWING))
			return BC_MV_ARRIVED;
		/* no room to stand where it is: out of it first */
		if (dig_out(b)) {
			b->wish.goal = pos;
			return BC_MV_PLANNING;
		}
		/* a place a team-mate stands on is reached beside him (a body's
		 * width more): two do not stand in one another, and the one
		 * stepped aside does not come back into him (an exact goal is
		 * that floor: not so) */
		if (!raw && dx * dx + dy * dy <= (radius + 0.75f + BODY_W) * (radius + 0.75f + BODY_W) &&
		    fabsf(pos.z - me->pos.z) < 1.5f && mate_body_near(b, pos, radius + 0.75f) &&
		    !(mv->goal_set && mv->state == BC_MV_FOLLOWING))
			return BC_MV_ARRIVED;
		/* shut in: no search over the map. A goal within the reach of one
		 * move (BC_NAV_JUMP_DMAX columns) is still asked for, by a LOCAL
		 * search (fill_policy: policy.scope) whose cost is bounded by what
		 * is round the body -- a stranded bot building its way out a block
		 * at a time (build_perch) */
		if (!out && e->now < mv->shut_until && (fabsf(dx) > (float)BC_NAV_JUMP_DMAX || fabsf(dy) > (float)BC_NAV_JUMP_DMAX))
			return BC_MV_FAILED;
	}
	if (raw) {
		n.x = (int16_t)floorf(pos.x); n.y = (int16_t)floorf(pos.y); n.z = (int16_t)floorf(pos.z + 2.25f + 0.5f);
		if (!bc_map_in(n.x, n.y, n.z))
			return BC_MV_FAILED;
	} else if (!bc_nav_snap(e->map, (int)floorf(pos.x), (int)floorf(pos.y),
	                        (int)floorf(pos.z + 2.25f + 0.5f), 3, &n)) {
		return BC_MV_FAILED;
	}
	if (mv->goal_set && mv->goal.x == n.x && mv->goal.y == n.y && mv->goal.z == n.z &&
	    mv->radius == r && mv->exact == raw && mv->out == out) {
		if (mv->state == BC_MV_FAILED && e->now >= mv->retry_at) {
			/* asked for again: not if the team still knows there is no way */
			const bl_player *me = bc_me(b);
			bc_nav_node from;
			double until;

			from.x = (int16_t)floorf(me->pos.x); from.y = (int16_t)floorf(me->pos.y);
			from.z = (int16_t)floorf(me->pos.z + 2.75f);
			until = out ? 0.0 : bc_unreach_until(b, from, n, raw);
			if (until > e->now) {
				mv->retry_at = until;
				no_way_counted(b);
				return BC_MV_FAILED;
			}
			mv->state = BC_MV_PLANNING;
			mv->plan_since = e->now;
			mv->partial_tries = 0;
		} else if (mv->state == BC_MV_IDLE || (raw && mv->state == BC_MV_ARRIVED)) {
			/* (an exact goal reached, and the body is not on that floor
			 * now -- it was not "at hand" above: hopped out of the hole it
			 * dug, pushed off: there again, not "arrived" for ever) */
			mv->state = BC_MV_PLANNING;
			mv->plan_since = e->now;
		}
		return mv->state;
	}
	/* a new place */
	{
		int dx = mv->goal.x - n.x, dy = mv->goal.y - n.y, i;
		int near = mv->goal_set && dx * dx + dy * dy <= 12 * 12;

		for (i = 0; i < 4; i++)
			if (e->now < mv->gave_until[i] && abs(mv->gave[i].x - n.x) <= 2 &&
			    abs(mv->gave[i].y - n.y) <= 2 && abs(mv->gave[i].z - n.z) <= 2) {
				bc_engine_search_release(e, b);
				mv->goal = n;
				mv->radius = (int16_t)r;
				mv->goal_set = 1;
				mv->has_route = 0;
				mv->state = BC_MV_FAILED;
				mv->retry_at = mv->gave_until[i];
				return BC_MV_FAILED;
			}

		{
			/* a goal the team found no way to from about here: not planned again */
			const bl_player *me = bc_me(b);
			bc_nav_node from;
			double until;

			from.x = (int16_t)floorf(me->pos.x); from.y = (int16_t)floorf(me->pos.y);
			from.z = (int16_t)floorf(me->pos.z + 2.75f);
			/* (what it knows is of ways WITHOUT the edits a way out may make) */
			until = out ? 0.0 : bc_unreach_until(b, from, n, raw);
			if (until > e->now) {
				bc_engine_search_release(e, b);
				mv->goal = n;
				mv->radius = (int16_t)r;
				mv->goal_set = 1;
				mv->has_route = 0;
				mv->state = BC_MV_FAILED;
				mv->retry_at = until;
				no_way_counted(b);
				return BC_MV_FAILED;
			}
		}
		bc_engine_search_release(e, b);
		if (!near)
			mv->has_route = 0;
		mv->exact = (uint8_t)raw;
		mv->out = (uint8_t)out;
		mv->goal = n;
		mv->radius = (int16_t)r;
		mv->goal_set = 1;
		mv->state = BC_MV_PLANNING;
		mv->plan_since = e->now;
		mv->partial_tries = mv->restarts = 0;
		mv->braking = 0;
		mv->again = 0;
		mv->nocap = 0;
		mv->solo = 0;
	}
	return mv->state;
}

void bc_move_replan(bc_bot *b)
{
	bc_mover *mv = &b->mv;

	if (!mv->goal_set || mv->state != BC_MV_FOLLOWING)
		return;
	bc_engine_search_release(b->e, b);
	mv->state = BC_MV_PLANNING;     /* has_route stays: it walks on meanwhile */
	mv->plan_since = b->e->now;
	mv->again = 1;
	mv->braking = 0;
}

/* --- PLAN -------------------------------------------------------------- */

/* A HELD DIG: a dig of a route's the rule of digs held (bc_send_dig: it
 * would take down what the team built, or a team-mate's floor) is a way
 * that is not there. The step fails at once, and the team's routes keep
 * off that voxel for a while (policy.held): with no other way the search
 * finds none, and the no-ways count to shut in, as for any (2026-12-09,
 * babel: a man whose every route began with such a dig, his tree asking
 * again every half second, re-planned it for 30 s -- the follower's count
 * of a refused edit, 180 ticks, never reached, and the voxel kept out of
 * e->protect on purpose). The structure changes: what is held is forgotten
 * HELD_SECS after the first of it, all at once. */
#define HELD_SECS 20.0

static const bc_nav_protect *held_digs(bc_engine *e, int team)
{
	if (e->held_at[team - 1] > 0.0 && e->now - e->held_at[team - 1] > HELD_SECS) {
		bc_nav_protect_clear(&e->held[team - 1]);
		e->held_at[team - 1] = 0.0;
	}
	return &e->held[team - 1];
}

static void dig_held(bc_bot *b, int x, int y, int z)
{
	bc_engine *e = b->e;
	int team = bc_me(b)->team;

	if (team < 1 || team > 2)
		return;
	held_digs(e, team);
	if (e->held_at[team - 1] <= 0.0)
		e->held_at[team - 1] = e->now;
	bc_nav_protect_add(&e->held[team - 1], x, y, z);
}

/* The policy a search for b would be made under, its dangers in `danger`.
 * Returns how many of them are the team's (the first ones; any after are
 * the bot's own). */
static int fill_policy(bc_bot *b, bc_nav_policy *p, bc_nav_danger *danger)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_level_row *lv = bc_level(b->level);
	int dig = e->may_dig, build = e->may_build, i, n = 0, team = me->team, team_n;

	bc_nav_policy_default(p);
	if (b->edit >= 0) {
		dig = b->edit & 1;
		build = (b->edit >> 1) & 1;
	}
	if (b->mv.out) {
		/* a way out (bc_move_out): building as a word's building goes
		 * (build_perch: the server's rules alone -- the zones and protected
		 * voxels below hold -- and a block to lay); digging as every
		 * route's, by `edit` (a server that says its bots' routes do not
		 * dig the map means a stranded man's too) */
		build = me->blocks > 0;
	}
	if (e->now < b->mv.noedit_until)
		dig = build = 0;
	if (b->mv.exact == 2) {
		/* a word stands on a floor it lays (bc_move_onto): that floor,
		 * and nothing else built on the way -- a structure is climbed
		 * as it goes up, not pillared beside (what the routes may
		 * otherwise build, `edit`, is for going somewhere) */
		build = 1;
		p->build_goal_only = 1;
	}
	p->may_dig = (uint8_t)dig;
	p->may_build = (uint8_t)build;
	/* water that hurts: nav prices it by the second, lets a body already
	 * in it out by the nearest bank, and never enters it when lethal */
	p->water_damage = e->water_damage;
	if (me->hp > 0 && me->hp < 100)
		p->water_damage = e->water_damage * 100.0f / (float)me->hp;     /* a hurt bot is more careful of it */
	p->water_lethal = (uint8_t)(e->water_damage >= 30.0f || (e->water_lethal && !(e->water_damage > 0.0f)));
	p->blocks = (uint8_t)(me->blocks < e->spend ? me->blocks : e->spend);
	/* aosbot's cadences (Dig.cpp), never under the server's */
	p->dig_secs = 0.70f - 0.40f * lv->dig;
	p->build_secs = 0.85f - 0.30f * lv->dig;
	p->h_weight = e->plan_greed;
	p->goal_exact_z = b->mv.exact != 0;
	/* shut in (bc_move_to): only a local search, bounded by what is round
	 * the body */
	if (e->now < b->mv.shut_until && !b->mv.out)
		p->scope = BC_NAV_JUMP_DMAX;
	/* OFF A ROOF: the goal far below and edits allowed -- the way down is
	 * dug or built, and a search that takes going down for free floods the
	 * whole roof first (nav.h, descent_secs: 33 000 to 75 000 expansions on
	 * real roofs, past the cap and the long search; with this, 500 to
	 * 21 500, and the route a few percent dearer at most) */
	if ((dig || build) && b->mv.goal.z - (int)floorf(me->pos.z + 2.75f) > BC_NAV_DZ_MAX)
		p->descent_secs = bc_nav_dig_down_secs(p);
	/* and up: a stair or a pillar to a floor far above (build_at) */
	if (build && (int)floorf(me->pos.z + 2.75f) - b->mv.goal.z > 2)
		p->ascent_secs = bc_nav_climb_secs(p);
	/* or, with no block to lay, a stair dug into the land: without its
	 * price the search tunnels level under the goal, all the land at that
	 * height before one step up (a plateau six high: past the cap) */
	else if (dig && (int)floorf(me->pos.z + 2.75f) - b->mv.goal.z > 2)
		p->ascent_secs = bc_nav_dig_up_secs(p);
	/* A WAY THROUGH WATER. Wading costs seven times what the heuristic
	 * takes a column for (the sprint), so a search for a way across water
	 * first looks at all the land it could have walked in that time: the
	 * whole island (measured on prisonbreakv1: 59 000 expansions a plan,
	 * 40 bots waiting on 3 plans a second). From the water or to it the
	 * search is therefore made greedy -- in the sea the straight way is
	 * the way -- and water is priced for what it is, slow, not also as
	 * "a body in water is a target" (0.5 s a column). */
	if (e->plan_greed > 1.0f &&
	    (bc_map_is_water(e->map, (int)floorf(me->pos.x), (int)floorf(me->pos.y)) ||
	     bc_map_is_water(e->map, b->mv.goal.x, b->mv.goal.y))) {
		p->water_secs = 0.15f;
		if (p->h_weight < 4.0f) p->h_weight = 4.0f;
	}
	/* (from land to land the sea keeps its full price: a way round by
	 * land is taken when there is one of about the same length) */
	p->zones = e->zones;
	p->nzones = e->nzones;
	p->team = (uint8_t)(team >= 1 && team <= 2 ? team : 0);
	p->protect = &e->protect;
	p->held = team >= 1 && team <= 2 ? held_digs(e, team) : NULL;
	if (team >= 1 && team <= 2) {
		/* the team's structures are built a part at a time, in order:
		 * routes do not lay them, nor dig them -- but the one part this
		 * route is to lay, the floor of its exact goal (build_part) */
		p->parts = bc_parts_for(e, team);
		if (b->mv.exact)
			p->parts_but = b->mv.goal;
	}
	p->fail = &e->fail;
	p->now = e->now;
	if (team >= 1 && team <= 2)
		for (i = 0; i < BC_DANGER_MAX; i++)
			if (e->now - e->danger_at[team - 1][i] < 35.0)   /* aosbot: 35 s */
				danger[n++] = e->danger[team - 1][i];
	team_n = n;
	if (b->flank.avoid_on)
		danger[n++] = b->flank.avoid;     /* a flank: not through the middle */
	for (i = 0; i < b->carry.n && i < BC_AVOID_MAX; i++)
		danger[n++] = b->carry.avoid[i];  /* a carrier: not past those men */
	p->danger = danger;
	p->ndanger = n;
	return team_n;
}

static void plan_done(bc_bot *b, int st)
{
	bc_engine *e = b->e;
	bc_mover *mv = &b->mv;
	int n = bc_nav_plan_route(e->search[mv->search], &mv->route);

	if (mv->join) {
		/* THE WAY ONTO A TEAM-MATE'S ROUTE (routes.h): with the rest of it,
		 * the bot's route -- as if its own search had found it */
		const bc_shared_route *r = bc_routes_get(&e->routes, mv->join);

		mv->join = 0;
		mv->pol.scope = 0;
		mv->pol.goal_exact_z = mv->exact != 0;
		bc_engine_search_release(e, b);
		if (st != BC_NAV_DONE || !r) {
			/* no way onto it (or it has gone): this goal is searched alone */
			e->stats.route_join_fails++;
			mv->solo = 1;
			mv->has_route = 0;  /* its route was the join's scratch */
			return;
		}
		bc_routes_splice(&mv->route, r, mv->join_step, e->map->rev);
		n = mv->route.n;
		st = r->reached ? BC_NAV_DONE : BC_NAV_MORE;
		e->stats.route_joins++;
	} else {
		int s = mv->search;

		e->stats.plans++;
		/* under a claim: put up for the team -- a route, or a capped
		 * search's partial one (routes.h) */
		if (e->search_claim[s] && n > 0 && (st == BC_NAV_DONE || (st == BC_NAV_MORE && !mv->nocap))) {
			bc_routes_publish(&e->routes, &e->search_key[s], &mv->route, st == BC_NAV_DONE, e->now);
			e->stats.routes_published++;
		}
		bc_engine_search_release(e, b);
	}
	if (st == BC_NAV_DONE) {
		mv->noway = 0;
		if (n > 0) {
			/* a way somewhere far: not stranded (a step across its own
			 * roof, or the room it is shut in, is no way out) */
			int dx = mv->route.steps[n - 1].to.x - mv->plan_from.x, dy = mv->route.steps[n - 1].to.y - mv->plan_from.y;

			if (dx * dx + dy * dy > 30 * 30 || abs(mv->route.steps[n - 1].to.z - mv->plan_from.z) > BC_NAV_DZ_MAX) {
				mv->stranded_until = 0.0;
				/* a way out found: not shut in either (bc_move_getting_out
				 * holds `stranded` while its edits are ahead) */
				if (mv->out) mv->shut_until = 0.0;
			}
		}
		/* where it stands -- but an exact goal is that very floor, and a
		 * body held a voxel over it by a corner of the next column (the
		 * floor dug out from under it) is not on it: the empty route is
		 * followed, and the follower takes it off the corner and down */
		if (n == 0 && !mv->exact) {
			mv->state = BC_MV_ARRIVED;
			mv->has_route = 0;
			return;
		}
	} else {
		/* no way found -- or (st still MORE) the search was stopped at its
		 * cap: the route leads to the nearest place it reached. A capped
		 * one is walked, and planned on from its end, as long as each
		 * brings the bot nearer; a proven dead end, twice. */
		int capped = st == BC_NAV_MORE;
		float d = 1e9f;

		if (n > 0) {
			float dx = (float)(mv->route.steps[n - 1].to.x - mv->goal.x), dy = (float)(mv->route.steps[n - 1].to.y - mv->goal.y);

			d = sqrtf(dx * dx + dy * dy);
		}
		if (capped) e->stats.plan_caps++;
		else e->stats.plan_fails++;
		if (capped && e->now < mv->stranded_until) {
			/* stranded: a capped search is not walked (a bridge built
			 * toward nowhere) nor followed by the long one -- it is taken
			 * as no way, and the bot stays stranded (what one costs at
			 * 230 bots: one capped search in 30 s) */
			capped = 0;
			e->stats.plan_fails++;
		}
		if (capped && mv->nocap) {
			/* the long search found no way either: as good as none */
			capped = 0;
			e->stats.plan_fails++;
		}
		if (capped && (n == 0 || mv->partial_tries >= 6 || (mv->partial_tries > 0 && d > mv->partial_d - 3.0f))) {
			/* capped searches are getting it no nearer (a maze, a long way
			 * round): one long search (five caps), which finds the way or
			 * is taken to show there is none */
			mv->nocap = 1;
			mv->state = BC_MV_PLANNING;
			mv->plan_since = e->now;
			mv->has_route = 0;
			return;
		}
		/* (a way out is the whole way or none: a stranded man does not walk
		 * the nearest his search got to -- across his roof, to its edge) */
		if (!capped && (n == 0 || mv->partial_tries >= 2 || mv->nocap || mv->out)) {
			no_way_counted(b);
			mv->state = BC_MV_FAILED;
			mv->has_route = 0;
			mv->retry_at = e->now + UNREACHABLE_SECS;
			/* the team need not find it out again -- from where this bot
			 * set out, not from the dead end its partial routes led it to */
			bc_unreach_note(b, mv->first_from, mv->goal, mv->exact);
			return;
		}
		mv->partial_tries++;
		mv->partial_d = d;
	}
	if (mv->again)
		bc_nav_follow_again(&mv->follow, &mv->route);
	else
		bc_nav_follow_begin(&mv->follow, &mv->route);
	mv->again = 1;          /* any further route to this goal is "another" */
	mv->state = BC_MV_FOLLOWING;
	mv->has_route = 1;
	mv->solo = 0;
	{
		/* The body did not stand still while the route was searched (it
		 * walked on toward the goal: engine.c, WAITING FOR A ROUTE), so it
		 * may be a few cells along it already: take the route up at the
		 * plain stride nearest to where it now is. Too far from all of
		 * them, the follower says OFF_ROUTE and the next plan is made
		 * from a standstill. */
		const bl_player *me = bc_me(b);
		float best = 1e30f;
		int k, at = 0;

		for (k = 0; k < mv->route.n && k < 14; k++) {
			const bc_nav_step *sp = &mv->route.steps[k];
			float dx, dy, d;

			if ((sp->kind != BC_NAV_WALK && sp->kind != BC_NAV_SPRINT) || sp->digs || sp->builds ||
			    (sp->flags & BC_NAV_F_WATER))
				break;
			dx = (float)sp->to.x + 0.5f - me->pos.x; dy = (float)sp->to.y + 0.5f - me->pos.y;
			d = dx * dx + dy * dy;
			if (d < best && abs(sp->to.z - (int)floorf(me->pos.z + 2.75f)) <= 1) { best = d; at = k + 1; }
		}
		if (best < 1.5f * 1.5f && at > 0 && at < mv->route.n) {
			float dx = (float)mv->route.start.x + 0.5f - me->pos.x, dy = (float)mv->route.start.y + 0.5f - me->pos.y;

			if (dx * dx + dy * dy > best)
				mv->follow.step = at;
		}
	}
}

/* A search and the expansions it may take: one job of the planner's
 * (engine.h, THE THINK'S WORK AS JOBS). Written by the job: the search,
 * status and used, nothing else. */
typedef struct plan_unit {
	bc_nav_search *search;
	int32_t budget;
	int32_t status;                 /* nav.h bc_nav_plan_status */
	uint32_t used;
} plan_unit;

static void unit_job(void *arg, int i)
{
	plan_unit *u = &((plan_unit *)arg)[i];
	uint32_t before = bc_nav_plan_expansions(u->search);

	u->status = bc_nav_plan_step(u->search, u->budget);
	u->used = bc_nav_plan_expansions(u->search) - before;
}

/* A team-mate's search under way for the same question, set off from
 * within BC_ROUTE_REACH of `from` (routes.h, a CLAIM). */
static int claimed(const bc_engine *e, const bc_route_key *k, bc_nav_node from)
{
	int s;

	for (s = 0; s < e->nsearch; s++) {
		const bc_nav_node *p;
		int dx, dy, dz;

		if (e->search_owner[s] < 0 || !e->search_claim[s] || !bc_route_claim_fits(k, &e->search_key[s]))
			continue;
		p = &e->bots[e->search_owner[s]].mv.plan_from;
		dx = p->x - from.x; dy = p->y - from.y; dz = p->z - from.z;
		if (dx * dx + dy * dy + dz * dz <= BC_ROUTE_REACH * BC_ROUTE_REACH)
			return 1;
	}
	return 0;
}

void bc_movers_plan(bc_engine *e)
{
	int order[BL_MAX_PLAYERS], n = 0, i, j, active = 0, pass;

	for (i = 0; i < e->max_bots; i++) {
		bc_bot *b = &e->bots[i];

		if (b->used && b->alive && b->mv.state == BC_MV_PLANNING && b->wish.move == BC_MOVE_GOTO)
			order[n++] = i;
		else if (b->used && b->mv.search >= 0)
			bc_engine_search_release(e, b);      /* nobody is waiting for it */
	}
	/* longest wait first */
	for (i = 1; i < n; i++) {
		int v = order[i];

		for (j = i; j > 0 && e->bots[order[j - 1]].mv.plan_since > e->bots[v].mv.plan_since; j--)
			order[j] = order[j - 1];
		order[j] = v;
	}
	/* lend the searches */
	for (i = 0; i < n; i++) {
		bc_bot *b = &e->bots[order[i]];
		bc_mover *mv = &b->mv;
		bc_body body;
		bc_nav_node cur, goal;
		bc_nav_policy pol;
		bc_nav_danger danger[BC_DANGER_MAX + 1 + BC_AVOID_MAX];
		bc_route_key key;
		uint32_t join = 0;
		int s, share = 0, team_n, step = -1, radius;

		if (mv->search >= 0) {
			if (e->map->rev != mv->plan_rev && mv->restarts < 2) {
				mv->restarts++;
				bc_engine_search_release(e, b);     /* the map moved under it */
			} else {
				active++;
				continue;
			}
		}
		for (s = 0; s < e->nsearch && e->search_owner[s] >= 0; s++)
			;
		if (s == e->nsearch && !e->plan_share)
			continue;
		bc_body_of(bc_me(b), &body);
		if (mv->braking && bc_body_speed(&body) > 1.5f)
			continue;
		if (!bc_nav_node_of_body(e->map, &body, &cur))
			continue;                           /* in the air: next think */
		/* the long search's "no way" is a fact about the floor it set out
		 * from: from another (a ledge it was standing on, and then fell
		 * off) the search is an ordinary one again -- not its first cap
		 * taken as no way, for ever, wherever the bot is (a carrier stuck
		 * on a roof under its own stair, babel) */
		if (mv->nocap && (cur.x != mv->plan_from.x || cur.y != mv->plan_from.y || cur.z != mv->plan_from.z)) {
			mv->nocap = 0;
			mv->partial_tries = 0;
		}
		team_n = fill_policy(b, &pol, danger);
		if (e->plan_share && !mv->solo &&
		    bc_route_key_of(&pol, bc_me(b)->team, team_n, mv->goal, mv->radius, mv->exact, mv->nocap, &key)) {
			/* THE ROUTE BOARD (routes.h): a team-mate's route, or his
			 * search for it under way -- and no search the team knows
			 * finds no way */
			double until = mv->out ? 0.0 : bc_unreach_until(b, cur, mv->goal, mv->exact);   /* (a way out: see move_to) */

			if (until > e->now) {
				mv->state = BC_MV_FAILED;
				mv->has_route = 0;
				mv->retry_at = until;
				continue;
			}
			join = bc_routes_find(&e->routes, &key, cur, e->now, e->moves, e->map, &step);
			if (!join && claimed(e, &key, cur)) {
				e->stats.route_waits++;
				continue;
			}
			share = !join;
		}
		if (s == e->nsearch)
			continue;
		mv->pol = pol;
		memcpy(mv->danger, danger, sizeof mv->danger);
		mv->pol.danger = mv->danger;
		goal = mv->goal;
		radius = mv->radius;
		if (join) {
			/* only the way onto it: a local search to that very floor */
			goal = bc_route_place(&bc_routes_get(&e->routes, join)->route, step);
			radius = 0;
			mv->pol.scope = BC_ROUTE_JOIN_SCOPE;
			mv->pol.goal_exact_z = 1;
		}
		if (!bc_nav_plan_begin(e->search[s], e->moves, e->map, &mv->pol, cur, goal, radius)) {
			mv->pol.scope = 0;
			mv->pol.goal_exact_z = mv->exact != 0;
			mv->state = BC_MV_FAILED;
			mv->retry_at = e->now + 0.5;
			continue;
		}
		e->search_owner[s] = order[i];
		e->search_claim[s] = (uint8_t)share;
		if (share)
			e->search_key[s] = key;
		mv->join = join;
		mv->join_step = (int16_t)step;
		mv->plan_from = cur;
		if (!mv->again && mv->partial_tries == 0)
			mv->first_from = cur;       /* where it set out for this goal from */
		mv->search = (int8_t)s;
		mv->plan_rev = e->map->rev;
		mv->expansions = 0;
		active++;
	}
	/* share the budget: an even share each, longest wait first; what the
	 * quick ones leave goes round again. A pass's searches are units
	 * (engine.h, THE THINK'S WORK AS JOBS): with an even share each
	 * fixed before any runs, they are handed to the runner together; with
	 * too thin a budget to share, the first takes all there is and the
	 * next what it leaves, one unit at a time. What they found is applied
	 * afterwards, in this order. */
	for (pass = 0; pass < 2 && active > 0 && e->budget_left > 0; pass++) {
		plan_unit unit[BC_SEARCH_MAX];
		int who[BC_SEARCH_MAX], k = 0, share = e->budget_left / active, thin = share < 64;

		for (i = 0; i < n; i++) {
			bc_mover *mv = &e->bots[order[i]].mv;

			if (mv->search < 0 || mv->state != BC_MV_PLANNING)
				continue;
			who[k] = order[i];
			unit[k].search = e->search[mv->search];
			unit[k].budget = share;
			k++;
		}
		if (!thin)
			bc_engine_run(e, BC_WORK_PLAN, unit_job, unit, k);
		for (j = 0; j < k && e->budget_left > 0; j++) {
			bc_bot *b = &e->bots[who[j]];
			bc_mover *mv = &b->mv;
			uint32_t used;

			if (thin) {
				unit[j].budget = e->budget_left;
				bc_engine_run(e, BC_WORK_PLAN, unit_job, &unit[j], 1);
			}
			used = unit[j].used ? unit[j].used : 1;
			mv->expansions += used;
			e->budget_left -= (int)used;
			e->stats.expansions += used;
			e->stats.last_expansions += used;
			/* stopped at the cap; the one long search a goal may get, at five caps */
			if (unit[j].status != BC_NAV_MORE ||
			    (e->plan_cap > 0 && mv->expansions >= (uint32_t)e->plan_cap * (mv->nocap ? 5u : 1u))) {
				plan_done(b, unit[j].status);
				active--;
			}
		}
	}
}

/* --- ACT --------------------------------------------------------------- */

static int solid_neighbour(const bc_map *m, int x, int y, int z)
{
	return bc_map_solid(m, x - 1, y, z) || bc_map_solid(m, x + 1, y, z) ||
	       bc_map_solid(m, x, y - 1, z) || bc_map_solid(m, x, y + 1, z) ||
	       (z > 0 && bc_map_solid(m, x, y, z - 1)) || bc_map_solid(m, x, y, z + 1);
}

int bc_body_in(const bc_engine *e, const bc_bot *self, int x, int y, int z)
{
	int i;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bl_player *p = &e->w.players[i];
		bc_body body;

		if (p->state != BL_ALIVE || (self && i == self->pid))
			continue;
		bc_body_of(p, &body);
		if (bc_body_overlaps(&body, x, y, z))
			return 1;
	}
	return 0;
}

/* The server takes a block into a body as it takes any other (LSd,
 * BlockAction), and the man is held fast in it: he can neither walk nor
 * stand, his routes have no floor to start from, and his own team's stair
 * he may not dig. Players do not do that to one another; nor do bots. And
 * into himself no player's client puts one (body.h, bc_body_overlaps): nor
 * does a bot -- it stands back from the cell first (edit_voxel; the
 * follower, edit_tick). */
int bc_send_build(bc_bot *b, int x0, int y0, int z0, int x1, int y1, int z1, int route)
{
	bc_engine *e = b->e;
	int dx = (x1 > x0) - (x1 < x0), dy = (y1 > y0) - (y1 < y0), dz = (z1 > z0) - (z1 < z0);
	int n = abs(x1 - x0) + abs(y1 - y0) + abs(z1 - z0), k;

	for (k = 0; k <= n; k++)
		if (bc_body_in(e, NULL, x0 + dx * k, y0 + dy * k, z0 + dz * k))
			return 0;
	if (e->host.action && n) {
		bl_ac_line a;

		a.x1 = (int16_t)x0; a.y1 = (int16_t)y0; a.z1 = (int16_t)z0;
		a.x2 = (int16_t)x1; a.y2 = (int16_t)y1; a.z2 = (int16_t)z1;
		e->host.action(e->host.ctx, BL_AC_LINE, b->pid, &a, sizeof a);
	} else if (e->host.action) {
		bl_ac_block a;

		memset(&a, 0, sizeof a);
		a.x = (int16_t)x0; a.y = (int16_t)y0; a.z = (int16_t)z0;
		a.action = BL_B_BUILD;
		e->host.action(e->host.ctx, BL_AC_BLOCK, b->pid, &a, sizeof a);
	}
	bc_edit_sent(b, x0, y0, z0, x1, y1, z1, 1, route);
	return 1;
}

/* WHAT A BOT TAKES OUT, ONE RULE (brain.h): would taking the voxels of
 * `set` drop any of the team's structures (bc_parts_for: its blueprints'
 * voxels), or a team-mate's floor -- a voxel of the set itself, or the
 * mass the server drops with it (cull.h)? `own`: the bot's own floor
 * counts (a blast's crater under it is a fall; its dig down is not). The
 * planner keeps routes off the parts themselves (nav.h, policy.parts), not
 * off what holds them up: a dig through that took 30 to 77 voxels of a
 * team's stair at once, and the men on it with them (2026-12-09, babel: 6
 * falls in 128 games). A way somewhere does not take apart what the team
 * built, nor does a blast. */
int bc_take_drops_team(bc_bot *b, const int (*set)[3], int n_set, int own)
{
	static int on[BC_FLOORS_MAX + BC_NAV_PROTECT_MAX][3];
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_nav_protect *parts = bc_parts_for(e, me->team);
	int n, i, k, hit = 0;

	if (!e->cull || n_set <= 0)
		return 0;
	n = bc_team_floors(b, on);
	if (!own) {
		/* its own floors out: four to a man, his the group of its own
		 * four corners (bc_team_floors) */
		bc_body body;
		int fz;

		bc_body_of(me, &body);
		fz = (int)floorf(bc_body_feet(&body) + 0.5f);
		for (i = 0; i + 4 <= n; i += 4) {
			for (k = 0; k < 4; k++)
				if (on[i + k][0] != (int)floorf(me->pos.x + (k & 1 ? 0.45f : -0.45f)) ||
				    on[i + k][1] != (int)floorf(me->pos.y + (k & 2 ? 0.45f : -0.45f)) || on[i + k][2] != fz)
					break;
			if (k == 4) {
				memmove(on[i], on[i + 4], sizeof on[0] * (size_t)(n - i - 4));
				n -= 4;
				break;
			}
		}
	}
	if (parts)
		n += bc_nav_protect_list(parts, on + n, BC_NAV_PROTECT_MAX);
	if (!n)
		return 0;
	bc_cull_would_drop_set(e->map, e->cull, set, n_set, on, n, &hit);
	return hit;
}

/* a dig: the voxel, its own floor left out (its dig down takes it) */
int bc_dig_drops_team(bc_bot *b, int x, int y, int z)
{
	const int set[1][3] = { { x, y, z } };

	if (!bc_map_solid(b->e->map, x, y, z))
		return 0;
	return bc_take_drops_team(b, set, 1, 0);
}

/* A BLAST's crater as the server makes it (lib_blast, crater): of the
 * points two apart within `reach` of the voxel at `at`, each one's 3x3x3
 * (a grenade's: reach 1, its own 3x3x3 alone); its own floor counts */
enum { BLAST_REACH_MAX = 16, BLAST_SIDE = 2 * BLAST_REACH_MAX + 3 };

int bc_blast_drops_team(bc_bot *b, bl_vec3 at, float reach)
{
	static uint8_t mark[BLAST_SIDE * BLAST_SIDE * BLAST_SIDE];
	static int set[BLAST_SIDE * BLAST_SIDE * BLAST_SIDE][3];
	int cx = (int)floorf(at.x), cy = (int)floorf(at.y), cz = (int)floorf(at.z), r, dx, dy, dz, ox, oy, oz, n = 0;
	float rr;

	if (reach <= 0.0f)
		return 0;
	if (reach > (float)BLAST_REACH_MAX)
		reach = (float)BLAST_REACH_MAX;
	rr = reach * reach;
	r = (int)(reach / 2.0f) * 2;
	memset(mark, 0, sizeof mark);
	for (dz = -r; dz <= r; dz += 2)
		for (dy = -r; dy <= r; dy += 2)
			for (dx = -r; dx <= r; dx += 2) {
				if ((float)(dx * dx + dy * dy + dz * dz) > rr)
					continue;
				for (oz = -1; oz <= 1; oz++)
					for (oy = -1; oy <= 1; oy++)
						for (ox = -1; ox <= 1; ox++) {
							int ix = dx + ox + BLAST_REACH_MAX + 1, iy = dy + oy + BLAST_REACH_MAX + 1, iz = dz + oz + BLAST_REACH_MAX + 1;
							uint8_t *m = &mark[(iz * BLAST_SIDE + iy) * BLAST_SIDE + ix];

							if (*m)
								continue;
							*m = 1;
							set[n][0] = cx + dx + ox; set[n][1] = cy + dy + oy; set[n][2] = cz + dz + oz;
							n++;
						}
			}
	return bc_take_drops_team(b, (const int (*)[3])set, n, 1);
}

/* (brain.h, A DIG) the one door every dig of a bot's goes out by: a
 * route's, a word's, the one out of a notch */
int bc_send_dig(bc_bot *b, int x, int y, int z, int route, int purpose)
{
	bl_ac_block a;

	if (purpose != BC_DIG_TAKE_DOWN && bc_dig_drops_team(b, x, y, z))
		return 0;
	memset(&a, 0, sizeof a);
	a.x = (int16_t)x; a.y = (int16_t)y; a.z = (int16_t)z;
	a.action = BL_B_DESTROY;
	if (b->e->host.action)
		b->e->host.action(b->e->host.ctx, BL_AC_BLOCK, b->pid, &a, sizeof a);
	bc_edit_sent(b, x, y, z, x, y, z, 0, route);
	return 1;
}

/* Would a swing along `dir` from the eye hit man `i` (the server's melee,
 * as brain_sim's bs_ray_hits measures a hit: the line within 0.45 of his
 * axis, between his head and his soles, within `range` across)? */
static int swing_hits(const bc_engine *e, bl_vec3 at, bl_vec3 dir, int i, float range)
{
	const bl_player *p = &e->w.players[i];
	float h = dir.x * dir.x + dir.y * dir.y, t, cx, cy, cz, zrel;

	if (h < 1e-9f)
		return 0;
	t = ((p->pos.x - at.x) * dir.x + (p->pos.y - at.y) * dir.y) / h;
	if (t <= 0.0f || t > range)
		return 0;
	cx = at.x + dir.x * t; cy = at.y + dir.y * t; cz = at.z + dir.z * t;
	zrel = cz - p->pos.z;
	return (cx - p->pos.x) * (cx - p->pos.x) + (cy - p->pos.y) * (cy - p->pos.y) <= 0.45f * 0.45f &&
	       zrel >= -0.45f && zrel <= ((p->flags & BL_F_CROUCH) ? 1.35f : 2.25f) &&
	       bc_sight_clear(e->map, at, (bl_vec3){ cx, cy, cz });
}

int bc_swing_ok(bc_bot *b, bl_vec3 ori)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	float a[3], to[3];
	int i, hit[3];

	if (!e->have_map)
		return 1;
	for (i = 0; i < BL_MAX_PLAYERS; i++)
		if (i != b->pid && e->w.players[i].state == BL_ALIVE && e->w.players[i].team != me->team &&
		    swing_hits(e, me->pos, ori, i, 3.0f))
			return 1;                   /* a man: the swing is for him */
	/* nobody: the server digs what the swing meets (lib_botlink, trigger) */
	a[0] = me->pos.x; a[1] = me->pos.y; a[2] = me->pos.z;
	to[0] = a[0] + ori.x * 3.5f; to[1] = a[1] + ori.y * 3.5f; to[2] = a[2] + ori.z * 3.5f;
	if (!bc_lsd_cast_ray(e->map, a, to, hit) || hit[2] >= BC_MAP_GROUND_Z || !bc_map_in(hit[0], hit[1], hit[2]))
		return 1;
	return !bc_dig_drops_team(b, hit[0], hit[1], hit[2]);
}

/* A bridge's steps ahead that make one straight line from (x, y, z). */
static int try_line(bc_bot *b, const bc_nav_cmd *cmd)
{
	bc_engine *e = b->e;
	const bc_mover *mv = &b->mv;
	const bl_player *me = bc_me(b);
	bc_nav_node vox[8], last, first;
	uint8_t op[8];
	int i, n = 1, dx = 0, dy = 0, dz = 0;

	first.x = last.x = cmd->ex; first.y = last.y = cmd->ey; first.z = last.z = cmd->ez;
	for (i = cmd->step + 1; i < mv->route.n && n < 8 && n < me->blocks; i++) {
		int k, ex, ey, ez;

		if (mv->route.steps[i].kind != BC_NAV_BUILD)
			break;
		k = bc_nav_step_edits(&mv->route, i, e->moves, e->map, vox, op);
		if (k != 1 || op[0] != BC_BLOCK_BUILD)
			break;
		ex = vox[0].x - last.x; ey = vox[0].y - last.y; ez = vox[0].z - last.z;
		if (abs(ex) + abs(ey) + abs(ez) != 1)
			break;
		if (n == 1) { dx = ex; dy = ey; dz = ez; }
		else if (ex != dx || ey != dy || ez != dz) break;
		last = vox[0];
		n++;
	}
	if (n < 2 || !solid_neighbour(e->map, last.x, last.y, last.z) ||
	    !solid_neighbour(e->map, first.x, first.y, first.z))
		return 0;
	return bc_send_build(b, first.x, first.y, first.z, last.x, last.y, last.z, 1);
}

static void do_edit(bc_bot *b, const bc_nav_cmd *cmd)
{
	bc_engine *e = b->e;
	bc_mover *mv = &b->mv;
	const bl_player *me = bc_me(b);
	int tool = cmd->edit == BC_NAV_EDIT_DIG ? BL_TOOL_SPADE : BL_TOOL_BLOCK;

	mv->edit_tool = (uint8_t)tool;
	mv->tool_grace = e->now + 1.0;          /* aosbot kToolGraceSec */
	if (cmd->edit != BC_NAV_EDIT_DIG)
		mv->edit_held = 0;
	if (me->tool != tool || e->now < mv->edit_at)
		return;
	if (cmd->edit == BC_NAV_EDIT_DIG) {
		mv->edit_held = (uint8_t)!bc_send_dig(b, cmd->ex, cmd->ey, cmd->ez, 1, BC_DIG_KEEP);
		if (mv->edit_held)
			return;                     /* (held: not while it takes down what the team built) */
		mv->edit_at = e->now + (double)(mv->pol.dig_secs < 0.26f ? 0.26f : mv->pol.dig_secs);
	} else if (try_line(b, cmd)) {
		mv->edit_at = e->now + (double)(mv->pol.build_secs < 0.52f ? 0.52f : mv->pol.build_secs);
	} else if (bc_send_build(b, cmd->ex, cmd->ey, cmd->ez, cmd->ex, cmd->ey, cmd->ez, 1)) {
		mv->edit_at = e->now + (double)mv->pol.build_secs;
	}
}

int bc_mover_in_flight(const bc_bot *b)
{
	const bc_mover *mv = &b->mv;
	bc_body body;

	if (!mv->has_route || mv->state != BC_MV_FOLLOWING)
		return 0;
	bc_body_of(bc_me(b), &body);
	return bc_nav_follow_in_flight(&mv->follow, &mv->route, &body);
}

int bc_mover_act(bc_bot *b, const bc_body *body, bc_nav_cmd *cmd)
{
	bc_engine *e = b->e;
	bc_mover *mv = &b->mv;
	int st;

	memset(cmd, 0, sizeof *cmd);
	if (b->wish.move != BC_MOVE_GOTO || !mv->has_route || !e->have_map)
		return 0;
	mv->pol.now = e->now;
	st = bc_nav_follow_tick(&mv->follow, &mv->route, e->moves, e->map, body, &mv->pol, cmd);
	mv->last_status = st;
	mv->cmd = *cmd;
	switch (st) {
	case BC_NAV_FOLLOWING:
		if (cmd->edit != BC_NAV_EDIT_NONE)
			do_edit(b, cmd);
		if (mv->edit_held) {
			/* A HELD DIG: the step fails now, and the way through it is no
			 * way for a while (above) */
			bc_nav_node from, to;
			int kind;

			dig_held(b, cmd->ex, cmd->ey, cmd->ez);
			no_way_counted(b);          /* a way that is not there */
			if (bc_nav_follow_failed(&mv->follow, &mv->route, &from, &to, &kind))
				bc_nav_fail_note(&e->fail, from, to, kind, e->now, FAIL_TTL);
			mv->edit_held = 0;
			replan(b, 1);
			return 0;
		}
		return 1;
	case BC_NAV_ARRIVED:
		mv->has_route = 0;
		if (mv->state == BC_MV_FOLLOWING) {
			if (mv->route.partial)
				replan(b, 0);
			else
				mv->state = BC_MV_ARRIVED;
		}
		return 0;
	case BC_NAV_STEP_FAILED: {
		bc_nav_node from, to;
		int kind;

		if (bc_nav_follow_failed(&mv->follow, &mv->route, &from, &to, &kind))
			bc_nav_fail_note(&e->fail, from, to, kind, e->now, FAIL_TTL);
		/* (a block not put because somebody stood there, or a dig not made
		 * because a team-mate stood on what it takes, was refused by
		 * nobody: another way for now, and the place is not closed) */
		if (cmd->why == BC_NAV_WHY_EDIT_REFUSED &&
		    !bc_body_in(e, NULL, mv->follow.edit_vox.x, mv->follow.edit_vox.y, mv->follow.edit_vox.z) &&
		    !mv->edit_held) {
			bc_nav_protect_add(&e->protect, mv->follow.edit_vox.x, mv->follow.edit_vox.y,
			                   mv->follow.edit_vox.z);
			if (++mv->refusals >= 2) {
				mv->noedit_until = e->now + 60.0;
				mv->refusals = 0;
			}
		}
		if (mv->state == BC_MV_FOLLOWING)
			replan(b, 1);
		else
			mv->has_route = 0;
		return 0;
	}
	case BC_NAV_GIVE_UP:
		/* the follower has said the same thing from the same place too
		 * often: this goal is not being got to. Not again for a while. */
		mv->has_route = 0;
		mv->state = BC_MV_FAILED;
		mv->retry_at = e->now + GIVE_UP_SECS;
		mv->gave[mv->gave_n & 3] = mv->goal;
		mv->gave_until[mv->gave_n & 3] = mv->retry_at;
		mv->gave_n++;
		{
			bc_nav_node from;

			if (bc_nav_node_of_body(e->map, body, &from))
				bc_unreach_note(b, from, mv->goal, mv->exact);
		}
		bc_engine_search_release(e, b);
		bc_engine_log(e, 0, "bot #%d: gave up on %d %d %d", b->pid, mv->goal.x, mv->goal.y, mv->goal.z);
		return 0;
	default:        /* stale, or off the route */
		if (mv->state == BC_MV_FOLLOWING)
			replan(b, st == BC_NAV_OFF_ROUTE);
		else {
			mv->has_route = 0;
			mv->braking = 1;
		}
		return 0;
	}
}

uint8_t bc_keys_toward(float mx, float my, bl_vec3 ori, uint8_t prev)
{
	float fl = sqrtf(ori.x * ori.x + ori.y * ori.y), fx, fy, f, r;
	uint8_t k = 0;

	if (fl < 1e-4f || (mx == 0.0f && my == 0.0f))
		return 0;
	fx = ori.x / fl;
	fy = ori.y / fl;
	f = mx * fx + my * fy;
	r = mx * -fy + my * fx;       /* right of east is south: y grows south */
	if (f > ((prev & BL_K_FORWARD) ? 0.15f : 0.35f)) k |= BL_K_FORWARD;
	else if (f < -((prev & BL_K_BACK) ? 0.15f : 0.35f)) k |= BL_K_BACK;
	if (r > ((prev & BL_K_RIGHT) ? 0.15f : 0.35f)) k |= BL_K_RIGHT;
	else if (r < -((prev & BL_K_LEFT) ? 0.15f : 0.35f)) k |= BL_K_LEFT;
	return k;
}

int bc_walk_safe(const bc_bot *b, float mx, float my)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bc_body body;
	bc_v3 ori;
	uint8_t keys;
	float z0;
	int i;

	if (!e->have_map)
		return 1;
	bc_body_of(me, &body);
	if (body.airborne)
		return 1;
	{
		/* an edge a step that way: the column there has no floor within
		 * a voxel of the feet and no wall to walk into. The simulation
		 * below misses a body already half over an edge (a bot fighting
		 * on a roof walked off it, 2026-11-25) */
		int fz = (int)floorf(me->pos.z + 2.75f), k;
		float l = sqrtf(mx * mx + my * my);

		for (k = 1; k <= 2 && l > 1e-3f; k++) {
			int x = (int)floorf(me->pos.x + mx / l * 0.8f * (float)k), y = (int)floorf(me->pos.y + my / l * 0.8f * (float)k);

			if (bc_map_is_water(e->map, x, y) || bc_floor_near(e->map, x, y, fz) >= 0 ||
			    bc_map_solid(e->map, x, y, fz - 1) || bc_map_solid(e->map, x, y, fz - 2))
				continue;
			return 0;
		}
	}
	ori.x = me->ori.x; ori.y = me->ori.y; ori.z = 0.0f;
	keys = (uint8_t)(bc_keys_toward(mx, my, me->ori, 0) | (body.keys & BC_K_CROUCH));
	z0 = bc_body_feet(&body);
	for (i = 0; i < 20; i++)
		bc_body_step(&body, e->map, keys, ori, BC_BODY_DT);
	for (i = 0; i < 14; i++)
		bc_body_step(&body, e->map, (uint8_t)(keys & BC_K_CROUCH), ori, BC_BODY_DT);
	if (bc_body_feet(&body) > z0 + 1.3f)
		return 0;
	if (body.wade && !(me->flags & BL_F_WADING))
		return 0;
	return 1;
}

int bc_find_cover(bc_bot *b, bl_vec3 threat, bl_vec3 *out)
{
	static const float radii[4] = { 5.0f, 9.0f, 14.0f, 20.0f };
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	float tx = me->pos.x - threat.x, ty = me->pos.y - threat.y;
	float tl = sqrtf(tx * tx + ty * ty), best = 1e30f;
	int footz = (int)floorf(me->pos.z + 2.75f), r, a, found = 0;

	if (!e->have_map)
		return 0;
	if (tl > 1e-3f) { tx /= tl; ty /= tl; }
	for (r = 0; r < 4; r++) {
		for (a = 0; a < 16; a++) {
			float ang = (float)a * (6.2831853f / 16.0f);
			float cx = cosf(ang), cy = sinf(ang), cost;
			bc_nav_node n;
			bl_vec3 eye;

			if (!bc_nav_snap(e->map, (int)floorf(me->pos.x + cx * radii[r]),
			                 (int)floorf(me->pos.y + cy * radii[r]), footz, 1, &n))
				continue;
			if (bc_map_is_water(e->map, n.x, n.y) || abs(n.z - footz) > 4)
				continue;
			eye.x = (float)n.x + 0.5f; eye.y = (float)n.y + 0.5f; eye.z = (float)n.z - 2.25f;
			if (bc_sight_body(e->map, threat, eye, 0))
				continue;
			/* near is good; towards him is bad */
			cost = radii[r] - 6.0f * (cx * tx + cy * ty);
			if (cost < best) {
				best = cost;
				*out = eye;
				found = 1;
			}
		}
	}
	return found;
}

int bc_roam_goal(bc_bot *b, bl_vec3 *out)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	int team = me->team, other = team == 1 ? 2 : 1, tries, found = 0, own = 0;
	bl_vec3 base = me->pos, home = me->pos;
	float best = -1e30f, spread = 60.0f;

	if (!e->have_map)
		return 0;
	if (team >= 1 && team <= 2) {
		if (e->now - e->hot_at[team - 1] < 60.0) {
			base = e->hot[team - 1];
			spread = 24.0f;
		} else if (e->w.tent[other - 1].present && e->w.tent[team - 1].present) {
			/* the ground between the two bases: where the other team will be met */
			base.x = 0.5f * (e->w.tent[0].pos.x + e->w.tent[1].pos.x);
			base.y = 0.5f * (e->w.tent[0].pos.y + e->w.tent[1].pos.y);
			spread = 45.0f;
		}
		if (e->w.tent[team - 1].present) {
			home = e->w.tent[team - 1].pos;
			own = 1;
		}
	}
	/* of eight places, the one the team has been to least lately -- not
	 * the one nearest its own base (bots used to wander round their tent) */
	for (tries = 0; tries < 8; tries++) {
		float x, y, age, sc, hx, hy;
		bc_nav_node n, from;
		int vx, vy;

		x = base.x + bc_rng_range(&b->rng, -spread, spread);
		y = base.y + bc_rng_range(&b->rng, -spread, spread);
		if (x < 2.0f) x = 2.0f;
		if (x > 509.0f) x = 509.0f;
		if (y < 2.0f) y = 2.0f;
		if (y > 509.0f) y = 509.0f;
		/* the floor nearest the bot's own level: the topmost one sent
		 * aosbot's bots to the rooftops */
		if (!bc_nav_snap_dry(e->map, (int)x, (int)y, (int)floorf(me->pos.z + 2.75f), 48, &n))
			continue;       /* nothing but sea */
		from.x = (int16_t)floorf(me->pos.x); from.y = (int16_t)floorf(me->pos.y);
		from.z = (int16_t)floorf(me->pos.z + 2.75f);
		if (bc_unreach_until(b, from, n, 0) > e->now)
			continue;       /* no way there, the team knows */
		hx = (float)n.x - me->pos.x; hy = (float)n.y - me->pos.y;
		if (hx * hx + hy * hy < 12.0f * 12.0f)
			continue;
		vx = n.x / (BC_MAP_X / BC_VISIT_N); vy = n.y / (BC_MAP_Y / BC_VISIT_N);
		age = team >= 1 && team <= 2 && e->visit[team - 1][vy * BC_VISIT_N + vx] > 0.0f
		      ? (float)e->now + 1.0f - e->visit[team - 1][vy * BC_VISIT_N + vx] : 120.0f;
		sc = (age > 120.0f ? 120.0f : age) / 40.0f + bc_frand(b);
		if (own) {
			hx = (float)n.x - home.x; hy = (float)n.y - home.y;
			if (hx * hx + hy * hy < 40.0f * 40.0f)
				sc -= 2.0f;
		}
		if (sc > best) {
			best = sc;
			out->x = (float)n.x + 0.5f;
			out->y = (float)n.y + 0.5f;
			out->z = (float)n.z - 2.25f;
			found = 1;
		}
	}
	return found;
}
