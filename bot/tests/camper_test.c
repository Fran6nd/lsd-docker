/* camper_test.c -- a man camping far off, shooting a team down: answered,
 * called, cleared out.
 *
 * The owner, live (2026-12-09, babel): "when I camp 90 meters away from the
 * enemy tower they never fire back at me or try to attack me. But I can
 * shoot them down. Something is wrong. One of them should at least ping
 * me, and team-mates or him should clear me out."
 *
 * The world: babel_world.h, both stairs built. TEAM bots of team 1 play
 * babel; of team 2 there is one man, not a bot: on a tower CAMP voxels
 * from team 1's stair, a rifle, who shoots whoever of team 1 he sees, as
 * a good player does (at the head, a round every half second, never out
 * of rounds; HEAD=0 in the environment: at the chest). GAMES games, each
 * with its own bots (CAMP=<voxels> moves him). In each, over SECS:
 * when he died, how many he killed, the rounds fired at him, the pings put
 * where he is, how many of team 1 came at him (within NEAR of his tower).
 * What is held, over the games:
 *   - he is answered: ANSWERED rounds or more fired at him a minute he
 *     lives, over the games (before 2026-12-09: 3 a minute; a head looked
 *     along its way, and a man past its opening range was not fired at);
 *   - he is called: a ping within 12 of him, in every game;
 *   - he is cleared out: dead within SECS in DEAD_MIN of the games or more
 *     (one of the four: over 16 games of campergames he dies in 11, on two
 *     engines that differ in what else the team builds, and the four here
 *     gave 3 on one and 1 on the other -- three of four was a bound the
 *     rate does not carry; none of four is what a team that never answers
 *     gives);
 *   - not by the whole team: GOERS_MAX at most came at him, in any game. */
#include "babel_world.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { TEAM = 10, CAMPER = 40, SECS = 150, GAMES = 4, ANSWERED = 8, DEAD_MIN = 1, GOERS_MAX = 4 };
static float CAMP = 90.0f;
static const float NEAR = 30.0f;

typedef struct { double dead_at; int kills, answered, called, goers; } camp_game;

static camp_game play(uint32_t seed, int head)
{
	bs_sim *s = bs_new(BW_G, CAMPER + 1);
	bw_stairs st;
	camp_game g;
	int i, k, came[TEAM] = { 0 }, was[TEAM], shots[TEAM], top;
	float cx = 186.5f, cy = 255.5f + CAMP;

	memset(&g, 0, sizeof g);
	g.dead_at = -1.0;
	bw_hills(s);
	bw_lay(s, 1, &st);
	top = bw_ground(s, (int)cx, (int)cy) - 12;
	bs_box(s, (int)cx - 1, (int)cy - 1, top, (int)cx + 1, (int)cy + 1, BW_G - 1, 1);    /* his tower, 3 x 3 */
	bs_start(s);
	bw_settings(s, &st);
	bw_tell(s, &st);
	s->respawn = 5.0;
	for (i = 0; i < TEAM; i++) {
		bs_add(s, i, 1, 1, 10, BL_GUN_RIFLE, seed * 1000u + (uint32_t)i * 13u, 150.5f + (float)(i % 5) * 3.0f,
		       248.5f + (float)(i / 5) * 8.0f, 1.0f, 0.0f);
		was[i] = 1;
		shots[i] = 0;
	}
	bs_add(s, CAMPER, 0, 2, 10, BL_GUN_RIFLE, 1, cx, cy, -1.0f, 0.0f);
	bc_body_place(&s->p[CAMPER].body, s->truth, cx, cy, top, 0);
	for (k = 0; k < 60 * SECS; k++) {
		bs_player *c = &s->p[CAMPER];

		for (i = 0; i < TEAM; i++) s->p[i].blocks = 50;
		if (k % 60 == 0) bw_tell(s, &st);
		c->script_fire = 0;
		if (c->alive) {
			/* the camper: the nearest of them he sees, aimed at */
			float best = 128.0f;
			int t = -1;

			for (i = 0; i < TEAM; i++) {
				bl_vec3 e = { c->body.pos.x, c->body.pos.y, c->body.pos.z }, b = { s->p[i].body.pos.x, s->p[i].body.pos.y, s->p[i].body.pos.z };
				float dx = b.x - e.x, dy = b.y - e.y, dz = b.z - e.z, d = sqrtf(dx * dx + dy * dy + dz * dz);

				if (s->p[i].alive && d < best && bc_sight_clear(s->truth, e, b)) { best = d; t = i; }
			}
			if (t >= 0) {
				float dx = s->p[t].body.pos.x - c->body.pos.x, dy = s->p[t].body.pos.y - c->body.pos.y;
				float dz = s->p[t].body.pos.z + (head ? 0.0f : 1.0f) - c->body.pos.z, l = sqrtf(dx * dx + dy * dy + dz * dz);

				c->ori.x = dx / l; c->ori.y = dy / l; c->ori.z = dz / l;
				c->tool = BL_TOOL_GUN;
				c->mag = 10;
				c->script_fire = 1;
			}
		}
		bs_step(s);
		for (i = 0; i < TEAM; i++) {
			const bc_bot *b = bc_engine_bot(s->e, i);
			float dx = s->p[i].body.pos.x - cx, dy = s->p[i].body.pos.y - cy;

			if (b && b->wish.fire_pid == CAMPER) g.answered += s->p[i].shots - shots[i];
			shots[i] = s->p[i].shots;
			if (was[i] && !s->p[i].alive && s->p[i].hit_by == CAMPER) g.kills++;
			was[i] = s->p[i].alive;
			if (s->p[i].alive && dx * dx + dy * dy < NEAR * NEAR) came[i] = 1;
		}
		if (s->pings && fabsf(s->last_ping_at.x - cx) < 12.0f && fabsf(s->last_ping_at.y - cy) < 12.0f) g.called = 1;
		if (g.dead_at < 0.0 && !s->p[CAMPER].alive) {
			g.dead_at = s->time;
			s->p[CAMPER].respawn_at = 1e9;      /* (and he stays dead) */
		}
	}
	for (i = 0; i < TEAM; i++) g.goers += came[i];
	bs_free(s);
	return g;
}

