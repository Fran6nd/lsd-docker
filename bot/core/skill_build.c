/* skill_build.c -- Building and breaking at a place a tree names
 * Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
 *
 * New (2026-11-25), for a mode where what is built IS the game -- a
 * tower to an objective in the sky (babel) -- and for any script that
 * wants a bot to put a block somewhere or take one away. Routes already
 * dig and build on the way to a place (nav.h); these two make a place's
 * very floor, or a voxel's removal, the purpose. The engine knows no
 * tower and no mode: the script names the place (`@<name>`, the bridge).
 *
 *  - build_at <place>   stand on the floor under the place: the voxel an
 *                       eye at the place would stand on. Not snapped to
 *                       the nearest floor there is (go_to does that): a
 *                       floor that is not there is BUILT, by the route --
 *                       up a stair and one more step, a bridge: what a
 *                       player could build from where it stands (a face
 *                       it sees; lib_botlink holds a bot to that). Needs
 *                       the setting edit to allow building
 *                       (and digging, where the way needs it). SUCCESS
 *                       standing there; FAILURE no such place, edits not
 *                       allowed, no way (the route's own failure).
 *  - dig_at <place>     the voxel at the place (the block, not a floor:
 *                       a script names a block "x y z") is taken away:
 *                       near enough to reach it (4 of the eye; the
 *                       server allows 5), spade out, the head on it,
 *                       dug at the bot's cadence. SUCCESS when it is gone
 *                       (or was); FAILURE no such place, digging not
 *                       allowed, no way near, or 15 s without it going.
 */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "brain.h"
#include "lsd_core.h"

/* a zone the server's rules keep this bot's hands off (the setting zone:
 * everybody's, or its team's) -- what the planner's routes respect too */
static int zoned_for(const bc_engine *e, int team, int x, int y, int z, int dig)
{
	return bc_nav_zoned(e->zones, e->nzones, team, x, y, z, dig);
}

static int zoned(const bc_bot *b, int x, int y, int z, int dig)
{
	return zoned_for(b->e, bc_me(b)->team, x, y, z, dig);
}

/* THE ROOM TO CLIMB A STRUCTURE THROUGH: is the voxel in what a body needs
 * over a part of a structure the team builds (bc_parts_for) -- the three
 * voxels it stands in, and the one its head rises through as it steps up
 * from there (nav.h, BC_NAV_PARTS_ROOM: the routes build nothing in it
 * either)? A part itself is not: the structure is built as it is drawn. */
static int in_climb_room(bc_engine *e, int team, int x, int y, int z)
{
	const bc_nav_protect *parts = bc_parts_for(e, team);
	int k;

	if (!parts || bc_nav_protect_has(parts, x, y, z))
		return 0;
	for (k = 1; k <= BC_NAV_PARTS_ROOM; k++)
		if (bc_nav_protect_has(parts, x, y, z + k))
			return 1;
	return 0;
}

/* BUILDING IS A HELD FOCUS (the owner: "bots switch tool between each
 * block they place. ... when focusing on building, only an enemy
 * running/shooting (heard close) or a grenade should distract them, or an
 * enemy in their field of view"). The wishes are stated anew each tick,
 * the gun by default (engine.c), and a builder walking from one part's
 * stand to the next, or waiting for its next block, used to take the gun
 * out between every two blocks. A skill that builds holds the block out
 * the whole time (hold_block), and only this says when the focus is
 * broken -- the one place:
 *   - an enemy in sight that it would fire at (bc_would_fire: in its gun's
 *     engaging range; sight is the field of view: senses.c). One farther
 *     off is no reason to stand with the gun out: it does not shoot him,
 *     and the tree that has it build with him there meant it to;
 *   - shot at: hurt by somebody, a round close by, a team-mate killed by
 *     it (senses' shot_at, `under_fire`'s), within FOCUS_SECS;
 *   - an enemy heard close, shooting or running (a shot, a step), within
 *     FOCUS_NEAR and FOCUS_SECS;
 *   - a grenade it would be hurt by (as the jolt that wakes every pick,
 *     engine.c: a threat of 25 or more).
 * Then the wishes are the fight's (fire_at_will takes the gun out). */
static const double FOCUS_SECS = 2.0;    /* a moment to look up and place it */
static const float FOCUS_NEAR = 15.0f;   /* close: a sprint of two seconds */

static int focus_broken(bc_bot *b)
{
	const bc_engine *e = b->e;
	const bc_senses *s = &b->senses;
	const bl_player *me = bc_me(b);

	if (bc_would_fire(b) || e->now - s->shot_at < FOCUS_SECS || bc_grenade_threat(b, NULL) >= 25.0f)
		return 1;
	if (s->noise.valid && e->now - s->noise.at < FOCUS_SECS &&
	    (s->noise.kind == BL_S_SHOT || s->noise.kind == BL_S_STEP) &&
	    (s->noise.by == BL_NO_PLAYER || e->w.players[s->noise.by].team != me->team)) {
		float dx = s->noise.pos.x - me->pos.x, dy = s->noise.pos.y - me->pos.y, dz = s->noise.pos.z - me->pos.z;

		if (dx * dx + dy * dy + dz * dz <= FOCUS_NEAR * FOCUS_NEAR)
			return 1;
	}
	return 0;
}

/* a building skill's tick done (r its status): while it goes on, the
 * block in hand -- or, the focus broken, the gun, and what to shoot at
 * (the edit waits: edit_voxel puts nothing but with the block out) */
static bt_status hold_block(bc_bot *b, bt_status r)
{
	if (r != BT_RUNNING)
		return r;
	if (focus_broken(b)) {
		b->wish.tool = BL_TOOL_GUN;
		bc_fire_at_will(b);
	} else {
		b->wish.tool = BL_TOOL_BLOCK;
	}
	return r;
}

/* WHAT THE SETTING `edit` IS: what a bot's ROUTES may do to the map on
 * their way somewhere (nav.h, the policy). A word that builds or digs --
 * a structure's part, a cover, a perch's walkway, a cut, a put -- is the
 * tree's decision to edit, as a player's, and goes by the server's rules
 * alone (zones, protected voxels, what the filter refused: the same for
 * a person); `edit` does not turn it off (it did: with the setting empty
 * by default, nothing a tree asked to build was ever built in ctf or
 * tdm). Only build_at, a ROUTE that builds its way to a floor, asks
 * `edit` for building. */
static int route_may_build(const bc_bot *b)
{
	const bc_engine *e = b->e;

	return b->edit >= 0 ? (b->edit >> 1) & 1 : e->may_build;
}

bt_status bc_do_build_at(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bl_vec3 p;
	int st;

	(void)dt;
	if (a->count < 1 || !bc_place_of(b, a->text[0], &p) || !route_may_build(b))
		return BT_FAILURE;
	st = bc_move_to_raw(b, p, 0.0f);
	bc_fire_at_will(b);
	return hold_block(b, st == BC_MV_ARRIVED ? BT_SUCCESS : st == BC_MV_FAILED ? BT_FAILURE : BT_RUNNING);
}

/* a stand it found no way to within the last half minute */
static int no_way_to(const bc_bot *b, bc_nav_node n)
{
	int k;

	for (k = 0; k < 4; k++)
		if (b->e->now < b->bld.nostand_until[k] && b->bld.nostand[k].x == n.x && b->bld.nostand[k].y == n.y &&
		    b->bld.nostand[k].z == n.z)
			return 1;
	return 0;
}

static void no_way_noted(bc_bot *b, bc_nav_node n)
{
	int k = b->bld.nostand_k++ & 3;

	b->bld.nostand[k] = n;
	b->bld.nostand_until[k] = b->e->now + 30.0;
}

/* A PART OF A STRUCTURE STOOD ON (blueprint.h: a blueprint that says its
 * floors): one of its floors, or the voxel a floor rests on (a step's
 * riser: climbed onto, the step is laid from it, as a stair is climbed).
 * The rest of it -- a corridor's walls -- is no floor, though the map has
 * a floor on every top: a builder that climbed onto a wall's foot stood
 * where the wall's next voxels go and pillared up it, and one sent to
 * stand on a wall's top to put the next column walked the wall's tops;
 * in a corridor of 38 steps, three builders were on its walls 45% of the
 * time and put 339 voxels of 377 in ten minutes; 3% with its floors said
 * (build_test, corridor). A blueprint that says no floor may be stood on
 * anywhere, as before. */
static int stood_on(const bc_blueprint *bp, int x, int y, int z)
{
	int i, part = 0;

	if (!bp || !bp->floors)
		return 1;
	for (i = 0; i < bp->n; i++) {
		const bc_bp_cell *c = &bp->cells[i];

		if (c->x != x || c->y != y)
			continue;
		if (c->floor && (c->z == z || c->z == z - 1))
			return 1;
		part |= c->z == z;
	}
	return !part;
}

/* ...and a floor OF the structure: one of its floors, or a step's riser
 * (not the ground beside it, which stood_on lets be stood on too) */
static int on_structure(const bc_blueprint *bp, int x, int y, int z)
{
	int i;

	if (!bp || !bp->floors)
		return 0;
	for (i = 0; i < bp->n; i++) {
		const bc_bp_cell *c = &bp->cells[i];

		if (c->x == x && c->y == y && c->floor && (c->z == z || c->z == z - 1))
			return 1;
	}
	return 0;
}

/* WHERE TO STAND for an edit of (x, y, z): the nearest floor (to the bot)
 * within the server's reach of it from which a player could make it --
 * a build against a solid neighbour's face on the voxel's side, a dig of
 * a face open to the air, in clear sight (bc_nav_sees_edit: lib_botlink's
 * rule) -- and, for a build, not where the body would stand in its way,
 * nor, for a part of bp, on a part of it no body stands on (stood_on).
 * Into b->bld.from; 0 for none. */
static int edit_stand(bc_bot *b, const bc_blueprint *bp, int x, int y, int z, int build)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	float best = 1e30f;
	int sx, sy, found = 0;

	/* the columns within the server's reach of 5 (bc_nav_sees_edit says
	 * which of their floors are near enough, and see a face) */
	for (sy = y - 5; sy <= y + 5; sy++)
		for (sx = x - 5; sx <= x + 5; sx++) {
			uint64_t st = bc_map_stand_bits(bc_map_col(e->map, sx, sy));

			for (; st; st &= st - 1) {
				bc_nav_node n;
				float dx, dy, dz, d;

				n.x = (int16_t)sx; n.y = (int16_t)sy; n.z = (int16_t)bc_ctz64(st);
				if (n.z >= BC_MAP_WATER_Z)
					continue;
				/* the body (the three cells over the floor) is not the voxel */
				if (sx == x && sy == y && z < n.z && z >= n.z - 3)
					continue;
				/* nor, for a dig, the floor it stands on */
				if (!build && sx == x && sy == y && z == n.z)
					continue;
				if (!stood_on(bp, sx, sy, n.z) || !bc_nav_sees_edit(e->map, n, x, y, z, build) || no_way_to(b, n))
					continue;
				dx = (float)sx + 0.5f - me->pos.x; dy = (float)sy + 0.5f - me->pos.y;
				dz = (float)n.z - 2.25f - me->pos.z;
				d = dx * dx + dy * dy + dz * dz;
				if (d < best) {
					best = d;
					b->bld.from = n;
					found = 1;
				}
			}
		}
	return found;
}

/* The edit of (x, y, z) made, as a player makes it: to the stand
 * edit_stand chose (b->bld.from) by an exact route, then the tool out, the
 * head on the voxel, and the edit sent when the bot's own eye sees it as
 * the server will judge it. RUNNING till then; SUCCESS when the voxel is
 * as wanted; FAILURE no way to the stand, or past b->bld.until -- `secs`
 * at the stand: on the way there it is pushed on (the way is the route's
 * to fail, as build_at's is; a builder from across the map is no slower
 * a builder). The caller starts b->bld (started, until, from). */
static const double EDIT_SECS = 15.0;   /* at the stand, and the edit not made: given up */

static bt_status edit_voxel(bc_bot *b, const bc_blueprint *bp, int x, int y, int z, int build, double secs)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bl_vec3 stand;
	float eye[3];
	int st;

	if (bc_map_solid(e->map, x, y, z) == build)
		return BT_SUCCESS;
	if (e->now >= b->bld.until)
		return BT_FAILURE;
	/* the stand no floor any more -- a block put on it since, a
	 * team-mate's: the riser of a step laid on it --: another, or none.
	 * One on its way there was sent on to a floor that was gone, for ever
	 * (build_test, corridor: two builders crouched nine minutes under the
	 * stair whose riser they were going to) */
	if (!(bc_map_stand_mask(e->map, b->bld.from.x, b->bld.from.y) >> b->bld.from.z & 1u) &&
	    !edit_stand(b, bp, x, y, z, build))
		return BT_FAILURE;
	stand.x = (float)b->bld.from.x + 0.5f; stand.y = (float)b->bld.from.y + 0.5f;
	stand.z = (float)b->bld.from.z - 2.25f;
	/* A STAND ON THE STRUCTURE ITSELF is reached by the structure, as its
	 * next floor is (bc_move_onto: nothing built on the way, whatever
	 * `edit` allows) -- not by a pillar of the builder's own beside it.
	 * The route's price for a voxel climbed is a pillar's (fill_policy,
	 * ascent_secs), so from under a stair the way round by its foot
	 * looked dearer than straight up: build_test's corridor, a builder 17
	 * columns from its foot pillared 17 blocks up beside it (29.8 s
	 * planned) where the corridor took 10.9 s. A stand off it (the
	 * ground, a hill) is gone to as any place (`edit`). */
	st = on_structure(bp, b->bld.from.x, b->bld.from.y, b->bld.from.z) ? bc_move_onto(b, stand)
	                                                                    : bc_move_to_raw(b, stand, 0.0f);
	bc_fire_at_will(b);
	if (st == BC_MV_FAILED)
		return BT_FAILURE;
	if (st != BC_MV_ARRIVED) {
		b->bld.until = e->now + secs;
		return BT_RUNNING;
	}
	b->wish.move = BC_MOVE_NONE;
	b->wish.tool = build ? BL_TOOL_BLOCK : BL_TOOL_SPADE;
	b->wish.look = BC_LOOK_POINT;
	b->wish.look_at.x = (float)x + 0.5f; b->wish.look_at.y = (float)y + 0.5f; b->wish.look_at.z = (float)z + 0.5f;
	eye[0] = me->pos.x; eye[1] = me->pos.y; eye[2] = me->pos.z;
	if (!bc_nav_sees_edit_from(e->map, b->bld.from, eye, x, y, z, build)) {
		/* not from here. From the stand's middle no more either (a block
		 * put since, a team-mate's, between): another stand, or none;
		 * from its middle still: there, as the follower stands for an
		 * edit (the body is a little off it) */
		float cx = (float)b->bld.from.x + 0.5f - me->pos.x, cy = (float)b->bld.from.y + 0.5f - me->pos.y;

		if (!bc_nav_sees_edit(e->map, b->bld.from, x, y, z, build))
			return edit_stand(b, bp, x, y, z, build) ? BT_RUNNING : BT_FAILURE;
		b->wish.move = BC_MOVE_FREE;
		b->wish.mx = cx; b->wish.my = cy;
		return BT_RUNNING;
	}
	if (build) {
		/* its own body in the cell: back from it, to the far side of the
		 * stand, as a player does whose client shows him no cursor there */
		bc_body body;

		bc_body_of(me, &body);
		if (bc_body_overlaps(&body, x, y, z)) {
			float bx = (float)b->bld.from.x + 0.5f + 0.2f * (float)((b->bld.from.x > x) - (b->bld.from.x < x)) - me->pos.x;
			float by = (float)b->bld.from.y + 0.5f + 0.2f * (float)((b->bld.from.y > y) - (b->bld.from.y < y)) - me->pos.y;
			float l = sqrtf(bx * bx + by * by);

			b->wish.move = BC_MOVE_FREE;
			b->wish.mx = l > 1e-3f ? bx / l : 0.0f;
			b->wish.my = l > 1e-3f ? by / l : 0.0f;
			return BT_RUNNING;
		}
	}
	if (me->tool == (build ? BL_TOOL_BLOCK : BL_TOOL_SPADE) && e->now >= b->bld.edit_at) {
		if (build) {
			/* (a block line from here -- its start the placement a player
			 * makes, where the drag begins -- to the caller's end) */
			bc_nav_node to = b->bld.line_to;

			if (!b->bld.line) {
				to.x = (int16_t)x; to.y = (int16_t)y; to.z = (int16_t)z;
			}
			if (!bc_send_build(b, x, y, z, to.x, to.y, to.z, 0))
				return BT_RUNNING;      /* somebody in it: when he has gone */
		} else if (!bc_send_dig(b, x, y, z, 0, b->bld.fell ? BC_DIG_TAKE_DOWN : BC_DIG_KEEP)) {
			return BT_RUNNING;          /* (it would take down the team's own: held; fell's cut may) */
		}
		b->bld.edit_at = e->now + (build ? 0.5 : 0.4);
	}
	return BT_RUNNING;
}

