/* perf_test.c -- the engine's cost on a babel world, as a gate.
 *
 * Live (2026-12-01, the owner's demo: babel, 40 bots) the planner was
 * seen at 100 us an expansion where it had been 1.5, botd's rounds at
 * 50-110 ms, the clients at 10 updates a second. Whatever makes it so
 * again must fail here, on every push (ci.yml runs make -C bot test):
 *
 *   - THE PLANNER: the time its jobs take, an expansion;
 *   - THE ROUND: the time one think takes, its mean and its 99th
 *     percentile, against the round's 16.7 ms (60 a second).
 *
 * A machine is as fast as it is: every bound is in units of a
 * CALIBRATION measured in the same run (a fixed walk over a few MB of
 * memory, as a search walks its tables), so a slow CI runner moves the
 * unit and not the verdict; the round's bound is 16.7 ms on a machine of
 * the reference speed, and grows with a slower one.
 *
 * The world is babel's, as babel_plus lays it -- the platform at z 1, its
 * zones (the platform's columns, its no-build ring, each tower area's
 * rules), each team's stair as a blueprint from the platform's edge down
 * to the ground, the places and facts babel.bt reads, routes allowed to
 * dig -- on a generated terrain of hills (no map is in the repository).
 * BC_TEST_MAPS=<dir> with a babel_arena.vxl in it: that map too.
 * 20 bots a team, 60 simulated seconds. */
#include "brain_sim.h"
#include <stdarg.h>
#include <time.h>

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 56, TEAM = 20 };

static double now_us(void)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	return (double)t.tv_sec * 1e6 + (double)t.tv_nsec * 1e-3;
}

/* THE UNIT: ns a step of a dependent walk over 8 MB (each read where the
 * last said: what a search's open list and tables cost) */
static double calibrate(void)
{
	enum { N = 1 << 21, STEPS = 4 << 20 };
	uint32_t *t = malloc(N * sizeof *t), i, at = 0;
	double t0, best = 1e30;
	int round;

	for (i = 0; i < N; i++)
		t[i] = (i * 2654435761u + 12345u) & (N - 1);
	for (round = 0; round < 3; round++) {
		t0 = now_us();
		for (i = 0; i < STEPS; i++)
			at = t[at ^ (i & 7)];
		t0 = now_us() - t0;
		if (t0 < best) best = t0;
	}
	free(t);
	if (at == 0xFFFFFFFFu) printf("%u\n", at);       /* (keeps the walk) */
	return best * 1000.0 / STEPS;
}

/* the planner's jobs, timed */
static double plan_us;
static void timed_run(void *ctx, int kind, bc_job job, void *arg, int n)
{
	double t0 = now_us();
	int i;

	(void)ctx;
	for (i = 0; i < n; i++)
		job(arg, i);
	if (kind == BC_WORK_PLAN)
		plan_us += now_us() - t0;
}

static void say(bs_sim *s, const char *fmt, ...)
{
	char t[16384];
	va_list ap;

	va_start(ap, fmt);
	vsnprintf(t, sizeof t, fmt, ap);
	va_end(ap);
	bs_set(s, BL_NO_PLAYER, t);
}

/* each team's stair, as lib_stairs lays babel's straight one: step k at
 * (205 - k, 255, 2 + k) for team 1 (306 + k for team 2), each step and
 * its riser, bottom first, down to the ground */
static void stair(bs_sim *s, int team, char *out, size_t n)
{
	int k, len = 0, top = 0, x;

	for (k = 0; k < 60; k++) {
		x = team == 1 ? 205 - k : 306 + k;
		if (bc_map_solid(s->truth, x, 255, 2 + k)) break;
		top = k;
	}
	len = snprintf(out, n, "blueprint.stair@%d=", team);
	for (k = top; k >= 0 && len < (int)n - 40; k--) {
		x = team == 1 ? 205 - k : 306 + k;
		if (!bc_map_solid(s->truth, x, 255, 3 + k))
			len += snprintf(out + len, n - (size_t)len, "%d %d %d; ", x, 255, 3 + k);
		len += snprintf(out + len, n - (size_t)len, "%d %d %d; ", x, 255, 2 + k);
	}
}

