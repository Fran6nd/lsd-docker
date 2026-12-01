/* ctf_test.c -- capture the flag on the simulated server: brain_sim.h with
 * lsd/scripts/ctf.lua's rules for the two intels (see its header), the
 * tree trees/ctf.bt. */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 40 };
static const float EYE = (float)G - 2.25f;

/* a longer field for a whole game: the bases 150 apart, walls all over it */
static bs_sim *big_pitch(int max_bots)
{
	bs_sim *s = bs_new(G, max_bots);
	int i;

	s->have_tents = 1;
	s->tent[0].x = 180.5f; s->tent[0].y = 256.5f; s->tent[0].z = EYE;
	s->tent[1].x = 330.5f; s->tent[1].y = 256.5f; s->tent[1].z = EYE;
	/* a town of walls: nobody sees far, as on a real map */
	for (i = 0; i < 11 * 13; i++) {
		int gx = i % 11, gy = i / 11, h = (gx * 7 + gy * 13 + gx * gy) % 5;
		int x = 192 + gx * 13 + h, y = 176 + gy * 13 + (h * 3) % 5;

		if ((gx + gy) % 2) bs_box(s, x, y, G - 4, x, y + 7, G - 1, 1);
		else bs_box(s, x, y, G - 4, x + 7, y, G - 1, 1);
	}
	bs_ctf(s, 172, 262, 178, 268, 332, 244, 338, 250);
	return s;
}

/* a field with walls, a base at each end, each intel beside its base */
static bs_sim *pitch(int max_bots, int walls)
{
	bs_sim *s = bs_new(G, max_bots);
	int i;

	s->have_tents = 1;
	s->tent[0].x = 205.5f; s->tent[0].y = 256.5f; s->tent[0].z = EYE;
	s->tent[1].x = 295.5f; s->tent[1].y = 256.5f; s->tent[1].z = EYE;
	for (i = 0; walls && i < 6; i++) {
		int x = 225 + i * 10, y = 236 + ((i * 17) % 40);

		bs_box(s, x, y, G - 4, x + 1, y + 6, G - 1, 1);
	}
	bs_ctf(s, 198, 264, 204, 270, 296, 242, 302, 248);
	return s;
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

typedef struct tally { char name[16][32]; int n[16], count; } tally;

static void tally_add(tally *t, const char *leaf)
{
	int i;

	for (i = 0; i < t->count && strcmp(t->name[i], leaf); i++)
		;
	if (i == t->count) {
		if (t->count == 16) return;
		snprintf(t->name[t->count++], sizeof t->name[0], "%s", leaf);
	}
	t->n[i]++;
}

static int tally_of(const tally *t, const char *leaf)
{
	int i;

	for (i = 0; i < t->count; i++)
		if (!strcmp(t->name[i], leaf)) return t->n[i];
	return 0;
}

static void tally_print(const tally *t, const char *lead)
{
	char line[500] = "";
	int i;

	for (i = 0; i < t->count; i++)
		snprintf(line + strlen(line), sizeof line - strlen(line), "%s %d  ", t->name[i][0] ? t->name[i] : "(none)", t->n[i]);
	printf("%s%s\n", lead, line);
}

static void teams(bs_sim *s, int per_team, uint32_t seed)
{
	int i;

	for (i = 0; i < per_team; i++) {
		float y = 256.5f - 2.5f * (float)per_team + 5.0f * (float)i;

		bs_add(s, i, 1, 1, 3 + (i * 3) % 7, i % 3, seed + (uint32_t)i * 7919u, 207.5f + (float)(i % 3) * 2.0f, y, 1, 0);
		bs_add(s, 100 + i, 1, 2, 3 + (i * 5) % 7, (i + 1) % 3, seed + 500u + (uint32_t)i * 104729u,
		       293.5f - (float)(i % 3) * 2.0f, y, -1, 0);
	}
	bs_set(s, BL_NO_PLAYER, "tree=ctf");
}

/* ---------------------------------------------------------------------- */

static void test_lone_capture(void)
{
	bs_sim *s = pitch(4, 1);
	char leaf[64];
	int i, picked = -1, capped = -1, carried_leaf = 0, carried = 0;

	printf("a lone bot fetches the intel and captures\n");
	bs_start(s);
	{
		/* one keen on the game: a careful one alone would as soon guard */
		uint32_t seed;

		for (seed = 41; seed < 20000; seed++) {
			bc_persona p;
			bc_rng r;

			bc_rng_seed(&r, seed, 0x70657273);
			bc_persona_roll(&p, &r, NULL, 5);
			if (p.trait[BC_T_OBJECTIVE] > 1.6f && p.trait[BC_T_CAUTION] < 0.8f) break;
		}
		bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, seed, 207.5f, 256.5f, 1, 0);
	}
	bs_set(s, BL_NO_PLAYER, "tree=ctf");
	for (i = 0; i < 60 * 60 && capped < 0; i++) {
		bs_step(s);
		if (picked < 0 && s->intel_holder[1] == 0) picked = i;
		if (s->intel_holder[1] == 0) {
			leaf_of(s, 0, leaf, sizeof leaf);
			carried++;
			carried_leaf += !strcmp(leaf, "carry_home");
		}
		if (s->caps[1] > 0) capped = i;
	}
	printf("  picked up after %.1f s, captured after %.1f s; 'carry_home' on %d of the %d ticks it carried; score %d-%d\n",
	       picked / 60.0, capped / 60.0, carried_leaf, carried, s->caps[1], s->caps[2]);
	CHECK(picked > 0 && capped > picked);
	CHECK(carried_leaf * 10 >= carried * 9);
	CHECK(s->p[0].stuck_events == 0);
	/* and it goes again: the intel is somewhere else in its zone now */
	bs_run(s, 40.0);
	CHECK(s->caps[1] >= 2);
	bs_free(s);
}

