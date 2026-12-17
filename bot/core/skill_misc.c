/* skill_misc.c -- The other leaves: go, look into, roam, follow, hold,
 * retreat, ping, use, lamp, obey
 * Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
 *
 * Each is asked again at every decision and re-states its wishes
 * (skills.h); what it remembers is in the bot. The reasons that are
 * aosbot's are marked; retreat, ping and use are new and their numbers
 * are first guesses.
 *
 *  - INVESTIGATE. aosbot turned its head to a noise and never its feet.
 *    Here the bot goes: to within sight of the place, then looks round
 *    it (three looks, a second or so each) with the human aim, and then
 *    FORGETS that place -- or it would go back to it for ever.
 *  - ROAM is never "stand". With nothing known a bot walks to where its
 *    team last met the other (the engine remembers), else to the other
 *    team's base, else anywhere -- the floor nearest its own level, not
 *    the topmost (aosbot's bots took to the roofs), never the sea.
 *  - FOLLOW keeps a station 3 voxels from its man at a bearing of the
 *    bot's own (aosbot kStation), so three followers are not a queue.
 *  - HOLD watches: the head sweeps +-29 degrees about the bearing to
 *    where the enemy is thought to be, 14 s a sweep (aosbot's standing
 *    watch); a head held still is a tripod.
 *  - RETREAT is to a place the threat cannot see (bc_find_cover), at a
 *    run, back turned; it ends hidden, or after 10 s.
 *  - PING. A bot low on teamwork lets occasions pass (half the time at
 *    teamwork 1) and waits longer before the next (10 s / teamwork). A
 *    place the team already has a ping of that kind near is not pinged
 *    again. The server allows a ping a second from one player.
 *  - USE asks the server to use an inventory item ("inv <name> [x y
 *    z]"). The engine knows no item by name: what it holds is told
 *    (item.<name>=<count>), when to use it is the item's own tree.
 */
#include <math.h>
#include <stdio.h>
#include <string.h>

#include "brain.h"
#include "vocab.h"

static float flat_dist(bl_vec3 a, bl_vec3 b)
{
	float dx = a.x - b.x, dy = a.y - b.y;

	return sqrtf(dx * dx + dy * dy);
}

int bc_mates_within(const bc_bot *b, bl_vec3 at, float radius)
{
	const bl_player *me = bc_me(b);
	int i, n = 0;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bl_player *p = &b->e->w.players[i];

		if (i != b->pid && p->state == BL_ALIVE && p->team == me->team &&
		    flat_dist(p->pos, at) <= radius)
			n++;
	}
	return n;
}

int bc_nearest_mate(const bc_bot *b, float *dist)
{
	const bl_player *me = bc_me(b);
	float best = 1e30f;
	int i, who = -1;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bl_player *p = &b->e->w.players[i];
		float d;

		if (i == b->pid || p->state != BL_ALIVE || p->team != me->team)
			continue;
		d = flat_dist(p->pos, me->pos);
		if (d < best) { best = d; who = i; }
	}
	if (dist) *dist = best;
	return who;
}

int bc_enemy_group(bc_bot *b, int n, float radius, bl_vec3 *out)
{
	bc_engine *e = b->e;
	const bc_senses *s = &b->senses;
	int i, j, best = 0;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		bl_vec3 sum;
		int c = 0;

		if (!s->k[i].visible && bc_senses_confidence(s, &e->sense, i, e->now) < 0.6f)
			continue;
		sum.x = sum.y = sum.z = 0.0f;
		for (j = 0; j < BL_MAX_PLAYERS; j++) {
			float dx, dy, dz;

			if (!s->k[j].visible && bc_senses_confidence(s, &e->sense, j, e->now) < 0.6f)
				continue;
			dx = s->k[j].pos.x - s->k[i].pos.x;
			dy = s->k[j].pos.y - s->k[i].pos.y;
			dz = s->k[j].pos.z - s->k[i].pos.z;
			if (dx * dx + dy * dy + dz * dz > radius * radius)
				continue;
			sum.x += s->k[j].pos.x; sum.y += s->k[j].pos.y; sum.z += s->k[j].pos.z;
			c++;
		}
		if (c >= n && c > best) {
			best = c;
			if (out) {
				out->x = sum.x / (float)c; out->y = sum.y / (float)c; out->z = sum.z / (float)c;
			}
		}
	}
	return best;
}

/* THE PLACES a tree may name, in one table: the name, another name it
 * answers to, and its line for whoever writes a tree (VOCAB.md and the
 * editor's schema are written from it; the compiler refuses a place that
 * is not here). The enum is the table's order. */
enum { PL_SELF, PL_ENEMY, PL_GROUP, PL_LAST_SEEN, PL_NOISE, PL_THREAT, PL_SEARCH, PL_PING, PL_CALLER,
       PL_ORDER, PL_MATE, PL_LEADER, PL_COVER, PL_HOT, PL_ENEMY_AREA, PL_RUMOUR, PL_VANTAGE, PL_AMBUSH,
       PL_OWN_BASE, PL_ENEMY_BASE, PL_OWN_INTEL, PL_ENEMY_INTEL, PL_THIEF, PL_CARRIER, PL_INTERCEPT,
       PL_FAR_SHOOTER, PL_COUNT };

