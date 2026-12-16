/* campergames.c -- a man camping far off, shooting a team down: who answers
 * him, who is sent after him and where they die, as a table
 *
 *   campergames [-k scene] [-c camper] [-n games] [-s first seed]
 *               [-t seconds] [-d voxels] [-f] [-v]
 *
 *     -k all     the scene: babel, tdm, ctf, or all three in turn
 *     -c aimbot  the camper: aimbot or bot (below)
 *     -n 4       games a scene, each with its own bots (seed, seed + 1, ...)
 *     -s 73      the first game's seed
 *     -t 150     simulated seconds a game
 *     -d 90      how far south of team 1's stair his tower stands
 *     -f         in babel, team 2's own bots too (tdm and ctf always have them)
 *     -v         a line a game too
 *
 * The owner, live (2026-12-09, babel): "when I camp 90 meters away from the
 * enemy tower they never fire back at me or try to attack me. But I can
 * shoot them down. ... One of them should at least ping me, and team-mates
 * or him should clear me out." The scenes are over the tests' hills
 * (tests/babel_world.h): babel, team 1's stair built, team 1 playing babel;
 * tdm and ctf, no stairs, the tents (in ctf the intels too) far west and
 * far east. Team 1 is TEAM bots of level 10 with rifles; team 2 has as many
 * from the east (in babel with -f only), and one man more, the camper, on
 * a 3 x 3 tower 12 high, -d south of team 1's stair:
 *
 *   aimbot  not a bot: standing on the tower's top, a round every half
 *           second at the head of the nearest of team 1 he sees within 128,
 *           never reloading. Nobody can beat him; what he measures is who
 *           is sent after him, how they go and where they die.
 *   bot     a bot of the best level whose tree is only `camp`, crouched in
 *           a hole a block deep in the tower's top so that only his head
 *           shows: he sees, reacts, aims, misses and reloads as the engine's
 *           best rifleman does; only where he is is scripted, and his
 *           reserve kept full. Team 1 kills him in 9 to 27 s, on master and
 *           on the commit before the camper's fixes alike (2026-12-16): he
 *           tells nothing of them apart, only that a bot camper is no match.
 *
 * Neither is the owner, who opens first at full reach and hits heads at 90:
 * no check in the suite stands on these games (tests/camper_test.c holds
 * the rules themselves). Run it from bot/; the trees are those of BC_TREES
 * or ./trees. Two builds or two trees are compared over the SAME seeds.
 *
 * A line a scene, over its games: in how many he died and the mean time;
 * his rounds, hits and kills a game; the rounds fired at him a minute he
 * lived, and of them by the men sent after him (the `far_shooter` duty);
 * the hits on him a game (a killing one too); the games he was pinged in;
 * the most of team 1 that came within NEAR of his tower in a game; the men
 * sent after him that he shot, for each death of his, how far from him they
 * died and the nearest any came; and the seconds, of those he lived, the
 * team's memory of a far shooter named him, and another. */
#include "../tests/babel_world.h"
#include <unistd.h>

enum { TEAM = 10, CAMPER = 40 };
enum { BABEL, TDM, CTF, SCENES };
static const char *const scene_name[SCENES] = { "babel", "tdm", "ctf" };
static const float NEAR = 30.0f;

static int games = 4, secs = 150, foes, bot_camper, verbose;
static unsigned seed0 = 73;
static float camp = 90.0f;

typedef struct {
	double dead_at;
	int kills, answered, called, goers, lived, mem_him, mem_other, duty_rounds, hits, duty_dead, his_rounds, his_hits;
	float duty_dead_d, nearest;
} camp_game;

static void tent(bs_sim *s, int team, float x, float y)
{
	s->tent[team - 1].x = x;
	s->tent[team - 1].y = y;
	s->tent[team - 1].z = (float)bw_ground(s, (int)x, (int)y) - 2.25f;
}

static int on_duty(const bs_sim *s, const bc_bot *b)
{
	return b && !strcmp(b->slot.name, "far_shooter") && s->e->now - b->slot.at <= 2.0;
}

/* the aimbot: the nearest of team 1 he sees, at the head */
static void aim(bs_sim *s)
{
	bs_player *c = &s->p[CAMPER];
	bl_vec3 e = { c->body.pos.x, c->body.pos.y, c->body.pos.z };
	float best = 128.0f;
	int i, t = -1;

	c->script_fire = 0;
	for (i = 0; i < TEAM; i++) {
		bl_vec3 b = { s->p[i].body.pos.x, s->p[i].body.pos.y, s->p[i].body.pos.z };
		float dx = b.x - e.x, dy = b.y - e.y, dz = b.z - e.z, d = sqrtf(dx * dx + dy * dy + dz * dz);

		if (s->p[i].alive && d < best && bc_sight_clear(s->truth, e, b)) { best = d; t = i; }
	}
	if (t >= 0) {
		float dx = s->p[t].body.pos.x - e.x, dy = s->p[t].body.pos.y - e.y, dz = s->p[t].body.pos.z - e.z;
		float l = sqrtf(dx * dx + dy * dy + dz * dz);

		c->ori.x = dx / l; c->ori.y = dy / l; c->ori.z = dz / l;
		c->tool = BL_TOOL_GUN;
		c->mag = 10;
		c->script_fire = 1;
	}
}

