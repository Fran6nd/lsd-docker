/* pick_test.c -- a pick chooses among what can be done.
 *
 * Live (2026-11-26, babel, 20 a team): a fifth of the bots' time their
 * tree ran nothing at all (`lsdctl bots list`: "idle"), most of it with
 * an enemy in sight -- the pick's best option (the fight, the contact
 * branch) failed on the tick it was chosen, the pick answered FAILURE,
 * and the next tick chose the same best again: the options under it
 * (their stair, their role) were never reached. A choice is of what can
 * be done: an option chosen this tick whose child FAILS AT ONCE is no
 * choice, and the next best is tried the same tick. */
#include "bt.h"
#include "persona.h"
#include "rng.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { N = 4 };
typedef struct Bot {
	float sc[N];
	bt_status ret[N];
	int calls[N], stops[N];
	bc_rng rng;
} Bot;

static float s_sc(void *b, const bt_args *a) { return ((Bot *)b)->sc[(int)a->num[0]]; }
static bt_status a_act(void *b, const bt_args *a, float dt)
{
	Bot *bot = b;
	int i = (int)a->num[0];
	(void)dt;
	bot->calls[i]++;
	return bot->ret[i];
}
static void a_stop(void *b, const bt_args *a) { ((Bot *)b)->stops[(int)a->num[0]]++; }
static float rnd(void *b) { return bc_rng_float(&((Bot *)b)->rng); }

static bt_vocab *vocab;

typedef struct Rig { bt_forest *f; bt_state *s; bt_ctx ctx; float w[BC_T_COUNT]; } Rig;

static int rig_open(Rig *r, const char *text, Bot *bot)
{
	char err[200];
	int i;

	memset(r, 0, sizeof *r);
	r->f = bt_compile(vocab, text, err, sizeof err);
	if (!r->f) { printf("compile failed: %s\n", err); checks++; failed++; return 0; }
	r->s = malloc(bt_state_size(r->f));
	bt_state_init(r->s, r->f);
	for (i = 0; i < BC_T_COUNT; i++) r->w[i] = 1;
	r->ctx.bot = bot;
	r->ctx.weights = r->w;
	r->ctx.n_weights = BC_T_COUNT;
	r->ctx.random = rnd;
	return 1;
}
static void rig_close(Rig *r) { bt_forest_free(r->f); free(r->s); }
static bt_status rig_tick(Rig *r, float dt) { r->ctx.dt = dt; return bt_tick(r->f, 0, r->s, &r->ctx); }
static void bot_init(Bot *b)
{
	int i;

	memset(b, 0, sizeof *b);
	for (i = 0; i < N; i++) b->ret[i] = BT_RUNNING;
	bc_rng_seed(&b->rng, 1, 1);
}

static const char *PICK =
	"pick every=1 sticky=0 noise=0\n"
	"\toption none sc 0\n\t\tdo act 0\n"
	"\toption none sc 1\n\t\tdo act 1\n"
	"\toption none sc 2\n\t\tdo act 2\n";

/* the best fails at once: the next best runs, the same tick, and is held */
static void test_next_best(void)
{
	Rig r;
	Bot b;
	char d[64];

	printf("the best option fails at once: the next best, the same tick\n");
	bot_init(&b);
	b.sc[0] = 3; b.sc[1] = 2; b.sc[2] = 1;
	b.ret[0] = BT_FAILURE;
	if (!rig_open(&r, PICK, &b)) return;
	CHECK(rig_tick(&r, 0.1f) == BT_RUNNING);
	CHECK(b.calls[0] == 1 && b.calls[1] == 1 && b.calls[2] == 0);
	bt_describe(r.f, r.s, d, sizeof d);
	CHECK(strcmp(d, "pick:none > act") == 0);
	/* held until `every`: the failed best is not asked meanwhile */
	CHECK(rig_tick(&r, 0.5f) == BT_RUNNING);
	CHECK(b.calls[0] == 1 && b.calls[1] == 2);
	/* the choice again: the best is asked again (it may be done now) */
	b.ret[0] = BT_RUNNING;
	CHECK(rig_tick(&r, 0.6f) == BT_RUNNING);
	CHECK(b.calls[0] == 2 && b.stops[1] == 1);
	rig_close(&r);
}

/* none can be done: FAILURE, each asked once */
static void test_none(void)
{
	Rig r;
	Bot b;

	printf("no option can be done: FAILURE, each asked once\n");
	bot_init(&b);
	b.sc[0] = 3; b.sc[1] = 2; b.sc[2] = 1;
	b.ret[0] = b.ret[1] = b.ret[2] = BT_FAILURE;
	if (!rig_open(&r, PICK, &b)) return;
	CHECK(rig_tick(&r, 0.1f) == BT_FAILURE);
	CHECK(b.calls[0] == 1 && b.calls[1] == 1 && b.calls[2] == 1);
	rig_close(&r);
}

