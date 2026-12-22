/* skill_fight.c -- Fighting a man: whom, from how far, when to pull
 * Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
 *
 * The reasons are in skills.h. The server's side (lib_botlink trigger):
 * a held primary with the gun out fires the server's own hit test along
 * the bot's facing, at the gun's interval, one round off the magazine
 * each; with the spade out it swings (reach 3, every 0.25 s) and, when
 * the swing meets no man, digs what it meets. So the trigger must come
 * up when the head is not on him -- a spade swung at nothing eats the
 * wall.
 */
#include <math.h>
#include <string.h>

#include "brain.h"
#include "lsd_core.h"

/* aosbot Level.cpp:57-68 */
static const bc_level_row LEVELS[10] = {
	/* aggr  dodge crouch sprint reload sense  dig   nade */
	{ 0.20f, 0.10f, 0.10f, 0.30f, 0.05f, 0.06f, 0.05f, 0.05f },
	{ 0.28f, 0.20f, 0.16f, 0.38f, 0.14f, 0.15f, 0.14f, 0.14f },
	{ 0.36f, 0.30f, 0.22f, 0.45f, 0.24f, 0.25f, 0.24f, 0.24f },
	{ 0.44f, 0.40f, 0.28f, 0.52f, 0.34f, 0.35f, 0.34f, 0.34f },
	{ 0.52f, 0.50f, 0.35f, 0.58f, 0.44f, 0.45f, 0.44f, 0.44f },
	{ 0.60f, 0.58f, 0.42f, 0.64f, 0.54f, 0.55f, 0.54f, 0.54f },
	{ 0.68f, 0.66f, 0.48f, 0.70f, 0.64f, 0.65f, 0.64f, 0.64f },
	{ 0.76f, 0.74f, 0.54f, 0.76f, 0.74f, 0.75f, 0.74f, 0.74f },
	{ 0.85f, 0.82f, 0.60f, 0.82f, 0.85f, 0.86f, 0.85f, 0.85f },
	{ 0.95f, 0.90f, 0.66f, 0.88f, 0.95f, 0.96f, 0.95f, 0.95f }
};

/* aosbot AI.cpp:77-93 (WeaponProfile) and Ammo.cpp; the interval and the
 * spread are the server's (lib_bot WEAPON.fire, WEAPON.spread) */
static const bc_gun_row GUNS[3] = {
	{ 120.0f, 0.50f, 0.15f, 0.35f, 0.50f, 1.10f, 2.5f, 10, 0.006f, 60 },   /* rifle */
	{  80.0f, 0.10f, 0.35f, 0.80f, 0.40f, 0.90f, 2.5f, 30, 0.012f, 150 },  /* smg */
	{  35.0f, 1.00f, 0.10f, 0.20f, 0.70f, 1.40f, 0.5f, 6, 0.024f, 54 }     /* shotgun: a shell */
};

const bc_level_row *bc_level(int level)
{
	if (level < 1) level = 1;
	if (level > 10) level = 10;
	return &LEVELS[level - 1];
}

const bc_gun_row *bc_gun(int gun)
{
	return &GUNS[gun >= 0 && gun <= 2 ? gun : 0];
}

static float clampf(float v, float lo, float hi)
{
	return v < lo ? lo : v > hi ? hi : v;
}

float bc_ammo_left(const bc_bot *b)
{
	const bl_player *me = bc_me(b);

	return ((float)me->mag + (float)me->reserve) / (float)bc_gun(me->gun)->load;
}

float bc_gun_reach(const bc_bot *b)
{
	const bc_gun_row *g = bc_gun(bc_me(b)->gun);

	return g->reach * (0.75f + 0.23f * bc_level(b->level)->aggression);
}

float bc_engage_range(const bc_bot *b)
{
	return bc_gun_reach(b) * b->fight.engage_frac;
}

/* ANSWERED, NOT IGNORED (the owner, babel, 2026-12-09: "when I camp 90
 * meters away from the enemy tower they never fire back at me ... But I can
 * shoot them down"). The opening range is a whim: how far off a man is
 * worth opening fire on. The man who has lately shot one of the team from
 * afar is answered as far as the gun reaches. (Its own shooter, at any
 * range, was tried too: in the camper's scene it changed nothing -- his
 * men die of the first round -- and in a 6 against 6 by night it kept the
 * two sides shooting at each other's lamps from afar, unresolved.) */
