/* caller.h -- a person of team 1 who pings his team (for modegames.c and
 * babelgames.c): "Suppress" on a man of theirs the team sees, "Destroy
 * this" on a structure of theirs, as the pie's wedges send them (the
 * English label, lib_callouts' callouts_canonical) -- and what came of it.
 *
 * He stands at his team's base and does nothing else; every `every`
 * seconds he makes the next call of the kinds he was given, in turn
 * (every 0: none ever, a man more on team 1 and no more -- the table to
 * read a calling one against):
 *   suppress  where he last saw a man of team 2, within CL_LOST seconds,
 *             whom none of team 1's bots sees now (behind a window, round
 *             a wall's edge, gone to cover): at his feet as they were then,
 *             the latest seen of such men; none: none made;
 *   destroy   on the top of a block team 2 built, open to the air, the
 *             nearest to team 1's bots; none: none made.
 * cl_start(), before the first step: who he is and where. cl_tick() after
 * every step. cl_print() says, by kind, over all the games:
 *   made      the calls made, and those not for want of a target;
 *   taken     the calls some bot took, and the takers a call;
 *   at it     man-seconds of takers running the call's word (`do suppress`,
 *             `do destroy`), their rounds then, the men of theirs they hit
 *             then, and how many of them died while the call lasted;
 *   suppress  the calls in which the man called on was hit by one of them;
 *   destroy   the blocks of the structures taken on (theirs, joined to the
 *             block, as `destroy` finds them: at most BC_DESTROY_MOST), and
 *             how many were down when the call ended (its life, or no
 *             taker held it any more). */
#ifndef CALLER_H
#define CALLER_H

#include "backforth.h"

enum { CL_SUPPRESS = 0, CL_DESTROY = 1, CL_KINDS = 2, CL_PART = 256, CL_TAKERS = 8 };
#define CL_LOST 3.0   /* seconds a man he saw is still worth a call where he was */
#define CL_SIGHT 120.0f
#define CL_WORDS 24

typedef struct cl_call {
	int on, kind, target, target_hp, n_takers, takers[CL_TAKERS], hit;
	double at, until;
	int n_part, part[CL_PART][3];
	char was[64][24];              /* what each bot ran when the call was made (two words) */
} cl_call;

static struct {
	int pid, kinds, next_kind, men;
	double every, next_at;
	cl_call call;
	/* over all the games, by kind */
	int made[CL_KINDS], none[CL_KINDS], taken[CL_KINDS], takers[CL_KINDS], hits[CL_KINDS], died[CL_KINDS], target_hit;
	double at_s[CL_KINDS];
	long rounds[CL_KINDS], part_n, part_down;
	int shots0[64], hits0[64], deaths0[64];
	double seen_at[BL_MAX_PLAYERS];      /* when he last saw each man, and where (his feet) */
	float seen_pos[BL_MAX_PLAYERS][3];
	char left[CL_KINDS][CL_WORDS][24];   /* what the takers left for a call, and how many times */
	int left_n[CL_KINDS][CL_WORDS], lefts[CL_KINDS];
} cl;

static const char *const CL_NAME[CL_KINDS] = { "suppress", "destroy" };

/* the caller is pid `pid`, a person of team 1 standing at (x, y); the bots
 * are pids 0 .. men - 1; kinds: 1 << CL_SUPPRESS | 1 << CL_DESTROY */
static inline void cl_start(bs_sim *s, int pid, float x, float y, int men, int kinds, double every)
{
	int k;

	cl.pid = pid;
	cl.men = men < 64 ? men : 64;
	cl.kinds = kinds;
	cl.every = every;
	cl.next_at = every;
	cl.next_kind = 0;
	memset(&cl.call, 0, sizeof cl.call);
	for (k = 0; k < BL_MAX_PLAYERS; k++) cl.seen_at[k] = -1e9;
	if (every >= 0.0) bs_add(s, pid, 0, 1, 5, BL_GUN_RIFLE, 1, x, y, 1, 0);
}

static inline int cl_answering(const bs_sim *s, int i, int kind)
{
	const bc_bot *b = bc_engine_bot(s->e, i);
	char r[64];

	if (!b || !s->p[i].alive) return 0;
	bf_does(b, r, sizeof r);
	return !strncmp(r, kind == CL_SUPPRESS ? "do suppress" : "do destroy", kind == CL_SUPPRESS ? 11 : 10);
}

