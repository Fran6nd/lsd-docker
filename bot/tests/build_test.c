/* build_test.c -- building as the purpose: `build_at` and `dig_at`, and
 * the way a script lays a structure out for them (a stair to a platform
 * in the sky, as babel_plus does), on the simulated server of brain_sim.h */
#include "brain_sim.h"

static int checks, failed;
#define CHECK(c) do { checks++; if (!(c)) { failed++; printf("  FAILED %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

enum { G = 40, PZ = 1, SY = 240, SX0 = 205 };

/* the platform: a slab at PZ, x 206..230, y 236..250 */
static void platform(bs_sim *s)
{
	bs_box(s, SX0 + 1, 236, PZ, 230, 250, PZ, 1);
}

/* step k of the stair: the block at (SX0 - k, SY, PZ + 1 + k); built from
 * the ground (the highest k that is not in the ground) up to k = 0, which
 * is a voxel under the platform's level, a step up from it */
static int step_z(int k) { return PZ + 1 + k; }

static int base_k(void)
{
	int k;

	for (k = 0; step_z(k) < G - 1; k++) ;
	return k;      /* step_z(base) is G - 1: on the ground, the first built */
}

/* what the script does each half second: the next missing step, from the
 * bottom; -1 when the stair is whole */
static int next_step(const bs_sim *s)
{
	int k;

	for (k = base_k(); k >= 0; k--)
		if (!bc_map_solid(s->truth, SX0 - k, SY, step_z(k)))
			return k;
	return -1;
}

static void say_place(bs_sim *s, const char *name, float x, float y, float z)
{
	char t[96];

	snprintf(t, sizeof t, "place.%s=%.1f %.1f %.1f", name, (double)x, (double)y, (double)z);
	bs_set(s, BL_NO_PLAYER, t);
}

static void test_stair(void)
{
	bs_sim *s = bs_new(G, 8);
	int i, k, built0 = 0, built = 0, top = 0, at = -1, pid;
	double done_at = -1.0;

	printf("a stair to a platform in the sky, a step at a time\n");
	s->have_tents = 1;
	s->tent[0].x = 160.5f; s->tent[0].y = 240.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 320.5f; s->tent[1].y = 240.5f; s->tent[1].z = (float)G - 2.25f;
	platform(s);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tseq\n\t\tif fact stair_done\n\t\tdo go_to @top 2\n\tdo build_at @stair\n\twait 1\n");
	say_place(s, "top", 218.5f, 243.5f, (float)PZ - 2.25f);
	for (pid = 0; pid < 4; pid++)
		bs_add(s, pid, 1, 1, 6, BL_GUN_RIFLE, 300u + (uint32_t)pid * 17u, 170.5f + (float)pid * 2.0f, 244.5f, 1, 0);
	for (k = 0; k <= base_k(); k++)
		built0 += bc_map_solid(s->truth, SX0 - k, SY, step_z(k));
	for (i = 0; i < 60 * 180; i++) {
		if (i % 30 == 0) {
			k = next_step(s);
			if (k >= 0) {
				say_place(s, "stair", (float)(SX0 - k) + 0.5f, (float)SY + 0.5f, (float)step_z(k) - 2.25f);
			} else if (done_at < 0.0) {
				done_at = i / 60.0;
				bs_set(s, BL_NO_PLAYER, "fact.stair_done=1");
			}
		}
		bs_step(s);
		for (pid = 0; pid < 4 && at < 0; pid++)
			if (s->p[pid].body.pos.x > (float)SX0 + 1.0f && bc_body_feet(&s->p[pid].body) < (float)PZ + 0.5f &&
			    !s->p[pid].body.airborne)
				at = i;
		if (at >= 0 && done_at >= 0.0)
			break;
	}
	for (k = 0; k <= base_k(); k++)
		built += bc_map_solid(s->truth, SX0 - k, SY, step_z(k));
	for (pid = 0; pid < 4; pid++)
		top += bc_body_feet(&s->p[pid].body) < (float)PZ + 0.5f;
	printf("  %d steps to build (%d up); four bots, edit=all: %d built, the stair whole after %.0f s; one on the platform after %.0f s (%d there at the end); %u edits, %u plans\n",
	       base_k() + 1, G - 1 - PZ, built - built0, done_at, at / 60.0, top, (unsigned)bc_engine_stats_get(s->e)->edits,
	       (unsigned)bc_engine_stats_get(s->e)->plans);
	printf("  edits the server refused for not being in the bot's sight: %d\n", s->vis_refused);
	CHECK(done_at > 0.0 && done_at < 150.0);
	CHECK(s->vis_refused == 0);
	CHECK(s->into_self == 0);
	CHECK(at > 0);
	bs_free(s);
}

static void test_dig_at(void)
{
	bs_sim *s = bs_new(G, 4);
	int i;

	printf("dig_at: a block a script names, taken away\n");
	s->have_tents = 1;
	s->tent[0].x = 160.5f; s->tent[0].y = 240.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 320.5f; s->tent[1].y = 240.5f; s->tent[1].z = (float)G - 2.25f;
	bs_box(s, 200, 240, G - 3, 200, 240, G - 1, 1);         /* a post three high */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	bs_set(s, BL_NO_PLAYER, "place.post=200.5 240.5 38.5");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo dig_at @post\n\twait 60\n");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, 180.5f, 240.5f, 1, 0);
	for (i = 0; i < 60 * 15 && bc_map_solid(s->truth, 200, 240, 38); i++)
		bs_step(s);
	printf("  the post's middle block gone after %.1f s\n", i / 60.0);
	CHECK(!bc_map_solid(s->truth, 200, 240, 38));
	bs_free(s);
}

/* A zone for one team (babel_protect: nobody breaks his own team's tower
 * area): its bots leave the post alone, the other team's dig it. */
static void test_team_zone(void)
{
	int team, i, gone[3] = { 0, 0, 0 };

	printf("a zone for one team: its bots do not dig there, the other's do\n");
	for (team = 1; team <= 2; team++) {
		bs_sim *s = bs_new(G, 4);

		s->have_tents = 1;
		s->tent[0].x = 160.5f; s->tent[0].y = 240.5f; s->tent[0].z = (float)G - 2.25f;
		s->tent[1].x = 320.5f; s->tent[1].y = 240.5f; s->tent[1].z = (float)G - 2.25f;
		bs_box(s, 200, 240, G - 3, 200, 240, G - 1, 1);
		bs_start(s);
		bs_set(s, BL_NO_PLAYER, "edit=dig");
		bs_set(s, BL_NO_PLAYER, "zone=150 230 210 250 nobuild; 190 230 210 250 nodig team 1");
		bs_set(s, BL_NO_PLAYER, "place.post=200.5 240.5 38.5");
		bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo dig_at @post\n\twait 60\n");
		bs_add(s, 0, 1, team, 6, BL_GUN_RIFLE, 5, 180.5f, 240.5f, 1, 0);
		for (i = 0; i < 60 * 15; i++)
			bs_step(s);
		gone[team] = !bc_map_solid(s->truth, 200, 240, 38);
		bs_free(s);
	}
	printf("  team 1 (whose zone it is): %s; team 2: %s\n", gone[1] ? "dug it" : "left it", gone[2] ? "dug it" : "left it");
	CHECK(!gone[1] && gone[2]);
}

/* A bot up where it cannot get down makes its height a vantage: a level
 * walkway toward the enemy's base, a block a step as a player bridges,
 * until it sees the base within its gun's reach; then it camps there and
 * shoots what comes into view. (The owner, of keidoro's sky slab: "bots
 * stuck here should at least try to bridge to camp other enemies' spawn") */
static void test_perch(void)
{
	static const char *const edits[2] = { "edit=all", "edit=none" };
	int k;

	printf("build_perch: a walkway off a slab in the sky, toward their base\n");
	for (k = 0; k < 2; k++) {
		bs_sim *s = bs_new(G, 4);
		int i, from_x = 239, shots;
		float far_x = 0.0f;

		s->have_tents = 1;
		s->tent[0].x = 160.5f; s->tent[0].y = 256.5f; s->tent[0].z = (float)G - 2.25f;
		s->tent[1].x = 340.5f; s->tent[1].y = 256.5f; s->tent[1].z = (float)G - 2.25f;
		bs_box(s, 230, 250, 0, from_x, 262, 0, 1);         /* a slab at the map's top */
		bs_start(s);
		bs_set(s, BL_NO_PLAYER, edits[k]);
		bs_set(s, BL_NO_PLAYER, "leaders.per=0");
		bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tseq\n\t\tif enemy_visible\n\t\tdo fight\n\tseq\n\t\tdo build_perch enemy_base\n\t\tdo camp 120\n\tdo hold self 10\n");
		bs_add(s, 0, 1, 1, 8, BL_GUN_RIFLE, 41, 235.5f, 256.5f, 1, 0);
		bc_body_place(&s->p[0].body, s->truth, 235.5f, 256.5f, 0, 0);
		for (i = 0; i < 60 * 90; i++) {
			if (i == 60 * 60)           /* a man walks out of their base */
				bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 1, 330.5f, 256.5f, -1, 0);
			if (i > 60 * 60) s->p[1].hp = 100;
			bs_step(s);
			if (s->p[0].body.pos.x > far_x) far_x = s->p[0].body.pos.x;
		}
		shots = s->p[0].shots;
		printf("  %s: %d blocks used (of 50), out to x %.1f (the slab ends at %d, their base at 340), still at the top: %s, "
		       "a man near their base from 60 s: %d rounds at him, %d hits; refused for not in sight: %d\n",
		       edits[k], 50 - s->p[0].blocks, (double)far_x, from_x, bc_body_feet(&s->p[0].body) < 0.5f ? "yes" : "NO",
		       shots, s->p[0].hits, s->vis_refused);
		CHECK(bc_body_feet(&s->p[0].body) < 0.5f);
		CHECK(s->vis_refused == 0);
		CHECK(s->into_self == 0);
		if (k == 0) {
			CHECK(far_x > (float)from_x + 5.0f && 50 - s->p[0].blocks > 5);
			CHECK(shots > 0);
		} else {
			CHECK(far_x < (float)from_x + 1.0f && s->p[0].blocks == 50);
		}
		bs_free(s);
	}
}

/* ---------------------------------------------------------------------- */
/* TOWER WORK: the stair as bots build it -- a band two voxels deep, each   */
/* column's step and the voxel under it (its riser), face to face with the  */
/* next -- one row wide. Dug anywhere, what is above falls (the cull).       */

static void band_cells(int k, int cell, int *x, int *z)
{
	*x = SX0 - k;
	*z = step_z(k) + cell;          /* cell 0: the step; 1: under it */
}

static void lay_band(bs_sim *s, int y)
{
	int k, c, x, z;

	for (k = 0; k <= base_k(); k++)
		for (c = 0; c < 2; c++) {
			band_cells(k, c, &x, &z);
			if (z < G)
				bs_box(s, x, y, z, x, y, z, 1);
		}
}

static int band_solid(const bs_sim *s, int y)
{
	int k, c, x, z, n = 0;

	for (k = 0; k <= base_k(); k++)
		for (c = 0; c < 2; c++) {
			band_cells(k, c, &x, &z);
			n += z < G && bc_map_solid(s->truth, x, y, z);
		}
	return n;
}

static bs_sim *tower_field(void)
{
	bs_sim *s = bs_new(G, 8);

	s->have_tents = 1;
	s->tent[0].x = 160.5f; s->tent[0].y = 240.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 320.5f; s->tent[1].y = 240.5f; s->tent[1].z = (float)G - 2.25f;
	platform(s);
	return s;
}

