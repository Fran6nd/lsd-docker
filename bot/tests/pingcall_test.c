/* pingcall_test.c -- a person's ping asking the team for covering fire or
 * for a structure taken down (the owner, 17 Dec: "for ctf and tdm add the
 * ability via ping to call for a suppress fire on a position, and for both
 * with babel, ability to ask team to destroy a structure"), with the
 * shipped trees.
 *
 *   - "Suppress" on open ground: taken by the riflemen who see the place
 *     within their gun's reach -- one on a roof he is stranded on, from up
 *     there --, not by a nearer one behind a wall; they fire at it, from
 *     where they are, a while, and let it go;
 *   - "Suppress" taken with a man of theirs in sight: one far off does not
 *     stop it -- it runs the call its seconds --, one nearer than the
 *     taker would close to does: it fights him (ping_ahead);
 *   - "Suppress" with shotguns: the one within his reach answers, the one
 *     beyond it does not; his pellets, drawn as the server draws them,
 *     against the trigger's line by the place;
 *   - "Destroy this" on a bunker of theirs, against a wall of ours: taken
 *     by the nearest keen ones, wherever they are; the bunker goes, the
 *     wall stands; with grenades, the bunker one thick and our wall right
 *     behind it, a team-mate beside them: nobody of ours hurt, none of our
 *     blocks gone;
 *   - "Destroy this" on a bunker of ours: nobody's;
 *   - a structure of theirs past what one call takes (BC_DESTROY_MOST):
 *     the second call takes what is left;
 *   - the same scene twice: the same game. */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 50, CALLER = 9, THEM = 10, US = 11 };
static const float EYE = (float)G - 2.25f;

/* a seed whose character's teamwork is within [lo, hi] (from `from` on) */
static uint32_t seed_with(int trait, float lo, float hi, uint32_t from)
{
	uint32_t seed;

	for (seed = from; seed < from + 20000; seed++) {
		bc_persona p;
		bc_rng r;

		bc_rng_seed(&r, seed, 0x70657273);
		bc_persona_roll(&p, &r, NULL, 5);
		if (p.trait[trait] >= lo && p.trait[trait] <= hi)
			return seed;
	}
	return from;
}

/* a field, their base far off to the south (nobody of ours walks across
 * the scene on his way); the caller, a person, at (200, 256); a man of
 * each team far off, who build */
static bs_sim *field(void)
{
	bs_sim *s = bs_new(G, 12);

	s->have_tents = 1;
	s->tent[0].x = 200.5f; s->tent[0].y = 200.5f; s->tent[0].z = EYE;
	s->tent[1].x = 200.5f; s->tent[1].y = 480.5f; s->tent[1].z = EYE;
	return s;
}

static void players(bs_sim *s, const char *tree)
{
	char set[64];

	snprintf(set, sizeof set, "tree=%s", tree);
	bs_set(s, BL_NO_PLAYER, set);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_add(s, CALLER, 0, 1, 5, BL_GUN_RIFLE, 1, 200.5f, 256.5f, 1, 0);
	bs_add(s, THEM, 0, 2, 5, BL_GUN_RIFLE, 2, 480.5f, 480.5f, -1, 0);
	bs_add(s, US, 0, 1, 5, BL_GUN_RIFLE, 3, 20.5f, 20.5f, 1, 0);
	bs_step(s);                 /* (the engine knows them: who builds, of which team) */
}

/* a box of blocks built by `by`, as the server announces each */
static void box(bs_sim *s, int by, int x0, int y0, int z0, int x1, int y1, int z1)
{
	int x, y, z;

	for (z = z1; z >= z0; z--)
		for (y = y0; y <= y1; y++)
			for (x = x0; x <= x1; x++) {
				bs_built(s, x, y, z, s->p[by].team);
				bs_block(s, by, x, y, z, BL_B_BUILD);
			}
}

static int solid_in(const bs_sim *s, int x0, int y0, int z0, int x1, int y1, int z1)
{
	int x, y, z, n = 0;

	for (z = z0; z <= z1; z++)
		for (y = y0; y <= y1; y++)
			for (x = x0; x <= x1; x++) n += bc_map_solid(s->truth, x, y, z);
	return n;
}