static const double FAR_SHOT_SECS = 20.0;   /* the man who shot one of the team from afar */

int bc_far_shooter(const bc_bot *b, bl_vec3 *from)
{
	return bc_team_far_shooter(b->e, bc_me(b)->team, from);
}

int bc_team_far_shooter(const bc_engine *e, int team, bl_vec3 *from)
{
	int p;

	if (team < 1 || team > 2 || e->now - e->far_shot[team - 1].at > FAR_SHOT_SECS)
		return -1;
	p = e->far_shot[team - 1].pid;
	if (p < 0 || p >= BL_MAX_PLAYERS || e->w.players[p].state != BL_ALIVE || e->w.players[p].team == team)
		return -1;
	if (from) *from = e->far_shot[team - 1].from;
	return p;
}

float bc_fire_range(const bc_bot *b)
{
	int t = b->fight.target;

	if (t >= 0 && t == bc_far_shooter(b, NULL))
		return bc_gun_reach(b);
	return bc_engage_range(b);
}

float bc_hold_range(const bc_bot *b)
{
	float engage = bc_engage_range(b);
	const float *t = b->persona.trait;
	/* the character: a marksman and a careful bot stay out, a pusher closes */
	float ch = clampf(1.0f + 0.5f * (t[BC_T_MARKSMAN] - 1.0f) + 0.3f * (t[BC_T_CAUTION] - 1.0f) -
	                  0.4f * (t[BC_T_AGGRESSION] - 1.0f), 0.5f, 2.5f);
	float hold = clampf(engage * 0.35f, 6.0f, 18.0f) * ch;

	return hold > engage * 0.8f ? engage * 0.8f : hold;
}

float bc_close_range(const bc_bot *b)
{
	return bc_hold_range(b) * 1.35f;
}

static float rank(const bl_player *me, bl_vec3 p)
{
	float dx = p.x - me->pos.x, dy = p.y - me->pos.y, dz = 0.5f * (p.z - me->pos.z);

	return dx * dx + dy * dy + dz * dz;
}

void bc_fight_select(bc_bot *b)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bc_senses *s = &b->senses;
	bc_fight *f = &b->fight;
	int held = f->target, nearest = -1, shooter = -1, i, pick;
	float best = 1e30f;

	for (i = 0; i < BL_MAX_PLAYERS; i++)
		if (s->k[i].visible) {
			float r = rank(me, s->k[i].pos);

			if (r < best) { best = r; nearest = i; }
		}
	if (s->threat.valid && s->threat.by != BL_NO_PLAYER && e->now - s->threat.at < 8.0 &&
	    s->k[s->threat.by].visible)
		shooter = s->threat.by;

	if (held >= 0) {
		const bl_player *t = &e->w.players[held];

		if (t->state != BL_ALIVE || t->team == me->team) {
			if (t->state != BL_ALIVE)
				f->kill_at = e->now;
			held = -1;
		}
	}
	pick = held;
	if (held >= 0 && s->k[held].visible) {
		if (nearest != held && e->now - f->target_since >= 1.2 &&
		    best < 0.25f * rank(me, s->k[held].pos))
			pick = nearest;
	} else if (held >= 0) {
		double grace = s->n_visible > 0 ? 0.35 : 1.5;

		if (shooter >= 0) pick = shooter;
		else if (e->now - s->k[held].seen_at > grace) pick = nearest;
	} else {
		pick = shooter >= 0 ? shooter : nearest;
	}
	{
		/* what its leader fights, it fights (skill_squad.c) */
		int sq = bc_squad_target(b);

		if (sq >= 0 && s->k[sq].visible) pick = sq;
	}
	if (pick != f->target) {
		f->target = pick;
		f->target_since = e->now;
		if (pick >= 0) {
			/* a new man: a new opening distance, a new whim */
			f->engage_frac = clampf(b->style_engage + bc_rng_range(&b->rng, -0.225f, 0.225f),
			                        0.55f, 1.0f);
			f->melee = bc_frand(b) < 0.08f;
		}
		f->strafing = 0;
	}
	if (bc_would_fire(b))
		f->reach_at = e->now;
}

/* floor (or a wall) all the way a jump that way would carry it: 1 to 3
 * voxels on, within a voxel of the feet */
