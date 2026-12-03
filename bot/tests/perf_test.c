/* perf_test.c -- the engine's cost on a babel world, as a gate.
 *
 * Live (2026-12-01, the owner's demo: babel, 40 bots) the planner was
 * seen at 100 us an expansion where it had been 1.5, botd's rounds at
 * 50-110 ms, the clients at 10 updates a second. Whatever makes it so
 * again must fail here, on every push (ci.yml runs make -C bot test):
 *
 *   - THE PLANNER: the time its jobs take, an expansion;
 *   - THE ROUND: the time one think takes, its mean, its 99th
 *     percentile and its WORST, against the round's 16.7 ms (60 a
 *     second): one round over it is a stall every client sees (2026-12-02:
 *     101 ms, one bot's brace flooding 4096 voxels of a hill, twice a
 *     voxel, to learn that a mass of two would fall). The worst is the
 *     think's own CPU time: a pause the machine makes (another process,
 *     a VM's neighbour: 24 ms seen under Docker) is no cost of the
 *     engine's, and a gate on it would fail at random.
 *   - THE DEAREST SEARCH: what an expansion costs where it costs most
 *     (land that may be dug), against one over the ground in the same run:
 *     a think's budget counts expansions, so its time is no more even than
 *     their cost is.
 *
 * A machine is as fast as it is: every other bound is in units of a
 * CALIBRATION measured in the same run (a fixed walk over a few MB of
 * memory, as a search walks its tables), so a slow CI runner moves the
 * unit and not the verdict; the round's bound is 16.7 ms on a machine of
 * the reference speed, and grows with a slower one.
 *
 * The world is babel's, as babel_plus lays it -- the platform at z 1, its
 * zones (the platform's columns, its no-build ring, each tower area's
 * rules), each team's stair as a blueprint from the platform's edge down
 * to the ground, the places and facts babel.bt reads, routes allowed to
 * dig -- on a generated terrain of hills (no map is in the repository),
 * babel_plus's word to the bots each second, and babel.bt run (until
 * 2026-12-02 the sim had no babel.bt: "tree=babel" found no such tree
 * and the bots ran "default" -- what was measured was not babel's game).
 * BC_TEST_MAPS=<dir> with a babel_arena.vxl in it: that map too.
 * 20 bots a team, 60 simulated seconds. */
#include "babel_world.h"
#include <time.h>

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = BW_G, TEAM = 20 };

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
static double plan_us, plan_cpu_us;
static void timed_run(void *ctx, int kind, bc_job job, void *arg, int n)
{
	double t0 = now_us(), c0 = bs_cpu_us();
	int i;

	(void)ctx;
	for (i = 0; i < n; i++)
		job(arg, i);
	if (kind == BC_WORK_PLAN) {
		plan_us += now_us() - t0;
		plan_cpu_us += bs_cpu_us() - c0;
	}
}

typedef struct { double exp_ns, mean_ms, p99_ms, worst_ms, worst_cpu_ms, order_ms; uint32_t expansions; int thinks;
               double worst_plan_ms; uint32_t worst_expansions; /* what the worst round was made of */ } cost;

static cost run(bs_sim *s, const char *what)
{
	cost c;
	bw_stairs st;
	int i, k, acc = 0;
	uint32_t ex = 0;

	memset(&c, 0, sizeof c);
	bw_lay(s, 0, &st);
	bs_start(s);
	bc_engine_runner(s->e, timed_run, NULL);
	bw_settings(s, &st);
	bw_tell(s, &st);
	CHECK(s->e->builtin && bt_forest_find(s->e->builtin, "babel") >= 0);     /* babel's own tree runs */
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
	s->think_us = 0.0; s->think_max_us = 0.0; s->think_max_cpu_us = 0.0; s->thinks = 0;
	memset(s->think_hist, 0, sizeof s->think_hist);
	for (i = 0; i < 60 * 60; i++) {
		for (k = 0; k < 2 * TEAM; k++) s->p[k].blocks = 50;
		if (i % 60 == 0) bw_tell(s, &st);
		{
			double worst = s->think_max_cpu_us, plan = plan_cpu_us;

			bs_step(s);
			if (s->think_max_cpu_us > worst) {
				c.worst_plan_ms = (plan_cpu_us - plan) / 1000.0;
				c.worst_expansions = bc_engine_plan_spent(s->e);
			}
		}
		ex += bc_engine_plan_spent(s->e);
	}
	c.thinks = s->thinks;
	c.expansions = ex;
	c.exp_ns = ex ? plan_us * 1000.0 / ex : 0.0;
	c.mean_ms = s->thinks ? s->think_us / 1000.0 / s->thinks : 0.0;
	c.worst_ms = s->think_max_us / 1000.0;
	c.worst_cpu_ms = s->think_max_cpu_us / 1000.0;
	for (k = 0; k < BS_THINK_HIST; k++) {
		acc += s->think_hist[k];
		if (acc * 100 >= s->thinks * 99) { c.p99_ms = (k + 1) * 0.1; break; }
	}
	printf("  %s: %u expansions, %.0f ns an expansion; a round %.2f ms mean, %.1f p99, %.1f worst (%d rounds); an order %.1f ms\n",
	       what, c.expansions, c.exp_ns, c.mean_ms, c.p99_ms, c.worst_ms, c.thinks, c.order_ms);
	return c;
}