/* SIX A SIDE, to a first capture. A seed's match (its bots' characters)
 * is chaos: any change that moves a body moves who meets whom, and the
 * same seed plays out differently from one compiler to the next (Mac
 * clang and Alpine gcc). One seed, or two of three, says little; so
 * GAMES matches, and a share of them must capture within 8 minutes. The
 * share is set from what was measured (see SIX_CAPTURES below); what the
 * men do (the tallies, where they stand, stuck) is read over all of them. */
enum { GAMES = 16 };
/* Measured 2026-11-26 on seeds 0 to 31, with the aim on a crouched man's
 * body and lib_bot's judge on the server's body: a capture within 8
 * minutes in 24 of 32 matches built by Mac clang, 26 of 32 by Alpine gcc
 * (before the aim and judge changes: 29 and 26). The bar takes p = 0.70,
 * under both, and asks the count GAMES matches reach but for 1% of draws
 * (binomial): fewer than 7 of 16 comes 0.7% of the time. A tree that no
 * longer goes for the intel makes 0 or 1. */
#define SIX_MEASURED "24/32 Mac, 26/32 Alpine"
enum { SIX_CAPTURES = 7 };

typedef struct six_tally {
	tally before, during;
	int went, guarded, samples, stuck;
	double worst;
} six_tally;