/* The other team's stair, propped by a pillar from the ground under its
 * middle: its foot no longer brings it down. The raider is told only
 * where the stair is; it digs where the most falls -- found by the
 * server's own collapse, run on its map -- and the most falls. */
static void test_dig_weakest(void)
{
	bs_sim *s = tower_field();
	int P = base_k() / 2, px = SX0 - P, i, k, c, x, z, best = 0, foot, before, after, pz = step_z(P) + 2;
	char t[96];

	printf("dig_weakest: their stair, propped in the middle, broken where most of it falls\n");
	lay_band(s, SY);
	bs_box(s, px, SY, pz, px, SY, G - 1, 1);           /* the pillar */
	/* what a cut of one block would drop, each step of the stair round the
	 * place: its top face is what a player on the stair sees (a riser's
	 * faces -- its sides on a stair one row wide, its bottom high over the
	 * ground -- are seen from nowhere one can stand) */
	for (k = 0; k <= base_k(); k++)
		for (c = 0; c < 1; c++) {
			band_cells(k, c, &x, &z);
			if (z < G && (x - px) * (x - px) + (z - pz) * (z - pz) <= 36) {
				int n = bc_cull_would_drop(s->truth, s->cull, x, SY, z, -1, -1, -1);

				if (n > best) best = n;
			}
		}
	band_cells(base_k(), 0, &x, &z);          /* the lowest step, on the ground */
	foot = bc_cull_would_drop(s->truth, s->cull, x, SY, z, -1, -1, -1);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	snprintf(t, sizeof t, "place.breach=%d.5 %d.5 %d.5", px, SY, pz);
	bs_set(s, BL_NO_PLAYER, t);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo dig_weakest @breach\n\twait 60\n");
	bs_add(s, 0, 1, 2, 6, BL_GUN_RIFLE, 41, (float)px - 6.5f, (float)SY + 3.5f, 1, 0);
	s->p[0].grenades = 0;                       /* nothing to throw: the spade */
	before = band_solid(s, SY);
	for (i = 0; i < 60 * 40 && band_solid(s, SY) == before; i++)
		bs_step(s);
	after = band_solid(s, SY);
	printf("  a cut at its foot would drop %d; the most a step round the place drops is %d; it dug, and %d fell (after %.1f s); refused for sight: %d\n",
	       foot, best, before - after - 1, i / 60.0, s->vis_refused);
	CHECK(foot == 0);                          /* the pillar holds it: the foot is no weak point */
	CHECK(best > 10);
	CHECK(before - after - 1 == best);         /* it found the weakest block, and the server dropped the rest */
	CHECK(s->vis_refused == 0);
	CHECK(s->into_self == 0);
	bs_free(s);
}

/* Their stair broken from a distance, never setting foot on it. One row
 * wide, its weak point is low, where it leaves the ground: a grenade's
 * (a hand grenade lands on nothing 17 or more over the thrower: no arc
 * reaches). Propped in the middle, its weak point is high, over the prop:
 * a weapon the tree names (a rocket: the server's "inv rocket x y z", here
 * played as the server plays it, a blast that takes 3x3x3). */
static void ranged_pass(int grenades, const char *item, int propped, float from_x, int *fell, int *climbed, double *secs, int *spade_digs)
{
	bs_sim *s = tower_field();
	int P = base_k() / 2, px = SX0 - P, pz = step_z(P) + 2, i, before, k;
	char t[128];

	lay_band(s, SY);
	if (propped)
		bs_box(s, px, SY, pz, px, SY, G - 1, 1);       /* the pillar */
	else
		px = SX0 - base_k() + 3, pz = G - 3;       /* the breach: low, where it leaves the ground */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	snprintf(t, sizeof t, "place.breach=%d.5 %d.5 %d.5", px, SY, pz);
	bs_set(s, BL_NO_PLAYER, t);
	snprintf(t, sizeof t, "tree=tree t:\nselect\n\tdo dig_weakest @breach 6%s%s\n\twait 60\n", item ? " " : "", item ? item : "");
	bs_set(s, BL_NO_PLAYER, t);
	bs_add(s, 0, 1, 2, 8, BL_GUN_RIFLE, 41, from_x, (float)SY + 6.5f, -1, 0);
	s->p[0].grenades = grenades;
	if (item) {
		snprintf(t, sizeof t, "item.%s=1", item);
		bs_set(s, 0, t);
	}
	before = band_solid(s, SY);
	*climbed = 0;
	*spade_digs = 0;
	k = s->p[0].cmds;
	for (i = 0; i < 60 * 40 && band_solid(s, SY) > before - 3; i++) {
		bs_step(s);
		if (s->p[0].cmds != k) {
			float x, y, z;

			k = s->p[0].cmds;
			if (item && sscanf(s->p[0].last_cmd + strlen("inv ") + strlen(item), " %f %f %f", &x, &y, &z) == 3)
				bs_block(s, BL_NO_PLAYER, (int)floorf(x), (int)floorf(y), (int)floorf(z), BL_B_GRENADE);
		}
		if (fabsf(s->p[0].body.pos.y - (float)SY - 0.5f) < 0.6f && bc_body_feet(&s->p[0].body) < (float)G - 0.5f)
			*climbed = 1;                     /* on their stair */
	}
	*fell = before - band_solid(s, SY);
	*secs = i / 60.0;
	*spade_digs = (int)bc_engine_stats_get(s->e)->edits;
	bs_free(s);
}

/* A PLACE TO THROW FROM (babel, 2026-12-03: raids stood at the platform's
 * edge, 20 to 30 off the cut and over it, three grenades each, and went
 * down the stair to dig it). A raider on a platform, 30 back from its edge,
 * their stair under that edge: from where he is no grenade reaches the cut;
 * from nearer the edge one does. He goes there, throws, and it falls: he
 * never sets foot on it. */
static void test_throwing_stand(void)
{
	enum { P = 8, EDGE = 275 };
	bs_sim *s = bs_new(G, 4);
	int i, k, steps = G - P - 1, whole = 0, left = 0, cut_at = -1, off = 0, x = EDGE + 1 + steps / 2, z = P + 1 + steps / 2;

	printf("dig_weakest, no grenade reaching it from here: to a place one does\n");
	bs_box(s, 226, 240, P, EDGE, 271, P, 1);
	for (k = 0; k < steps; k++)
		bs_box(s, EDGE + 1 + k, 255, P + 1 + k, EDGE + 1 + k, 255, P + 2 + k, 1);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	say_place(s, "breach", (float)x + 0.5f, 255.5f, (float)z + 0.5f);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo dig_weakest @breach 6\n\twait 1\n");
	bs_add(s, 0, 1, 2, 10, BL_GUN_RIFLE, 4100u, (float)EDGE - 30.0f, 255.5f, 1, 0);
	for (k = 0; k < steps; k++) whole += bc_map_solid(s->truth, EDGE + 1 + k, 255, P + 1 + k);
	for (i = 0; i < 60 * 40 && cut_at < 0; i++) {
		bs_step(s);
		off |= bc_body_feet(&s->p[0].body) > (float)P + 0.5f;
		for (left = k = 0; k < steps; k++) left += bc_map_solid(s->truth, EDGE + 1 + k, 255, P + 1 + k);
		if (left < whole - 5) cut_at = i;
	}
	printf("  %d steps, %d left after %.1f s; %d grenades thrown, spade digs %d; he left the platform: %s\n", whole, left, i / 60.0,
	       s->nades_thrown, s->edits, off ? "yes" : "no");
	CHECK(cut_at >= 0 && s->nades_thrown >= 1);
	CHECK(s->edits == 0 && !off);
	bs_free(s);
}

/* AN ITEM'S BLAST TAKES NO TEAM-MATE (what a bot takes out, one rule): their
 * stair, propped, a rocket, and a man of the raider's own team on a thin
 * pillar two voxels beside it, its top within the rocket's crater (reach
 * 3: item.rocket.blast). No rocket goes; told nothing of its blast, it
 * goes, as before. */
static int item_blast_pass(int blast, int *mate_up)
{
	bs_sim *s = tower_field();
	int P = base_k() / 2, px = SX0 - P, pz = step_z(P) + 2, i, k, rockets = 0;
	char t[128];

	lay_band(s, SY);
	bs_box(s, px, SY, pz, px, SY, G - 1, 1);                   /* the prop */
	bs_box(s, px, SY + 2, pz - 2, px, SY + 2, G - 1, 1);       /* the team-mate's pillar */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	snprintf(t, sizeof t, "place.breach=%d.5 %d.5 %d.5", px, SY, pz);
	bs_set(s, BL_NO_PLAYER, t);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo dig_weakest @breach 6 rocket\n\twait 60\n");
	if (blast) bs_set(s, BL_NO_PLAYER, "item.rocket.blast=3");
	bs_add(s, 1, 0, 2, 5, BL_GUN_RIFLE, 43, (float)px + 0.5f, (float)SY + 2.5f, -1, 0);
	s->p[1].body.pos.z = (float)(pz - 2) - 2.25f;              /* on its top */
	bs_run(s, 1.0);
	bs_add(s, 0, 1, 2, 8, BL_GUN_RIFLE, 41, (float)px - 40.5f, (float)SY + 6.5f, -1, 0);
	s->p[0].grenades = 0;
	s->p[0].reserve = 0;
	bs_set(s, 0, "item.rocket=1");
	k = s->p[0].cmds;
	for (i = 0; i < 60 * 20; i++) {
		s->p[1].hp = 100;
		bs_step(s);
		if (s->p[0].cmds != k) {
			k = s->p[0].cmds;
			rockets += !strncmp(s->p[0].last_cmd, "inv rocket", 10);
		}
	}
	*mate_up = bc_body_feet(&s->p[1].body) < (float)(pz - 2) + 0.5f;
	bs_free(s);
	return rockets;
}

static void test_item_blast(void)
{
	int up, told, untold, up2;

	printf("an item's blast takes no team-mate: a rocket at their stair, a man of its own beside it\n");
	told = item_blast_pass(1, &up);
	untold = item_blast_pass(0, &up2);
	printf("  its blast told (3): %d rockets, he is %s; told nothing: %d rockets\n", told, up ? "up there" : "down", untold);
	CHECK(told == 0 && up);
	CHECK(untold >= 1);
}

static void test_ranged_cut(void)
{
	int fell, climbed, digs, px = SX0 - base_k() / 2;
	double secs;

	printf("dig_weakest from a distance: grenades, a rocket\n");
	ranged_pass(3, NULL, 0, (float)(SX0 - base_k()) - 22.5f, &fell, &climbed, &secs, &digs);
	printf("  one row wide, 3 grenades, 22 off its foot: %d blocks fell after %.1f s; it climbed their stair: %s; spade digs %d\n",
	       fell, secs, climbed ? "yes" : "no", digs);
	CHECK(fell > 10 && !climbed && digs == 0);
	ranged_pass(0, "rocket", 1, (float)px - 40.5f, &fell, &climbed, &secs, &digs);
	printf("  propped, a rocket, 40 off: %d fell after %.1f s; climbed: %s; spade digs %d\n", fell, secs, climbed ? "yes" : "no", digs);
	CHECK(fell > 10 && !climbed && digs == 0);
}

/* Their stair one row wide: dug at the foot, it all falls. Widened -- a
 * second band beside it, put a block at a time as a player puts them
 * (put_at) -- the same dig takes one block, and the stair stands. */