/* THE DEAREST SEARCH: a think's budget is a count of expansions, so what a
 * round may take is what the dearest of them cost. Those are in land that
 * may be dug, where every one weighs twenty digs: a long search (five caps)
 * from the ground to a floor under it that may not be dug to, which is all
 * the land round it -- what a builder next to a place he cannot get into
 * has the planner do (2026-12-03: 3.6 us an expansion where the mean was
 * 1.4, every one of the 3000 of the worst round). `dig` 0: the same search
 * over the ground, the least an expansion costs. ns an expansion, the best
 * of three. */
static double long_search_ns(const bs_sim *s, int dig)
{
	enum { NODES = 1 << 17, LONG = 40000 };
	void *mem = malloc(bc_nav_search_size(NODES));
	bc_nav_search *q = bc_nav_search_init(mem, NODES);
	bc_nav_protect *keep = calloc(1, sizeof *keep);
	bc_nav_policy pol;
	bc_nav_node from, to;
	double best = 1e30;
	int k;

	CHECK(bc_nav_snap_dry(s->truth, 172, 255, 40, 3, &from));
	to = from;
	to.z = (int16_t)(from.z + 4);
	for (k = 0; k < 4; k++) bc_nav_protect_add(keep, to.x, to.y, to.z - k);
	bc_nav_policy_default(&pol);
	pol.may_dig = (uint8_t)dig;
	pol.h_weight = 1.5f;
	pol.goal_exact_z = 1;
	pol.team = 1;
	pol.zones = s->e->zones;
	pol.nzones = s->e->nzones;
	pol.protect = keep;
	for (k = 0; k < 3; k++) {
		double t0;

		CHECK(bc_nav_plan_begin(q, s->e->moves, s->truth, &pol, from, to, 0));
		t0 = bs_cpu_us();
		CHECK(bc_nav_plan_step(q, LONG) == BC_NAV_MORE);      /* (it does not get there) */
		t0 = (bs_cpu_us() - t0) * 1000.0 / bc_nav_plan_expansions(q);
		if (t0 < best) best = t0;
	}
	free(keep);
	free(mem);
	return best;
}

/* REFERENCE MACHINE: the unit as measured on the machine the bounds were
 * set on (an M-series Mac, 2026-12-01: 10 ns a step), and the bounds
 * there, with room -- measured: an expansion 80 units (0.8 us), a round
 * 0.2 ms mean and 3 p99 on the generated hills (babel_arena: 200 units,
 * 0.6 ms, 8 ms). The live regression was
 * an expansion 60 times dearer. */
static const double REF_UNIT_NS = 10.0;
static const double EXP_UNITS_MAX = 600.0;     /* the dearest world (babel_arena: 200) three times over */
static const double DEAR_MAX = 7.5;            /* 4.5 to 4.9, at -O1 to -O3; 10.1 to 10.5 before 2026-12-03 */
static const double MEAN_MS_MAX = 2.0, P99_MS_MAX = 16.7, ORDER_MS_MAX = 8.0;   /* an order: half a round */
static const double WORST_MS_MAX = 16.7;       /* no round over a round's time */

static void gate(const cost *c, double unit)
{
	double slow = unit > REF_UNIT_NS ? unit / REF_UNIT_NS : 1.0;

	printf("  an expansion %.2f units (bound %.1f); a round %.2f ms mean (bound %.1f), %.1f p99 (bound %.1f), "
	       "%.1f worst in CPU time (bound %.1f; %.1f in wall time): a machine %.1fx the reference's time\n",
	       c->exp_ns / unit, EXP_UNITS_MAX, c->mean_ms, MEAN_MS_MAX * slow, c->p99_ms, P99_MS_MAX * slow,
	       c->worst_cpu_ms, WORST_MS_MAX * slow, c->worst_ms, slow);
	printf("  the worst round: %.1f ms of it the planner's, %u expansions\n", c->worst_plan_ms, c->worst_expansions);
	CHECK(c->expansions > 10000);                   /* the planner did work: the measure means something */
	CHECK(c->exp_ns / unit <= EXP_UNITS_MAX);
	CHECK(c->mean_ms <= MEAN_MS_MAX * slow);
	CHECK(c->p99_ms <= P99_MS_MAX * slow);
	CHECK(c->worst_cpu_ms <= WORST_MS_MAX * slow);
	CHECK(c->order_ms <= ORDER_MS_MAX * slow);
}

int main(void)
{
	double unit = calibrate(), plain, dear;
	const char *dir = getenv("BC_TEST_MAPS");
	bs_sim *s;
	cost c;

	printf("the calibration: %.2f ns a step of a walk over 8 MB (the reference machine: %.1f)\n", unit, REF_UNIT_NS);
	printf("babel, %d bots a team, 60 s: the planner and the round\n", TEAM);
	s = bs_new(G, 2 * TEAM);
	bw_hills(s);
	c = run(s, "babel on generated hills");
	gate(&c, unit);
	plain = long_search_ns(s, 0);
	dear = long_search_ns(s, 1);
	printf("  a long search through land that may be dug: %.0f ns an expansion, %.1f times one over the ground (%.0f; bound %.1f)\n",
	       dear, dear / plain, plain, DEAR_MAX);
	CHECK(dear <= DEAR_MAX * plain);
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