typedef struct { double exp_ns, mean_ms, p99_ms, worst_ms, order_ms; uint32_t expansions; int thinks; } cost;

static cost run(bs_sim *s, const char *what)
{
	static char t[16384];
	cost c;
	int i, k, acc = 0;
	uint32_t ex = 0;

	memset(&c, 0, sizeof c);
	s->have_tents = 1;
	s->tent[0].x = 150.5f; s->tent[0].y = 256.5f; s->tent[0].z = (float)bc_map_floor_at_or_below(s->truth, 150, 256, 0) - 2.25f;
	s->tent[1].x = 361.5f; s->tent[1].y = 256.5f; s->tent[1].z = (float)bc_map_floor_at_or_below(s->truth, 361, 256, 0) - 2.25f;
	bs_box(s, 206, 240, 1, 305, 271, 1, 1);         /* the platform */
	bs_start(s);
	bc_engine_runner(s->e, timed_run, NULL);
	say(s, "edit=dig");
	say(s, "zone=206 240 305 271; 205 239 306 272 z 1 1 nobuild; 128 240 225 271 nodig team 1; "
	       "128 240 225 271 nobuild team 2; 287 240 383 271 nodig team 2; 287 240 383 271 nobuild team 1");
	for (k = 1; k <= 2; k++) {
		stair(s, k, t, sizeof t);
		bs_set(s, BL_NO_PLAYER, t);
		say(s, "place.platform_edge@%d=%.2f 256.50 -1.25", k, k == 1 ? 206.5 : 305.5);
		say(s, "place.platform_watch@%d=%.2f 256.50 -1.25", k, k == 1 ? 304.5 : 207.5);
		say(s, "place.stair_top@%d=%.2f 255.50 -0.25", k, k == 1 ? 205.5 : 306.5);
		say(s, "place.stair_foot@%d=%.2f 255.50 %.2f", k, k == 1 ? 160.5 : 351.5, (double)G - 2.25);
		say(s, "place.breach@%d=%.2f 255.50 20.50", k, k == 1 ? 330.5 : 181.5);
		say(s, "fact.stair_done@%d=0", k);
		say(s, "fact.stair_high@%d=0.2", k);
		say(s, "fact.breach@%d=1", k);
	}
	say(s, "place.intel=256.50 256.50 -1.25");
	say(s, "place.intel_home=256.50 256.50 -1.25");
	say(s, "tree=babel");
	for (i = 0; i < 2 * TEAM; i++) {
		int team = i < TEAM ? 1 : 2;

		bs_add(s, i, 1, team, 10, BL_GUN_RIFLE, 4000u + (uint32_t)i, team == 1 ? 150.5f + (float)(i % 5) * 3.0f : 361.5f - (float)(i % 5) * 3.0f,
		       240.5f + (float)(i / 5 % 4) * 8.0f, team == 1 ? 1.0f : -1.0f, 0.0f);
	}
	bs_run(s, 5.0);                                  /* settled in */
	/* AN ORDER is taken within a round (a ping's event): a leader of team
	 * 1's orders a stair to the platform's underside, from where he is */
	for (k = 0; k < TEAM; k++)
		if (bc_is_leader(s->e, k)) {
			bl_vec3 look = { 1.0f, 0.0f, 0.0f };
			double t0 = now_us();

			bc_order_build(s->e, k, "stairs", 230, 250, 1, look);
			c.order_ms = (now_us() - t0) / 1000.0;
			break;
		}
	plan_us = 0.0;
	s->think_us = 0.0; s->think_max_us = 0.0; s->thinks = 0;
	memset(s->think_hist, 0, sizeof s->think_hist);
	for (i = 0; i < 60 * 60; i++) {
		for (k = 0; k < 2 * TEAM; k++) s->p[k].blocks = 50;
		bs_step(s);
		ex += bc_engine_plan_spent(s->e);
	}
	c.thinks = s->thinks;
	c.expansions = ex;
	c.exp_ns = ex ? plan_us * 1000.0 / ex : 0.0;
	c.mean_ms = s->thinks ? s->think_us / 1000.0 / s->thinks : 0.0;
	c.worst_ms = s->think_max_us / 1000.0;
	for (k = 0; k < BS_THINK_HIST; k++) {
		acc += s->think_hist[k];
		if (acc * 100 >= s->thinks * 99) { c.p99_ms = (k + 1) * 0.1; break; }
	}
	printf("  %s: %u expansions, %.0f ns an expansion; a round %.2f ms mean, %.1f p99, %.1f worst (%d rounds); an order %.1f ms\n",
	       what, c.expansions, c.exp_ns, c.mean_ms, c.p99_ms, c.worst_ms, c.thinks, c.order_ms);
	return c;
}

