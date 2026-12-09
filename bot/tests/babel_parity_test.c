/* babel_parity_test.c -- what the sim's babel says, written down: one half
 * of holding babel_world.h to the real mode.
 *
 * The ground round the stairs, then STATE BY STATE (nothing built, a stair
 * a third up, a second further up than the first, one cut, ...) what was
 * built or broken since, and every setting the sim has sent the bots by
 * then; and the sim's answer to every kind of edit on a grid of voxels
 * round the platform and the tower areas. tests/babel_world.fixture is
 * that text, and this test fails when it is not what babel_world.h says
 * now (`make fixture` writes it). The other half, tests/babel_world_test.lua,
 * runs the real scripts on the fixture's ground and states and fails when
 * THEY say anything else. So neither side changes alone. */
#include "babel_world.h"

enum { X0 = 130, X1 = 382, Y0 = 239, Y1 = 272, KEYS = 64, OUT = 1 << 18 };

static char *out;
static size_t len;
static char key[KEYS][48], *val[KEYS];
static int keys;

static void put(const char *fmt, ...)
{
	va_list ap;

	va_start(ap, fmt);
	len += (size_t)vsnprintf(out + len, OUT - len, fmt, ap);
	va_end(ap);
	if (len >= OUT) { printf("the fixture is over %d bytes\n", OUT); exit(1); }
}

static void on_set(bs_sim *s, int pid, const char *text)
{
	const char *eq = strchr(text, '=');
	int i;

	(void)s;
	if (pid != BL_NO_PLAYER || !eq) return;
	for (i = 0; i < keys && (strlen(key[i]) != (size_t)(eq - text) || strncmp(key[i], text, (size_t)(eq - text))); i++) ;
	if (i == keys) {
		if (keys == KEYS) { printf("over %d settings\n", KEYS); exit(1); }
		snprintf(key[keys++], sizeof key[0], "%.*s", (int)(eq - text), text);
	}
	free(val[i]);
	val[i] = malloc(strlen(eq));
	memcpy(val[i], eq + 1, strlen(eq));
}

/* a box of voxels made solid, or air, on the map and in the text */
static void box(bs_sim *s, int x0, int y0, int z0, int x1, int y1, int z1, int solid)
{
	put("%c %d %d %d %d %d %d\n", solid ? '+' : '-', x0, y0, z0, x1, y1, z1);
	bs_box(s, x0, y0, z0, x1, y1, z1, solid);
}

/* steps from..to (to the higher, the smaller) of a stair, with their risers */
static void steps(bs_sim *s, const bw_stairs *st, int team, int which, int from, int to, int solid)
{
	int k;

	for (k = from; k >= to; k--)
		box(s, bw_step_x(team, k), bw_row(st, which), 2 + k, bw_step_x(team, k), bw_row(st, which), 3 + k, solid);
}

/* the voxels from..to - 1 of a blueprint as laid, in its order */
static void cells(bs_sim *s, const bw_stairs *st, int team, int which, int from, int to, int solid)
{
	int i;

	for (i = from; i < to; i++) {
		const int16_t *c = st->cell[team - 1][which][i];

		box(s, c[0], c[1], c[2], c[0], c[1], c[2], solid);
	}
}

static void state(const char *name, double t)
{
	put("state %.0f %s\n", t, name);
}

static void said(bs_sim *s, bw_stairs *st, double t)
{
	int i;

	s->time = t;
	bw_tell(s, st);
	s->ev_len = 0;                              /* nobody thinks here: what is queued is dropped */
	if (s->intel_holder[0] >= 0) put("intel pid %d\n", s->intel_holder[0]);
	else put("intel %.2f %.2f %.2f\n", (double)s->intel[0].x, (double)s->intel[0].y, (double)s->intel[0].z);
	for (i = 0; i < keys; i++) put("set %s=%s\n", key[i], val[i]);
}