static int jump_safe(const bc_bot *b, float mx, float my)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	int fz = (int)floorf(me->pos.z + 2.75f), k;

	if (!e->have_map)
		return 1;
	for (k = 1; k <= 3; k++) {
		int x = (int)floorf(me->pos.x + mx * (float)k), y = (int)floorf(me->pos.y + my * (float)k);

		if (bc_floor_near(e->map, x, y, fz) < 0 && !bc_map_solid(e->map, x, y, fz - 1))
			return 0;
	}
	return 1;
}

/* FIGHT HERE (the owner, babel: "when something in mind, fight in place ...
 * bots going back and forth, like going down to fight, then change mind").
 * A bot on its way to something fights the man it meets from where it is:
 * it dodges about its stand, closes on nobody, follows nobody who hides,
 * and is done with a man it cannot hit from there; then it goes on with
 * what it was doing, from where it was. (A chase is for a bot whose purpose
 * he is.) The stand is where the fight found it, the same one through the
 * looks it has at him between two pieces of cover. */
static const float STAND_R = 1.2f;       /* as far from it as dodging takes the body */
static const double STAND_SECS = 3.0;    /* not fighting for that long, or gone from it: a new one */

static void strafe(bc_bot *b, bl_vec3 at, float flat, float hold, int melee, const bl_vec3 *stand, float dt)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_level_row *lv = bc_level(b->level);
	bc_fight *f = &b->fight;
	int flinch = e->now - b->senses.hurt_at < 1.5;
	float fl = flinch ? 1.6f : 1.0f;       /* aosbot kFlinchScale */
	float tx = at.x - me->pos.x, ty = at.y - me->pos.y, radial, side, mx, my, l, back;
	int tries;

	if (flat > 1e-3f) { tx /= flat; ty /= flat; }
	if (e->now >= f->strafe_until || f->strafe_dir == 0) {
		f->strafe_dir = bc_frand(b) < 0.5f ? -1 : 1;
		f->orbit_bias = bc_rng_range(&b->rng, -0.3f, 0.3f);
		f->strafe_until = e->now + (double)bc_rng_range(&b->rng, 0.35f, 1.10f);
	}
	radial = f->orbit_bias;
	if (flat > hold) radial += clampf((flat - hold) / (hold > 1.0f ? hold : 1.0f), 0.0f, 1.0f);
	if (flat < 0.45f * hold) radial -= 0.35f;
	radial = clampf(radial, -0.5f, 1.0f);
	side = clampf(lv->dodge * b->style_dodge * fl * 1.6f, 0.0f, 1.0f);
	if (melee) { radial = 1.0f; side = 0.0f; }
	if (stand) radial = f->orbit_bias;     /* neither nearer nor farther */

	mx = my = 0.0f;                        /* still, unless a way is found below */
	back = stand ? sqrtf((stand->x - me->pos.x) * (stand->x - me->pos.x) + (stand->y - me->pos.y) * (stand->y - me->pos.y)) : 0.0f;
	if (back > STAND_R) {
		/* off its stand: back over it, or (no floor that way) still */
		mx = (stand->x - me->pos.x) / back; my = (stand->y - me->pos.y) / back;
		if (!bc_walk_safe(b, mx, my)) mx = my = 0.0f;
	}
	for (tries = 0; tries < 3 && back <= STAND_R; tries++) {
		float d = (float)f->strafe_dir;

		mx = -ty * d * side + tx * radial;
		my = tx * d * side + ty * radial;
		l = sqrtf(mx * mx + my * my);
		if (l < 0.3f) { mx = my = 0.0f; break; }
		mx /= l; my /= l;
		if (bc_walk_safe(b, mx, my))
			break;
		/* an edge or the sea that way: the other side, then stand */
		if (tries == 0) {
			f->strafe_dir = -f->strafe_dir;
			f->strafe_until = e->now + (double)bc_rng_range(&b->rng, 0.4f, 0.9f);
		} else if (tries == 1) {
			side = 0.0f;
			radial = radial > 0.0f ? -0.5f : 0.0f;
		} else {
			mx = my = 0.0f;
		}
	}
	b->wish.move = BC_MOVE_FREE;
	b->wish.mx = mx;
	b->wish.my = my;

	if (!melee) {
		/* crouch in bouts; a jump now and then when just hit */
		if (e->now < f->crouch_until) {
			b->wish.crouch = 1;
		} else if (e->now >= f->crouch_cd_until &&
		           bc_frand(b) < 1.1f * lv->crouch * b->style_crouch * fl * dt) {
			f->crouch_until = e->now + (double)bc_rng_range(&b->rng, 0.35f, 1.20f);
			f->crouch_cd_until = f->crouch_until + (double)bc_rng_range(&b->rng, 1.6f, 4.4f);
			b->wish.crouch = 1;
		}
		if (flinch && !b->wish.crouch && e->now >= f->jump_cd_until && (mx != 0.0f || my != 0.0f) &&
		    bc_frand(b) < 1.5f * lv->dodge * b->style_dodge * dt && jump_safe(b, mx, my)) {
			f->jump_cd_until = e->now + (double)bc_rng_range(&b->rng, 2.0f, 5.0f);
			b->wish.jump = 1;
		}
	}
}

