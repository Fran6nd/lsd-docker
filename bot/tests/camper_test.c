/* camper_test.c -- a man camping far off, shooting a team down: answered.
 *
 * The owner, live (2026-12-09, babel): "when I camp 90 meters away from the
 * enemy tower they never fire back at me or try to attack me. But I can
 * shoot them down. Something is wrong. One of them should at least ping
 * me, and team-mates or him should clear me out."
 *
 * The world: babel_world.h, both stairs built. TEAM bots of team 1 play
 * babel; of team 2 there is one man, not a bot: on a tower CAMP voxels
 * from team 1's stair, a rifle, who shoots whoever of team 1 he sees,
 * as a good player does (on the body, a round every half second, never
 * out of rounds). Over SECS, measured: when he died, how many he killed,
 * the rounds fired at him, the pings put where he is, how many of team 1
 * came at him (within NEAR of his tower). What is held:
 *   - he is answered: ANSWERED rounds or more fired at him (2026-12-09,
 *     before the fix: 18 here, 7 to 10 at 100 to 105; a head with nothing to look at looked along
 *     its way, and a man past its opening range was not fired at);
 *   - he is called: a ping within 12 of him.
 * Said, not held yet: when he died, how many of team 1 came at him (the
 * team clearing him out is the next step). */
#include "babel_world.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { TEAM = 10, CAMPER = 40, SECS = 150, ANSWERED = 30 };
static float CAMP = 90.0f;
static const float NEAR = 30.0f;

int main(void)
{
	bs_sim *s = bs_new(BW_G, CAMPER + 1);
	bw_stairs st;
	int i, k, kills = 0, answered = 0, called = 0, came[TEAM] = { 0 }, goers = 0, was[TEAM], shots[TEAM];
	float cx, cy;
	double dead_at = -1.0;
	int top;

	if (getenv("CAMP")) CAMP = (float)atof(getenv("CAMP"));
	printf("babel: a man camping %.0f voxels from team 1's stair, shooting them\n", (double)CAMP);
	cx = 186.5f; cy = 255.5f + CAMP;
	bw_hills(s);
	bw_lay(s, 1, &st);
	top = bw_ground(s, (int)cx, (int)cy) - 12;
	bs_box(s, (int)cx - 1, (int)cy - 1, top, (int)cx + 1, (int)cy + 1, BW_G - 1, 1);    /* his tower, 3 x 3 */
	bs_start(s);
	bw_settings(s, &st);
	bw_tell(s, &st);
	s->respawn = 5.0;
	for (i = 0; i < TEAM; i++) {
		bs_add(s, i, 1, 1, 10, BL_GUN_RIFLE, 7300u + (uint32_t)i * 13u, 150.5f + (float)(i % 5) * 3.0f, 248.5f + (float)(i / 5) * 8.0f, 1.0f, 0.0f);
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
			/* the camper: the nearest of them he sees, on the body */
			float best = 128.0f;
			int t = -1;

			for (i = 0; i < TEAM; i++) {
				bl_vec3 e = { c->body.pos.x, c->body.pos.y, c->body.pos.z }, b = { s->p[i].body.pos.x, s->p[i].body.pos.y, s->p[i].body.pos.z };
				float dx = b.x - e.x, dy = b.y - e.y, dz = b.z - e.z, d = sqrtf(dx * dx + dy * dy + dz * dz);

				if (s->p[i].alive && d < best && bc_sight_clear(s->truth, e, b)) { best = d; t = i; }
			}
			if (t >= 0) {
				float dx = s->p[t].body.pos.x - c->body.pos.x, dy = s->p[t].body.pos.y - c->body.pos.y;
				float dz = s->p[t].body.pos.z - c->body.pos.z, l = sqrtf(dx * dx + dy * dy + dz * dz);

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

			if (b && b->wish.fire_pid == CAMPER) answered += s->p[i].shots - shots[i];
			shots[i] = s->p[i].shots;
			if (was[i] && !s->p[i].alive && s->p[i].hit_by == CAMPER) kills++;
			was[i] = s->p[i].alive;
			if (s->p[i].alive && dx * dx + dy * dy < NEAR * NEAR) came[i] = 1;
		}
		if (s->pings && fabsf(s->last_ping_at.x - cx) < 12.0f && fabsf(s->last_ping_at.y - cy) < 12.0f) called++;
		if (dead_at < 0.0 && !s->p[CAMPER].alive) {
			dead_at = s->time;
			s->p[CAMPER].respawn_at = 1e9;      /* (and he stays dead) */
		}
	}
	for (i = 0; i < TEAM; i++) goers += came[i];
	printf("  dead at %.0f s (-1: alive); he killed %d; rounds fired at him %d; pings at him %s; came at him %d of %d\n",
	       dead_at, kills, answered, called ? "yes" : "none", goers, TEAM);
	CHECK(answered >= ANSWERED);
	CHECK(called);
	bs_free(s);
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
