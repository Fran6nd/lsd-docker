/* skill_ambush.c -- a shotgun's ambush by the enemy's spawn: where
 * Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
 *
 * The owner (2026-12-17): "shotgun must never be campers ... but they can
 * camp in enemy spawn if it is a cqb zone. hide and kill". A shotgun has
 * no reach (the gun table's 35, against a rifle's 120): it kills what comes
 * near and is killed by what sees it first from afar. So a spot to wait in
 * is one the MAP makes, never the mode -- where no spot passes, there is
 * no ambush. An AMBUSH SPOT, for a team, is a floor by the OTHER team's
 * spawn (its tent: within R of it, R the shotgun's reach) that is
 *
 *  - CLOSE QUARTERS: of AMB_BEARINGS bearings from there, at least
 *    AMB_SHARE meet a wall within R -- a yard, an alley, a room with a
 *    door; not a field, not hills. A wall is a face AMB_WALL_H high over
 *    the ground, the ground followed out along the bearing (a level ray
 *    from a crouched eye took a hillside for a wall: on babel's hills it
 *    found as many such floors as in a walled yard, and kept spots there);
 *  - HIDDEN FROM HIS WAY OUT until he is within reach: no point of his way
 *    out farther than R from it sees a crouched man there (the engine's own
 *    sight of a body). His way out is looked at as nine lanes, 4 apart,
 *    from his spawn toward this team's base, a point every voxel out to
 *    3 R, each on the floor nearest the one before it (so a lane follows
 *    the ground and goes round, not over, a wall);
 *  - ON HIS WAY: at least one of those points within R sees it -- a box
 *    with no door, a corner of the spawn nobody passes, is no ambush.
 *
 * AMB_SHARE and AMB_BEARINGS were set by tools/ambushscan.c (2026-12-17),
 * every floor within R of each spawn of each ground:
 *  - the walled yard of the tests: 837 floors walled 6/8 or more of 32
 *    bearings, and 841 at 5/8, 818 at 7/8 -- no floor between 4/8 and
 *    5/8: there the bar could be anywhere from 5/8 to 7/8;
 *  - the open field and babel's hills (8 seeds, the platform and stairs
 *    laid): no floor with a single wall;
 *  - modegames' town (walls 4 high, some 13 apart): a slope, not two
 *    heaps -- 1314 floors at 5/8 by one spawn, 687 at 6/8, 67 at 7/8 (674,
 *    223, 17 by the other). The bar sets how much of a town is close
 *    quarters: 6/8, AMB_SHARE 0.75, keeps its most walled corners (6 and
 *    18% of its floors), where 5/8 took 17 and 34% and 7/8 0.4 and 1.7%;
 *  - 32 bearings against 64: the verdict differs on 2.9 and 4.0% of the
 *    town's floors (16 bearings: 4.7 and 7.6%), on no floor elsewhere --
 *    half the cost of 64 for that.
 * With the other two conditions the engine keeps 4 spots in the yard, 5
 * and 2 in the town, none in the open, on the hills or down the alley.
 *
 * Found by a scan of the box round the spawn, one column in two each way,
 * AMB_BUDGET columns a think (some 70 thinks for a spawn), again when a
 * tent moves 60 voxels or after 3 minutes; kept per team (BC_AMBUSH_MAX),
 * claimed as perches are (two never take the same). */
#include <math.h>
#include <string.h>

#include "brain.h"

enum {
	AMB_BEARINGS = BC_AMBUSH_RAYS,  /* level rays from the spot */
	AMB_STEP = 2,           /* columns: one in two each way */
	AMB_BUDGET = 8,         /* columns a think */
	AMB_LANES = 9,          /* his way out: lanes, 4 apart (8 apart missed a */
	AMB_LANE_GAP = 4,       /* spot seen from between two; a point every 2 */
	                        /* voxels, one seen through a gate: ambush_test) */
	AMB_FLOOR_SPAN = 6,     /* floors within this of the spawn's, looked at */
	AMB_APART = 5,          /* two spots nearer than this are one */
	AMB_WALL_H = 3,         /* a face this high over the floor is a wall */
	AMB_FOUND_SECS = 120,   /* a spot found: nobody of the team takes it */
	AMB_AGAIN_SECS = 90     /* a spot left: not taken again by the same man */
};
#define AMB_LOOKED_AT 0.94f     /* his facing within 20 degrees of it: he looks at it */
#define AMB_SHARE 0.75f
#define AMB_CROUCH_EYE 1.35f    /* a crouched eye over the floor (body.h) */

