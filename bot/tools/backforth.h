/* backforth.h -- going back and forth: how much, where, and by what
 *
 * What a watcher sees and calls "going back and forth": a man walks some
 * way, turns, and walks back over the ground he just covered. So that is
 * what is counted, whatever he ran. Five times a second the tool tells each
 * living man's place (bf_see); a man is WALKING BACK when he moves (over 1
 * voxel a second) at a place he was within 2 voxels of in his last 30 s,
 * having been 5 voxels or more from it since. The tool says on which of
 * three grounds he is (babel: the stair, the platform, the ground); each is
 * counted apart.
 *
 * The time given is the way BACK alone: the way out cost as much again.
 *
 * BY WHAT, two tables. What he runs as he walks back, and what he ran AT
 * ALL on the way out or back: an errand of a second that turns him round is
 * seen only there, and those shares add up to well over 100%. And the pairs:
 * what he ran most on the way out, then what he runs coming back. They say
 * where to look for a cause; the story of a turn (bf_tell) is what shows it.
 *
 * What it does not catch: dodging and pacing in less than 5 voxels; a
 * standstill; a man who comes back by another way, more than 2 voxels off,
 * or after more than 30 s, or is dead before he is back. What it counts and
 * is no fault: a run from a grenade, a round trip that is the job (a block
 * put, and on to the next). What the tool must leave out (bf_lose): a
 * carrier, whose job is the way back.
 *
 * And HIS MIND: how often the action a man runs changes, and how often it
 * goes back to the one he dropped less than 5 s before. */
#ifndef BACKFORTH_H
#define BACKFORTH_H

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { BF_HZ = 5, BF_LEN = 30 * BF_HZ, BF_GROUNDS = 3, BF_WHATS = 256, BF_PAIRS = 2048, BF_GAMES = 256 };

typedef struct { float x, y, z; short what; } bf_at;
typedef struct { bf_at at[BF_LEN]; int n, back, ran, dropped; double dropped_at; } bf_man;     /* at: a ring */
typedef struct { short out, back; int n; } bf_pair;

static struct {
	char name[BF_WHATS][64];
	int names, pairs, games;
	bf_pair pair[BF_PAIRS];
	long then[BF_WHATS][BF_GROUNDS], ever[BF_WHATS][BF_GROUNDS];    /* run as he walks back; on the way out or back */
	long seen[BF_GROUNDS], back[BF_GROUNDS], turns[BF_GROUNDS], swaps, again;
	double voxels[BF_GROUNDS];
	double game[BF_GAMES][BF_GROUNDS];      /* each game's share of time, %; -1: nobody there */
	long game_seen[BF_GROUNDS], game_back[BF_GROUNDS];
} bf;
static const char *bf_tell;         /* tell the story of every turn back in which an action with this in it was run */

static inline float bf_d2(const bf_at *a, const bf_at *b)
{
	return (a->x - b->x) * (a->x - b->x) + (a->y - b->y) * (a->y - b->y) + (a->z - b->z) * (a->z - b->z);
}

/* what an engine's bot runs (core/brain.h included before this): the action, and of a fight whether it walks
 * him to the man (or to where he was) or keeps him about where he is */
static inline void bf_does(const bc_bot *b, char *out, size_t n)
{
	int id[64], k = b->forest && b->bt ? bt_state_running(b->forest, b->bt, b->tree, id, 64) : 0;
	bt_node nd;

	snprintf(out, n, "(nothing)");
	if (k <= 0 || !bt_forest_node(b->forest, id[k - 1], &nd)) return;
	snprintf(out, n, "%s%s", nd.text,
	         strncmp(nd.text, "do fight", 8) != 0 ? "" : b->wish.move == BC_MOVE_GOTO ? ": to him" : ": about here");
}

/* the way out from `from` on, as he comes back to where he was then: what he
 * ran, one after the other, and from where to where */