static void leaf_of(bs_sim *s, int pid, char *out, size_t n)
{
	char d[300], *bar, *gt, *end;

	out[0] = 0;
	if (!bc_engine_describe(s->e, pid, d, sizeof d)) return;
	bar = strchr(d, '|');
	if (!bar) return;
	end = strchr(bar + 1, '|');
	if (end) *end = 0;
	gt = strrchr(bar, '>');
	snprintf(out, n, "%s", gt ? gt + 2 : bar + 2);
	while (strlen(out) && out[strlen(out) - 1] == ' ') out[strlen(out) - 1] = 0;
}

/* how far the line from `e` along `o` passes from p (ahead of e; 1e9 behind) */
static float off_line(bl_vec3 e, bl_vec3 o, bl_vec3 p)
{
	float dx = p.x - e.x, dy = p.y - e.y, dz = p.z - e.z, t = dx * o.x + dy * o.y + dz * o.z;

	if (t <= 0.0f) return 1e9f;
	dx -= o.x * t; dy -= o.y * t; dz -= o.z * t;
	return sqrtf(dx * dx + dy * dy + dz * dz);
}

static bl_vec3 eye_of(const bs_sim *s, int pid)
{
	bl_vec3 p;

	p.x = s->p[pid].body.pos.x; p.y = s->p[pid].body.pos.y; p.z = s->p[pid].body.pos.z;
	return p;
}

/* a ping is this bot's to answer still */
static int held(const bs_sim *s, int pid)
{
	const bc_bot *b = bc_engine_bot(s->e, pid);

	return b->ping.taken && s->e->now < b->ping.until;
}

/* --- suppress --------------------------------------------------------- */

typedef struct fire_seen {
	int sight[3], took[3], rounds[3], on_place[3], answering[3], released[3], roof_kept;
	float roof_low;             /* the stranded man's feet, the lowest (the highest z) */
} fire_seen;

/* three keen riflemen: 0 in the open 46 off the place, 1 behind a wall 17
 * off, 2 stranded on a roof 14 high, 36 off; "Suppress" at the place */
static fire_seen suppress_scene(const char *tree)
{
	bs_sim *s = field();
	bl_vec3 p = { 260.5f, 256.5f, (float)G - 1.0f };
	fire_seen w;
	uint32_t keen = 100;
	int i, k, last[3] = { 0, 0, 0 };

	memset(&w, 0, sizeof w);
	bs_box(s, 249, 258, G - 6, 250, 272, G - 1, 1);            /* the wall before 1 */
	bs_box(s, 240, 226, G - 14, 244, 230, G - 1, 1);           /* 2's roof: a tower */
	bs_box(s, 241, 227, G - 13, 243, 229, G - 1, 0);
	bs_start(s);
	players(s, tree);
	bs_set(s, BL_NO_PLAYER, "edit=none");                     /* the roof is no way down */
	bs_set(s, BL_NO_PLAYER, "zone=234 220 250 236");          /* nor built down from */
	for (i = 0; i < 3; i++) {
		static const float at[3][2] = { { 215.5f, 246.5f }, { 245.5f, 264.5f }, { 242.5f, 228.5f } };

		keen = seed_with(BC_T_TEAMWORK, 1.0f, 1.2f, keen + 1);
		bs_add(s, i, 1, 1, 6, BL_GUN_RIFLE, keen, at[i][0], at[i][1], 1, 0);
	}
	/* settled: the roof's man held up there */
	bs_run(s, 2.0);
	for (i = 0; i < 3; i++)
		w.sight[i] = bc_sight_clear(s->truth, eye_of(s, i), p);
	bs_ping(s, CALLER, p.x, p.y, p.z, "Suppress");
	bs_run(s, 0.1);
	for (i = 0; i < 3; i++) {
		w.took[i] = bc_engine_bot(s->e, i)->ping.taken != 0;
		last[i] = s->p[i].shots;
	}
	w.roof_low = 0.0f;
	w.roof_kept = 1;
	for (k = 0; k < 60 * 14; k++) {
		bs_step(s);
		for (i = 0; i < 3; i++) {
			if (s->p[i].shots > last[i]) {
				last[i] = s->p[i].shots;
				w.rounds[i]++;
				w.on_place[i] += off_line(eye_of(s, i), s->p[i].ori, p) <= 2.5f;
			}
			if (k % 30 == 0) {
				char leaf[64];

				leaf_of(s, i, leaf, sizeof leaf);
				w.answering[i] += !strcmp(leaf, "suppress");
			}
		}
		if (bc_body_feet(&s->p[2].body) > w.roof_low) w.roof_low = bc_body_feet(&s->p[2].body);
	}
	w.roof_kept = w.roof_low < (float)G - 13.0f;
	for (i = 0; i < 3; i++)
		w.released[i] = !held(s, i);
	bs_free(s);
	return w;
}