static float clampf(float v, float lo, float hi)
{
	return v < lo ? lo : v > hi ? hi : v;
}

static float flat(bl_vec3 a, bl_vec3 b)
{
	float dx = a.x - b.x, dy = a.y - b.y;

	return sqrtf(dx * dx + dy * dy);
}

float bc_ambush_reach(void)
{
	return bc_gun(BL_GUN_SHOTGUN)->reach;
}

void bc_ambush_map(bc_engine *e)
{
	memset(e->ambush, 0, sizeof e->ambush);
}

/* the floor in the column nearest z within `span`, or -1 */
static int floor_near(const bc_map *m, int x, int y, int z, int span)
{
	uint64_t st;
	int d;

	if (x < 0 || y < 0 || x >= BC_MAP_X || y >= BC_MAP_Y || bc_map_is_water(m, x, y))
		return -1;
	st = bc_map_stand_mask(m, x, y);
	for (d = 0; d <= span; d++) {
		if (z - d >= 1 && ((st >> (z - d)) & 1)) return z - d;
		if (d && z + d <= BC_MAP_GROUND_Z && ((st >> (z + d)) & 1)) return z + d;
	}
	return -1;
}

/* a wall on a bearing within r: out along it half a voxel at a time on
 * the floor -- the ground followed up or down, 2 a column at most -- a
 * column standing AMB_WALL_H or more over that floor. A slope is walked,
 * never a wall: a hill is no close quarters. */
static int wall_on(const bc_map *m, int x, int y, int z, float t, float r)
{
	float c = cosf(t), s = sinf(t), d;
	int fz = z, lx = x, ly = y;

	for (d = 0.5f; d <= r; d += 0.5f) {
		int cx = (int)floorf((float)x + 0.5f + c * d), cy = (int)floorf((float)y + 0.5f + s * d), h, nz;

		if (cx == lx && cy == ly)
			continue;
		if (cx < 0 || cy < 0 || cx >= BC_MAP_X || cy >= BC_MAP_Y)
			return 0;
		lx = cx; ly = cy;
		for (h = 1; h <= AMB_WALL_H && fz - h >= 0 && bc_map_solid(m, cx, cy, fz - h); h++)
			;
		if (h > AMB_WALL_H)
			return 1;
		nz = floor_near(m, cx, cy, fz, 2);
		if (nz >= 0)
			fz = nz;
	}
	return 0;
}

int bc_ambush_walls(const bc_map *m, int x, int y, int z, int bearings)
{
	float r = bc_ambush_reach();
	int k, w = 0;

	for (k = 0; k < bearings; k++)
		w += wall_on(m, x, y, z, 6.2831853f * (float)k / (float)bearings, r);
	return w;
}

/* his way out: the lanes' eyes, standing */
static void approach(bc_engine *e, bc_ambush *a)
{
	const bc_map *m = e->map;
	float ux = a->out.x - a->spawn.x, uy = a->out.y - a->spawn.y, l = sqrtf(ux * ux + uy * uy), len = 3.0f * bc_ambush_reach();
	int lane, z0 = (int)floorf(a->spawn.z + 2.25f + 0.5f);

	a->napp = 0;
	if (l < 1.0f)
		return;
	ux /= l; uy /= l;
	for (lane = 0; lane < AMB_LANES; lane++) {
		float off = (float)((lane - AMB_LANES / 2) * AMB_LANE_GAP), d;
		int z = z0;

		for (d = 0.0f; d <= len && a->napp < BC_APPROACH_MAX; d += 1.0f) {
			float x = a->spawn.x + ux * d - uy * off, y = a->spawn.y + uy * d + ux * off;
			int fz = floor_near(m, (int)floorf(x), (int)floorf(y), z, 2);
			bl_vec3 *p;

			if (fz < 0)
				continue;       /* a wall, a drop: the lane goes on beyond it */
			z = fz;
			p = &a->app[a->napp++];
			p->x = floorf(x) + 0.5f; p->y = floorf(y) + 0.5f; p->z = (float)fz - 2.25f;
		}
	}
}

