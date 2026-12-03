/* babelgames.c -- many games of babel on the simulated server, as a table
 *
 *   babelgames [-n games] [-s first seed] [-t seconds] [-b bots a team]
 *              [-u] [-m map.vxl] [-v]
 *
 *     -n 16    games, each with its own bots (seed, seed + 1, ...)
 *     -s 11    the first game's seed
 *     -t 300   simulated seconds a game
 *     -b 20    bots a team, level 10
 *     -u       each team's first stair is UP when the game starts; without
 *              it they build from nothing
 *     -m FILE  a real map (.vxl); without it the tests' generated hills
 *     -v       a line a game too
 *
 * The world is the tests' (tests/babel_world.h, held to the real scripts by
 * tests/babel_world_test.lua), the trees those of BC_TREES or ./trees: run
 * it from bot/. What babel's bots do is said from this table, over 16 games
 * or more, never from one game: the same change that wins one loses the
 * next. Two builds or two trees are compared over the SAME seeds:
 *
 *   BC_TREES=/tmp/trees build/bin/babelgames -n 32 > b; diff a b
 *
 * What it says, over all the games:
 *   stairs    of the teams, how many had a whole stair and when the first
 *             was; the steps of the best stair at the end (a share of it);
 *   play      captures, kills, deaths by falling, the intel picked up, a
 *             team's first man on the platform, stairs cut (5 steps or more
 *             gone within a second);
 *   stale     the engine's own count (TREES' stale: engine.c), its mean,
 *             the worst game, the longest stretch and what the bot ran;
 *   while a team's stair is not whole, what its living men ran: the action
 *             with the tree it is written in;
 *   raiders   lives of the men who run dig_weakest: how long, how near the
 *             other stair's weakest step they came, how they ended. */
#include "../tests/babel_world.h"
#include <unistd.h>

enum { MEN = 2 * 32, WHAT = 400, GAMES = 256 };

typedef struct { char name[96]; int n; } tally;
static tally what[WHAT];
static int whats, what_all;
static int team_n, whole_n, up_n, pick_n, caps, kills, falls, cuts, lives, life_near[3], life_shot, life_fell, part_still;
static double whole_s[GAMES * 2], share, up_s, stale_s[GAMES], longest, life_s, cap_g[GAMES], alive_s, unfinished_s;
static char longest_why[160];

static int by_time(const void *a, const void *b) { double d = *(const double *)a - *(const double *)b; return d < 0 ? -1 : d > 0; }
static int by_count(const void *a, const void *b) { return ((const tally *)b)->n - ((const tally *)a)->n; }

/* the tree a line of the trees' text is written in: the last "tree <name>:"
 * at or over it (in the forest every tree is opened in place in the root) */
static void tree_at(int line, char *out, size_t n)
{
	static char *text;
	const char *p;
	int l = 1;

	if (!text) text = bs_trees();
	snprintf(out, n, "?");
	for (p = text; p && l <= line; l++) {
		if (!strncmp(p, "tree ", 5)) snprintf(out, n, "%.*s", (int)strcspn(p + 5, ":\n"), p + 5);
		p = strchr(p, '\n');
		if (p) p++;
	}
}

/* what a bot runs: the action (or wait) under way, and its tree */
static void runs(const bc_bot *b, char *out, size_t n)
{
	int id[64], k = b->forest && b->bt ? bt_state_running(b->forest, b->bt, b->tree, id, 64) : 0;
	bt_node nd;
	char tree[48];

	snprintf(out, n, "(nothing)");
	if (k > 0 && bt_forest_node(b->forest, id[k - 1], &nd)) {
		tree_at(nd.line, tree, sizeof tree);
		snprintf(out, n, "%-18s %s", tree, nd.text);
	}
}

static void count(const char *name)
{
	int i;

	what_all++;
	for (i = 0; i < whats && strcmp(what[i].name, name); i++) { }
	if (i == WHAT) return;
	if (i == whats) snprintf(what[whats++].name, sizeof what[0].name, "%s", name);
	what[i].n++;
}

