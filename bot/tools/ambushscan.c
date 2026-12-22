/* ambushscan.c -- where the shotgun's ambush finds close quarters, on the
 * modes' own grounds
 *
 *   ambushscan [-n hills seeds]
 *
 * For each ground -- the open field, the walled yard and the alley of the
 * tests (ambush_scene.h), modegames' town (town_world.h), babel's hills
 * with its platform and stairs (babel_world.h, seeds 1..n, 8 by default)
 * -- and each spawn on it, every floor within the shotgun's reach of the
 * spawn (each column, floors within 6 of the spawn's, as skill_ambush.c
 * looks): how many of its bearings meet a wall within that reach (bc_ambush_walls: a face 3 high over the ground
 * followed out, so a slope is no wall). It prints
 *
 *   share     how many floors keep each share of walled bearings (of 32), in
 *             eighths: the ground's close quarters against the bar
 *             (AMB_SHARE, 0.75), and the most walled floor;
 *   bars      the floors at or over 5/8, 6/8 (the bar), 7/8;
 *   rays      the same bar with 16 and 32 bearings against 64: the floors whose
 *             verdict changes (32 is AMB_BEARINGS);
 *   engine    the engine's own scan there (bc_ambush_think, one bot a team,
 *             6 s): floors looked at, close quarters, of them seen from
 *             beyond reach and seeing nothing of the way, spots kept; and
 *             the dearest think, two bots doing nothing else: what the
 *             scan costs a think on that ground.
 *
 * Run from bot/. What set AMB_SHARE and AMB_BEARINGS is in skill_ambush.c's
 * header; a new ground for the ambush is a scene here. */
#include "../tests/ambush_scene.h"
#include "../tests/babel_world.h"
#include "../tests/town_world.h"

enum { SPAN = 6, EIGHTHS = 8 };

static const int RAYS[3] = { 16, 32, 64 };

static void scan(const char *name, const bs_sim *s, int tent)
{
	const bc_map *m = s->truth;
	float r = bc_ambush_reach(), sx = s->tent[tent].x, sy = s->tent[tent].y;
	int z0 = (int)floorf(s->tent[tent].z + 2.25f + 0.5f), x, y, z, i;
	int share[EIGHTHS + 1] = { 0 }, bar[3] = { 0 }, differ[2] = { 0 }, floors = 0, most = 0;

	for (y = (int)floorf(sy - r); y <= (int)ceilf(sy + r); y++)
		for (x = (int)floorf(sx - r); x <= (int)ceilf(sx + r); x++) {
			float dx = (float)x + 0.5f - sx, dy = (float)y + 0.5f - sy;
			uint64_t st;

			if (x < 0 || y < 0 || x >= BC_MAP_X || y >= BC_MAP_Y || dx * dx + dy * dy > r * r || bc_map_is_water(m, x, y))
				continue;
			st = bc_map_stand_mask(m, x, y);
			for (z = z0 - SPAN; z <= z0 + SPAN; z++) {
				int w[3], v[3];

				if (z < 1 || z > BC_MAP_GROUND_Z || !((st >> z) & 1))
					continue;
				floors++;
				for (i = 0; i < 3; i++) {
					w[i] = bc_ambush_walls(m, x, y, z, RAYS[i]);
					v[i] = (float)w[i] >= 0.75f * (float)RAYS[i];
				}
				share[w[1] * EIGHTHS / 32]++;
				if (w[1] > most) most = w[1];
				for (i = 0; i < 3; i++) bar[i] += w[1] >= (5 + i) * 32 / EIGHTHS;
				differ[0] += v[0] != v[2];
				differ[1] += v[1] != v[2];
			}
		}
	printf("%-12s spawn %d: %5d floors; share", name, tent + 1, floors);
	for (i = 0; i <= EIGHTHS; i++) printf(" %d/8:%d", i, share[i]);
	printf("; most %d of 32\n", most);
	printf("%-12s          bars: 5/8 %d, 6/8 %d (the bar), 7/8 %d; bearings: 16 differ from 64 on %d, 32 on %d\n", "", bar[0], bar[1], bar[2],
	       differ[0], differ[1]);
}

static void engine(const char *name, bs_sim *s)
{
	int t;

	bs_add(s, 0, 1, 1, 6, BL_GUN_SHOTGUN, 11, s->tent[0].x + 2.0f, s->tent[0].y, 1, 0);
	bs_add(s, 1, 1, 2, 6, BL_GUN_SHOTGUN, 12, s->tent[1].x - 2.0f, s->tent[1].y, -1, 0);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nwait 1\n");
	bs_run(s, 6.0);
	for (t = 0; t < 2; t++) {
		const bc_ambush *a = &s->e->ambush[t];
		int i, spots = 0;

		for (i = 0; i < BC_AMBUSH_MAX; i++) spots += a->p[i].valid;
		printf("%-12s engine, by spawn %d: %s; %u floors looked at, close %u, seen from beyond reach %u, seeing none of the way %u; spots %d\n",
		       name, 2 - t, a->done ? "done" : "NOT DONE", a->looked, a->close, a->seen_far, a->blind, spots);
	}
	printf("%-12s engine: the dearest think %.2f ms of CPU (two bots doing nothing else: the scan's cost), %.3f ms a think\n", name,
	       s->think_max_cpu_us / 1000.0, s->think_us / 1000.0 / (6.0 * 60.0));
}

static void ground(const char *name, bs_sim *s)
{
	scan(name, s, 0);
	scan(name, s, 1);
	engine(name, s);
	bs_free(s);
}

static bs_sim *flat_scene(int which)
{
	bs_sim *s = bs_new(40, 4);

	s->have_tents = 1;
	s->tent[0].x = 150.5f; s->tent[0].y = 256.5f; s->tent[0].z = 40.0f - 2.25f;
	s->tent[1].x = 360.5f; s->tent[1].y = 256.5f; s->tent[1].z = 40.0f - 2.25f;
	if (which == 1) as_compound(s, NULL, 40, 360, 256, 15, 2);
	if (which == 2) as_alley(s, NULL, 40, 360, 256, 80);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	return s;
}

int main(int argc, char **argv)
{
	int n = 8, k;
	bs_sim *s;
	char name[32];

	if (argc == 3 && !strcmp(argv[1], "-n")) n = atoi(argv[2]);
	else if (argc != 1) {
		fprintf(stderr, "usage: ambushscan [-n hills seeds]\n");
		return 2;
	}
	printf("the shotgun's reach %.0f; a floor is close quarters with 24 of 32 bearings walled (6/8)\n", (double)bc_ambush_reach());
	ground("open", flat_scene(0));
	ground("yard", flat_scene(1));
	ground("alley", flat_scene(2));
	s = bs_new(TW_G, 4);
	tw_lay(s);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	ground("town", s);
	for (k = 1; k <= n; k++) {
		bw_stairs st;

		s = bs_new(BW_G, 4);
		bw_hills_seed(s, (uint32_t)k);
		bw_lay_kind(s, 0, 0, &st);
		bs_start(s);
		bw_settings(s, &st);
		bs_set(s, BL_NO_PLAYER, "leaders.per=0");
		snprintf(name, sizeof name, "hills %d", k);
		ground(name, s);
	}
	return 0;
}