static void test_suppress(void)
{
	static const char *const trees[2] = { "tdm", "ctf" };
	int t;

	for (t = 0; t < 2; t++) {
		fire_seen w = suppress_scene(trees[t]), again = suppress_scene(trees[t]);

		printf("suppress (%s): a rifleman in the open 46 off, one nearer behind a wall, one stranded on a roof\n", trees[t]);
		printf("  sight of the place at the call: open %d, behind the wall %d, on the roof %d\n", w.sight[0], w.sight[1], w.sight[2]);
		printf("  took it: open %d, behind the wall %d, on the roof %d; rounds %d / %d / %d, by the place %d / %d / %d; "
		       "half-seconds at it %d / %d / %d; the roof's man's feet at most %.1f (roof %d); let go %d %d %d\n",
		       w.took[0], w.took[1], w.took[2], w.rounds[0], w.rounds[1], w.rounds[2], w.on_place[0], w.on_place[1],
		       w.on_place[2], w.answering[0], w.answering[1], w.answering[2], w.roof_low, G - 14, w.released[0],
		       w.released[1], w.released[2]);
		CHECK(w.sight[0] && !w.sight[1] && w.sight[2]);     /* the scene is that */
		CHECK(w.took[0] && !w.took[1] && w.took[2]);
		CHECK(w.rounds[0] > 0 && w.rounds[2] > 0 && w.rounds[1] == 0);
		CHECK(w.on_place[0] == w.rounds[0] && w.on_place[2] == w.rounds[2]);
		CHECK(w.answering[2] > 0 && w.roof_kept);
		CHECK(w.released[0] && w.released[2]);
		/* the same scene, the same game */
		CHECK(!memcmp(&w, &again, sizeof w));
	}
}

/* a keen rifleman in the open takes "Suppress" on a place 30 off with a
 * man of theirs in sight `off` north of him (a person: he does not shoot
 * back) */
typedef struct contact_seen {
	int took, close, halves, at_it, shots;
	float dist, close_range;
} contact_seen;

static contact_seen contact_scene(const char *tree, float off)
{
	enum { MAN = 3 };
	bs_sim *s = field();
	bl_vec3 p = { 240.5f, 230.5f, (float)G - 1.0f };
	contact_seen w;
	const bc_bot *b;
	int k, last;

	memset(&w, 0, sizeof w);
	bs_start(s);
	players(s, tree);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, seed_with(BC_T_TEAMWORK, 1.0f, 1.2f, 101), 210.5f, 230.5f, 1, 0);
	bs_add(s, MAN, 0, 2, 5, BL_GUN_RIFLE, 4, 210.5f, 230.5f - off, 0, 1);
	bs_run(s, 1.0);
	b = bc_engine_bot(s->e, 0);
	w.dist = off;
	w.close_range = bc_close_range(b);
	w.close = off <= w.close_range;
	bs_ping(s, CALLER, p.x, p.y, p.z, "Suppress");
	bs_run(s, 0.1);
	w.took = b->ping.taken != 0;
	last = s->p[0].shots;
	/* the call's seconds (8), while the man lives */
	for (k = 0; k < 60 * 8 && s->p[MAN].alive; k++) {
		bs_step(s);
		if (k % 30 == 0) {
			char leaf[64];

			leaf_of(s, 0, leaf, sizeof leaf);
			w.halves++;
			w.at_it += !strcmp(leaf, "suppress");
		}
	}
	w.shots = s->p[0].shots - last;
	bs_free(s);
	return w;
}