static inline void bf_story(const bf_man *m, int from, int who, double now)
{
	int i, j, told = 0;

	for (i = from; i < m->n; i++) told |= strstr(bf.name[m->at[i % BF_LEN].what], bf_tell) != NULL;
	if (!told) return;
	printf("back: #%d at %.0f s:", who, now);
	for (i = from; i < m->n; i = j) {
		const bf_at *a = &m->at[i % BF_LEN], *z;

		for (j = i + 1; j < m->n && m->at[j % BF_LEN].what == a->what; j++) { }
		z = &m->at[(j - 1) % BF_LEN];
		printf(" | %s %.1f s (%.0f %.0f %.0f)", bf.name[a->what], (double)(j - i) / BF_HZ, (double)a->x, (double)a->y, (double)a->z);
		if (bf_d2(a, z) > 4.0f) printf(" to (%.0f %.0f %.0f)", (double)z->x, (double)z->y, (double)z->z);
	}
	printf("\n");
}

/* his trail ends here: dead, or carrying */
static inline void bf_lose(bf_man *m)
{
	memset(m, 0, sizeof *m);
	m->ran = m->dropped = -1;
}

static inline int bf_what(const char *name)
{
	int i;

	for (i = 0; i < bf.names && strcmp(bf.name[i], name); i++) { }
	if (i == BF_WHATS) return 0;
	if (i == bf.names) snprintf(bf.name[bf.names++], sizeof bf.name[0], "%s", name);
	return i;
}

/* he walks back, where he was at `from`, by way of the farthest point `turn` */
static inline void bf_count(const bf_man *m, int from, int turn, int ground, int what)
{
	int out[BF_WHATS] = { 0 }, ran[BF_WHATS] = { 0 }, most = what, i;

	for (i = from; i < m->n; i++) {
		ran[m->at[i % BF_LEN].what] = 1;
		out[m->at[i % BF_LEN].what] += i <= turn;
	}
	for (i = 0; i < bf.names; i++) {
		bf.ever[i][ground] += ran[i];
		if (out[i] > out[most]) most = i;
	}
	bf.then[what][ground]++;
	for (i = 0; i < bf.pairs && (bf.pair[i].out != most || bf.pair[i].back != what); i++) { }
	if (i == BF_PAIRS) return;
	if (i == bf.pairs) { bf.pair[i].out = (short)most; bf.pair[i].back = (short)what; bf.pairs++; }
	bf.pair[i].n++;
}

/* a living man (`who`: his number), BF_HZ times a second: where his feet
 * are, on which ground, what he runs */
static inline void bf_see(bf_man *m, int who, double now, float x, float y, float z, int ground, const char *runs)
{
	bf_at p = { x, y, z, (short)bf_what(runs) };
	float step = 0.0f, far = 0.0f;
	int i, from = -1, turn = -1, was = m->back;

	if (m->ran != p.what) {
		if (m->ran >= 0) {
			bf.swaps++;
			bf.again += m->dropped == p.what && now - m->dropped_at < 5.0;
			m->dropped = m->ran;
			m->dropped_at = now;
		}
		m->ran = p.what;
	}
	if (m->n) {
		const bf_at *last = &m->at[(m->n - 1) % BF_LEN];

		step = sqrtf(bf_d2(&p, last));
		if (z - last->z > 2.0f) m->n = 0;       /* a fall: climbing again is no walk back */
	}
	for (i = m->n - 1; i >= 0 && i > m->n - BF_LEN && from < 0; i--) {
		float d = bf_d2(&p, &m->at[i % BF_LEN]);

		if (d > far) { far = d; turn = i; }
		if (far >= 5.0f * 5.0f && d <= 2.0f * 2.0f) from = i;
	}
	m->at[m->n++ % BF_LEN] = p;
	bf.seen[ground]++;
	bf.game_seen[ground]++;
	if (step * BF_HZ <= 1.0f) return;               /* standing: neither out nor back */
	m->back = from >= 0;
	if (from < 0) return;
	bf.back[ground]++;
	bf.game_back[ground]++;
	bf.voxels[ground] += (double)step;
	bf_count(m, from, turn, ground, p.what);
	if (was) return;
	bf.turns[ground]++;
	if (bf_tell) bf_story(m, from, who, now);
}

