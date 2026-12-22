/* skills_test.c -- one bot (or two) and one skill at a time, on the
 * simulated server of brain_sim.h */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 40 };                /* the ground's top voxel */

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

static bs_sim *game(void)
{
	bs_sim *s = bs_new(G, 8);

	s->have_tents = 1;
	s->tent[0].x = 200.5f; s->tent[0].y = 256.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 300.5f; s->tent[1].y = 256.5f; s->tent[1].z = (float)G - 2.25f;
	return s;
}

static int seen_doing(bs_sim *s, int pid, const char *what, double secs)
{
	char d[300];
	int n = (int)(secs * 60.0), hit = 0;

	while (n-- > 0) {
		bs_step(s);
		bc_engine_describe(s->e, pid, d, sizeof d);
		if (strstr(d, what)) hit++;
	}
	return hit;
}

static void test_kill_standing(void)
{
	bs_sim *s = game();
	double t;

	printf("a bot finds and kills a standing enemy across a small map\n");
	bs_box(s, 250, 250, G - 4, 250, 262, G - 1, 1);    /* a wall between them, to walk round */
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 1234, 220.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 290.5f, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tdm");
	for (t = 0; t < 60.0 && s->p[1].alive; t += 1.0)
		bs_run(s, 1.0);
	printf("  dead after %.0f s, %d shots, %d hits, %d plans, worst hold %.2f s\n", t, s->p[0].shots,
	       s->p[0].hits, (int)bc_engine_stats_get(s->e)->plans, s->p[0].worst_hold);
	CHECK(!s->p[1].alive);
	CHECK(s->p[0].hits >= 2 && s->p[0].shots < 40);
	CHECK(s->p[0].stuck_events == 0);
	CHECK(s->p[0].alive && s->p[0].hp == 100);
	bs_free(s);
}

static void test_fire_discipline(void)
{
	bs_sim *s = game();
	int i, burst = 0, longest = 0, fired = 0;

	printf("bursts, the reload, the spade\n");
	bs_start(s);
	bs_add(s, 0, 1, 1, 7, BL_GUN_SMG, 77, 220.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 245.5f, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tdm");
	for (i = 0; i < 60 * 6; i++) {
		s->p[1].hp = 100;                       /* he does not die: watch the trigger */
		bs_step(s);
		if (s->p[0].firing) { burst++; fired++; if (burst > longest) longest = burst; }
		else burst = 0;
	}
	printf("  smg: trigger down %d of 360 ticks, longest burst %.2f s, %d rounds, %d hits\n", fired,
	       longest / 60.0, s->p[0].shots, s->p[0].hits);
	CHECK(fired > 30);
	CHECK(longest <= 60);                       /* 0.35-0.8 s bursts: never a held trigger */
	CHECK(s->p[0].hits > 0);
	/* out of the fight with a nearly empty magazine: it reloads */
	s->p[1].alive = 0;
	bs_run(s, 1.0);
	s->p[0].mag = 2;
	bs_run(s, 6.0);
	CHECK(s->p[0].mag == 30);
	bs_free(s);

	/* no rounds at all: the spade, and nobody hears it. The skill, `fight`
	 * (2026-11-25: on the tdm tree a man with no round left is pressed now,
	 * and the careful back off rather than swing) */
	s = game();
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, 240.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 258.5f, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo fight\n\twait 1\n");
	s->p[0].mag = 0;
	s->p[0].reserve = 0;
	for (i = 0; i < 60 * 25 && s->p[1].alive; i++)
		bs_step(s);
	printf("  spade: dead after %.1f s, tool %d, rounds fired %d, blocks dug by the swing %d\n", i / 60.0,
	       s->p[0].tool, s->p[0].shots, s->edits);
	CHECK(!s->p[1].alive && s->p[0].shots == 0);
	CHECK(s->p[0].tool == BL_TOOL_SPADE || !s->p[1].alive);
	bs_free(s);
}

/* is `m` within `w` of the line from a's eye to t's, between them? (0.75:
 * the bot's own rule for a line it holds its fire on; 0.45: half a body,
 * a round that would hit him) */
static int in_line(const bs_sim *s, int a, int m, int t, float w)
{
	float dx = s->p[t].body.pos.x - s->p[a].body.pos.x, dy = s->p[t].body.pos.y - s->p[a].body.pos.y;
	float l = sqrtf(dx * dx + dy * dy), mx = s->p[m].body.pos.x - s->p[a].body.pos.x, my = s->p[m].body.pos.y - s->p[a].body.pos.y;
	float u = (mx * dx + my * dy) / l, o = fabsf(mx * dy - my * dx) / l;

	return u > 0.4f && u < l && o < w;
}

/* how far from where it was put a bot goes in `secs` of a fight with a man
 * who stands `off` voxels away and does not die, and the rounds it fired;
 * `hide`: a wall is put before him after 2 s (2: and taken away after 5). *on: how far it got toward
 * @job (40 north) */
static float strayed(const char *tree, int gun, float off, double secs, int hide, int *shots, float *on)
{
	bs_sim *s = game();
	float far = 0.0f;
	int i;

	bs_start(s);
	bs_add(s, 0, 1, 1, 8, gun, 1234, 200.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 200.5f + off, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "place.job=200.5 296.5 37.75");
	bs_set(s, 0, tree);
	for (i = 0; i < (int)(secs * 60.0); i++) {
		float dx, dy, d;

		s->p[1].hp = 100;
		if (hide && (i == 120 || (hide == 2 && i == 60 * 5))) {
			int y, z;

			for (y = 250; y <= 262; y++)
				for (z = G - 5; z < G; z++) bs_block(s, BL_NO_PLAYER, 196 + (int)off, y, z, i == 120 ? BL_B_BUILD : BL_B_DESTROY);
		}
		bs_step(s);
		dx = s->p[0].body.pos.x - 200.5f; dy = s->p[0].body.pos.y - 256.5f;
		d = sqrtf(dx * dx + dy * dy);
		if (d > far) far = d;
	}
	*shots = s->p[0].shots;
	*on = s->p[0].body.pos.y - 256.5f;
	bs_free(s);
	return far;
}

/* FIGHT HERE (the owner, babel, 2026-12-03: "bots spend a lot of time mid
 * stairs going back and forth (like going down to fight? then change mind?)
 * ... fight in place"): a bot on its way to something does not walk to the
 * man it meets, nor after him when he hides, nor stops for one its gun
 * cannot hit; `fight` as it was is a chase. */
static void test_fight_here(void)
{
	static const char *CHASE = "tree=tree t:\nselect\n\tdo fight\n\twait 1\n", *HERE = "tree=tree t:\nselect\n\tdo fight here\n\twait 1\n";
	static const char *JOB = "tree=tree t:\npick every=1 noise=0\n\toption none enemy_in_reach 3 x5\n\t\tdo fight here\n\toption none always\n\t\tdo go_to @job 2\n";
	int shots;
	float d, on;

	printf("fight here: from where it is, and then on\n");
	d = strayed(CHASE, BL_GUN_RIFLE, 60.0f, 8.0, 0, &shots, &on);
	printf("  `fight`, 8 s, a man 60 off: %.1f from where it was, %d rounds\n", d, shots);
	CHECK(d > 20.0f);
	d = strayed(HERE, BL_GUN_RIFLE, 60.0f, 8.0, 0, &shots, &on);
	printf("  `fight here`: %.1f, %d rounds\n", d, shots);
	CHECK(d < 3.0f);
	CHECK(shots >= 4);
	d = strayed(HERE, BL_GUN_RIFLE, 60.0f, 8.0, 1, &shots, &on);
	printf("  ... he hides after 2 s: %.1f\n", d);
	CHECK(d < 3.0f);
	strayed(JOB, BL_GUN_SHOTGUN, 60.0f, 5.0, 0, &shots, &on);
	printf("  a shotgun, on its way somewhere, the man out of its reach: %.0f of 40 voxels on its way in 5 s\n", on);
	CHECK(on > 15.0f);
	d = strayed(JOB, BL_GUN_RIFLE, 60.0f, 5.0, 0, &shots, &on);
	printf("  a rifle: %.1f from where it was, %d rounds\n", d, shots);
	CHECK(d < 5.0f && shots >= 3);
	strayed(JOB, BL_GUN_RIFLE, 60.0f, 12.0, 1, &shots, &on);
	printf("  ... he hides after 2 s, and it goes on: %.0f of 40 voxels\n", on);
	CHECK(on > 15.0f);
	strayed(JOB, BL_GUN_RIFLE, 60.0f, 8.0, 2, &shots, &on);
	printf("  ... and shows himself again after 5 s, it on its way: %.0f of 40 voxels, %d rounds (not back to where it fought him)\n", on, shots);
	CHECK(on > 10.0f);
}

static void test_mate_in_line(void)
{
	bs_sim *s = game();
	int i, bad = 0, first = -1;

	printf("no shot through a team-mate: across the line to a clear one\n");
	bs_start(s);
	bs_add(s, 0, 1, 1, 8, BL_GUN_SMG, 31, 220.5f, 256.5f, 1, 0);
	bs_add(s, 2, 0, 1, 5, BL_GUN_RIFLE, 2, 226.5f, 256.5f, 1, 0);      /* a mate, 6 ahead, in the line */
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 240.5f, 256.5f, -1, 0);
	/* a tree that only stands and shoots: the line is blocked where it
	 * stands, and it steps across it (2026-11-25: it used to stand and
	 * hold its fire for good) */
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\npick every=1\n\toption none always\n\t\tdo hold self 60\n");
	for (i = 0; i < 60 * 5; i++) {
		int before = s->p[0].shots, blocked = in_line(s, 0, 2, 1, 0.45f);

		s->p[1].hp = 100;
		bs_step(s);
		if (s->p[0].shots != before && blocked) bad++;
		if (s->p[0].shots != before && first < 0) first = i;
	}
	printf("  rounds fired through the mate: %d; the first from a clear line after %.1f s\n", bad, first / 60.0);
	CHECK(bad == 0);
	CHECK(first >= 0 && first < 60 * 3);
	bs_free(s);
}