static void test_widen(void)
{
	bs_sim *s = tower_field();
	int i, k, c, x, z, pid, alone, widened, before, foot_x = 0, foot_z = 0, total = 0, made;
	char t[96];

	printf("put_at: a stair widened by a second row, a block at a time; then dug at its foot\n");
	lay_band(s, SY);
	/* its weak point: the block a cut at which drops the most (low down,
	 * where the band leaves the ground) */
	alone = 0;
	for (k = 0; k <= base_k(); k++)
		for (c = 0; c < 2; c++) {
			int n;

			band_cells(k, c, &x, &z);
			if (z < G && (n = bc_cull_would_drop(s->truth, s->cull, x, SY, z, -1, -1, -1)) > alone) {
				alone = n; foot_x = x; foot_z = z;
			}
		}
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo put_at @widen\n\twait 1\n");
	for (pid = 0; pid < 3; pid++)
		bs_add(s, pid, 1, 1, 6, BL_GUN_RIFLE, 500u + (uint32_t)pid * 13u, (float)(SX0 - base_k()) - 4.5f + (float)pid,
		       (float)SY + 4.5f, 1, 0);
	for (k = 0; k <= base_k(); k++)
		for (c = 0; c < 2; c++) {
			band_cells(k, c, &x, &z);
			total += z < G;
		}
	for (i = 0; i < 60 * 300; i++) {
		if (i % 30 == 0) {
			/* the script: the lowest cell of the second band not yet there */
			int nx = -1, nz = -1;

			for (k = base_k(); k >= 0 && nx < 0; k--)
				for (c = 1; c >= 0 && nx < 0; c--) {
					band_cells(k, c, &x, &z);
					if (z < G && !bc_map_solid(s->truth, x, SY + 1, z)) { nx = x; nz = z; }
				}
			if (nx < 0)
				break;
			snprintf(t, sizeof t, "place.widen=%d.5 %d.5 %d.5", nx, SY + 1, nz);
			bs_set(s, BL_NO_PLAYER, t);
		}
		bs_step(s);
	}
	made = band_solid(s, SY + 1);
	widened = bc_cull_would_drop(s->truth, s->cull, foot_x, SY, foot_z, -1, -1, -1);
	printf("  the second row: %d of %d blocks after %.0f s, refused for sight: %d\n", made, total, i / 60.0, s->vis_refused);
	printf("  a dig at the first row's weak point would drop %d one row wide, %d widened\n", alone, widened);
	CHECK(made == total);
	CHECK(s->vis_refused == 0);
	CHECK(s->into_self == 0);
	CHECK(alone > 2 * base_k() - 4);           /* all of it */
	CHECK(widened == 0);
	/* and dug: one block goes, the stair stands */
	before = band_solid(s, SY);
	bs_block(s, 100, foot_x, SY, foot_z, BL_B_DESTROY);
	CHECK(band_solid(s, SY) == before - 1);
	bs_free(s);
}

/* Ours propped: a pillar from the ground beside its middle step, up to
 * the step's own level, where it meets the stair face to face -- built as
 * a player builds a pillar, standing on it as it rises (build_at on the
 * next block up). A cut at the weak point low down no longer drops what
 * is above the pillar. */
static void test_pillar(void)
{
	bs_sim *s = tower_field();
	int P = base_k() / 2, px = SX0 - P, top = step_z(P), py = SY - 1, i, z, pid, before_drop, after_drop, made = 0, fx = 0, fz = 0, n, k;
	char t[96];

	printf("a pillar from the ground beside the stair's middle step, up to it\n");
	lay_band(s, SY);
	before_drop = 0;
	for (k = 0; k <= base_k(); k++) {
		int x;

		band_cells(k, 0, &x, &z);
		if (z < G && (n = bc_cull_would_drop(s->truth, s->cull, x, SY, z, -1, -1, -1)) > before_drop) {
			before_drop = n; fx = x; fz = z;
		}
	}
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_at @prop\n\twait 1\n");
	for (pid = 0; pid < 2; pid++)
		bs_add(s, pid, 1, 1, 6, BL_GUN_RIFLE, 900u + (uint32_t)pid * 11u, (float)px - 3.5f + (float)pid, (float)py - 3.5f, 1, 0);
	for (i = 0; i < 60 * 200; i++) {
		if (i % 30 == 0) {
			int nz = -1;

			for (z = G - 1; z >= top && nz < 0; z--)
				if (!bc_map_solid(s->truth, px, py, z)) nz = z;
			if (nz < 0)
				break;
			say_place(s, "prop", (float)px + 0.5f, (float)py + 0.5f, (float)nz - 2.25f);
		}
		bs_step(s);
	}
	for (z = top; z < G; z++)
		made += bc_map_solid(s->truth, px, py, z);
	after_drop = bc_cull_would_drop(s->truth, s->cull, fx, SY, fz, -1, -1, -1);
	printf("  %d of %d blocks of the pillar after %.0f s, refused for sight: %d; a cut at the weak point would drop %d before, %d after\n",
	       made, G - top, i / 60.0, s->vis_refused, before_drop, after_drop);
	(void)t;
	CHECK(made == G - top);
	CHECK(s->vis_refused == 0);
	CHECK(s->into_self == 0);
	CHECK(after_drop < before_drop / 2);
	bs_free(s);
}

/* BUILDING IS A HELD FOCUS: one builder on the band's second row, block
 * after block -- the block stays in its hand from the first to the last
 * (it used to take the gun out between every two); an enemy walks into
 * sight a while: the gun out, once, and back to building when he is
 * gone. */
static void focus_pass(int distract, int *aways, int *made, int *total)
{
	bs_sim *s = tower_field();
	int i, k, c, x, z, len = 0, had_block = 0;
	char *text = calloc(1, 1 << 16), *msg;

	lay_band(s, SY);
	*total = 0;
	for (k = base_k(); k >= 0; k--)
		for (c = 1; c >= 0; c--) {
			band_cells(k, c, &x, &z);
			if (z >= G) continue;
			len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d", *total ? "; " : "", x, SY + 1, z);
			(*total)++;
		}
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	msg = malloc((size_t)len + 32);
	sprintf(msg, "blueprint.row2@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_part row2\n\twait 1\n");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 500u, (float)(SX0 - base_k()) - 4.5f, (float)SY + 4.5f, 1, 0);
	*aways = 0;
	for (i = 0; i < 60 * 120 && band_solid(s, SY + 1) < *total; i++) {
		s->p[0].blocks = 50;
		if (distract && i == 60 * 12)          /* an enemy in sight of it, standing, for 3 s */
			bs_add(s, 100, 0, 2, 5, BL_GUN_RIFLE, 1, s->p[0].body.pos.x + 12.0f, s->p[0].body.pos.y + 6.0f, -1, 0);
		if (distract && i == 60 * 15)
			s->p[100].alive = 0;
		if (distract && i > 60 * 12) s->p[100].hp = 100;
		bs_step(s);
		if (s->p[0].tool == BL_TOOL_BLOCK) had_block = 1;
		else if (had_block) { (*aways)++; had_block = 0; }
	}
	*made = band_solid(s, SY + 1);
	bs_free(s);
}

static void test_focus(void)
{
	int aways0, aways1, made0, made1, total;

	printf("building is a held focus: the block in hand from block to block; an enemy in sight takes it away once\n");
	focus_pass(0, &aways0, &made0, &total);
	focus_pass(1, &aways1, &made1, &total);
	printf("  %d blocks: no enemy, %d built, the block put away %d times; an enemy in sight 3 s, %d built, put away %d times\n",
	       total, made0, aways0, made1, aways1);
	CHECK(made0 == total && aways0 == 0);
	CHECK(made1 == total && aways1 == 1);
}

/* A MAN IT WOULD NOT FIRE AT STOPS NO BUILDER. Parts put from a stand (a
 * low wall under a beam: nothing to climb onto), an enemy standing in
 * plain sight past what the builder engages at, the whole time: the wall
 * goes up at once. Builders stood at their stand with the gun out for such
 * a man, 60 to 140 off, without a round fired, till the part was given up
 * after 15 s and kept from the whole team for 30 (babel, 2026-12-03: 93%
 * of the time spent standing still at a part). One near enough to be shot
 * at still takes the block away (focus_pass). */
static void far_man_pass(int there, double *secs, int *made, int *seen, int *shots, float *off)
{
	enum { N = 10, X = 180, Y = 250 };
	bs_sim *s = bs_new(G, 4);
	char t[512];
	int i, k, len = snprintf(t, sizeof t, "blueprint.wall@1=");

	for (k = 0; k < N; k++)
		len += snprintf(t + len, sizeof t - (size_t)len, "%s%d %d %d", k ? "; " : "", X + k, Y, G - 1);
	bs_box(s, X, Y, G - 2, X + N - 1, Y, G - 2, 1);         /* the beam */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, t);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_part wall\n\twait 1\n");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 500u, (float)X + 4.5f, (float)Y + 4.5f, 0, -1);
	if (there)
		bs_add(s, 100, 0, 2, 5, BL_GUN_RIFLE, 1, (float)X + 4.5f, (float)Y - 106.5f, 0, 1);
	*seen = *made = 0;
	for (i = 0; i < 60 * 90 && *made < N; i++) {
		s->p[0].blocks = 50;
		if (there) s->p[100].hp = 100;
		bs_step(s);
		*seen += bc_engine_bot(s->e, 0)->senses.n_visible > 0;
		for (*made = 0, k = 0; k < N; k++) *made += bc_map_solid(s->truth, X + k, Y, G - 1);
	}
	*secs = i / 60.0;
	*shots = s->p[0].shots;
	*off = there ? bs_dist(s, 0, 100) - bc_engage_range(bc_engine_bot(s->e, 0)) : 0.0f;
	bs_free(s);
}

static void test_far_man(void)
{
	double alone, with;
	int made0, made1, seen, shots;
	float off;

	printf("a man it would not fire at, in plain sight, stops no builder\n");
	far_man_pass(0, &alone, &made0, &seen, &shots, &off);
	far_man_pass(1, &with, &made1, &seen, &shots, &off);
	printf("  10 parts put from a stand: alone %d in %.1f s; with an enemy %.0f voxels past its range, in sight for %.1f s: %d in %.1f s, %d rounds\n",
	       made0, alone, (double)off, seen / 60.0, made1, with, shots);
	CHECK(made0 == 10);
	CHECK(off > 5.0f && shots == 0 && seen > with * 60.0 / 2);      /* it had him in sight, and would not fire */
	CHECK(made1 == 10 && with < 2.0 * alone + 2.0);
}

/* LINKS (brace): a stair stands on its foot only; two builders brace it --
 * a line from the ground up beside the middle of what the worst cut would
 * drop, chosen by the server's collapse -- once, twice: the worst single
 * cut drops a fraction of what it did, each link one block line. And the
 * stair is still a stair: no link stands on a step, in the room a body
 * walks up it through (live, 2026-12-02, live3/map2.vxl: links a block
 * high on the lower steps of a braced stair -- nobody climbed it again,
 * and its builders gave its next parts up, "no way to where it is put
 * from", for minutes). */
static int worst_cut(bs_sim *s, int y)
{
	int k, c, x, z, n, worst = 0;

	for (k = 0; k <= base_k(); k++)
		for (c = 0; c < 2; c++) {
			band_cells(k, c, &x, &z);
			if (z < G && (n = bc_cull_would_drop(s->truth, s->cull, x, y, z, -1, -1, -1)) > worst)
				worst = n;
		}
	return worst;
}