static const struct { const char *name, *alias, *doc; } PLACES[PL_COUNT] = {
	{ "self", NULL, "where it stands" },
	{ "enemy", NULL, "the man it fights, else the nearest in sight, else the nearest it knows of" },
	{ "group", "enemy_group", "the middle of two or more known enemies within 6 of one another" },
	{ "last_seen", NULL, "where somebody left its sight, while that is fresh" },
	{ "noise", NULL, "what it heard, while that is fresh" },
	{ "threat", NULL, "where a hit seemed to come from, in the last 8 s" },
	{ "search", NULL, "the place most worth searching: the freshest of the last three, or a sighting it was told of" },
	{ "ping", NULL, "the ping it answers (the caller himself for a call for help)" },
	{ "caller", NULL, "the one whose ping it answers, where he is now" },
	{ "order", NULL, "where the server's order points (the man, for an order to hunt or follow)" },
	{ "mate", NULL, "the nearest team-mate" },
	{ "leader", NULL, "the leader it follows" },
	{ "cover", NULL, "the nearest place the enemy, or what last hit it, cannot see" },
	{ "hot", NULL, "where its team last met the other, in the last minute" },
	{ "enemy_area", NULL, "where the enemy is expected: `hot`, else his base" },
	{ "rumour", NULL, "the freshest rumour of the enemy (the score `rumour`)" },
	{ "vantage", NULL, "the best free perch for its gun" },
	{ "ambush", NULL, "the best free ambush spot by the enemy's spawn (see the score `ambush`)" },
	{ "own_base", NULL, "its team's base" },
	{ "enemy_base", "their_base", "the other team's base" },
	{ "own_intel", "our_intel", "its team's intel, where it is now" },
	{ "enemy_intel", "their_intel", "the other team's intel, where it is now" },
	{ "thief", NULL, "the enemy who carries this team's intel (the world shows a carrier to everybody)" },
	{ "carrier", NULL, "the team-mate who carries the other team's intel" },
	{ "intercept", NULL, "where to cut the thief off on his way home" },
	{ "far_shooter", NULL, "the man who lately shot one of its team from afar: where he is, if it sees him; else where the shots came from" },
};
/* and, beside those, any place a server script named: written `@name`
 * in a tree, set with place.<name>= (engine.c, THE BRIDGE) */

int bc_place_count(void) { return PL_COUNT; }

int bc_place_at(int i, const char **name, const char **alias, const char **doc)
{
	if (i < 0 || i >= PL_COUNT)
		return 0;
	if (name) *name = PLACES[i].name;
	if (alias) *alias = PLACES[i].alias;
	if (doc) *doc = PLACES[i].doc;
	return 1;
}

int bc_place_of(bc_bot *b, const char *name, bl_vec3 *out)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_senses *s = &b->senses;
	int team = me->team, other = team == 1 ? 2 : 1, i, pl = PL_SELF;
	const bl_object *o = NULL;

	if (name && name[0] == '@')         /* a place a server script named */
		return bc_splace_get(b, name + 1, out);
	if (name) {
		for (pl = 0; pl < PL_COUNT; pl++)
			if (!strcmp(name, PLACES[pl].name) || (PLACES[pl].alias && !strcmp(name, PLACES[pl].alias)))
				break;
	}
	switch (pl) {
	case PL_SELF:
		*out = me->pos;
		return 1;
	case PL_ENEMY:
		i = b->fight.target >= 0 ? b->fight.target : s->nearest >= 0 ? s->nearest : s->nearest_known;
		if (i < 0) return 0;
		*out = s->k[i].pos;
		return 1;
	case PL_LAST_SEEN:
		if (!s->lost.valid || e->now - s->lost.at > (double)e->sense.memory) return 0;
		*out = s->lost.pos;
		return 1;
	case PL_NOISE:
		if (!s->noise.valid || e->now - s->noise.at > (double)e->sense.noise_secs) return 0;
		*out = s->noise.pos;
		return 1;
	case PL_THREAT:
		if (!s->threat.valid || e->now - s->threat.at > 8.0) return 0;
		*out = s->threat.pos;
		return 1;
	case PL_SEARCH:
		return bc_senses_search(s, &e->sense, e->now, out, NULL);
	case PL_PING: case PL_CALLER:
		if (!b->ping.taken || e->now >= b->ping.until) return 0;
		*out = b->ping.pos;
		if (pl == PL_CALLER || b->ping.kind == BC_PING_HELP) {
			const bl_player *p = &e->w.players[b->ping.by];

			if (p->state == BL_ALIVE) *out = p->pos;
		}
		return 1;
	case PL_ORDER:
		if (b->order.order == BL_O_NONE) return 0;
		if (b->order.order == BL_O_HUNT || b->order.order == BL_O_FOLLOW) {
			if (e->w.players[b->order.target].state != BL_ALIVE) return 0;
			*out = e->w.players[b->order.target].pos;
		} else {
			*out = b->order.pos;
		}
		return 1;
	case PL_MATE:
		i = bc_nearest_mate(b, NULL);
		if (i < 0) return 0;
		*out = e->w.players[i].pos;
		return 1;
	case PL_GROUP:
		return bc_enemy_group(b, 2, 6.0f, out) > 0;
	case PL_COVER: {
		bl_vec3 th;

		if (!bc_place_of(b, "enemy", &th) && !bc_place_of(b, "threat", &th)) return 0;
		return bc_find_cover(b, th, out);
	}
	case PL_THIEF: case PL_CARRIER: case PL_INTERCEPT:
		return bc_objective_place(b, PLACES[pl].name, out);
	case PL_LEADER:
		i = bc_leader_of(b);
		if (i < 0) return 0;
		*out = e->w.players[i].pos;
		return 1;
	case PL_ENEMY_AREA:
		return bc_enemy_area(b, out);
	case PL_RUMOUR:
		return bc_rumour(b, out) > 0.0f;
	case PL_AMBUSH:
		i = bc_ambush_pick(b, 0);
		if (i < 0 || team < 1 || team > 2) return 0;
		out->x = (float)e->ambush[team - 1].p[i].n.x + 0.5f;
		out->y = (float)e->ambush[team - 1].p[i].n.y + 0.5f;
		out->z = (float)e->ambush[team - 1].p[i].n.z - 2.25f;
		return 1;
	case PL_VANTAGE:
		i = bc_perch_pick(b, 0);
		if (i < 0 || team < 1 || team > 2) return 0;
		out->x = (float)e->vantage[team - 1].p[i].n.x + 0.5f;
		out->y = (float)e->vantage[team - 1].p[i].n.y + 0.5f;
		out->z = (float)e->vantage[team - 1].p[i].n.z - 2.25f;
		return 1;
	default:
		break;
	}
	if (team < 1 || team > 2)
		return 0;
	switch (pl) {
	case PL_FAR_SHOOTER: {
		int p = bc_far_shooter(b, out);

		if (p < 0) return 0;
		if (b->senses.k[p].visible) *out = b->senses.k[p].pos;
		return 1;
	}
	case PL_HOT:
		if (e->now - e->hot_at[team - 1] > 60.0) return 0;
		*out = e->hot[team - 1];
		return 1;
	case PL_ENEMY_BASE: o = &e->w.tent[other - 1]; break;
	case PL_OWN_BASE: o = &e->w.tent[team - 1]; break;
	case PL_ENEMY_INTEL: i = bc_obj_theirs(e, team); o = i >= 0 ? &e->w.intel[i] : NULL; break;
	case PL_OWN_INTEL: i = bc_obj_ours(e, team); o = i >= 0 ? &e->w.intel[i] : NULL; break;
	default: break;
	}
	if (!o || !o->present) return 0;
	*out = o->pos;
	return 1;
}