/* a game is over: its shares, for the spread between games */
static inline void bf_game(void)
{
	int g;

	for (g = 0; g < BF_GROUNDS; g++) {
		if (bf.games < BF_GAMES) bf.game[bf.games][g] = bf.game_seen[g] ? 100.0 * (double)bf.game_back[g] / (double)bf.game_seen[g] : -1.0;
		bf.game_seen[g] = bf.game_back[g] = 0;
	}
	bf.games += bf.games < BF_GAMES;
}

static int bf_order[BF_WHATS];
static inline int bf_by_count(const void *a, const void *b)
{
	const long *x = bf.ever[*(const int *)a], *y = bf.ever[*(const int *)b];
	long d = y[0] + y[1] + y[2] - x[0] - x[1] - x[2];

	return d > 0 ? 1 : d < 0 ? -1 : 0;
}

static inline void bf_print(const char *const ground[BF_GROUNDS], int rows)
{
	long seen = 0, back = 0;
	int i, k, g;

	for (g = 0; g < BF_GROUNDS; g++) { seen += bf.seen[g]; back += bf.back[g]; }
	if (!seen) return;
	printf("back and forth: %.2f%% of the time lived is walking back over one's own ground (carriers left out)\n", 100.0 * (double)back / (double)seen);
	for (g = 0; g < BF_GROUNDS; g++) {
		double minutes = (double)bf.seen[g] / BF_HZ / 60, sum = 0.0, sq = 0.0;
		int n = 0;

		if (!bf.seen[g]) continue;
		for (i = 0; i < bf.games; i++)
			if (bf.game[i][g] >= 0.0) { n++; sum += bf.game[i][g]; sq += bf.game[i][g] * bf.game[i][g]; }
		printf("  %-13s %6.0f man-minutes, %5.2f%% of them walking back (a game: %.2f%%, sd %.2f); a man-minute: %.2f turns back, %.1f voxels back\n",
		       ground[g], minutes, 100.0 * (double)bf.back[g] / (double)bf.seen[g], n ? sum / n : 0.0, n ? sqrt(fabs(sq / n - sum / n * sum / n)) : 0.0,
		       (double)bf.turns[g] / minutes, bf.voxels[g] / minutes);
	}
	printf("  what he runs changes %.1f times a man-minute, %.1f of them back to what he dropped less than 5 s before\n",
	       (double)bf.swaps * BF_HZ * 60 / (double)seen, (double)bf.again * BF_HZ * 60 / (double)seen);
	if (!back) return;
	for (i = 0; i < bf.names; i++) bf_order[i] = i;
	qsort(bf_order, (size_t)bf.names, sizeof bf_order[0], bf_by_count);
	printf("  of the time walking back, what he runs then, and (what he ran at all on the way out or back):\n   ");
	for (g = 0; g < BF_GROUNDS; g++) if (bf.seen[g]) printf("  %-13s", ground[g]);     /* (a ground nobody was on: no column) */
	printf("\n");
	for (i = 0; i < bf.names && i < rows; i++) {
		printf("   ");
		for (g = 0; g < BF_GROUNDS; g++) {
			double all = bf.back[g] ? (double)bf.back[g] : 1.0;

			if (!bf.seen[g]) continue;
			printf("  %4.1f%% (%4.1f%%)", 100.0 * (double)bf.then[bf_order[i]][g] / all, 100.0 * (double)bf.ever[bf_order[i]][g] / all);
		}
		printf("  %s\n", bf.name[bf_order[i]]);
	}
	printf("  ... on all three, what he ran most on the way out, then what he runs coming back:\n");
	for (i = 0; i < rows && i < bf.pairs; i++) {
		int best = i;
		bf_pair t = bf.pair[i];

		for (k = i + 1; k < bf.pairs; k++) if (bf.pair[k].n > bf.pair[best].n) best = k;
		bf.pair[i] = bf.pair[best];
		bf.pair[best] = t;
		printf("    %5.1f%%  %-28s then %s\n", 100.0 * bf.pair[i].n / (double)back, bf.name[bf.pair[i].out], bf.name[bf.pair[i].back]);
	}
}

#endif