static void offer(bc_ambush *a, int x, int y, int z, float score)
{
	int i, worst = -1;

	for (i = 0; i < BC_AMBUSH_MAX; i++) {
		bc_perch *p = &a->p[i];
		int dx, dy;

		if (!p->valid) {
			if (worst < 0 || a->p[worst].valid) worst = i;
			continue;
		}
		dx = p->n.x - x; dy = p->n.y - y;
		if (dx * dx + dy * dy < AMB_APART * AMB_APART) {
			if (score > p->score && p->claim < 0) { p->n.x = (int16_t)x; p->n.y = (int16_t)y; p->n.z = (int16_t)z; p->score = score; }
			return;
		}
		if (worst < 0 || (a->p[worst].valid && p->score < a->p[worst].score && p->claim < 0)) worst = i;
	}
	if (worst < 0 || (a->p[worst].valid && (a->p[worst].score >= score || a->p[worst].claim >= 0)))
		return;
	memset(&a->p[worst], 0, sizeof a->p[worst]);
	a->p[worst].n.x = (int16_t)x; a->p[worst].n.y = (int16_t)y; a->p[worst].n.z = (int16_t)z;
	a->p[worst].score = score;
	a->p[worst].claim = -1;
	a->p[worst].valid = 1;
}

static void look(bc_engine *e, bc_ambush *a, int x, int y)
{
	const bc_map *m = e->map;
	float r = bc_ambush_reach();
	int z0 = (int)floorf(a->spawn.z + 2.25f + 0.5f), z;
	uint64_t st;
	bl_vec3 here;

	here.x = (float)x + 0.5f; here.y = (float)y + 0.5f; here.z = a->spawn.z;
	if (x < 0 || y < 0 || x >= BC_MAP_X || y >= BC_MAP_Y || bc_map_is_water(m, x, y) || flat(here, a->spawn) > r)
		return;
	st = bc_map_stand_mask(m, x, y);
	for (z = z0 - AMB_FLOOR_SPAN; z <= z0 + AMB_FLOOR_SPAN; z++) {
		bl_vec3 eye;
		int walls, cover = 0, far = 0, i;

		if (z < 1 || z > BC_MAP_GROUND_Z || !((st >> z) & 1))
			continue;
		a->looked++;
		eye.x = here.x; eye.y = here.y; eye.z = (float)z - AMB_CROUCH_EYE;
		walls = bc_ambush_walls(m, x, y, z, AMB_BEARINGS);
		a->walls[walls]++;
		if ((float)walls < AMB_SHARE * (float)AMB_BEARINGS)
			continue;
		a->close++;
		for (i = 0; i < a->napp && !far; i++) {
			if (!bc_sight_body(m, a->app[i], eye, 1))
				continue;
			if (flat(a->app[i], eye) > r) far = 1;
			else cover++;
		}
		if (far) { a->seen_far++; continue; }
		if (!cover) { a->blind++; continue; }
		offer(a, x, y, z, 10.0f * (float)walls / (float)AMB_BEARINGS + 0.5f * (float)(cover < 20 ? cover : 20));
	}
}

void bc_ambush_think(bc_engine *e)
{
	int team;

	if (!e->have_world || !e->have_map)
		return;
	for (team = 0; team < 2; team++) {
		bc_ambush *a = &e->ambush[team];
		bl_vec3 spawn, out;
		int w, h, any = 0, i, budget;
		float r = bc_ambush_reach();

		if (!e->w.tent[team].present || !e->w.tent[1 - team].present)
			continue;
		for (i = 0; i < e->max_bots && !any; i++)
			any = e->bots[i].used && e->w.players[e->bots[i].pid].team == team + 1;
		if (!any)
			continue;
		spawn = e->w.tent[1 - team].pos;
		out = e->w.tent[team].pos;
		if (!a->started || a->map_seq != e->map_seq ||
		    (a->done && (e->now - a->done_at > 180.0 || flat(spawn, a->spawn) > 60.0f || flat(out, a->out) > 60.0f))) {
			if (a->map_seq != e->map_seq || !a->started || flat(spawn, a->spawn) > 60.0f)
				memset(a->p, 0, sizeof a->p);
			a->started = 1;
			a->done = 0;
			a->k = 0;
			a->looked = a->close = a->seen_far = a->blind = 0;
			memset(a->walls, 0, sizeof a->walls);
			a->map_seq = e->map_seq;
			a->spawn = spawn;
			a->out = out;
			a->x0 = (int16_t)floorf(spawn.x - r); a->x1 = (int16_t)ceilf(spawn.x + r);
			a->y0 = (int16_t)floorf(spawn.y - r); a->y1 = (int16_t)ceilf(spawn.y + r);
			approach(e, a);
		}
		if (a->done)
			continue;
		w = (a->x1 - a->x0) / AMB_STEP + 1;
		h = (a->y1 - a->y0) / AMB_STEP + 1;
		for (budget = AMB_BUDGET; budget > 0; budget--) {
			if (a->k >= (uint32_t)(w * h)) {
				a->done = 1;
				a->done_at = e->now;
				break;
			}
			look(e, a, a->x0 + (int)(a->k % (uint32_t)w) * AMB_STEP, a->y0 + (int)(a->k / (uint32_t)w) * AMB_STEP);
			a->k++;
		}
	}
}