bt_status bc_do_dig_at(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	bl_vec3 p;
	bt_status r;
	int x, y, z;

	(void)dt;
	if (a->count < 1 || !bc_place_of(b, a->text[0], &p) || !e->have_map) {
		b->bld.started = 0;
		return BT_FAILURE;
	}
	x = (int)floorf(p.x); y = (int)floorf(p.y); z = (int)floorf(p.z);
	if (!bc_map_in(x, y, z) || !bc_map_solid(e->map, x, y, z)) {
		b->bld.started = 0;
		return BT_SUCCESS;
	}
	if (!b->bld.started) {
		if (zoned(b, x, y, z, 1) || !edit_stand(b, NULL, x, y, z, 0))
			return BT_FAILURE;
		b->bld.started = 1;
		b->bld.until = e->now + EDIT_SECS;
	}
	r = edit_voxel(b, NULL, x, y, z, 0, EDIT_SECS);
	if (r != BT_RUNNING)
		b->bld.started = 0;
	return r;
}

/* --- dig_weakest <place> [voxels] ----------------------------------------
 *
 * Breaking a structure where it falls most. Of the solid voxels within
 * `voxels` of the place that a player could dig (from a floor in reach
 * that sees a face of it open to the air: edit_stand; not the map's
 * ground), the one whose removal the server's cull answers
 * with the most voxels dropped (bc_cull_would_drop: the engine floods its
 * map as the server floods its own). A structure with no such block -- two
 * wide, propped -- is cut a block wide: the voxel and one beside it, the
 * pair that drops the most -- never one that drops a team-mate with it
 * (one standing on what would fall: bc_team_floors). Chosen once, when it
 * starts; a team-mate come onto what it drops meanwhile, it gives that
 * cut up (FAILURE: the tree chooses again). HOW it is cut is
 * the cheapest it has, block by block: the weapon the tree names (an
 * item: `dig_weakest @breach 6 rocket`), a grenade -- both at a block in
 * its sight, the grenade landing on it (the server's 3x3x3) and it clear
 * of the blast: from where it stands, else from a place it can be hit from
 * (far_stand), which it goes to --, else dug as dig_at digs. SUCCESS when the cut is made (or the
 * blocks went otherwise); FAILURE nothing there drops anything (but with
 * a team-mate on it), a team-mate came onto it, digging not allowed, no
 * way near, 15 s on one voxel. */

static int open_face(const bc_map *m, int x, int y, int z)
{
	return !bc_map_solid(m, x + 1, y, z) || !bc_map_solid(m, x - 1, y, z) ||
	       !bc_map_solid(m, x, y + 1, z) || !bc_map_solid(m, x, y - 1, z) ||
	       !bc_map_solid(m, x, y, z + 1) || !bc_map_solid(m, x, y, z - 1);
}

/* CAN IT BE HIT FROM AN EYE THERE, and where to aim: what a weapon that
 * works from afar is asked of a place to stand (far_stand), and of where
 * the bot is now */
typedef int (*hits_from)(const bc_engine *e, bl_vec3 eye, int x, int y, int z, bl_vec3 *mark);

/* a straight line: a face of the voxel open to the air, in clear sight of
 * the eye -- its top first: what a grenade lands on and lies on till it
 * bursts (the spade's own rule, with its reach, is bc_nav_sees_edit) */
static const int8_t FACES[6][3] = { {0,0,-1}, {1,0,0}, {-1,0,0}, {0,1,0}, {0,-1,0}, {0,0,1} };

static int line_hits(const bc_engine *e, bl_vec3 eye, int x, int y, int z, bl_vec3 *mark)
{
	int i;

	for (i = 0; i < 6; i++) {
		bl_vec3 p;

		if (bc_map_solid(e->map, x + FACES[i][0], y + FACES[i][1], z + FACES[i][2]))
			continue;
		p.x = (float)x + 0.5f + 0.55f * (float)FACES[i][0];
		p.y = (float)y + 0.5f + 0.55f * (float)FACES[i][1];
		p.z = (float)z + 0.5f + 0.55f * (float)FACES[i][2];
		if (bc_sight_clear(e->map, eye, p)) {
			if (mark) *mark = p;
			return 1;
		}
	}
	return 0;
}

/* a grenade's arc: at a voxel it sees (a face of it in sight), aimed at an
 * open face -- its top first: what a lob lands on, seen or not from below
 * -- that lands with the voxel in its crater, the thrower clear of it */
static int arc_hits(const bc_engine *e, bl_vec3 eye, int x, int y, int z, bl_vec3 *mark)
{
	bl_vec3 p, vel;
	float flight;
	int i;

	if (!line_hits(e, eye, x, y, z, NULL))
		return 0;
	for (i = 0; i < 6; i++) {
		if (bc_map_solid(e->map, x + FACES[i][0], y + FACES[i][1], z + FACES[i][2]))
			continue;
		p.x = (float)x + 0.5f + 0.55f * (float)FACES[i][0];
		p.y = (float)y + 0.5f + 0.55f * (float)FACES[i][1];
		p.z = (float)z + 0.5f + 0.55f * (float)FACES[i][2];
		if (bc_grenade_lands(e->map, eye, p, x, y, z, &vel, &flight)) {
			if (mark) *mark = p;
			return 1;
		}
	}
	return 0;
}

static int in_sight(const bc_bot *b, int x, int y, int z)
{
	return line_hits(b->e, bc_me(b)->pos, x, y, z, NULL);
}

static int grenade_takes(const bc_bot *b, int x, int y, int z, bl_vec3 *mark)
{
	return arc_hits(b->e, bc_me(b)->pos, x, y, z, mark);
}

/* WHERE TO STAND TO HIT IT FROM AFAR: of the floors within r of the voxel,
 * a column in two, the nearest to the bot it can be hit from (`hits`) --
 * near across the ground, and far rather on its own level than up or down
 * (a platform's edge before the ground under it): the route to it is the
 * mover's to find, and one it found no way to is passed over (no_way_to).
 * Into b->bld.from; 0 for none among the FAR_LOOKS nearest. */
enum { FAR_LOOKS = 160 };

static int far_stand(bc_bot *b, int x, int y, int z, int r, hits_from hits)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	struct { float d; bc_nav_node n; } c[FAR_LOOKS];
	int sx, sy, i, n = 0;

	for (sy = y - r; sy <= y + r; sy += 2)
		for (sx = x - r; sx <= x + r; sx += 2) {
			uint64_t st;

			if (!bc_map_in(sx, sy, 0) || (sx - x) * (sx - x) + (sy - y) * (sy - y) > r * r)
				continue;
			for (st = bc_map_stand_bits(bc_map_col(e->map, sx, sy)); st; st &= st - 1) {
				bc_nav_node s;
				float dx = (float)sx + 0.5f - me->pos.x, dy = (float)sy + 0.5f - me->pos.y, d;

				s.x = (int16_t)sx; s.y = (int16_t)sy; s.z = (int16_t)bc_ctz64(st);
				if (s.z >= BC_MAP_WATER_Z || no_way_to(b, s))
					continue;
				d = sqrtf(dx * dx + dy * dy) + 3.0f * fabsf((float)s.z - 2.25f - me->pos.z);
				if (n == FAR_LOOKS && d >= c[n - 1].d)
					continue;
				for (i = n < FAR_LOOKS ? n++ : n - 1; i > 0 && c[i - 1].d > d; i--)
					c[i] = c[i - 1];
				c[i].d = d;
				c[i].n = s;
			}
		}
	for (i = 0; i < n; i++) {
		bl_vec3 eye;

		eye.x = (float)c[i].n.x + 0.5f; eye.y = (float)c[i].n.y + 0.5f; eye.z = (float)c[i].n.z - 2.25f;
		if (hits(e, eye, x, y, z, NULL)) {
			b->bld.from = c[i].n;
			return 1;
		}
	}
	return 0;
}

/* a block of a cut it can make, and how dear: 2 from where it stands
 * (with a weapon the tree names, in its sight; with a grenade, one that
 * lands on it from here), 1 from a floor that digs it (walked to), 0 not */
static int cuttable(bc_bot *b, int x, int y, int z, int with_item, int with_grenade)
{
	if ((with_item && in_sight(b, x, y, z)) || (with_grenade && grenade_takes(b, x, y, z, NULL)))
		return 2;
	return edit_stand(b, NULL, x, y, z, 0) ? 1 : 0;
}

/* THE TEAM'S FLOORS: the voxels its living team-mates, itself among
 * them, stand on -- under each corner of a body's soles (a body is held
 * by any of its four: body.h). A cut that drops one of them drops a
 * team-mate with it (2026-12-02, babel: four men gone down the other
 * team's stair fell with it when a team-mate breached it under them). */
int bc_team_floors(const bc_bot *b, int (*on)[3])
{
	const bc_engine *e = b->e;
	int i, k, n = 0, team = bc_me(b)->team;

	for (i = 0; i < BL_MAX_PLAYERS; i++) {
		const bl_player *p = &e->w.players[i];
		bc_body body;
		int fz;

		if (p->state != BL_ALIVE || p->team != team)
			continue;
		bc_body_of(p, &body);
		fz = (int)floorf(bc_body_feet(&body) + 0.5f);
		for (k = 0; k < 4; k++) {
			on[n][0] = (int)floorf(p->pos.x + (k & 1 ? 0.45f : -0.45f));
			on[n][1] = (int)floorf(p->pos.y + (k & 2 ? 0.45f : -0.45f));
			on[n][2] = fz;
			n++;
		}
	}
	return n;
}

/* the cut as chosen, the blocks of it still standing: does it drop a
 * team-mate (bc_team_floors)? */
static int cut_drops_mate(bc_bot *b)
{
	static int on[BC_FLOORS_MAX][3];
	bc_engine *e = b->e;
	const bc_nav_node *c = b->bld.cut;
	int n = bc_team_floors(b, on), hit = 0;

	if (b->bld.n_cut == 2 && bc_map_solid(e->map, c[1].x, c[1].y, c[1].z))
		bc_cull_would_drop_on(e->map, e->cull, c[0].x, c[0].y, c[0].z, c[1].x, c[1].y, c[1].z, on, n, &hit);
	else if (bc_map_solid(e->map, c[0].x, c[0].y, c[0].z))
		bc_cull_would_drop_on(e->map, e->cull, c[0].x, c[0].y, c[0].z, -1, -1, -1, on, n, &hit);
	else if (b->bld.n_cut == 2)
		bc_cull_would_drop_on(e->map, e->cull, c[1].x, c[1].y, c[1].z, -1, -1, -1, on, n, &hit);
	return hit;
}

/* THE CUT THAT DROPS THE MOST, for every word that breaks a structure
 * (dig_weakest, shoot_out): of the voxels a word may cut -- its own
 * candidates, given one by one by `next` -- the one whose removal the
 * server's collapse, run on the bot's map, answers with the most voxels
 * dropped, never one that drops a team-mate (bc_team_floors). Of equals,
 * the one cut the cheapest (`how`: 0 it cannot be, the more the cheaper;
 * NULL: all alike), else the first given. A word that cuts two voxels at
 * once (`pair`: may this voxel beside a candidate go with it) is asked for
 * pairs only when no voxel alone drops anything: a voxel and one beside
 * it, the dearer of the two its price. A cut counts that drops at least
 * `least` voxels (0: any voxel it can cut, the most dropping first). Into b->bld.cut and n_cut; returns what it drops, 0 for
 * none. */
typedef struct cut_ask cut_ask;
struct cut_ask {
	int (*next)(bc_bot *b, cut_ask *q, int v[3]);   /* the next candidate: 0 at the end */
	int (*pair)(bc_bot *b, int x, int y, int z);
	int (*how)(bc_bot *b, const cut_ask *q, int x, int y, int z);
	int least;
	int top;                /* the cheapest price there is: an equal of a cut at it is
	                           not priced (0: not known) */
	/* the candidates' own: a ball about a voxel, or a blueprint's cells */
	int ax, ay, az, r, cx, cy, cz;
	const bc_blueprint *bp;
	int k;
	float reach;
	int with_item, with_grenade;
};

static int cut_choose(bc_bot *b, cut_ask *q, void (*restart)(cut_ask *q))
{
	static const int8_t d[6][3] = { {1,0,0}, {-1,0,0}, {0,1,0}, {0,-1,0}, {0,0,1}, {0,0,-1} };
	static int on[BC_FLOORS_MAX][3];
	bc_engine *e = b->e;
	int v[3], i, pass, found = 0, best = 0, best_how = 0, n_on = bc_team_floors(b, on);

	b->bld.n_cut = 0;
	for (pass = 0; pass < (q->pair ? 2 : 1) && !found; pass++) {
		restart(q);
		while (q->next(b, q, v)) {
			int x = v[0], y = v[1], z = v[2];

			for (i = pass ? 0 : 5; i < 6; i++) {
				int wx = x + d[i][0], wy = y + d[i][1], wz = z + d[i][2], n, mate, how;

				if (pass && !q->pair(b, wx, wy, wz))
					continue;
				n = pass ? bc_cull_would_drop_on(e->map, e->cull, x, y, z, wx, wy, wz, on, n_on, &mate)
				         : bc_cull_would_drop_on(e->map, e->cull, x, y, z, -1, -1, -1, on, n_on, &mate);
				if (mate || n < q->least || (found && n < best) ||
				    (found && n == best && q->top && best_how >= q->top))
					continue;       /* (a team-mate stands on what would fall) */
				how = q->how ? q->how(b, q, x, y, z) : 1;
				if (how && pass && q->how) {
					int h2 = q->how(b, q, wx, wy, wz);

					how = h2 < how ? h2 : how;
				}
				if (!how || (found && n == best && how <= best_how))
					continue;
				found = 1;
				best_how = how;
				best = n;
				b->bld.cut[0].x = (int16_t)x; b->bld.cut[0].y = (int16_t)y; b->bld.cut[0].z = (int16_t)z;
				b->bld.cut[1].x = (int16_t)wx; b->bld.cut[1].y = (int16_t)wy; b->bld.cut[1].z = (int16_t)wz;
				b->bld.n_cut = (uint8_t)(pass ? 2 : 1);
			}
		}
	}
	return found ? best : 0;
}

/* dig_weakest's candidates: the voxels within r of the place, above the
 * ground the server keeps, with a face open to the air, that no zone
 * keeps its hands off; a voxel beside one may go with it when it is solid
 * and no zone keeps it either; the price, cuttable's */
static void ball_restart(cut_ask *q)
{
	q->cx = q->ax - q->r; q->cy = q->ay - q->r; q->cz = q->az - q->r;
}

static int ball_next(bc_bot *b, cut_ask *q, int v[3])
{
	bc_engine *e = b->e;

	for (; q->cz <= q->az + q->r; q->cz++, q->cy = q->ay - q->r)
		for (; q->cy <= q->ay + q->r; q->cy++, q->cx = q->ax - q->r)
			for (; q->cx <= q->ax + q->r; q->cx++) {
				int x = q->cx, y = q->cy, z = q->cz;

				if ((x - q->ax) * (x - q->ax) + (y - q->ay) * (y - q->ay) + (z - q->az) * (z - q->az) > q->r * q->r ||
				    z < 0 || z >= BC_MAP_GROUND_Z || !bc_map_solid(e->map, x, y, z) ||
				    !open_face(e->map, x, y, z) || zoned(b, x, y, z, 1))
					continue;
				v[0] = x; v[1] = y; v[2] = z;
				q->cx++;
				return 1;
			}
	return 0;
}

static int ball_pair(bc_bot *b, int x, int y, int z)
{
	return z < BC_MAP_GROUND_Z && bc_map_solid(b->e->map, x, y, z) && !zoned(b, x, y, z, 1);
}

