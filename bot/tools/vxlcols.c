/* vxlcols.c -- look into a .vxl map from the shell: what a live case or a
 * sim scenario is built on (where the ground is, what a ping meets).
 *
 *   vxlcols <map.vxl> tops <x0> <y0> <x1> <y1> [step]
 *       a grid of the first solid z of each column (64: none), every
 *       `step` columns (default 1): the ground and what stands on it
 *   vxlcols <map.vxl> cols <x0> <y0> <x1> <y1>
 *       each column as one line "x y" and 64 characters, z 0 (the top
 *       of the map) first: '#' solid, '.' air
 *
 * z grows DOWNWARD (the map's way): a smaller z is higher. Read with the
 * engine's own loader (core/map.c), so it is the map the bots see. */
#include "map.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int usage(void)
{
	fprintf(stderr, "usage: vxlcols <map.vxl> tops <x0> <y0> <x1> <y1> [step]\n"
	                "       vxlcols <map.vxl> cols <x0> <y0> <x1> <y1>\n");
	return 2;
}

static int first_solid(const bc_map *m, int x, int y)
{
	int z = 0;

	while (z < 64 && !bc_map_solid(m, x, y, z))
		z++;
	return z;
}

int main(int argc, char **argv)
{
	enum { MAX = 16 << 20 };
	FILE *f;
	uint8_t *data;
	bc_map *m;
	size_t n;
	int x0, y0, x1, y1, step = 1, x, y, z, tops;

	if (argc < 7 || (strcmp(argv[2], "tops") && strcmp(argv[2], "cols")))
		return usage();
	tops = !strcmp(argv[2], "tops");
	x0 = atoi(argv[3]); y0 = atoi(argv[4]); x1 = atoi(argv[5]); y1 = atoi(argv[6]);
	if (tops && argc > 7)
		step = atoi(argv[7]) > 0 ? atoi(argv[7]) : 1;
	if (!(f = fopen(argv[1], "rb"))) {
		perror(argv[1]);
		return 1;
	}
	data = malloc(MAX);
	m = calloc(1, sizeof *m);
	if (!data || !m) {
		fclose(f);
		return 1;
	}
	n = fread(data, 1, MAX, f);
	fclose(f);
	if (!bc_map_load_vxl(m, data, n)) {
		fprintf(stderr, "%s: not a map the engine can load\n", argv[1]);
		return 1;
	}
	if (tops) {
		printf("y\\x ");
		for (x = x0; x <= x1; x += step)
			printf(" %3d", x);
		printf("\n");
		for (y = y0; y <= y1; y += step) {
			printf("%3d ", y);
			for (x = x0; x <= x1; x += step)
				printf(" %3d", first_solid(m, x, y));
			printf("\n");
		}
	} else {
		for (y = y0; y <= y1; y++)
			for (x = x0; x <= x1; x++) {
				printf("%d %d ", x, y);
				for (z = 0; z < 64; z++)
					putchar(bc_map_solid(m, x, y, z) ? '#' : '.');
				putchar('\n');
			}
	}
	free(data);
	free(m);
	return 0;
}