/* IN THE FIGHT, NOT A FAR SHOOTER (2026-12-09: with both teams playing,
 * the riflemen of the open fight -- 50 and more from the man they hit --
 * held the team's memory of a far shooter a quarter of the time, and the
 * camper lost it). On flat ground a man of team 2, 65 from a bot of team
 * 1, shoots it: with nobody of team 1 near him he is the far shooter; with
 * a man of team 1 standing 8 from him he is in the fight, and is not. */
static int far_from(int mate_near)
{
	bs_sim *s = bs_new(BW_G, CAMPER + 1);
	const bc_bot *b;
	int k, far = -2;

	bs_box(s, 100, 200, 40, 300, 300, BW_G - 1, 1);
	bs_start(s);
	bs_add(s, 0, 1, 1, 10, BL_GUN_RIFLE, 7, 150.5f, 250.5f, 1.0f, 0.0f);
	if (mate_near) bs_add(s, 1, 1, 1, 10, BL_GUN_RIFLE, 8, 207.5f, 250.5f, 1.0f, 0.0f);
	bs_add(s, CAMPER, 0, 2, 10, BL_GUN_RIFLE, 1, 215.5f, 250.5f, -1.0f, 0.0f);
	for (k = 0; k < 60 * 5 && far == -2; k++) {
		bs_player *c = &s->p[CAMPER], *v = &s->p[0];
		float dx = v->body.pos.x - c->body.pos.x, dy = v->body.pos.y - c->body.pos.y;
		float dz = v->body.pos.z + 1.0f - c->body.pos.z, l = sqrtf(dx * dx + dy * dy + dz * dz);

		c->ori.x = dx / l; c->ori.y = dy / l; c->ori.z = dz / l;
		c->tool = BL_TOOL_GUN;
		c->mag = 10;
		c->script_fire = 1;
		bs_step(s);
		if (s->p[0].hit_by == CAMPER && (b = bc_engine_bot(s->e, 0)) != NULL)
			far = bc_far_shooter(b, NULL);
	}
	bs_free(s);
	return far;
}

/* KEPT WHILE REMEMBERED (2026-12-15, tdm, the camper's scene with both
 * teams playing: riflemen of the open fight a moment out of it took the
 * team's memory of the camper a fifth of the time, and the two sent after
 * him turned to chase them). A man of team 2, 65 off and alone, hits a bot
 * of team 1 and is its far shooter; a second, 68 off and alone too, hits
 * it in the seconds after: the first is still the one. */