bt_status bc_do_fight(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bc_fight *f = &b->fight;
	const bc_known *k;
	float dx, dy, dz, flat, hold;
	int t = f->target, melee, st, here = a && a->count > 0 && !strcmp(a->text[0], "here");

	if (t < 0)
		return e->now - f->kill_at < 0.5 ? BT_SUCCESS : BT_FAILURE;
	k = &b->senses.k[t];
	dx = k->pos.x - me->pos.x; dy = k->pos.y - me->pos.y; dz = k->pos.z - me->pos.z;
	flat = sqrtf(dx * dx + dy * dy);
	melee = (me->mag == 0 && me->reserve == 0) ||
	        (f->melee && flat <= 5.0f && fabsf(dz) <= 4.0f) ||
	        (me->mag == 0 && flat <= 4.0f);
	hold = melee ? 0.0f : bc_hold_range(b);
	b->wish.tool = melee ? BL_TOOL_SPADE : BL_TOOL_GUN;
	b->wish.crouch = b->wish.jump = 0;

	here = here && !melee;
	if (here) {
		if (k->visible && !bc_would_fire(b))
			return BT_FAILURE;      /* nothing to be done about him from here */
		if (f->here_at <= 0.0 || e->now - f->here_at > STAND_SECS ||
		    (me->pos.x - f->stand.x) * (me->pos.x - f->stand.x) + (me->pos.y - f->stand.y) * (me->pos.y - f->stand.y) >
		    4.0f * STAND_R * STAND_R)
			f->stand = me->pos;         /* (gone from it meanwhile, on its way: a new stand where it is) */
		f->here_at = e->now;
		if (!k->visible) {
			/* he is behind something: the head on the place */
			b->wish.look = BC_LOOK_POINT;
			b->wish.look_at = k->pos;
			b->wish.move = BC_MOVE_NONE;
			b->wish.fire_pid = -1;
			f->strafing = 0;
			return BT_RUNNING;
		}
	}
	if (!k->visible) {
		/* lost a moment ago: to where he was, the head on the place while
		 * the place is in its sight; round a wall, where it goes */
		if (flat < 24.0f && bc_sight_clear(e->have_map ? e->map : NULL, me->pos, k->pos)) {
			b->wish.look = BC_LOOK_POINT;
			b->wish.look_at = k->pos;
		}
		b->wish.fire_pid = -1;
		f->strafing = 0;
		bc_move_to(b, k->pos, 2.0f);
		return BT_RUNNING;
	}
	b->wish.look = BC_LOOK_TARGET;
	b->wish.look_pid = (int16_t)t;
	b->wish.fire_pid = (int16_t)t;

	if (!here && flat > (melee ? 2.0f : bc_close_range(b)) && !(f->strafing && flat < hold * 1.6f)) {
		float gx = b->wish.goal.x - k->pos.x, gy = b->wish.goal.y - k->pos.y;
		float radius = melee ? 1.0f : clampf(hold * 0.8f, 2.0f, 12.0f);

		f->strafing = 0;
		/* chase: a new route only when he has moved from the old goal
		 * (aosbot replanned every 0.8 s) */
		if (b->mv.goal_set &&
		    (b->mv.state == BC_MV_PLANNING || b->mv.state == BC_MV_FOLLOWING) &&
		    (gx * gx + gy * gy < 16.0f + 0.03f * flat * flat || e->now < f->chase_at))
			st = bc_move_to(b, b->wish.goal, b->wish.radius);
		else {
			st = bc_move_to(b, k->pos, radius);
			f->chase_at = e->now + 0.8;
		}
		if (st != BC_MV_FAILED && st != BC_MV_ARRIVED)
			return BT_RUNNING;
		/* no way to him: fight from here */
	}
	f->strafing = 1;
	strafe(b, k->pos, flat, hold, melee, here ? &f->stand : NULL, dt);
	return BT_RUNNING;
}