/* AN ENEMY IN SIGHT IS SHOT AT FIRST (the owner: "sometimes bots face
 * each other and do not shoot ... if enemy in FOV, kill them first").
 * Two men of each side face to face in the open, each on an errand of its
 * tree that is not a fight (a place to guard, its sweep of the head; a
 * tree that ends with nothing to do; a part to build):
 * each opens fire within a second and a half (a level 6's reaction and
 * aim, two of its bursts' gaps). */
static void test_fov_first(void)
{
	static const char *const errands[3] = {
		"tree=tree t:\nselect\n\tdo guard @post 30\n\twait 1\n",
		"tree=tree t:\nselect\n\tif setting nothing_to_do\n\twait 1\n",
		"tree=tree t:\nselect\n\tdo build_part wall\n\twait 1\n",
	};
	static const char *const what[3] = { "guarding a place", "nothing to do", "building" };
	int k;

	printf("an enemy in sight is shot at first, whatever the errand\n");
	for (k = 0; k < 3; k++) {
		bs_sim *s = game();
		int i, f0 = -1, f1 = -1;

		bs_start(s);
		bs_set(s, BL_NO_PLAYER, "edit=all");
		bs_set(s, BL_NO_PLAYER, "place.post=240.50 262.50 37.75");
		bs_set(s, BL_NO_PLAYER, "blueprint.wall=240 250 39; 240 250 38; 240 250 37; 241 250 39; 241 250 38");
		bs_set(s, BL_NO_PLAYER, errands[k]);
		bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 31, 230.5f, 256.5f, 1, 0);
		bs_add(s, 1, 1, 2, 6, BL_GUN_RIFLE, 47, 252.5f, 256.5f, -1, 0);
		for (i = 0; i < 60 * 4 && (f0 < 0 || f1 < 0); i++) {
			s->p[0].hp = s->p[1].hp = 100;
			s->p[0].blocks = s->p[1].blocks = 50;
			bs_step(s);
			if (f0 < 0 && s->p[0].shots) f0 = i;
			if (f1 < 0 && s->p[1].shots) f1 = i;
		}
		printf("  %-15s first rounds after %.2f s and %.2f s\n", what[k], f0 / 60.0, f1 / 60.0);
		CHECK(f0 >= 0 && f0 < 90 && f1 >= 0 && f1 < 90);
		bs_free(s);
	}
}

/* A GUARD STANDS ON THE FLOOR HE GUARDS. Babel's `guard @platform_watch`,
 * the platform's edge over the other side: a spot of his own toward the
 * enemy is past the edge, and the nearest floor there is the other team's
 * stair, two voxels under the platform -- he stood guard on the stair his
 * own raiders came to cut, and no cut that drops a team-mate is made
 * (2026-12-03). Ten guards at such an edge: all on the platform, and not
 * all in one place. */
