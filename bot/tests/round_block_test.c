/* round_block_test.c -- the simulated server wears a block with a bot's
 * rounds as LSd's lib_bot does (bot_round_on_block), never its own team's.
 *
 * The owner (2026-12-15): bots' bullets break blocks as a player's do, "but
 * not their team's". The numbers are the client's (lib_bot cites them);
 * tests/block_filter_test.lua runs the same cases on lib_bot and checks
 * that brain_sim.h's numbers are lib_bot's.
 *
 *   - a rifle breaks a block of the other team's in 2 rounds, an SMG in 3,
 *     a shotgun in 5 pellets; a block of its own team's never; the map's
 *     own, anybody's;
 *   - healed 10 s after its last hit; z 62 never worn;
 *   - a destroy the mode refuses is refused, and asked again at the next hit;
 *   - and from a trigger: a man with a rifle at a wall of the other team's,
 *     a block gone after two rounds, the blocks rounds broke counted;
 *   - a block a round broke is no dig: no DIG sound "by" the shooter at the
 *     block, which would place him there (his noise is the shot, heard where
 *     he stands); a spade's take still sounds one -- as lib_botlink's
 *     block_event (tests/botlink_test.lua). */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 50 };

static int hits(bs_sim *s, int pid, int gun, int x, int y, int z, int n)
{
	int sent = 0, k;

	s->p[pid].gun = gun;
	for (k = 0; k < n; k++) sent += bs_round_on_block(s, pid, x, y, z, 1);
	return sent;
}

/* the BLOCK events and the DIG sounds pushed since `from` */
static void told_since(const bs_sim *s, size_t from, int *blocks, int *digs)
{
	size_t at = from;

	*blocks = *digs = 0;
	while (at + sizeof(bl_record) <= s->ev_len) {
		bl_record r;

		memcpy(&r, s->ev + at, sizeof r);
		if (r.type == BL_EV_BLOCK) ++*blocks;
		if (r.type == BL_EV_SOUND) {
			bl_ev_sound e;

			memcpy(&e, s->ev + at + sizeof r, sizeof e);
			*digs += e.kind == BL_S_DIG;
		}
		at += sizeof r + (((size_t)r.size - sizeof r + 3) & ~(size_t)3);
	}
}

static void put(bs_sim *s, int x, int y, int z, int team)
{
	bc_map_set(s->truth, x, y, z, 1);
	bs_built(s, x, y, z, team);
}

/* the mode keeps x 150..155 standing against team 1 (its own area, as babel) */
static int keep(bs_sim *s, int by, int x, int y, int z, int action)
{
	(void)y; (void)z; (void)action;
	return !(x >= 150 && x <= 155 && by >= 0 && s->p[by].team == 1);
}