int main(void)
{
	static const int gx[] = { 126, 127, 128, 129, 150, 204, 205, 206, 207, 224, 225, 226, 227, 250, 285, 286, 287, 288, 304, 305, 306, 307, 382, 383, 384, 385 };
	static const int gy[] = { 237, 238, 239, 240, 241, 255, 270, 271, 272, 273, 274 };
	static const int gz[] = { 0, 1, 2, 3, 4, 40 };
	enum { NX = sizeof gx / sizeof gx[0], NY = sizeof gy / sizeof gy[0], NZ = sizeof gz / sizeof gz[0] };
	const char *path = "tests/babel_world.fixture";
	bs_sim *s = bs_new(BW_G, 4), *c;
	bw_stairs st;
	int x, y, a, team, i, j, k, n1, n2, m1, m2, ok;
	char *had;

	out = malloc(OUT);
	put("# written by bot/tests/babel_parity_test.c (make -C bot fixture): do not edit\n");
	bw_hills(s);
	for (y = Y0; y <= Y1; y++) {                /* the ground's top, a letter a column: '0' + z */
		put("ground %d %d ", y, X0);
		for (x = X0; x <= X1; x++) put("%c", '0' + bw_ground(s, x, y));
		put("\n");
	}
	bw_lay(s, 0, &st);
	put("tents %.2f %.2f %.2f %.2f %.2f %.2f\n", (double)s->tent[0].x, (double)s->tent[0].y, (double)s->tent[0].z,
	    (double)s->tent[1].x, (double)s->tent[1].y, (double)s->tent[1].z);
	s->on_set = on_set;
	bw_settings(s, &st);
	s->ev_len = 0;
	n1 = st.n[0][0]; m1 = st.n[0][1]; n2 = st.n[1][0]; m2 = st.n[1][1];

	state("nothing built", 10);
	said(s, &st, 10);
	state("team 1's first a third up, two steps of team 2's second", 11);
	steps(s, &st, 1, 0, n1 - 1, n1 * 2 / 3, 1);
	steps(s, &st, 2, 1, m2 - 1, m2 - 2, 1);
	said(s, &st, 11);
	state("team 1's first whole, half widened; team 2's second further up than its first", 12);
	steps(s, &st, 1, 0, n1 * 2 / 3 - 1, 0, 1);
	steps(s, &st, 1, 2, n1 - 1, n1 / 2, 1);
	steps(s, &st, 2, 0, n2 - 1, n2 - 5, 1);
	steps(s, &st, 2, 1, m2 - 3, m2 / 2, 1);
	said(s, &st, 12);
	state("team 1's first cut, linked under the cut; the rest of its widening", 13);
	steps(s, &st, 1, 0, n1 / 3, n1 / 3, 0);
	box(s, bw_step_x(1, n1 * 2 / 3), BW_ROW - 1, 2 + n1 * 2 / 3, bw_step_x(1, n1 * 2 / 3), BW_ROW - 1, BW_G, 1);
	steps(s, &st, 1, 2, n1 / 2 - 1, 0, 1);
	said(s, &st, 13);
	state("a man of team 1 has the intel; the cut is 59 s old", 72);
	s->intel_holder[0] = 0;
	said(s, &st, 72);
	state("the cut is over a minute old; team 1's second whole, team 2's first whole", 74);
	steps(s, &st, 1, 1, m1 - 1, 0, 1);
	steps(s, &st, 2, 0, n2 - 6, 0, 1);
	s->intel_holder[0] = -1;
	s->intel[0].x = 240.5f; s->intel[0].y = 260.25f; s->intel[0].z = 1.0f;
	said(s, &st, 74);

	/* THE SAME GROUND WITH CORRIDORS (babel_stairs=corridor): the mode laid
	 * again from nothing, its settings said anew */
	put("world corridor\n");
	c = bs_new(BW_G, 4);
	bw_hills(c);
	bw_lay_kind(c, 0, 1, &st);
	for (i = 0; i < keys; i++) { free(val[i]); val[i] = NULL; }
	keys = 0;
	c->on_set = on_set;
	bw_settings(c, &st);
	c->ev_len = 0;
	n1 = st.n[0][0]; m2 = st.n[1][1];
	state("corridors: nothing built", 10);
	said(c, &st, 10);
	state("corridors: team 1's first a third up, walls and all; two steps of team 2's second", 11);
	cells(c, &st, 1, 0, 0, st.ncell[0][0] / 3, 1);
	steps(c, &st, 2, 1, m2 - 1, m2 - 2, 1);
	said(c, &st, 11);
	state("corridors: team 1's first cut, its walls standing; team 2's first whole", 13);
	steps(c, &st, 1, 0, n1 - 3, n1 - 3, 0);
	cells(c, &st, 2, 0, 0, st.ncell[1][0], 1);
	said(c, &st, 13);

	/* who may edit what: an action (0 build, 1 destroy, 2 spade, 3 grenade)
	 * by a man of team 1 or 2, and a voxel taken by nobody (team 0) */
	put("grid");
	for (i = 0; i < NX; i++) put("%c%d", i ? ',' : ' ', gx[i]);
	for (i = 0; i < NY; i++) put("%c%d", i ? ',' : ' ', gy[i]);
	for (i = 0; i < NZ; i++) put("%c%d", i ? ',' : ' ', gz[i]);
	put("\n");
	s->p[1].used = s->p[2].used = 1; s->p[1].team = 1; s->p[2].team = 2;
	for (a = 0; a <= 3; a++)
		for (team = a == 1 ? 0 : 1; team <= 2; team++) {
			put("may %d %d ", a, team);
			for (i = 0; i < NX; i++) for (j = 0; j < NY; j++) for (k = 0; k < NZ; k++)
				put("%d", bw_may_edit(s, team ? team : BL_NO_PLAYER, gx[i], gy[j], gz[k], a));
			put("\n");
		}

	printf("babel_world.h written down: %zu bytes, %d settings\n", len, keys);
	if (getenv("BW_WRITE")) {
		FILE *f = fopen(path, "wb");

		ok = f && fwrite(out, 1, len, f) == len && fclose(f) == 0;
		printf("  %s: %s\n", path, ok ? "written" : "NOT WRITTEN");
		return !ok;
	}
	had = bs_slurp(path);
	ok = had && strlen(had) == len + 1 && !memcmp(had, out, len);      /* (bs_slurp ends it with a newline of its own) */
	if (!ok)
		printf("  FAILED %s is %s: make -C bot fixture, then luajit tests/babel_world_test.lua (the real scripts must say the same)\n",
		       path, had ? "not what babel_world.h says now" : "missing");
	printf("1 checks, %d failed\n", !ok);
	return !ok;
}
