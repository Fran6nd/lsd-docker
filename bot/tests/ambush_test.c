/* ambush_test.c -- the shotgun's ambush spots by the enemy's spawn
 * (skill_ambush.c): found where walls make close quarters and hide the spot
 * from his way out until he is within reach; none in the open, none on
 * hills, none down an alley his way out runs along; the score `ambush` and the place. On the
 * simulated server of brain_sim.h, the scenes of ambush_scene.h. */
#include "ambush_scene.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 40, SX = 360, SY = 256, HALF = 15, GATE = 2 };

/* the bases west and east, team 1's man at his; the walls laid by `lay` */
static bs_sim *scene(void (*lay)(bs_sim *s))
{
	bs_sim *s = bs_new(G, 4);

	s->have_tents = 1;
	s->tent[0].x = 150.5f; s->tent[0].y = (float)SY + 0.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = (float)SX + 0.5f; s->tent[1].y = (float)SY + 0.5f; s->tent[1].z = (float)G - 2.25f;
	if (lay) lay(s);
	s->tent[1].z = (float)bc_map_floor_at_or_below(s->truth, SX, SY, 0) - 2.25f;     /* on the ground as laid */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	return s;
}

static void open_field(bs_sim *s) { (void)s; }

/* hills round the spawn as babel's (bw_hills_seed: 9 high, waves 23 and
 * 31 long): slopes, no wall -- a level ray from a crouched eye met the
 * rising ground within reach and took them for close quarters */
static void hills(bs_sim *s)
{
	int x, y;

	for (y = SY - 60; y <= SY + 60; y++)
		for (x = SX - 160; x <= SX + 60; x++) {
			int top = (int)(27.0 + 9.0 * sin(x / 23.0) * cos(y / 31.0) + 4.0 * sin((x + y) / 11.0));

			bs_box(s, x, y, top, x, y, G - 1, 1);
		}
}
static void compound(bs_sim *s) { as_compound(s, NULL, G, SX, SY, HALF, GATE); }
static void alley(bs_sim *s) { as_alley(s, NULL, G, SX, SY, 80); }
/* the yard, and a tower east of it 20 high: a man on it sees into the yard
 * from some 50 away, beyond a shotgun's reach */
static void yard_tower(bs_sim *s)
{
	compound(s);
	bs_box(s, 394, 255, G - 20, 396, 257, G - 1, 1);
}

static int spots(const bs_sim *s, int team)
{
	int i, n = 0;

	for (i = 0; i < BC_AMBUSH_MAX; i++) n += s->e->ambush[team - 1].p[i].valid;
	return n;
}

static void show(const char *name, const bs_sim *s)
{
	const bc_ambush *a = &s->e->ambush[0];
	int i, most = 0;

	for (i = 0; i <= BC_AMBUSH_RAYS; i++) if (a->walls[i]) most = i;
	printf("  %-9s: %u floors looked at, the most walled %d of %d bearings; close quarters %u, of them seen from beyond reach %u, "
	       "seeing none of his way %u; spots %d\n", name, a->looked, most, BC_AMBUSH_RAYS, a->close, a->seen_far, a->blind, spots(s, 1));
}

/* nobody on his way out beyond reach sees a crouched man on the spot */
static int hidden(const bs_sim *s, const bc_perch *p)
{
	bl_vec3 eye, from;
	float r = bc_ambush_reach();
	int x, lane;

	eye.x = (float)p->n.x + 0.5f; eye.y = (float)p->n.y + 0.5f; eye.z = (float)p->n.z - 1.35f;
	for (lane = -16; lane <= 16; lane += 4)
		for (x = SX; x > SX - 120; x--) {
			from.x = (float)x + 0.5f; from.y = (float)(SY + lane) + 0.5f; from.z = (float)G - 2.25f;
			if (bc_map_solid(s->truth, x, SY + lane, G - 1)) continue;   /* in a wall */
			if (sqrtf((from.x - eye.x) * (from.x - eye.x) + (from.y - eye.y) * (from.y - eye.y)) > r &&
			    bc_sight_body(s->truth, from, eye, 1))
				return 0;
		}
	return 1;
}