static int play(uint32_t seed, int secs, int team_size, int up, const char *map, int game, int verbose)
{
	bs_sim *s = bs_new(BW_G, 2 * team_size);
	bw_stairs st;
	int i, k, t, had[2] = { 0, 0 }, cut = 0, fell = 0, stale = 0, alive = 0;
	double whole[2] = { -1, -1 }, first_up[2] = { -1, -1 }, pick = -1, end[2], lng = 0;
	static struct { int alive, raider; double from; float near; bc_v3 at; } m[MEN];

	memset(m, 0, sizeof m);
	if (map) {
		char *buf = bs_slurp(map);
		FILE *f = fopen(map, "rb");
		long n = 0;

		if (f) { fseek(f, 0, SEEK_END); n = ftell(f); fclose(f); }
		if (!buf || !bc_map_load_vxl(s->truth, (uint8_t *)buf, (size_t)n)) {
			fprintf(stderr, "babelgames: %s: not a map\n", map);
			return 0;
		}
		free(buf);
	} else {
		bw_hills(s);
	}
	bw_lay(s, up, &st);
	bs_start(s);
	bw_settings(s, &st);
	bw_tell(s, &st);
	s->respawn = 5.0;
	for (i = 0; i < 2 * team_size; i++) {
		int team = i < team_size ? 1 : 2, j = i % team_size;

		bs_add(s, i, 1, team, 10, BL_GUN_RIFLE, seed * 1000u + (uint32_t)i, team == 1 ? 150.5f + (float)(j % 5) * 3.0f : 361.5f - (float)(j % 5) * 3.0f,
		       240.5f + (float)(j / 5 % 4) * 8.0f, team == 1 ? 1.0f : -1.0f, 0.0f);
	}
	for (k = 0; k < 60 * secs; k++) {
		double now = k / 60.0;

		for (i = 0; i < 2 * team_size; i++) s->p[i].blocks = 50;
		if (k % 60 == 0) bw_tell(s, &st);
		bs_step(s);
		stale += (int)s->e->stale_n; alive += (int)s->e->alive_n;
		s->e->stale_n = s->e->alive_n = 0;
		if (pick < 0 && (s->pickups[1] || s->pickups[2])) pick = now;
		for (i = 0; i < 2 * team_size; i++) {
			const bs_player *p = &s->p[i];
			const bc_bot *b = bc_engine_bot(s->e, i);

			if (b && b->stale_since > 0.0 && s->e->now - b->stale_since > lng) {
				lng = s->e->now - b->stale_since;
				if (lng > longest) snprintf(longest_why, sizeof longest_why, "seed %u #%d %s", seed, i, b->stale_why);
			}
			if (m[i].alive && !p->alive) {
				fell += p->hit_by == BL_NO_PLAYER;
				if (m[i].raider) { lives++; life_s += now - m[i].from; life_near[0] += m[i].near < 7; life_near[1] += m[i].near < 20; life_near[2] += m[i].near < 60; life_fell += p->hit_by == BL_NO_PLAYER; life_shot += p->hit_by != BL_NO_PLAYER; }
			}
			if (p->alive && !m[i].alive) { m[i].from = now; m[i].near = 1e9f; m[i].raider = 0; }
			m[i].alive = p->alive;
			if (p->alive && first_up[p->team - 1] < 0 && bc_body_feet(&p->body) < 1.5f && p->body.pos.x > 205.0f && p->body.pos.x < 307.0f) first_up[p->team - 1] = now;
		}
		if (k % 60 != 0) continue;
		for (t = 0; t < 2; t++) {
			int n = bw_built(s, t + 1, 0, &st) + bw_built(s, t + 1, 1, &st);

			cut += had[t] - n >= 5;
			had[t] = n;
			if (whole[t] < 0 && (bw_whole(s, t + 1, 0, &st) || bw_whole(s, t + 1, 1, &st))) whole[t] = now;
		}
		for (i = 0; i < 2 * team_size; i++) {
			const bs_player *p = &s->p[i];
			const bc_bot *b = bc_engine_bot(s->e, i);
			int them = 3 - p->team, w = bw_best(s, them, &st), wk = bw_weakest(s, them, w, &st);
			float dx, dy, dz, d;
			char r[96];

			if (!p->alive || !b) continue;
			runs(b, r, sizeof r);
			if (wk < 0) wk = st.n[them - 1][w] - 1;
			dx = p->body.pos.x - (float)bw_step_x(them, wk); dy = p->body.pos.y - (float)bw_row(w); dz = p->body.pos.z - (float)(2 + wk);
			d = sqrtf(dx * dx + dy * dy + dz * dz);
			if (d < m[i].near) m[i].near = d;
			m[i].raider |= strstr(r, "dig_weakest") != NULL;
			if (!bw_whole(s, p->team, 0, &st) && !bw_whole(s, p->team, 1, &st)) {
				count(r);
				unfinished_s += 1.0;
				dx = p->body.pos.x - m[i].at.x; dy = p->body.pos.y - m[i].at.y; dz = p->body.pos.z - m[i].at.z;
				part_still += strstr(r, "do build_part") && !b->mv.has_route && dx * dx + dy * dy + dz * dz < 0.25f;
			}
			m[i].at = p->body.pos;
			alive_s += 1.0;
		}
	}
	for (t = 0; t < 2; t++) {
		int w = bw_best(s, t + 1, &st);

		end[t] = (double)bw_built(s, t + 1, w, &st) / st.n[t][w];
		share += end[t];
		team_n++;
		if (whole[t] >= 0) whole_s[whole_n++] = whole[t];
		if (first_up[t] >= 0) { up_n++; up_s += first_up[t]; }
	}
	pick_n += pick >= 0;
	caps += s->caps[1] + s->caps[2]; cap_g[game] = s->caps[1] + s->caps[2];
	kills += s->kills[1] + s->kills[2];
	falls += fell; cuts += cut;
	stale_s[game] = alive ? 100.0 * stale / alive : 0.0;
	if (lng > longest) longest = lng;
	if (verbose)
		printf("seed %u: whole stair at %.0f / %.0f s, best %.0f%% / %.0f%% at the end; on the platform %.0f / %.0f s; captures %d %d, kills %d, falls %d, cuts %d; stale %.2f%%, longest %.0f s\n",
		       seed, whole[0], whole[1], 100 * end[0], 100 * end[1], first_up[0], first_up[1], s->caps[1], s->caps[2],
		       s->kills[1] + s->kills[2], fell, cut, stale_s[game], lng);
	bs_free(s);
	return 1;
}