static void test_guard_on_its_floor(void)
{
	bs_sim *s = bs_new(G, 12);
	int i, j, k, off = 0, apart = 0, far = 0, P = 8, N = 10;

	printf("guards at a platform's edge, the other team's stair under it: on the platform\n");
	s->have_tents = 1;
	s->tent[0].x = 150.5f; s->tent[0].y = 256.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 361.5f; s->tent[1].y = 256.5f; s->tent[1].z = (float)G - 2.25f;
	bs_box(s, 226, 240, P, 275, 271, P, 1);
	for (k = 0; P + 1 + k < G; k++)             /* the stair from its edge down, three rows wide */
		bs_box(s, 276 + k, 255, P + 1 + k, 276 + k, 257, P + 2 + k, 1);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "edit=none");
	bs_set(s, BL_NO_PLAYER, "place.watch=274.50 256.50 5.75");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo guard @watch 60\n\twait 1\n");
	for (i = 0; i < N; i++)
		bs_add(s, i, 1, 1, 6, BL_GUN_RIFLE, 8200u + (uint32_t)i * 13u, 250.5f, 244.5f + 2.5f * (float)i, 1, 0);
	bs_run(s, 20.0);
	for (i = 0; i < N; i++) {
		off += !s->p[i].alive || bc_body_feet(&s->p[i].body) > (float)P + 0.5f;
		far += fabsf(s->p[i].body.pos.x - 274.5f) > 12.0f || fabsf(s->p[i].body.pos.y - 256.5f) > 12.0f;
		for (j = 0; j < i; j++) apart += bs_dist(s, i, j) > 4.0f;
	}
	printf("  of %d: %d off the platform, %d not near the place; %d of %d pairs over 4 apart\n", N, off, far, apart, N * (N - 1) / 2);
	CHECK(off == 0);
	CHECK(far == 0);
	CHECK(apart * 3 >= N * (N - 1) / 2);
	bs_free(s);
}

/* BABEL, A MAN JUST SPAWNED looks up at the platform's edge over his spawn
 * first (the owner: "on spawn every bot must look at the platform to see
 * if enemies are spawn-killing; if so, engage"): one of theirs stands on
 * that edge, high over his back; the man spawned facing away opens fire
 * within three seconds. */
static void test_babel_spawn_look(void)
{
	bs_sim *s = game();
	int i, first = -1;

	printf("babel: a man just spawned looks up at the platform's edge, and shoots who is there\n");
	bs_box(s, 230, 248, 12, 250, 264, 12, 1);          /* the platform, 28 over the ground */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "place.platform_edge@1=230.50 256.50 9.75");
	bs_set(s, BL_NO_PLAYER, "fact.stair_done@1=0");
	bs_set(s, BL_NO_PLAYER, "tree=babel");
	bs_add(s, 1, 1, 2, 6, BL_GUN_RIFLE, 2, 231.5f, 256.5f, -1, 0);       /* on the edge, facing out over the spawn */
	s->p[1].body.pos.z = 9.75f;
	bs_set(s, 1, "tree=tree t:\nselect\n\tdo hold self 60\n");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 31, 196.5f, 256.5f, -1, 0);      /* spawned facing away, the edge behind and high */
	for (i = 0; i < 60 * 5 && first < 0; i++) {
		s->p[1].hp = s->p[0].hp = 100;
		bs_step(s);
		if (s->p[0].shots) first = i;
	}
	printf("  first round at the spawn-killer after %.2f s\n", first / 60.0);
	CHECK(first >= 0 && first < 60 * 3);
	bs_free(s);
}

/* CROWDS. Six of a team on a narrow way (a ramp one voxel wide, a voxel
 * over the ground) in a file, an enemy ahead on it: they spread so that
 * two or more have a clear shot within 3 s. Six told to hold one place
 * on open ground: none stands in another for long. */