static inline int cl_sees(const bs_sim *s, const bs_player *p, const bs_player *t)
{
	bl_vec3 a, b;
	float dx = p->body.pos.x - t->body.pos.x, dy = p->body.pos.y - t->body.pos.y;

	if (dx * dx + dy * dy > CL_SIGHT * CL_SIGHT) return 0;
	a.x = p->body.pos.x; a.y = p->body.pos.y; a.z = p->body.pos.z;
	b.x = t->body.pos.x; b.y = t->body.pos.y; b.z = t->body.pos.z;
	return bc_sight_clear(s->truth, a, b);
}

/* what he sees of team 2, every tick: who, when, where */
static inline void cl_look(const bs_sim *s)
{
	const bs_player *me = &s->p[cl.pid];
	int j;

	if (!me->used || !me->alive) return;
	for (j = 0; j < BL_MAX_PLAYERS; j++) {
		const bs_player *t = &s->p[j];

		if (!t->used || !t->alive || t->team != 2 || !cl_sees(s, me, t)) continue;
		cl.seen_at[j] = s->time;
		cl.seen_pos[j][0] = t->body.pos.x;
		cl.seen_pos[j][1] = t->body.pos.y;
		cl.seen_pos[j][2] = bc_body_feet(&t->body);
	}
}

/* the man of team 2 he saw last, within CL_LOST, alive and seen by none of
 * team 1's bots now; -1 none */
static inline int cl_lost_enemy(const bs_sim *s)
{
	int best = -1, j, i;

	for (j = 0; j < BL_MAX_PLAYERS; j++) {
		const bs_player *t = &s->p[j];
		int seen = 0;

		if (!t->used || !t->alive || t->team != 2 || s->time - cl.seen_at[j] > CL_LOST) continue;
		for (i = 0; i < cl.men && !seen; i++) {
			const bs_player *p = &s->p[i];

			seen = p->used && p->alive && p->team == 1 && cl_sees(s, p, t);
		}
		if (!seen && (best < 0 || cl.seen_at[j] > cl.seen_at[best])) best = j;
	}
	return best;
}

/* as much of `from` as fits in n, cut short if longer */
static inline void cl_copy(char *w, size_t n, const char *from)
{
	size_t len = strlen(from);

	if (len >= n) len = n - 1;
	memcpy(w, from, len);
	w[len] = 0;
}

/* its word, the first two words of it ("do fetch") */
static inline void cl_word(const bs_sim *s, int i, char *w, size_t n)
{
	const bc_bot *b = bc_engine_bot(s->e, i);
	char r[64], *sp;

	if (!b || !s->p[i].alive) { cl_copy(w, n, "(dead)"); return; }
	bf_does(b, r, sizeof r);
	sp = strchr(r, ' ');
	if (sp) sp = strchr(sp + 1, ' ');
	if (sp) *sp = 0;
	cl_copy(w, n, r[0] ? r : "(nothing)");
}

static inline void cl_left(int kind, const char *w)
{
	int k;

	cl.lefts[kind]++;
	for (k = 0; k < CL_WORDS && cl.left_n[kind][k]; k++)
		if (!strcmp(cl.left[kind][k], w)) { cl.left_n[kind][k]++; return; }
	if (k == CL_WORDS) k = CL_WORDS - 1;   /* full: the last row holds the rest */
	if (!cl.left_n[kind][k]) cl_copy(cl.left[kind][k], sizeof cl.left[kind][k], w);
	cl.left_n[kind][k]++;
}

static inline int cl_theirs(const bs_sim *s, int x, int y, int z)
{
	return bc_map_in(x, y, z) && bs_block_team(s, x, y, z) == 2;
}

/* a block of team 2's open to the air above, the nearest to team 1's bots
 * (the sum of the distances to the living); 0 none */