/* one match, to its first capture or the cap: 1 if it came */
static int six_a_side(uint32_t seed, six_tally *g)
{
	bs_sim *s = big_pitch(12);
	char leaf[64];
	int i, k, first = -1;
	uint32_t seed0 = getenv("CTF_SEED") ? (uint32_t)atoi(getenv("CTF_SEED")) + seed : seed;

	bs_start(s);
	s->respawn = 6.0;
	for (i = 0; i < 6; i++) {
		bs_add(s, i, 1, 1, 3 + (i * 3) % 7, i % 3, 3131u + seed0 + (uint32_t)i * 7919u, 182.5f + (float)(i % 3) * 2.0f, 244.5f + 5.0f * (float)i, 1, 0);
		bs_add(s, 100 + i, 1, 2, 3 + (i * 5) % 7, (i + 1) % 3, 3631u + (uint32_t)i * 104729u, 328.5f - (float)(i % 3) * 2.0f, 244.5f + 5.0f * (float)i, -1, 0);
	}
	bs_set(s, BL_NO_PLAYER, "tree=ctf");
	for (k = 0; k < 60 * 480 && first < 0; k++) {
		bs_step(s);
		if (k % 60 == 30)
			for (i = 0; i < 6; i++) {
				if (!s->p[i].alive) continue;
				leaf_of(s, i, leaf, sizeof leaf);
				tally_add(&g->before, leaf);
				g->samples++;
				/* where it is: on its own third of the field, or on theirs */
				g->guarded += s->p[i].body.pos.x < 230.0f;
				g->went += s->p[i].body.pos.x > 280.0f;
			}
		if (k % 30 == 0)
			for (i = 0; i < 6; i++) {
				int mine = i, t = 1;

				for (t = 1; t <= 2; t++, mine = 100 + i) {
					int h = s->intel_holder[2 - t];

					/* a team whose man carries: what the others are at */
					if (h < 0 || s->p[h].team != t || h == mine || !s->p[mine].alive) continue;
					leaf_of(s, mine, leaf, sizeof leaf);
					tally_add(&g->during, leaf);
				}
			}
		if (s->caps[1] + s->caps[2] > 0) first = k;
	}
	for (i = 0; i < BL_MAX_PLAYERS; i++)
		if (s->p[i].used && s->p[i].bot) {
			g->stuck += s->p[i].stuck_events;
			if (s->p[i].worst_hold > g->worst) g->worst = s->p[i].worst_hold;
		}
	printf("  seed %2u: %s %3.0f s (%d-%d); pickups %d and %d, drops %d; kills %d-%d; goals dropped %u\n",
	       (unsigned)seed0, first >= 0 ? "first capture after" : "NO capture in      ", (first >= 0 ? first : k) / 60.0,
	       s->caps[1], s->caps[2], s->pickups[1], s->pickups[2], s->drops, s->kills[1], s->kills[2],
	       (unsigned)bc_engine_stats_get(s->e)->stuck_resets);
	bs_free(s);
	return first >= 0;
}

static void test_six_a_side(void)
{
	six_tally g;
	int seed, captured = 0;

	printf("6 against 6 to a first capture, %d matches\n", GAMES);
	memset(&g, 0, sizeof g);
	for (seed = 0; seed < GAMES; seed++)
		captured += six_a_side((uint32_t)seed, &g);
	tally_print(&g.before, "  team 1, once a second: ");
	tally_print(&g.during, "  the carrier's team-mates while it is carried (twice a second): ");
	printf("  team 1's men were on their own third of the field %d%% of the time, on the other team's %d%%\n",
	       g.samples ? 100 * g.guarded / g.samples : 0, g.samples ? 100 * g.went / g.samples : 0);
	printf("  a capture in %d of %d matches (at least %d: %s); stuck %d, longest hold %.1f s\n",
	       captured, GAMES, SIX_CAPTURES, SIX_MEASURED, g.stuck, g.worst);
	CHECK(captured >= SIX_CAPTURES);
	CHECK(g.went * 50 >= g.samples && g.guarded * 8 >= g.samples);      /* some go (2% of the time or more on their third: few get that far), some stay */
	CHECK(tally_of(&g.during, "escort") * 12 >= g.during.n[0] + g.during.n[1] + g.during.n[2] + g.during.n[3] + g.during.n[4] + g.during.n[5] + g.during.n[6] + g.during.n[7]);
	CHECK(g.stuck == 0 && g.worst < 3.0);
}

/* PEACE: the server tells the engine two things while the players have
 * voted it -- `fire=hold` (the rule: no trigger is pulled) and `fact.peace`
 * (what the trees read: no fights, no grenades; the game goes on). With
 * both nobody fires a shot though the teams are about, the intel is still
 * taken; both forgotten, the war is back. */