bc_item *bc_item_find(bc_bot *b, const char *name, int make)
{
	int i;

	for (i = 0; i < BC_ITEMS_MAX; i++)
		if (b->items[i].name[0] && !strcmp(b->items[i].name, name))
			return &b->items[i];
	if (!make || strlen(name) >= sizeof b->items[0].name)
		return NULL;
	for (i = 0; i < BC_ITEMS_MAX; i++)
		if (!b->items[i].name[0] || b->items[i].count == 0) {
			memset(&b->items[i], 0, sizeof b->items[i]);
			strcpy(b->items[i].name, name);
			return &b->items[i];
		}
	return NULL;
}

int bc_item_count(const bc_bot *b, const char *name)
{
	int i;

	for (i = 0; i < BC_ITEMS_MAX; i++)
		if (b->items[i].name[0] && !strcmp(b->items[i].name, name))
			return b->items[i].count;
	return 0;
}

void bc_do_stop(void *bot, const bt_args *a)
{
	bc_bot *b = bot;

	b->e->stats.action_stops++;

	(void)a;
	b->nade.phase = 0;
	b->inv.phase = 0;
	b->hold.started = 0;
	b->cover.valid = 0;
	bc_move_stop(b);
}

void bc_ping_answered(bc_bot *b, const char *place)
{
	if (place && (!strcmp(place, "ping") || !strcmp(place, "caller")))
		b->ping.taken = 0;
}

/* --- get_out [place] --------------------------------------------------- */

/* A STRANDED man's way out (the owner, 2026-12-17, of a shotgun left on a
 * roof: "wtf? u sure?"): a route to the place with the edits a man may
 * make there (bc_move_out), whatever the routes' setting `edit` says. The
 * place: the one named; else where it was last sent, if that is a way off
 * (over 30 voxels, or more than a drop below); else the enemy's base.
 * SUCCESS there, or once no edit is left ahead on the way (from where it
 * stands a way without edits is there: the rest of it); FAILURE no such
 * place, no block to start with, no way even so. Until then it is still
 * stranded (bc_move_getting_out): the tree that chose this goes on with
 * it, and nothing else asks for a way without edits meanwhile. */
bt_status bc_do_get_out(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	const bl_player *me = bc_me(b);
	const bc_mover *mv = &b->mv;
	bl_vec3 p;
	int st;

	(void)dt;
	if (a->count > 0) {
		if (!bc_place_of(b, a->text[0], &p))
			return BT_FAILURE;
	} else {
		int dx = mv->goal.x - (int)floorf(me->pos.x), dy = mv->goal.y - (int)floorf(me->pos.y);

		if (mv->goal_set && (dx * dx + dy * dy > 30 * 30 || mv->goal.z - (int)floorf(me->pos.z + 2.75f) > BC_NAV_DZ_MAX)) {
			p.x = (float)mv->goal.x + 0.5f; p.y = (float)mv->goal.y + 0.5f; p.z = (float)mv->goal.z - 2.25f;
		} else if (!bc_place_of(b, "enemy_base", &p)) {
			return BT_FAILURE;
		}
	}
	if (!bc_move_getting_out(b) && me->blocks == 0)
		return BT_FAILURE;
	st = bc_move_out(b, p, 2.0f);
	bc_fire_at_will(b);
	if (st == BC_MV_ARRIVED)
		return BT_SUCCESS;
	if (st == BC_MV_FAILED)
		return BT_FAILURE;
	return st == BC_MV_FOLLOWING && !bc_move_getting_out(b) ? BT_SUCCESS : BT_RUNNING;
}

