/* order_test.c -- a person's "Build stairs here": a stair FROM HIM TO THE
 * SPOT he pinged, which his squad builds, on the simulated server of
 * brain_sim.h.
 *
 * A ping is where the pinger's aim met the map: a point ON A FACE of a
 * solid voxel, never inside one -- the side of a platform at its x, the
 * underside at its z + 1, the top of a hill at its z. Live (2026-11-26,
 * babel, the demo): a ping on the platform's underside was read as the
 * ground under it ("stairs at 207 242 29: off the map"), and a stair
 * ran along one axis whichever way the pinger stood. The rules (the
 * owner's):
 *   - the spot is the solid voxel the ping touches;
 *   - the stair's top step is CONNECTED to it, face to face, at its level
 *     (or, the spot inside a mass, to the edge of the floor over it, at
 *     that floor's level): built whole, the stair is joined to what he
 *     pinged -- that, not a body able to get there, is its end;
 *   - only where nothing may be built at that level beside it (babel's
 *     platform: nobody builds on its layer or round it) is it a stair to
 *     REACH the floor over the spot: its top step beside that floor, a
 *     voxel under it -- built whole, a body walks onto the floor from it;
 *   - from there it comes down, one column and one voxel a step, toward
 *     where the asker stands, to the ground: its foot on his side -- and,
 *     nearer than it is high, past him by his side, never through where he
 *     stands (a step is never put through a body: he would hold it up);
 *   - every voxel of it is one a player could place, and a body walks up
 *     it from the ground onto the spot. */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 40, ASKER = 9, MATES = 4 };

/* a seed whose character has `trait` within [lo, hi] */
static uint32_t seed_with(int trait, float lo, float hi, uint32_t from)
{
	uint32_t seed;

	for (seed = from; seed < from + 5000; seed++) {
		bc_persona p;
		bc_rng r;

		bc_rng_seed(&r, seed, 0x70657273);
		bc_persona_roll(&p, &r, NULL, 5);
		if (p.trait[trait] >= lo && p.trait[trait] <= hi)
			return seed;
	}
	return from;
}

/* the person at (ax, ay) on the ground, looking at the spot, and his
 * squad: four keen team-mates close to him */
static void people(bs_sim *s, float ax, float ay, bl_vec3 spot)
{
	uint32_t seed = 700;
	float dx = spot.x - ax, dy = spot.y - ay;
	int i;

	bs_add(s, ASKER, 0, 1, 5, BL_GUN_RIFLE, 1, ax, ay, dx, dy);
	for (i = 0; i < MATES; i++) {
		seed = seed_with(BC_T_TEAMWORK, 1.0f, 3.0f, seed + 1);
		bs_add(s, i, 1, 1, 6, BL_GUN_RIFLE, seed, ax - 4.0f, ay - 4.5f + 3.0f * (float)i, 1, 0);
	}
	bs_set(s, BL_NO_PLAYER, "tree=tdm");
}

typedef struct {
	int n, made, done, in_zone, by_him;
	bc_bp_cell top, foot;
	float secs;
} stair_run;

/* his ping, then up to `secs` of his squad building what he ordered */
static stair_run ordered(bs_sim *s, bl_vec3 spot, double secs, const int zone[4])
{
	static bc_bp_cell cells[512];
	stair_run r;
	const bc_blueprint *bp;
	int i, k;

	memset(&r, 0, sizeof r);
	bs_ping(s, ASKER, spot.x, spot.y, spot.z, "Build stairs here");
	bs_run(s, 0.5);
	bp = bc_blueprint_get(s->e->blueprints, "order9");
	if (!bp)
		return r;
	r.n = bp->n < 512 ? bp->n : 512;
	memcpy(cells, bp->cells, (size_t)r.n * sizeof cells[0]);
	r.foot = cells[0];
	r.top = cells[0];
	for (i = 0; i < r.n; i++) {
		if (cells[i].z < r.top.z) r.top = cells[i];
		if (cells[i].z > r.foot.z) r.foot = cells[i];
		r.in_zone += zone && cells[i].x >= zone[0] && cells[i].x <= zone[2] && cells[i].y >= zone[1] && cells[i].y <= zone[3];
		r.by_him += abs(cells[i].x - (int)floorf(s->p[ASKER].body.pos.x)) <= 1 && abs(cells[i].y - (int)floorf(s->p[ASKER].body.pos.y)) <= 1;
	}
	for (k = 0; k < (int)(60 * secs) && !r.done; k++) {
		for (i = 0; i < MATES; i++) s->p[i].blocks = 50;
		bs_step(s);
		r.done = bc_blueprint_get(s->e->blueprints, "order9") == NULL;
	}
	r.secs = (float)k / 60.0f;
	for (i = 0; i < r.n; i++)
		r.made += bc_map_solid(s->truth, cells[i].x, cells[i].y, cells[i].z);
	return r;
}