static void test_crowds(void)
{
	bs_sim *s = game();
	int i, k, j, clear_at = -1, inside = 0, last = 0;

	printf("crowds: a file meeting a man spreads to shoot; six for one place stand side by side\n");
	bs_box(s, 200, 256, G - 1, 260, 256, G - 1, 1);
	bs_start(s);
	for (k = 0; k < 6; k++)
		bs_add(s, 2 + k, 1, 1, 6, BL_GUN_RIFLE, 40u + (uint32_t)k, 220.5f + (float)k * 1.2f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 250.5f, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\npick every=1\n\toption none always\n\t\tdo hold self 60\n");
	for (i = 0; i < 60 * 6; i++) {
		int n = 0;

		s->p[1].hp = 100;
		bs_step(s);
		for (k = 2; k < 8; k++) {
			int blocked = 0;

			for (j = 2; j < 8; j++)
				if (j != k && in_line(s, k, j, 1, 0.75f)) blocked = 1;
			n += !blocked;
		}
		if (n >= 2 && clear_at < 0) clear_at = i;
	}
	printf("  two or more with a clear shot after %.1f s\n", clear_at / 60.0);
	CHECK(clear_at >= 0 && clear_at < 60 * 3);
	bs_free(s);

	s = game();
	bs_start(s);
	for (k = 0; k < 6; k++)
		bs_add(s, 2 + k, 1, 1, 6, BL_GUN_RIFLE, 60u + (uint32_t)k, 225.5f + (float)(k % 3) * 2.0f, 250.5f + (float)(k / 3) * 2.0f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "place.post=230.5 256.5 37.75");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\npick every=1\n\toption none always\n\t\tdo hold @post 60\n");
	for (i = 0; i < 60 * 15; i++) {
		int n = 0;

		bs_step(s);
		for (k = 2; k < 8; k++)
			for (j = k + 1; j < 8; j++) {
				float dx = s->p[k].body.pos.x - s->p[j].body.pos.x, dy = s->p[k].body.pos.y - s->p[j].body.pos.y;

				if (dx * dx + dy * dy < 0.9f * 0.9f && fabsf(s->p[k].body.pos.z - s->p[j].body.pos.z) < 1.5f) n++;
			}
		if (i >= 60 * 10) inside += n;
		last = n;
	}
	printf("  pairs in one another over the last 5 s: %d tick-pairs; at the end %d\n", inside, last);
	CHECK(last == 0);
	CHECK(inside < 60);
	bs_free(s);
}

static void test_investigate(void)
{
	bs_sim *s = game();
	bl_vec3 at;
	float d0, d1;
	int doing;

	printf("a shot heard is investigated\n");
	bs_box(s, 195, 240, G - 5, 195, 272, G - 1, 1);    /* he is behind a wall, behind the bot */
	bs_start(s);
	bs_add(s, 0, 1, 1, 9, BL_GUN_RIFLE, seed_with(BC_T_CURIOSITY, 1.2f, 3.0f, 100), 220.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 190.5f, 250.5f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tdm");
	bs_run(s, 0.3);
	at.x = 190.5f; at.y = 250.5f; at.z = (float)G - 2.25f;
	d0 = bs_dist(s, 0, 1);
	bs_sound(s, 1, at, BL_S_SHOT);              /* level 9 hears to 31.8; he is 30.6 away */
	doing = seen_doing(s, 0, "investigate", 3.0);
	d1 = d0;
	{
		int i;

		for (i = 0; i < 60 * 12; i++) {
			bs_step(s);
			if (bs_dist(s, 0, 1) < d1) d1 = bs_dist(s, 0, 1);
		}
	}
	printf("  %.1f away when heard, as near as %.1f within 15 s (round the wall); 'investigate' on %d of the first 180 ticks\n",
	       (double)d0, (double)d1, doing);
	CHECK(doing > 80);
	CHECK(d1 < 12.0f);
	bs_run(s, 20.0);                            /* and having found him round the wall, fights */
	CHECK(!s->p[1].alive || s->p[1].hp < 100);
	bs_free(s);

	/* a deaf level 1 at the same distance hears nothing and goes on */
	s = game();
	bs_start(s);
	bs_add(s, 0, 1, 1, 1, BL_GUN_RIFLE, 7, 220.5f, 256.5f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tdm");
	bs_run(s, 1.0);
	bs_sound(s, BL_NO_PLAYER, at, BL_S_SHOT);
	CHECK(seen_doing(s, 0, "investigate", 2.0) == 0);
	bs_free(s);
}

static void test_orders(void)
{
	bs_sim *s = game();
	bc_bot *b;
	float dx, dy;

	printf("an order is obeyed\n");
	bs_box(s, 250, 200, G - 5, 250, 300, G - 1, 1);    /* a long wall: the hunted man is unseen */
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 42, 220.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 262.5f, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tdm");
	bs_run(s, 0.5);
	b = bc_engine_bot(s->e, 0);
	/* GOTO, away from where the game would take it */
	bs_order(s, 0, BL_O_GOTO, 205.5f, 290.5f, (float)G - 2.25f, BL_NO_PLAYER, 0.0f);
	bs_run(s, 1.6);                             /* the tree chooses again within its 1.5 s */
	CHECK(seen_doing(s, 0, "obey", 0.5) == 30);
	{
		float best = 1e9f;
		int i;

		for (i = 0; i < 60 * 10 && b->order.order != BL_O_NONE; i++) {
			bs_step(s);
			dx = s->p[0].body.pos.x - 205.5f; dy = s->p[0].body.pos.y - 290.5f;
			if (dx * dx + dy * dy < best) best = dx * dx + dy * dy;
		}
		printf("  goto: got to %.1f from the place, %.1f s after the order\n", (double)sqrtf(best), 2.1 + i / 60.0);
		CHECK(best < 2.0f * 2.0f);
		CHECK(b->order.order == BL_O_NONE);     /* done on arriving */
	}
	/* HOLD for 8 s: goes back, stays, then is its own again */
	bs_run(s, 2.0);
	bs_order(s, 0, BL_O_HOLD, 205.5f, 290.5f, (float)G - 2.25f, BL_NO_PLAYER, 8.0f);
	bs_run(s, 7.0);
	dx = s->p[0].body.pos.x - 205.5f; dy = s->p[0].body.pos.y - 290.5f;
	CHECK(dx * dx + dy * dy < 3.0f * 3.0f && b->order.order == BL_O_HOLD);
	CHECK((s->intents[0].keys & 15) == 0);      /* standing there */
	bs_run(s, 3.0);
	CHECK(seen_doing(s, 0, "obey", 1.0) == 0);
	/* HUNT: a man it cannot see, and is told of */
	bs_order(s, 0, BL_O_HUNT, 0, 0, 0, 1, 0.0f);
	bs_run(s, 40.0);
	printf("  hunt: the man is %s, %d shots\n", s->p[1].alive ? "alive" : "dead", s->p[0].shots);
	CHECK(!s->p[1].alive);
	bs_free(s);
}

static void test_follow_and_retreat(void)
{
	bs_sim *s = game();
	bl_vec3 e0, me;
	int i, hidden = 0;

	printf("follow, retreat\n");
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 9, 220.5f, 256.5f, 1, 0);
	bs_add(s, 2, 0, 1, 5, BL_GUN_RIFLE, 2, 224.5f, 250.5f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\ndo follow mate\n");
	s->p[2].script_keys = BL_K_FORWARD;         /* the mate walks east for 5 s, then stops */
	bs_run(s, 5.0);
	s->p[2].script_keys = 0;
	bs_run(s, 4.0);
	printf("  follow: mate went %.0f voxels; the bot is %.1f from him\n",
	       (double)(s->p[2].body.pos.x - 224.5f), (double)bs_dist(s, 0, 2));
	CHECK(s->p[2].body.pos.x > 250.0f);
	CHECK(bs_dist(s, 0, 2) < 6.0f);
	CHECK(s->p[0].stuck_events == 0);
	bs_free(s);

	s = game();
	bs_box(s, 214, 250, G - 4, 214, 262, G - 1, 1);    /* cover, behind the bot */
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 9, 220.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 250.5f, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo retreat\n\tdo hold self 60\n");
	for (i = 0; i < 60 * 8; i++) {
		bs_step(s);
		e0.x = s->p[1].body.pos.x; e0.y = s->p[1].body.pos.y; e0.z = s->p[1].body.pos.z;
		me.x = s->p[0].body.pos.x; me.y = s->p[0].body.pos.y; me.z = s->p[0].body.pos.z;
		hidden = !bc_sight_body(s->truth, e0, me, 0);
		if (hidden && i > 60) break;
	}
	printf("  retreat: out of his sight after %.1f s, at %.1f %.1f, %d shots fired on the way\n", i / 60.0,
	       (double)me.x, (double)me.y, s->p[0].shots);
	CHECK(hidden);
	CHECK(s->p[0].shots == 0);
	bs_free(s);
}

static void test_grenade(void)
{
	bs_sim *s = game();
	bl_vec3 from, to, vel, burst, at;
	float flight;
	int i, k;

	printf("grenades\n");
	/* the arc, on its own */
	from.x = 100.5f; from.y = 100.5f; from.z = 30.0f;
	to = from; to.x += 20.0f; to.z += 2.0f;
	CHECK(bc_grenade_arc(from, to, 0, &vel, &flight) && flight > 0.5f && flight < 1.0f);
	at = bc_grenade_fly(NULL, from, vel, flight + 1.0f / 60.0f);
	CHECK(fabsf(at.x - to.x) < 1.0f && fabsf(at.z - to.z) < 1.0f);
	CHECK(bc_grenade_arc(from, to, 1, &vel, &flight) && flight > 1.5f);    /* the lob */
	to.x = from.x + 40.0f;
	CHECK(!bc_grenade_arc(from, to, 0, &vel, &flight));                    /* 32 is as far as it goes */
	to.x = from.x + 0.2f;
	CHECK(!bc_grenade_arc(from, to, 0, &vel, &flight));
	/* damage: 4096 / d^2, nothing through a wall */
	to = from; to.x += 8.0f;
	CHECK(fabsf(bc_grenade_damage(NULL, from, to) - 64.0f) < 0.01f);
	to.x = from.x + 20.0f;
	CHECK(bc_grenade_damage(NULL, from, to) == 0.0f);

	bs_start(s);
	bs_add(s, 0, 1, 1, 9, BL_GUN_RIFLE, 3, 220.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 242.5f, 255.5f, -1, 0);
	bs_add(s, 3, 0, 2, 5, BL_GUN_RIFLE, 1, 243.5f, 258.5f, -1, 0);     /* two together, 22 away */
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo throw_grenade\n\tdo hold self 2\n");
	CHECK(bc_grenade_plan(s->truth, s->w.players[0].pos, s->w.players[1].pos, &vel, &flight, &burst) ||
	      s->w.players[0].state != BL_ALIVE);
	for (i = 0; i < 60 * 8 && s->nades_thrown == 0; i++)
		bs_step(s);
	bs_run(s, 3.5);
	printf("  thrown after %.1f s; they have %d and %d left, the thrower %d\n", i / 60.0, s->p[1].hp, s->p[3].hp,
	       s->p[0].hp);
	CHECK(s->nades_thrown >= 1);
	CHECK(s->p[1].hp < 100 || s->p[3].hp < 100);
	CHECK(s->p[0].hp == 100);
	CHECK(s->p[0].grenades == 3 - s->nades_thrown);
	bs_free(s);

	/* NOT WHERE ITS CRATER DROPS A TEAM-MATE: thrown at a spot on the ground,
	 * a man of its own on a pillar just behind it -- the server's blast hurts
	 * no team-mate, but its 3x3x3 takes the pillar's foot, and he comes down
	 * with it. Without him there, it is thrown. */
	for (k = 0; k < 2; k++) {
		int up;

		s = game();
		bs_box(s, 241, 256, G - 8, 241, 256, G - 1, 1);
		bs_start(s);
		bs_add(s, 0, 1, 1, 10, BL_GUN_RIFLE, 3, 220.5f, 256.5f, 1, 0);
		if (k == 0) {
			bs_add(s, 2, 0, 1, 5, BL_GUN_RIFLE, 7, 241.5f, 256.5f, -1, 0);
			s->p[2].body.pos.z = (float)(G - 8) - 2.25f;               /* on its top */
		}
		bs_set(s, BL_NO_PLAYER, "place.spot=240.5 256.5 39.9");
		bs_set(s, BL_NO_PLAYER, "tree=tree t:\ndo hold self 2\n");
		bs_run(s, 1.0);                                                     /* all of them on their feet */
		bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo throw_grenade @spot\n\tdo hold self 2\n");
		bs_run(s, 8.0);
		up = k == 0 && bc_body_feet(&s->p[2].body) < (float)(G - 8) + 0.5f;
		printf("  at a spot, a pillar behind it, %s: %d thrown, the pillar's foot %s%s\n", k == 0 ? "a team-mate on it" : "nobody on it",
		       s->nades_thrown, bc_map_solid(s->truth, 241, 256, G - 1) ? "stands" : "gone", k == 0 ? (up ? ", he is up there" : ", he fell") : "");
		if (k == 0) CHECK(s->nades_thrown == 0 && up);
		else CHECK(s->nades_thrown >= 1 && !bc_map_solid(s->truth, 241, 256, G - 1));
		bs_free(s);
	}

	/* one thrown AT a bot is run from */
	s = game();
	bs_start(s);
	bs_add(s, 0, 1, 1, 9, BL_GUN_RIFLE, 3, 220.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 320.5f, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tdm");
	bs_set(s, BL_NO_PLAYER, "sight=40");
	bs_run(s, 1.0);
	{
		bl_ev_grenade g;

		memset(&g, 0, sizeof g);
		g.pos.x = s->p[0].body.pos.x + 1.0f; g.pos.y = s->p[0].body.pos.y; g.pos.z = (float)G - 1.0f;
		g.fuse = 2.5f;
		bs_push(s, BL_EV_GRENADE, 1, &g, sizeof g);
		from = g.pos;
	}
	CHECK(seen_doing(s, 0, "evade", 2.4) > 30);
	{
		float dx = s->p[0].body.pos.x - from.x, dy = s->p[0].body.pos.y - from.y;

		printf("  evade: %.1f from where it lay when it burst\n", (double)sqrtf(dx * dx + dy * dy));
		CHECK(dx * dx + dy * dy > 10.0f * 10.0f);
	}
	bs_free(s);
}

/* AN EVADE'S WAY IS ONE ITS FLOOR OFFERS (bc_do_evade): a man on a beam one
 * wide, or on a stair one wide (a voxel up every two), a grenade on it a
 * little off his line. The way straight away from it and the two square
 * to that are off the floor (bc_walk_safe refuses them), and he stood by
 * the grenade (28 of 32); the ways along the floor, up or down, still gain
 * him distance, and he takes the one that gains most, looking the way he
 * runs -- up a stair walked, not run: a body running does not climb, and
 * stood against the step. */
static float floor_at(int stair, float x, int bz)
{
	if (x < 200.0f || x >= (stair ? 220.0f : 232.0f))
		return (float)G;
	return (float)(stair ? bz - (int)(x - 200.0f) / 2 : bz);
}

static void test_evade_way_on_floor(void)
{
	static const float OFF[][2] = { { 0.3f, 0.4f }, { 0.3f, -0.4f }, { -0.3f, 0.4f }, { -0.3f, -0.4f }, { 0.8f, 0.4f }, { -0.8f, -0.4f }, { 0.1f, 0.45f }, { 1.2f, -0.3f } };
	static const float AT[] = { 205.5f, 215.5f }, STAIR[] = { 205.5f, 212.5f };
	int o, a, st, fell = 0, stood = 0, runs = 0, bz = G - 20;
	float far = 0.0f;

	printf("an evade's way is one its floor offers: a grenade beside a man on a beam or a stair one wide\n");
	for (st = 0; st < 2; st++)
		for (o = 0; o < 8; o++)
			for (a = 0; a < 2; a++) {
				bs_sim *s = game();
				bl_ev_grenade g;
				bl_vec3 burst, at;
				float dx, dy, d, dmg;
				int i, k, down = 0, z = st ? bz - 4 : bz;

				if (!st) {
					bs_box(s, 200, 256, bz, 230, 256, bz, 1);
					bs_box(s, 231, 256, bz, 231, 256, G - 1, 1);
				} else
					for (k = 0; k < 20; k++)     /* a voxel higher every two east */
						bs_box(s, 200 + k, 256, bz - k / 2, 200 + k, 256, G - 1, 1);
				bs_start(s);
				bs_add(s, 0, 1, 1, 9, BL_GUN_RIFLE, 7u + (uint32_t)(st * 16 + o * 2 + a), st ? STAIR[a] : AT[a], 256.5f, 1, 0);
				if (st)
					z = bz - (int)(s->p[0].body.pos.x - 200.0f) / 2;
				s->p[0].body.pos.z = (float)z - 2.25f;
				bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 320.5f, 300.5f, -1, 0);
				bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo evade\n\tdo hold self 1\n");
				bs_run(s, 0.5);
				memset(&g, 0, sizeof g);
				g.pos.x = s->p[0].body.pos.x + OFF[o][0]; g.pos.y = s->p[0].body.pos.y + OFF[o][1]; g.pos.z = (float)z - (st ? 2.0f : 1.0f);
				g.fuse = 2.5f;
				bs_push(s, BL_EV_GRENADE, 1, &g, sizeof g);
				burst.x = g.pos.x; burst.y = g.pos.y; burst.z = g.pos.z;
				for (i = 0; i < 150; i++) {
					bs_step(s);
					if (s->e->nnades > 0 && s->e->nades[0].valid)
						burst = s->e->nades[0].burst;
					down |= bc_body_feet(&s->p[0].body) > floor_at(st, s->p[0].body.pos.x, bz) + 1.5f || !s->p[0].alive;
				}
				dx = s->p[0].body.pos.x - burst.x; dy = s->p[0].body.pos.y - burst.y;
				d = sqrtf(dx * dx + dy * dy);
				at.x = s->p[0].body.pos.x; at.y = s->p[0].body.pos.y; at.z = s->p[0].body.pos.z;
				dmg = bc_grenade_damage(s->e->map, burst, at);
				runs++; fell += down; stood += !down && dmg >= 25.0f && d < 2.5f; far += d;
				bs_free(s);
			}
	printf("  %d runs: fell %d, stood by it (within 2.5 as it bursts, and it hurts him) %d; %.1f from it on average\n", runs, fell, stood, far / (float)runs);
	CHECK(fell == 0);
	CHECK(stood == 0);
}

/* A JUMP TAKEN IS FINISHED (babel, 2026-12-09: men in the air on a route's
 * jump whose tree chose something else meanwhile -- a hold, a crouch, a
 * part -- let go of the keys the jump steers by in the air, came down short
 * and fell off stairs that were still there). A gap two wide over a pit;
 * the moment the bot leaves the ground on its jump across, its tree says
 * crouch where it stands. It lands on the far side all the same. */
static void test_jump_finished(void)
{
	bs_sim *s = game();
	int i, jumped = -1, fell = 0;

	printf("a jump taken is finished, whatever the tree says in the air\n");
	bs_box(s, 210, 230, G, 213, 280, G + 15, 0);        /* the pit, two wide, deep */
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, 204.5f, 256.5f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "place.far=217.5 256.5 37.75");
	bs_set(s, 0, "tree=tree t:\npick every=0.1 noise=0\n\toption none fact stop x2\n\t\tdo crouch 3\n\toption none always\n\t\tdo go_to @far 1\n");
	for (i = 0; i < 60 * 12; i++) {
		bs_step(s);
		if (jumped < 0 && s->p[0].body.airborne && s->p[0].body.pos.x > 207.0f) {
			jumped = i;
			bs_set(s, BL_NO_PLAYER, "fact.stop=1");
		}
		fell |= bc_body_feet(&s->p[0].body) > (float)G + 1.0f;
	}
	printf("  jumped at %.2f s; %s, at x %.1f\n", jumped / 60.0, fell ? "in the pit" : "across", s->p[0].body.pos.x);
	CHECK(jumped >= 0);
	CHECK(!fell && s->p[0].body.pos.x > 212.0f);
	bs_free(s);
}

/* AT ITS GOAL, CROUCHED (2026-12-03, babel: a builder crouched beside the
 * stair's steps, no room to stand up, at the stand he puts the next part
 * from: an eye 0.9 lower read as a floor one off, so he was "not there",
 * planned a route of nothing, was there, was not... for 97 s, the time he is
 * given at a stand begun again each time, and the part claimed). */
static void test_there_crouched(void)
{
	bs_sim *s = game();
	bc_bot *b;
	bl_vec3 here = { 220.5f, 256.5f, (float)G - 2.25f }, up = { 220.5f, 256.5f, (float)G - 3.25f };
	int there = 0, i;

	printf("an exact goal is reached crouched as well as standing\n");
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, 220.5f, 256.5f, 1, 0);
	bs_set(s, 0, "tree=tree t:\ndo crouch 60\n");
	bs_run(s, 2.0);
	CHECK(s->w.players[0].flags & BL_F_CROUCH);
	b = &s->e->bots[s->e->by_pid[0]];
	for (i = 0; i < 10; i++) there += bc_move_to_raw(b, here, 0.0f) == BC_MV_ARRIVED;
	printf("  there %d times of 10 asked\n", there);
	CHECK(there == 10);
	CHECK(bc_move_to_raw(b, up, 0.0f) != BC_MV_ARRIVED);    /* (and not a floor over it) */
	bs_free(s);
}

static void test_edits(void)
{
	bs_sim *s = game();
	const bc_engine_stats *st;
	int i, y, min_blocks = 50;

	printf("routes that dig and build\n");
	/* a wall right across the map: no way round */
	bs_box(s, 240, 0, G - 5, 241, 511, G - 1, 1);
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 8, 230.5f, 256.5f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\ndo go_to enemy_base\n");
	s->tent[1].x = 255.5f;
	bs_run(s, 12.0);
	CHECK(s->p[0].body.pos.x < 240.0f && s->edits == 0);   /* editing is off: it does not get through */
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	for (i = 0; i < 60 * 40 && s->p[0].body.pos.x < 250.0f; i++)
		bs_step(s);
	st = bc_engine_stats_get(s->e);
	printf("  dug through a two-thick wall in %.1f s: %d digs done, %d asked, %d refused\n", i / 60.0, s->edits,
	       (int)st->edits, s->refused);
	CHECK(s->p[0].body.pos.x >= 250.0f);
	CHECK(s->edits >= 4 && s->edits <= 12);
	CHECK(s->refused <= s->edits);              /* paced to the server's rate, mostly */
	CHECK(s->vis_refused == 0);                 /* nothing a player could not have dug from there */
	CHECK(s->into_self == 0);
	CHECK(s->p[0].tool == BL_TOOL_SPADE || s->p[0].tool == BL_TOOL_GUN);
	bs_free(s);

	/* a trench too wide to jump, right across: bridged */
	s = game();
	for (y = 0; y < 512; y++)
		bs_box(s, 240, y, G, 248, y, G + 5, 0);
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 8, 230.5f, 256.5f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\ndo go_to enemy_base\n");
	bs_set(s, BL_NO_PLAYER, "edit=build");
	s->tent[1].x = 258.5f;
	for (i = 0; i < 60 * 60 && s->p[0].body.pos.x < 252.0f; i++) {
		bs_step(s);
		if (s->p[0].blocks < min_blocks) min_blocks = s->p[0].blocks;
	}
	printf("  bridged a 9-wide trench in %.1f s: %d edits (%d of them lines), %d blocks spent, feet at %.1f (ground %d)\n", i / 60.0,
	       s->edits, s->lines, 50 - min_blocks, (double)bc_body_feet(&s->p[0].body), G);
	CHECK(s->p[0].body.pos.x >= 252.0f);
	CHECK(50 - min_blocks >= 3 && 50 - min_blocks <= 14);    /* the rest of the way it jumps */
	CHECK(bc_body_feet(&s->p[0].body) < (float)G + 0.5f);
	CHECK(s->vis_refused == 0);                 /* each block against a face it saw, from the edge */
	CHECK(s->into_self == 0);
	bs_free(s);

	/* the server refuses the digs (and says nothing): the bot learns and stops */
	s = game();
	bs_box(s, 240, 0, G - 5, 241, 511, G - 1, 1);
	s->prot = 1; s->px0 = 240; s->py0 = 0; s->px1 = 241; s->py1 = 511;
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 8, 230.5f, 256.5f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo go_to enemy_base\n\tdo roam\n");
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	s->tent[1].x = 255.5f;
	bs_run(s, 30.0);
	st = bc_engine_stats_get(s->e);
	printf("  refused wall: %d digs asked in 30 s, %d voxels learned protected\n", (int)st->edits,
	       (int)s->e->protect.n);
	CHECK(s->e->protect.n >= 1);
	CHECK(st->edits < 40);                      /* not hammering at it for ever */
	bs_free(s);
}

static void test_bridge_shot_out(void)
{
	bs_sim *s = game();
	const bc_engine_stats *st;
	float deepest = 0.0f;
	int i, y, x, shot = 0;
	uint32_t replans_before = 0;

	printf("a route across a bridge that is shot out is planned again\n");
	/* a trench 8 wide and 6 deep across the map, a bridge at y 256 and
	 * another far off at y 300 */
	for (y = 0; y < 512; y++)
		bs_box(s, 240, y, G, 247, y, G + 5, 0);
	for (x = 240; x <= 247; x++) {
		bc_map_set(s->truth, x, 256, G, 1);
		bc_map_set(s->truth, x, 300, G, 1);
		bc_map_set(s->truth, x, 301, G, 1);
	}
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 8, 222.5f, 256.5f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\ndo go_to enemy_base\n");
	s->tent[1].x = 262.5f;
	for (i = 0; i < 60 * 60; i++) {
		bs_step(s);
		if (!shot && s->p[0].body.pos.x > 234.0f) {
			/* both ends shot away: what is left hangs in the air and falls */
			replans_before = bc_engine_stats_get(s->e)->replans;
			bs_block(s, BL_NO_PLAYER, 240, 256, G, BL_B_DESTROY);
			bs_block(s, BL_NO_PLAYER, 247, 256, G, BL_B_DESTROY);
			shot = 1;
		}
		if (bc_body_feet(&s->p[0].body) > deepest) deepest = bc_body_feet(&s->p[0].body);
		if (s->p[0].body.pos.x > 258.0f) break;
	}
	st = bc_engine_stats_get(s->e);
	printf("  across by the other bridge after %.1f s; %d plans again; lowest the feet went %.1f (ground %d)\n",
	       i / 60.0, (int)(st->replans - replans_before), (double)deepest, G);
	CHECK(shot);
	CHECK(!bc_map_solid(s->truth, 243, 256, G));       /* the server's deck is gone ... */
	CHECK(!bc_map_solid(s->e->map, 243, 256, G));      /* ... and the engine's: it ran the collapse */
	CHECK(st->replans > replans_before);
	CHECK(s->p[0].body.pos.x > 258.0f);
	CHECK(deepest < (float)G + 1.0f);                  /* never in the trench */
	CHECK(s->p[0].stuck_events == 0);
	bs_free(s);
}

static void test_ping_once(void)
{
	bs_sim *s = game();
	int i;

	printf("a bot that spots enemies pings once, not every tick\n");
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, seed_with(BC_T_TEAMWORK, 2.0f, 3.0f, 1), 220.5f, 256.5f, 1, 0);
	bs_add(s, 2, 1, 1, 6, BL_GUN_RIFLE, seed_with(BC_T_TEAMWORK, 2.0f, 3.0f, 900), 220.5f, 262.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 270.5f, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tdm");
	for (i = 0; i < 60 * 12; i++) {
		s->p[1].hp = 100;
		bs_step(s);
	}
	printf("  two keen bots, one enemy in sight for 12 s: %d ping(s), \"%s\"\n", s->pings, s->last_ping);
	CHECK(s->pings == 1);
	CHECK(!strcmp(s->last_ping, "Enemy"));
	CHECK(s->refused == 0);
	bs_free(s);

	/* one that does not care for the team says nothing */
	s = game();
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, seed_with(BC_T_TEAMWORK, 0.2f, 0.35f, 1), 220.5f, 256.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 270.5f, 256.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tdm");
	for (i = 0; i < 60 * 3; i++) {
		s->p[1].hp = 100;
		bs_step(s);
	}
	printf("  a loner, the same 3 s: %d ping(s)\n", s->pings);
	CHECK(s->pings == 0);
	bs_free(s);

	/* an enemy call is of a man in sight: one behind a wall, that a
	 * team-mate sees and the board tells of, is not called by the bot
	 * that only knows of him (the owner: pings "where there are no
	 * enemies") */
	s = game();
	bs_box(s, 240, 240, G - 6, 240, 250, G - 1, 1);
	bs_start(s);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, seed_with(BC_T_TEAMWORK, 2.0f, 3.0f, 1), 230.5f, 245.5f, 1, 0);
	bs_add(s, 2, 1, 1, 6, BL_GUN_RIFLE, seed_with(BC_T_TEAMWORK, 2.0f, 3.0f, 900), 230.5f, 262.5f, 1, 0);
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 260.5f, 245.5f, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tseq\n\t\tdo ping enemy Enemy\n\t\twait 1\n\tdo hold self 1\n");
	bs_set(s, 2, "tree=tree t:\nselect\n\tdo hold self 60\n");      /* the one who sees says nothing */
	for (i = 0; i < 60 * 4; i++) {
		s->p[1].hp = 100;
		bs_step(s);
	}
	{
		bc_bot *b0 = (bc_bot *)bc_engine_bot(s->e, 0);
		bl_vec3 p;
		int knows = bc_place_of(b0, "enemy", &p) && !b0->senses.k[1].visible;

		printf("  told of a man behind a wall (knows of him, not in sight: %d): %d ping(s) of him\n", knows, s->ping_by[0]);
		CHECK(knows);
		CHECK(s->ping_by[0] == 0);
	}
	bs_free(s);
}