int bc_ambush_pick(bc_bot *b, int claim)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	int team = me->team, i, best = -1;
	float bs = -1e30f;
	bc_ambush *a;

	if (team < 1 || team > 2)
		return -1;
	a = &e->ambush[team - 1];
	for (i = 0; i < BC_AMBUSH_MAX; i++) {
		bc_perch *p = &a->p[i];

		if (!p->valid || e->now < p->bad_until || (i == b->amb.avoid && e->now < b->amb.avoid_until))
			continue;
		if (p->claim >= 0 && p->claim != (int16_t)b->pid && e->now < p->claim_until)
			continue;
		if (p->claim == (int16_t)b->pid && e->now < p->claim_until) { best = i; break; }   /* the one it has */
		if (p->score > bs) { bs = p->score; best = i; }
	}
	if (best >= 0 && claim) {
		a->p[best].claim = (int16_t)b->pid;
		a->p[best].claim_until = e->now + 45.0;
	}
	return best;
}

static bc_perch *my_spot(bc_bot *b)
{
	int team = bc_me(b)->team;
	bc_perch *p;

	if (team < 1 || team > 2 || b->amb.spot < 0)
		return NULL;
	p = &b->e->ambush[team - 1].p[b->amb.spot];
	return p->valid && p->claim == (int16_t)b->pid ? p : NULL;
}

/* gives the spot up; `found`: the enemy knows it, nobody of the team takes
 * it for a while; else this man does not take it again at once */
static void spot_leave(bc_bot *b, int found)
{
	bc_perch *p = my_spot(b);

	if (p) {
		p->claim = -1;
		if (found) p->bad_until = b->e->now + AMB_FOUND_SECS;
	}
	b->amb.avoid = b->amb.spot;
	b->amb.avoid_until = b->e->now + AMB_AGAIN_SECS;
	b->amb.spot = b->amb.held = -1;
	b->amb.waiting = 0;
}

void bc_ambush_bot_gone(bc_bot *b)
{
	bc_engine *e = b->e;
	int t, i;

	for (t = 0; t < 2; t++)
		for (i = 0; i < BC_AMBUSH_MAX; i++)
			if (e->ambush[t].p[i].valid && e->ambush[t].p[i].claim == (int16_t)b->pid)
				e->ambush[t].p[i].claim = -1;
	b->amb.spot = b->amb.held = -1;
	b->amb.waiting = 0;
}

/* a man in its sight, beyond `reach`, looking at it: its spot is known */
static int seen_from_afar(const bc_bot *b, float reach)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	int i;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bl_player *o = &e->w.players[i];
		float dx, dy, dz, l;

		if (!b->senses.k[i].visible || o->state != BL_ALIVE || o->team == me->team)
			continue;
		dx = me->pos.x - o->pos.x; dy = me->pos.y - o->pos.y; dz = me->pos.z - o->pos.z;
		l = sqrtf(dx * dx + dy * dy + dz * dz);
		if (l <= reach || l < 1.0f)
			continue;
		if ((o->ori.x * dx + o->ori.y * dy + o->ori.z * dz) / l >= AMB_LOOKED_AT &&
		    bc_sight_body(e->have_map ? e->map : NULL, o->pos, me->pos, (me->flags & BL_F_CROUCH) != 0))
			return 1;
	}
	return 0;
}

/* a man in its sight within `reach` */
static int one_within(const bc_bot *b, float reach)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	int i;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bl_player *o = &e->w.players[i];

		if (b->senses.k[i].visible && o->state == BL_ALIVE && o->team != me->team && flat(o->pos, me->pos) <= reach)
			return 1;
	}
	return 0;
}