static int shots_of(bs_sim *s)
{
	int i, n = 0;

	for (i = 0; i < BL_MAX_PLAYERS; i++) n += s->p[i].used && s->p[i].bot ? s->p[i].shots : 0;
	return n;
}

static void test_peace(void)
{
	bs_sim *s = big_pitch(8);
	int war, at_peace, after, pick0, kills0;

	printf("peace: no shot while it lasts, the war back when it ends\n");
	bs_start(s);
	s->respawn = 4.0;
	teams(s, 4, 777);
	bs_run(s, 120.0);
	war = shots_of(s);
	bs_set(s, BL_NO_PLAYER, "fire=hold");
	bs_set(s, BL_NO_PLAYER, "fact.peace=1");
	bs_run(s, 3.0);                                   /* a pick looks again every second */
	at_peace = shots_of(s);
	pick0 = s->pickups[1] + s->pickups[2];
	kills0 = s->kills[1] + s->kills[2];
	bs_run(s, 120.0);
	after = shots_of(s);
	printf("  120 s of war: %d shots; 120 s at peace: %d shots, %d kills, intel taken %d times\n",
	       war, after - at_peace, s->kills[1] + s->kills[2] - kills0, s->pickups[1] + s->pickups[2] - pick0);
	CHECK(war > 20);
	CHECK(after - at_peace == 0 && s->kills[1] + s->kills[2] == kills0);
	CHECK(s->pickups[1] + s->pickups[2] > pick0);
	bs_set(s, BL_NO_PLAYER, "fire=");
	bs_set(s, BL_NO_PLAYER, "fact.peace=");
	bs_run(s, 120.0);
	printf("  120 s after the peace: %d shots\n", shots_of(s) - after);
	CHECK(shots_of(s) - after > 20);
	bs_free(s);
}

/* The carrier and a man who does it no harm, off to one side of its way
 * home: it does not stop for him. */
static void test_carrier_runs(void)
{
	double secs[2];
	int shots[2], pass;

	printf("the carrier does not stop to duel\n");
	for (pass = 0; pass < 2; pass++) {
		bs_sim *s = pitch(4, 0);
		int i, capped = -1, from = -1, before = 0;

		bs_start(s);
		bs_add(s, 0, 1, 1, 6, BL_GUN_SMG, 41, 290.5f, 250.5f, -1, 0);
		if (pass) bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 250.5f, 236.5f, 0, 1);
		bs_set(s, BL_NO_PLAYER, "tree=ctf");
		/* a keen runner: that it goes for their intel at all is not the
		 * point here, nor left to its role's draw */
		bs_set(s, 0, "traits=objective:4");
		for (i = 0; i < 60 * 60 && capped < 0; i++) {
			if (pass) s->p[1].hp = 100;
			bs_step(s);
			if (from < 0 && s->intel_holder[1] == 0) { from = i; before = s->p[0].shots; }
			if (s->caps[1] > 0) capped = i;
		}
		secs[pass] = from >= 0 && capped >= 0 ? (capped - from) / 60.0 : -1.0;
		shots[pass] = s->p[0].shots - before;       /* while it carried */
		bs_free(s);
	}
	printf("  home in %.1f s with nobody about; in %.1f s with a man 20 off its line, %d rounds fired at him while it carried\n",
	       secs[0], secs[1], shots[1]);
	CHECK(shots[1] == 0);
	CHECK(secs[0] > 0.0 && secs[1] > 0.0);
	CHECK(secs[1] < secs[0] * 1.5 + 1.0);
}