static void test_brace(void)
{
	bs_sim *s = tower_field();
	int i, k, x, z, c, len = 0, before, after, lines0, blocked = 0;
	char *text = calloc(1, 1 << 16), *msg;

	printf("brace: links where a cut would drop the most, each one block line\n");
	lay_band(s, SY);
	before = worst_cut(s, SY);
	for (k = base_k(); k >= 0; k--)
		for (c = 1; c >= 0; c--) {
			band_cells(k, c, &x, &z);
			if (z < G)
				len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d", len ? "; " : "", x, SY, z);
		}
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	msg = malloc((size_t)len + 32);
	sprintf(msg, "blueprint.stair@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo brace stair\n\twait 1\n");
	for (i = 0; i < 2; i++)
		bs_add(s, i, 1, 1, 6, BL_GUN_RIFLE, 900u + (uint32_t)i * 11u, (float)(SX0 - base_k()) - 4.5f + (float)i,
		       (float)SY + 4.5f, 1, 0);
	lines0 = s->lines;
	for (i = 0; i < 60 * 120; i++) {
		s->p[0].blocks = s->p[1].blocks = 50;
		bs_step(s);
	}
	after = worst_cut(s, SY);
	for (k = 0; k <= base_k(); k++) {
		band_cells(k, 0, &x, &z);
		blocked += z < G && (bc_map_solid(s->truth, x, SY, z - 1) || bc_map_solid(s->truth, x, SY, z - 2));
	}
	printf("  the worst single cut dropped %d; after 120 s of bracing, %d; %d block lines; refused for sight %d; "
	       "steps with a block over them %d\n", before, after, s->lines - lines0, s->vis_refused, blocked);
	CHECK(after <= before / 3);
	CHECK(s->lines - lines0 >= 2);
	CHECK(s->vis_refused == 0);
	CHECK(s->into_self == 0);
	CHECK(blocked == 0);
	bs_free(s);
}

/* TWO STAIRS SIDE BY SIDE, linked one to the other (the owner: "tie a
 * stair to the ground, to a pillar, or to another stair"): the first, one
 * row wide, braced, is held by a block line across to the second, three
 * voxels off -- far fewer blocks than a column down to the ground -- and
 * no link block is in the room either is climbed through: each is still
 * walked up onto the platform (building and digging off: by the steps alone). */
enum { SY2 = SY + 4 };

static void stair_text(char *text, int y)
{
	int k, c, x, z, len = 0;

	for (k = base_k(); k >= 0; k--)
		for (c = 1; c >= 0; c--) {
			band_cells(k, c, &x, &z);
			if (z < G)
				len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d", len ? "; " : "", x, y, z);
		}
}

static void test_brace_pair(void)
{
	bs_sim *s = tower_field();
	int i, k, x, z, c, before, after, joined = 0, blocked = 0, up[2] = { 0, 0 };
	char *text = calloc(1, 1 << 16), *msg = malloc((1 << 16) + 32);

	printf("brace: two stairs side by side, one linked to the other -- both still climbed\n");
	lay_band(s, SY);
	lay_band(s, SY2);
	before = worst_cut(s, SY);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	stair_text(text, SY);
	sprintf(msg, "blueprint.stair@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	stair_text(text, SY2);
	sprintf(msg, "blueprint.stair2@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo brace stair\n\twait 1\n");
	for (i = 0; i < 2; i++)
		bs_add(s, i, 1, 1, 6, BL_GUN_RIFLE, 900u + (uint32_t)i * 11u, (float)(SX0 - base_k()) - 4.5f + (float)i,
		       (float)SY + 2.5f, 1, 0);
	for (i = 0; i < 60 * 120; i++) {
		s->p[0].blocks = s->p[1].blocks = 50;
		bs_step(s);
	}
	after = worst_cut(s, SY);
	for (k = 0; k <= base_k(); k++) {
		band_cells(k, 0, &x, &z);
		joined += z < G - 1 && bc_map_solid(s->truth, x, SY + 2, z);
		for (c = 1; c <= 3; c++)
			if (z - c > PZ && (bc_map_solid(s->truth, x, SY, z - c) || bc_map_solid(s->truth, x, SY2, z - c))) { blocked++; break; }
	}
	/* up each onto the platform, by the steps alone */
	bs_set(s, BL_NO_PLAYER, "edit=none");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo go_to @top 1\n\twait 1\n");
	for (i = 0; i < 2; i++) {
		char t[96];

		snprintf(t, sizeof t, "place.top=%d.5 %d.5 %.2f", SX0 + 3, i ? SY2 : SY, (double)PZ - 2.25);   /* on the platform */
		bs_set(s, i, t);
		s->p[i].body.pos.x = (float)(SX0 - base_k()) - 3.5f;
		s->p[i].body.pos.y = (float)(i ? SY2 : SY) + 0.5f;
		s->p[i].body.pos.z = (float)G - 2.25f;
	}
	for (i = 0; i < 60 * 90 && !(up[0] && up[1]); i++) {
		bs_step(s);
		for (k = 0; k < 2; k++)
			up[k] |= bc_body_feet(&s->p[k].body) < (float)PZ + 0.5f;
	}
	printf("  the worst cut of the first dropped %d; braced, %d; joined to the second at %d steps; steps with a block over them %d; "
	       "up each onto the platform: the first %s, the second %s\n", before, after, joined, blocked, up[0] ? "yes" : "NO", up[1] ? "yes" : "NO");
	CHECK(joined > 0 && after <= before / 3);
	CHECK(blocked == 0);
	CHECK(up[0] && up[1]);
	bs_free(s);
}

/* ... and a stair braced while it goes up -- its lowest steps built, the
 * ones on top of them overhanging, so a cut drops a few: the link that
 * holds them is not put on a step under them (live, live3/map2.vxl: "a cut
 * at 356 255 53 drops 2: a link of 1 up to 357 255 52", on the step
 * below -- the stair could not be climbed any more). */
static void test_brace_unfinished(void)
{
	bs_sim *s = tower_field();
	int i, k, x, z, c, len = 0, lines0, blocked = 0, built = 6;
	char *text = calloc(1, 1 << 16), *msg;

	printf("brace: a stair going up, braced -- no link on a step\n");
	for (k = base_k(); k > base_k() - built; k--)
		for (c = 0; c < 2; c++) {
			band_cells(k, c, &x, &z);
			if (z < G)
				bs_box(s, x, SY, z, x, SY, z, 1);
		}
	for (k = base_k(); k >= 0; k--)
		for (c = 1; c >= 0; c--) {
			band_cells(k, c, &x, &z);
			if (z < G)
				len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d", len ? "; " : "", x, SY, z);
		}
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	msg = malloc((size_t)len + 32);
	sprintf(msg, "blueprint.stair@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo brace stair\n\twait 1\n");
	for (i = 0; i < 2; i++)
		bs_add(s, i, 1, 1, 6, BL_GUN_RIFLE, 900u + (uint32_t)i * 11u, (float)(SX0 - base_k()) - 4.5f + (float)i,
		       (float)SY + 4.5f, 1, 0);
	lines0 = s->lines;
	for (i = 0; i < 60 * 60; i++) {
		s->p[0].blocks = s->p[1].blocks = 50;
		bs_step(s);
	}
	for (k = base_k(); k > base_k() - built; k--) {
		band_cells(k, 0, &x, &z);
		blocked += z < G && (bc_map_solid(s->truth, x, SY, z - 1) || bc_map_solid(s->truth, x, SY, z - 2));
	}
	printf("  %d block lines; of the %d steps built, %d with a block over them\n", s->lines - lines0, built, blocked);
	CHECK(blocked == 0);
	bs_free(s);
}

/* COVER IS NOT PUT ON A STAIR (build_cover): shot at on their own stair, one
 * row wide, from up it or down it, a wall two high on the step beside him
 * would shut the stair to everybody. On the ground beside it, he walls up
 * as ever. */
static void test_cover_on_stair(void)
{
	static const char *const from_name[3] = { "from up the stair", "from down the stair", "on the ground beside it" };
	int pass, k, c, x, z;

	printf("build_cover: not on the steps of its own team's stair\n");
	for (pass = 0; pass < 3; pass++) {
		bs_sim *s = tower_field();
		int at = base_k() - 8, len = 0, blocked = 0, i, blocks;
		char *text = calloc(1, 1 << 16), *msg;
		bl_vec3 him;

		lay_band(s, SY);
		for (k = base_k(); k >= 0; k--)
			for (c = 1; c >= 0; c--) {
				band_cells(k, c, &x, &z);
				if (z < G)
					len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d", len ? "; " : "", x, SY, z);
			}
		bs_start(s);
		bs_set(s, BL_NO_PLAYER, "edit=all");
		bs_set(s, BL_NO_PLAYER, "leaders.per=0");
		msg = malloc((size_t)len + 32);
		sprintf(msg, "blueprint.stair@1=%s", text);
		bs_set(s, BL_NO_PLAYER, msg);
		free(msg); free(text);
		bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_cover\n\twait 1\n");
		band_cells(at, 0, &x, &z);
		bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 900u, (float)x + 0.5f, (float)SY + 0.5f, 1, 0);
		if (pass == 2) {
			s->p[0].body.pos.x = (float)(SX0 - base_k()) - 9.5f;
			s->p[0].body.pos.z = (float)G - 2.25f;
		} else
			s->p[0].body.pos.z = (float)z - 2.25f;
		bs_run(s, 0.5);
		him.x = s->p[0].body.pos.x; him.y = s->p[0].body.pos.y; him.z = s->p[0].body.pos.z;
		him.x += pass == 1 ? -25.0f : 25.0f;
		blocks = s->p[0].blocks;
		for (i = 0; i < 60 * 8; i++) {
			if (i % 60 == 0) bs_hurt(s, 0, 2, 1, him, 0);
			bs_step(s);
		}
		for (k = base_k(); k >= 0; k--) {
			band_cells(k, 0, &x, &z);
			for (c = 1; c <= 3; c++)
				if (z < G && bc_map_solid(s->truth, x, SY, z - c) && z - c > 1) { blocked++; break; }
		}
		printf("  shot at %s: %d blocks put, %d steps with one in the room over them\n", from_name[pass], blocks - s->p[0].blocks, blocked);
		CHECK(blocked == 0);
		CHECK(pass < 2 || blocks - s->p[0].blocks >= 2);
		bs_free(s);
	}
}

/* A prop holds the stair up only face to face: the server's collapse
 * floods through faces (cull.c), so a pillar beside a step at the same x
 * joins it, one a column over -- touching it by an edge only -- does not
 * (the owner: "pillars must join face to face the stair to consolidate
 * it, otherwise it does not consolidate it"). */
static void test_prop_face(void)
{
	int k, P = base_k() / 2, x0 = SX0 - P, top = step_z(P), held[2], fx = 0, fz = 0;

	printf("a prop holds a stair face to face, not by an edge\n");
	for (k = 0; k < 2; k++) {
		bs_sim *s = tower_field();
		int x = x0 + k, j, n, worst = 0;    /* k 1: a column over, toward the top -- an edge, no face */

		lay_band(s, SY);
		bs_box(s, x, SY - 1, top + k, x, SY - 1, G - 1, 1);   /* its top level with the step (k 1: the step beside is one up) */
		for (j = 0; j <= base_k(); j++) {
			int bx, bz;

			band_cells(j, 0, &bx, &bz);
			if (bz < G && bx < x0 && (n = bc_cull_would_drop(s->truth, s->cull, bx, SY, bz, -1, -1, -1)) > worst) {
				worst = n; fx = bx; fz = bz;
			}
		}
		held[k] = worst;
		bs_free(s);
	}
	(void)fx; (void)fz;
	printf("  the worst cut below the prop drops %d with the prop face to face, %d with it a column over\n", held[0], held[1]);
	CHECK(held[0] == 0);                       /* everything above the cut leans on the prop */
	CHECK(held[1] > 0);                        /* an edge holds nothing */
}