/* A number a word used to hard-code is its argument now, with the same
 * default (bot/DECISIONS.md): the default reads as before, the argument
 * changes the answer. */
static void test_word_args(void)
{
	static const char *const trees[2] = {
		"tree=tree t:\nselect\n\tseq\n\t\tif sniped\n\t\tdo hold self 30\n\tdo look_around\n",
		"tree=tree t:\nselect\n\tseq\n\t\tif sniped 30\n\t\tdo hold self 30\n\tdo look_around\n"
	};
	int k, held[2];

	printf("a word's argument where a number was\n");
	for (k = 0; k < 2; k++) {
		bs_sim *s = game();
		bl_vec3 from;

		bs_start(s);
		bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 9, 220.5f, 256.5f, 1, 0);
		bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 260.5f, 256.5f, -1, 0);
		bs_set(s, BL_NO_PLAYER, trees[k]);
		bs_run(s, 0.5);
		from.x = s->p[1].body.pos.x; from.y = s->p[1].body.pos.y; from.z = s->p[1].body.pos.z;
		bs_hurt(s, 0, 10, 1, from, 0);
		held[k] = seen_doing(s, 0, "hold", 1.0);
		bs_free(s);
	}
	printf("  hit from 40 voxels: `if sniped` held %d of 60 ticks, `if sniped 30` %d\n", held[0], held[1]);
	CHECK(held[0] == 0);
	CHECK(held[1] > 30);

	{
		bs_sim *s = game();
		int i, first = -1, was = -1;
		char d[300];

		bs_start(s);
		bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 9, 220.5f, 256.5f, 1, 0);
		bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 250.5f, 256.5f, -1, 0);
		bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tseq\n\t\tdo retreat 2\n\t\tdo hold self 60\n\tdo hold self 60\n");
		for (i = 0; i < 60 * 6 && first < 0; i++) {
			bs_step(s);
			bc_engine_describe(s->e, 0, d, sizeof d);
			if (strstr(d, "retreat")) { if (was < 0) was = i; }
			else if (was >= 0) first = i - was;
		}
		printf("  `retreat 2` in sight of him: done after %.1f s\n", first / 60.0);
		CHECK(first >= 60 * 1 && first < 60 * 3);
		bs_free(s);
	}
}