/* --- take_ambush [secs] [kills] -------------------------------------------
 *
 * To the best free ambush spot by the enemy's spawn, and there down and
 * still, its fire held -- not a round, not a turn of the head at a man
 * beyond its gun's reach (the gun table's: a shotgun's 35), who would see
 * it first -- until a man is within that reach (then the engine's own fire,
 * as everywhere), or it is shot at, or a man beyond reach looks at it in
 * the face. It leaves after `kills` kills (default 2), when found (shot at,
 * looked at: nobody of the team takes the spot for AMB_FOUND_SECS), or when
 * its patience is out (secs; by character with none: 40 to 120 s), and
 * does not take the same spot again for AMB_AGAIN_SECS. */
bt_status bc_do_take_ambush(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const float *t = b->persona.trait;
	bc_ambush *am;
	bc_perch *p;
	bl_vec3 at;
	float reach = bc_gun(me->gun)->reach;
	int st, i;

	(void)dt;
	if (bc_in_harmful_water(b) || me->team < 1 || me->team > 2) {
		spot_leave(b, 0);
		return BT_FAILURE;
	}
	am = &e->ambush[me->team - 1];
	if (!(p = my_spot(b))) {
		b->amb.waiting = 0;
		if ((i = bc_ambush_pick(b, 1)) < 0)
			return BT_FAILURE;
		b->amb.spot = (int8_t)i;
		p = &am->p[i];
	}
	p->claim_until = e->now + 45.0;
	at.x = (float)p->n.x + 0.5f; at.y = (float)p->n.y + 0.5f; at.z = (float)p->n.z - 2.25f;
	if (!b->amb.waiting) {
		float patience;

		st = bc_move_to(b, at, 0.5f);
		bc_fire_at_will(b);
		if (st == BC_MV_FAILED) {
			p->bad_until = e->now + 120.0;      /* no way there after all */
			spot_leave(b, 0);
			return BT_FAILURE;
		}
		if (st != BC_MV_ARRIVED)
			return BT_RUNNING;
		b->amb.waiting = 1;
		if (b->amb.held != b->amb.spot) {
			/* a new wait; one broken off (a fight, a flinch) is taken up
			 * where it was: what happened meanwhile counts */
			patience = a->count > 0 && a->num[0] > 0.0f ? a->num[0] : clampf(40.0f + 40.0f * t[BC_T_CAUTION], 40.0f, 120.0f);
			b->amb.held = b->amb.spot;
			b->amb.since = e->now;
			b->amb.kills0 = b->kills;
			b->amb.patience_until = e->now + (double)(patience * (a->count > 0 && a->num[0] > 0.0f ? 1.0f : bc_rng_range(&b->rng, 0.8f, 1.2f)));
		}
	}
	if (b->senses.shot_at >= b->amb.since || seen_from_afar(b, reach)) {
		spot_leave(b, 1);
		return BT_SUCCESS;
	}
	if (b->kills >= b->amb.kills0 + (a->count > 1 && a->num[1] >= 1.0f ? (uint32_t)a->num[1] : 2u) || e->now >= b->amb.patience_until) {
		spot_leave(b, 0);
		return BT_SUCCESS;
	}
	b->wish.move = BC_MOVE_NONE;
	b->wish.crouch = 1;
	if (one_within(b, reach)) {
		bc_fire_at_will(b);
		return BT_RUNNING;
	}
	b->wish.hold_fire = 1;
	{
		/* its eyes on his way out of the spawn, swept as camp's, a look at
		 * a noise now and then */
		float yaw = atan2f(am->spawn.y - me->pos.y, am->spawn.x - me->pos.x) + 0.7f * sinf(0.7f * (float)fmod(e->now, 1000.0) + b->sweep_phase);
		bl_vec3 n;

		b->wish.look = BC_LOOK_POINT;
		if (bc_senses_search(&b->senses, &e->sense, e->now, &n, NULL) && fmod(e->now + (double)b->sweep_phase, 6.0) < 2.0) {
			b->wish.look_at = n;
		} else {
			b->wish.look_at.x = me->pos.x + cosf(yaw) * 30.0f;
			b->wish.look_at.y = me->pos.y + sinf(yaw) * 30.0f;
			b->wish.look_at.z = me->pos.z;
		}
	}
	return BT_RUNNING;
}

void bc_do_ambush_stop(void *bot, const bt_args *a)
{
	bc_bot *b = bot;

	(void)a;
	b->e->stats.action_stops++;
	/* broken off (a fight, a flinch): the spot is kept (its claim runs
	 * out by itself), and its wait, taken up again on it, with what came
	 * meanwhile -- a hit, a kill -- counted */
	b->amb.waiting = 0;
	bc_move_stop(b);
}