/* a body that may neither dig nor build walks from the ground onto the
 * floor at (x, y, z): the stair is climbable */
static int walks_up(bs_sim *s, int x, int y, int z, float fx, float fy)
{
	char place[64];
	int k;

	bs_set(s, BL_NO_PLAYER, "edit=none");
	/* the builders stand where they are: what is measured is the stair,
	 * not what their games do to it meanwhile (a route of theirs planned
	 * before edit=none went on digging its way) */
	for (k = 0; k < MATES; k++)
		bs_set(s, k, "tree=tree t:\nselect\n\tdo hold self 99\n");
	snprintf(place, sizeof place, "place.spot=%.2f %.2f %.2f", x + 0.5f, y + 0.5f, z - 2.25f);
	bs_set(s, BL_NO_PLAYER, place);
	bs_add(s, 6, 1, 1, 6, BL_GUN_RIFLE, 77, fx, fy, 1, 0);
	bs_set(s, 6, "tree=tree t:\nselect\n\tdo go_to @spot 2\n\twait 1\n");
	for (k = 0; k < 60 * 60; k++) {
		bs_step(s);
		if (s->p[6].body.pos.z < (float)z - 1.0f)
			return 1;
	}
	return 0;
}

/* how far a cell is from (ax, ay), flat */
static float dist_to(bc_bp_cell c, float ax, float ay)
{
	float dx = c.x + 0.5f - ax, dy = c.y + 0.5f - ay;

	return sqrtf(dx * dx + dy * dy);
}

/* A PLATFORM'S UNDERSIDE, pinged from the ground below and beside it (the
 * owner's first ping, live): the spot is the platform voxel over the
 * ping, not the ground under it. Nothing can stand beside that voxel (the
 * platform is all round it): the stair comes up from the asker's side to
 * the platform's nearest edge and its top step is joined to it, face to
 * face, at the platform's level -- not a step under it, merely to reach
 * it (only a zone round the platform makes that) --, and a body walks up
 * it onto the platform. */
static void test_underside(void)
{
	bs_sim *s = bs_new(G, 8);
	bl_vec3 spot = { 251.78f, 256.63f, (float)(G - 12) + 1.0f };
	stair_run r;

	printf("a ping on a platform's underside: a stair from the asker up beside its edge\n");
	bs_box(s, 250, 250, G - 12, 262, 262, G - 12, 1);       /* the platform, twelve up */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	people(s, 236.5f, 256.5f, spot);
	bs_run(s, 3.0);
	r = ordered(s, spot, 240.0, NULL);
	printf("  %d voxels, top %d %d %d, foot %d %d %d; %d built in %.0f s, refused for sight %d\n",
	       r.n, r.top.x, r.top.y, r.top.z, r.foot.x, r.foot.y, r.foot.z, r.made, r.secs, s->vis_refused);
	CHECK(r.n >= 20);
	CHECK(r.top.x == 249 && r.top.y == 256 && r.top.z == G - 12);   /* at the platform's level, beside its edge */
	CHECK(r.foot.x < r.top.x);                                      /* down toward him */
	CHECK(r.done && r.made == r.n);
	CHECK(bc_map_solid(s->truth, 249, 256, G - 12) && bc_map_solid(s->truth, 250, 256, G - 12));   /* joined, face to face */
	CHECK(s->vis_refused == 0);
	CHECK(s->into_self == 0);
	CHECK(walks_up(s, 251, 256, G - 12, 230.5f, 258.5f));
	bs_free(s);
}

/* A HILL'S SIDE, pinged from off its axis: the stair's top step is
 * joined to the voxel he pinged, face to face, and the stair comes down
 * from there to him: its foot on his floor, as near him as a stair that
 * high gets (a step a column: nearer him by most of a voxel a step). */
static void test_toward_asker(void)
{
	bs_sim *s = bs_new(G, 8);
	bl_vec3 spot = { 270.0f, 272.5f, (float)(G - 10) + 0.5f };     /* the hill's west face, near its top */
	float ax = 248.5f, ay = 260.5f;
	stair_run r;

	printf("a ping on a hill's side from off its axis: the stair comes down toward the asker\n");
	bs_box(s, 270, 268, G - 10, 276, 276, G - 1, 1);         /* a hill ten high */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	people(s, ax, ay, spot);
	bs_run(s, 3.0);
	r = ordered(s, spot, 240.0, NULL);
	printf("  %d voxels, top %d %d %d, foot %d %d %d (%.1f from him, the top %.1f); %d built in %.0f s\n",
	       r.n, r.top.x, r.top.y, r.top.z, r.foot.x, r.foot.y, r.foot.z, dist_to(r.foot, ax, ay), dist_to(r.top, ax, ay),
	       r.made, r.secs);
	CHECK(r.n >= 10);
	CHECK(r.top.x == 269 && r.top.y == 272 && r.top.z == G - 10);   /* face to face with the voxel pinged */
	CHECK(bc_map_solid(s->truth, 269, 272, G - 10) && bc_map_solid(s->truth, 270, 272, G - 10));
	CHECK(r.foot.z == G - 1);                                       /* on his floor */
	CHECK(dist_to(r.foot, ax, ay) <= dist_to(r.top, ax, ay) - 0.7f * (float)(r.foot.z - r.top.z));
	CHECK(r.done && r.made == r.n);
	CHECK(walks_up(s, 271, r.top.y, G - 10, ax, ay));
	bs_free(s);
}