/* a branch only the able take: `if level_at_least 8`; and the score
 * `level` leaning a pick by it */
static void test_level(void)
{
	static const int levels[2] = { 8, 3 };
	int k, held[2], leaned[2];

	printf("a branch for the able: if level_at_least 8\n");
	for (k = 0; k < 2; k++) {
		bs_sim *s = game();

		bs_start(s);
		bs_add(s, 0, 1, 1, levels[k], BL_GUN_RIFLE, 9, 220.5f, 256.5f, 1, 0);
		bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tseq\n\t\tif level_at_least 8\n\t\tdo hold self 30\n\tdo look_around\n");
		held[k] = seen_doing(s, 0, "hold", 1.0);
		bs_free(s);
		/* the score: 0 at level 1, 1 at 10 -- against an even 0.5 */
		s = game();
		bs_start(s);
		bs_add(s, 0, 1, 1, levels[k], BL_GUN_RIFLE, 9, 220.5f, 256.5f, 1, 0);
		bs_set(s, BL_NO_PLAYER, "tree=tree t:\npick every=1 noise=0\n\toption none level\n\t\tdo hold self 30\n\toption none always x0.5\n\t\tdo look_around\n");
		leaned[k] = seen_doing(s, 0, "hold", 1.0);
		bs_free(s);
	}
	printf("  level 8: held %d of 60 ticks; level 3: %d. The score against 0.5: level 8 held %d, level 3 %d\n",
	       held[0], held[1], leaned[0], leaned[1]);
	CHECK(held[0] > 30 && held[1] == 0);
	CHECK(leaned[0] > 30 && leaned[1] == 0);
}

int main(void)
{
	test_kill_standing();
	test_fire_discipline();
	test_fight_here();
	test_mate_in_line();
	test_crowds();
	test_fov_first();
	test_guard_on_its_floor();
	test_babel_spawn_look();
	test_investigate();
	test_orders();
	test_follow_and_retreat();
	test_grenade();
	test_jump_finished();
	test_evade_way_on_floor();
	test_there_crouched();
	test_edits();
	test_bridge_shot_out();
	test_ping_once();
	test_word_args();
	test_level();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