static void test_suppress_contact(void)
{
	static const char *const trees[2] = { "tdm", "ctf" };
	int t;

	for (t = 0; t < 2; t++) {
		contact_seen far = contact_scene(trees[t], 80.0f), near = contact_scene(trees[t], 3.5f);

		printf("suppress (%s): taken with a man of theirs in sight, 80 off and 3.5 off (it closes to %.1f / %.1f)\n",
		       trees[t], far.close_range, near.close_range);
		printf("  far: took %d, half-seconds at the call %d of %d, rounds %d; near: took %d, at the call %d of %d, rounds %d\n",
		       far.took, far.at_it, far.halves, far.shots, near.took, near.at_it, near.halves, near.shots);
		CHECK(!far.close && near.close);        /* the scene is that */
		CHECK(far.took && near.took);
		CHECK(far.halves == 16 && far.at_it >= 14);  /* the call, its seconds (a half-second to turn to it) */
		CHECK(near.at_it == 0 && near.shots > 0);    /* the man: fought */
	}
}

/* two keen shotguns: 0 22 off the place, 1 60 off; the pellets of 0's
 * rounds, drawn as the server draws them (bs_shoot: 8, each component
 * off by up to the spread) */
static void test_suppress_shotgun(void)
{
	bs_sim *s = field();
	bl_vec3 p = { 260.5f, 256.5f, (float)G - 1.0f };
	uint32_t keen = 300;
	bc_rng r;
	int i, k, last = 0, rounds = 0, pellets = 0, near = 0, took[2];
	float worst = 0.0f;

	printf("suppress (tdm): a shotgun 22 off the place, one 60 off\n");
	bs_start(s);
	players(s, "tdm");
	for (i = 0; i < 2; i++) {
		keen = seed_with(BC_T_TEAMWORK, 1.0f, 1.2f, keen + 1);
		bs_add(s, i, 1, 1, 6, BL_GUN_SHOTGUN, keen, i ? 200.5f : 238.5f, 256.5f, 1, 0);
	}
	bs_run(s, 0.5);
	bs_ping(s, CALLER, p.x, p.y, p.z, "Suppress");
	bs_run(s, 0.1);
	for (i = 0; i < 2; i++)
		took[i] = bc_engine_bot(s->e, i)->ping.taken != 0;
	last = s->p[0].shots;
	bc_rng_seed(&r, 77, 1);
	for (k = 0; k < 60 * 10; k++) {
		bs_step(s);
		if (s->p[0].shots > last) {
			int j;

			last = s->p[0].shots;
			rounds++;
			for (j = 0; j < 8; j++) {
				bl_vec3 d = s->p[0].ori;
				float l, off;

				d.x += bc_rng_range(&r, -1.0f, 1.0f) * 0.024f;
				d.y += bc_rng_range(&r, -1.0f, 1.0f) * 0.024f;
				d.z += bc_rng_range(&r, -1.0f, 1.0f) * 0.024f;
				l = sqrtf(d.x * d.x + d.y * d.y + d.z * d.z);
				d.x /= l; d.y /= l; d.z /= l;
				off = off_line(eye_of(s, 0), d, p);
				pellets++;
				near += off <= 2.5f;
				if (off > worst) worst = off;
			}
		}
	}
	printf("  took it: near %d, far %d; %d rounds, %d of %d pellets within 2.5 of the place, the farthest %.2f; "
	       "the far one fired %d\n", took[0], took[1], rounds, near, pellets, worst, s->p[1].shots);
	CHECK(took[0] && !took[1]);
	CHECK(rounds > 0 && s->p[1].shots == 0);
	CHECK(near * 10 >= pellets * 9 && worst < 3.5f);
	bs_free(s);
}

/* --- destroy ---------------------------------------------------------- */

enum { X = 260, Y = 256 };

typedef struct down_seen {
	int took, theirs, ours, hurt, nades, held;
	double gone_at;
} down_seen;