/* BABEL'S PLATFORM MEN (babel.bt, babel_platform): with our stair up, a
 * few -- three of the five here -- go up and hold the platform by the
 * intel's home; the intel home, they take it; put back there after its
 * carrier fell, they take it again at once; a man of theirs coming up
 * onto the platform is shot at. The shipped trees, loaded as botd loads
 * them. */
static void test_platform_men(void)
{
	bs_sim *s = tower_field();
	int i, k, most = 0, up = 0, first = -1, again = -1, reset_at = -1, shots_before, hit_at = -1;

	printf("babel's platform men: a few hold it, take the intel home again, shoot who comes up\n");
	lay_band(s, SY);
	s->ctf = 1; s->one_intel = 1;
	s->intel_zone[0][0] = 218; s->intel_zone[0][1] = 243; s->intel_zone[0][2] = 218; s->intel_zone[0][3] = 243;
	bs_intel_home(s, 0);
	s->intel[1].x = 1e6f; s->intel[1].y = 1e6f; s->intel_holder[1] = -1;
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "tree=babel");
	bs_set(s, BL_NO_PLAYER, "fact.stair_done@1=1");
	bs_set(s, BL_NO_PLAYER, "place.intel_home=218.50 243.50 -1.25");
	for (k = 0; k < 5; k++) {
		bs_add(s, k, 1, 1, 7, BL_GUN_RIFLE, 610u + (uint32_t)k * 13u, 170.5f + (float)k * 2.0f, 244.5f, 1, 0);
		bs_set(s, k, "tree=babel_platform");
	}
	for (i = 0; i < 60 * 90; i++) {
		char t[64];

		if (s->intel_holder[0] >= 0) {
			snprintf(t, sizeof t, "place.intel=pid %d", s->intel_holder[0]);
			if (first < 0) first = i;
			if (reset_at >= 0 && again < 0) again = i - reset_at;
		} else {
			snprintf(t, sizeof t, "place.intel=%.2f %.2f %.2f", s->intel[0].x, s->intel[0].y, s->intel[0].z - 2.25);
		}
		if (i % 30 == 0) bs_set(s, BL_NO_PLAYER, t);
		/* the first carrier falls (shot): the intel is put back home */
		if (first >= 0 && reset_at < 0 && i > first + 60) {
			bl_vec3 from;

			from.x = 230.5f; from.y = 243.5f; from.z = -1.0f;
			bs_hurt(s, s->intel_holder[0], 200, BL_NO_PLAYER, from, 0);
			s->intel_holder[0] = -1;
			bs_intel_home(s, 0);
			reset_at = i;
		}
		bs_step(s);
		if (i % 60 == 0 && i > 60 * 40) {
			int n = 0, h = 0;
			const bc_bot *b;

			for (k = 0; k < 5; k++) {
				b = bc_engine_bot(s->e, k);
				n += s->p[k].alive && bc_body_feet(&s->p[k].body) < (float)PZ + 0.5f;
				h += b && !strcmp(b->slot.name, "platform") && s->e->now - b->slot.at <= 2.0;
			}
			if (h > most) most = h;
			if (n > up) up = n;
		}
	}
	/* a man of theirs comes up at the platform's far edge */
	bs_add(s, 100, 0, 2, 5, BL_GUN_RIFLE, 1, 229.5f, 248.5f, -1, 0);
	bc_body_place(&s->p[100].body, s->truth, 229.5f, 248.5f, PZ, 0);
	shots_before = 0;
	for (k = 0; k < 5; k++) shots_before += s->p[k].shots;
	for (i = 0; i < 60 * 8 && hit_at < 0; i++) {
		int shots = 0;

		s->p[100].hp = 100;
		bs_step(s);
		for (k = 0; k < 5; k++) shots += s->p[k].shots;
		if (shots > shots_before) hit_at = i;
	}
	printf("  5 of the role: at most %d hold the platform, %d up there at most; the intel taken after %.1f s; put back, taken again after %.1f s;\n"
	       "  a man of theirs on the platform's edge: shot at after %.1f s\n",
	       most, up, first / 60.0, again / 60.0, hit_at / 60.0);
	CHECK(most >= 2 && most <= 3);
	CHECK(first > 0);
	CHECK(again > 0 && again < 60 * 10);
	CHECK(hit_at >= 0);
	bs_free(s);
}

/* A BLUEPRINT, built by several: the second row of a stair (the band, from
 * the ground up), said as a blueprint; N builders on `build_part`. No two
 * ever hold the same part; more finish sooner than one. */
static void blueprint_pass(int builders, double *secs, int *made, int *total, int *twice, int *refused)
{
	bs_sim *s = tower_field();
	int i, k, c, x, z, pid, len = 0;
	char *text = calloc(1, 1 << 16), *msg;

	lay_band(s, SY);
	*total = 0;
	for (k = base_k(); k >= 0; k--)
		for (c = 1; c >= 0; c--) {
			band_cells(k, c, &x, &z);
			if (z >= G) continue;
			len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d", *total ? "; " : "", x, SY + 1, z);
			(*total)++;
		}
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	msg = malloc((size_t)len + 32);
	sprintf(msg, "blueprint.row2@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_part row2\n\twait 1\n");
	for (pid = 0; pid < builders; pid++)
		bs_add(s, pid, 1, 1, 6, BL_GUN_RIFLE, 500u + (uint32_t)pid * 13u, (float)(SX0 - base_k()) - 4.5f + (float)pid,
		       (float)SY + 4.5f, 1, 0);
	*twice = 0;
	for (i = 0; i < 60 * 300 && band_solid(s, SY + 1) < *total; i++) {
		for (pid = 0; pid < builders; pid++)
			s->p[pid].blocks = 50;          /* refilled, as babel's infinite blocks do */
		bs_step(s);
		for (pid = 0; pid < builders; pid++) {
			const bc_bot *a = bc_engine_bot(s->e, pid);

			if (!a || !a->slot.name[0] || s->e->now - a->slot.at > 2.0) continue;
			for (k = pid + 1; k < builders; k++) {
				const bc_bot *o = bc_engine_bot(s->e, k);

				if (o && !strcmp(o->slot.name, a->slot.name) && s->e->now - o->slot.at <= 2.0)
					(*twice)++;
			}
		}
	}
	*made = band_solid(s, SY + 1);
	*secs = i / 60.0;
	*refused = s->vis_refused;
	bs_free(s);
}

static void test_blueprint(void)
{
	double one, six;
	int made1, made6, total, twice1, twice6, ref1, ref6;

	printf("a blueprint built by the team, a part each\n");
	blueprint_pass(1, &one, &made1, &total, &twice1, &ref1);
	blueprint_pass(6, &six, &made6, &total, &twice6, &ref6);
	printf("  %d blocks: one builder %d in %.0f s; six %d in %.0f s; a part held by two at once: %d; refused for sight: %d\n",
	       total, made1, one, made6, six, twice6, ref1 + ref6);
	CHECK(made1 == total && made6 == total);
	CHECK(twice6 == 0);
	CHECK(six < one);
	CHECK(ref1 + ref6 == 0);
}

/* A CORRIDOR STAIR (lib_stairs' corridor): the band, and with each step a
 * wall on the row either side of it, from the step's level to three over
 * it, each step's walls after it and before the next, its steps said
 * floors -- the blueprint as babel_plus says it. Three builders on
 * `build_part`: its walls put from the corridor, not stood on. Before the
 * floors were said (skill_build.c, stood_on) the builders climbed onto
 * each wall's foot as the stair's edge and pillared up the walls: on them
 * 45% of the time (1635 of 3600 looks), 339 voxels of 377 in ten minutes;
 * with them, 96 of 3600, and 116 of 377 voxels: two builders were held
 * for good on their way to a stand that was no floor any more (a step
 * laid on the riser they were going to), crouched under the stair; going
 * to another stand then (skill_build.c, edit_voxel), the whole of it
 * (2026-12-09: 377 in 140 s, 0 of 846 looks). With no block put into its
 * own builder, two idle builders a quarter of a voxel into the next step
 * (reached as their floor beside it) kept it from each other for good:
 * 296 of 377; stepped all the way off it (step_off_parts), 377 in 167 s. */
static int corridor_cell(int i, int *x, int *y, int *z, int *floor)
{
	int k, c, side, h, n = 0;

	*floor = 0;
	for (k = base_k(); k >= 0; k--) {
		for (c = 1; c >= 0; c--)
			if (step_z(k) + c < G && n++ == i) { *x = SX0 - k; *y = SY; *z = step_z(k) + c; *floor = !c; return 1; }
		for (side = -1; side <= 1; side += 2)
			for (h = 0; h <= 3; h++)
				if (step_z(k) - h >= 0 && n++ == i) { *x = SX0 - k; *y = SY + side; *z = step_z(k) - h; return 1; }
	}
	return 0;
}

static int is_corridor_cell(int x, int y, int z)
{
	int n, cx, cy, cz, fl;

	for (n = 0; corridor_cell(n, &cx, &cy, &cz, &fl); n++)
		if (cx == x && cy == y && cz == z)
			return 1;
	return 0;
}

static int corridor_made(const bs_sim *s, int *n)
{
	int x, y, z, fl, made = 0;

	for (*n = 0; corridor_cell(*n, &x, &y, &z, &fl); (*n)++) made += bc_map_solid(s->truth, x, y, z);
	return made;
}

static void test_corridor(void)
{
	bs_sim *s = tower_field();
	int i, pid, x, y, z, fl, n, made = 0, on_wall = 0, looks = 0, len = 0;
	char *text = calloc(1, 1 << 16), *msg;

	printf("a corridor stair: built whole, its walls put from the corridor, not stood on\n");
	for (n = 0; corridor_cell(n, &x, &y, &z, &fl); n++)
		len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d%s", n ? "; " : "", x, y, z, fl ? " floor" : "");
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	msg = malloc((size_t)len + 32);
	sprintf(msg, "blueprint.stair@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_part stair\n\twait 1\n");
	for (pid = 0; pid < 3; pid++)
		bs_add(s, pid, 1, 1, 6, BL_GUN_RIFLE, 300u + (uint32_t)pid * 17u, (float)(SX0 - base_k()) - 4.5f,
		       (float)SY - 1.5f + (float)pid * 1.5f, 1, 0);
	for (i = 0; i < 60 * 600; i++) {
		for (pid = 0; pid < 3; pid++) s->p[pid].blocks = 50;
		bs_step(s);
		if (i % 30 != 0) continue;
		/* each half second: who stands beside the corridor, over the
		 * ground (on a wall's column) */
		for (pid = 0; pid < 3; pid++) {
			const bs_player *p = &s->p[pid];
			int px = (int)floorf(p->body.pos.x);

			looks++;
			on_wall += p->alive && !p->body.airborne && (int)floorf(p->body.pos.y) != SY && px <= SX0 && px >= SX0 - base_k() &&
			           bc_body_feet(&p->body) + 3.0f < (float)G;
		}
		if ((made = corridor_made(s, &n)) == n) break;
	}
	made = corridor_made(s, &n);
	printf("  %d of %d voxels in %.0f s; a builder standing on a wall %d of %d looks; refused for sight %d; "
	       "a block into its own builder %d\n", made, n, i / 60.0, on_wall, looks, s->vis_refused, s->into_self);
	CHECK(made == n);
	CHECK(i < 60 * 300);
	CHECK(on_wall * 20 <= looks);
	CHECK(s->vis_refused == 0);
	CHECK(s->into_self == 0);
	bs_free(s);
}

