/* modegames.c -- many games of ctf, tdm or any tree on the simulated server,
 * as a table (babel has its own: babelgames.c)
 *
 *   modegames [-g tree] [-n games] [-s first seed] [-t seconds] [-b bots a team]
 *             [-c secs] [-v] [-w word]
 *
 *     -g ctf   the tree the bots run, and so the game: `ctf` has the two
 *              intels and lsd/scripts/ctf.lua's rules for them; any other
 *              (tdm, default) is kills alone
 *     -n 16    games, each with its own bots (seed, seed + 1, ...)
 *     -s 11    the first game's seed
 *     -t 300   simulated seconds a game
 *     -b 10    bots a team, level 10, a gun of each kind in turn
 *     -c 20    a person of team 1 at its base calls every that many seconds,
 *              "Suppress" where he last saw a man of theirs whom none of
 *              his team sees now and "Destroy this" on a structure of
 *              theirs in turn (caller.h); -c 0: he stands there and calls
 *              nothing (the table to read a calling one against); without
 *              it there is no such man
 *     -v       a line a game too
 *     -w WORD  the story of every turn back (backforth.h) in which an action
 *              with that in it was run
 *
 * The field is a town of walls on low hills, the bases 150 apart (nobody
 * sees far, as on a real map); the trees those of BC_TREES or ./trees: run
 * it from bot/. Said from 16 games or more, two builds or two trees over the
 * SAME seeds, as babelgames. It says: captures and kills by team; rounds
 * fired and hits; the engine's stale share, its mean, the worst game, the
 * longest stretch; who camps by gun and what it gets him (campgun.h); the
 * walking back and forth (backforth.h); and with -c, the calls and what came
 * of them (caller.h). */
#include "../tests/town_world.h"
#include "backforth.h"
#include "campgun.h"
#include "caller.h"
#include <unistd.h>

enum { MEN = 2 * 32, GAMES = 256 };

static int caps, kills[2], shots, hits;
static double stale_s[GAMES], longest;
static char longest_why[160];
static bf_man trail[MEN];

static bs_sim *field(int men, int ctf)
{
	bs_sim *s = bs_new(TW_G, men);

	tw_lay(s);
	if (ctf) bs_ctf(s, 172, 262, 178, 268, 332, 244, 338, 250);
	return s;
}

static double call_every = -1.0;   /* no caller; 0 a silent one */

static void play(const char *tree, uint32_t seed, int secs, int size, int game, int verbose)
{
	bs_sim *s = field(2 * size, !strcmp(tree, "ctf"));
	char set[64];
	double lng = 0.0;
	int i, k, stale = 0, alive = 0;

	for (i = 0; i < MEN; i++) bf_lose(&trail[i]);
	bs_start(s);
	s->respawn = 5.0;
	for (i = 0; i < 2 * size; i++) {
		int team = i < size ? 1 : 2, j = i % size;

		bs_add(s, i, 1, team, 10, j % 3, seed * 1000u + (uint32_t)i, team == 1 ? 178.5f + (float)(j % 3) * 3.0f : 332.5f - (float)(j % 3) * 3.0f,
		       244.5f + (float)(j / 3) * 4.0f, team == 1 ? 1.0f : -1.0f, 0.0f);
	}
	snprintf(set, sizeof set, "tree=%s", tree);
	bs_set(s, BL_NO_PLAYER, set);
	cl_start(s, 2 * size, 172.5f, 256.5f, 2 * size, 1 << CL_SUPPRESS | 1 << CL_DESTROY, call_every);
	for (k = 0; k < 60 * secs; k++) {
		cg_look(s, 2 * size);
		bs_step(s);
		cg_tally(s, 2 * size);
		cl_tick(s);
		stale += (int)s->e->stale_n; alive += (int)s->e->alive_n;
		s->e->stale_n = s->e->alive_n = 0;
		for (i = 0; i < 2 * size; i++) {
			const bs_player *p = &s->p[i];
			const bc_bot *b = bc_engine_bot(s->e, i);

			if (b && b->stale_since > 0.0 && s->e->now - b->stale_since > lng) {
				lng = s->e->now - b->stale_since;
				if (lng > longest) snprintf(longest_why, sizeof longest_why, "seed %u #%d %s", seed, i, b->stale_why);
			}
			if (!p->alive || s->intel_holder[0] == i || s->intel_holder[1] == i) {
				bf_lose(&trail[i]);
			} else if (b && k % (60 / BF_HZ) == 0) {
				char r[64];

				bf_does(b, r, sizeof r);
				bf_see(&trail[i], i, k / 60.0, p->body.pos.x, p->body.pos.y, bc_body_feet(&p->body), 0, r);
			}
		}
	}
	cl_finish(s);
	for (i = 0; i < 2 * size; i++) { shots += s->p[i].shots; hits += s->p[i].hits; }
	caps += s->caps[1] + s->caps[2];
	kills[0] += s->kills[1]; kills[1] += s->kills[2];
	stale_s[game] = alive ? 100.0 * stale / alive : 0.0;
	if (lng > longest) longest = lng;
	bf_game();
	if (verbose)
		printf("seed %u: captures %d %d, kills %d; stale %.2f%%, longest %.0f s\n", seed, s->caps[1], s->caps[2],
		       s->kills[1] + s->kills[2], stale_s[game], lng);
	bs_free(s);
}

int main(int argc, char **argv)
{
	int c, i, n = 16, secs = 300, size = 10, verbose = 0;
	uint32_t seed = 11;
	const char *tree = "ctf";
	double ss = 0.0, sm = 0.0;

	while ((c = getopt(argc, argv, "g:n:s:t:b:c:vw:")) != -1)
		switch (c) {
		case 'g': tree = optarg; break;
		case 'n': n = atoi(optarg); break;
		case 's': seed = (uint32_t)strtoul(optarg, NULL, 10); break;
		case 't': secs = atoi(optarg); break;
		case 'b': size = atoi(optarg); break;
		case 'c': call_every = atof(optarg); break;
		case 'v': verbose = 1; break;
		case 'w': bf_tell = optarg; break;
		default: n = 0;
		}
	if (n < 1 || n > GAMES || secs < 10 || size < 1 || size > 32 || strlen(tree) > 40) {
		fprintf(stderr, "usage: modegames [-g tree] [-n 1-%d games] [-s seed] [-t seconds, 10 or more] [-b 1-32 bots a team] [-c secs] [-v] [-w word]\n", GAMES);
		return 2;
	}
	for (i = 0; i < n; i++) play(tree, seed + (uint32_t)i, secs, size, i, verbose);
	for (i = 0; i < n; i++) { ss += stale_s[i]; if (stale_s[i] > sm) sm = stale_s[i]; }
	printf("%s, %d games of %d s, %d bots a team, a town of walls on low hills\n", tree, n, secs, size);
	printf("play: captures %d (%.1f a game), kills %d (%d and %d by team), %d rounds fired, %.0f%% hit\n", caps, (double)caps / n, kills[0] + kills[1],
	       kills[0], kills[1], shots, shots ? 100.0 * hits / shots : 0.0);
	printf("stale: mean %.2f%%, worst game %.2f%%, longest %.0f s: %s\n", ss / n, sm, longest, longest_why);
	cg_print();
	cl_print();
	bf_print((const char *const[BF_GROUNDS]){ "the field", "-", "-" }, 16);
	return 0;
}