static int ball_how(bc_bot *b, const cut_ask *q, int x, int y, int z)
{
	return cuttable(b, x, y, z, q->with_item, q->with_grenade);
}

static int choose_cut(bc_bot *b, bl_vec3 at, int r, int with_item, int with_grenade)
{
	cut_ask q;

	memset(&q, 0, sizeof q);
	q.next = ball_next;
	q.pair = ball_pair;
	q.how = ball_how;
	q.least = 1;
	q.ax = (int)floorf(at.x); q.ay = (int)floorf(at.y); q.az = (int)floorf(at.z);
	q.r = r;
	q.with_item = with_item;
	q.with_grenade = with_grenade;
	return cut_choose(b, &q, ball_restart);
}

/* To a place the voxel can be hit from, and there a moment for the throw
 * (the caller's, tried each tick wherever the bot is). b->bld.afar: 0 none
 * looked for yet, else which try is under way; past FAR_TRIES it is given
 * up, and the spade's turn. RUNNING on the way and there; FAILURE given up. */
enum { FAR_TRIES = 4 };
static const double FAR_SECS = 4.0;         /* there, and it cannot be done after all: another place */

static bt_status from_afar(bc_bot *b, const bc_nav_node *v, bl_vec3 at, int r, hits_from hits)
{
	bc_engine *e = b->e;
	bl_vec3 stand;
	int st;

	if (b->bld.afar == 0) {
		b->bld.dx = -1;                 /* (`from` is this stand's now) */
		if (!far_stand(b, v->x, v->y, v->z, r, hits)) {
			b->bld.afar = FAR_TRIES + 1;
			return BT_FAILURE;
		}
		b->bld.afar = 1;
	}
	stand.x = (float)b->bld.from.x + 0.5f; stand.y = (float)b->bld.from.y + 0.5f;
	stand.z = (float)b->bld.from.z - 2.25f;
	st = bc_move_to_raw(b, stand, 0.0f);
	bc_fire_at_will(b);
	if (st != BC_MV_FAILED && st != BC_MV_ARRIVED) {
		b->bld.until = e->now + EDIT_SECS;
		return BT_RUNNING;
	}
	if (st == BC_MV_ARRIVED && b->bld.until - e->now > EDIT_SECS - FAR_SECS) {
		b->wish.move = BC_MOVE_NONE;
		if (b->wish.fire_pid < 0) {
			b->wish.look = BC_LOOK_POINT;
			b->wish.look_at = at;
		}
		return BT_RUNNING;
	}
	no_way_noted(b, b->bld.from);
	b->bld.until = e->now + EDIT_SECS;
	if (++b->bld.afar > FAR_TRIES || !far_stand(b, v->x, v->y, v->z, r, hits)) {
		b->bld.afar = FAR_TRIES + 1;
		return BT_FAILURE;
	}
	return BT_RUNNING;
}

/* its gun's rounds take the block from where it stands: a face of it in
 * sight (the point to aim at, in *mark), a round to fire, within its gun's
 * reach and as near as its rounds land on the block they are aimed at --
 * the gun's spread within half a block (a rifle's 83, an SMG's 41, a
 * shotgun's 20: past that a shell's pellets go round it) */
static int gun_takes(bc_bot *b, int x, int y, int z, bl_vec3 *mark)
{
	const bl_player *me = bc_me(b);
	float dx = (float)x + 0.5f - me->pos.x, dy = (float)y + 0.5f - me->pos.y, dz = (float)z + 0.5f - me->pos.z;
	float reach = bc_gun_reach(b), lands = 0.5f / bc_gun(me->gun)->spread;

	if (lands < reach)
		reach = lands;

	return (me->mag > 0 || me->reserve > 0) && dx * dx + dy * dy + dz * dz <= reach * reach &&
	       line_hits(b->e, me->pos, x, y, z, mark);
}

/* TAKING OUT THE CUT CHOSEN (bld.cut), block by block, the cheapest way
 * it has: the item named, a grenade -- both from where it stands, at a
 * block in its sight --, its gun's rounds (`gun`: from where it stands, a
 * block in sight in its reach: bc_block_trigger), the item or a grenade
 * from a place that will do, gone to; else the spade from a stand. Within
 * EDIT_SECS of the cut's start or the last blast. RUNNING at it; SUCCESS
 * the cut is down (or a block of it dug); FAILURE out of time, no stand. */
static bt_status cut_out(bc_bot *b, const char *item, int gun)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bt_status r = BT_SUCCESS;
	int k, with_item;

	for (k = 0; k < b->bld.n_cut; k++) {
		const bc_nav_node *v = &b->bld.cut[k];
		bl_vec3 c, face, mark;

		if (!bc_map_solid(e->map, v->x, v->y, v->z))
			continue;
		if (e->now >= b->bld.until) {
			r = BT_FAILURE;
			break;
		}
		c.x = (float)v->x + 0.5f; c.y = (float)v->y + 0.5f; c.z = (float)v->z + 0.5f;
		/* a blast on its way: it waits for it, watching */
		if (b->bld.blast && e->now < b->bld.edit_at) {
			b->wish.move = BC_MOVE_NONE;
			b->wish.look = BC_LOOK_POINT;
			b->wish.look_at = c;
			return BT_RUNNING;
		}
		b->bld.blast = 0;
		/* HOW, the cheapest it has: the weapon the tree named, a grenade,
		 * then the spade -- the first two from where it stands, at a block
		 * in its sight; or from a place that will do, gone to */
		if (b->nade.phase == 0 && in_sight(b, v->x, v->y, v->z)) {
			if (item && bc_item_use_at(b, item, c)) {
				b->bld.blast = 1;
				b->bld.edit_at = e->now + 3.0;      /* a weapon's flight, and the blast */
				b->bld.until = e->now + EDIT_SECS;
				return BT_RUNNING;
			}
		}
		if (me->grenades > 0 && (b->nade.phase != 0 || grenade_takes(b, v->x, v->y, v->z, &face))) {
			/* at the face it sees (its top first): a grenade lands on a
			 * block, it does not go into one */
			bt_status t = bc_throw_at(b, b->nade.phase != 0 ? c : face, 1);

			if (t == BT_RUNNING)
				return BT_RUNNING;
			if (t == BT_SUCCESS) {
				b->bld.blast = 1;
				b->bld.edit_at = e->now + (double)b->nade.fuse + 0.5;
				b->bld.until = e->now + EDIT_SECS;
				return BT_RUNNING;
			}
		}
		if (gun && k == 0 && b->nade.phase == 0 && gun_takes(b, v->x, v->y, v->z, &mark)) {
			/* rounds, from where it stands (bc_block_trigger: cut[0]) */
			b->wish.move = BC_MOVE_NONE;
			b->wish.tool = BL_TOOL_GUN;
			b->wish.look = BC_LOOK_POINT;
			b->wish.look_at = mark;
			b->wish.hold_fire = 1;
			b->wish.fire_block = 1;
			return BT_RUNNING;
		}
		with_item = item && bc_item_count(b, item) > 0;
		if (b->bld.afar <= FAR_TRIES && (with_item || me->grenades > 0)) {
			bt_status t = from_afar(b, v, c, with_item ? 48 : 36, with_item ? line_hits : arc_hits);

			if (t == BT_RUNNING)
				return t;
		}
		if (b->bld.dx != k) {
			/* this voxel's own stand */
			if (!edit_stand(b, NULL, v->x, v->y, v->z, 0)) {
				r = BT_FAILURE;
				break;
			}
			b->bld.dx = (int8_t)k;
		}
		r = edit_voxel(b, NULL, v->x, v->y, v->z, 0, EDIT_SECS);
		break;
	}
	return r;
}

bt_status bc_do_dig_weakest(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const char *item = a->count > 2 && a->text[2] && a->text[2][0] ? a->text[2] : NULL;
	bl_vec3 p;
	bt_status r;
	int with_item, with_grenade;

	(void)dt;
	if (a->count < 1 || !bc_place_of(b, a->text[0], &p) || !e->have_map || !e->cull) {
		b->bld.started = 0;
		return BT_FAILURE;
	}
	with_item = item && bc_item_count(b, item) > 0;
	with_grenade = me->grenades > 0;
	if (!b->bld.started) {
		if (choose_cut(b, p, a->count > 1 && a->num[1] > 0.0f ? (int)(a->num[1] + 0.5f) : 6, with_item, with_grenade) == 0)
			return BT_FAILURE;
		b->bld.started = 1;
		b->bld.dx = -1;             /* which voxel of the cut it stands for: none yet */
		b->bld.blast = 0;
		b->bld.afar = 0;
		b->bld.until = e->now + EDIT_SECS;
	} else if (cut_drops_mate(b)) {
		/* a team-mate came onto what it would drop: not this cut, now */
		b->bld.started = 0;
		return BT_FAILURE;
	}
	r = cut_out(b, item, 0);
	if (r == BT_RUNNING)
		return r;
	b->bld.started = 0;
	return r;
}

/* --- shoot_out <blueprint> [reach] ----------------------------------------
 *
 * Breaking a structure of the other team's with the gun, from where the
 * bot stands (item 51; the owner, 15 Dec: "smg is useful to destroy tower:
 * decide where to cut it"). Of the solid blocks of THEIR blueprint `name`
 * (the gamemode's "<name>@<their team>"; none its own team builds too:
 * bc_parts_for) within `reach` (the gun's, else) and in its sight (a face
 * open to the air in clear sight of the eye: line_hits), the one whose
 * loss the server's collapse answers with the most voxels dropped -- run
 * on the bot's map, as dig_weakest's --, never one that drops a team-mate
 * with it. Chosen when it starts, from what it sees: a step hidden behind
 * another is not looked for (item 41's gun, dropped, waited on one such).
 * It stands, the gun on the face it sees, and fires when the round's line
 * meets that block first (bc_block_trigger); a round wears a block as a
 * client's does (lib_bot's bot_round_on_block: 100, healed 10 s after its
 * last hit; a rifle's 50, an SMG's 34, a pellet 22). It fires at no man
 * meanwhile (a few tenths of a second with an SMG). SUCCESS the block is
 * gone; FAILURE nothing of theirs in sight drops anything, it went out of
 * sight, a team-mate came onto what would fall, SHOOT_SECS. */
static const double SHOOT_SECS = 6.0;

/* shoot_out's candidates: the solid cells of their blueprint, none its own
 * team builds too, within reach and in its sight */
static void cells_restart(cut_ask *q)
{
	q->k = 0;
}

static int cells_next(bc_bot *b, cut_ask *q, int v[3])
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_nav_protect *ours = bc_parts_for(e, me->team);

	while (q->k < q->bp->n) {
		const bc_bp_cell *c = &q->bp->cells[q->k++];
		float dx = (float)c->x + 0.5f - me->pos.x, dy = (float)c->y + 0.5f - me->pos.y, dz = (float)c->z + 0.5f - me->pos.z;

		if (!bc_map_solid(e->map, c->x, c->y, c->z) || (ours && bc_nav_protect_has(ours, c->x, c->y, c->z)) ||
		    dx * dx + dy * dy + dz * dz > q->reach * q->reach || !line_hits(e, me->pos, c->x, c->y, c->z, NULL))
			continue;
		v[0] = c->x; v[1] = c->y; v[2] = c->z;
		return 1;
	}
	return 0;
}

static int shoot_choose(bc_bot *b, const char *name, float reach)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	char full[48];
	cut_ask q;

	if (!e->blueprints || (me->team != 1 && me->team != 2))
		return 0;
	memset(&q, 0, sizeof q);
	snprintf(full, sizeof full, "%.40s@%d", name, me->team == 1 ? 2 : 1);
	if (!(q.bp = bc_blueprint_get(e->blueprints, full)))
		return 0;
	q.next = cells_next;
	q.least = 1;
	q.reach = reach;
	return cut_choose(b, &q, cells_restart);
}

/* THE TRIGGER ON A BLOCK: the gun out, loaded, and the round's line along
 * the head (the server's ray: bc_lsd_cast_ray) meeting the block first */
uint8_t bc_block_trigger(bc_bot *b, bl_vec3 ori)
{
	const bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_nav_node *v = &b->bld.cut[0];
	float from[3], to[3];
	int hit[3];

	if (b->bld.n_cut < 1 || me->tool != BL_TOOL_GUN || me->mag == 0 || e->now < b->fight.reloading_until ||
	    e->now < b->fight.fire_block_until || !e->have_map)
		return 0;
	from[0] = me->pos.x; from[1] = me->pos.y; from[2] = me->pos.z;
	to[0] = from[0] + ori.x * 128.0f; to[1] = from[1] + ori.y * 128.0f; to[2] = from[2] + ori.z * 128.0f;
	if (!bc_lsd_cast_ray(e->map, from, to, hit))
		return 0;
	return (hit[0] & 511) == v->x && (hit[1] & 511) == v->y && hit[2] == v->z ? BL_M_PRIMARY : 0;
}

bt_status bc_do_shoot_out(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const bc_nav_node *v = &b->bld.cut[0];
	bl_vec3 mark;

	(void)dt;
	if (a->count < 1 || !a->text[0] || !e->have_map || !e->cull) {
		b->bld.started = 0;
		return BT_FAILURE;
	}
	if (!b->bld.started) {
		if (shoot_choose(b, a->text[0], a->count > 1 && a->num[1] > 0.0f ? a->num[1] : bc_gun_reach(b)) == 0)
			return BT_FAILURE;
		b->bld.started = 1;
		b->bld.until = e->now + SHOOT_SECS;
	} else if (cut_drops_mate(b)) {
		b->bld.started = 0;
		return BT_FAILURE;
	}
	if (!bc_map_solid(e->map, v->x, v->y, v->z)) {
		b->bld.started = 0;
		return BT_SUCCESS;
	}
	if (e->now >= b->bld.until || !line_hits(e, me->pos, v->x, v->y, v->z, &mark)) {
		b->bld.started = 0;
		return BT_FAILURE;
	}
	b->wish.move = BC_MOVE_NONE;
	b->wish.tool = BL_TOOL_GUN;
	b->wish.look = BC_LOOK_POINT;
	b->wish.look_at = mark;
	b->wish.hold_fire = 1;          /* (no man meanwhile: fire_at_will would turn the head) */
	b->wish.fire_block = 1;
	return BT_RUNNING;
}

/* --- destroy <place> [voxels] [item] --------------------------------------
 *
 * Taking down a structure of the other team's (the owner, 17 Dec: "ability
 * to ask team to destroy a structure"), all of it, not one cut. THE
 * STRUCTURE: the blocks the other team built (bc_block_team) within
 * `voxels` of the place (2: a ping is on a surface, the block behind it),
 * and every block of theirs joined to those face to face -- a bunker, a
 * tower, a stair, however it stands --, at most BC_DESTROY_MOST, found
 * when it starts (past that, the rest of it is not this call's: the call
 * ends with its part down, and the next one finds what is left of it
 * about the place). Never a block of its own team's, the map's, or one a
 * zone keeps its hands off. Each block in turn, by the shared chooser
 * (cut_choose): the one whose loss drops the most of it first, then the
 * rest one by one, of equals the cheapest, then the nearest the place;
 * taken out the cheapest way it has (cut_out): the item named, a grenade,
 * its gun's rounds from where it stands, the item or a grenade from a
 * place it goes to, the spade. A block it cannot take out is left. RUNNING
 * at it; SUCCESS none of it stands; FAILURE nothing of theirs there, or
 * what is left it cannot take out. A ping it answers is answered when it
 * ends. */

/* the team a voxel's builder is the other one of: a block of the other
 * team's it may take out */
int bc_theirs_at(const bc_engine *e, int team, int x, int y, int z)
{
	return (team == 1 || team == 2) && bc_block_team(e, x, y, z) == 3 - team && z < BC_MAP_GROUND_Z &&
	       !zoned_for(e, team, x, y, z, 1);
}

int bc_theirs_near(const bc_engine *e, int team, bl_vec3 at, int r)
{
	int ax = (int)floorf(at.x), ay = (int)floorf(at.y), az = (int)floorf(at.z), x, y, z;

	for (z = az - r; z <= az + r; z++)
		for (y = ay - r; y <= ay + r; y++)
			for (x = ax - r; x <= ax + r; x++)
				if ((x - ax) * (x - ax) + (y - ay) * (y - ay) + (z - az) * (z - az) <= r * r &&
				    bc_theirs_at(e, team, x, y, z))
					return 1;
	return 0;
}