int main(void)
{
	bs_sim *s = bs_new(G, 4);
	int k, broke = 0, blocks, digs;

	printf("a round on a block, as lib_bot wears it\n");
	s->may_edit = keep;
	bs_add(s, 0, 0, 1, 10, BL_GUN_RIFLE, 1, 100.5f, 100.5f, 1.0f, 0.0f);
	bs_add(s, 1, 0, 1, 10, BL_GUN_RIFLE, 2, 102.5f, 140.5f, 1.0f, 0.0f);
	bs_add(s, 2, 0, 2, 10, BL_GUN_RIFLE, 3, 104.5f, 140.5f, 1.0f, 0.0f);
	bs_start(s);

	put(s, 100, 130, 30, 2);
	CHECK(hits(s, 0, BL_GUN_RIFLE, 100, 130, 30, 1) == 0 && bc_map_solid(s->truth, 100, 130, 30));
	CHECK(hits(s, 0, BL_GUN_RIFLE, 100, 130, 30, 1) == 1 && !bc_map_solid(s->truth, 100, 130, 30));
	put(s, 101, 130, 30, 2);
	CHECK(hits(s, 0, BL_GUN_SMG, 101, 130, 30, 2) == 0 && hits(s, 0, BL_GUN_SMG, 101, 130, 30, 1) == 1 &&
	      !bc_map_solid(s->truth, 101, 130, 30));
	put(s, 102, 130, 30, 2);
	CHECK(hits(s, 0, BL_GUN_SHOTGUN, 102, 130, 30, 4) == 0 && hits(s, 0, BL_GUN_SHOTGUN, 102, 130, 30, 1) == 1 &&
	      !bc_map_solid(s->truth, 102, 130, 30));
	put(s, 103, 130, 30, 1);
	CHECK(hits(s, 1, BL_GUN_RIFLE, 103, 130, 30, 10) == 0 && bc_map_solid(s->truth, 103, 130, 30));
	CHECK(hits(s, 2, BL_GUN_RIFLE, 103, 130, 30, 2) == 1 && !bc_map_solid(s->truth, 103, 130, 30));
	put(s, 104, 130, 30, 0);
	CHECK(hits(s, 1, BL_GUN_RIFLE, 104, 130, 30, 2) == 1 && !bc_map_solid(s->truth, 104, 130, 30));
	put(s, 105, 130, 30, 2);
	hits(s, 0, BL_GUN_RIFLE, 105, 130, 30, 1);
	s->time += 10.0;
	CHECK(hits(s, 0, BL_GUN_RIFLE, 105, 130, 30, 1) == 0 && bc_map_solid(s->truth, 105, 130, 30));
	s->time += 9.0;
	CHECK(hits(s, 0, BL_GUN_RIFLE, 105, 130, 30, 1) == 1 && !bc_map_solid(s->truth, 105, 130, 30));
	put(s, 106, 130, 62, 2);
	CHECK(hits(s, 0, BL_GUN_RIFLE, 106, 130, 62, 5) == 0 && bc_map_solid(s->truth, 106, 130, 62));
	put(s, 150, 130, 30, 0);
	CHECK(hits(s, 0, BL_GUN_RIFLE, 150, 130, 30, 2) == 1 && bc_map_solid(s->truth, 150, 130, 30));
	CHECK(hits(s, 0, BL_GUN_RIFLE, 150, 130, 30, 1) == 1 && bc_map_solid(s->truth, 150, 130, 30));
	put(s, 108, 130, 30, 2);
	s->p[0].gun = BL_GUN_RIFLE;
	bs_round_on_block(s, 0, 108, 130, 30, 1);
	CHECK(bs_round_on_block(s, 0, 108, 130, 30, 0) == 0 && bc_map_solid(s->truth, 108, 130, 30));

	printf("a rifle's trigger at a wall of the other team's\n");
	for (k = 0; k < 3; k++) put(s, 120, 99 + k, G - 2, 2), put(s, 120, 99 + k, G - 3, 2);
	s->p[0].gun = BL_GUN_RIFLE;
	s->p[0].tool = BL_TOOL_GUN;
	s->p[0].mag = 10;
	s->p[0].ori.x = 1.0f; s->p[0].ori.y = 0.0f; s->p[0].ori.z = 0.0f;
	s->round_breaks[0] = s->round_breaks[1] = 0;
	for (k = 0; k < 60 * 2; k++) {
		s->p[0].script_fire = 1;
		s->p[0].ori.x = 1.0f; s->p[0].ori.y = 0.0f; s->p[0].ori.z = 0.0f;
		bs_step(s);
		if (!broke && s->round_breaks[1] == 1) broke = s->p[0].shots;
	}
	printf("  broken after %d rounds; rounds broke %d of the other team's, %d nobody's\n", broke, s->round_breaks[1], s->round_breaks[0]);
	CHECK(broke == 2);
	CHECK(s->round_breaks[1] >= 1 && s->round_breaks[0] == 0);

	printf("a block a round broke is no dig; a spade's is\n");
	s->ev_len = 0;                      /* (what the engine was not given yet: not this test's) */
	put(s, 110, 130, 30, 2);
	s->p[0].tool = BL_TOOL_GUN;
	CHECK(hits(s, 0, BL_GUN_RIFLE, 110, 130, 30, 2) == 1 && !bc_map_solid(s->truth, 110, 130, 30));
	told_since(s, 0, &blocks, &digs);
	printf("  a round's: %d BLOCK, %d DIG\n", blocks, digs);
	CHECK(blocks == 1 && digs == 0);
	s->ev_len = 0;
	put(s, 111, 130, 30, 2);
	s->p[0].tool = BL_TOOL_SPADE;
	CHECK(bs_take(s, 0, 111, 130, 30, BL_B_DESTROY) == 1);
	told_since(s, 0, &blocks, &digs);
	printf("  a spade's: %d BLOCK, %d DIG\n", blocks, digs);
	CHECK(blocks == 1 && digs == 1);
	bs_free(s);
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