/* two keen SMGs 30 and 34 off, one 50; a bunker of `owner`'s (18) at
 * (X..X+2, Y-1..Y+1), a wall of ours (6) against it; "Destroy this" on
 * its west face. Grenades or not. `close`: the bunker one thick (6), our
 * wall right behind it -- a grenade on its top would take the wall's top
 * with it --, and a team-mate standing beside them */
static down_seen destroy_scene(const char *tree, int owner, int nades, int close)
{
	const int x1 = close ? X : X + 2;

	bs_sim *s = field();
	down_seen w;
	uint32_t keen = 500;
	int i, k;

	memset(&w, 0, sizeof w);
	w.gone_at = -1.0;
	bs_start(s);
	players(s, tree);
	for (i = 0; i < 3; i++) {
		static const float at[3][2] = { { 230.5f, 252.5f }, { 226.5f, 262.5f }, { 210.5f, 256.5f } };

		keen = seed_with(BC_T_TEAMWORK, 1.0f, 1.2f, keen + 1);
		bs_add(s, i, 1, 1, 6, BL_GUN_SMG, keen, at[i][0], at[i][1], 1, 0);
	}
	if (close)
		bs_add(s, 3, 0, 1, 5, BL_GUN_RIFLE, 4, (float)X + 1.5f, (float)Y + 3.5f, -1, 0);
	box(s, owner, X, Y - 1, G - 2, x1, Y + 1, G - 1);
	box(s, US, x1 + 1, Y - 1, G - 2, x1 + 1, Y + 1, G - 1);
	bs_run(s, 0.5);
	bs_ping(s, CALLER, (float)X, (float)Y + 0.5f, (float)G - 0.5f, "Destroy this");
	bs_run(s, 0.1);
	for (i = 0; i < 3; i++)
		w.took += bc_engine_bot(s->e, i)->ping.taken != 0;
	for (k = 0; k < 60 * 70; k++) {
		for (i = 0; i < 3; i++)
			if (!nades) s->p[i].grenades = 0;
		bs_step(s);
		if (w.gone_at < 0.0 && solid_in(s, X, Y - 1, G - 2, x1, Y + 1, G - 1) == 0)
			w.gone_at = k / 60.0;
	}
	w.theirs = solid_in(s, X, Y - 1, G - 2, x1, Y + 1, G - 1);
	w.ours = solid_in(s, x1 + 1, Y - 1, G - 2, x1 + 1, Y + 1, G - 1);
	for (i = 0; i < 4; i++)
		if (s->p[i].used) w.hurt += s->p[i].hp < 100 || !s->p[i].alive;
	w.hurt += s->p[CALLER].hp < 100;
	for (i = 0; i < 3; i++) {
		w.nades += 3 - s->p[i].grenades;
		w.held += held(s, i);
	}
	if (!nades) w.nades = 0;
	bs_free(s);
	return w;
}

static void test_destroy(void)
{
	static const char *const trees[3] = { "tdm", "ctf", "babel" };
	int t;

	for (t = 0; t < 3; t++) {
		down_seen w = destroy_scene(trees[t], THEM, 0, 0);

		printf("destroy (%s): their bunker against our wall, three keen SMGs 30 to 50 off\n", trees[t]);
		printf("  %d took it; theirs left %d of 18 (gone at %.1f s), ours %d of 6; %d of ours hurt; still held by %d\n",
		       w.took, w.theirs, w.gone_at, w.ours, w.hurt, w.held);
		CHECK(w.took == 2);
		CHECK(w.theirs == 0 && w.ours == 6);
		CHECK(w.hurt == 0 && w.held == 0);
	}
}

static void test_destroy_nades(void)
{
	static const char *const trees[3] = { "tdm", "ctf", "babel" };
	int t;

	for (t = 0; t < 3; t++) {
		down_seen w = destroy_scene(trees[t], THEM, 1, 1);

		printf("destroy (%s): grenades; their bunker one thick, our wall right behind it, a team-mate beside them\n", trees[t]);
		printf("  %d took it; theirs left %d of 6 (gone at %.1f s), ours %d of 6; %d grenades; %d of ours hurt\n",
		       w.took, w.theirs, w.gone_at, w.ours, w.nades, w.hurt);
		CHECK(w.took == 2);
		CHECK(w.theirs == 0 && w.ours == 6);
		CHECK(w.hurt == 0);
	}
}

