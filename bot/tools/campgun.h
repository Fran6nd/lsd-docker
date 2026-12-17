/* campgun.h -- who camps, by gun, and what a camp is worth to each gun
 * (for modegames.c and babelgames.c)
 *
 * A man camps while the action under way in his tree is `do camp`. Each
 * tick, before the step, cg_look() notes for every man whether he camps
 * and his kills and deaths so far; after it, cg_tally() gives the kills and
 * deaths of that tick to the gun he carries, camping or not. cg_print()
 * says, by gun: man-seconds alive and in camp, kills and deaths camping and
 * not, and kills a camping minute against kills a minute otherwise -- the
 * line that says whether a gun should camp at all. */
#ifndef CAMPGUN_H
#define CAMPGUN_H

#include "backforth.h"

enum { CG_GUNS = 3, CG_MEN = 64 };

static struct {
	double alive_s[CG_GUNS], camp_s[CG_GUNS];
	int kills[CG_GUNS][2], deaths[CG_GUNS][2];  /* [gun][camping] */
	int camping[CG_MEN], k0[CG_MEN], d0[CG_MEN];
} cg;

static inline int cg_camps(const bc_bot *b)
{
	char r[64];

	bf_does(b, r, sizeof r);
	return !strncmp(r, "do camp", 7) && (r[7] == 0 || r[7] == ' ');
}

static inline void cg_look(const bs_sim *s, int men)
{
	int i;

	for (i = 0; i < men && i < CG_MEN; i++) {
		const bc_bot *b = bc_engine_bot(s->e, i);

		cg.camping[i] = s->p[i].alive && b && cg_camps(b);
		cg.k0[i] = s->p[i].kills;
		cg.d0[i] = s->p[i].deaths;
	}
}

static inline void cg_tally(const bs_sim *s, int men)
{
	int i;

	for (i = 0; i < men && i < CG_MEN; i++) {
		const bs_player *p = &s->p[i];
		int g = p->gun >= 0 && p->gun < CG_GUNS ? p->gun : 0, c = cg.camping[i];

		if (p->alive) cg.alive_s[g] += 1.0 / 60.0;
		cg.camp_s[g] += c / 60.0;
		cg.kills[g][c] += p->kills - cg.k0[i];
		cg.deaths[g][c] += p->deaths - cg.d0[i];
	}
}

static inline void cg_print(void)
{
	static const char *const name[CG_GUNS] = { "rifle", "smg", "shotgun" };
	int g;

	for (g = 0; g < CG_GUNS; g++) {
		double rest = cg.alive_s[g] - cg.camp_s[g];

		if (cg.alive_s[g] <= 0.0) continue;
		printf("camp, %-7s: %.0f of %.0f man-seconds (%.1f%%); camping %d kills %d deaths (%.2f kills a minute), else %d kills %d deaths (%.2f)\n",
		       name[g], cg.camp_s[g], cg.alive_s[g], 100.0 * cg.camp_s[g] / cg.alive_s[g], cg.kills[g][1], cg.deaths[g][1],
		       cg.camp_s[g] > 0.0 ? 60.0 * cg.kills[g][1] / cg.camp_s[g] : 0.0, cg.kills[g][0], cg.deaths[g][0],
		       rest > 0.0 ? 60.0 * cg.kills[g][0] / rest : 0.0);
	}
}

#endif