/* hills: two waves and a short one, from 20 to G - 1 (z down) */
static void hills(bs_sim *s)
{
	int x, y;

	for (y = 150; y < 362; y++)
		for (x = 100; x < 412; x++) {
			double h = 40.0 + 9.0 * sin(x / 23.0) * cos(y / 31.0) + 4.0 * sin((x + y) / 11.0);
			int top = (int)h;

			if (top < G - 1) bs_box(s, x, y, top, x, y, G - 1, 1);
		}
}

/* REFERENCE MACHINE: the unit as measured on the machine the bounds were
 * set on (an M-series Mac, 2026-12-01: 10 ns a step), and the bounds
 * there, with room -- measured: an expansion 80 units (0.8 us), a round
 * 0.2 ms mean and 3 p99 on the generated hills (babel_arena: 200 units,
 * 0.6 ms, 8 ms). The live regression was
 * an expansion 60 times dearer. */
static const double REF_UNIT_NS = 10.0;
static const double EXP_UNITS_MAX = 600.0;     /* the dearest world (babel_arena: 200) three times over */
static const double MEAN_MS_MAX = 2.0, P99_MS_MAX = 16.7, ORDER_MS_MAX = 8.0;   /* an order: half a round */

static void gate(const cost *c, double unit)
{
	double slow = unit > REF_UNIT_NS ? unit / REF_UNIT_NS : 1.0;

	printf("  an expansion %.2f units (bound %.1f); a round %.2f ms mean (bound %.1f), %.1f p99 (bound %.1f): "
	       "a machine %.1fx the reference's time\n",
	       c->exp_ns / unit, EXP_UNITS_MAX, c->mean_ms, MEAN_MS_MAX * slow, c->p99_ms, P99_MS_MAX * slow, slow);
	CHECK(c->expansions > 10000);                   /* the planner did work: the measure means something */
	CHECK(c->exp_ns / unit <= EXP_UNITS_MAX);
	CHECK(c->mean_ms <= MEAN_MS_MAX * slow);
	CHECK(c->p99_ms <= P99_MS_MAX * slow);
	CHECK(c->order_ms <= ORDER_MS_MAX * slow);
}

int main(void)
{
	double unit = calibrate();
	const char *dir = getenv("BC_TEST_MAPS");
	bs_sim *s;
	cost c;

	printf("the calibration: %.2f ns a step of a walk over 8 MB (the reference machine: %.1f)\n", unit, REF_UNIT_NS);
	printf("babel, %d bots a team, 60 s: the planner and the round\n", TEAM);
	s = bs_new(G, 2 * TEAM);
	hills(s);
	c = run(s, "babel on generated hills");
	gate(&c, unit);
	bs_free(s);
	if (dir) {
		char path[1024];
		FILE *f;

		snprintf(path, sizeof path, "%s/babel_arena.vxl", dir);
		if ((f = fopen(path, "rb")) != NULL) {
			static uint8_t buf[8 << 20];
			size_t n = fread(buf, 1, sizeof buf, f);

			fclose(f);
			s = bs_new(G, 2 * TEAM);
			if (bc_map_load_vxl(s->truth, buf, n)) {
				c = run(s, "babel on babel_arena");
				gate(&c, unit);
			}
			bs_free(s);
		} else {
			printf("  (no babel_arena.vxl in BC_TEST_MAPS: the real map skipped)\n");
		}
	}
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
