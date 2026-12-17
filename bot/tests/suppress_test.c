/* suppress_test.c -- `suppress <place> [secs]`: covering fire on a place,
 * a man seen there or not (the owner, 17 Dec: "call for a suppress fire
 * on a position").
 *
 *   - a rifle and an SMG, the place 40 off on open ground: each fires its
 *     own way (the SMG more rounds), every round's line at the place, and
 *     nothing after its seconds;
 *   - a shotgun with the place beyond its reach, a rifle with the place
 *     behind a wall: no round, given up at once;
 *   - a team-mate standing at the place or beside it: no round whose line
 *     goes through him, wherever about the place the head is (the line
 *     looked along is the one the round goes by, not the last the server
 *     was told); clear of him, the place is still fired at. */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 50, BX = 100, BY = 100 };

typedef struct seen {
	int shots, on_place, through_mate, late;
} seen;

/* the line of the round just fired, from the shooter's eye along his
 * head: does it pass by the place (within the sweep and a voxel), and
 * through the man (as the engine's own test of a team-mate in the line) */
static void look_at_round(const bs_sim *s, int pid, bl_vec3 p, int mate, seen *w)
{
	const bs_player *me = &s->p[pid];
	bl_vec3 o = me->ori, e;
	e.x = me->body.pos.x; e.y = me->body.pos.y; e.z = me->body.pos.z;
	float dx, dy, dz, t, ox, oy, oz;

	dx = p.x - e.x; dy = p.y - e.y; dz = p.z - e.z;
	t = dx * o.x + dy * o.y + dz * o.z; ox = dx - o.x * t; oy = dy - o.y * t; oz = dz - o.z * t;

	if (t > 0.0f && ox * ox + oy * oy + oz * oz <= 2.5f * 2.5f) w->on_place++;
	if (mate >= 0) {
		const bs_player *m = &s->p[mate];
		float mx = m->body.pos.x - e.x, my = m->body.pos.y - e.y, mz = m->body.pos.z - e.z;
		float tm = mx * o.x + my * o.y + mz * o.z, qx = mx - o.x * tm, qy = my - o.y * tm, rz = e.z + o.z * tm;

		if (tm > 0.4f && qx * qx + qy * qy <= 0.75f * 0.75f && rz >= m->body.pos.z - 0.6f && rz <= m->body.pos.z + 2.8f)
			w->through_mate++;
	}
}

/* the bot of that gun at (BX, BY), the place `at`, a wall between them or
 * not, a team-mate standing at the place (`side` voxels across the line
 * of fire from it) or not; secs of play */
static seen run(int gun, bl_vec3 at, int wall, int mate, float side, double secs)
{
	bs_sim *s = bs_new(G, 4);
	char place[80];
	seen w = { 0, 0, 0, 0 };
	int i, last = 0, x, y, z;

	if (wall)
		for (z = G - 6; z <= G - 1; z++)
			for (y = BY - 6; y <= BY + 6; y++)
				for (x = BX + 10; x <= BX + 11; x++) bc_map_set(s->truth, x, y, z, 1);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	snprintf(place, sizeof place, "place.spot=%.2f %.2f %.2f", at.x, at.y, at.z);
	bs_set(s, BL_NO_PLAYER, place);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nseq\n\tdo suppress @spot 8\n\twait 60\n");
	bs_add(s, 0, 1, 1, 10, gun, 7, (float)BX + 0.5f, (float)BY + 0.5f, 1, 0);
	if (mate)
		bs_add(s, 1, 0, 1, 5, BL_GUN_RIFLE, 3, at.x, at.y + side, -1, 0);
	for (i = 0; i < (int)(secs * 60.0); i++) {
		bs_step(s);
		if (s->p[0].shots > last) {
			last = s->p[0].shots;
			look_at_round(s, 0, at, mate ? 1 : -1, &w);
			if (s->time > 9.0) w.late++;       /* (8 s of it, from its first think) */
		}
	}
	w.shots = s->p[0].shots;
	bs_free(s);
	return w;
}

static bl_vec3 spot(float x, float y)
{
	bl_vec3 p;

	p.x = x; p.y = y; p.z = (float)G - 1.5f;   /* a body's height over open ground */
	return p;
}

static void test_open_ground(void)
{
	seen r = run(BL_GUN_RIFLE, spot(BX + 40.5f, BY + 0.5f), 0, 0, 0.0f, 14.0);
	seen m = run(BL_GUN_SMG, spot(BX + 40.5f, BY + 0.5f), 0, 0, 0.0f, 14.0);

	printf("suppress: a rifle and an SMG, the place 40 off on open ground\n");
	printf("  rifle %d rounds, %d at the place, %d after its time; SMG %d, %d at the place, %d after\n",
	       r.shots, r.on_place, r.late, m.shots, m.on_place, m.late);
	CHECK(r.shots >= 4);
	CHECK(r.on_place == r.shots);
	CHECK(r.late == 0);
	CHECK(m.shots > r.shots);
	CHECK(m.on_place == m.shots);
	CHECK(m.late == 0);
}

static void test_cannot(void)
{
	seen far = run(BL_GUN_SHOTGUN, spot(BX + 60.5f, BY + 0.5f), 0, 0, 0.0f, 6.0);
	seen hid = run(BL_GUN_RIFLE, spot(BX + 40.5f, BY + 0.5f), 1, 0, 0.0f, 6.0);

	printf("suppress: a shotgun with the place beyond its reach, a rifle with the place behind a wall\n");
	printf("  shotgun %d rounds, rifle %d\n", far.shots, hid.shots);
	CHECK(far.shots == 0);
	CHECK(hid.shots == 0);
}

static void test_mate_there(void)
{
	static const float side[4] = { 0.0f, 0.4f, 0.6f, 1.0f };
	int k, through = 0, beside = 0;

	printf("suppress: a team-mate standing at the place, and beside it\n");
	for (k = 0; k < 4; k++) {
		seen w = run(BL_GUN_SMG, spot(BX + 40.5f, BY + 0.5f), 0, 1, side[k], 14.0);

		printf("  %.1f across: %d rounds, %d through him\n", side[k], w.shots, w.through_mate);
		through += w.through_mate;
		if (side[k] > 0.5f) beside += w.shots;
	}
	CHECK(through == 0);
	CHECK(beside > 0);                  /* clear of him, the place is still fired at */
}

int main(void)
{
	test_open_ground();
	test_cannot();
	test_mate_there();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