static camp_game play(int scene, uint32_t seed)
{
	bs_sim *s = bs_new(BW_G, CAMPER + 1);
	bw_stairs st;
	camp_game g;
	int i, k, came[TEAM] = { 0 }, was[TEAM], shots[TEAM], top, hp = 100, alive = 1;
	float cx = 186.5f, cy = 255.5f + camp;

	memset(&g, 0, sizeof g);
	g.dead_at = -1.0;
	g.nearest = -1.0f;
	bw_hills(s);
	if (scene == BABEL) bw_lay(s, 1, &st);
	top = bw_ground(s, (int)cx, (int)cy) - 12;
	bs_box(s, (int)cx - 1, (int)cy - 1, top, (int)cx + 1, (int)cy + 1, BW_G - 1, 1);    /* his tower, 3 x 3 */
	if (bot_camper) bc_map_set(s->truth, (int)cx, (int)cy, top, 0);   /* the hole his head shows from */
	if (scene != BABEL) {
		s->have_tents = 1;
		tent(s, 1, 140.5f, 256.5f);
		tent(s, 2, 370.5f, 256.5f);
		if (scene == CTF) bs_ctf(s, 132, 262, 138, 268, 372, 244, 378, 250);
	}
	bs_start(s);
	if (scene == BABEL) {
		bw_settings(s, &st);
		bw_tell(s, &st);
	} else {
		bs_set(s, BL_NO_PLAYER, scene == CTF ? "tree=ctf" : "tree=tdm");
	}
	s->respawn = 5.0;
	for (i = 0; i < TEAM; i++) {
		bs_add(s, i, 1, 1, 10, BL_GUN_RIFLE, seed * 1000u + (uint32_t)i * 13u, 150.5f + (float)(i % 5) * 3.0f,
		       248.5f + (float)(i / 5) * 8.0f, 1.0f, 0.0f);
		was[i] = 1;
		shots[i] = 0;
	}
	for (i = 0; (scene != BABEL || foes) && i < TEAM; i++)       /* team 2's own bots, from the east */
		bs_add(s, TEAM + i, 1, 2, 10, BL_GUN_RIFLE, seed * 1000u + 500u + (uint32_t)i * 13u, 362.5f - (float)(i % 5) * 3.0f,
		       248.5f + (float)(i / 5) * 8.0f, -1.0f, 0.0f);
	bs_add(s, CAMPER, bot_camper, 2, 10, BL_GUN_RIFLE, 1, cx, cy, -1.0f, 0.0f);
	if (bot_camper) bs_set(s, CAMPER, "tree=tree camper:\ndo camp 1000 1000\n");
	bc_body_place(&s->p[CAMPER].body, s->truth, cx, cy, top + bot_camper, bot_camper);
	for (k = 0; k < 60 * secs; k++) {
		bs_player *c = &s->p[CAMPER];

		for (i = 0; i < TEAM; i++) s->p[i].blocks = 50;
		if (scene == BABEL && k % 60 == 0) bw_tell(s, &st);
		if (c->alive && bot_camper) {
			/* only where he is is scripted: in his hole */
			float dx = c->body.pos.x - cx, dy = c->body.pos.y - cy;

			if (dx * dx + dy * dy > 0.25f) bc_body_place(&c->body, s->truth, cx, cy, top + 1, 1);
			c->reserve = 50;
		} else if (c->alive) {
			aim(s);
		}
		bs_step(s);
		for (i = 0; i < TEAM; i++) {
			const bc_bot *b = bc_engine_bot(s->e, i);
			float dx = s->p[i].body.pos.x - cx, dy = s->p[i].body.pos.y - cy, d = sqrtf(dx * dx + dy * dy);

			if (b && b->wish.fire_pid == CAMPER) {
				g.answered += s->p[i].shots - shots[i];
				if (on_duty(s, b)) g.duty_rounds += s->p[i].shots - shots[i];
			}
			shots[i] = s->p[i].shots;
			if (was[i] && !s->p[i].alive && s->p[i].hit_by == CAMPER) {
				g.kills++;
				if (on_duty(s, b)) {
					g.duty_dead++;
					g.duty_dead_d += d;
				}
			}
			if (s->p[i].alive && on_duty(s, b) && (g.nearest < 0.0f || d < g.nearest)) g.nearest = d;
			was[i] = s->p[i].alive;
			if (s->p[i].alive && d < NEAR) came[i] = 1;
		}
		if (k % 60 == 0 && c->alive) {      /* what the team's memory of a far shooter names, a second he lives */
			const bc_bot *b0 = bc_engine_bot(s->e, 0);
			int fp = b0 ? bc_far_shooter(b0, NULL) : -1;

			g.lived++;
			g.mem_him += fp == CAMPER;
			g.mem_other += fp >= 0 && fp != CAMPER;
		}
		if (s->pings && fabsf(s->last_ping_at.x - cx) < 12.0f && fabsf(s->last_ping_at.y - cy) < 12.0f) g.called = 1;
		/* a hit on him: hp lost, or killed outright (a head shot from full) */
		if (alive && (!c->alive || c->hp < hp) && c->hit_by >= 0 && c->hit_by < TEAM) g.hits++;
		hp = c->alive ? c->hp : 0;
		alive = c->alive;
		if (g.dead_at < 0.0 && !c->alive) {
			g.dead_at = s->time;
			c->respawn_at = 1e9;        /* (and he stays dead) */
		}
	}
	for (i = 0; i < TEAM; i++) g.goers += came[i];
	g.his_rounds = s->p[CAMPER].shots;
	g.his_hits = s->p[CAMPER].hits;
	bs_free(s);
	return g;
}