static int theirs(const bc_bot *b, int x, int y, int z)
{
	return bc_theirs_at(b->e, bc_me(b)->team, x, y, z);
}

static int part_has(const bc_bot *b, int x, int y, int z)
{
	int i;

	for (i = 0; i < b->dst.n; i++)
		if (b->dst.part[i].x == x && b->dst.part[i].y == y && b->dst.part[i].z == z)
			return 1;
	return 0;
}

static void part_add(bc_bot *b, int x, int y, int z)
{
	if (b->dst.n >= BC_DESTROY_MOST || !theirs(b, x, y, z) || part_has(b, x, y, z))
		return;
	b->dst.part[b->dst.n].x = (int16_t)x; b->dst.part[b->dst.n].y = (int16_t)y; b->dst.part[b->dst.n].z = (int16_t)z;
	b->dst.n++;
}

/* the structure about the place, into b->dst: how many voxels */
static int structure_at(bc_bot *b, bl_vec3 at, int r)
{
	static const int8_t d[6][3] = { {1,0,0}, {-1,0,0}, {0,1,0}, {0,-1,0}, {0,0,1}, {0,0,-1} };
	int ax = (int)floorf(at.x), ay = (int)floorf(at.y), az = (int)floorf(at.z), x, y, z, i, k;

	b->dst.n = 0;
	for (z = az - r; z <= az + r; z++)
		for (y = ay - r; y <= ay + r; y++)
			for (x = ax - r; x <= ax + r; x++)
				if ((x - ax) * (x - ax) + (y - ay) * (y - ay) + (z - az) * (z - az) <= r * r)
					part_add(b, x, y, z);
	for (k = 0; k < b->dst.n && b->dst.n < BC_DESTROY_MOST; k++)
		for (i = 0; i < 6; i++)
			part_add(b, b->dst.part[k].x + d[i][0], b->dst.part[k].y + d[i][1], b->dst.part[k].z + d[i][2]);
	return b->dst.n;
}

static void part_restart(cut_ask *q)
{
	q->k = 0;
}

/* its blocks still standing that it can get at: a face open to the air */
static int part_next(bc_bot *b, cut_ask *q, int v[3])
{
	while (q->k < b->dst.live) {
		const bc_nav_node *c = &b->dst.part[q->k++];

		if (!theirs(b, c->x, c->y, c->z) || !open_face(b->e->map, c->x, c->y, c->z))
			continue;
		v[0] = c->x; v[1] = c->y; v[2] = c->z;
		return 1;
	}
	return 0;
}

/* 2 from where it stands (the item in sight, a grenade that lands on it,
 * its gun's rounds), 1 the spade from a stand, 0 not */
static int part_how(bc_bot *b, const cut_ask *q, int x, int y, int z)
{
	if ((q->with_item && in_sight(b, x, y, z)) || (q->with_grenade && grenade_takes(b, x, y, z, NULL)) ||
	    gun_takes(b, x, y, z, NULL))
		return 2;
	return edit_stand(b, NULL, x, y, z, 0) ? 1 : 0;
}

/* a voxel of it given up: not chosen again (to the end of the list, past
 * `live`), still counted as standing */
static void part_drop(bc_bot *b, int x, int y, int z)
{
	int i;

	for (i = 0; i < b->dst.live; i++)
		if (b->dst.part[i].x == x && b->dst.part[i].y == y && b->dst.part[i].z == z) {
			bc_nav_node t = b->dst.part[i];

			b->dst.part[i] = b->dst.part[--b->dst.live];
			b->dst.part[b->dst.live] = t;
			return;
		}
}

static int part_left(const bc_bot *b)
{
	int i, n = 0;

	for (i = 0; i < b->dst.n; i++)
		n += theirs(b, b->dst.part[i].x, b->dst.part[i].y, b->dst.part[i].z);
	return n;
}

bt_status bc_do_destroy(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	const char *place = a->count > 0 ? a->text[0] : NULL;
	const char *item = a->count > 2 && a->text[2] && a->text[2][0] ? a->text[2] : NULL;
	bl_vec3 p;
	bt_status r;

	(void)dt;
	if (!place || !bc_place_of(b, place, &p) || !e->have_map || !e->cull) {
		b->dst.on = 0;
		b->bld.started = 0;
		bc_ping_answered(b, place);
		return BT_FAILURE;
	}
	if (!b->dst.on) {
		/* the structure found for this place before, if it was stopped
		 * at it (the tree entered afresh): what is left of it, not what is
		 * about the place now -- the place may be gone with the rest */
		if (b->dst.n == 0 || fabsf(b->dst.at.x - p.x) > 0.5f || fabsf(b->dst.at.y - p.y) > 0.5f ||
		    fabsf(b->dst.at.z - p.z) > 0.5f || part_left(b) == 0) {
			if (structure_at(b, p, a->count > 1 && a->num[1] > 0.0f ? (int)(a->num[1] + 0.5f) : BC_DESTROY_R) == 0) {
				bc_ping_answered(b, place);
				return BT_FAILURE;
			}
			b->dst.live = b->dst.n;
			b->dst.at = p;
		}
		b->dst.on = 1;
		b->bld.started = 0;
	}
	if (b->bld.started && cut_drops_mate(b))
		b->bld.started = 0;         /* a team-mate came onto what it would drop: another */
	if (!b->bld.started) {
		cut_ask q;

		memset(&q, 0, sizeof q);
		q.next = part_next;
		q.how = part_how;
		q.least = 0;
		q.top = 2;
		q.with_item = item && bc_item_count(b, item) > 0;
		q.with_grenade = me->grenades > 0;
		cut_choose(b, &q, part_restart);
		if (b->bld.n_cut == 0) {
			int left = part_left(b);

			b->dst.on = 0;
			b->dst.n = 0;
			bc_ping_answered(b, place);
			return left ? BT_FAILURE : BT_SUCCESS;
		}
		b->bld.n_cut = 1;
		b->bld.started = 1;
		b->bld.dx = -1;
		b->bld.blast = 0;
		b->bld.afar = 0;
		b->bld.until = e->now + EDIT_SECS;
	}
	r = cut_out(b, item, 1);
	if (r == BT_RUNNING)
		return r;
	b->bld.started = 0;
	if (r == BT_FAILURE)
		part_drop(b, b->bld.cut[0].x, b->bld.cut[0].y, b->bld.cut[0].z);
	return BT_RUNNING;              /* the next block, at its next tick */
}

void bc_do_destroy_stop(void *bot, const bt_args *a)
{
	bc_bot *b = bot;

	b->dst.on = 0;
	bc_do_build_stop(bot, a);
}

/* --- fell <place> ---------------------------------------------------------
 *
 * Bringing down what is under a place -- a man on a tower, a roof, a wall
 * there is no way up -- by cutting it through at one LEVEL, with whoever
 * of the team does the same. dig_weakest is one bot's one cut, a block or
 * two: what is thicker than that drops nothing for it. Here the cut is all
 * the voxels that hold the place up at a height (bc_cull_holding), as many
 * as there are: the height with the fewest, of equals the one nearest to
 * eye level for who stands at it (the only one seen right into). The choice
 * is the map's, not the bot's, so a team comes to the same one, and what one
 * has dug makes that height the cheaper for the rest. Each digs a voxel
 * nobody else is at (with none such, one that somebody is), then the next.
 * Nobody is spared the fall: for a team that minds dropping its own, there
 * is dig_weakest.
 *
 * RUNNING while there is something to cut; SUCCESS when the place is no
 * longer up there; FAILURE when no height can be cut: the land itself
 * (more than FELL_MOST voxels), what a zone or the server keeps, nothing a
 * floor in reach sees. */

enum { FELL_MOST = 160, FELL_DEEP = 40 };
static const double FELL_SECS = 3.0;    /* at the stand, and it is still there: refused (as long as a route waits) */

/* the solid voxels under the corners of a body whose eye is at p, or (it
 * hops) up to three under its soles */
static int floors_under(const bc_map *m, bl_vec3 p, int (*on)[3])
{
	int fz = (int)floorf(p.z + 2.75f), z, k, n = 0;

	for (z = fz; z <= fz + 3 && n == 0; z++)
		for (k = 0; k < 4; k++) {
			int x = (int)floorf(p.x + (k & 1 ? 0.45f : -0.45f)), y = (int)floorf(p.y + (k & 2 ? 0.45f : -0.45f));

			if (!bc_map_in(x, y, z) || !bc_map_solid(m, x, y, z))
				continue;
			on[n][0] = x; on[n][1] = y; on[n][2] = z;
			n++;
		}
	return n;
}

/* a team-mate is at that voxel of the cut */
static int felled_by_mate(const bc_bot *b, const int v[3])
{
	const bc_engine *e = b->e;
	int i;

	for (i = 0; i < e->max_bots; i++) {
		const bc_bot *o = &e->bots[i];

		if (o != b && o->used && o->alive && o->bld.fell && o->bld.cut[0].x == v[0] && o->bld.cut[0].y == v[1] &&
		    o->bld.cut[0].z == v[2] && e->w.players[o->pid].team == bc_me(b)->team)
			return 1;
	}
	return 0;
}

/* the voxels to cut at a height, all of them its to dig, or 0 */
static int fell_level(bc_bot *b, int (*on)[3], int n_on, int z, int (*v)[3])
{
	bc_engine *e = b->e;
	int n = bc_cull_holding(e->map, e->cull, on, n_on, z, v, FELL_MOST), i;

	for (i = 0; i < n; i++)
		if (zoned(b, v[i][0], v[i][1], v[i][2], 1) || bc_nav_protect_has(&e->protect, v[i][0], v[i][1], v[i][2]))
			return 0;
	return n;
}

/* a floor to dig it from, lower than the place (on what is to fall there is
 * no way) */
static int fell_stand(bc_bot *b, const int v[3], int place_z)
{
	return open_face(b->e->map, v[0], v[1], v[2]) && edit_stand(b, NULL, v[0], v[1], v[2], 0) && b->bld.from.z > place_z;
}

/* its voxel at the height: the nearest it can dig that nobody is at, else
 * the nearest. Into b->bld (cut[0], from); 0 for none */
static int fell_voxel(bc_bot *b, int (*on)[3], int n_on, int z)
{
	static int v[FELL_MOST][3];
	const bl_player *me = bc_me(b);
	int n = fell_level(b, on, n_on, z, v), i, best = -1;
	float best_d = 0.0f;
	bc_nav_node from = b->bld.from;

	for (i = 0; i < n; i++) {
		float dx = (float)v[i][0] + 0.5f - me->pos.x, dy = (float)v[i][1] + 0.5f - me->pos.y;
		float d = dx * dx + dy * dy + (felled_by_mate(b, v[i]) ? 1e6f : 0.0f);

		if ((best >= 0 && d >= best_d) || !fell_stand(b, v[i], on[0][2]))
			continue;
		best = i;
		best_d = d;
		from = b->bld.from;
	}
	if (best < 0)
		return 0;
	b->bld.from = from;
	b->bld.cut[0].x = (int16_t)v[best][0]; b->bld.cut[0].y = (int16_t)v[best][1]; b->bld.cut[0].z = (int16_t)z;
	b->bld.until = b->e->now + FELL_SECS;
	return 1;
}

/* the height to cut at; 0 for none */
static int fell_height(bc_bot *b, int (*on)[3], int n_on)
{
	static int v[FELL_MOST][3];
	int z, best = 0, best_n = 0, best_off = 0;

	for (z = on[0][2] + 1; z <= on[0][2] + FELL_DEEP && z < BC_MAP_GROUND_Z; z++) {
		int n = fell_level(b, on, n_on, z, v), i, off;

		if (n == 0 || (best && n > best_n))
			continue;
		for (i = 0; i < n && !fell_stand(b, v[i], on[0][2]); i++) { }
		if (i == n)
			continue;
		off = abs(b->bld.from.z - 3 - z);
		if (best && n == best_n && off >= best_off)
			continue;
		best = z;
		best_n = n;
		best_off = off;
	}
	return best;
}

bt_status bc_do_fell(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bc_nav_node *c = &b->bld.cut[0];
	int on[4][3], n_on, z;
	bl_vec3 p;

	(void)dt;
	if (a->count < 1 || !e->have_map || !e->cull || !bc_place_of(b, a->text[0], &p)) {
		b->bld.fell = 0;
		return BT_FAILURE;
	}
	n_on = floors_under(e->map, p, on);
	if (b->bld.fell && (n_on == 0 || on[0][2] > b->bld.fell_from + 1)) {
		b->bld.fell = 0;
		return BT_SUCCESS;              /* it falls, or has */
	}
	if (n_on == 0)
		return BT_FAILURE;
	if (b->bld.fell) {
		bt_status r = edit_voxel(b, NULL, c->x, c->y, c->z, 0, FELL_SECS);

		if (r == BT_RUNNING && !bc_nav_protect_has(&e->protect, c->x, c->y, c->z))
			return r;
		if (r == BT_FAILURE) {
			/* dug at all that while, and it is still there: the server
			 * keeps it (said to everybody, as a route's refused edit).
			 * Else no way to the stand, or it is not seen from there:
			 * another */
			if (e->now >= b->bld.until && e->now - b->bld.edit_at < 1.0)
				bc_nav_protect_add(&e->protect, c->x, c->y, c->z);
			else
				no_way_noted(b, b->bld.from);
		}
		if (fell_voxel(b, on, n_on, c->z))
			return BT_RUNNING;
	}
	b->bld.fell = 0;
	z = fell_height(b, on, n_on);
	if (!z || !fell_voxel(b, on, n_on, z))
		return BT_FAILURE;
	b->bld.fell = 1;
	b->bld.fell_from = (int16_t)on[0][2];
	return BT_RUNNING;
}

/* --- build_cover -----------------------------------------------------------
 *
 * Shot at with no cover in view: cover made where it stands. A wall two
 * high in the column beside it toward the man who shot it (the trees'
 * `threat`), on the axis nearest the way to him -- enough to hide a
 * crouched body -- the middle first, then a column either side while it
 * has the blocks: one to three wide. Each block as a player puts it: the
 * first on the floor's top face, the second on top of the first, both
 * under its eye, sent when its own eye sees the face (edit_voxel). Not
 * where a zone forbids building, nor into a man beside it, nor in the room
 * a structure of its team's is climbed through (in_climb_room: a wall on a
 * stair's next step shuts the stair to everybody). SUCCESS the middle
 * stands (the sides as far as blocks and sight allow); FAILURE nobody shot
 * at it, no block in hand, building not allowed, in the air, or the middle
 * cannot be made. */

/* where no wall goes */
static int no_cover(const bc_bot *b, int x, int y, int z)
{
	return zoned(b, x, y, z, 0) || bc_body_in(b->e, b, x, y, z) || in_climb_room(b->e, bc_me(b)->team, x, y, z);
}

/* the cells of the wall, middle first: index k -> (x, y, z) */
static void cover_cell(const bc_bot *b, int k, int *x, int *y, int *z)
{
	int w = k / 2 == 0 ? 0 : k / 2 == 1 ? -1 : 1;   /* middle, one side, the other */
	int px = -b->bld.dy, py = b->bld.dx;            /* across the way to him */

	*x = b->bld.from.x + b->bld.dx + w * px;
	*y = b->bld.from.y + b->bld.dy + w * py;
	*z = b->bld.from.z - 1 - (k & 1);               /* on the floor, then on it */
}

