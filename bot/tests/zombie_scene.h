/* zombie_scene.h -- a man where zombies have no way to him, and the horde
 *
 * The horde as the server makes it (catalog/gamemodes/zombie): bots of the
 * tree zombie, no round in the gun or beside it, no grenade, no block
 * (the server's doing, kept here each tick), the mode's `zombie_dig` told
 * to the tree, each zombie's routes told theirs (`edit`), and where the man
 * is known to all (`knows`). He is a person who stands where he is and does
 * nothing. What he stands on is one of the SCENES: what players make, or
 * find, to be out of reach.
 *
 * Used by zombie_tower_test.c (some of them, bounded) and by
 * tools/hordegames.c (all of them, many seeds, as a table). */
#ifndef ZOMBIE_SCENE_H
#define ZOMBIE_SCENE_H

#include "brain_sim.h"

enum { ZS_G = 40, ZS_MAN = 0, ZS_HORDE = 20, ZS_MAX = 30, ZS_X = 300, ZS_Y = 256 };

typedef struct zs_scene { const char *name; int h; void (*lay)(bs_sim *s, int h); } zs_scene;

/* solid from the ground up to h over it, n voxels on x by m on y, the man's
 * column the middle (or just short of it) */
static inline void zs_block(bs_sim *s, int n, int m, int h)
{
	int x0 = ZS_X - (n - 1) / 2, y0 = ZS_Y - (m - 1) / 2;

	bs_box(s, x0, y0, ZS_G - h, x0 + n - 1, y0 + m - 1, ZS_G - 1, 1);
}

static inline void zs_ground(bs_sim *s, int h) { (void)s; (void)h; }
static inline void zs_pillar(bs_sim *s, int h) { zs_block(s, 1, 1, h); }
static inline void zs_tower2(bs_sim *s, int h) { zs_block(s, 2, 2, h); }
static inline void zs_tower3(bs_sim *s, int h) { zs_block(s, 3, 3, h); }
static inline void zs_wall3(bs_sim *s, int h) { zs_block(s, 3, 15, h); }

/* a pillar with a platform of 3x3 on it */
static inline void zs_platform(bs_sim *s, int h)
{
	zs_block(s, 1, 1, h);
	bs_box(s, ZS_X - 1, ZS_Y - 1, ZS_G - h, ZS_X + 1, ZS_Y + 1, ZS_G - h, 1);
}

/* a house of 9x9, walls one thick, a flat roof, a door two wide: the man in
 * the middle of the roof */
static inline void zs_house(bs_sim *s, int h)
{
	zs_block(s, 9, 9, h);
	bs_box(s, ZS_X - 3, ZS_Y - 3, ZS_G - h + 1, ZS_X + 3, ZS_Y + 3, ZS_G - 1, 0);
	bs_box(s, ZS_X + 4, ZS_Y, ZS_G - 3, ZS_X + 4, ZS_Y + 1, ZS_G - 1, 0);
}

/* a plateau with sheer sides, the man five voxels in from its edge */
static inline void zs_ledge(bs_sim *s, int h)
{
	bs_box(s, ZS_X - 40, ZS_Y - 25, ZS_G - h, ZS_X + 5, ZS_Y + 25, ZS_G - 1, 1);
}

/* a floor of 11x11 on four legs: the man in its middle is seen from nowhere
 * near, and the fewest blocks that hold him are four */
static inline void zs_deck(bs_sim *s, int h)
{
	int k;

	bs_box(s, ZS_X - 5, ZS_Y - 5, ZS_G - h, ZS_X + 5, ZS_Y + 5, ZS_G - h, 1);
	for (k = 0; k < 4; k++) {
		int x = ZS_X + (k & 1 ? 4 : -4), y = ZS_Y + (k & 2 ? 4 : -4);

		bs_box(s, x, y, ZS_G - h, x, y, ZS_G - 1, 1);
	}
}

