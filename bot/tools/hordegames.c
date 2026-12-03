/* hordegames.c -- how long a man out of reach lasts against the zombies
 *
 *   hordegames [-n seeds] [-s first seed] [-t seconds] [-z zombies]
 *              [-o] [-v] [scene]
 *
 *     -n 8     games a scene, each with its own horde (seed, seed + 1, ...)
 *     -s 1     the first game's seed
 *     -t 120   simulated seconds a game, at most (it ends with the man)
 *     -z 20    zombies (30 at most)
 *     -o       zombie_dig off: nobody out of reach may be brought down
 *     -v       every 2 s of each game, what the horde runs
 *     scene    only the scenes whose name holds this ("tower 3x3")
 *
 * The scenes are the tests' (tests/zombie_scene.h), the trees those of
 * BC_TREES or ./trees: run it from bot/. For each scene it says how many of
 * the games brought the man down (two voxels, or a hit) and when (median
 * and worst), how many killed him and when, then a game's mean of edits
 * made, actions refused, voxels gone and think time, and the worst think
 * (CPU time, ms). Compare two builds or two trees over the SAME seeds. */
#include "../tests/zombie_scene.h"
#include <unistd.h>

enum { GAMES = 64 };

static int by_time(const void *a, const void *b)
{
	double d = *(const double *)a - *(const double *)b;

	return d < 0 ? -1 : d > 0;
}

/* what the living zombies run: the action under way, how many each */
static void runs(const bs_sim *s)
{
	char name[ZS_MAX][64];
	int count[ZS_MAX], k = 0, i, j;

	for (i = 0; i < s->e->max_bots; i++) {
		const bc_bot *b = &s->e->bots[i];
		int id[64], m;
		bt_node nd;
		char t[64] = "(nothing)";

		if (!b->used || !b->alive) continue;
		m = b->forest && b->bt ? bt_state_running(b->forest, b->bt, b->tree, id, 64) : 0;
		if (m > 0 && bt_forest_node(b->forest, id[m - 1], &nd)) snprintf(t, sizeof t, "%s", nd.text);
		for (j = 0; j < k && strcmp(name[j], t); j++) { }
		if (j == k) {
			memcpy(name[k], t, sizeof t);
			count[k++] = 0;
		}
		count[j]++;
	}
	for (j = 0; j < k; j++) printf("%s%d %s", j ? ", " : "", count[j], name[j]);
}

static zs_result play(bs_sim *s, int secs, int seed, int verbose)
{
	zs_result all = { -1.0, -1.0, 0, 0, 0 };
	float top = s->p[ZS_MAN].body.pos.z;
	int t, gone = 0;

	if (!verbose)
		return zs_play(s, (double)secs);
	for (t = 2; t <= secs && s->p[ZS_MAN].alive; t += 2) {
		zs_result r = zs_play(s, 2.0);

		gone += r.gone;
		if (all.down < 0.0 && (r.dead >= 0.0 || s->p[ZS_MAN].hp < 100 || s->p[ZS_MAN].body.pos.z > top + 2.0f)) all.down = s->time;
		all.dead = r.dead; all.edits = r.edits; all.refused = r.refused; all.gone = gone;
		printf("  seed %d %3d s: man %.0f up, hp %d; %d edits, %d gone: ", seed, t,
		       (double)((float)ZS_G - 2.25f - s->p[ZS_MAN].body.pos.z), s->p[ZS_MAN].hp, s->edits, gone);
		runs(s);
		printf("\n");
	}
	return all;
}

static void when(const double *t, int n, int of)
{
	if (n) printf("%6d/%-2d %5.1f %5.1f", n, of, t[n / 2], t[n - 1]);
	else printf("%6d/%-2d %5s %5s", 0, of, "-", "-");
}

int main(int argc, char **argv)
{
	int n = 8, seed = 1, secs = 120, horde = ZS_HORDE, dig = 1, verbose = 0, c, i, k;

	while ((c = getopt(argc, argv, "n:s:t:z:ov")) != -1)
		switch (c) {
		case 'n': n = atoi(optarg); break;
		case 's': seed = atoi(optarg); break;
		case 't': secs = atoi(optarg); break;
		case 'z': horde = atoi(optarg); break;
		case 'o': dig = 0; break;
		case 'v': verbose = 1; break;
		default:
			fprintf(stderr, "hordegames [-n seeds] [-s first] [-t secs] [-z zombies] [-o] [-v] [scene]\n");
			return 2;
		}
	if (n < 1 || n > GAMES || horde < 1 || horde > ZS_MAX) {
		fprintf(stderr, "hordegames: 1 to %d games, 1 to %d zombies\n", GAMES, ZS_MAX);
		return 2;
	}
	printf("%d games a scene, %d s at most, %d zombies, digging %s\n", n, secs, horde, dig ? "allowed" : "not allowed");
	printf("%-20s%21s%21s%7s%8s%6s%9s%7s\n", "", "down: of   med   max", "dead: of   med   max", "edits", "refused", "gone", "think us", "max ms");
	for (i = 0; i < ZS_SCENES_N; i++) {
		double down[GAMES], dead[GAMES], us = 0.0, worst = 0.0;
		int nd = 0, nk = 0, edits = 0, refused = 0, gone = 0;

		if (optind < argc && !strstr(ZS_SCENES[i].name, argv[optind])) continue;
		for (k = 0; k < n; k++) {
			bs_sim *s = zs_new(&ZS_SCENES[i], horde, dig, (uint32_t)(seed + k));
			zs_result r = play(s, secs, seed + k, verbose);

			if (r.down >= 0.0) down[nd++] = r.down;
			if (r.dead >= 0.0) dead[nk++] = r.dead;
			edits += r.edits; refused += r.refused; gone += r.gone;
			us += s->think_us / (double)s->thinks;
			if (s->think_max_cpu_us > worst) worst = s->think_max_cpu_us;
			bs_free(s);
		}
		qsort(down, (size_t)nd, sizeof *down, by_time);
		qsort(dead, (size_t)nk, sizeof *dead, by_time);
		printf("%-20s", ZS_SCENES[i].name);
		when(down, nd, n);
		when(dead, nk, n);
		printf("%7d%8d%6d%9.0f%7.1f\n", edits / n, refused / n, gone / n, us / n, worst / 1000.0);
		fflush(stdout);
	}
	return 0;
}