int bc_would_fire(const bc_bot *b)
{
	const bl_player *me = bc_me(b);
	int t = b->fight.target;
	float dx, dy;

	if (t < 0 || !b->senses.k[t].visible)
		return 0;
	/* no rounds in the gun nor besides: nothing to fire at will (a man the
	 * server disarmed -- a hostage -- walks on without aiming at anybody) */
	if (me->mag == 0 && me->reserve == 0)
		return 0;
	dx = b->senses.k[t].pos.x - me->pos.x;
	dy = b->senses.k[t].pos.y - me->pos.y;
	return sqrtf(dx * dx + dy * dy) <= bc_fire_range(b);
}

void bc_fire_at_will(bc_bot *b)
{
	int t = b->fight.target;

	if (!bc_would_fire(b))
		return;
	b->wish.look = BC_LOOK_TARGET;
	b->wish.look_pid = (int16_t)t;
	b->wish.fire_pid = (int16_t)t;
	b->wish.tool = BL_TOOL_GUN;
}

/* A team-mate in the line (aosbot AI.cpp:7864): within 0.75 of the ray,
 * between the muzzle and the man, along the head `o` (the one the round
 * goes by). 1 and, in *side, which side of the ray
 * the nearest such one is (+1 right, -1 left, as the facing's right). */
static int mate_in_line_side(const bc_bot *b, bl_vec3 o, float tdist, float *side)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	int i;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bl_player *p = &e->w.players[i];
		float dx, dy, dz, t, ox, oy, rz;

		if (i == b->pid || p->state != BL_ALIVE || p->team != me->team)
			continue;
		dx = p->pos.x - me->pos.x; dy = p->pos.y - me->pos.y; dz = p->pos.z - me->pos.z;
		t = dx * o.x + dy * o.y + dz * o.z;
		if (t <= 0.4f || t >= tdist + 0.5f)
			continue;
		ox = dx - o.x * t;
		oy = dy - o.y * t;
		if (ox * ox + oy * oy > 0.75f * 0.75f)
			continue;
		rz = me->pos.z + o.z * t;
		if (rz >= p->pos.z - 0.6f && rz <= p->pos.z + 2.8f) {
			if (side)
				*side = ox * -o.y + oy * o.x >= 0.0f ? 1.0f : -1.0f;
			return 1;
		}
	}
	return 0;
}

static int mate_in_line(const bc_bot *b, bl_vec3 o, float tdist)
{
	return mate_in_line_side(b, o, tdist, NULL);
}

int bc_fight_clear_line(const bc_bot *b, float dist, float *mx, float *my)
{
	const bl_player *me = bc_me(b);
	float side, fl = sqrtf(me->ori.x * me->ori.x + me->ori.y * me->ori.y), rx, ry;
	int k;

	if (fl < 1e-4f || !mate_in_line_side(b, me->ori, dist, &side))
		return 0;
	/* across the line, away from the side he is on; the other side if
	 * that is no floor */
	rx = -me->ori.y / fl; ry = me->ori.x / fl;
	for (k = 0; k < 2; k++, side = -side)
		if (bc_walk_safe(b, -side * rx, -side * ry)) {
			*mx = -side * rx; *my = -side * ry;
			return 1;
		}
	return 0;
}

/* THE GUN'S OWN DISCIPLINE, the gun out and loaded: no round while a
 * team-mate is in the line of a round `len` long along the head `o`;
 * else bursts and gaps, the gun's (bc_gun_row) */
static uint8_t rhythm(bc_bot *b, bl_vec3 o, float len)
{
	bc_engine *e = b->e;
	const bc_gun_row *g = bc_gun(bc_me(b)->gun);
	bc_fight *f = &b->fight;

	if (e->now >= f->ff_until && mate_in_line(b, o, len))
		f->ff_until = e->now + 0.35;
	if (e->now < f->ff_until) {
		f->burst_until = 0.0;
		return 0;
	}
	if (e->now < f->burst_until)
		return BL_M_PRIMARY;
	if (e->now >= f->gap_until) {
		float burst = bc_rng_range(&b->rng, g->burst_min, g->burst_max);
		float gap = bc_rng_range(&b->rng, g->gap_min, g->gap_max);

		f->burst_until = e->now + (double)burst;
		f->gap_until = e->now + (double)(gap > burst ? gap : burst + 0.1f);
		return BL_M_PRIMARY;
	}
	return 0;
}