static const zs_scene ZS_SCENES[] = {
	{ "on the ground", 0, zs_ground },
	{ "pillar 3 high", 3, zs_pillar }, { "pillar 4 high", 4, zs_pillar }, { "pillar 5 high", 5, zs_pillar },
	{ "pillar 6 high", 6, zs_pillar }, { "pillar 7 high", 7, zs_pillar }, { "pillar 8 high", 8, zs_pillar },
	{ "pillar 20 high", 20, zs_pillar }, { "platform 10 high", 10, zs_platform },
	{ "tower 2x2, 4 high", 4, zs_tower2 }, { "tower 2x2, 6 high", 6, zs_tower2 }, { "tower 2x2, 10 high", 10, zs_tower2 },
	{ "tower 3x3, 4 high", 4, zs_tower3 }, { "tower 3x3, 6 high", 6, zs_tower3 }, { "tower 3x3, 10 high", 10, zs_tower3 },
	{ "house roof, 5 high", 5, zs_house }, { "house roof, 8 high", 8, zs_house },
	{ "deck, 8 high", 8, zs_deck }, { "deck, 14 high", 14, zs_deck },
	{ "wall 3x15, 6 high", 6, zs_wall3 }, { "wall 3x15, 10 high", 10, zs_wall3 },
	{ "plateau, 4 high", 4, zs_ledge }, { "plateau, 6 high", 6, zs_ledge }, { "plateau, 12 high", 12, zs_ledge },
};
enum { ZS_SCENES_N = (int)(sizeof ZS_SCENES / sizeof ZS_SCENES[0]) };

/* The scene laid, the man in it, `n` zombies on the ground 32 to 60 voxels
 * off all round him, as the mode puts them. */
static inline bs_sim *zs_new(const zs_scene *sc, int n, int dig, uint32_t seed)
{
	bs_sim *s = bs_new(ZS_G, ZS_MAX + 2);
	bc_rng r;
	int i;

	sc->lay(s, sc->h);
	bs_start(s);
	bs_add(s, ZS_MAN, 0, 1, 5, BL_GUN_RIFLE, 1, (float)ZS_X + 0.5f, (float)ZS_Y + 0.5f, 1, 0);
	bc_rng_seed(&r, seed, 3);
	for (i = 1; i <= n; i++) {
		float x, y;

		do {
			float a = bc_rng_range(&r, -3.14159f, 3.14159f), d = bc_rng_range(&r, 32.0f, 60.0f);

			x = (float)ZS_X + 0.5f + d * cosf(a);
			y = (float)ZS_Y + 0.5f + d * sinf(a);
		} while (bc_map_solid(s->truth, (int)x, (int)y, ZS_G - 1));

		bs_add(s, i, 1, 2, 10, BL_GUN_RIFLE, seed * 1000u + (uint32_t)i, x, y, -1, 0);
		bs_set(s, i, "tree=zombie");
		bs_set(s, i, "knows=1");
		bs_set(s, i, dig ? "edit=dig" : "edit=none");
	}
	bs_set(s, BL_NO_PLAYER, dig ? "zombie_dig=on" : "zombie_dig=off");
	return s;
}

/* a tick, the horde kept weaponless (the server's doing) */
static inline void zs_step(bs_sim *s)
{
	int i;

	for (i = 1; i <= ZS_MAX; i++) {
		s->p[i].mag = s->p[i].reserve = 0;
		s->p[i].grenades = 0;
		s->p[i].blocks = 0;
	}
	bs_step(s);
}

/* What became of him in `secs`: when he was first brought down (two voxels
 * or more) or hit, and when he died; -1 for what did not happen. */
typedef struct zs_result { double down, dead; int edits, refused, gone; } zs_result;

static inline int zs_solid(const bs_sim *s)
{
	int x, y, z, n = 0;

	for (z = 0; z < ZS_G; z++)
		for (y = ZS_Y - 30; y <= ZS_Y + 30; y++)
			for (x = ZS_X - 45; x <= ZS_X + 45; x++)
				n += bc_map_solid(s->truth, x, y, z);
	return n;
}

static inline zs_result zs_play(bs_sim *s, double secs)
{
	zs_result r = { -1.0, -1.0, 0, 0, 0 };
	float top = s->p[ZS_MAN].body.pos.z;
	int solid = zs_solid(s), i;

	for (i = 0; i < (int)(60.0 * secs) && r.dead < 0.0; i++) {
		zs_step(s);
		if (r.down < 0.0 && (s->p[ZS_MAN].hp < 100 || s->p[ZS_MAN].body.pos.z > top + 2.0f)) r.down = s->time;
		if (!s->p[ZS_MAN].alive) r.dead = s->time;
	}
	r.edits = s->edits;
	r.refused = s->refused;
	r.gone = solid - zs_solid(s);
	return r;
}

#endif /* ZOMBIE_SCENE_H */