bt_status bc_do_build_cover(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bl_vec3 th;
	int k;

	(void)a; (void)dt;
	if (!e->have_map) {
		b->bld.started = 0;
		return BT_FAILURE;
	}
	if (!b->bld.started) {
		bc_body body;
		bc_nav_node at;
		float dx, dy;

		if (me->blocks < 2 || !bc_place_of(b, "threat", &th))
			return BT_FAILURE;
		bc_body_of(me, &body);
		if (!bc_nav_node_of_body(e->map, &body, &at))
			return BT_FAILURE;
		dx = th.x - me->pos.x; dy = th.y - me->pos.y;
		b->bld.from = at;
		b->bld.dx = (int8_t)(fabsf(dx) >= fabsf(dy) ? (dx > 0.0f ? 1 : -1) : 0);
		b->bld.dy = (int8_t)(fabsf(dx) >= fabsf(dy) ? 0 : (dy > 0.0f ? 1 : -1));
		b->bld.started = 1;
		b->bld.until = e->now + 8.0;
	}
	for (k = 0; k < 6; k++) {
		int x, y, z;
		bt_status r;
		float eye[3];

		cover_cell(b, k, &x, &y, &z);
		if (!bc_map_in(x, y, z) || bc_map_solid(e->map, x, y, z))
			continue;
		/* a side it cannot make (no block left, a zone, out of its own
		 * eye's sight where it stands -- it does not move for a side --,
		 * nothing to put it against, no_cover): the wall is as wide as it
		 * gets */
		eye[0] = me->pos.x; eye[1] = me->pos.y; eye[2] = me->pos.z;
		if (k >= 2 && (me->blocks == 0 || no_cover(b, x, y, z) ||
		               !bc_nav_sees_edit_from(e->map, b->bld.from, eye, x, y, z, 1)))
			continue;
		if (k < 2 && (me->blocks == 0 || no_cover(b, x, y, z) ||
		              !bc_nav_sees_edit(e->map, b->bld.from, x, y, z, 1))) {
			b->bld.started = 0;
			return BT_FAILURE;
		}
		r = edit_voxel(b, NULL, x, y, z, 1, 8.0);
		if (r == BT_FAILURE) {
			if (k < 2) { b->bld.started = 0; return BT_FAILURE; }
			continue;
		}
		if (r == BT_RUNNING) {
			b->wish.crouch = 0;         /* up to put it on: the face under its eye */
			return BT_RUNNING;
		}
	}
	b->bld.started = 0;
	return BT_SUCCESS;
}

/* --- build_part <blueprint> -------------------------------------------------
 *
 * Builds a blueprint (blueprint.h) with the rest of its team, a PART at a
 * time: the first voxel of the list not yet solid that can be put now (a
 * solid face to go against, and no earlier part still to come under it in
 * its column: the list is in the order things rest on one another), with
 * nobody in it, nobody else's, not marked; it goes there and, within
 * reach of it, CLAIMS it (bc_claim: a part is a duty for one), builds it
 * (part_start says how) and takes the next. A part it could not make is
 * marked for everybody for 30 s (as the team's no-way memory keeps a
 * goal). RUNNING while it works; FAILURE when there is nothing for it to
 * build -- the blueprint whole, or no part free for it (all built,
 * claimed, waiting or marked) -- or no such blueprint, no block. Never
 * SUCCESS: nothing to build is no thing done. */

static const double PART_MARK = 30.0;

static void part_name(const bc_blueprint *bp, int i, char *out, size_t n)
{
	snprintf(out, n, "%s#%d", bp->name, i);
}

static int face_neighbour(const bc_map *m, int x, int y, int z)
{
	return bc_map_solid(m, x + 1, y, z) || bc_map_solid(m, x - 1, y, z) || bc_map_solid(m, x, y + 1, z) ||
	       bc_map_solid(m, x, y - 1, z) || bc_map_solid(m, x, y, z + 1) || (z > 0 && bc_map_solid(m, x, y, z - 1));
}

/* an earlier part of the list, not built yet, under this one in its
 * column: the list's order is what rests on what, and a block put over
 * one that is still to come would cover it from every eye (a riser under
 * a step already laid) */
static int waits_on_below(const bc_engine *e, const bc_blueprint *bp, int i)
{
	const bc_bp_cell *c = &bp->cells[i];
	int j;

	for (j = 0; j < i; j++) {
		const bc_bp_cell *u = &bp->cells[j];

		if (u->x == c->x && u->y == c->y && u->z > c->z && !bc_map_solid(e->map, u->x, u->y, u->z))
			return 1;
	}
	return 0;
}

/* AN EARLIER FLOOR OF THE STRUCTURE, not laid yet, within the server's
 * reach (5) of this part: the part is put from that floor, as the
 * structure is climbed, and waits for it. Its other stands are no stand
 * for it: a builder sent there before the structure reaches it builds his
 * own way up (build_test's corridor: its last walls, before its last
 * floors, were seen only from the platform's edge, and three builders
 * climbed to it by a step and a pillar in the corridor's head room). Of a
 * blueprint that says its floors; one nobody could make (bad_until) is
 * not waited for. */
static int waits_on_floor(const bc_engine *e, const bc_blueprint *bp, int i)
{
	const bc_bp_cell *c = &bp->cells[i];
	int j;

	if (!bp->floors)
		return 0;
	for (j = 0; j < i; j++) {
		const bc_bp_cell *u = &bp->cells[j];
		float dx = (float)(u->x - c->x), dy = (float)(u->y - c->y), dz = (float)u->z - 2.25f - ((float)c->z + 0.5f);

		if (u->floor && dx * dx + dy * dy + dz * dz <= 5.0f * 5.0f && e->now >= u->bad_until &&
		    !bc_map_solid(e->map, u->x, u->y, u->z))
			return 1;
	}
	return 0;
}

/* the part of bp this bot works at -- holds, or is on its way to (named
 * in its slot, not claimed yet: slot.since kept fresh, slot.at not) --,
 * or -1 */
static int held_part(const bc_bot *b, const bc_blueprint *bp)
{
	size_t l = strlen(bp->name);

	if ((b->e->now - b->slot.at > 2.0 && b->e->now - b->slot.since > 2.0) || strncmp(b->slot.name, bp->name, l) ||
	    b->slot.name[l] != '#')
		return -1;
	return atoi(b->slot.name + l + 1);
}

/* within the server's reach of it (5 of the eye to the voxel's middle:
 * bc_nav_sees_edit's): where a part is claimed. On the way it is not --
 * a builder held up on the way, or gone a long way round, keeps it from
 * nobody: whoever gets there first makes it, the others the next */
static int part_near(const bc_bot *b, const bc_bp_cell *c)
{
	const bl_player *me = bc_me(b);
	float dx = (float)c->x + 0.5f - me->pos.x, dy = (float)c->y + 0.5f - me->pos.y, dz = (float)c->z + 0.5f - me->pos.z;

	return dx * dx + dy * dy + dz * dz <= 5.0f * 5.0f;
}

static void part_let_go(bc_bot *b)
{
	b->slot.name[0] = 0;
	b->bld.started = 0;
}

/* a body's box (bc_body_overlaps, as bc_body_in has it) standing at
 * (x, y) with its eye at ez in a part still to come */
static int box_in_parts(const bc_engine *e, const bc_blueprint *bp, float x, float y, float ez)
{
	bc_body body;
	int i;

	memset(&body, 0, sizeof body);
	body.pos.x = x; body.pos.y = y; body.pos.z = ez;
	for (i = 0; i < bp->n; i++) {
		const bc_bp_cell *c = &bp->cells[i];

		if (bc_body_overlaps(&body, c->x, c->y, c->z) && !bc_map_solid(e->map, c->x, c->y, c->z))
			return 1;
	}
	return 0;
}

/* NO PART FOR IT, and standing where one goes: off it, to the nearest
 * floor round it that is in no part's way (a builder with nothing to put
 * does not stand where another would put: two waiting in one part kept
 * it from each other for good). 1 on its way, 0 not in the way (or
 * nowhere better). */
static int step_off_parts(bc_bot *b, const bc_blueprint *bp)
{
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bc_nav_node best;
	float bd = 1e30f;
	int sx, sy, mv, x0 = (int)floorf(me->pos.x), y0 = (int)floorf(me->pos.y);
	bl_vec3 p;

	if (!box_in_parts(e, bp, me->pos.x, me->pos.y, me->pos.z))
		return 0;
	memset(&best, 0, sizeof best);  /* set by the scan below before it is read */
	for (sy = y0 - 2; sy <= y0 + 2; sy++)
		for (sx = x0 - 2; sx <= x0 + 2; sx++) {
			uint64_t st = bc_map_stand_bits(bc_map_col(e->map, sx, sy));

			for (; st; st &= st - 1) {
				bc_nav_node n;
				float dx, dy, dz, d;

				n.x = (int16_t)sx; n.y = (int16_t)sy; n.z = (int16_t)bc_ctz64(st);
				if (n.z >= BC_MAP_WATER_Z || box_in_parts(e, bp, (float)sx + 0.5f, (float)sy + 0.5f, (float)n.z - 2.25f))
					continue;
				dx = (float)sx + 0.5f - me->pos.x; dy = (float)sy + 0.5f - me->pos.y;
				dz = (float)n.z - 2.25f - me->pos.z;
				d = dx * dx + dy * dy + dz * dz;
				if (d < bd) { bd = d; best = n; }
			}
		}
	if (bd > 1e29f)
		return 0;
	p.x = (float)best.x + 0.5f; p.y = (float)best.y + 0.5f; p.z = (float)best.z - 2.25f;
	mv = bc_move_to_raw(b, p, 0.0f);
	if (mv == BC_MV_ARRIVED) {
		/* on that floor, and the box still in a part (a floor is reached
		 * within 0.75 of its middle, a part beside it within 0.05): the
		 * rest of the way to its middle, as edit_voxel to its stand (two
		 * idle a quarter of a voxel into the corridor's next step kept it
		 * from each other for good: build_test, corridor) */
		float dx = p.x - me->pos.x, dy = p.y - me->pos.y, l = sqrtf(dx * dx + dy * dy);

		if (l < 1e-3f)
			return 0;
		b->wish.move = BC_MOVE_FREE;
		b->wish.mx = dx / l; b->wish.my = dy / l;      /* (a way, not a distance: bc_keys_toward) */
		return 1;
	}
	return mv == BC_MV_PLANNING || mv == BC_MV_FOLLOWING;
}

/* THE PART AS A SEGMENT: from part i, the parts of the list that carry on
 * straight from it along one axis -- not solid, free (nobody else's, not
 * left alone) -- as far as one whose far side touches something solid
 * already: the server's block line takes its end only where a block
 * could go (lib_botlink do_line: a neighbour at each end), so a segment
 * runs between two anchors -- a prop from the ground up to its step, a
 * link from a pillar to a stair. As many as the blocks in hand. One line
 * from one stand instead of a block at a time. 1 and its end, or 0 (a
 * block alone). */
static int part_run(const bc_bot *b, const bc_blueprint *bp, int i, bc_nav_node *end)
{
	static const int D[6][3] = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } };
	const bc_engine *e = b->e;
	const bc_bp_cell *c = &bp->cells[i];
	uint64_t on[6] = { 0 };             /* bit k: a free part k along that axis */
	int j, d, best = 0, most = bc_me(b)->blocks;

	for (j = 0; j < bp->n; j++) {
		const bc_bp_cell *o = &bp->cells[j];
		int dx = o->x - c->x, dy = o->y - c->y, dz = o->z - c->z, k;
		char name[BC_CLAIM_NAME];

		if (j == i || (!!dx + !!dy + !!dz) != 1 || o->rgb != c->rgb || bc_map_solid(e->map, o->x, o->y, o->z) ||
		    e->now < o->bad_until || bc_body_in(e, NULL, o->x, o->y, o->z))
			continue;           /* (a line is one colour, the start's; and goes through nobody: not its own builder either) */
		k = abs(dx + dy + dz);
		/* (one beside it with a part still to come under it would cover
		 * that part; one over it in its own column covers only the run) */
		if (k >= 64 || ((o->x != c->x || o->y != c->y) && waits_on_below(e, bp, j)))
			continue;
		part_name(bp, j, name, sizeof name);
		if (!bc_claim((bc_bot *)b, name, 1, 0))
			continue;
		d = dx ? (dx > 0 ? 0 : 1) : dy ? (dy > 0 ? 2 : 3) : (dz > 0 ? 4 : 5);
		on[d] |= (uint64_t)1 << k;
	}
	for (d = 0; d < 6; d++) {
		int k;

		for (k = 1; k < 64 && k < most && (on[d] >> k & 1u); k++) {
			int x = c->x + D[d][0] * k, y = c->y + D[d][1] * k, z = c->z + D[d][2] * k, f, anchored = 0;

			for (f = 0; f < 6; f++)
				anchored |= bc_map_solid(e->map, x + D[f][0], y + D[f][1], z + D[f][2]);
			if (anchored && k > best) {
				best = k;
				end->x = (int16_t)x; end->y = (int16_t)y; end->z = (int16_t)z;
			}
		}
	}
	return best > 0;
}

/* Can the part be made as a floor stood on with one block: air for a body
 * over it, and a floor beside it level with it or one lower, from where
 * the route lays it and steps on? (With none, the route would pillar up
 * to it through what is under it -- other parts, out of their order and
 * in this one's colour.) */
static int laid_from_beside(const bc_map *m, const bc_bp_cell *c)
{
	static const int D[4][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } };
	int k;

	if (bc_map_solid(m, c->x, c->y, c->z - 1) || bc_map_solid(m, c->x, c->y, c->z - 2))
		return 0;
	for (k = 0; k < 4; k++) {
		uint64_t st = bc_map_stand_mask(m, c->x + D[k][0], c->y + D[k][1]);

		if ((st >> c->z & 1u) || (c->z + 1 < 64 && (st >> (c->z + 1) & 1u)))
			return 1;
	}
	return 0;
}

/* Start part i. The FIRST part left that is stood on (stood_on) -- the
 * structure's edge, the climb's next floor or riser, that nothing before
 * it will make a floor for -- when it can be a floor laid
 * with one block from a floor beside it (laid_from_beside) is made as
 * build_at makes one: stood on, the route building it as it climbs, the
 * quickest way up a stair. A part no body stands on (a corridor's wall)
 * is no edge, even first in the list: the climb goes on past it, and it
 * is put from the floors behind (build_test, corridor climb: with the
 * edge the list's first part, a step's walls before the next step, the
 * next riser waited on its walls and was laid from a stand that saw its
 * face, 28 of 114 looks; the steps on the platform at 134 s with two
 * builders, at 101 s by the climb). Any other part
 * is put from a floor that sees a face for it (edit_stand); the first too
 * when it cannot be a floor, or the way onto it was not found last time.
 * A later part no floor sees waits for the parts before it (not looked at
 * again till the map changes); the first that cannot be made either way
 * is marked. 1 started (b->bld), 0 not. */
static int part_start(bc_bot *b, bc_blueprint *bp, int i, int first)
{
	bc_engine *e = b->e;
	bc_bp_cell *c = &bp->cells[i];

	b->bld.until = e->now + EDIT_SECS;
	if (first && !c->climb_failed && laid_from_beside(e->map, c)) {
		b->bld.started = 2;
		return 1;
	}
	if (c->unseen == e->map->rev + 1u && !first)
		return 0;
	if (edit_stand(b, bp, c->x, c->y, c->z, 1)) {
		c->unseen = 0;
		b->bld.started = 1;
		return 1;
	}
	c->unseen = e->map->rev + 1u;
	if (first) {
		c->climb_failed = 0;
		bc_engine_log(e, 1, "bot #%d: %s part %d %d %d: no floor sees it, none to stand on: left %.0f s",
		              b->pid, bp->name, c->x, c->y, c->z, PART_MARK);
		c->bad_until = e->now + PART_MARK;
	}
	return 0;
}

static bt_status build_part_tick(bc_bot *b, const bt_args *a, float dt);

bt_status bc_do_build_part(void *bot, const bt_args *a, float dt)
{
	return hold_block(bot, build_part_tick(bot, a, dt));
}