/* --- go_to <place> [radius] -------------------------------------------- */

bt_status bc_do_go_to(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bl_vec3 p;
	int st;

	(void)dt;
	if (!bc_place_of(b, a->count > 0 ? a->text[0] : "self", &p))
		return BT_FAILURE;
	/* a place that moves (a man): keep the route while it is near enough */
	if (b->mv.goal_set && flat_dist(b->wish.goal, p) < 3.0f &&
	    b->mv.state != BC_MV_IDLE)
		p = b->wish.goal;
	st = bc_move_to(b, p, a->count > 1 && a->num[1] > 0.0f ? a->num[1] : 2.0f);
	bc_fire_at_will(b);
	if (st != BC_MV_ARRIVED && st != BC_MV_FAILED) return BT_RUNNING;
	/* a ping gone to (or that cannot be) is answered */
	bc_ping_answered(b, a->count > 0 ? a->text[0] : NULL);
	return st == BC_MV_ARRIVED ? BT_SUCCESS : BT_FAILURE;
}

/* --- looking round ------------------------------------------------------ */

static bt_status look_round(bc_bot *b)
{
	static const float turn[3] = { -1.2f, 1.2f, 3.0f };
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	float yaw;

	if (b->inv.looks == 0 && b->inv.until == 0.0) {
		b->inv.base_yaw = atan2f(me->ori.y, me->ori.x);
		b->inv.until = e->now + (double)bc_rng_range(&b->rng, 0.7f, 1.3f);
	}
	if (e->now >= b->inv.until) {
		if (++b->inv.looks >= 3) {
			b->inv.looks = 0;
			b->inv.until = 0.0;
			return BT_SUCCESS;
		}
		b->inv.until = e->now + (double)bc_rng_range(&b->rng, 0.7f, 1.3f);
	}
	yaw = b->inv.base_yaw + turn[b->inv.looks];
	b->wish.move = BC_MOVE_NONE;
	b->wish.look = BC_LOOK_POINT;
	b->wish.look_at.x = me->pos.x + cosf(yaw) * 12.0f;
	b->wish.look_at.y = me->pos.y + sinf(yaw) * 12.0f;
	b->wish.look_at.z = me->pos.z;
	bc_fire_at_will(b);
	return BT_RUNNING;
}

bt_status bc_do_look_around(void *bot, const bt_args *a, float dt)
{
	(void)a; (void)dt;
	return look_round(bot);
}

bt_status bc_do_investigate(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bl_vec3 p;
	int what, st;

	(void)a; (void)dt;
	if (b->inv.phase == 2) {
		if (look_round(b) == BT_RUNNING)
			return BT_RUNNING;
		bc_senses_searched(&b->senses, b->inv.what);
		b->inv.phase = 0;
		return BT_SUCCESS;
	}
	if (!bc_senses_search(&b->senses, &e->sense, e->now, &p, &what)) {
		b->inv.phase = 0;
		return BT_FAILURE;
	}
	if (b->inv.phase == 0 || what != b->inv.what || flat_dist(p, b->inv.place) > 8.0f) {
		b->inv.phase = 1;
		b->inv.what = (uint8_t)what;
		b->inv.place = p;
		b->inv.looks = 0;
		b->inv.until = 0.0;
	}
	st = bc_move_to(b, b->inv.place, 3.0f);
	/* the head on the place once it can be seen from here; on the way
	 * round to it, where it goes (the travel glances favour the place) */
	if (flat_dist(me->pos, b->inv.place) < 24.0f && bc_sight_clear(e->have_map ? e->map : NULL, me->pos, b->inv.place)) {
		b->wish.look = BC_LOOK_POINT;
		b->wish.look_at = b->inv.place;
	}
	bc_fire_at_will(b);
	if (st == BC_MV_FAILED) {
		bc_senses_searched(&b->senses, b->inv.what);
		b->inv.phase = 0;
		return BT_FAILURE;
	}
	/* there, or near enough to see the place: look round */
	if (st == BC_MV_ARRIVED || (flat_dist(me->pos, b->inv.place) < 6.0f &&
	    bc_sight_clear(e->have_map ? e->map : NULL, me->pos, b->inv.place)))
		b->inv.phase = 2;
	return BT_RUNNING;
}

/* --- roam --------------------------------------------------------------- */