static inline int cl_their_block(const bs_sim *s, int v[3])
{
	int x, y, z, i, found = 0;
	float best = 1e30f;

	if (!s->built) return 0;
	for (z = 1; z < 64; z++)
		for (y = 0; y < 512; y++)
			for (x = 0; x < 512; x++) {
				float d = 0.0f;
				int men = 0;

				if (s->built[(size_t)z * BC_MAP_XY + (size_t)y * 512 + (size_t)x] != 2 || !cl_theirs(s, x, y, z) ||
				    bc_map_solid(s->truth, x, y, z - 1))
					continue;
				for (i = 0; i < cl.men; i++) {
					const bs_player *p = &s->p[i];
					float dx = p->body.pos.x - (float)x, dy = p->body.pos.y - (float)y;

					if (!p->used || !p->alive || p->team != 1) continue;
					d += sqrtf(dx * dx + dy * dy);
					men++;
				}
				if (men && d / (float)men < best) { best = d / (float)men; v[0] = x; v[1] = y; v[2] = z; found = 1; }
			}
	return found;
}

/* the structure of theirs joined to v, face to face, as destroy finds it */
static inline void cl_structure(const bs_sim *s, cl_call *c, const int v[3])
{
	static const int F[6][3] = { {1,0,0}, {-1,0,0}, {0,1,0}, {0,-1,0}, {0,0,1}, {0,0,-1} };
	int k, f, j;

	c->n_part = 0;
	c->part[c->n_part][0] = v[0]; c->part[c->n_part][1] = v[1]; c->part[c->n_part][2] = v[2];
	c->n_part++;
	for (k = 0; k < c->n_part && c->n_part < CL_PART; k++)
		for (f = 0; f < 6 && c->n_part < CL_PART; f++) {
			int x = c->part[k][0] + F[f][0], y = c->part[k][1] + F[f][1], z = c->part[k][2] + F[f][2], had = 0;

			if (!cl_theirs(s, x, y, z)) continue;
			for (j = 0; j < c->n_part && !had; j++) had = c->part[j][0] == x && c->part[j][1] == y && c->part[j][2] == z;
			if (had) continue;
			c->part[c->n_part][0] = x; c->part[c->n_part][1] = y; c->part[c->n_part][2] = z;
			c->n_part++;
		}
}

static inline void cl_end(const bs_sim *s)
{
	cl_call *c = &cl.call;
	int k;

	if (c->kind == CL_DESTROY && c->n_takers > 0) {
		cl.part_n += c->n_part;
		for (k = 0; k < c->n_part; k++) cl.part_down += !cl_theirs(s, c->part[k][0], c->part[k][1], c->part[k][2]);
	}
	if (c->kind == CL_SUPPRESS) cl.target_hit += c->hit;
	c->on = 0;
}