static void test_scenes(void)
{
	bs_sim *s;
	int i, inside = 1, unseen = 1;

	printf("ambush spots by the enemy's spawn (reach %.0f, the shotgun's)\n", (double)bc_ambush_reach());

	s = scene(open_field);
	bs_add(s, 0, 1, 1, 6, BL_GUN_SHOTGUN, 11, 152.5f, 256.5f, 1, 0);
	bs_run(s, 6.0);
	show("open", s);
	CHECK(s->e->ambush[0].done && s->e->ambush[0].looked > 300);
	CHECK(s->e->ambush[0].close == 0 && spots(s, 1) == 0);
	bs_free(s);

	s = scene(hills);
	bs_add(s, 0, 1, 1, 6, BL_GUN_SHOTGUN, 11, 152.5f, 256.5f, 1, 0);
	bs_run(s, 6.0);
	show("hills", s);
	CHECK(s->e->ambush[0].done && s->e->ambush[0].looked > 300);
	CHECK(s->e->ambush[0].close == 0 && spots(s, 1) == 0);
	bs_free(s);

	s = scene(alley);
	bs_add(s, 0, 1, 1, 6, BL_GUN_SHOTGUN, 11, 152.5f, 256.5f, 1, 0);
	bs_run(s, 6.0);
	show("alley", s);
	CHECK(s->e->ambush[0].done);
	CHECK(s->e->ambush[0].close > 0 && s->e->ambush[0].seen_far > 0);
	CHECK(spots(s, 1) == 0);
	bs_free(s);

	s = scene(compound);
	bs_add(s, 0, 1, 1, 6, BL_GUN_SHOTGUN, 11, 152.5f, 256.5f, 1, 0);
	bs_run(s, 6.0);
	show("compound", s);
	CHECK(s->e->ambush[0].done);
	CHECK(spots(s, 1) >= 2);
	CHECK(s->e->ambush[0].seen_far > 0);         /* those in the gate's line */
	CHECK(spots(s, 2) == 0);                     /* team 2 has nobody: no scan */
	for (i = 0; i < BC_AMBUSH_MAX; i++) {
		const bc_perch *p = &s->e->ambush[0].p[i];

		if (!p->valid) continue;
		printf("    spot %d %d %d, score %.1f\n", p->n.x, p->n.y, p->n.z, (double)p->score);
		inside &= p->n.x > SX - HALF && p->n.x < SX + HALF && p->n.y > SY - HALF && p->n.y < SY + HALF;
		unseen &= hidden(s, p);
	}
	CHECK(inside);
	CHECK(unseen);
	bs_free(s);
}

/* the score and the place: a shotgun asked `ambush shotgun` goes to one; a
 * rifle asked the same does not; in the open nobody does */
static void walk_pass(void (*lay)(bs_sim *s), int gun, float *x, float *y)
{
	bs_sim *s = scene(lay);

	bs_set(s, BL_NO_PLAYER, "tree=tree t:\npick every=1 sticky=0.5 noise=0\n\toption none ambush shotgun x10\n\t\tseq\n\t\t\tdo go_to ambush 1\n\t\t\twait 30\n"
	                        "\toption none always x0.1\n\t\twait 1\n");
	bs_add(s, 0, 1, 1, 6, gun, 11, 300.5f, 256.5f, 1, 0);
	bs_run(s, 40.0);
	*x = s->p[0].body.pos.x; *y = s->p[0].body.pos.y;
	bs_free(s);
}

static void test_walk(void)
{
	float x, y;

	printf("the score `ambush` and the place `ambush`\n");
	walk_pass(compound, BL_GUN_SHOTGUN, &x, &y);
	printf("  a shotgun, the compound: at %.1f %.1f after 40 s\n", (double)x, (double)y);
	CHECK(x > SX - HALF && x < SX + HALF && y > SY - HALF && y < SY + HALF);
	walk_pass(compound, BL_GUN_RIFLE, &x, &y);
	printf("  a rifle, the compound: at %.1f %.1f\n", (double)x, (double)y);
	CHECK(x < 301.0f);
	walk_pass(open_field, BL_GUN_SHOTGUN, &x, &y);
	printf("  a shotgun, the open: at %.1f %.1f\n", (double)x, (double)y);
	CHECK(x < 301.0f);
}

static bc_bot *bot_of(bs_sim *s, int pid) { return &s->e->bots[s->e->by_pid[pid]]; }

/* the ambusher (team 1, a bot, `gun`, `tree`) on the yard's spots, a man of
 * the other team (no bot: the test places him and turns his head) on the
 * tower, facing away; run until the ambusher waits on its spot */
static bs_sim *waiting(int gun, const char *tree)
{
	bs_sim *s = scene(yard_tower);
	int i;

	bs_set(s, BL_NO_PLAYER, tree);
	bs_add(s, 0, 1, 1, 6, gun, 11, 300.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 6, BL_GUN_RIFLE, 12, 395.5f, 256.5f, 1, 0);
	bc_body_place(&s->p[1].body, s->truth, 395.5f, 256.5f, G - 20, 0);
	for (i = 0; i < 60 * 60 && !bot_of(s, 0)->amb.waiting; i++) bs_step(s);
	return s;
}

static void face(bs_sim *s, int who, int whom)
{
	bl_vec3 d = { s->p[whom].body.pos.x - s->p[who].body.pos.x, s->p[whom].body.pos.y - s->p[who].body.pos.y,
	              s->p[whom].body.pos.z - s->p[who].body.pos.z };
	float l = sqrtf(d.x * d.x + d.y * d.y + d.z * d.z);

	s->p[who].ori.x = d.x / l; s->p[who].ori.y = d.y / l; s->p[who].ori.z = d.z / l;
}

/* run `secs`: did 0 see 1 at all, and the rounds 0 fired */
static int run_seeing(bs_sim *s, double secs, int *saw)
{
	int i, shots = s->p[0].shots;

	*saw = 0;
	for (i = 0; i < (int)(secs * 60.0); i++) {
		bs_step(s);
		*saw |= s->e->bots[s->e->by_pid[0]].senses.k[1].visible;
	}
	return s->p[0].shots - shots;
}