/* THE CORRIDOR LAID BUT FOR ITS TOP (as build_test's corridor stood at
 * 111 s, with "a jump taken is finished": 0b5cf8f), and a builder under
 * its middle, on the ground beside it: the parts left are reached by the
 * corridor that is there, its foot 17 columns behind him -- not by a
 * pillar of his own beside it, put up a block at a time to the top (the
 * search's price for a voxel climbed is a pillar's, and from under the
 * stair the way round by its foot looked dearer than the straight way up:
 * 29.8 s of pillar and bridge, 17 blocks, against 10.9 s by the stair;
 * the corridor's builder stood on his pillar 33 looks of 36 "on a wall") */
static void test_corridor_top(void)
{
	bs_sim *s = tower_field();
	int i, x, y, z, fl, n, k, pid, len = 0, beside = 0, room = 0, on_wall = 0, looks = 0, made0, made;
	char *text = calloc(1, 1 << 16), *msg;

	printf("a corridor laid but its top, a builder under it: up by the corridor, no pillar of his own\n");
	for (n = 0; corridor_cell(n, &x, &y, &z, &fl); n++) {
		len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d%s", n ? "; " : "", x, y, z, fl ? " floor" : "");
		if (x <= SX0 - 7 || (x == SX0 - 6 && y == SY && z == step_z(6) + 1))
			bs_box(s, x, y, z, x, y, z, 1);
	}
	made0 = corridor_made(s, &n);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	msg = malloc((size_t)len + 32);
	sprintf(msg, "blueprint.stair@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_part stair\n\twait 1\n");
	/* two on its top, at the parts left; the third under its middle */
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 300u, (float)(SX0 - 7) + 0.9f, (float)SY + 0.45f, 1, 0);
	bs_add(s, 1, 1, 1, 6, BL_GUN_RIFLE, 317u, (float)(SX0 - 6) + 0.6f, (float)SY + 0.5f, 1, 0);
	bs_add(s, 2, 1, 1, 6, BL_GUN_RIFLE, 334u, 185.5f, (float)SY + 2.5f, 1, 0);
	for (i = 0; i < 60 * 60; i++) {
		for (pid = 0; pid < 3; pid++) s->p[pid].blocks = 50;
		bs_step(s);
		if (i % 30 != 0) continue;
		for (pid = 0; pid < 3; pid++) {
			const bs_player *p = &s->p[pid];
			int px = (int)floorf(p->body.pos.x);

			looks++;
			on_wall += p->alive && !p->body.airborne && (int)floorf(p->body.pos.y) != SY && px <= SX0 && px >= SX0 - base_k() &&
			           bc_body_feet(&p->body) + 3.0f < (float)G;
		}
	}
	/* a block beside the corridor (off its row), over the ground (the
	 * platform from SX0 + 1 on): none */
	for (x = SX0 - base_k() - 2; x <= SX0; x++)
		for (y = SY - 4; y <= SY + 4; y++)
			for (z = 0; z < G; z++)
				if (y != SY && bc_map_solid(s->truth, x, y, z) && !is_corridor_cell(x, y, z))
					beside++;
	/* nor in its own row over a floor, in the room a body climbs it
	 * through: a block there stops the stair for everybody (one put by a
	 * route to the platform's edge from the corridor's top, its BUILD
	 * step and PILLAR into the room over the floor at SX0 - 2) */
	for (k = 0; k <= base_k(); k++)
		for (z = step_z(k) - 3; z < step_z(k); z++)
			room += z >= 0 && bc_map_solid(s->truth, SX0 - k, SY, z) && !is_corridor_cell(SX0 - k, SY, z);
	made = corridor_made(s, &n);
	printf("  %d voxels laid of %d left in 60 s; blocks beside the corridor %d, in the room over its floors %d; "
	       "a builder standing on a wall %d of %d looks\n", made - made0, n - made0, beside, room, on_wall, looks);
	CHECK(beside == 0);
	CHECK(room == 0);
	CHECK(on_wall == 0);
	CHECK(made == n);
	bs_free(s);
}

/* THE ROOM OVER A STRUCTURE IS NO ROUTE'S TO BUILD IN: the corridor laid
 * but for its last two steps, and a man on its top sent to the platform
 * (`go_to`, edit=all: his route may build its way). The way up from
 * there is a step and a pillar in the room over the corridor's floor --
 * which would shut it for everybody who climbs it after him; whatever way
 * he takes, nothing is built in that room (nav.h, BC_NAV_PARTS_ROOM). */
static void test_corridor_room(void)
{
	bs_sim *s = tower_field();
	int i, x, y, z, fl, n, k, len = 0, room = 0;
	char *text = calloc(1, 1 << 16), *msg;

	printf("the corridor's room: a man on its top sent to the platform builds nothing over its floor\n");
	for (n = 0; corridor_cell(n, &x, &y, &z, &fl); n++) {
		len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d%s", n ? "; " : "", x, y, z, fl ? " floor" : "");
		if (x <= SX0 - 2)
			bs_box(s, x, y, z, x, y, z, 1);
	}
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	msg = malloc((size_t)len + 32);
	sprintf(msg, "blueprint.stair@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo go_to @deck 1\n\twait 1\n");
	say_place(s, "deck", 210.5f, (float)SY + 0.5f, (float)PZ - 2.25f);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 411u, (float)(SX0 - 2) + 0.5f, (float)SY + 0.5f, 1, 0);
	for (i = 0; i < 60 * 40; i++) {
		s->p[0].blocks = 50;
		bs_step(s);
	}
	for (k = 0; k <= base_k(); k++)
		for (z = step_z(k) - 3; z < step_z(k); z++)
			room += z >= 0 && bc_map_solid(s->truth, SX0 - k, SY, z) && !is_corridor_cell(SX0 - k, SY, z);
	printf("  blocks in the room over its floors %d; at %.1f %.1f feet %.1f\n", room, s->p[0].body.pos.x, s->p[0].body.pos.y,
	       bc_body_feet(&s->p[0].body));
	CHECK(room == 0);
	bs_free(s);
}

/* THE CLIMB'S EDGE, NOT CLAIMED FROM AFAR: the corridor laid but its top
 * ten steps and the walls of its lower half; one builder on its top step,
 * four on the ground at its foot putting the walls. A builder's slot
 * names a part on the way to it and claims it only within reach
 * (part_near); a part named afar must not carry the claim of the one laid
 * a moment before. (babel, corridor, 2026-12-17: the climb's next step
 * held from farther than 5 voxels 1934 of 2918 s it was held, by men on
 * the ground below outside its walls, who had just put a wall: the man
 * on the top step stood with nothing to take, and they went up by
 * pillars and bridges of their own) */
static void test_corridor_edge_far(void)
{
	bs_sim *s = tower_field();
	int i, x, y, z, fl, n, k, pid, len = 0, far = 0, looks = 0, top0 = -1, top = -1;
	char *text = calloc(1, 1 << 16), *msg;

	printf("the corridor's climb from its top step, its lower walls put from the ground: the next step claimed from afar by nobody\n");
	for (n = 0; corridor_cell(n, &x, &y, &z, &fl); n++) {
		len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d%s", n ? "; " : "", x, y, z, fl ? " floor" : "");
		if (x <= SX0 - 10 && (y == SY || x > SX0 - 20))
			bs_box(s, x, y, z, x, y, z, 1);
	}
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	msg = malloc((size_t)len + 32);
	sprintf(msg, "blueprint.stair@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_part stair\n\twait 1\n");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 300u, (float)(SX0 - 10) + 0.5f, (float)SY + 0.5f, 1, 0);
	for (pid = 1; pid < 5; pid++)
		bs_add(s, pid, 1, 1, 6, BL_GUN_RIFLE, 300u + (uint32_t)pid * 17u, (float)(SX0 - 24 - pid * 3) + 0.5f,
		       (float)SY + (pid & 1 ? 2.5f : -1.5f), 1, 0);
	for (i = 0; i < 60 * 60; i++) {
		int edge = -1;

		for (pid = 0; pid < 5; pid++) s->p[pid].blocks = 50;
		bs_step(s);
		if (i % 30 != 0) continue;
		for (top = k = base_k(); k >= 0 && bc_map_solid(s->truth, SX0 - k, SY, step_z(k)); k--) top = k;
		if (top0 < 0) top0 = top;
		for (n = 0; corridor_cell(n, &x, &y, &z, &fl) && edge < 0; n++)
			if (y == SY && !bc_map_solid(s->truth, x, y, z))
				edge = n;
		if (edge < 0) continue;
		corridor_cell(edge, &x, &y, &z, &fl);
		for (pid = 0; pid < 5; pid++) {
			const bc_bot *b = bc_engine_bot(s->e, pid);
			const bs_player *p = &s->p[pid];
			char want[BC_CLAIM_NAME];
			float dx = (float)x + 0.5f - p->body.pos.x, dy = (float)y + 0.5f - p->body.pos.y, dz = (float)z + 0.5f - p->body.pos.z;

			snprintf(want, sizeof want, "stair@1#%d", edge);
			looks++;
			far += b && !strcmp(b->slot.name, want) && s->e->now - b->slot.at <= 2.0 && dx * dx + dy * dy + dz * dz > 5.0f * 5.0f;
		}
	}
	printf("  the top step from %d to %d in 60 s; the next step claimed from farther than 5: %d of %d looks\n", top0, top, far, looks);
	CHECK(far == 0);
	CHECK(top == 0);
	bs_free(s);
}

/* the cell of the corridor's climb still to come (corridor_cell's index):
 * its first step cell not solid, bottom up, a riser before its floor; -1
 * with the steps all there */
static int corridor_edge(const bs_sim *s)
{
	int n, x, y, z, fl;

	for (n = 0; corridor_cell(n, &x, &y, &z, &fl); n++)
		if (y == SY && !bc_map_solid(s->truth, x, y, z))
			return n;
	return -1;
}

/* THE CLIMB GOES BY WHAT IS STOOD ON: the corridor from nothing, two
 * builders. Its list puts a step's walls before the next step; the climb's
 * next riser or floor is still its edge, made as the route climbs onto it,
 * and the walls are put from the floors behind. Each step's walls before
 * the next riser in the list made that riser wait for them and then be laid
 * from a stand that saw its face: held off the climb 28 of 114 looks, the
 * steps on the platform at 134 s; by the climb, 0 of 89, at 101 s. */