int main(int argc, char **argv)
{
	int c, i, n = 16, secs = 300, size = 20, up = 0, verbose = 0;
	uint32_t seed = 11;
	const char *map = NULL;
	double cs = 0, cs2 = 0, ss = 0, sm = 0;

	while ((c = getopt(argc, argv, "n:s:t:b:um:v")) != -1)
		switch (c) {
		case 'n': n = atoi(optarg); break;
		case 's': seed = (uint32_t)strtoul(optarg, NULL, 10); break;
		case 't': secs = atoi(optarg); break;
		case 'b': size = atoi(optarg); break;
		case 'u': up = 1; break;
		case 'm': map = optarg; break;
		case 'v': verbose = 1; break;
		default:
			fprintf(stderr, "usage: babelgames [-n games] [-s seed] [-t seconds] [-b bots a team] [-u] [-m map.vxl] [-v]\n");
			return 2;
		}
	if (n < 1 || n > GAMES || secs < 10 || size < 1 || size > 32) {
		fprintf(stderr, "babelgames: 1 to %d games, 10 s or more, 1 to 32 bots a team\n", GAMES);
		return 2;
	}
	for (i = 0; i < n; i++)
		if (!play(seed + (uint32_t)i, secs, size, up, map, i, verbose)) return 1;
	for (i = 0; i < n; i++) { cs += cap_g[i]; cs2 += cap_g[i] * cap_g[i]; ss += stale_s[i]; if (stale_s[i] > sm) sm = stale_s[i]; }
	qsort(whole_s, (size_t)whole_n, sizeof whole_s[0], by_time);
	qsort(what, (size_t)whats, sizeof what[0], by_count);
	printf("babel, %d games of %d s, %d bots a team, %s, stairs %s\n", n, secs, size, map ? map : "generated hills", up ? "up at the start" : "from nothing");
	printf("stairs: %d of %d teams had a whole one, the median of those at %.0f s; the best stair at the end %.0f%% of its steps\n",
	       whole_n, team_n, whole_n ? whole_s[whole_n / 2] : -1.0, 100 * share / team_n);
	printf("play: captures %d (%.1f a game, sd %.1f), intel picked up in %d games, kills %d, falls %d, stairs cut %d; on the platform %d of %d teams, the mean of those at %.0f s\n",
	       caps, cs / n, sqrt(cs2 / n - cs / n * cs / n), pick_n, kills, falls, cuts, up_n, team_n, up_n ? up_s / up_n : -1.0);
	printf("stale: mean %.2f%%, worst game %.2f%%, longest %.0f s: %s\n", ss / n, sm, longest, longest_why);
	printf("raiders: %d lives, mean %.0f s; came within 7 of the stair's weakest step in %d, 20 in %d, 60 in %d; shot %d, fell %d\n",
	       lives, lives ? life_s / lives : 0.0, life_near[0], life_near[1], life_near[2], life_shot, life_fell);
	if (what_all) {
		printf("while a team's stair was not whole (%.0f%% of its living men's time), they ran:\n", alive_s > 0 ? 100 * unfinished_s / alive_s : 0.0);
		for (i = 0; i < whats && i < 24; i++) printf("  %5.1f%%  %s\n", 100.0 * what[i].n / what_all, what[i].name);
		printf("  (standing with `build_part` and no route: %.1f%%)\n", 100.0 * part_still / what_all);
	}
	return 0;
}
