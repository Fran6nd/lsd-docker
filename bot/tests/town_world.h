/* town_world.h -- modegames' field: a town of walls on low hills
 *
 * Low hills (tw_ground: the floor of a column, 36 to 44) over x and y 140
 * to 371, and on them 11 x 13 walls 8 long, 4 over the ground (a man
 * standing does not see over one), about 13 apart, each laid along x or y
 * in turn; the bases 150 apart, at x 180 and 330 on row 256.
 * Nobody sees far, as on a real map. Used by tools/modegames.c (its games)
 * and tools/ambushscan.c (the shotgun's ambush there). */
#ifndef TOWN_WORLD_H
#define TOWN_WORLD_H

#include <math.h>

#include "brain_sim.h"

enum { TW_G = 50 };

static inline int tw_ground(int x, int y)
{
	return 40 + (int)(3.0 * sin(x / 17.0) * cos(y / 23.0) + 1.5 * sin((x + y) / 9.0));
}

/* the town and the two tents, before bs_start; s from bs_new(TW_G, ...) */
static inline void tw_lay(bs_sim *s)
{
	int i, x, y;

	for (y = 140; y < 372; y++)
		for (x = 140; x < 372; x++) bs_box(s, x, y, tw_ground(x, y), x, y, TW_G - 1, 1);
	for (i = 0; i < 11 * 13; i++) {
		int gx = i % 11, gy = i / 11, h = (gx * 7 + gy * 13 + gx * gy) % 5, g;

		x = 192 + gx * 13 + h; y = 176 + gy * 13 + (h * 3) % 5;
		g = tw_ground(x, y);
		if ((gx + gy) % 2) bs_box(s, x, y, g - 4, x, y + 7, g + 4, 1);
		else bs_box(s, x, y, g - 4, x + 7, y, g + 4, 1);
	}
	s->have_tents = 1;
	s->tent[0].x = 180.5f; s->tent[0].y = 256.5f; s->tent[0].z = (float)tw_ground(180, 256) - 2.25f;
	s->tent[1].x = 330.5f; s->tent[1].y = 256.5f; s->tent[1].z = (float)tw_ground(330, 256) - 2.25f;
}

#endif