static void test_thief(void)
{
	bs_sim *s = pitch(8, 0);
	char leaf[64];
	bl_vec3 start;
	float nearest_line = 1e9f;
	int i, k, hunters = 0, killed = -1, guards = 0, near_intel = 0, ahead = 0;

	printf("our intel is taken\n");
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "sight=25");                /* they know where he is; they do not see him yet */
	for (i = 0; i < 5; i++)
		bs_add(s, i, 1, 1, 5 + i % 3, i % 3, 880u + (uint32_t)i * 17u, 246.5f + 3.0f * (float)i, 226.5f + 2.0f * (float)i, 1, 0);
	/* the thief: a man walking off with it, slowly (he sneaks), for his base */
	s->intel[0].x = 215.5f; s->intel[0].y = 270.5f;
	bs_add(s, 100, 0, 2, 5, BL_GUN_RIFLE, 1, 215.5f, 271.5f, 1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=ctf");
	bs_run(s, 0.5);
	CHECK(s->intel_holder[0] == 100);
	start.x = s->p[100].body.pos.x; start.y = s->p[100].body.pos.y; start.z = 0.0f;
	{
		float dx = s->tent[1].x - start.x, dy = s->tent[1].y - start.y, l = sqrtf(dx * dx + dy * dy);

		s->p[100].ori.x = dx / l; s->p[100].ori.y = dy / l; s->p[100].ori.z = 0.0f;
	}
	s->p[100].script_keys = BL_K_FORWARD | BL_K_SNEAK;
	for (k = 0; k < 60 * 40 && killed < 0; k++) {
		bs_step(s);
		if (k == 90)
			for (i = 0; i < 5; i++) {
				leaf_of(s, i, leaf, sizeof leaf);
				hunters += !strcmp(leaf, "intercept") || !strcmp(leaf, "fight");
			}
		if (k == 60 * 3)
			for (i = 0; i < 5; i++) {
				/* headed for where he is going: a place ahead of him on his line */
				float tx = s->p[100].body.pos.x;
				const bc_bot *b = bc_engine_bot(s->e, i);

				if (b && b->mv.goal_set && (float)b->mv.goal.x > tx + 4.0f) ahead++;
			}
		for (i = 0; i < 5; i++) {
			float d = bs_dist(s, i, 100);

			if (d < nearest_line) nearest_line = d;
		}
		if (!s->p[100].alive) killed = k;
	}
	printf("  1.5 s after he took it %d of 5 are after him (at 3 s, %d of them heading for a place ahead of him); dead after %.1f s, %.0f from his base\n",
	       hunters, ahead, killed / 60.0, (double)(s->tent[1].x - s->p[100].body.pos.x));
	CHECK(hunters >= 2);
	CHECK(ahead >= 2);
	CHECK(killed > 0);
	CHECK(s->caps[2] == 0 && s->intel_holder[0] == -1);
	/* it lies where he fell; nobody of ours can pick it up: it is watched.
	 * Looked at once nobody of ours carries THEIR intel any more, 5 s on
	 * (40 s at most): one of ours took it during the hunt, and until he
	 * has scored with it the teamwork-minded escort him past the spot;
	 * then two stand over ours. (2026-11-25 this was a fixed 25 s; how
	 * long his run takes moves with anything that moves a body -- bodies
	 * stepping out of one another, 2026-11-26 -- and at 25 s he was still
	 * on his way) */
	for (k = 0; k < 60 * 40 && s->intel_holder[1] >= 0 && s->intel_holder[1] < 5; k++)
		bs_step(s);
	bs_run(s, 5.0);
	for (i = 0; i < 5; i++) {
		float dx = s->p[i].body.pos.x - s->intel[0].x, dy = s->p[i].body.pos.y - s->intel[0].y;

		leaf_of(s, i, leaf, sizeof leaf);
		guards += !strcmp(leaf, "guard");
		near_intel += s->p[i].alive && dx * dx + dy * dy < 12.0f * 12.0f;
	}
	printf("  once our carrier is home, 5 s on, the intel lies at %.0f %.0f: %d of 5 guard, %d within 12 of it\n", (double)s->intel[0].x,
	       (double)s->intel[0].y, guards, near_intel);
	CHECK(guards == 2 && near_intel >= 2);      /* two, whoever they are; the rest have a game to play */
	bs_free(s);
}