bt_status bc_do_roam(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	int st;

	(void)a; (void)dt;
	if (!b->roam.valid || e->now >= b->roam.until) {
		if (!bc_roam_goal(b, &b->roam.goal)) {
			/* nowhere found. Not "walk the way it faces": a bot in the sea
			 * did that against a bank for minutes. To the nearest dry
			 * floor if it is not on one; else it stands. */
			const bl_player *me = bc_me(b);
			bc_nav_node n;

			if (e->have_map && bc_nav_snap_dry(e->map, (int)floorf(me->pos.x), (int)floorf(me->pos.y),
			                                   (int)floorf(me->pos.z + 2.75f), 64, &n) &&
			    (n.x != (int)floorf(me->pos.x) || n.y != (int)floorf(me->pos.y))) {
				bl_vec3 dry;

				dry.x = (float)n.x + 0.5f; dry.y = (float)n.y + 0.5f; dry.z = (float)n.z - 2.25f;
				bc_move_to(b, dry, 1.0f);
			}
			bc_fire_at_will(b);
			return BT_RUNNING;
		}
		b->roam.valid = 1;
		b->roam.until = e->now + (double)bc_rng_range(&b->rng, 20.0f, 40.0f);
	}
	st = bc_move_to(b, b->roam.goal, 2.0f);
	bc_fire_at_will(b);
	if (st == BC_MV_ARRIVED || st == BC_MV_FAILED)
		b->roam.valid = 0;      /* there, or no way: somewhere else next time */
	return BT_RUNNING;
}

/* --- follow [mate|caller|order] ----------------------------------------- */

static bt_status follow_pid(bc_bot *b, int who)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b), *p;
	bl_vec3 station;

	if (who < 0 || who >= BL_MAX_PLAYERS || e->w.players[who].state != BL_ALIVE)
		return BT_FAILURE;
	p = &e->w.players[who];
	bc_fire_at_will(b);
	if (flat_dist(p->pos, me->pos) < 5.0f && fabsf(p->pos.z - me->pos.z) < 3.0f) {
		b->wish.move = BC_MOVE_NONE;
		if (b->wish.look == BC_LOOK_AHEAD) {
			/* look where he looks */
			b->wish.look = BC_LOOK_POINT;
			b->wish.look_at.x = me->pos.x + p->ori.x * 20.0f;
			b->wish.look_at.y = me->pos.y + p->ori.y * 20.0f;
			b->wish.look_at.z = me->pos.z;
		}
		return BT_RUNNING;
	}
	station.x = p->pos.x + cosf(b->station_bearing) * 3.0f;
	station.y = p->pos.y + sinf(b->station_bearing) * 3.0f;
	station.z = p->pos.z;
	if (b->mv.goal_set && b->mv.state != BC_MV_IDLE &&
	    b->mv.state != BC_MV_FAILED && flat_dist(b->wish.goal, station) < 4.0f)
		station = b->wish.goal;
	bc_move_to(b, station, 1.0f);
	return BT_RUNNING;
}

bt_status bc_do_follow(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const char *who = a->count > 0 ? a->text[0] : "mate";

	(void)dt;
	if (!strcmp(who, "leader"))
		return bc_follow_leader(b);
	if (!strcmp(who, "caller"))
		return b->ping.taken && e->now < b->ping.until ? follow_pid(b, b->ping.by) : BT_FAILURE;
	if (!strcmp(who, "order"))
		return b->order.order != BL_O_NONE ? follow_pid(b, b->order.target) : BT_FAILURE;
	b->following = 1;
	if (e->now < b->follow.cd_until)
		return BT_FAILURE;
	if (b->follow.leader < 0 || e->now >= b->follow.pick_at ||
	    e->w.players[b->follow.leader].state != BL_ALIVE ||
	    e->w.players[b->follow.leader].team != bc_me(b)->team) {
		/* the nearest team-mate who is not himself following somebody:
		 * two that follow each other stand and wait for ever */
		const bl_player *me = bc_me(b);
		float best = 1e30f;
		int i;

		b->follow.leader = -1;
		for (i = 0; i < BL_MAX_PLAYERS; i++) {
			const bl_player *p = &e->w.players[i];
			const bc_bot *o = bc_engine_bot(e, i);
			float d;

			if (i == b->pid || p->state != BL_ALIVE || p->team != me->team || (o && o->following))
				continue;
			d = flat_dist(p->pos, me->pos);
			if (d < best) { best = d; b->follow.leader = i; }
		}
		b->follow.pick_at = e->now + 12.0;
		b->follow.still_since = e->now;
	}
	if (b->follow.leader >= 0) {
		const bl_player *p = &e->w.players[b->follow.leader];

		/* a man who stays put is not going anywhere: after a while, its own way */
		if (p->vel.x * p->vel.x + p->vel.y * p->vel.y > 0.001f || flat_dist(p->pos, bc_me(b)->pos) > 8.0f)
			b->follow.still_since = e->now;
		if (e->now - b->follow.still_since > 4.0 + 4.0 * (double)b->persona.trait[BC_T_TEAMWORK]) {
			b->follow.leader = -1;
			b->follow.cd_until = e->now + 20.0;
			return BT_FAILURE;
		}
	}
	return follow_pid(b, b->follow.leader);
}

/* --- hold [place] [secs] ------------------------------------------------ */