static bt_status build_part_tick(bc_bot *b, const bt_args *a, float dt)
{
	bc_engine *e = b->e;
	bc_blueprint *bp;
	char name[BC_CLAIM_NAME];
	int i, cur, first = -1, left = 0, can = 0;

	(void)dt;
	if (a->count < 1 || !(bp = bc_blueprint_for(b, a->text[0])) || !e->have_map ||
	    bc_me(b)->blocks == 0)
		return BT_FAILURE;
	cur = held_part(b, bp);
	if (cur >= bp->n || (cur >= 0 && (bc_map_solid(e->map, bp->cells[cur].x, bp->cells[cur].y, bp->cells[cur].z) ||
	                                  e->now < bp->cells[cur].bad_until || !b->bld.started))) {
		part_let_go(b);
		cur = -1;
	}
	if (cur < 0) {
		b->bld.started = 0;
		for (i = 0; i < bp->n; i++) {
			const bc_bp_cell *c = &bp->cells[i];

			if (bc_map_solid(e->map, c->x, c->y, c->z))
				continue;
			left++;
			can += face_neighbour(e->map, c->x, c->y, c->z);
			if (cur >= 0 || e->now < c->bad_until)
				continue;
			if (first < 0 && stood_on(bp, c->x, c->y, c->z))
				first = i;
			if (e->now < c->noway_until && (c->noway[b->pid >> 6] >> (b->pid & 63) & 1u))
				continue;
			if (!face_neighbour(e->map, c->x, c->y, c->z) || zoned(b, c->x, c->y, c->z, 0) ||
			    bc_body_in(e, b, c->x, c->y, c->z) || waits_on_below(e, bp, i) || waits_on_floor(e, bp, i))
				continue;
			part_name(bp, i, name, sizeof name);
			if (bc_claim(b, name, 1, 0) && part_start(b, bp, i, i == first))
				cur = i;
		}
		if (cur < 0 && !can && !strncmp(bp->name, "order", 5)) {
			char err[64];

			/* a leader's order, built whole -- or all that is left of it
			 * would float (what held it was no part of it: in a zone,
			 * dug): forgotten, his next is a new one */
			bc_engine_log(e, 1, "%s: %s", bp->name, left ? "the rest would float: left" : "built whole");
			bc_blueprint_set(e->blueprints, bp->name, "", err, sizeof err);
			return BT_FAILURE;      /* nothing left to build (see below) */
		}
		if (cur < 0)
			/* NOTHING TO BUILD is no thing done: FAILURE, whole or not --
			 * a tree's next choice is asked at once (live, babel,
			 * 2026-12-01: `select / build_part stair / ... widen / brace /
			 * guard` answered SUCCESS at once with the stair whole, and the
			 * pick over it did nothing that tick, every tick: a bot
			 * standing idle, its widen, links and post never reached) */
			return left && step_off_parts(b, bp) ? BT_RUNNING : BT_FAILURE;
	}
	part_name(bp, cur, name, sizeof name);
	{
		const bc_bp_cell *c = &bp->cells[cur];
		int claimed = !strcmp(b->slot.name, name) && e->now - b->slot.at <= 2.0;
		bt_status r;

		/* claimed there (and kept); on the way, only named -- and let go
		 * as soon as somebody there has claimed it */
		if (!bc_claim(b, name, 1, claimed || part_near(b, c))) {
			part_let_go(b);
			return BT_RUNNING;
		}
		if (!claimed && !part_near(b, c)) {
			/* named, not claimed: the claim of the part it held before
			 * (laid a moment ago, its slot.at fresh) is no claim of this
			 * one (babel, corridor: men on the ground who had just put a
			 * wall held the climb's next step from below, outside its
			 * walls, 1934 of 2918 s it was held, while the man on the top
			 * step had nothing to take; build_test, corridor edge far) */
			snprintf(b->slot.name, sizeof b->slot.name, "%s", name);
			b->slot.since = e->now;
			b->slot.at = e->now - 1e9;
		}

		/* somebody else standing in it: another part meanwhile, this one
		 * not marked */
		if (bc_body_in(e, b, c->x, c->y, c->z)) {
			part_let_go(b);
			return BT_RUNNING;
		}
		/* in the part's own colour (a prefab's), asked once */
		if ((c->rgb & BC_BP_RGB) && b->rgb != c->rgb) {
			uint32_t col = c->rgb & 0xFFFFFFu;

			if (e->host.action)
				e->host.action(e->host.ctx, BL_AC_COLOR, b->pid, &col, sizeof col);
			b->rgb = c->rgb;
		}
		if (b->bld.started == 1) {
			b->bld.line = (uint8_t)part_run(b, bp, cur, &b->bld.line_to);
			r = edit_voxel(b, bp, c->x, c->y, c->z, 1, EDIT_SECS);
			b->bld.line = 0;
		} else {
			bl_vec3 eye;
			int st;

			eye.x = (float)c->x + 0.5f; eye.y = (float)c->y + 0.5f; eye.z = (float)c->z - 2.25f;
			st = bc_move_onto(b, eye);
			bc_fire_at_will(b);
			r = st == BC_MV_ARRIVED || bc_map_solid(e->map, c->x, c->y, c->z) ? BT_SUCCESS
			  : st == BC_MV_FAILED ? BT_FAILURE : BT_RUNNING;
		}
		if (r == BT_FAILURE && b->bld.started == 2) {
			bp->cells[cur].climb_failed = 1;        /* no way onto it: put from beside it, next */
		} else if (r == BT_FAILURE && e->now < b->bld.until) {
			/* no way to that stand: another that sees the part, the next
			 * nearest (a raised walkway's own floor, not the ground's
			 * under it), kept at; none left: no way to any of its stands
			 * FROM HERE -- left by this one, for the others to try (the
			 * structure's first part marked for everybody held the whole
			 * of it up 30 s) */
			bc_bp_cell *m = &bp->cells[cur];

			no_way_noted(b, b->bld.from);
			if (edit_stand(b, bp, c->x, c->y, c->z, 1)) {
				b->bld.until = e->now + EDIT_SECS;
				return BT_RUNNING;
			}
			if (e->now >= m->noway_until)
				memset(m->noway, 0, sizeof m->noway);
			m->noway[b->pid >> 6] |= (uint64_t)1 << (b->pid & 63);
			m->noway_until = e->now + PART_MARK;
			bc_engine_log(e, 1, "bot #%d: %s part %d %d %d: no way to where it is put from: left by it %.0f s",
			              b->pid, bp->name, c->x, c->y, c->z, PART_MARK);
		} else if (r == BT_FAILURE) {
			bc_engine_log(e, 1, "bot #%d: %s part %d %d %d: not put in %.0f s at its stand: left %.0f s", b->pid,
			              bp->name, c->x, c->y, c->z, EDIT_SECS, PART_MARK);
			bp->cells[cur].bad_until = e->now + PART_MARK;
			bp->cells[cur].climb_failed = 0;
		}
		if (r != BT_RUNNING)
			part_let_go(b);         /* the next, at the next tick */
		return BT_RUNNING;
	}
}

/* --- brace <blueprint> -------------------------------------------------------
 *
 * LINKS (the owner: "tie a stair to the ground, to a pillar, or to another
 * stair ... so a single cut cannot drop it"). Of the blueprint's voxels
 * built, the one whose cut would drop the most (bc_cull_would_drop: the
 * server's own flood); the mass that would drop (link_mass); in it, the
 * voxel halfway along its longest stretch from the cut -- held there, the
 * worst cut left drops half; from beside that voxel, face to face, the
 * shortest line of air to something solid that does not fall with it:
 * down, a column to the ground or a pillar; or level, across to the side
 * of another stair, a pillar, a wall. None of its blocks a part of the
 * team's structures, in the room one of them is climbed through
 * (in_climb_room: a column stood on a step, a line across over one --
 * live3, links a block high on a stair's lower steps, braced while it went
 * up: nobody climbed it to build on), or where it may not build: a LINK, one block line between two anchors.
 * Posted
 * as the blueprint "<name>.link" (its team's if the structure is) and
 * built as any (build_part: the line from the bottom, from a stand that
 * sees where it starts). Worth it while that cut drops more than the
 * link costs in blocks. RUNNING while one is built; FAILURE no such
 * blueprint, nothing worth a link, no line for one. */

enum { LINK_MASS_MAX = 4096 };      /* a structure's mass looked at: more is "held" */

/* the voxels that would fall if (cx, cy, cz) were dug -- the masses
 * round it, each flooded through faces on its own, that do not reach the
 * ground (one that does, or that is more than `limit`, is held) -- in
 * flood order from the cut (depth[k]: steps from it). How many. `limit`
 * is what the cull said the cut drops, all its masses together: a mass
 * flooded past it is one that holds, and is let go there (2026-12-02: a
 * stair standing on a hill flooded 4096 voxels of the hill, each looked
 * for among all before it, to learn it held: 30 to 100 ms, one think). */
static int link_mass(const bc_map *m, int cx, int cy, int cz, int limit, bc_nav_node *out, uint16_t *depth)
{
	static const int F[6][3] = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } };
	int n = 0, s, f, k;

	for (s = 0; s < 6; s++) {
		int sx = cx + F[s][0], sy = cy + F[s][1], sz = cz + F[s][2], n0 = n, head = n, held = 0, seen = 0;

		if (!bc_map_in(sx, sy, sz) || !bc_map_solid(m, sx, sy, sz))
			continue;
		for (k = 0; k < n && !seen; k++)
			seen = out[k].x == sx && out[k].y == sy && out[k].z == sz;
		if (seen)
			continue;               /* in a mass already found */
		out[n].x = (int16_t)sx; out[n].y = (int16_t)sy; out[n].z = (int16_t)sz;
		depth[n++] = 1;
		while (head < n && !held) {
			bc_nav_node v = out[head];

			if (v.z >= BC_MAP_GROUND_Z) {
				held = 1;           /* it reaches the ground */
				break;
			}
			for (f = 0; f < 6 && !held; f++) {
				int x = v.x + F[f][0], y = v.y + F[f][1], z = v.z + F[f][2];

				if ((x == cx && y == cy && z == cz) || !bc_map_in(x, y, z) || !bc_map_solid(m, x, y, z))
					continue;
				for (k = n0, seen = 0; k < n && !seen; k++)
					seen = out[k].x == x && out[k].y == y && out[k].z == z;
				if (seen)
					continue;
				if (n - n0 >= limit || n == LINK_MASS_MAX) {
					held = 1;       /* more than falls: it holds */
					break;
				}
				out[n].x = (int16_t)x; out[n].y = (int16_t)y; out[n].z = (int16_t)z;
				depth[n++] = (uint16_t)(depth[head] + 1);
			}
			head++;
		}
		if (held)
			n = n0;
	}
	return n;
}

static int in_mass(const bc_nav_node *mass, int n, int x, int y, int z)
{
	int k;

	for (k = 0; k < n; k++)
		if (mass[k].x == x && mass[k].y == y && mass[k].z == z)
			return 1;
	return 0;
}

/* the line of a link, len blocks from (x, y, z) one step (dx, dy, dz) at a
 * time: none a part of the team's structures, in the room one of them is
 * climbed through, or where it may not build */
static int link_free(bc_bot *b, int team, int x, int y, int z, int dx, int dy, int dz, int len)
{
	const bc_nav_protect *parts = bc_parts_for(b->e, team);
	int k;

	for (k = 0; k < len; k++, x += dx, y += dy, z += dz)
		if ((parts && bc_nav_protect_has(parts, x, y, z)) || in_climb_room(b->e, team, x, y, z) || zoned(b, x, y, z, 0))
			return 0;
	return 1;
}

static void link_cell(bc_bp_cell *c, int x, int y, int z)
{
	memset(c, 0, sizeof *c);
	c->x = (int16_t)x; c->y = (int16_t)y; c->z = (int16_t)z;
}

bt_status bc_do_brace(void *bot, const bt_args *a, float dt)
{
	static const int S[4][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } };
	bc_bot *b = bot;
	bc_engine *e = b->e;
	bc_blueprint *src, *link;
	char lname[BC_BLUEPRINT_NAME], full[BC_BLUEPRINT_NAME + 4], err[96];
	bc_nav_node *mass, cut, w;
	uint16_t *depth;
	bc_bp_cell cells[64];
	int i, k, worst = 0, n, deepest = 0, best_len = 64, team = bc_me(b)->team, ncells = 0;
	bt_args sub;

	(void)dt;
	memset(&cut, 0, sizeof cut);
	if (a->count < 1 || !(src = bc_blueprint_for(b, a->text[0])) || !e->have_map)
		return BT_FAILURE;
	if (snprintf(lname, sizeof lname, "%s.link", a->text[0]) >= (int)sizeof lname)
		return BT_FAILURE;
	/* the link being built: on with it */
	if ((link = bc_blueprint_for(b, lname)) != NULL) {
		for (i = 0; i < link->n && bc_map_solid(e->map, link->cells[i].x, link->cells[i].y, link->cells[i].z); i++) ;
		if (i < link->n) {
			sub = *a;
			sub.text[0] = lname;
			return bc_do_build_part(bot, &sub, dt);
		}
	}
	/* the worst cut */
	for (i = 0; i < src->n; i++) {
		const bc_bp_cell *c = &src->cells[i];

		if (!bc_map_solid(e->map, c->x, c->y, c->z))
			continue;
		n = bc_cull_would_drop(e->map, e->cull, c->x, c->y, c->z, -1, -1, -1);
		if (n > worst) {
			worst = n;
			cut.x = c->x; cut.y = c->y; cut.z = c->z;
		}
	}
	if (worst <= 1)
		return BT_FAILURE;
	/* (a decision now and then, not a tick's work: allocated for it) */
	mass = malloc(LINK_MASS_MAX * sizeof *mass);
	depth = malloc(LINK_MASS_MAX * sizeof *depth);
	if (!mass || !depth) {
		free(mass);
		free(depth);
		return BT_FAILURE;
	}
	n = link_mass(e->map, cut.x, cut.y, cut.z, worst, mass, depth);
	for (k = 0; k < n; k++)
		if (depth[k] > deepest) deepest = depth[k];
	/* halfway along the longest stretch: of the voxels at that depth, the
	 * one with the shortest line beside it */
	for (k = 0; k < n; k++) {
		int sd;

		if (depth[k] != (deepest + 1) / 2)
			continue;
		w = mass[k];
		for (sd = 0; sd < 4; sd++) {
			int px = w.x + S[sd][0], py = w.y + S[sd][1], g, z, len;

			if (!bc_map_in(px, py, w.z) || bc_map_solid(e->map, px, py, w.z))
				continue;
			/* down: to the floor under it, held (no part of what would
			 * fall), the column from the bottom -- what rests on what */
			g = bc_map_floor_at_or_below(e->map, px, py, w.z + 1);
			if (g < 64 && g - w.z < best_len && g - w.z <= bc_me(b)->blocks && !in_mass(mass, n, px, py, g) &&
			    link_free(b, team, px, py, w.z, 0, 0, 1, g - w.z)) {
				best_len = g - w.z;
				for (ncells = 0, z = g - 1; z >= w.z; z--)
					link_cell(&cells[ncells++], px, py, z);
			}
			/* level: across to the first solid on that side, held, from
			 * the face of w out */
			for (len = 1; len < best_len && len <= bc_me(b)->blocks; len++) {
				int ax = w.x + S[sd][0] * (len + 1), ay = w.y + S[sd][1] * (len + 1);

				if (!bc_map_in(ax, ay, w.z))
					break;
				if (!bc_map_solid(e->map, ax, ay, w.z))
					continue;
				if (!in_mass(mass, n, ax, ay, w.z) && link_free(b, team, px, py, w.z, S[sd][0], S[sd][1], 0, len)) {
					best_len = len;
					for (ncells = 0, z = 0; z < len; z++)
						link_cell(&cells[ncells++], px + S[sd][0] * z, py + S[sd][1] * z, w.z);
				}
				break;
			}
		}
	}
	free(mass);
	free(depth);
	if (!ncells || worst <= ncells)
		return BT_FAILURE;          /* no line for one, or not worth its blocks */
	if (strchr(src->name, '@') && (team == 1 || team == 2))
		snprintf(full, sizeof full, "%s@%d", lname, team);
	else
		snprintf(full, sizeof full, "%s", lname);
	if (!bc_blueprint_put(e->blueprints, full, cells, ncells, err, sizeof err)) {
		bc_engine_log(e, 1, "bot #%d: brace %s: %s", b->pid, src->name, err);
		return BT_FAILURE;
	}
	bc_engine_log(e, 0, "bot #%d: brace %s: a cut at %d %d %d drops %d: a link of %d up to %d %d %d", b->pid, src->name,
	              cut.x, cut.y, cut.z, worst, ncells, cells[ncells - 1].x, cells[ncells - 1].y, cells[ncells - 1].z);
	return hold_block(b, BT_RUNNING);
}

/* --- orders: a leader's prefab ---------------------------------------------
 *
 * A LEADER (skill_squad.c: every person, and the bots drawn) may order a
 * structure (a prefab, blueprint.h) built: its voxels set on the map at a
 * point, front turned toward him -- the bunker's door, the mirador's
 * first step on his side, its back to where he looks --, as the
 * blueprint "order<pid>", which his squad builds (`build_part leader`).
 * A new order of his replaces the last; built whole, it is forgotten. */

static void order_name(int leader, char *out, size_t n)
{
	snprintf(out, n, "order%d", leader);
}