static void test_wait(void)
{
	static const char *const AMBUSH = "tree=tree t:\nselect\n\tdo take_ambush\n\twait 1\n";
	bs_sim *s;
	bc_bot *b;
	int saw, fired, spot;
	double since;

	printf("take_ambush: the wait on the spot\n");

	/* a man beyond reach (on the tower, some 50 off), in sight, his back
	 * turned: the shotgun on the spot holds -- no round, its head on his
	 * way out (the tower is on that bearing: its sweep passes over him),
	 * never held on him */
	s = waiting(BL_GUN_SHOTGUN, AMBUSH);
	b = bot_of(s, 0);
	CHECK(b->amb.waiting);
	spot = b->amb.spot;
	{
		int i, on_him = 0;

		fired = s->p[0].shots;
		saw = 0;
		for (i = 0; i < 600; i++) {
			bs_step(s);
			saw |= b->senses.k[1].visible;
			on_him += b->wish.look == BC_LOOK_TARGET && b->wish.look_pid == 1;
		}
		fired = s->p[0].shots - fired;
		printf("  a shotgun on the spot, a man on the tower 50 off, back turned: seen %d, rounds fired %d in 10 s, its head held on him %d of 600 ticks, "
		       "still there %d\n", saw, fired, on_him, b->amb.spot == spot && b->amb.waiting);
		CHECK(saw);
		CHECK(fired == 0);
		CHECK(on_him == 0);
		CHECK(b->amb.spot == spot && b->amb.waiting);
	}
	/* he turns to it: found, it leaves, the spot is nobody's for a while */
	face(s, 1, 0);
	since = s->time;
	while (s->time - since < 3.0 && b->amb.avoid != spot) bs_step(s);
	printf("  he turns his head to it: gone from the spot after %.1f s; the spot barred to the team %d\n", s->time - since,
	       s->e->ambush[0].p[spot].bad_until > s->e->now);
	CHECK(b->amb.avoid == spot && b->amb.spot != spot);
	CHECK(s->e->ambush[0].p[spot].bad_until > s->e->now);
	bs_free(s);

	/* a shotgun: the man comes within reach -- it fires; one kill asked,
	 * one made: it leaves, the spot not barred to the team (nobody lives
	 * who saw it) */
	s = waiting(BL_GUN_SHOTGUN, "tree=tree t:\nselect\n\tdo take_ambush 0 1\n\twait 1\n");
	b = bot_of(s, 0);
	CHECK(b->amb.waiting);
	spot = b->amb.spot;
	bc_body_place(&s->p[1].body, s->truth, (float)SX + 0.5f, (float)SY + 0.5f, G, 0);
	fired = run_seeing(s, 3.0, &saw);
	printf("  a shotgun on the spot, the man in the yard within reach: rounds fired %d in 3 s, he %s; it left the spot %d, barred %d\n", fired,
	       s->p[1].alive ? "lives" : "dead", b->amb.avoid == spot, s->e->ambush[0].p[spot].bad_until > s->e->now);
	CHECK(fired > 0 && !s->p[1].alive);
	CHECK(b->amb.avoid == spot && s->e->ambush[0].p[spot].bad_until <= s->e->now);
	bs_free(s);

	/* shot at from beyond reach: found, it leaves, the spot barred */
	s = waiting(BL_GUN_SHOTGUN, AMBUSH);
	b = bot_of(s, 0);
	spot = b->amb.spot;
	{
		bl_vec3 from = { s->p[1].body.pos.x, s->p[1].body.pos.y, s->p[1].body.pos.z };

		bs_hurt(s, 0, 20, 1, from, 0);
	}
	bs_run(s, 0.5);
	printf("  a shotgun on the spot hit from the tower: left the spot %d, barred %d\n", b->amb.avoid == spot, s->e->ambush[0].p[spot].bad_until > s->e->now);
	CHECK(b->amb.avoid == spot && s->e->ambush[0].p[spot].bad_until > s->e->now);
	bs_free(s);

	/* patience out: it leaves, and takes another spot, not that one */
	s = waiting(BL_GUN_SHOTGUN, "tree=tree t:\nselect\n\tdo take_ambush 5\n\twait 1\n");
	b = bot_of(s, 0);
	bc_body_place(&s->p[1].body, s->truth, 150.5f, 256.5f, G, 0);
	spot = b->amb.spot;
	since = s->time;
	while (s->time - since < 8.0 && b->amb.avoid != spot) bs_step(s);
	bs_run(s, 1.0);
	printf("  a shotgun, 5 s of patience: left after %.1f s; now on spot %d (it left %d); the spot free to the team %d\n", s->time - since - 1.0,
	       b->amb.spot, spot, s->e->ambush[0].p[spot].bad_until <= s->e->now);
	CHECK(b->amb.avoid == spot && b->amb.spot != spot);
	CHECK(s->e->ambush[0].p[spot].bad_until <= s->e->now);    /* not found: only he leaves it be */
	bs_free(s);
}

int main(void)
{
	test_scenes();
	test_walk();
	test_wait();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