/* THE FACE HE PINGED, not the side toward him: live (2026-11-26, the
 * demo's mound by team 1's stair) the person, standing mostly south of
 * the spot, pinged its WEST face; the stair's top was put on the side
 * toward him, on a ledge one under the spot -- a stair of one voxel,
 * resting there, from nowhere near him. Its top step is before the face
 * pinged, and it comes down from there toward him, to the ground. */
static void test_face_pinged(void)
{
	bs_sim *s = bs_new(G, 8);
	bl_vec3 spot = { 270.0f, 268.5f, (float)(G - 10) + 0.5f };     /* the hill's west face, its top row */
	float ax = 263.5f, ay = 252.5f;
	stair_run r;

	printf("a ping on a side face, from off that side: the stair's top before the face pinged\n");
	bs_box(s, 270, 268, G - 10, 276, 276, G - 1, 1);         /* a hill ten high */
	bs_box(s, 270, 267, G - 9, 276, 267, G - 1, 1);          /* a ledge one lower along its south side */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	people(s, ax, ay, spot);
	bs_run(s, 3.0);
	r = ordered(s, spot, 240.0, NULL);
	printf("  %d voxels, top %d %d %d, foot %d %d %d; %d built in %.0f s\n",
	       r.n, r.top.x, r.top.y, r.top.z, r.foot.x, r.foot.y, r.foot.z, r.made, r.secs);
	CHECK(r.top.x == 269 && r.top.y == 268 && r.top.z == G - 10);   /* before the west face */
	CHECK(r.n >= 10 && r.foot.z == G - 1);                          /* down to the ground */
	CHECK(r.done && r.made == r.n);
	bs_free(s);
}

/* FROM HIM, ON A NARROW FLOOR: live (babel_arena, 2026-12-01) the person
 * stood on a walkway nine wide, twenty over the ground, under babel's
 * platform, and pinged its west face: the stair ran straight from the
 * platform's edge toward him, past him, off the walkway and on down to
 * the ground far beyond -- 85 voxels, nowhere near him. A stair from him
 * comes down onto the floor he stands on: turning to stay over the
 * walkway, its foot on it. */
static void test_walkway(void)
{
	bs_sim *s = bs_new(G, 8);
	bl_vec3 spot = { 250.0f, 256.63f, 4.37f };
	char ring[96];
	stair_run r;
	int i;

	printf("a ping from a narrow walkway high over the ground: the stair stays over it\n");
	bs_box(s, 250, 250, 4, 262, 262, 4, 1);                /* a platform at z 4 */
	bs_box(s, 241, 230, 20, 249, 290, 22, 1);              /* a walkway nine wide, its floor at z 20 */
	bs_box(s, 241, 230, 23, 249, 231, G - 1, 1);           /* on walls at its ends (a slab in the air falls at */
	bs_box(s, 241, 289, 23, 249, 290, G - 1, 1);           /* the first block dug from it: the server's collapse) */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	snprintf(ring, sizeof ring, "zone=250 250 262 262; 249 249 263 263 z 4 4 nobuild");
	bs_set(s, BL_NO_PLAYER, ring);
	people(s, 245.5f, 256.5f, spot);
	for (i = 0; i < MATES; i++) {                          /* his squad by him, on the walkway */
		s->p[i].body.pos.x = 243.5f; s->p[i].body.pos.y = 250.5f + 3.0f * (float)i; s->p[i].body.pos.z = 20.0f - 2.25f;
	}
	s->p[ASKER].body.pos.z = 20.0f - 2.25f;
	bs_run(s, 3.0);
	r = ordered(s, spot, 240.0, NULL);
	printf("  %d voxels, top %d %d %d, foot %d %d %d; %d built in %.0f s\n",
	       r.n, r.top.x, r.top.y, r.top.z, r.foot.x, r.foot.y, r.foot.z, r.made, r.secs);
	CHECK(r.n > 0 && r.n <= 40);
	CHECK(r.top.x == 249 && r.top.z == 5);                          /* a step under the platform's edge */
	CHECK(r.foot.z == 19 && r.foot.x >= 241 && r.foot.x <= 249);   /* on the walkway */
	CHECK(r.done && r.made == r.n);
	bs_free(s);
}