/* an option that ran and then ended: the choice is made again at once,
 * that one aside for the tick -- no tick with nothing (live, babel,
 * 2026-12-01: bots whose held option ended answered nothing that tick) */
static void test_ran_then_failed(void)
{
	Rig r;
	Bot b;

	printf("an option that ran, then ended: chosen again at once, the next runs\n");
	bot_init(&b);
	b.sc[0] = 3; b.sc[1] = 2;
	if (!rig_open(&r, PICK, &b)) return;
	CHECK(rig_tick(&r, 0.1f) == BT_RUNNING);
	b.ret[0] = BT_FAILURE;
	CHECK(rig_tick(&r, 0.1f) == BT_RUNNING);            /* the same tick: the next best runs */
	CHECK(b.calls[1] == 1);
	b.ret[1] = BT_SUCCESS;                              /* ...then it ends well */
	b.ret[0] = BT_SUCCESS;
	CHECK(rig_tick(&r, 0.1f) == BT_SUCCESS);            /* chosen again the same tick: the best, done at once */
	CHECK(b.calls[0] == 3 && b.calls[1] == 2);
	rig_close(&r);
}

/* a lottery (roll=each): a drawn option that fails at once is drawn
 * again among the rest */
static void test_roll(void)
{
	Rig r;
	Bot b;
	int k, ran = 0;

	printf("roll=each: a drawn option that fails at once, drawn again among the rest\n");
	bot_init(&b);
	b.sc[0] = 1; b.sc[1] = 1; b.sc[2] = 1;
	b.ret[0] = BT_FAILURE;
	if (!rig_open(&r, "pick roll=each\n\toption none sc 0\n\t\tdo act 0\n\toption none sc 1\n\t\tdo act 1\n"
	                  "\toption none sc 2\n\t\tdo act 2\n", &b)) return;
	for (k = 0; k < 200; k++) {
		bt_reset(r.f, r.s, &r.ctx);
		ran += rig_tick(&r, 0.1f) == BT_RUNNING;
	}
	printf("  200 draws: %d running, the failing one drawn %d times\n", ran, b.calls[0]);
	CHECK(ran == 200);
	CHECK(b.calls[0] > 30);
	rig_close(&r);
}

/* THE NET, AS THE SHIPPED TREES HAVE IT (live, babel, 2026-12-01: with a
 * `select` over the pick and `limit 1` over the net, a bot nothing could
 * be done for answered FAILURE -- did nothing -- the tick the limit ended,
 * every second: `lsdctl bots list` "idle"). The net as the pick's last
 * option: every option above failing, the net runs and the pick never
 * answers FAILURE; something possible again, it is chosen at the next
 * choice. */
static void test_net(void)
{
	static const char *NET =
		"pick every=1 sticky=0 noise=0\n"
		"\toption none sc 0\n\t\tdo act 0\n"
		"\toption none sc 1\n\t\tdo act 1\n"
		"\toption none sc 2\n\t\tdo act 2\n"
		"\toption none sc 3\n\t\tdo act 3\n";
	Rig r;
	Bot b;
	int k, fails = 0;

	printf("the net as a pick's last option: never a tick with nothing\n");
	bot_init(&b);
	b.sc[0] = 1.0f; b.sc[1] = 1.0f; b.sc[2] = 1.0f; b.sc[3] = 0.01f;     /* option 3: the net */
	b.ret[0] = b.ret[1] = b.ret[2] = BT_FAILURE;
	if (!rig_open(&r, NET, &b)) return;
	for (k = 0; k < 100; k++) fails += rig_tick(&r, 0.1f) == BT_FAILURE;
	CHECK(fails == 0);
	CHECK(b.calls[3] == 100);
	b.ret[1] = BT_RUNNING;                       /* something can be done again */
	for (k = 0; k < 10; k++) rig_tick(&r, 0.1f);
	CHECK(b.calls[1] > 0 && b.stops[3] >= 1);
	rig_close(&r);
}

int main(void)
{
	int i;

	vocab = bt_vocab_new();
	bt_vocab_score(vocab, "sc", s_sc);
	bt_vocab_action(vocab, "act", a_act, a_stop);
	for (i = 0; i < BC_T_COUNT; i++) bt_vocab_trait(vocab, bc_trait_name(i), i);
	test_next_best();
	test_none();
	test_ran_then_failed();
	test_roll();
	test_net();
	bt_vocab_free(vocab);
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