uint8_t bc_fight_trigger(bc_bot *b, int on_target, float dist)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bc_fight *f = &b->fight;

	if (b->wish.fire_pid < 0 || !on_target || e->hold_fire) {
		f->burst_until = 0.0;
		return 0;
	}
	if (b->wish.tool == BL_TOOL_SPADE)
		return (me->tool == BL_TOOL_SPADE && dist < 3.3f) ? BL_M_PRIMARY : 0;
	if (me->tool != BL_TOOL_GUN || me->mag == 0 || e->now < f->reloading_until ||
	    e->now < f->fire_block_until || dist > bc_fire_range(b) || dist >= 126.0f)
		return 0;
	return rhythm(b, me->ori, dist);
}

int bc_reload_act(bc_bot *b)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_gun_row *g = bc_gun(me->gun);
	const bc_level_row *lv = bc_level(b->level);
	bc_fight *f = &b->fight;
	int fighting = b->wish.fire_pid >= 0 || b->senses.n_visible > 0, wanted;

	if (me->tool != BL_TOOL_GUN || me->reserve == 0 || me->mag >= g->mag ||
	    e->now < f->reloading_until) {
		f->reload_since = 0.0;
		return 0;
	}
	wanted = me->mag == 0 ||
	         (!fighting && (float)me->mag <= (0.10f + 0.40f * lv->reload) * (float)g->mag);
	if (!wanted) {
		f->reload_since = 0.0;
		return 0;
	}
	if (f->reload_since == 0.0)
		f->reload_since = e->now;
	/* it has to be noticed first: 1.24 s at level 1, 0.21 at 10 */
	if (e->now - f->reload_since < (double)(1.30f - 1.15f * lv->reload))
		return 0;
	f->reload_since = 0.0;
	f->reloading_until = e->now + (double)(me->gun == BL_GUN_SHOTGUN
	                     ? g->reload_secs * (float)(g->mag - me->mag) : g->reload_secs);
	return 1;
}

/* --- suppress <place> [secs] ---------------------------------------------
 *
 * Covering fire on a place: rounds at it, whether or not a man is seen
 * there (the owner, 17 Dec: "call for a suppress fire on a position").
 * A round that passes close by a man is one he is shot at by (engine.c,
 * the near miss): a bot there takes cover, a person keeps his head down.
 *
 * The place is a point, a ping's on a surface or a place in the air. The
 * bot stands where it is, the gun out, the head on a point about the
 * place: within SUP_SWEEP of it, across the line of fire, a new one at
 * each burst and gap of its gun (a rifle's slow aimed rounds, an SMG's
 * bursts, a shell). The trigger (bc_place_trigger) comes up only when the
 * round's line, as the server casts it, reaches the place -- passes
 * within SUP_SWEEP and a voxel of it, and is not stopped by a wall short
 * of it by more than that -- and no team-mate is anywhere in that line:
 * the sweep is bounded by the place, and a team-mate standing at the
 * place or in the way takes no round, whichever point the head is on. A
 * man in sight in reach is still shot at first (engine.c: the wish holds
 * no fire).
 *
 * RUNNING while it fires; SUCCESS after secs; FAILURE no such place, the
 * place out of its sight or its gun's reach (bc_place_in_reach), no round
 * left. A ping it answers is answered when it ends. */
static const float SUP_SWEEP = 1.5f;        /* voxels about the place the rounds go */

int bc_place_in_reach(const bc_bot *b, bl_vec3 p)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	float dx = p.x - me->pos.x, dy = p.y - me->pos.y, dz = p.z - me->pos.z;
	float d = sqrtf(dx * dx + dy * dy + dz * dz), k;
	bl_vec3 q;

	if (d > bc_gun_reach(b))
		return 0;
	if (d < 1.0f || !e->have_map)
		return 1;
	/* a point on a surface: the air before it, on the eye's side */
	k = 0.6f / d;
	q.x = p.x - dx * k; q.y = p.y - dy * k; q.z = p.z - dz * k;
	return bc_sight_clear(e->map, me->pos, q);
}