static void test_corridor_climb(void)
{
	bs_sim *s = tower_field();
	int i, x, y, z, fl, n, pid, len = 0, made = 0, held = 0, off = 0;
	double steps_at = -1.0, all_at = -1.0;
	char *text = calloc(1, 1 << 16), *msg;

	printf("the corridor from nothing, two builders: its steps laid by the climb, its walls from behind\n");
	for (n = 0; corridor_cell(n, &x, &y, &z, &fl); n++)
		len += snprintf(text + len, (1 << 16) - (size_t)len, "%s%d %d %d%s", n ? "; " : "", x, y, z, fl ? " floor" : "");
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	msg = malloc((size_t)len + 32);
	sprintf(msg, "blueprint.stair@1=%s", text);
	bs_set(s, BL_NO_PLAYER, msg);
	free(msg); free(text);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_part stair\n\twait 1\n");
	for (pid = 0; pid < 2; pid++)
		bs_add(s, pid, 1, 1, 6, BL_GUN_RIFLE, 500u + (uint32_t)pid * 13u, (float)(SX0 - base_k()) - 4.5f,
		       (float)SY - 1.5f + (float)pid * 1.5f, 1, 0);
	for (i = 0; i < 60 * 300; i++) {
		int edge;

		for (pid = 0; pid < 2; pid++) s->p[pid].blocks = 50;
		bs_step(s);
		if (i % 30 != 0) continue;
		if ((made = corridor_made(s, &n)) == n) { all_at = s->time; break; }
		if ((edge = corridor_edge(s)) < 0) {
			if (steps_at < 0) steps_at = s->time;
			continue;
		}
		for (pid = 0; pid < 2; pid++) {
			const bc_bot *b = bc_engine_bot(s->e, pid);
			char want[BC_CLAIM_NAME];

			snprintf(want, sizeof want, "stair@1#%d", edge);
			if (b && !strcmp(b->slot.name, want)) {
				held++;
				off += b->bld.started != 2;
			}
		}
	}
	if (steps_at < 0) steps_at = all_at;
	printf("  steps all there at %.0f s, every voxel at %.0f s (%d of %d); the climb's next cell held %d looks, %d of them not by the climb\n",
	       steps_at, all_at, made, n, held, off);
	CHECK(all_at > 0);
	CHECK(held > 0);
	CHECK(off == 0);
	bs_free(s);
}

/* Ours cut in the middle by the other team: what stood above fell. The
 * script names the next missing step from the ground, as babel_plus does,
 * and the builders lay it again. */
static void test_repair(void)
{
	bs_sim *s = tower_field();
	int i, k, pid, whole, cut, x, z, repaired = -1;

	printf("a stair cut in the middle, built again\n");
	lay_band(s, SY);
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo build_at @stair\n\twait 1\n");
	for (pid = 0; pid < 3; pid++)
		bs_add(s, pid, 1, 1, 6, BL_GUN_RIFLE, 700u + (uint32_t)pid * 7u, 170.5f + (float)pid * 2.0f, 244.5f, 1, 0);
	whole = band_solid(s, SY);
	band_cells(base_k() / 2, 1, &x, &z);
	bs_block(s, 100, x, SY, z, BL_B_DESTROY);
	cut = band_solid(s, SY);
	for (i = 0; i < 60 * 180 && repaired < 0; i++) {
		if (i % 30 == 0) {
			k = next_step(s);
			if (k < 0) { repaired = i; break; }
			say_place(s, "stair", (float)(SX0 - k) + 0.5f, (float)SY + 0.5f, (float)step_z(k) - 2.25f);
		}
		bs_step(s);
	}
	printf("  %d blocks, %d left after the cut; every step there again after %.0f s; refused for sight: %d "
	       "(and %d where a team-mate's edit came between)\n", whole, cut, repaired / 60.0, s->vis_refused, s->vis_raced);
	CHECK(cut < whole / 2 + 2);                /* the cull took what was above the cut */
	CHECK(repaired > 0);
	CHECK(s->vis_refused == 0);
	CHECK(s->into_self == 0);
	bs_free(s);
}

/* NOTHING TO BUILD IS NO THING DONE (live, babel, 2026-12-01: with their
 * stair whole, `select / build_part stair / ... / guard @stair_top` answered
 * SUCCESS at once and the pick over it did nothing that tick, every tick:
 * bots standing idle for minutes). A blueprint already whole: build_part
 * answers FAILURE, and the tree goes on to its next choice at once. */
static void test_whole_is_nothing(void)
{
	bs_sim *s = bs_new(G, 4);
	char d[300];
	int k, held = 0;

	printf("a blueprint already whole: build_part is no choice, the next is taken\n");
	bs_box(s, 240, 250, G - 2, 241, 250, G - 1, 1);       /* its two voxels, there already */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "blueprint.w=240 250 39; 241 250 39");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, 236.5f, 256.5f, 1, 0);
	bs_set(s, 0, "tree=tree t:\nselect\n\tdo build_part w\n\tdo hold self 9\n");
	for (k = 0; k < 60 * 2; k++) {
		bs_step(s);
		bc_engine_describe(s->e, 0, d, sizeof d);
		held += strstr(d, "| hold |") != NULL;
	}
	printf("  ticks holding, the next choice: %d of %d\n", held, k);
	CHECK(held >= k * 9 / 10);                 /* (from its first think on) */
	bs_free(s);
}

/* A SETTING LONGER THAN A RECORD (the sim, as lib_botlink): a blueprint of
 * 150 voxels -- 2 KB of text, past BL_RECORD_MAX -- reaches the engine
 * whole (it was dropped without a word: no babel stair the size of a real
 * one ever reached the engine in a sim test). */
static void test_long_setting(void)
{
	bs_sim *s = bs_new(G, 2);
	char *t = malloc(8192);
	const bc_blueprint *bp;
	int k, len;

	printf("a blueprint longer than one record reaches the engine whole\n");
	bs_start(s);
	len = snprintf(t, 8192, "blueprint.long=");
	for (k = 0; k < 150; k++)
		len += snprintf(t + len, (size_t)(8192 - len), "%d %d %d; ", 200 + k % 100, 250 + k / 100, G - 1 - k % 20);
	bs_set(s, BL_NO_PLAYER, t);
	bs_run(s, 0.1);
	bp = bc_blueprint_get(s->e->blueprints, "long");
	printf("  %d bytes of setting: %d voxels arrived\n", len, bp ? bp->n : 0);
	CHECK(bp != NULL && bp->n == 150);
	free(t);
	bs_free(s);
}

/* NO BLOCK INTO A MAN: the server takes one (LSd asks for a neighbour and
 * no more), and the man in it is held fast. A team-mate standing where a
 * bot's block would go -- the floor a route lays, the voxel a word puts,
 * the wall built under fire -- has none put into him; when he has gone it
 * goes in (the place is not closed for having been stood in). */
static int block_where_a_mate_stands(const char *act, int x, int z, int hurt, int *before, int *after)
{
	bs_sim *s = bs_new(G, 4);
	bl_vec3 from = { 230.5f, 240.5f, (float)G - 2.25f };
	char t[160];
	int i, into;

	s->have_tents = 1;
	s->tent[0].x = 160.5f; s->tent[0].y = 240.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 320.5f; s->tent[1].y = 240.5f; s->tent[1].z = (float)G - 2.25f;
	if (hurt) {                                     /* in a lane one wide, its end behind him: he does not dodge aside */
		bs_box(s, x - 1, 239, G - 4, 235, 239, G - 1, 1);
		bs_box(s, x - 1, 241, G - 4, 235, 241, G - 1, 1);
		bs_box(s, x - 2, 239, G - 4, x - 2, 241, G - 1, 1);
	}
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	/* (build_at's place is over the floor it lays, put_at's the voxel itself) */
	say_place(s, "spot", (float)x + 0.5f, 240.5f, strncmp(act, "put_at", 6) ? (float)z - 2.25f : (float)z + 0.5f);
	snprintf(t, sizeof t, "tree=tree t:\nselect\n\tdo %s\n\twait 1\n", act);
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, (float)x - 0.5f, 240.5f, 1, 0);
	bs_add(s, 1, 0, 1, 6, BL_GUN_RIFLE, 6, (float)x + 0.5f, 240.5f, 1, 0);
	if (hurt) bs_add(s, 2, 0, 2, 6, BL_GUN_RIFLE, 7, from.x, from.y, -1, 0);
	bs_run(s, 0.5);
	bs_set(s, BL_NO_PLAYER, t);
	for (i = 0; i < 60 * 6; i++) {
		if (hurt && i % 60 == 0) bs_hurt(s, 0, 1, 2, from, 0);
		bs_step(s);
	}
	*before = bc_map_solid(s->truth, x, 240, z);
	s->p[1].script_keys = BL_K_FORWARD;             /* he goes: twenty voxels on */
	for (i = 0; i < 60 * 40 && !bc_map_solid(s->truth, x, 240, z); i++) {
		if (i == 60 * 4) s->p[1].script_keys = 0;
		if (hurt && i % 60 == 0) bs_hurt(s, 0, 1, 2, from, 0);
		bs_step(s);
	}
	*after = bc_map_solid(s->truth, x, 240, z);
	into = s->into_man;
	printf("  %s: blocks put into the man %d; where he stands: solid after 6 s %d, %.1f s after he set off %d\n", act, into, *before, i / 60.0, *after);
	bs_free(s);
	return into;
}

static void test_no_block_into_a_man(void)
{
	int before, after;

	printf("no block into a man\n");
	CHECK(block_where_a_mate_stands("build_at @spot", 200, G - 1, 0, &before, &after) == 0);
	CHECK(!before && after);
	CHECK(block_where_a_mate_stands("put_at @spot", 200, G - 1, 0, &before, &after) == 0);
	CHECK(!before && after);
	CHECK(block_where_a_mate_stands("build_cover", 200, G - 1, 1, &before, &after) == 0);
	CHECK(!before && after);
}

/* NO DIG UNDER A TEAM-MATE: a route that digs its way through takes no
 * voxel whose fall would take a team-mate down with it -- the server
 * drops what a dig leaves hanging (cull.h), and he falls with it -- as
 * dig_weakest takes none (2026-12-09, babel: 5 men in 64 games fell from
 * their own stair when a route dug what held it). A lane walled on both
 * sides, a wall three high across it, and on the wall a ledge over the lane
 * a team-mate stands on, held up by the wall alone: the route takes none of
 * it while he is up there -- another way, or the same once he has gone. */
static void dig_under_a_mate(int mate, int *fell, double *through)
{
	bs_sim *s = bs_new(G, 4);
	int i;

	s->have_tents = 1;
	s->tent[0].x = 160.5f; s->tent[0].y = 240.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 320.5f; s->tent[1].y = 240.5f; s->tent[1].z = (float)G - 2.25f;
	bs_box(s, 185, 239, G - 3, 215, 239, G - 1, 1);         /* the lane's sides, three high */
	bs_box(s, 185, 241, G - 3, 215, 241, G - 1, 1);
	bs_box(s, 200, 240, G - 3, 200, 240, G - 1, 1);         /* the wall across it */
	bs_box(s, 200, 240, G - 4, 206, 240, G - 4, 1);         /* the ledge on it, over the lane */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	say_place(s, "far", 212.5f, 240.5f, (float)G - 2.25f);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo go_to @far\n\twait 1\n");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, 192.5f, 240.5f, 1, 0);
	if (mate)
		bs_add(s, 1, 0, 1, 6, BL_GUN_RIFLE, 6, 204.5f, 240.5f, 1, 0);       /* on the ledge (spawned onto its top) */
	*fell = 0;
	*through = -1.0;
	for (i = 0; i < 60 * 60 && *through < 0.0; i++) {
		if (mate && i == 60 * 20 && s->p[1].alive) {
			bl_vec3 at = { 0.0f, 0.0f, 0.0f };

			bs_hurt(s, 1, 200, BL_NO_PLAYER, at, 0);        /* he goes (shot elsewhere) */
		}
		bs_step(s);
		if (mate && i < 60 * 20 && (!s->p[1].alive || bc_body_feet(&s->p[1].body) > (float)G - 4.0f + 0.5f))
			*fell = 1;
		if (s->p[0].body.pos.x > 205.0f)
			*through = i / 60.0;
	}
	printf("  %s: %s; the bot through the wall after %.1f s\n", mate ? "a team-mate on the ledge for 20 s" : "nobody on it",
	       *fell ? "he fell" : mate ? "he stayed up" : "-", *through);
	bs_free(s);
}