static int kept(void)
{
	bs_sim *s = bs_new(BW_G, CAMPER + 2);
	const bc_bot *b;
	int k, shooter = CAMPER, far = -2;

	bs_box(s, 100, 200, 40, 300, 300, BW_G - 1, 1);
	bs_start(s);
	bs_add(s, 0, 1, 1, 10, BL_GUN_RIFLE, 7, 150.5f, 250.5f, 1.0f, 0.0f);
	bs_add(s, CAMPER, 0, 2, 10, BL_GUN_RIFLE, 1, 215.5f, 250.5f, -1.0f, 0.0f);
	bs_add(s, CAMPER + 1, 0, 2, 10, BL_GUN_RIFLE, 2, 205.5f, 290.5f, -1.0f, 0.0f);
	for (k = 0; k < 60 * 10 && far == -2; k++) {
		bs_player *c = &s->p[shooter], *v = &s->p[0];
		float dx = v->body.pos.x - c->body.pos.x, dy = v->body.pos.y - c->body.pos.y;
		float dz = v->body.pos.z + 1.0f - c->body.pos.z, l = sqrtf(dx * dx + dy * dy + dz * dz);

		s->p[CAMPER].script_fire = s->p[CAMPER + 1].script_fire = 0;
		c->ori.x = dx / l; c->ori.y = dy / l; c->ori.z = dz / l;
		c->tool = BL_TOOL_GUN;
		c->mag = 10;
		c->script_fire = 1;
		bs_step(s);
		if (s->p[0].hit_by == shooter && shooter == CAMPER)
			shooter = CAMPER + 1;       /* the first has hit: the second shoots now */
		else if (s->p[0].hit_by == CAMPER + 1 && (b = bc_engine_bot(s->e, 0)) != NULL)
			far = bc_far_shooter(b, NULL);
	}
	bs_free(s);
	return far;
}

static int camp(void);

int main(void)
{
	int alone, in_fight;

	printf("a man 65 off shooting a bot: a far shooter alone, not one in the fight\n");
	alone = far_from(0);
	in_fight = far_from(1);
	printf("  alone: the team's far shooter %d; a man of the team 8 from him: %d\n", alone, in_fight);
	CHECK(alone == CAMPER);
	CHECK(in_fight == -1);
	printf("a far shooter remembered is kept: a second man's hit from afar does not take his place\n");
	alone = kept();
	printf("  after the second's hit, the team's far shooter %d (the first %d)\n", alone, CAMPER);
	CHECK(alone == CAMPER);
	return camp();
}

static int camp(void)
{
	int k, head = !getenv("HEAD") || atoi(getenv("HEAD")) != 0, dead = 0, answered = 0, called = 0, goers = 0, kills = 0;
	double lived = 0.0;

	if (getenv("CAMP")) CAMP = (float)atof(getenv("CAMP"));
	printf("babel: a man camping %.0f voxels from team 1's stair, shooting them at the %s, %d games\n", (double)CAMP,
	       head ? "head" : "chest", GAMES);
	for (k = 0; k < GAMES; k++) {
		camp_game g = play(73u + (uint32_t)k, head);

		printf("  game %d: dead at %.0f s (-1: alive); he killed %d; rounds fired at him %d; pings at him %s; came at him %d of %d\n",
		       k, g.dead_at, g.kills, g.answered, g.called ? "yes" : "none", g.goers, TEAM);
		dead += g.dead_at > 0.0;
		answered += g.answered;
		lived += g.dead_at > 0.0 ? g.dead_at : (double)SECS;
		called += g.called;
		kills += g.kills;
		if (g.goers > goers) goers = g.goers;
	}
	printf("  dead in %d of %d games, %.1f of team 1 killed by him a game, %.1f rounds at him a minute he lived, called in %d, at most %d came at him\n",
	       dead, GAMES, (double)kills / GAMES, 60.0 * answered / lived, called, goers);
	CHECK(60.0 * answered / lived >= ANSWERED);
	CHECK(called == GAMES);
	CHECK(dead >= DEAD_MIN);
	CHECK(goers <= GOERS_MAX);
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