static void test_spread(void)
{
	bs_sim *s = pitch(4, 0);
	tally quiet[3], taken;
	char leaf[64];
	int k, g, i, shown = 0, big = 0;

	printf("200 characters, nothing in sight\n");
	memset(quiet, 0, sizeof quiet);
	memset(&taken, 0, sizeof taken);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "tree=ctf");
	bs_set(s, BL_NO_PLAYER, "sight=30");
	bs_add(s, 9, 0, 1, 5, 0, 1, 247.5f, 262.5f, 1, 0);     /* a team-mate (a person past HUMAN_NEAR: not the bot's leader) */
	for (k = 0; k < 200; k++) {
		bs_add(s, 0, 1, 1, 5, k % 3, 12000u + (uint32_t)k, 210.5f, 256.5f, 1, 0);
		bs_run(s, 1.0);
		leaf_of(s, 0, leaf, sizeof leaf);
		tally_add(&quiet[k % 3], leaf);
	}
	for (g = 0; g < 3; g++) {
		static const char *const gun[3] = { "rifle", "smg", "shotgun" };
		char lead[40];

		snprintf(lead, sizeof lead, "  %-8s", gun[g]);
		tally_print(&quiet[g], lead);
	}
	for (i = 0; i < quiet[0].count; i++) {
		int n = tally_of(&quiet[0], quiet[0].name[i]) + tally_of(&quiet[1], quiet[0].name[i]) +
		        tally_of(&quiet[2], quiet[0].name[i]);

		if (n >= 16) shown++;
		if (n > big) big = n;
	}
	CHECK(shown >= 3);                          /* three things each done by 8% or more */
	CHECK(big < 140);
	CHECK(tally_of(&quiet[0], "fetch") + tally_of(&quiet[1], "fetch") + tally_of(&quiet[2], "fetch") >= 40);
	CHECK(tally_of(&quiet[0], "guard") + tally_of(&quiet[1], "guard") + tally_of(&quiet[2], "guard") >= 15);     /* fewer since a mate stands by it already (unwatched) */
	CHECK(tally_of(&quiet[0], "flank") + tally_of(&quiet[1], "flank") + tally_of(&quiet[2], "flank") >= 20);
	/* ours taken: the split shifts to the thief */
	bs_add(s, 100, 0, 2, 5, 0, 1, 255.5f, 300.5f, 1, 0);
	s->intel_holder[0] = 100;
	for (k = 0; k < 200; k++) {
		bs_add(s, 0, 1, 1, 5, k % 3, 12000u + (uint32_t)k, 210.5f, 256.5f, 1, 0);
		bs_run(s, 1.0);
		leaf_of(s, 0, leaf, sizeof leaf);
		tally_add(&taken, leaf);
	}
	tally_print(&taken, "  ours taken: ");
	CHECK(tally_of(&taken, "intercept") >= 100);
	CHECK(tally_of(&taken, "intercept") < 200);     /* not everybody: somebody still goes for theirs */
	bs_free(s);
}

static void test_replay(void)
{
	bs_sim *s = pitch(8, 1), *r;
	int i, k, diff = 0;
	size_t at = 0;

	printf("ctf: a seed and a recorded world replay the same intents\n");
	bs_start(s);
	bs_rec_start(s, 60 * 30, 8);
	teams(s, 4, 99);
	bs_run(s, 30.0);
	r = pitch(8, 1);
	bs_start(r);
	for (i = 0; i < s->rec_n; i++) {
		int n = 0;

		while (at < s->rec_ev_end[i]) {
			const bl_record *rec = (const bl_record *)(const void *)(s->rec_ev + at);

			bc_engine_event(r->e, rec);
			at += (rec->size + 3u) & ~3u;
		}
		bc_engine_think(r->e, &s->rec_w[i], r->intents, 1.0f / 60.0f, s->budget);
		for (k = 0; k < BL_MAX_PLAYERS && n < 8; k++)
			if (s->p[k].used && s->p[k].bot) {
				diff += memcmp(&r->intents[k], &s->rec_out[(size_t)i * 8 + (size_t)n], sizeof(bl_intent)) != 0;
				n++;
			}
	}
	printf("  %d thinks, 8 bots, %d pickups: %d intents differ\n", s->rec_n, s->pickups[1] + s->pickups[2], diff);
	CHECK(diff == 0);
	bs_free(r);
	bs_free(s);
}