static void test_no_dig_under_a_mate(void)
{
	int fell;
	double through;

	printf("a route digs through no wall a team-mate stands on\n");
	dig_under_a_mate(0, &fell, &through);
	CHECK(through > 0.0);                                   /* the scene: the way is dug */
	dig_under_a_mate(1, &fell, &through);
	CHECK(!fell);
	CHECK(through > 0.0);                                   /* and through all the same: another way, or once he has gone */
}

/* THE SPADE'S SWING digs what it meets when it meets no man (lib_botlink,
 * trigger): not what holds up a team-mate or the team's own structure, as no
 * dig of a bot's does (brain.h, A DIG) -- babel, 2026-12-09: a man fighting
 * at the platform's edge swung at the voxel that held it to the stair, and
 * 13 of his own fell. Still swung: at a man in reach, at a block of nobody's
 * or of the enemy's. A wall across a lane, three high, a ledge on it held up
 * by it alone; the bot before the wall, its spade out. */
static bl_vec3 swing_at(const bs_sim *s, int pid, float x, float y, float z)
{
	bl_vec3 d;
	float l;

	d.x = x - s->p[pid].body.pos.x; d.y = y - s->p[pid].body.pos.y; d.z = z - s->p[pid].body.pos.z;
	l = sqrtf(d.x * d.x + d.y * d.y + d.z * d.z);
	d.x /= l; d.y /= l; d.z /= l;
	return d;
}

static void test_swing_takes_nothing_of_its_own(void)
{
	bs_sim *s = bs_new(G, 4);
	bc_bot *b;
	bl_vec3 wall;
	int on_ledge, alone, at_man, ours, theirs;

	printf("the spade's swing takes nothing its own team stands on or built\n");
	s->have_tents = 1;
	s->tent[0].x = 160.5f; s->tent[0].y = 240.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 320.5f; s->tent[1].y = 240.5f; s->tent[1].z = (float)G - 2.25f;
	bs_box(s, 185, 239, G - 3, 215, 239, G - 1, 1);
	bs_box(s, 185, 241, G - 3, 215, 241, G - 1, 1);
	bs_box(s, 200, 240, G - 3, 200, 240, G - 1, 1);         /* the wall */
	bs_box(s, 200, 240, G - 4, 206, 240, G - 4, 1);         /* the ledge on it */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nwait 60\n");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, 198.5f, 240.5f, 1, 0);
	bs_add(s, 1, 0, 1, 6, BL_GUN_RIFLE, 6, 204.5f, 240.5f, 1, 0);       /* a team-mate on the ledge */
	bs_run(s, 1.0);
	b = (bc_bot *)(uintptr_t)bc_engine_bot(s->e, 0);
	wall = swing_at(s, 0, 200.5f, 240.5f, (float)G - 2.5f);     /* the wall's middle voxel */
	on_ledge = bc_swing_ok(b, wall);
	bs_add(s, 2, 0, 2, 6, BL_GUN_RIFLE, 7, 199.6f, 240.5f, -1, 0);      /* a man of theirs between */
	bs_run(s, 0.2);
	at_man = bc_swing_ok(b, swing_at(s, 0, 200.5f, 240.5f, (float)G - 2.5f));
	s->p[1].hp = 0; s->p[2].hp = 0;
	bs_hurt(s, 1, 200, BL_NO_PLAYER, wall, 0);
	bs_hurt(s, 2, 200, BL_NO_PLAYER, wall, 0);
	bs_run(s, 0.2);
	alone = bc_swing_ok(b, swing_at(s, 0, 200.5f, 240.5f, (float)G - 2.5f));
	bs_set(s, BL_NO_PLAYER, "blueprint.theirs@2=203 240 36; 204 240 36");
	bs_run(s, 0.2);
	theirs = bc_swing_ok(b, swing_at(s, 0, 200.5f, 240.5f, (float)G - 2.5f));
	bs_set(s, BL_NO_PLAYER, "blueprint.ours@1=203 240 36; 204 240 36");
	bs_run(s, 0.2);
	ours = bc_swing_ok(b, swing_at(s, 0, 200.5f, 240.5f, (float)G - 2.5f));
	printf("  at the wall: a team-mate on the ledge it holds %d, a man of theirs in reach %d, nobody on it %d, "
	       "the ledge theirs %d, the ledge ours %d (1: swung)\n", on_ledge, at_man, alone, theirs, ours);
	CHECK(!on_ledge);
	CHECK(at_man);
	CHECK(alone);
	CHECK(theirs);
	CHECK(!ours);
	bs_free(s);
}

/* OUT FROM UNDER ITS OWN STAIR without cutting it: a man crouched in a
 * notch two high whose ceiling is a part of his team's structure gets out
 * by a route -- crouched, a step aside -- and digs nothing of it (babel,
 * 2026-12-09: dig_out cut the step over a man's head; held by the rule of
 * digs, it was left with no way out at all, 128 s). */
static void test_out_from_under_its_stair(void)
{
	bs_sim *s = bs_new(G, 4);
	int i, out = -1;

	printf("out from under its own stair, nothing of it dug\n");
	s->have_tents = 1;
	s->tent[0].x = 160.5f; s->tent[0].y = 240.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 320.5f; s->tent[1].y = 240.5f; s->tent[1].z = (float)G - 2.25f;
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=all");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "blueprint.ours@1=199 240 37; 200 240 37; 201 240 37");
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\ndo crouch 30\n");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, 200.5f, 240.5f, 1, 0);
	bs_run(s, 1.5);
	bs_block(s, BL_NO_PLAYER, 200, 239, G - 1, BL_B_BUILD);  /* (something for the steps to stick to) */
	for (i = 199; i <= 201; i++) {
		bs_box(s, i, 239, G - 3, i, 239, G - 2, 1);
		bs_block(s, BL_NO_PLAYER, i, 240, G - 3, BL_B_BUILD);  /* the stair's steps, over his head */
	}
	say_place(s, "far", 200.5f, 248.5f, (float)G - 2.25f);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo go_to @far\n\twait 1\n");
	for (i = 0; i < 60 * 30 && out < 0; i++) {
		bs_step(s);
		if (s->p[0].body.pos.y > 245.0f) out = i;
	}
	printf("  crouched under it: out %s %.1f s; the steps over him still there: %d %d %d\n", out >= 0 ? "after" : "not in",
	       (out >= 0 ? out : i) / 60.0, bc_map_solid(s->truth, 199, 240, G - 3), bc_map_solid(s->truth, 200, 240, G - 3),
	       bc_map_solid(s->truth, 201, 240, G - 3));
	CHECK(out >= 0);
	CHECK(bc_map_solid(s->truth, 199, 240, G - 3) && bc_map_solid(s->truth, 200, 240, G - 3) && bc_map_solid(s->truth, 201, 240, G - 3));
	bs_free(s);
}

/* A HELD DIG IS A WAY THAT IS NOT THERE: a man whose only way on starts
 * with a dig the rule of digs holds (brain.h, A DIG: it would drop a
 * team-mate) is told so at once, the planner keeps off it for a while, and
 * with no other way he is shut in -- stranded, holding -- not re-planning
 * the same held dig without end as his tree asks again every half second
 * (babel, 2026-12-09: 30 s of `seek`, "route 0/153 DIG", the follower's
 * count of a refused edit never reached). The lane's sides in a zone his
 * team may not dig, a wall across it whose top holds a ledge a team-mate
 * stands on. */
static void test_held_dig_strands(void)
{
	bs_sim *s = bs_new(G, 4);
	bc_bot *b;
	int i, stranded = -1, fell = 0;

	printf("a man whose only way is a held dig is stranded\n");
	s->have_tents = 1;
	s->tent[0].x = 160.5f; s->tent[0].y = 240.5f; s->tent[0].z = (float)G - 2.25f;
	s->tent[1].x = 320.5f; s->tent[1].y = 240.5f; s->tent[1].z = (float)G - 2.25f;
	bs_box(s, 185, 239, G - 3, 215, 239, G - 1, 1);         /* the lane's sides, three high */
	bs_box(s, 185, 241, G - 3, 215, 241, G - 1, 1);
	bs_box(s, 185, 240, G - 3, 185, 240, G - 1, 1);         /* its back */
	bs_box(s, 200, 240, G - 3, 200, 240, G - 1, 1);         /* the wall across it */
	bs_box(s, 200, 240, G - 4, 206, 240, G - 4, 1);         /* the ledge on it */
	bs_start(s);
	bs_set(s, BL_NO_PLAYER, "edit=dig");
	bs_set(s, BL_NO_PLAYER, "leaders.per=0");
	bs_set(s, BL_NO_PLAYER, "zone=180 235 220 239 nodig team 1; 180 241 220 245 nodig team 1; 180 240 199 240 nodig team 1");
	say_place(s, "far", 212.5f, 240.5f, (float)G - 2.25f);
	bs_set(s, BL_NO_PLAYER, "tree=tree t:\nselect\n\tdo go_to @far\n\twait 0.5\n");
	bs_add(s, 0, 1, 1, 6, BL_GUN_RIFLE, 5, 192.5f, 240.5f, 1, 0);
	bs_add(s, 1, 0, 1, 6, BL_GUN_RIFLE, 6, 204.5f, 240.5f, 1, 0);       /* on the ledge */
	for (i = 0; i < 60 * 60 && stranded < 0; i++) {
		bs_step(s);
		b = (bc_bot *)(uintptr_t)bc_engine_bot(s->e, 0);
		if (b && b->mv.stranded_until > s->e->now) stranded = i;
		if (!s->p[1].alive || bc_body_feet(&s->p[1].body) > (float)G - 4.0f + 0.5f) fell = 1;
	}
	printf("  stranded %s %.1f s; the wall dug %d, the team-mate fell %d\n", stranded >= 0 ? "after" : "not in",
	       (stranded >= 0 ? stranded : i) / 60.0, !bc_map_solid(s->truth, 200, 240, G - 3) || !bc_map_solid(s->truth, 200, 240, G - 1), fell);
	CHECK(stranded >= 0 && stranded < 60 * 40);
	CHECK(!fell && bc_map_solid(s->truth, 200, 240, G - 3));
	bs_free(s);
}

int main(void)
{
	test_held_dig_strands();
	test_out_from_under_its_stair();
	test_swing_takes_nothing_of_its_own();
	test_no_dig_under_a_mate();
	test_no_block_into_a_man();
	test_dig_at();
	test_team_zone();
	test_stair();
	test_perch();
	test_dig_weakest();
	test_throwing_stand();
	test_ranged_cut();
	test_item_blast();
	test_widen();
	test_pillar();
	test_prop_face();
	test_platform_men();
	test_blueprint();
	test_corridor();
	test_corridor_top();
	test_corridor_room();
	test_corridor_climb();
	test_corridor_edge_far();
	test_focus();
	test_far_man();
	test_brace();
	test_brace_unfinished();
	test_brace_pair();
	test_cover_on_stair();
	test_repair();
	test_whole_is_nothing();
	test_long_setting();
	printf("%d checks, %d failed\n", checks, failed);
	return failed != 0;
}