/* A STAIR TO HERE (babel's "Build stairs here", a leader's ping on the
 * spot to reach: a platform's edge or underside, a pillar's top, a wall):
 * a stair FROM HIM TO IT, which his squad builds.
 *   - Its top step is CONNECTED to the spot -- the solid voxel the ping
 *     met --, face to face: beside it, at its level, the face he saw first
 *     (then the others, the nearest him first), where there is room to
 *     stand on it; where there is none (the spot inside a mass: a
 *     platform's underside, a hill's top), beside the edge of the floor
 *     over it, at that floor's level, the place nearest the spot. Built
 *     whole, the stair is joined to what he pinged: that is its end.
 *   - Only where nothing may be built at that level beside it (a zone:
 *     babel's platform, nobody builds on its layer or round it) is it a
 *     stair to REACH the floor: its top step a voxel under the floor's
 *     level beside its edge, the step up onto it. Built whole, a body
 *     walks from it onto the floor.
 *   - From the top step it comes down to him, one column and one voxel a
 *     step (each step meets the next face to face and is walked up): to a
 *     foot on the floor he stands on, the nearest him -- straight toward
 *     him where it can, turning where the floor he stands on or what is
 *     in the way asks for it (a narrow walkway: along it, or round over
 *     itself), never through where he stands (a step is never put
 *     through a body). With no way to his floor, to the floor nearest
 *     its level (stair_from).
 *   - Each step and the voxel under it (its riser), as babel's straight
 *     stair is laid (lib_stairs): the next step down meets the riser face
 *     to face. Bottom first: what rests on what. */
enum { STAIR_STEPS_MAX = 63 };      /* the map's height: a stair from its top to its bottom */
enum { STAIR_REACH = 48 };          /* how far over the floor a top step is looked for */

static int air_at(const bc_map *m, int x, int y, int z)
{
	return z < 0 || !bc_map_solid(m, x, y, z);
}

/* a floor: solid, with room over it to stand */
static int floor_at(const bc_map *m, int x, int y, int z)
{
	return bc_map_in(x, y, z) && bc_map_solid(m, x, y, z) && air_at(m, x, y, z - 1) && air_at(m, x, y, z - 2) &&
	       air_at(m, x, y, z - 3);
}

typedef struct { int16_t x, y, z; int32_t d; } stair_top;

static int top_order(const void *a, const void *b)
{
	const stair_top *p = a, *q = b;

	return (p->d > q->d) - (p->d < q->d);
}

/* THE WAY DOWN from a top step to where he stands: a search over the
 * stairs that can be laid from it, each step one column (side by side)
 * and one voxel down from the last, with room over it to stand and walk
 * (three of air), where his team may build, never in his way (the columns
 * round him, down at his height), and never under one of its own higher
 * steps closer than a body needs (a stair may turn, and come round over
 * itself, as a spiral does). Its FOOT is a step a body walks onto from a
 * floor beside it, level or one lower. The best foot is on the floor he
 * stands on, the nearest him -- a turn counting as eight columns further:
 * straight runs are the easiest built and walked --; with none there, the
 * one at the level nearest his. Breadth first from the top, a step a level: the way to
 * each step is the first found, its own direction kept first, then those
 * toward him -- straight runs, toward him, turning where it must. */
/* (the nearest eight tops are tried; STAIR_SPENT steps looked at in all,
 * over all of them: an order is taken within a round -- a few ms --, not
 * eight full searches of a wide floor: 15 ms on the demo's map, 7 now) */
enum { STAIR_R = 40, STAIR_W = 2 * STAIR_R + 1, STAIR_NODES = 1 << 17, STAIR_TOPS = 8, STAIR_SPENT = 1 << 16 };
enum { STAIR_TURN = 8 };            /* a turn is worth a foot eight columns further from him */

typedef struct { int16_t x, y; int8_t k, dir, turns, pad_; int32_t parent; } stair_node;

/* step k of the way ending at node i (going back up its parents) is not
 * in column (x, y) within four voxels over z: a body there would knock its
 * head on it */
static int stair_clear(const stair_node *nd, int i, int sz, int x, int y, int z)
{
	for (; i >= 0; i = nd[i].parent)
		if (nd[i].x == x && nd[i].y == y && z - (sz + nd[i].k) <= 4)
			return 0;
	return 1;
}

/* how good a foot step (x, y, z) is: lower is better, -1 none */
static int stair_foot(const bc_map *m, int x, int y, int z, float ax, float ay, int az)
{
	static const int S[4][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } };
	int s, best = -1;

	for (s = 0; s < 4; s++) {
		int nx = x + S[s][0], ny = y + S[s][1], lv;

		for (lv = z; lv <= z + 1; lv++)
			if (floor_at(m, nx, ny, lv)) {
				float dx = (float)nx + 0.5f - ax, dy = (float)ny + 0.5f - ay;
				int sc = (lv == az ? 0 : 4096 + 64 * abs(lv - az)) + (int)fminf(sqrtf(dx * dx + dy * dy), 63.0f);

				if (best < 0 || sc < best) best = sc;
			}
	}
	return best;
}

/* the best stair down from one of the n top steps, in their order (a
 * later top only if an earlier gives no foot on his floor), toward him at
 * (ax, ay) on the floor az: its cells, bottom first, into out; how many
 * (0: none) */
static int stair_from(const bc_engine *e, int team, const stair_top *tops, int n, float ax, float ay, int az,
                      bc_bp_cell *out, bc_bp_cell *run, int max)
{
	static const int S[4][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } };
	const bc_map *m = e->map;
	stair_node *nd = malloc((size_t)STAIR_NODES * sizeof *nd);
	uint8_t *seen = malloc((size_t)STAIR_W * STAIR_W * STAIR_STEPS_MAX);
	int t, got = 0, best = -1, hx = (int)floorf(ax), hy = (int)floorf(ay), spent = 0;

	if (!nd || !seen)
		goto done;
	for (t = 0; t < n && t < STAIR_TOPS && spent < STAIR_SPENT && !(got > 0 && best < 4096); t++) {
		int sx = tops[t].x, sy = tops[t].y, sz = tops[t].z, head = 0, nn = 1, foot = -1, fsc = -1;

		memset(seen, 0, (size_t)STAIR_W * STAIR_W * STAIR_STEPS_MAX);
		nd[0].x = (int16_t)sx; nd[0].y = (int16_t)sy; nd[0].k = 0; nd[0].dir = -1; nd[0].turns = 0; nd[0].parent = -1;
		seen[STAIR_R * STAIR_W + STAIR_R] = 1;
		while (head < nn) {
			int i = head++, x = nd[i].x, y = nd[i].y, z = sz + nd[i].k, sc, o, order[4], no = 0;

			/* a foot here? */
			sc = stair_foot(m, x, y, z, ax, ay, az);
			if (sc >= 0) {
				sc += STAIR_TURN * nd[i].turns;
				if (fsc < 0 || sc < fsc) {
					fsc = sc;
					foot = i;
				}
			}
			/* on down: its riser, then a step beside it a voxel lower */
			if (nd[i].k + 1 >= STAIR_STEPS_MAX || 2 * (nd[i].k + 2) > max || z + 1 >= BC_MAP_GROUND_Z ||
			    bc_map_solid(m, x, y, z + 1) || zoned_for(e, team, x, y, z + 1, 0) ||
			    (abs(x - hx) <= 1 && abs(y - hy) <= 1 && z + 1 >= az - 4))
				continue;
			if (nd[i].dir >= 0) order[no++] = nd[i].dir;
			for (o = 0; o < 4; o++) {
				int j;

				if (o == nd[i].dir) continue;
				/* toward him first */
				for (j = no; j > (nd[i].dir >= 0) &&
				     (float)S[o][0] * (ax - (float)x) + (float)S[o][1] * (ay - (float)y) >
				     (float)S[order[j - 1]][0] * (ax - (float)x) + (float)S[order[j - 1]][1] * (ay - (float)y); j--)
					order[j] = order[j - 1];
				order[j] = o;
				no++;
			}
			for (o = 0; o < no && nn < STAIR_NODES && spent + nn < STAIR_SPENT; o++) {
				int d = order[o], nx = x + S[d][0], ny = y + S[d][1], nz = z + 1, k = nd[i].k + 1;
				int wx = nx - sx + STAIR_R, wy = ny - sy + STAIR_R;
				uint8_t *v;

				if (wx < 0 || wy < 0 || wx >= STAIR_W || wy >= STAIR_W)
					continue;
				v = &seen[((size_t)k * STAIR_W + (size_t)wy) * STAIR_W + (size_t)wx];
				if (*v || !bc_map_in(nx, ny, nz) || !air_at(m, nx, ny, nz) || !air_at(m, nx, ny, nz - 1) ||
				    !air_at(m, nx, ny, nz - 2) || !air_at(m, nx, ny, nz - 3) || zoned_for(e, team, nx, ny, nz, 0) ||
				    (abs(nx - hx) <= 1 && abs(ny - hy) <= 1 && nz >= az - 4) || !stair_clear(nd, i, sz, nx, ny, nz))
					continue;
				*v = 1;
				nd[nn].x = (int16_t)nx; nd[nn].y = (int16_t)ny; nd[nn].k = (int8_t)k; nd[nn].dir = (int8_t)d;
				nd[nn].turns = (int8_t)(nd[i].turns + (nd[i].dir >= 0 && nd[i].dir != d));
				nd[nn].parent = i;
				nn++;
			}
		}
		spent += nn;
		if (foot >= 0 && (best < 0 || fsc < best)) {
			int i, c = 0;

			best = fsc;
			/* top first: each step, then its riser -- but the foot's only
			 * where nothing is under it */
			for (i = foot; i >= 0; i = nd[i].parent)
				c += 1 + (i != foot || !bc_map_solid(m, nd[i].x, nd[i].y, sz + nd[i].k + 1));
			got = c;
			for (i = foot; i >= 0; i = nd[i].parent) {
				int z = sz + nd[i].k;

				if (i != foot || !bc_map_solid(m, nd[i].x, nd[i].y, z + 1)) {
					memset(&run[--c], 0, sizeof run[c]);
					run[c].x = nd[i].x; run[c].y = nd[i].y; run[c].z = (int16_t)(z + 1);
				}
				memset(&run[--c], 0, sizeof run[c]);
				run[c].x = nd[i].x; run[c].y = nd[i].y; run[c].z = (int16_t)z;
			}
		}
	}
	/* bottom first: the last laid out is the lowest; a step's riser before it */
	for (t = 0; t < got; t++)
		out[t] = run[got - 1 - t];
done:
	free(nd);
	free(seen);
	return got;
}

/* a top step at (x, y, z): air, with room over it to stand, where his
 * team may build */
static int top_room(const bc_engine *e, int team, int x, int y, int z)
{
	const bc_map *m = e->map;

	return bc_map_in(x, y, z) && z < BC_MAP_GROUND_Z && air_at(m, x, y, z) && air_at(m, x, y, z - 1) &&
	       air_at(m, x, y, z - 2) && air_at(m, x, y, z - 3) && !zoned_for(e, team, x, y, z, 0);
}

static void top_add(stair_top *t, int *n, int x, int y, int z, int d, float ax, float ay)
{
	float dx = (float)x + 0.5f - ax, dy = (float)y + 0.5f - ay;

	t[*n].x = (int16_t)x; t[*n].y = (int16_t)y; t[*n].z = (int16_t)z;
	t[*n].d = d * 1024 + (int)fminf(sqrtf(dx * dx + dy * dy), 1023.0f);
	(*n)++;
}

/* The stair from him -- at (ax, ay), on the floor az -- to the spot (hx,
 * hy, hz), whose side (fx, fy) (a unit step from it) is the one toward
 * him: its cells, bottom first, into out; how many (0: none can be laid).
 * Its top step, the first of these a way down to him is found from
 * (stair_from):
 *   1. CONNECTED TO THE SPOT: beside it, at its level -- the face he saw
 *      first, then the others, the nearest him first;
 *   2. CONNECTED TO THE FLOOR OVER IT (the spot is inside a mass: a
 *      platform's underside, a hill's top): beside that floor's edge, at
 *      its level -- the place on the floor nearest the spot first; as
 *      near, the one nearest him;
 *   3. only where neither may be built (a zone round the floor's level:
 *      babel's platform), TO REACH IT: a voxel under the floor's level
 *      beside its edge, the step up onto it.
 * *joined: the voxel the top step meets face to face (1, 2), or the
 * floor's edge it is a step under (3); *reach: 1 for 3. */
static int stair_to(const bc_engine *e, int team, int hx, int hy, int hz, int fx, int fy, float ax, float ay, int az,
                    bc_bp_cell *out, int max, int *reach, bc_nav_node *joined)
{
	static const int S[4][2] = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } };
	enum { W = 2 * STAIR_REACH + 1 };
	const bc_map *m = e->map;
	uint8_t *seen = calloc((size_t)W * W, 1);
	stair_top *q = malloc((size_t)W * W * sizeof *q);
	stair_top *tops = malloc((size_t)W * W * 4 * sizeof *tops), *rtops = malloc((size_t)W * W * 4 * sizeof *rtops);
	bc_bp_cell *run = malloc((size_t)max * sizeof *run);
	int head = 0, nq = 0, ntops = 0, nr = 0, n = 0, s, tz = hz;

	*reach = 0;
	joined->x = (int16_t)hx; joined->y = (int16_t)hy; joined->z = (int16_t)hz;
	if (!seen || !q || !tops || !rtops || !run)
		goto done;
	/* 1. beside the spot */
	for (s = 0; s < 4; s++)
		if (top_room(e, team, hx + S[s][0], hy + S[s][1], hz))
			top_add(tops, &ntops, hx + S[s][0], hy + S[s][1], hz, S[s][0] == fx && S[s][1] == fy ? 0 : 1, ax, ay);
	qsort(tops, (size_t)ntops, sizeof *tops, top_order);
	if ((n = stair_from(e, team, tops, ntops, ax, ay, az, out, run, max)) > 0)
		goto done;
	/* the floor over the spot, walked over from it (side by side, the
	 * same level); beside each of its places, open air: a top step there
	 * (2), else one a voxel under it (3) -- each with the floor voxel it
	 * meets, kept in its d's place below as the BFS's own order */
	ntops = 0;
	while (tz > 0 && bc_map_solid(m, hx, hy, tz - 1))
		tz--;
	q[nq].x = (int16_t)hx; q[nq].y = (int16_t)hy; q[nq].z = (int16_t)tz; q[nq].d = 0; nq++;
	seen[STAIR_REACH * W + STAIR_REACH] = 1;
	while (head < nq) {
		stair_top f = q[head++];

		for (s = 0; s < 4; s++) {
			int nx = f.x + S[s][0], ny = f.y + S[s][1], wx = nx - hx + STAIR_REACH, wy = ny - hy + STAIR_REACH;

			if (wx < 0 || wy < 0 || wx >= W || wy >= W || !bc_map_in(nx, ny, tz))
				continue;
			if (floor_at(m, nx, ny, tz)) {
				if (!seen[wy * W + wx]) {
					seen[wy * W + wx] = 1;
					q[nq].x = (int16_t)nx; q[nq].y = (int16_t)ny; q[nq].z = (int16_t)tz; q[nq].d = f.d + 1;
					nq++;
				}
			} else if (top_room(e, team, nx, ny, tz)) {
				top_add(tops, &ntops, nx, ny, tz, f.d, ax, ay);
			} else if (air_at(m, nx, ny, tz) && top_room(e, team, nx, ny, tz + 1)) {
				top_add(rtops, &nr, nx, ny, tz + 1, f.d, ax, ay);
			}
		}
	}
	qsort(tops, (size_t)ntops, sizeof *tops, top_order);
	qsort(rtops, (size_t)nr, sizeof *rtops, top_order);
	if ((n = stair_from(e, team, tops, ntops, ax, ay, az, out, run, max)) <= 0) {
		n = stair_from(e, team, rtops, nr, ax, ay, az, out, run, max);
		*reach = n > 0;
	}
	if (n > 0) {
		/* the floor voxel the top step (the last cell) is beside */
		const bc_bp_cell *t = &out[n - 1];

		for (s = 0; s < 4; s++)
			if (floor_at(m, t->x + S[s][0], t->y + S[s][1], tz) || bc_map_solid(m, t->x + S[s][0], t->y + S[s][1], tz)) {
				joined->x = (int16_t)(t->x + S[s][0]); joined->y = (int16_t)(t->y + S[s][1]); joined->z = (int16_t)tz;
				break;
			}
	}