/* A pile of blocks on its own base, five high: on top, a carrier is out
 * of what the server counts (its eye 4 over the base at most). It digs
 * down to a floor that counts, and captures. (2026-11-25, the demo: a
 * carrier on such a pile at its tent "arrived", for good.) */
static void test_pile_on_the_base(void)
{
	bs_sim *s = pitch(4, 0);
	int i, tx = (int)floorf(s->tent[0].x), ty = (int)floorf(s->tent[0].y), cap = -1;

	printf("a pile of blocks on its base: the carrier digs down to where it counts\n");
	bs_box(s, tx - 3, ty - 3, G - 5, tx + 3, ty + 3, G - 1, 1);    /* over all the base's cylinder (3 across) */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "tree=ctf");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, (float)tx + 20.5f, (float)ty + 0.5f, -1, 0);
	s->intel_holder[1] = 0;
	for (i = 0; i < 60 * 60 && cap < 0; i++) {
		bs_step(s);
		if (s->caps[1] > 0) cap = i;
	}
	{
		int n = 0, x, y, z;

		for (x = tx - 3; x <= tx + 3; x++)
			for (y = ty - 3; y <= ty + 3; y++)
				for (z = G - 5; z < G; z++)
					n += bc_map_solid(s->truth, x, y, z);
		printf("  captured after %.1f s (the pile: %d blocks left of 245)\n", cap / 60.0, n);
	}
	CHECK(cap > 0);
	bs_free(s);
}

/* A man of theirs carries their intel home: two escort him, a side each,
 * not the whole team; and when he stops for good, nobody stands by him. */
static void test_escort_cap(void)
{
	bs_sim *s = pitch(12, 0);
	char leaf[64];
	int i, k, most = 0, after_stop = 0;

	printf("escorts: two a carrier, and none for a carrier who has stopped\n");
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "tree=ctf");
	for (k = 0; k < 8; k++)
		bs_add(s, k, 1, 1, 6, k % 3, 3000u + (uint32_t)k * 37u, 250.5f + (float)(k % 4) * 2.0f, 250.5f + (float)(k / 4) * 3.0f, -1, 0);
	bs_add(s, 100, 0, 1, 5, BL_GUN_RIFLE, 1, 280.5f, 256.5f, -1, 0);
	s->intel_holder[1] = 100;
	s->p[100].ori.x = -1; s->p[100].ori.y = 0;
	for (i = 0; i < 60 * 30; i++) {
		int n = 0;

		/* he walks home for 5 s, then stands out in the field, holding it */
		s->p[100].script_keys = i < 60 * 5 ? BL_K_FORWARD : 0;
		s->p[100].hp = 100;
		bs_step(s);
		if (i % 30) continue;
		for (k = 0; k < 8; k++) {
			leaf_of(s, k, leaf, sizeof leaf);
			n += !strcmp(leaf, "escort");
		}
		if (i < 60 * 5 && n > most) most = n;
		if (i > 60 * 12 && n > after_stop) after_stop = n;
	}
	printf("  8 of his team: at most %d escort him on his way; after he has stood 7 s or more: %d\n", most, after_stop);
	CHECK(most >= 1 && most <= 2);
	CHECK(after_stop == 0);
	bs_free(s);
}

int main(void)
{
	test_pile_on_the_base();
	test_escort_cap();
	test_lone_capture();
	test_six_a_side();
	test_carrier_runs();
	test_thief();
	test_spread();
	test_peace();
	test_replay();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
