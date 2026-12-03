/* babel_game_test.c -- babel played whole, as a gate: the bots get onto
 * the platform, take the intel, bring it home, break the other stair, and
 * none of them stands stale.
 *
 * Live (2026-12-01, the owner's demo): "nobody is picking the flag", "bots
 * are stale -- I want 0 percent stale bots"; and: "they must JUMP on the
 * platform" -- in babel nothing is built on the platform's layer round it,
 * so a stair ends a voxel under the platform beside the ring and the last
 * move is a step up onto it; "bots that can jump on the platform, if no
 * one is shooting at them and no visible enemies, go up about half the
 * time: pick the flag, kill others, destroy their stairs".
 *
 * The world: babel_world.h -- babel as babel_plus lays it, both stairs
 * BUILT to the ring, 20 bots a team on the shipped babel tree, babel_plus's
 * places and facts told once a second. For each of SEEDS games of
 * GAME_SECS (make test: one of 180 s, some 40 s to run; by hand,
 * BG_SEEDS=3 BG_SECS=300 -- three games, some 200 s), in each:
 *   - within FIRST_SECS a bot of one team or the other stands on the
 *     platform;
 *   - the platform is there, every voxel, at the end (babel_world.h: what
 *     the server refuses);
 *   - the engine's map is the server's, every voxel, looked at every second
 *     (a man standing on a block his map lacks has no way to anywhere:
 *     map_test, would_drop);
 *   - stale (engine.c, STALE): the living bots' time spent stale under
 *     STALE_PCT, no stretch over STALE_SECS_MAX;
 * and over three games or more (a fight of forty decides when the intel
 * goes: one game is a throw of the dice -- the same seed picked it at
 * 93 s on the Mac and at 199 s under Alpine's gcc):
 *   - at least three quarters of the teams up within UP_SECS: not each,
 *     for a team up there first may hold the other down. 2026-12-03, 16
 *     games of 180 s each on the Mac and under Alpine's gcc: 59 of 64 teams
 *     within 120 s. Of the five others the four under Alpine were looked
 *     at: their stair whole, two or three of the other team's men on the
 *     platform all the while, and up 3 to 13 s after the other team was
 *     taken out of the game;
 *   - the intel picked up in every game;
 *   - a capture in at least two thirds of them.
 * Unhindered, the intel taken and a stair's top broken are held by
 * babel_up_test. Measured (2026-12-03, those 32 games): the first team
 * up at 12-40 s, the intel picked in every one, stale 0.2% of the time. */
#include "babel_world.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { TEAM = 20, SEEDS_DEFAULT = 1, SECS_DEFAULT = 180, FIRST_SECS = 90, UP_SECS = 120, SEEDS_TO_SCORE = 3 };
static const double STALE_PCT = 1.0, STALE_SECS_MAX = 30.0;

/* what the bots ran, a sample a second: the leaf (the last word of what
 * bc_engine_describe says it runs), counted */
enum { LEAVES = 48 };
static char leaf_name[LEAVES][32];
static int leaf_n[LEAVES], leaves;

static void leaf_count(bs_sim *s, int pid)
{
	char d[300], *a, *z;
	int k;

	if (!bc_engine_describe(s->e, pid, d, sizeof d)) return;
	a = strchr(d, '|');
	if (!a) return;
	z = strchr(a + 1, '|');
	if (z) *z = 0;
	if ((z = strrchr(a, '>')) != NULL) a = z;
	a += 2;
	while (*a && a[strlen(a) - 1] == ' ') a[strlen(a) - 1] = 0;
	for (k = 0; k < leaves && strcmp(leaf_name[k], a); k++) {}
	if (k == leaves && leaves < LEAVES) snprintf(leaf_name[leaves++], sizeof leaf_name[0], "%s", a);
	if (k < LEAVES) leaf_n[k]++;
}

typedef struct {
	double up[2], pick, cap;        /* seconds to the first (-1: never) */
	int broken[2];                  /* steps of each team's top three gone */
	double stale_pct, stale_longest;
	int platform;                   /* its voxels left at the end */
	double map_off;                 /* when the engine's map was first not the server's (-1: never) */
	char stale_why[160];
} game;