static void watch(bc_bot *b)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bl_vec3 to;
	float yaw;

	if (b->wish.look != BC_LOOK_AHEAD)
		return;
	if (!bc_place_of(b, "search", &to) && !bc_place_of(b, "hot", &to) &&
	    !bc_place_of(b, "enemy_base", &to))
		return;
	if (flat_dist(to, me->pos) < 4.0f)
		return;
	yaw = atan2f(to.y - me->pos.y, to.x - me->pos.x) +
	      0.5f * sinf(0.45f * (float)fmod(e->now, 1000.0) + b->sweep_phase);
	b->wish.look = BC_LOOK_POINT;
	b->wish.look_at.x = me->pos.x + cosf(yaw) * 20.0f;
	b->wish.look_at.y = me->pos.y + sinf(yaw) * 20.0f;
	b->wish.look_at.z = me->pos.z;
}

static bt_status hold_at(bc_bot *b, bl_vec3 place, double until)
{
	bc_engine *e = b->e;
	int st = bc_move_to(b, place, 1.0f);

	bc_fire_at_will(b);
	if (st == BC_MV_FAILED)
		return BT_FAILURE;
	if (st == BC_MV_ARRIVED) {
		b->wish.move = BC_MOVE_NONE;
		b->wish.crouch = b->persona.trait[BC_T_CAUTION] > 1.2f;
		watch(b);
	}
	if (until >= 0.0 && e->now >= until)
		return BT_SUCCESS;
	return BT_RUNNING;
}

bt_status bc_do_hold(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	bt_status r;

	(void)dt;
	if (!b->hold.started) {
		if (!bc_place_of(b, a->count > 0 ? a->text[0] : "self", &b->hold.place))
			return BT_FAILURE;
		b->hold.started = 1;
		b->hold.until = e->now + (double)(a->count > 1 && a->num[1] > 0.0f ? a->num[1] : 8.0f);
	}
	r = hold_at(b, b->hold.place, b->hold.until);
	if (r != BT_RUNNING)
		b->hold.started = 0;
	return r;
}

/* --- watch <place> [secs] ------------------------------------------------
 *
 * Stand where it is and look at the place for a while -- a babel man just
 * spawned looks up at the platform's edge over his spawn, where the
 * spawn-killers stand. What it sees there it fights: an enemy in sight is
 * shot at first, whatever the tree does (engine.c). SUCCESS after secs
 * (default 3); FAILURE no such place. */
bt_status bc_do_watch(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;

	(void)dt;
	if (!b->hold.started) {
		if (a->count < 1 || !bc_place_of(b, a->text[0], &b->hold.place))
			return BT_FAILURE;
		b->hold.started = 1;
		b->hold.until = e->now + (double)(a->count > 1 && a->num[1] > 0.0f ? a->num[1] : 3.0f);
	}
	b->wish.move = BC_MOVE_NONE;
	b->wish.look = BC_LOOK_POINT;
	b->wish.look_at = b->hold.place;
	if (e->now >= b->hold.until) {
		b->hold.started = 0;
		return BT_SUCCESS;
	}
	return BT_RUNNING;
}

/* --- retreat ------------------------------------------------------------ */

bt_status bc_do_retreat(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bl_vec3 threat;
	int st;

	(void)dt;
	if (!bc_place_of(b, "enemy", &threat) && !bc_place_of(b, "threat", &threat)) {
		b->cover.valid = 0;
		return BT_FAILURE;
	}
	if (!b->cover.valid) {
		if (!bc_find_cover(b, threat, &b->cover.goal)) {
			/* nothing to hide behind: away from him */
			float dx = me->pos.x - threat.x, dy = me->pos.y - threat.y;
			float l = sqrtf(dx * dx + dy * dy);

			if (l < 1e-3f) { dx = 1.0f; dy = 0.0f; l = 1.0f; }
			b->cover.goal.x = me->pos.x + dx / l * 18.0f;
			b->cover.goal.y = me->pos.y + dy / l * 18.0f;
			b->cover.goal.z = me->pos.z;
		}
		b->cover.valid = 1;
		b->cover.since = e->now;
		b->cover.until = e->now + (double)(a->count > 0 && a->num[0] > 0.0f ? a->num[0] : 10.0f);
	}
	st = bc_move_to(b, b->cover.goal, 1.0f);
	b->wish.fire_pid = -1;
	b->wish.hold_fire = 1;          /* a retreat, back turned: out of his sight */
	if (st == BC_MV_FAILED) {
		b->cover.valid = 0;
		return BT_FAILURE;
	}
	if (st == BC_MV_ARRIVED) {
		if (b->senses.n_visible == 0 || e->now >= b->cover.until) {
			b->cover.valid = 0;
			b->cover.since = e->now;
			return BT_SUCCESS;
		}
		b->cover.valid = 0;     /* he can still see it: another place */
		return BT_RUNNING;
	}
	if (e->now >= b->cover.until) {
		b->cover.valid = 0;
		b->cover.since = e->now;
		return BT_SUCCESS;
	}
	return BT_RUNNING;
}

/* --- ping <place> <label...> -------------------------------------------- */

/* A call of an enemy ("Enemy", "Sniper", ...) is of a man the bot SEES,
 * where he is (the owner: pings "where there are no enemies" -- the man
 * it fought, remembered, or one a team-mate told of, called where he no
 * longer was; even one seen within the second was called up to 7 voxels
 * off him, a running man's second). Of those, the nearest the place the
 * tree named. 0: nobody in sight, nothing to call. */