uint8_t bc_place_trigger(bc_bot *b, bl_vec3 ori)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_fight *f = &b->fight;
	bl_vec3 p = f->sup_at;
	float reach = bc_gun_reach(b), from[3], to[3], len = reach;
	float dx = p.x - me->pos.x, dy = p.y - me->pos.y, dz = p.z - me->pos.z;
	float t = dx * ori.x + dy * ori.y + dz * ori.z, ox, oy, oz;
	int hit[3];

	if (!f->sup_on || me->tool != BL_TOOL_GUN || me->mag == 0 || e->now < f->reloading_until ||
	    e->now < f->fire_block_until || !e->have_map || t <= 0.0f)
		return 0;
	/* the line passes by the place */
	ox = dx - ori.x * t; oy = dy - ori.y * t; oz = dz - ori.z * t;
	if (ox * ox + oy * oy + oz * oz > (SUP_SWEEP + 1.0f) * (SUP_SWEEP + 1.0f))
		return 0;
	/* and the round gets there: where the server's ray meets a block */
	from[0] = me->pos.x; from[1] = me->pos.y; from[2] = me->pos.z;
	to[0] = from[0] + ori.x * reach; to[1] = from[1] + ori.y * reach; to[2] = from[2] + ori.z * reach;
	if (bc_lsd_cast_ray(e->map, from, to, hit)) {
		float hx = (float)hit[0] + 0.5f - from[0], hy = (float)hit[1] + 0.5f - from[1], hz = (float)hit[2] + 0.5f - from[2];

		len = sqrtf(hx * hx + hy * hy + hz * hz);
	}
	if (len < t - (SUP_SWEEP + 1.0f))
		return 0;
	return rhythm(b, ori, len);
}

bt_status bc_do_suppress(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_gun_row *g = bc_gun(me->gun);
	bc_fight *f = &b->fight;
	const char *place = a->count > 0 ? a->text[0] : NULL;
	bl_vec3 p;

	(void)dt;
	if (!place || !bc_place_of(b, place, &p) || !e->have_map) {
		f->sup_on = 0;
		bc_ping_answered(b, place);
		return BT_FAILURE;
	}
	if (!f->sup_on) {
		f->sup_on = 1;
		f->sup_until = e->now + (a->count > 1 && a->num[1] > 0.0f ? (double)a->num[1] : 8.0);
		f->sup_next = 0.0;
	}
	if (e->now >= f->sup_until) {
		f->sup_on = 0;
		bc_ping_answered(b, place);
		return BT_SUCCESS;
	}
	/* the rounds it keeps for itself (keep, a fraction of a full load) */
	if (!bc_place_in_reach(b, p) || (me->mag == 0 && me->reserve == 0) ||
	    (a->count > 2 && bc_ammo_left(b) < a->num[2])) {
		f->sup_on = 0;
		bc_ping_answered(b, place);
		return BT_FAILURE;
	}
	f->sup_at = p;
	if (e->now >= f->sup_next) {
		/* a point about the place, across the line of fire: sideways
		 * and up or down, within SUP_SWEEP */
		float dx = p.x - me->pos.x, dy = p.y - me->pos.y, l = sqrtf(dx * dx + dy * dy);
		float u = bc_rng_range(&b->rng, -1.0f, 1.0f), v = bc_rng_range(&b->rng, -1.0f, 1.0f);
		float n = sqrtf(u * u + v * v);

		if (n > 1.0f) { u /= n; v /= n; }
		f->sup_aim = p;
		if (l > 1e-3f) {
			f->sup_aim.x += -dy / l * u * SUP_SWEEP;
			f->sup_aim.y += dx / l * u * SUP_SWEEP;
		}
		f->sup_aim.z += v * SUP_SWEEP;
		f->sup_next = e->now + (double)(g->burst_max + g->gap_max);
	}
	b->wish.move = BC_MOVE_NONE;
	b->wish.tool = BL_TOOL_GUN;
	b->wish.look = BC_LOOK_POINT;
	b->wish.look_at = f->sup_aim;
	b->wish.fire_place = 1;
	return BT_RUNNING;
}

void bc_do_suppress_stop(void *bot, const bt_args *a)
{
	bc_bot *b = bot;

	(void)a;
	b->fight.sup_on = 0;
	bc_do_stop(bot, a);
}