static void test_destroy_ours(void)
{
	down_seen w = destroy_scene("tdm", US, 1, 0);

	printf("destroy (tdm): a bunker of ours\n");
	printf("  %d took it; left %d of 18\n", w.took, w.theirs);
	CHECK(w.took == 0 && w.theirs == 18 && w.ours == 6);
}

/* PAST THE CAP: a row of theirs on the ground, 44 long, and on it every 8
 * a stalk 3 high under a cap 7 x 7: 6 of them, 356 blocks, each cap's
 * fall its stalk's cut. One call takes what it found (BC_DESTROY_MOST);
 * the next, on what is left, the rest (a block a fall left on its own
 * is a structure of its own: a call more) */
static void test_destroy_cap(void)
{
	bs_sim *s = field();
	uint32_t keen = 700;
	int i, m, calls, left[4], took[4];
	const int x0 = 240, all = 44 + 6 * (3 + 49);
	bl_vec3 at = { (float)x0, (float)Y + 0.5f, (float)G - 0.5f };

	printf("destroy (tdm): a structure of theirs of %d blocks, past what one call takes (%d)\n", all, BC_DESTROY_MOST);
	bs_start(s);
	players(s, "tdm");
	bs_set(s, BL_NO_PLAYER, "ping_takers=1");
	keen = seed_with(BC_T_TEAMWORK, 1.0f, 1.2f, keen + 1);
	bs_add(s, 0, 1, 1, 8, BL_GUN_SMG, keen, (float)x0 + 20.5f, (float)Y - 14.5f, 0, 1);
	box(s, THEM, x0, Y, G - 1, x0 + 43, Y, G - 1);
	for (m = 0; m < 6; m++) {
		int sx = x0 + 3 + 8 * m;

		box(s, THEM, sx, Y, G - 4, sx, Y, G - 2);
		box(s, THEM, sx - 3, Y - 3, G - 5, sx + 3, Y + 3, G - 5);
	}
	left[0] = solid_in(s, x0 - 3, Y - 3, G - 5, x0 + 46, Y + 3, G - 1);
	bs_run(s, 0.5);
	for (calls = 1; calls <= 3 && left[calls - 1] > 0; calls++) {
		bs_ping(s, CALLER, at.x, at.y, at.z, "Destroy this");
		bs_run(s, 0.1);
		took[calls] = held(s, 0);
		for (i = 0; i < 60 * 120 && held(s, 0); i++) {
			s->p[0].mag = 30; s->p[0].reserve = 120;    /* (enough for all of it) */
			bs_step(s);
		}
		left[calls] = solid_in(s, x0 - 3, Y - 3, G - 5, x0 + 46, Y + 3, G - 1);
		printf("  call %d: taken %d, over after %.0f s, %d left\n", calls, took[calls], i / 60.0, left[calls]);
		/* the next call: on a block of theirs still standing, its top */
		{
			int x, y, z, found = 0;

			for (x = x0 + 46; x >= x0 - 3 && !found; x--)
				for (y = Y - 3; y <= Y + 3 && !found; y++)
					for (z = G - 5; z <= G - 1 && !found; z++)
						if (bc_map_solid(s->truth, x, y, z) && !bc_map_solid(s->truth, x, y, z - 1)) {
							at.x = (float)x + 0.5f; at.y = (float)y + 0.5f; at.z = (float)z;
							found = 1;
						}
		}
	}
	CHECK(left[0] == all);
	CHECK(took[1] && took[2]);
	CHECK(left[1] > 0 && left[1] <= all - BC_DESTROY_MOST);
	CHECK(left[2] <= 3);                        /* the rest of it, but what a fall left on its own */
	CHECK(left[calls - 1] == 0);
	bs_free(s);
}

int main(void)
{
	test_suppress();
	test_suppress_contact();
	test_suppress_shotgun();
	test_destroy();
	test_destroy_nades();
	test_destroy_ours();
	test_destroy_cap();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