static int ping_seen_enemy(const bc_bot *b, bl_vec3 *pos)
{
	const bc_senses *s = &b->senses;
	float best = 1e30f;
	int i, found = 0;
	bl_vec3 at = *pos;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bc_known *k = &s->k[i];
		float dx = k->pos.x - at.x, dy = k->pos.y - at.y, dz = k->pos.z - at.z, d;

		if (!k->visible)
			continue;
		if (b->e->w.players[i].state != BL_ALIVE || b->e->w.players[i].team == bc_me(b)->team)
			continue;
		d = dx * dx + dy * dy + dz * dz;
		if (d < best) {
			best = d;
			*pos = k->pos;
			found = 1;
		}
	}
	return found;
}

bt_status bc_do_ping(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	float teamwork = b->persona.trait[BC_T_TEAMWORK];
	bl_ac_ping ac;
	size_t n = 0;
	int i, kind;

	(void)dt;
	if (e->now < b->ping.cd_until)
		return BT_FAILURE;
	memset(&ac, 0, sizeof ac);
	if (!bc_place_of(b, a->count > 0 ? a->text[0] : "self", &ac.pos))
		return BT_FAILURE;
	for (i = 1; i < a->count; i++)
		n += (size_t)snprintf(ac.reason + n, sizeof ac.reason - n, "%s%s", i > 1 ? " " : "", a->text[i]);
	if (a->count < 2)
		strcpy(ac.reason, "Enemy");
	kind = bc_ping_kind(ac.reason);
	if (kind == BC_PING_ENEMY && !ping_seen_enemy(b, &ac.pos))
		return BT_FAILURE;
	if (bc_board_pinged(&e->board, me->team, ac.pos, kind, 20.0f, e->now)) {
		b->ping.cd_until = e->now + 2.0;
		return BT_FAILURE;      /* the team knows */
	}
	if (bc_frand(b) > 0.5f * teamwork) {
		b->ping.cd_until = e->now + 4.0;
		return BT_FAILURE;      /* not one to say so */
	}
	if (ac.pos.x < 0.0f) ac.pos.x = 0.0f;
	if (ac.pos.y < 0.0f) ac.pos.y = 0.0f;
	if (ac.pos.z < 0.0f) ac.pos.z = 0.0f;
	if (ac.pos.z > 63.0f) ac.pos.z = 63.0f;
	if (e->host.action)
		e->host.action(e->host.ctx, BL_AC_PING, b->pid, &ac, sizeof ac);
	bc_board_ping(&e->board, me->team, b->pid, ac.pos, kind, e->now, 15.0);
	e->stats.pings++;
	{
		double cd = 10.0 / (double)(teamwork > 0.2f ? teamwork : 0.2f);

		b->ping.cd_until = e->now + (cd < 4.0 ? 4.0 : cd > 30.0 ? 30.0 : cd);
	}
	return BT_SUCCESS;
}

/* --- use <name> [self|enemy|group|<place>] [guide secs] ------------------ */

/* how far from the point aimed at an item's use takes blocks out
 * (item.<name>.blast; 0: none, or not said) */
static float item_blast(const bc_engine *e, const char *name)
{
	int i;

	for (i = 0; i < e->nidefs; i++)
		if (!e->idefs[i].extra && !strcmp(e->idefs[i].name, name))
			return e->idefs[i].blast;
	return 0.0f;
}

/* An item held, used at a point: the server's "inv <item> x y z". 1 sent;
 * 0 none held, not again yet, or its blast would take the team's
 * structure or a team-mate's floor (bc_blast_drops_team: what a bot takes
 * out, one rule). (dig_weakest's blast, `use`'s aim.) */
int bc_item_use_at(void *bot, const char *name, bl_vec3 p)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	float greed = b->persona.trait[BC_T_GREED];
	bc_item *it = bc_item_find(b, name, 0);
	char cmd[96];

	if (!it || it->count == 0 || e->now < it->cd_until || e->now < b->use_at ||
	    bc_blast_drops_team(b, p, item_blast(e, it->name)))
		return 0;
	snprintf(cmd, sizeof cmd, "inv %s %.1f %.1f %.1f", it->name, (double)p.x, (double)p.y, (double)p.z);
	if (e->host.action)
		e->host.action(e->host.ctx, BL_AC_COMMAND, b->pid, cmd, (uint32_t)strlen(cmd) + 1);
	e->stats.uses++;
	if (it->count > 0)
		it->count--;
	if (greed < 0.3f) greed = 0.3f;
	it->cd_until = e->now + 4.0 / (double)greed;
	b->use_at = e->now + 1.5 / (double)greed;
	return 1;
}