static game play(uint32_t seed, int secs)
{
	bs_sim *s = bs_new(BW_G, 2 * TEAM);
	bw_stairs st;
	int i, k, t;
	uint32_t stale_n = 0, alive_n = 0;
	double longest = 0.0;
	game g;

	memset(&g, 0, sizeof g);
	g.up[0] = g.up[1] = g.pick = g.cap = g.map_off = -1.0;
	bw_hills(s);
	bw_lay(s, 1, &st);
	bs_start(s);
	bw_settings(s, &st);
	bw_tell(s, &st);
	s->respawn = 5.0;
	for (i = 0; i < 2 * TEAM; i++) {
		int team = i < TEAM ? 1 : 2;

		bs_add(s, i, 1, team, 10, BL_GUN_RIFLE, seed * 1000u + (uint32_t)i,
		       team == 1 ? 150.5f + (float)(i % 5) * 3.0f : 361.5f - (float)(i % 5) * 3.0f,
		       240.5f + (float)(i / 5 % 4) * 8.0f, team == 1 ? 1.0f : -1.0f, 0.0f);
	}
	for (k = 0; k < 60 * secs; k++) {
		double now = k / 60.0;

		for (i = 0; i < 2 * TEAM; i++) s->p[i].blocks = 50;
		if (k % 60 == 0) bw_tell(s, &st);
		bs_step(s);
		/* the engine's own STALE count, over the whole game (its minute
		 * lines reset it: read it every think) */
		stale_n += s->e->stale_n; alive_n += s->e->alive_n;
		s->e->stale_n = s->e->alive_n = 0;
		if (s->e->stale_longest > longest) {
			longest = s->e->stale_longest;
			snprintf(g.stale_why, sizeof g.stale_why, "%s", s->e->stale_longest_why);
		}
		for (i = 0; i < 2 * TEAM; i++) {
			const bc_bot *b = bc_engine_bot(s->e, i);

			if (b && b->stale_since > 0.0 && s->e->now - b->stale_since > longest) {
				longest = s->e->now - b->stale_since;
				snprintf(g.stale_why, sizeof g.stale_why, "#%d %s (going on)", i, b->stale_why);
			}
			t = s->p[i].team - 1;
			if (g.up[t] < 0.0 && s->p[i].alive && bc_body_feet(&s->p[i].body) < 1.5f &&
			    s->p[i].body.pos.x > 205.0f && s->p[i].body.pos.x < 306.0f)
				g.up[t] = now;
		}
		if (k % 60 == 0) {
			if (g.map_off < 0.0 && memcmp(s->e->map->col, s->truth->col, sizeof s->truth->col)) g.map_off = now;
			for (i = 0; i < 2 * TEAM; i++)
				if (s->p[i].alive) leaf_count(s, i);
			/* a stair's top three steps broken, now (its builders mend it:
			 * what is seen is that it was) */
			for (t = 1; t <= 2; t++)
				for (i = 0; i < 3; i++)
					if (!bc_map_solid(s->truth, bw_step_x(t, i), BW_ROW, 2 + i)) { g.broken[t - 1]++; break; }
		}
		if (g.pick < 0.0 && (s->pickups[1] || s->pickups[2])) g.pick = now;
		if (g.cap < 0.0 && (s->caps[1] || s->caps[2])) g.cap = now;
	}
	g.stale_pct = alive_n ? 100.0 * stale_n / alive_n : 0.0;
	g.stale_longest = longest;
	g.platform = bw_platform(s);
	printf("  seed %u: up at %.0f / %.0f s, the intel picked at %.0f s, a capture at %.0f s (picks %d %d, captures %d %d); "
	       "seconds a stair's top was broken %d / %d; stale %.2f%%, the longest %.0f s%s%s\n",
	       seed, g.up[0], g.up[1], g.pick, g.cap, s->pickups[1], s->pickups[2], s->caps[1], s->caps[2],
	       g.broken[0], g.broken[1], g.stale_pct, g.stale_longest, longest > 0.0 ? ": " : "", g.stale_why);
	bs_free(s);
	return g;
}

int main(void)
{
	int k, caps = 0, broken = 0, in_time = 0, SEEDS = getenv("BG_SEEDS") ? atoi(getenv("BG_SEEDS")) : SEEDS_DEFAULT;
	int GAME_SECS = getenv("BG_SECS") ? atoi(getenv("BG_SECS")) : SECS_DEFAULT;
	game g[16];

	if (SEEDS < 1 || SEEDS > 16) SEEDS = SEEDS_DEFAULT;
	if (GAME_SECS < UP_SECS) GAME_SECS = SECS_DEFAULT;

	printf("babel, both stairs up to the ring, %d bots a team, %d games of %d s\n", TEAM, SEEDS, GAME_SECS);
	for (k = 0; k < SEEDS; k++) {
		g[k] = play(11u + (uint32_t)k, GAME_SECS);
		CHECK((g[k].up[0] >= 0.0 && g[k].up[0] <= FIRST_SECS) || (g[k].up[1] >= 0.0 && g[k].up[1] <= FIRST_SECS));
		in_time += (g[k].up[0] >= 0.0 && g[k].up[0] <= UP_SECS) + (g[k].up[1] >= 0.0 && g[k].up[1] <= UP_SECS);
		if (SEEDS >= SEEDS_TO_SCORE)
			CHECK(g[k].pick >= 0.0);
		CHECK(g[k].platform == BW_PLATFORM);      /* the world itself: there is something to get onto */
		if (g[k].map_off >= 0.0) printf("  the engine's map is not the server's from %.0f s on\n", g[k].map_off);
		CHECK(g[k].map_off < 0.0);
		CHECK(g[k].stale_pct <= STALE_PCT);
		CHECK(g[k].stale_longest <= STALE_SECS_MAX);
		caps += g[k].cap >= 0.0;
		broken += g[k].broken[0] + g[k].broken[1] > 0;
	}
	printf("  a capture in %d of %d games (at least two thirds); a stair's top broken in %d\n", caps, SEEDS, broken);
	printf("  what they ran (a sample a second):");
	for (k = 0; k < leaves; k++) printf(" %s %d,", leaf_name[k], leaf_n[k]);
	printf("\n");
	printf("  teams up within %d s: %d of %d\n", UP_SECS, in_time, 2 * SEEDS);
	if (SEEDS >= SEEDS_TO_SCORE) {
		CHECK(3 * caps >= 2 * SEEDS);
		CHECK(4 * in_time >= 3 * 2 * SEEDS);
	}
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