static void scene(int sc)
{
	int k, dead = 0, answered = 0, called = 0, goers = 0, kills = 0, duty = 0, hits = 0, duty_dead = 0, rounds = 0, his_hits = 0;
	int lived_s = 0, mem_him = 0, mem_other = 0;
	double lived = 0.0, dead_t = 0.0, dd = 0.0;
	float nearest = -1.0f;

	printf("%s: a man camping %.0f voxels from team 1's stair (%s), %d games\n", scene_name[sc], (double)camp,
	       bot_camper ? "bot" : "aimbot", games);
	for (k = 0; k < games; k++) {
		camp_game g = play(sc, seed0 + (uint32_t)k);

		if (verbose)
			printf("  game %d: dead at %.0f s (-1: alive); he fired %d, hit %d, killed %d; rounds at him %d (%d by the men sent after him), "
			       "hits on him %d; pinged %s; came at him %d of %d; the men sent after him: %d shot by him, %.0f from him, the nearest %.0f; "
			       "the team's far shooter, of his %d s: him %d, another %d\n",
			       k, g.dead_at, g.his_rounds, g.his_hits, g.kills, g.answered, g.duty_rounds, g.hits, g.called ? "yes" : "no",
			       g.goers, TEAM, g.duty_dead, g.duty_dead ? (double)(g.duty_dead_d / (float)g.duty_dead) : -1.0, (double)g.nearest,
			       g.lived, g.mem_him, g.mem_other);
		dead += g.dead_at > 0.0;
		dead_t += g.dead_at > 0.0 ? g.dead_at : 0.0;
		lived += g.dead_at > 0.0 ? g.dead_at : (double)secs;
		answered += g.answered;
		duty += g.duty_rounds;
		hits += g.hits;
		called += g.called;
		kills += g.kills;
		rounds += g.his_rounds;
		his_hits += g.his_hits;
		duty_dead += g.duty_dead;
		dd += g.duty_dead_d;
		lived_s += g.lived;
		mem_him += g.mem_him;
		mem_other += g.mem_other;
		if (g.nearest >= 0.0f && (nearest < 0.0f || g.nearest < nearest)) nearest = g.nearest;
		if (g.goers > goers) goers = g.goers;
	}
	printf("  dead in %d of %d games (at %.0f s on average); a game he fired %.1f, hit %.1f, killed %.1f\n", dead, games,
	       dead ? dead_t / dead : -1.0, (double)rounds / games, (double)his_hits / games, (double)kills / games);
	printf("  rounds at him %.1f a minute he lived (%.1f by the men sent after him), hits on him %.1f a game, pinged in %d, "
	       "at most %d came within %.0f\n",
	       60.0 * answered / lived, 60.0 * duty / lived, (double)hits / games, called, goers, (double)NEAR);
	printf("  the men sent after him: %d shot by him, for his %d deaths, %.0f from him on average; the nearest any came %.0f\n",
	       duty_dead, dead, duty_dead ? dd / duty_dead : -1.0, (double)nearest);
	printf("  the team's far shooter, of his %d s alive: him %d, another %d\n", lived_s, mem_him, mem_other);
}

int main(int argc, char **argv)
{
	const char *only = NULL;
	int c, sc;

	while ((c = getopt(argc, argv, "k:c:n:s:t:d:fv")) != -1) {
		switch (c) {
		case 'k': only = strcmp(optarg, "all") ? optarg : NULL; break;
		case 'c': bot_camper = !strcmp(optarg, "bot"); break;
		case 'n': games = atoi(optarg); break;
		case 's': seed0 = (unsigned)strtoul(optarg, NULL, 10); break;
		case 't': secs = atoi(optarg); break;
		case 'd': camp = (float)atof(optarg); break;
		case 'f': foes = 1; break;
		case 'v': verbose = 1; break;
		default:
			fprintf(stderr, "usage: campergames [-k babel|tdm|ctf|all] [-c aimbot|bot] [-n games] [-s seed] [-t secs] [-d voxels] [-f] [-v]\n");
			return 2;
		}
	}
	if (games < 1 || secs < 1) return 2;
	for (sc = 0; sc < SCENES; sc++)
		if (!only || !strcmp(only, scene_name[sc])) scene(sc);
	return 0;
}