done:
	free(seen);
	free(q);
	free(tops);
	free(rtops);
	free(run);
	return n;
}

/* the way from the leader to the spot, flat (the side he is on is the
 * other end of it); where he stands on it, the way he looks */
static bl_vec3 toward(bl_vec3 from, bl_vec3 to, bl_vec3 ori)
{
	bl_vec3 d = to;

	d.x -= from.x; d.y -= from.y; d.z = 0.0f;
	return d.x * d.x + d.y * d.y > 1.0f ? d : ori;
}

/* the solid voxel a ping touches. A ping is where the pinger's aim met
 * the map: on a face of it (or an edge, a corner), so the point's voxel
 * may be the air before the face. Of the voxels the point touches, the
 * solid one farthest from his eye: the face he saw is its near side. */
static int touched(const bc_map *m, bl_vec3 at, bl_vec3 eye, int *ox, int *oy, int *oz)
{
	const float EDGE = 0.01f;
	float c[3] = { at.x, at.y, at.z }, e3[3] = { eye.x, eye.y, eye.z }, best = -1.0f;
	int cand[3][2], nc[3], i, j, k, a;

	*ox = *oy = *oz = -1;
	for (a = 0; a < 3; a++) {
		float f = floorf(c[a]);

		cand[a][0] = (int)f;
		nc[a] = 1;
		if (c[a] - f < EDGE) cand[a][nc[a]++] = (int)f - 1;
		else if (f + 1.0f - c[a] < EDGE) cand[a][nc[a]++] = (int)f + 1;
	}
	for (i = 0; i < nc[0]; i++)
		for (j = 0; j < nc[1]; j++)
			for (k = 0; k < nc[2]; k++) {
				int x = cand[0][i], y = cand[1][j], z = cand[2][k];
				float d = 0.0f;
				int v[3] = { x, y, z };

				if (!bc_map_in(x, y, z) || !bc_map_solid(m, x, y, z))
					continue;
				for (a = 0; a < 3; a++)
					d += ((float)v[a] + 0.5f - e3[a]) * ((float)v[a] + 0.5f - e3[a]);
				if (d > best) { best = d; *ox = x; *oy = y; *oz = z; }
			}
	return best >= 0.0f;
}

/* the face of the solid voxel (x, y, z) a ping at `at` lies on, as the
 * way from the pinger into it: a unit step along x or y. Of the side
 * faces the point is on, one with air before it, toward his eye; on none
 * (a top, an underside, a corner inside a mass), the way from him to the
 * point. */
static bl_vec3 face_into(const bc_map *m, bl_vec3 at, bl_vec3 eye, bl_vec3 ori, int x, int y, int z)
{
	const float EDGE = 0.01f;
	float c[2] = { at.x, at.y }, e2[2] = { eye.x, eye.y }, bd = 0.0f;
	int v[2] = { x, y }, a;
	bl_vec3 r = toward(eye, at, ori);

	for (a = 0; a < 2; a++) {
		int side = fabsf(c[a] - (float)v[a]) < EDGE ? -1 : fabsf(c[a] - (float)(v[a] + 1)) < EDGE ? 1 : 0;
		float lean = (e2[a] - ((float)v[a] + 0.5f)) * (float)side;

		if (!side || lean <= bd ||
		    bc_map_solid(m, x + (a == 0 ? side : 0), y + (a == 1 ? side : 0), z))
			continue;
		bd = lean;
		r.x = a == 0 ? (float)-side : 0.0f;
		r.y = a == 1 ? (float)-side : 0.0f;
		r.z = 0.0f;
	}
	return r;
}

/* the floor under a point: its column's first solid voxel at or below it */
static int floor_under(const bc_map *m, bl_vec3 p, int *x, int *y, int *z)
{
	*x = (int)floorf(p.x); *y = (int)floorf(p.y); *z = 64;
	if (!bc_map_in(*x, *y, 0))
		return 0;
	*z = bc_map_floor_at_or_below(m, *x, *y, p.z < 0.0f ? 0 : (int)floorf(p.z));
	return *z < 64;
}

int bc_order_build(bc_engine *e, int leader, const char *structure, int x, int y, int z, bl_vec3 look)
{
	bc_bp_cell *cells;
	const bc_kv6 *m = e->structures ? bc_structure_get(e->structures, structure) : NULL;
	const bl_player *p = &e->w.players[leader];
	char name[32], err[96];
	int stairs = !strcmp(structure, "stairs"), quarter, n, k, kept, max, reach = 0;
	bc_nav_node joined = { 0, 0, 0 };

	if ((!m && !stairs) || !e->have_map || !e->blueprints || !bc_is_leader(e, leader) || !bc_map_in(x, y, z))
		return 0;
	max = m ? m->n : STAIR_STEPS_MAX * 2;
	if (!(cells = malloc((size_t)max * sizeof *cells)))
		return 0;
	if (stairs) {
		/* the floor he stands on: below the spot, or nothing to climb */
		int feet = bc_map_floor_at_or_below(e->map, (int)floorf(p->pos.x), (int)floorf(p->pos.y),
		                                    (int)floorf(p->pos.z) < 0 ? 0 : (int)floorf(p->pos.z));
		/* the spot's side toward him (look: the way from him to it) */
		int fx = fabsf(look.x) >= fabsf(look.y) ? (look.x > 0.0f ? -1 : 1) : 0;
		int fy = fabsf(look.x) >= fabsf(look.y) ? 0 : (look.y > 0.0f ? -1 : 1);

		if (feet <= z) {
			bc_engine_log(e, 1, "order of #%d: stairs to %d %d %d: nothing to climb, he stands as high", leader, x, y, z);
			free(cells);
			return 0;
		}
		n = stair_to(e, p->team, x, y, z, fx, fy, p->pos.x, p->pos.y, feet, cells, max, &reach, &joined);
	} else {
		/* his side: the quarter nearest the way back to him (against his look) */
		quarter = fabsf(look.x) > fabsf(look.y) ? (look.x > 0.0f ? 1 : 3) : (look.y > 0.0f ? 2 : 0);
		n = bc_structure_cells(m, x, y, z, quarter, cells, m->n);
	}
	/* what the server would refuse him is no part of it: where his team
	 * may not build (the zones a script set: the filter's), and what is
	 * solid already (the ground under an uneven footprint) */
	for (k = 0, kept = 0; k < n; k++)
		if (!zoned_for(e, p->team, cells[k].x, cells[k].y, cells[k].z, 0) && !bc_map_solid(e->map, cells[k].x, cells[k].y, cells[k].z))
			cells[kept++] = cells[k];
	n = kept;
	order_name(leader, name, sizeof name);
	if (n <= 0 || !bc_blueprint_put(e->blueprints, name, cells, n, err, sizeof err)) {
		bc_engine_log(e, 1, "order of #%d: %s to %d %d %d: %s", leader, structure, x, y, z,
		              n > 0 ? err : stairs ? "no room for a stair up to it from his side" : "none of it may be built there");
		free(cells);
		return 0;
	}
	if (stairs)
		bc_engine_log(e, 1, "order of #%d: stairs to %d %d %d, %s %d %d %d, top %d %d %d, foot %d %d %d, %d voxels", leader,
		              x, y, z, reach ? "reaching the floor at" : "connected to", joined.x, joined.y, joined.z,
		              cells[n - 1].x, cells[n - 1].y, cells[n - 1].z, cells[0].x, cells[0].y, cells[0].z, n);
	else
		bc_engine_log(e, 1, "order of #%d: %s at %d %d %d, %d voxels", leader, structure, x, y, z, n);
	free(cells);
	return 1;
}

int bc_order_from_ping(bc_engine *e, int by, const char *reason, bl_vec3 at)
{
	char word[BC_BLUEPRINT_NAME];
	size_t i;

	/* "Build <structure> [here]", as the pie's build wedges say it */
	if (strncmp(reason, "Build ", 6) && strncmp(reason, "build ", 6))
		return 0;
	for (i = 0; reason[6 + i] && reason[6 + i] != ' ' && i + 1 < sizeof word; i++)
		word[i] = (char)(reason[6 + i] >= 'A' && reason[6 + i] <= 'Z' ? reason[6 + i] - 'A' + 'a' : reason[6 + i]);
	word[i] = 0;
	if (strcmp(word, "stairs") && (!e->structures || !bc_structure_get(e->structures, word)))
		return 0;           /* "Build here" (babel's): a place, as any ping */
	if (by < 0 || by >= BL_MAX_PLAYERS || !bc_is_leader(e, by)) {
		bc_engine_log(e, 0, "build ping of #%d (%s) ignored: not a leader", by, word);
		return 1;           /* a build call, not a place to go: nobody answers it */
	}
	{
		const bl_player *p = &e->w.players[by];
		int x, y, z;

		/* a stair leads onto the voxel his aim met; a structure stands on
		 * the floor under the spot */
		if (!strcmp(word, "stairs") ? !touched(e->map, at, p->pos, &x, &y, &z) : !floor_under(e->map, at, &x, &y, &z)) {
			bc_engine_log(e, 1, "order of #%d: %s at %.2f %.2f %.2f: nothing solid there", by, word, at.x, at.y, at.z);
			return 1;
		}
		/* a stair's top step goes before the face he pinged */
		bc_order_build(e, by, word, x, y, z,
		               !strcmp(word, "stairs") ? face_into(e->map, at, p->pos, p->ori, x, y, z) : toward(p->pos, at, p->ori));
	}
	return 1;
}

/* --- order_build <structure> [place] ------------------------------------- */

bt_status bc_do_order_build(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bl_vec3 p;
	int x, y, z;

	(void)dt;
	if (a->count < 1 || !bc_place_of(b, a->count > 1 ? a->text[1] : "self", &p))
		return BT_FAILURE;
	/* a place is where an eye would be: the floor under it */
	if (!floor_under(b->e->map, p, &x, &y, &z))
		return BT_FAILURE;
	return bc_order_build(b->e, b->pid, a->text[0], x, y, z, toward(bc_me(b)->pos, p, bc_me(b)->ori)) ? BT_SUCCESS : BT_FAILURE;
}

/* --- put_at <place> -------------------------------------------------------
 *
 * A block at a voxel a script names ("x y z"), placed as a player places
 * one: against a solid neighbour's face that it sees, within reach
 * (bc_nav_sees_edit, lib_botlink's rule). Where to stand is the nearest
 * floor round the voxel from which the placement is legal -- not in the
 * voxel's way -- gone to by an exact route (one that may build its own
 * way). For what build_at cannot do: a block that is not a floor to stand
 * on (a pillar under a stair, a second row beside one). SUCCESS when the
 * voxel is solid (or was); FAILURE no such place, building not allowed,
 * no block in hand, nowhere it can be placed from, no way there, 15 s. */

bt_status bc_do_put_at(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	bl_vec3 p;
	bt_status r;
	int x, y, z;

	(void)dt;
	if (a->count < 1 || !bc_place_of(b, a->text[0], &p) || !e->have_map) {
		b->bld.started = 0;
		return BT_FAILURE;
	}
	x = (int)floorf(p.x); y = (int)floorf(p.y); z = (int)floorf(p.z);
	if (!bc_map_in(x, y, z) || bc_map_solid(e->map, x, y, z)) {
		b->bld.started = 0;
		return bc_map_in(x, y, z) ? BT_SUCCESS : BT_FAILURE;
	}
	if (!b->bld.started) {
		if (bc_me(b)->blocks == 0 || zoned(b, x, y, z, 0) || !edit_stand(b, NULL, x, y, z, 1))
			return BT_FAILURE;
		b->bld.started = 1;
		b->bld.until = e->now + EDIT_SECS;
	}
	r = edit_voxel(b, NULL, x, y, z, 1, EDIT_SECS);
	if (r != BT_RUNNING)
		b->bld.started = 0;
	return r;
}

void bc_do_build_stop(void *bot, const bt_args *a)
{
	bc_bot *b = bot;

	(void)a;
	b->e->stats.action_stops++;
	b->bld.started = 0;
	b->bld.fell = 0;
	bc_move_stop(b);
}

/* --- build_perch [place] -------------------------------------------------
 *
 * A bot up where it cannot get down (a roof, a slab at the top of the map:
 * `stranded`) is not useless: its height is a vantage. It builds a LEVEL
 * WALKWAY from where it stands toward the place (default: the enemy's
 * base), along the axis nearest the way to it, at its own floor's height,
 * a block a step -- each step a route of one bridge block (build_at's way:
 * the block against the far face of the last, put in from its edge, as a
 * player would) -- and stops where it first sees the place within its
 * gun's reach, or where its blocks run out (it has what it was spawned
 * with, 50, and one back for each block it digs: nothing is restocked up
 * there), or at what is in the way (a voxel where the body would stand) or
 * the map's edge. SUCCESS there (the tree then camps); FAILURE building not
 * allowed, no block in hand, no such place. */

static int perch_sees(const bc_bot *b, bl_vec3 eye, bl_vec3 place)
{
	float dx = place.x - eye.x, dy = place.y - eye.y, dz = place.z - eye.z;

	return dx * dx + dy * dy + dz * dz <= bc_gun_reach(b) * bc_gun_reach(b) &&
	       bc_sight_clear(b->e->map, eye, place);
}

bt_status bc_do_build_perch(void *bot, const bt_args *a, float dt)
{
	bc_bot *b = bot;
	bc_engine *e = b->e;
	const bl_player *me = bc_me(b);
	bl_vec3 place, eye;
	bc_nav_node at, next;
	bc_body body;
	int st, k;

	(void)dt;
	if (!bc_place_of(b, a->count > 0 ? a->text[0] : "enemy_base", &place) || !e->have_map) {
		b->bld.started = 0;
		return BT_FAILURE;
	}
	bc_body_of(me, &body);
	if (!bc_nav_node_of_body(e->map, &body, &at))
		return BT_RUNNING;      /* in the air: where it lands decides */
	if (!b->bld.started) {
		float dx = place.x - me->pos.x, dy = place.y - me->pos.y;

		if (me->blocks == 0)
			return BT_FAILURE;
		b->bld.started = 1;
		b->bld.from = at;
		b->bld.dx = (int8_t)(fabsf(dx) >= fabsf(dy) ? (dx > 0.0f ? 1 : -1) : 0);
		b->bld.dy = (int8_t)(fabsf(dx) >= fabsf(dy) ? 0 : (dy > 0.0f ? 1 : -1));
	}
	eye.x = (float)at.x + 0.5f; eye.y = (float)at.y + 0.5f; eye.z = (float)at.z - 2.25f;
	/* the next cell of the walkway: the first one along the line from
	 * where it set out that has no floor at that height */
	next = b->bld.from;
	for (k = 1; k < 512; k++) {
		next.x = (int16_t)(b->bld.from.x + k * b->bld.dx);
		next.y = (int16_t)(b->bld.from.y + k * b->bld.dy);
		if (!bc_map_in(next.x, next.y, next.z) || !bc_map_solid(e->map, next.x, next.y, next.z))
			break;
	}
	if (perch_sees(b, eye, place)) {
		b->bld.started = 0;
		return BT_SUCCESS;          /* it sees the place, in reach */
	}
	{
		/* nowhere further: the map's edge, something where the body would
		 * stand, or no block left -- to the walkway's end, and done there */
		int end = next.x < 1 || next.y < 1 || next.x > BC_MAP_X - 2 || next.y > BC_MAP_Y - 2 || me->blocks == 0, z;

		for (z = next.z - 3; z < next.z && !end; z++)
			if (z >= 0 && bc_map_solid(e->map, next.x, next.y, z))
				end = 1;
		if (end) {
			next.x = (int16_t)(next.x - b->bld.dx);
			next.y = (int16_t)(next.y - b->bld.dy);
			if (at.x == next.x && at.y == next.y) {
				b->bld.started = 0;
				return BT_SUCCESS;
			}
		}
	}
	{
		bl_vec3 p;

		p.x = (float)next.x + 0.5f; p.y = (float)next.y + 0.5f; p.z = (float)next.z - 2.25f;
		st = bc_move_onto(b, p);
	}
	bc_fire_at_will(b);
	if (st == BC_MV_FAILED) {
		b->bld.started = 0;
		return BT_FAILURE;
	}
	return BT_RUNNING;
}