bt_status bc_do_use(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	float greed = b->persona.trait[BC_T_GREED];
	const char *where = a->count > 1 ? a->text[1] : "self";
	bc_item *it;
	bl_vec3 p;
	char cmd[96];
	float guide = a->count > 2 ? a->num[2] : 0.0f;
	int i, aimed = strcmp(where, "self") != 0, tpid = -1;

	(void)dt;
	if (a->count < 1 || !(it = bc_item_find(b, a->text[0], 0)) || it->count == 0)
		return BT_FAILURE;
	if (e->now < it->cd_until || e->now < b->use_at)
		return BT_FAILURE;
	if (aimed) {
		if (!strcmp(where, "enemy")) {
			/* a man in sight, or where he was a moment ago */
			tpid = b->fight.target >= 0 ? b->fight.target : b->senses.nearest;
			if (tpid < 0) return BT_FAILURE;
			p = b->senses.k[tpid].pos;
			p.z += 1.0f;
		} else if (!bc_place_of(b, where, &p)) {
			return BT_FAILURE;
		}
		/* not where its blast takes the team's structure or a team-mate's floor */
		if (bc_blast_drops_team(b, p, item_blast(e, it->name)))
			return BT_FAILURE;
		snprintf(cmd, sizeof cmd, "inv %s %.1f %.1f %.1f", it->name, (double)p.x, (double)p.y, (double)p.z);
	} else {
		snprintf(cmd, sizeof cmd, "inv %s", it->name);
	}
	if (e->host.action)
		e->host.action(e->host.ctx, BL_AC_COMMAND, b->pid, cmd, (uint32_t)strlen(cmd) + 1);
	e->stats.uses++;
	/* the server says what is left; until it does, count it gone */
	if (it->count > 0)
		it->count--;
	/* a greedy bot is quicker to use the next thing; nobody spams a use
	 * the server may have refused */
	if (greed < 0.3f) greed = 0.3f;
	it->cd_until = e->now + 4.0 / (double)greed;
	b->use_at = e->now + 1.5 / (double)greed;
	for (i = 0; i < e->nidefs; i++)
		if (!e->idefs[i].extra && !strcmp(e->idefs[i].name, it->name) && guide <= 0.0f)
			guide = e->idefs[i].guide;
	if (aimed && guide > 0.0f) {
		b->guide.until = e->now + (double)guide;
		b->guide.pid = tpid;
		b->guide.at = p;
	}
	return BT_SUCCESS;
}

bt_status bc_do_lamp(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	const char *m = a->count > 0 ? a->text[0] : "auto";

	(void)dt;
	b->lamp = !strcmp(m, "on") ? BC_LAMP_ON : !strcmp(m, "off") ? BC_LAMP_OFF : BC_LAMP_AUTO;
	return BT_SUCCESS;
}

bt_status bc_do_tell(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	char text[200];
	uint32_t h = 2166136261u;
	size_t n = 0;
	const char *c;
	int i;

	(void)dt;
	if (a->count < 1)
		return BT_FAILURE;
	for (c = a->text[0]; *c; c++) h = (h ^ (uint8_t)*c) * 16777619u;
	for (i = 0; i < 4; i++)
		if (b->told[i].name == h && b->told[i].at > 0.0 && e->now - b->told[i].at < 0.2) {
			e->stats.tells_dropped++;       /* said a moment ago: a tree that tells at every tick */
			return BT_SUCCESS;
		}
	for (i = 0; i < 4 && b->told[i].name != h; i++) ;
	if (i == 4) i = b->told_next++ & 3;
	b->told[i].name = h;
	b->told[i].at = e->now > 0.0 ? e->now : 1e-9;
	for (i = 0; i < a->count && n < sizeof text; i++)
		n += (size_t)snprintf(text + n, sizeof text - n, "%s%s", i ? " " : "", a->text[i]);
	if (n >= sizeof text) n = sizeof text - 1;
	if (e->host.action)
		e->host.action(e->host.ctx, BL_AC_TELL, b->pid, text, (uint32_t)n + 1);
	e->stats.tells++;
	return BT_SUCCESS;
}

bt_status bc_do_reload(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	const bl_player *me = bc_me(b);

	(void)a; (void)dt;
	if (me->tool != BL_TOOL_GUN || me->reserve == 0 || me->mag >= bc_gun(me->gun)->mag ||
	    b->e->now < b->fight.reloading_until)
		return BT_FAILURE;
	b->reload_pulse = 1;
	return BT_SUCCESS;
}

/* --- obey --------------------------------------------------------------- */

bt_status bc_do_obey(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	bc_order *o = &b->order;
	bt_status r;

	if (o->order != BL_O_NONE && o->until >= 0.0 && e->now >= o->until)
		o->order = BL_O_NONE;
	switch (o->order) {
	case BL_O_GOTO:
		r = hold_at(b, o->pos, o->until);
		/* with no time given, a GOTO is done on getting there */
		if (o->until < 0.0 && b->mv.state == BC_MV_ARRIVED && b->wish.move == BC_MOVE_NONE)
			r = BT_SUCCESS;
		break;
	case BL_O_HOLD:
		r = hold_at(b, o->pos, o->until);
		break;
	case BL_O_FOLLOW:
		r = follow_pid(b, o->target);
		break;
	case BL_O_HUNT: {
		const bl_player *t = &e->w.players[o->target];

		if (t->state != BL_ALIVE) { r = BT_SUCCESS; break; }
		if (b->senses.k[o->target].visible) {
			b->fight.target = o->target;
			r = bc_do_fight(b, a, dt);
			if (r == BT_FAILURE) r = BT_RUNNING;
		} else {
			/* the order says who; where he is, it is given to know */
			bl_vec3 p = t->pos;

			if (b->mv.goal_set && b->mv.state != BC_MV_IDLE &&
			    b->mv.state != BC_MV_FAILED && flat_dist(b->wish.goal, p) < 4.0f)
				p = b->wish.goal;
			bc_move_to(b, p, 3.0f);
			bc_fire_at_will(b);
			r = BT_RUNNING;
		}
		break;
	}
	default:
		return BT_FAILURE;
	}
	if (r != BT_RUNNING)
		o->order = BL_O_NONE;
	return r;
}