static inline void cl_tick(bs_sim *s)
{
	cl_call *c = &cl.call;
	int i, k, held = 0;

	if (cl.every <= 0.0) return;
	cl_look(s);
	if (c->on) {
		if (c->n_takers == 0 && s->time >= c->at + 0.2) {
			/* who took it: a bot of team 1 holding a ping at the place */
			for (i = 0; i < cl.men; i++) {
				const bc_bot *b = bc_engine_bot(s->e, i);

				if (b && b->ping.taken && s->p[i].team == 1 && s->e->now < b->ping.until && b->ping.by == cl.pid &&
				    b->ping.kind == (c->kind == CL_SUPPRESS ? BC_PING_SUPPRESS : BC_PING_DESTROY) && c->n_takers < CL_TAKERS) {
					c->takers[c->n_takers++] = i;
					cl_left(c->kind, c->was[i]);
					cl.shots0[i] = s->p[i].shots; cl.hits0[i] = s->p[i].hits; cl.deaths0[i] = s->p[i].deaths;
				}
			}
			cl.taken[c->kind] += c->n_takers > 0;
			cl.takers[c->kind] += c->n_takers;
			if (!c->n_takers) { cl_end(s); return; }
		}
		for (k = 0; k < c->n_takers; k++) {
			const bc_bot *b;

			i = c->takers[k];
			b = bc_engine_bot(s->e, i);
			if (cl_answering(s, i, c->kind)) {
				cl.at_s[c->kind] += 1.0 / 60.0;
				cl.rounds[c->kind] += s->p[i].shots - cl.shots0[i];
				cl.hits[c->kind] += s->p[i].hits - cl.hits0[i];
			}
			cl.died[c->kind] += s->p[i].deaths - cl.deaths0[i];
			cl.shots0[i] = s->p[i].shots; cl.hits0[i] = s->p[i].hits; cl.deaths0[i] = s->p[i].deaths;
			held |= b && b->ping.taken && s->e->now < b->ping.until && b->ping.by == cl.pid;
		}
		if (c->kind == CL_SUPPRESS && c->target >= 0) {
			const bs_player *t = &s->p[c->target];

			/* (hurt, or dead and gone: hp to 0 or a new life's 100 after) */
			if ((t->hp < c->target_hp || (!t->alive && c->target_hp > 0)) && t->hit_by >= 0 && t->hit_by < BL_MAX_PLAYERS &&
			    s->p[t->hit_by].team == 1)
				c->hit = 1;
			c->target_hp = t->alive ? t->hp : 0;
		}
		if (s->time >= c->until || (c->n_takers && !held)) cl_end(s);
		return;
	}
	if (s->time < cl.next_at || !s->p[cl.pid].alive) return;
	cl.next_at = s->time + cl.every;
	for (k = 0; k < CL_KINDS; k++) {
		int kind = (cl.next_kind + k) % CL_KINDS;

		if (cl.kinds & (1 << kind)) { cl.next_kind = kind; break; }
	}
	c->kind = cl.next_kind;
	cl.next_kind = (cl.next_kind + 1) % CL_KINDS;
	memset(c->takers, 0, sizeof c->takers);
	c->n_takers = 0;
	c->hit = 0;
	c->target = -1;
	if (c->kind == CL_SUPPRESS) {
		int t = cl_lost_enemy(s);

		if (t < 0) { cl.none[CL_SUPPRESS]++; return; }
		c->target = t;
		c->target_hp = s->p[t].hp;
		c->until = s->time + 15.0;
		bs_ping(s, cl.pid, cl.seen_pos[t][0], cl.seen_pos[t][1], cl.seen_pos[t][2] - 1.0f, "Suppress");
	} else {
		int v[3] = { 0, 0, 0 };

		if (!cl_their_block(s, v)) { cl.none[CL_DESTROY]++; return; }
		cl_structure(s, c, v);
		c->until = s->time + 60.0;
		bs_ping(s, cl.pid, (float)v[0] + 0.5f, (float)v[1] + 0.5f, (float)v[2], "Destroy this");
	}
	for (i = 0; i < cl.men; i++) cl_word(s, i, c->was[i], sizeof c->was[i]);
	cl.made[c->kind]++;
	c->on = 1;
	c->at = s->time;
}

/* the game is over: the call under way ends with it */
static inline void cl_finish(const bs_sim *s)
{
	if (cl.call.on) cl_end(s);
}

static inline void cl_print(void)
{
	int k;

	if (cl.every < 0.0) return;
	if (cl.every == 0.0) {
		printf("calls: a person of team 1 at its base, silent\n");
		return;
	}
	printf("calls: a person of team 1 at its base, a call every %.0f s\n", cl.every);
	for (k = 0; k < CL_KINDS; k++) {
		if (!(cl.kinds & (1 << k))) continue;
		printf("  %-8s made %d (%d not, no target); taken %d, %.1f takers a call; at it %.0f man-seconds, %ld rounds, %d men of theirs hit, %d died during the call",
		       CL_NAME[k], cl.made[k], cl.none[k], cl.taken[k], cl.taken[k] ? (double)cl.takers[k] / cl.taken[k] : 0.0, cl.at_s[k],
		       cl.rounds[k], cl.hits[k], cl.died[k]);
		if (k == CL_SUPPRESS) printf("; the man called on hit by the team in %d calls", cl.target_hit);
		if (k == CL_DESTROY) printf("; of the structures taken on %ld blocks, %ld down at the call's end", cl.part_n, cl.part_down);
		printf("\n");
		if (cl.lefts[k]) {
			int j, done[CL_WORDS] = { 0 };

			printf("           the takers left for it:");
			for (j = 0; j < CL_WORDS; j++) {   /* most first */
				int m = -1, q;

				for (q = 0; q < CL_WORDS; q++)
					if (cl.left_n[k][q] && !done[q] && (m < 0 || cl.left_n[k][q] > cl.left_n[k][m])) m = q;
				if (m < 0) break;
				done[m] = 1;
				printf("%s %s %d", j ? "," : "", cl.left[k][m], cl.left_n[k][m]);
			}
			printf("\n");
		}
	}
}

#endif