/* WHERE HIS TEAM MAY NOT BUILD (the platform's columns): pinged under
 * its middle, the stair ends beside the platform's nearest edge, outside
 * the zone -- nothing of it in the zone -- joined to the edge at its
 * level (the zone is the platform's columns only: beside them building is
 * allowed). He stands nearer the edge than the platform is high: the
 * stair passes him by his side. */
static void test_zone(void)
{
	bs_sim *s = bs_new(G, 8);
	bl_vec3 spot = { 256.5f, 255.3f, (float)(G - 12) + 1.0f };
	static const int zone[4] = { 250, 250, 262, 262 };
	stair_run r;

	printf("a ping under the middle of a platform nobody builds beside: the stair to its nearest edge\n");
	bs_box(s, 250, 250, G - 12, 262, 262, G - 12, 1);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "zone=250 250 262 262");
	people(s, 256.5f, 240.5f, spot);
	bs_run(s, 3.0);
	r = ordered(s, spot, 240.0, zone);
	printf("  %d voxels (%d in the zone, %d where he stands), top %d %d %d, foot %d %d %d; %d built in %.0f s\n",
	       r.n, r.in_zone, r.by_him, r.top.x, r.top.y, r.top.z, r.foot.x, r.foot.y, r.foot.z, r.made, r.secs);
	CHECK(r.n >= 20);
	CHECK(r.in_zone == 0);
	CHECK(r.by_him == 0);
	CHECK(r.top.y == 249 && r.top.z == G - 12);                     /* by the edge on his side, at its level */
	CHECK(bc_map_solid(s->truth, r.top.x, 250, G - 12));            /* joined to it */
	CHECK(r.done && r.made == r.n);
	CHECK(walks_up(s, r.top.x, 250, G - 12, 256.5f, 236.5f));
	bs_free(s);
}

/* BABEL'S PLATFORM, ITS SIDE PINGED: nobody builds on the platform's
 * layer round it (babel_plus says so: a zone one voxel high round it), so
 * no step can be joined to the voxel pinged -- the stair is one to reach
 * the platform: its top a voxel under the platform's level beside its
 * edge, from which a body walks onto it. */
static void test_platform_side(void)
{
	bs_sim *s = bs_new(G, 8);
	bl_vec3 spot = { 250.0f, 256.5f, (float)(G - 12) + 0.5f };
	char ring[96];
	stair_run r;

	printf("babel's platform pinged on its side: a stair to reach it, not joined to it\n");
	bs_box(s, 250, 250, G - 12, 262, 262, G - 12, 1);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	snprintf(ring, sizeof ring, "zone=250 250 262 262; 249 249 263 263 z %d %d nobuild", G - 12, G - 12);
	bs_set(s, BL_NO_PLAYER, ring);
	people(s, 236.5f, 256.5f, spot);
	bs_run(s, 3.0);
	r = ordered(s, spot, 240.0, NULL);
	printf("  %d voxels, top %d %d %d, foot %d %d %d; %d built in %.0f s\n",
	       r.n, r.top.x, r.top.y, r.top.z, r.foot.x, r.foot.y, r.foot.z, r.made, r.secs);
	CHECK(r.top.x == 249 && r.top.y == 256 && r.top.z == G - 11);   /* under the platform's level, beside it */
	CHECK(r.done && r.made == r.n);
	CHECK(walks_up(s, 251, 256, G - 12, 230.5f, 258.5f));
	bs_free(s);
}

/* NOTHING TO CLIMB: he stands on the platform and pings the ground below
 * it -- no stair is ordered. */
static void test_nothing_to_climb(void)
{
	bs_sim *s = bs_new(G, 8);
	bl_vec3 spot = { 240.5f, 256.5f, (float)G };

	printf("a ping lower than where he stands: no stair\n");
	bs_box(s, 250, 250, G - 12, 262, 262, G - 12, 1);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	people(s, 236.5f, 256.5f, spot);
	s->p[ASKER].body.pos.x = 255.5f; s->p[ASKER].body.pos.y = 256.5f;
	s->p[ASKER].body.pos.z = (float)(G - 12) - 2.25f;
	bs_run(s, 3.0);
	bs_ping(s, ASKER, spot.x, spot.y, spot.z, "Build stairs here");
	bs_run(s, 0.5);
	CHECK(bc_blueprint_get(s->e->blueprints, "order9") == NULL);
	bs_free(s);
}

int main(void)
{
	test_underside();
	test_toward_asker();
	test_face_pinged();
	test_walkway();
	test_zone();
	test_platform_side();
	test_nothing_to_climb();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
