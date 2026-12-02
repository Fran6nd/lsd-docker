/* stale_test.c -- the engine's measure of STALE bots (engine.c,
 * stale_tick), on the simulated server of brain_sim.h.
 *
 * The owner: "0 percent stale bots". A bot alive that, for 10 s, has
 * neither moved 2 voxels, nor fired, nor edited the map, nor kept at a
 * stationary job that works (holding or watching with an enemy in sight
 * or open ground before its eyes; in cover while it is being hit) is
 * stale; the engine counts the share of the living bots' time spent so
 * and says, when a stretch ends, how long and what the bot was doing.
 * The live check (dev/live-bots.sh) gates on those lines; this test
 * holds the measure itself:
 *   - a bot holding shut in (walls round it, no way out of them to see
 *     12 voxels) goes stale, and why is said;
 *   - one holding with open ground before it does not;
 *   - one holding with its nose in a wall, open ground to its sides,
 *     turns to the nearest way it sees open ground, and does not (a
 *     guard looked into a hill for minutes: engine.c, look_open);
 *   - one walking does not;
 *   - the shut-in one sent walking: its stretch ends, and is the longest. */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 40, WALLED = 0, OPEN = 1, WALKER = 2, NOSED = 3 };

static bc_bot *bot(bs_sim *s, int pid) { return &s->e->bots[s->e->by_pid[pid]]; }

int main(void)
{
	bs_sim *s = bs_new(G, 8);
	int k, walker_stale = 0, nosed_stale = 0;

	/* the first bot shut in a room 7 voxels across, walls higher than him */
	bs_box(s, 96, 96, G - 8, 104, 104, G - 1, 1);
	bs_box(s, 97, 97, G - 8, 103, 103, G - 1, 0);
	/* the fourth with a wall a voxel and a half before its eyes, open to its sides */
	bs_box(s, 302, 90, G - 8, 303, 110, G - 1, 1);
	bs_start(s);
	bs_add(s, WALLED, 1, 1, 6, BL_GUN_RIFLE, 11, 100.5f, 100.5f, 1, 0);
	bs_add(s, OPEN, 1, 1, 6, BL_GUN_RIFLE, 12, 100.5f, 200.5f, 1, 0);
	bs_add(s, WALKER, 1, 1, 6, BL_GUN_RIFLE, 13, 200.5f, 300.5f, 1, 0);
	bs_add(s, NOSED, 1, 1, 6, BL_GUN_RIFLE, 14, 300.5f, 100.5f, 1, 0);
	/* a hold watches the way the enemy comes: his base, east, past the
	 * fourth's wall */
	s->have_tents = 1;
	s->tent[0].x = 20.5f; s->tent[0].y = 100.5f; s->tent[0].z = G - 2.5f;
	s->tent[1].x = 480.5f; s->tent[1].y = 100.5f; s->tent[1].z = G - 2.5f;
	bs_set(s, WALLED, "tree=tree t:\nselect\n\tdo hold self 99\n");
	bs_set(s, NOSED, "tree=tree t:\nselect\n\tdo hold self 99\n");
	bs_set(s, OPEN, "tree=tree t:\nselect\n\tdo hold self 99\n");
	bs_set(s, BL_NO_PLAYER, "place.far=400.5 300.5 37.75");
	bs_set(s, WALKER, "tree=tree t:\nselect\n\tdo go_to @far 2\n\twait 1\n");

	for (k = 0; k < 60 * 25; k++) {
		bs_step(s);
		walker_stale |= bot(s, WALKER)->stale_since > 0.0;
		nosed_stale |= bot(s, NOSED)->stale_since > 0.0;
	}
	printf("walled: stale since %.1f (%s); open: %.1f; nosed: %s, looks %.2f %.2f; the minute: %u of %u\n",
	       bot(s, WALLED)->stale_since, bot(s, WALLED)->stale_why, bot(s, OPEN)->stale_since,
	       nosed_stale ? "stale" : "not stale", s->w.players[NOSED].ori.x, s->w.players[NOSED].ori.y,
	       s->e->stale_n, s->e->alive_n);
	CHECK(bot(s, WALLED)->stale_since > 0.0);
	CHECK(bot(s, WALLED)->stale_why[0] != 0);
	CHECK(bot(s, OPEN)->stale_since <= 0.0);
	CHECK(!walker_stale);
	CHECK(!nosed_stale);
	CHECK(s->w.players[NOSED].ori.x < 0.5f);          /* turned from the wall */
	CHECK(s->e->stale_n > 0 && s->e->stale_n < s->e->alive_n);

	/* sent walking (across its room): no longer stale, and its stretch the
	 * longest said */
	bs_set(s, BL_NO_PLAYER, "place.back=97.5 97.5 37.75");
	bs_set(s, WALLED, "tree=tree t:\nselect\n\tdo go_to @back 2\n\twait 1\n");
	bs_run(s, 3.0);
	printf("walled, walking: stale since %.1f; the longest %.1f s: %s\n",
	       bot(s, WALLED)->stale_since, s->e->stale_longest, s->e->stale_longest_why);
	CHECK(bot(s, WALLED)->stale_since <= 0.0);
	CHECK(s->e->stale_longest >= 12.0);      /* stale from 10 s to 25 s */
	CHECK(strncmp(s->e->stale_longest_why, "#0 ", 3) == 0);

	bs_free(s);
	printf("stale_test: %d checks, %d failed\n", checks, failed);
	return failed != 0;
}
