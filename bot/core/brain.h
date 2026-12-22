/* brain.h -- The inside of the engine: one bot, and what all share
 * Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
 *
 * PRIVATE to engine.c, skill_*.c and vocab.c (and to the tests that look
 * inside). The host sees engine.h only.
 *
 * A bot's think, each time the server has written a new world:
 *
 *   DECIDE  about 20 times a second, staggered so the bots do not all
 *           decide on the same think: the senses look, a target is
 *           chosen, the tree is ticked. Its actions leave WISHES
 *           (bc_wish): where to go, what to look at, whom to shoot.
 *           A JOLT -- an enemy come into sight, a hit from nowhere, an
 *           order, a ping to answer, a grenade at the feet -- has the
 *           tree entered afresh (bt_reset), so its picks choose NOW and
 *           not when their `every` next comes round: a bot that kept
 *           strolling a second and a half after seeing a man read as
 *           blind. A skill asked for again goes on with its route.
 *   PLAN    the routes asked for are searched within the think's budget
 *           of expansions, the bot that has waited longest first.
 *   ACT     every think: the follower turns the route into keys, the
 *           aim model moves the head, the trigger is weighed, and the
 *           intent is written.
 *
 * A world the engine has already seen (the server writes 30 a second,
 * the host may think 60 times) only repeats the last intent: nothing
 * new is known, and the follower counts its ticks in worlds.
 */
#ifndef BC_BRAIN_H
#define BC_BRAIN_H

#include "aim.h"
#include "body.h"
#include "bt.h"
#include "cull.h"
#include "blueprint.h"
#include "engine.h"
#include "map.h"
#include "nav.h"
#include "persona.h"
#include "rng.h"
#include "routes.h"
#include "senses.h"
#include "skills.h"

enum {
	BC_ITEMS_MAX = 8,
	BC_SETTINGS_MAX = 64,
	BC_ITEMDEFS_MAX = 24,       /* items and extras together */
	BC_ZONES_MAX = 32,
	BC_GRENADES_MAX = 3 * BL_MAX_PLAYERS,  /* live grenades: the three every player can
	                               hold, thrown at once (e->nnades bounds the walks) */
	BC_DANGER_MAX = BC_ROUTE_DANGER_MAX,   /* a team's danger places (4): the route
	                               board keeps them in its key (routes.h) */
	BC_SEARCH_MAX = 4,
	BC_CHANGE_CELLS = 2048,
	BC_DESTROY_MOST = 256,          /* the voxels of a structure `destroy` takes on at once */
	BC_DESTROY_R = 2,               /* ... found from its blocks this near the place (a ping's) */
	BC_UNREACH_MAX = 16,        /* a team's memory of goals with no way to them */
	BC_PERCH_MAX = 16,          /* a team's vantage points on this map */
	BC_AMBUSH_MAX = 8,          /* a team's ambush spots by the enemy's spawn (skill_ambush.c) */
	BC_APPROACH_MAX = 960,      /* the points of the enemy's way out of his spawn looked from (9 lanes of 106) */
	BC_AMBUSH_RAYS = 32,        /* level rays from an ambush spot (skill_ambush.c) */
	BC_COVER_R = 14,            /* the cover search's reach, columns */
	BC_COVER_W = 2 * BC_COVER_R + 1,
	BC_COVER_QUEUE = 660,
	BC_VISIT_N = 32,            /* the visit grid: 32 x 32 cells of 16 columns */
	BC_AVOID_MAX = 3,           /* enemies a carrier's route keeps away from */
	BC_LEADERS_MAX = BL_MAX_PLAYERS /* a team's leaders: as many as it has players,
	                               the most `leaders.per` (1: everyone) can ask for,
	                               so the set cannot overflow whatever the setting */
};

/* HOW LONG A TEAM REMEMBERS A GOAL WITH NO WAY TO IT (bc_unreach_note), and
 * the window in which three no-ways shut a bot in (skill_move.c,
 * no_way_counted): one length, so a bot asking one goal again -- answered
 * from the memory until it is forgotten, then searched again -- counts
 * each no-way inside the window the last one opened (with a 20 s window
 * under a 30 s memory, three never fell in one: shut in a box with no
 * door, it was never stranded) */
#define BC_UNREACH_SECS 30.0

/* BC_COVER_VIEW: HIDE, but only cells within a cone toward the threat
 * (bc_cover_view): cover the bot can see as it faces what shot at it */
enum { BC_COVER_HIDE = 0, BC_COVER_ADVANCE, BC_COVER_BACK, BC_COVER_VIEW };

enum { BC_MOVE_NONE = 0, BC_MOVE_GOTO, BC_MOVE_FREE };
enum { BC_LOOK_AHEAD = 0, BC_LOOK_POINT, BC_LOOK_TARGET };
enum { BC_MV_IDLE = 0, BC_MV_PLANNING, BC_MV_FOLLOWING, BC_MV_ARRIVED, BC_MV_FAILED };
enum { BC_LAMP_AUTO = 0, BC_LAMP_ON, BC_LAMP_OFF };

/* What the last decision wants of the body until the next one. */
typedef struct bc_wish {
	uint8_t move;           /* BC_MOVE_* */
	uint8_t look;           /* BC_LOOK_* */
	uint8_t tool;           /* bl_tool to hold */
	uint8_t crouch, sneak, jump, sprint;
	uint8_t hold_fire;      /* its errand fires at nobody on purpose (breaking contact,
	                           a carrier's run): not even a man in sight (engine.c) */
	uint8_t fire_block;     /* its errand fires at a block, bld.cut[0] (shoot_out), the
	                           head on look_at: when the round's line meets it first */
	uint8_t fire_place;     /* its errand fires at a place, fight.sup_at (suppress), the
	                           head on look_at about it: when the round's line reaches it */
	int16_t fire_pid;       /* shoot him when the head is on him; -1 */
	int16_t look_pid;
	bl_vec3 goal;           /* GOTO */
	float radius;
	float mx, my;           /* FREE: a world direction, or 0 0 to stand */
	bl_vec3 look_at;        /* POINT */
} bc_wish;

/* Getting somewhere: one goal, one route, one follower. */
typedef struct bc_mover {
	uint8_t state;          /* BC_MV_* */
	uint8_t has_route;      /* `route` can be followed */
	uint8_t partial_tries;
	uint8_t restarts;
	int8_t search;          /* the engine's search it holds, or -1 */
	uint8_t refusals;
	uint8_t braking;        /* plan from a standstill next time */
	uint8_t goal_set;
	uint8_t again;          /* the route awaited is another to the same goal */
	uint8_t gave_n;
	bc_nav_node gave[4];    /* goals the follower gave up on, lately */
	double gave_until[4];
	bc_nav_node goal;
	bc_nav_node plan_from;  /* where the plan in hand started */
	bc_nav_node first_from; /* where the first plan for this goal started */
	float partial_d;        /* how far from the goal the last partial route ended */
	uint8_t nocap;          /* this goal's next search runs to its end */
	uint8_t noway;          /* searches in a row that found no way to anywhere */
	uint8_t exact;          /* the goal is that very floor (bc_move_to_raw) */
	uint8_t out;            /* this goal's searches may build (dig as `edit` says): a stranded man's way out (bc_move_out) */
	double noway_at;        /* the last of them */
	double shut_until;      /* SHUT IN: no route is asked for before (skill_move.c) */
	double stranded_until;  /* `stranded` holds till then: 30 s from the last
	                           shut-in, or till a route out (over 30 voxels) */
	int16_t radius;
	double plan_since;      /* when it began to wait for a route */
	double retry_at;        /* a failed goal is not searched again before */
	double edit_at;         /* the next edit may be asked for at */
	double noedit_until;    /* twice refused: no digging or building until */
	double tool_grace;      /* keep the spade or the blocks out until */
	uint32_t plan_rev;
	uint32_t expansions;    /* of the plan in progress */
	int32_t last_status;    /* bc_nav_follow_status */
	uint8_t edit_tool;      /* the tool the edit in hand needs */
	uint8_t edit_held;      /* the dig in hand was held back: it drops the team's structure or a mate */
	uint8_t solo;           /* this goal is searched alone: a join onto a
	                           team-mate's route found no way (routes.h) */
	int16_t join_step;      /* the search in hand is the way onto place
	                           join_step of the board's route `join` */
	uint32_t join;          /* (routes.h); 0: a search of its own */
	bc_nav_cmd cmd;
	bc_nav_policy pol;
	bc_nav_danger danger[BC_DANGER_MAX + 1 + BC_AVOID_MAX];    /* the team's, a flank's, the men a carrier avoids */
	bc_nav_follow follow;
	bc_nav_route route;
} bc_mover;

typedef struct bc_fight {
	int target;             /* pid or -1 */
	double target_since, kill_at;
	float engage_frac;
	uint8_t melee, engaged, strafing, pad_;
	double burst_until, gap_until, ff_until, fire_block_until;
	int strafe_dir;
	float orbit_bias;
	double strafe_until, crouch_until, crouch_cd_until, jump_cd_until;
	double reload_since, reloading_until;
	double chase_at;
	double reach_at;        /* he was last one to fire at (bc_would_fire) */
	double here_at;         /* `fight here` last ran */
	bl_vec3 stand;          /* and where it took its stand */
	double sprint_was;
	/* suppress: the place it fires at, the point about it the head is on,
	 * when that point is chosen again and when the errand ends */
	bl_vec3 sup_at, sup_aim;
	double sup_next, sup_until;
	uint8_t sup_on;         /* an errand under way */
} bc_fight;

/* The head while travelling with nothing to aim at (skill_look.c). */
typedef struct bc_gaze {
	double next_at;         /* the next glance is due */
	double until;           /* the glance in hand ends; 0: none */
	bl_vec3 at;             /* what it looks at */
	uint8_t kind;           /* 1 a place worth a look, 2 an opening beside, 3 over a shoulder */
	uint8_t free;           /* the head was its own on the last act */
	uint8_t was_alert, pad_;
	uint32_t glances;
} bc_gaze;

/* One search for cover (skill_cover.c): a flood over the floor a body
 * can walk, outward from where the bot stands, a few cells a decision. */
typedef struct bc_cover_q {
	uint8_t state;          /* 0 none, 1 searching, 2 done */
	uint8_t found, crouch, mode;
	uint8_t best_d, has_toward;
	int16_t radius;
	bl_vec3 threat, toward, me;
	float me_td, me_dd;     /* the bot's distance to the threat, to `toward` */
	float cone;             /* BC_COVER_VIEW: the cosine of the cone's half-angle */
	float wide;             /* and of that plus 30 degrees: the flood's own bound */
	bc_nav_node origin;
	uint16_t head, tail;
	float best_score;
	bl_vec3 best;           /* the eye of a body standing in the cell found */
	double at;              /* when it was done */
	uint32_t cells;         /* examined, for the numbers */
	uint8_t q[BC_COVER_QUEUE][4];       /* dx + R, dy + R, z, steps */
	uint64_t seen[(BC_COVER_W * BC_COVER_W + 63) / 64];
} bc_cover_q;

/* What a bot holds of one item: the server says (item.<name>=<count>). */
typedef struct bc_item {
	char name[16];
	int32_t count;          /* -1: without end ("inf") */
	double cd_until;        /* not asked for again before */
} bc_item;

/* An item's own decision, brought by whoever defined the item
 * (item.<name>.tree=<text>), or a script's addition for every bot
 * (extra.<name>.tree=<text>): see engine.c, THE ITEMS TREE, THE EXTRAS. */
typedef struct bc_itemdef {
	char name[16];
	char *tree;             /* its fragment, or NULL */
	float guide;            /* item.<name>.guide: seconds the aim is kept */
	float blast;            /* item.<name>.blast: how far from the point aimed at its use takes blocks out */
	uint8_t ok;
	uint8_t extra;          /* an extra.<name>.tree, not an item's */
	uint8_t said;           /* that it does not compile: once a text */
	uint8_t pad_;
} bc_itemdef;

typedef struct bc_order {
	uint8_t order, target, pad_[2];
	bl_vec3 pos;
	double until;           /* < 0: until the next */
} bc_order;

struct bc_engine;

/* THE BRIDGE to a server's scripts (engine.c): a FACT is a number a
 * script named and set, a PLACE a point (or a player) it named. The
 * engine knows none of them: it carries the names. */
enum { BC_BRIDGE_NAME = 24, BC_FACTS_MAX = 64, BC_BOT_FACTS_MAX = 8, BC_SPLACES_MAX = 32, BC_BOT_SPLACES_MAX = 4 };

typedef struct bc_fact { char name[BC_BRIDGE_NAME]; float value; } bc_fact;      /* name "": free */
typedef struct bc_splace {
	char name[BC_BRIDGE_NAME];
	uint8_t follows;        /* 1: it is where player `pid` is, while he lives */
	uint8_t pid;
	bl_vec3 pos;
} bc_splace;

/* a claim's name (bc_claim, a bot's slot): a part's name is made to fit it */
enum { BC_CLAIM_NAME = 32 };

typedef struct bc_bot {
	struct bc_engine *e;
	uint8_t used, pid, level, gun;
	uint32_t seed;
	uint32_t life;
	uint8_t alive, was_alive, hit, hit_from_valid;
	bl_vec3 hit_from;
	bc_rng rng;
	bc_persona persona;

	/* the tree */
	const bt_forest *forest;
	int tree, tree_also;
	bt_state *bt;
	size_t bt_size;
	char tree_name[BT_NAME_MAX];    /* this bot's own, or "" */
	char name[32];          /* what the server calls it (the setting name=), for a person */
	/* what a server script told this bot alone (engine.c, THE BRIDGE):
	 * over the world's of the same name */
	bc_fact facts[BC_BOT_FACTS_MAX];
	bc_splace places[BC_BOT_SPLACES_MAX];
	struct { uint32_t name; double at; } told[4];   /* its last tells, for the rate bound */
	uint8_t told_next;
	uint8_t watched;        /* debug.c: its picks note what they weighed */
	uint32_t binds;         /* times it was given a tree: a viewer's cue that the nodes changed */
	bt_forest *own;         /* this bot's own tree TEXT, compiled (tree=<text> for one bot), or NULL */
	char *own_text;
	float trait_mul[BC_T_COUNT];    /* traits= for this bot: a factor a trait (0: none said) */

	/* per-bot style, drawn at each life's start from its own stream */
	float style_dodge, style_engage, style_crouch, station_bearing, sweep_phase;
	int flank_side;

	float decide_dt;        /* seconds since its last decision */
	uint8_t due;            /* its turn to decide, this think (engine.c, THE THINK) */
	uint8_t born;           /* ... and begins a new life first */

	bc_senses senses;
	bc_look look;           /* what its eyes found this think, before it takes it in */
	bc_aim aim;
	bc_aim_out aim_out;
	bc_wish wish;
	bc_mover mv;
	bc_fight fight;

	/* what the skills remember */
	struct { uint8_t phase, what, looks; double until; bl_vec3 place; float base_yaw; } inv;
	struct { uint8_t valid; bl_vec3 goal; double until; } roam;
	struct { uint8_t valid; bl_vec3 goal; double until, since; } cover;
	struct { int leader; double pick_at, still_since, cd_until; } follow;
	struct { uint8_t started; double until; bl_vec3 place; } hold;
	struct { double until; int pid; bl_vec3 at; } guide;   /* an item's aim, kept */
	struct { uint8_t phase; bl_vec3 vel; float fuse; double release_at, give_up_at, cd_until; } nade;
	struct { double cd_until; uint32_t taken; bl_vec3 pos; uint8_t kind, by; double until; } ping;
	struct { double until; bl_vec3 from; } evade;
	/* looking, cover, and what a bot does with nothing known (skill_look.c,
	 * skill_cover.c, skill_tactics.c) */
	bc_gaze gaze;
	struct { double until, edit_at; uint8_t started; int8_t dx, dy; uint8_t n_cut; uint8_t blast; uint8_t line;
	         uint8_t afar;          /* the place to hit a cut from that it is trying (from_afar) */
	         uint8_t fell;          /* fell: cut[0] is its voxel of a cut the team shares, for a place on the floor fell_from */
	         int16_t fell_from;
	         bc_nav_node line_to;   /* line set: the build is a block line to here (build_part's runs) */
	         bc_nav_node from; bc_nav_node cut[2];
	         /* stands it found no way to, lately: skipped by the next
	          * stand search (edit_stand), for another */
	         bc_nav_node nostand[4]; double nostand_until[4]; uint8_t nostand_k, pad2_[7]; } bld;    /* build_at, dig_at, build_perch, dig_weakest, fell (skill_build.c) */
	/* destroy: the structure it takes down (the other team's blocks, joined
	 * face to face, at most BC_DESTROY_MOST), found from the place `at`,
	 * and whether it is at it; kept when it is stopped (n 0: none) */
	struct { uint8_t on, pad_; int16_t n, live; bl_vec3 at; bc_nav_node part[BC_DESTROY_MOST]; } dst;   /* part[live..n): given up */
	bc_cover_q cq;
	struct { uint8_t phase, crouch, tries, peeking, has_peek, view, pad_[2];
	         double until, peek_at, peek_until, seen_since, go_since, asked_at; bl_vec3 goal, peek; } tc;
	struct { uint8_t phase, crouch, bounds, mode; double until, since, quiet_since, asked_at; bl_vec3 goal, dest; } bd;
	struct { double until, flinched_for; } cr;
	struct { uint8_t phase, tries, n, pad_; int8_t side; double cd_until, leg_since, side_until;
	         bl_vec3 w[3]; bc_nav_danger avoid; uint8_t avoid_on; } flank;
	struct { uint8_t phase, pad_[7]; bl_vec3 place, done_pos; double done_until, cd_until; } hunt;
	struct { int8_t perch, avoid; uint8_t camping, pad_; uint32_t kills0;
	         double cd_until, since, patience_until; } camp;
	/* take_ambush (skill_ambush.c): the spot it holds ([team - 1] of its
	 * team's), whether on it now, the spot its wait is about (since, its
	 * kills then, its patience: kept when the wait is broken off and taken
	 * up again), and the one it left, not taken again before avoid_until */
	struct { int8_t spot, avoid, held; uint8_t waiting; uint32_t kills0;
	         double since, patience_until, avoid_until; } amb;
	struct { uint8_t leg, fails, pad_[6]; double leg_since, roam_until; } seek;
	/* the objects of the game (skill_objective.c) */
	struct { uint8_t n, pad_[7]; bc_nav_danger avoid[BC_AVOID_MAX]; double plan_at; } carry;
	struct { uint8_t started, pad_[7]; double until; bl_vec3 spot, place; } guard;
	struct { double stand_since; } fetch;
	struct { double since, at; } esc;    /* escorting: since when, the last tick (skill_objective.c) */
	uint32_t rgb;               /* the colour it last asked to build in (BC_BP_RGB | 0xRRGGBB); 0: the server's, each life */
	struct { char name[BC_CLAIM_NAME]; double since, at; } slot;   /* the claim it holds: a duty for a few, a blueprint's part (bc_claim) */
	struct { int16_t leader; uint8_t pad_[6]; double eval_at, still_since, off_until; bl_vec3 still_at; } squad;
	uint32_t kills;         /* this life's */
	double born_at;         /* when this life began */
	uint8_t following;      /* the follow skill ran at the last decision */
	bc_order order;
	uint8_t lamp;           /* BC_LAMP_* */
	uint8_t night_vision;   /* the setting night_vision, this bot's */
	uint8_t knows;          /* the setting knows, this bot's */
	int8_t edit;            /* -1: the engine's; else bit 0 dig, bit 1 build */
	bc_item items[BC_ITEMS_MAX];
	double use_at;

	/* being stuck (engine.c, THE NET UNDER EVERYTHING): the last place it
	 * really moved from, how long it has pushed there, what is being tried */
	bl_vec3 anchor;
	double anchor_at, unstick_until;
	uint32_t stuck;         /* times the watchdog had to act */
	struct { double push, idle, until, fired_at; uint8_t run, mode, keys0, pad_[5]; bl_vec3 place; } unstick;
	struct { bl_vec3 from; double acc; } area;  /* on a route and not leaving a small place */
	struct { double until; bl_vec3 goal; float mx, my; uint8_t free, pad_[3]; } elsewhere;
	struct { double turn_at; float mx, my; uint8_t on, pad_[7]; } pace;  /* shut in: what it does meanwhile (on: this tick) */
	double stuck_said_at;
	/* STALE (engine.c, stale_tick): its place 10 s ago, and when it last
	 * moved 2 voxels, fired or edited; stale since (0: it is not), and why */
	bl_vec3 stale_anchor;
	double active_at, stale_since;
	char stale_why[96];
	double stuck_out_at;    /* when a goal was last dropped for it */
	uint32_t stuck_outs;    /* times a goal was dropped for it */
	struct { uint8_t tries, pad_[7]; bl_vec3 goal; double until, cd_until; bl_vec3 bad[4]; } dry;

	bl_intent out;          /* the last intent written */
	uint8_t keys_prev;      /* for the keys' hysteresis */
	uint8_t jolt;           /* something happened: the tree is entered afresh */
	uint8_t was_alert, was_nade;
	uint8_t reload_pulse;
} bc_bot;

typedef struct bc_setting { char key[24]; char val[40]; } bc_setting;

typedef struct bc_nade {
	bl_vec3 burst;
	double at;              /* when it bursts */
	double born;            /* when it was thrown */
	uint8_t team, valid, pad_[6];
} bc_nade;

/* One of the two objects a team may carry off (bl_world.intel): what the
 * engine makes of what the world shows of it. */
enum { BC_OBJ_HOME = 0, BC_OBJ_CARRIED, BC_OBJ_DROPPED };
typedef struct bc_objstate {
	uint8_t state, holder, pad_[6];
	bl_vec3 pos;
	double since;
	double moved_at;        /* its carrier last seen moving */
	uint16_t score;         /* the carrier's team's, when he took it */
} bc_objstate;

/* A team's leaders (skill_squad.c). */
typedef struct bc_leaders {
	uint8_t pid[BC_LEADERS_MAX], deaths[BC_LEADERS_MAX];
	int32_t n;
	double until[BC_LEADERS_MAX], died_at[BC_LEADERS_MAX];
} bc_leaders;

/* A goal a team's bot found no way to, and from about where. */
typedef struct bc_unreach {
	bc_nav_node from, to;
	double until;
	uint8_t caps;           /* what its routes might do then: bit 0 dig, bit 1 build */
	uint8_t exact;          /* that very floor was the goal (bc_move_to_raw, _onto) */
	uint8_t pad_[6];
} bc_unreach;

/* A place to shoot from: notably higher than what is round it, with a
 * long open view to where the enemy is expected, and a way up. */
typedef struct bc_perch {
	bc_nav_node n;
	float score;
	int16_t claim;          /* the pid that has it, or -1 */
	uint8_t valid, pad_;
	double claim_until, bad_until;
} bc_perch;

typedef struct bc_vantage {
	bc_perch p[BC_PERCH_MAX];
	bl_vec3 from, toward;   /* the team's side and the enemy's, when scanned */
	int16_t x0, y0, x1, y1; /* the box scanned */
	uint32_t k;             /* columns looked at so far */
	uint32_t map_seq;
	uint8_t started, done, pad_[6];
	double done_at;
} bc_vantage;

/* A place to wait in ambush by the enemy's spawn with a gun of short reach
 * (skill_ambush.c says what passes): the spots kept, claimed as perches
 * are, and the scan that finds them. */
typedef struct bc_ambush {
	bc_perch p[BC_AMBUSH_MAX];
	bl_vec3 spawn, out;     /* the enemy's spawn and where he goes from it (this team's base), when scanned */
	bl_vec3 app[BC_APPROACH_MAX];  /* eyes on his way out, looked from */
	uint16_t napp, pad_;
	int16_t x0, y0, x1, y1; /* the box scanned */
	uint32_t k, map_seq;
	uint32_t looked, close, seen_far, blind; /* floors looked at; of them close quarters; of those seen from
	                           beyond reach on his way out, or seeing none of it within reach */
	uint32_t walls[BC_AMBUSH_RAYS + 1]; /* floors looked at by how many of their rays met a wall within reach */
	uint8_t started, done, pad2_[6];
	double done_at;
} bc_ambush;

typedef struct bc_engine_stats {
	uint32_t thinks, decisions, plans, plan_fails, replans, stuck;
	uint32_t expansions;        /* in all */
	uint32_t last_expansions;   /* in the last think */
	uint32_t pings, grenades, edits, uses;
	uint32_t glances, cover_cells, covers, perch_columns, unreach_hits;
	uint32_t action_stops;      /* times a RUNNING action was told to stop (its branch was left) */
	uint32_t shut_in;           /* times a bot was found to have no way to anywhere */
	uint32_t plan_caps;         /* plans stopped at plan.cap and walked as far as they got */
	uint32_t stuck_tries;       /* the watchdog tried a jump, a step back, a sidestep */
	uint32_t stuck_resets;      /* ... and dropped the goal: the tree decided again */
	uint32_t tells;             /* `do tell` sent to the server */
	uint32_t tells_dropped;     /* ... and not sent: the same word from the same bot within 0.2 s */
	/* the route board (routes.h) */
	uint32_t routes_published;  /* routes put up for team-mates */
	uint32_t route_joins;       /* routes taken from the board (a join onto one) */
	uint32_t route_join_fails;  /* joins that found no way onto it: searched alone */
	uint32_t route_waits;       /* thinks a bot waited on a team-mate's search */
} bc_engine_stats;

struct bc_engine {
	bc_engine_host host;
	int max_bots;
	bc_bot *bots;
	int16_t by_pid[BL_MAX_PLAYERS];

	bc_map *map;
	bc_built *built;                /* who built each voxel of it (bc_block_team) */
	bc_cull *cull;
	int have_map;
	uint32_t map_seq;
	uint8_t cull_personality;
	uint8_t may_dig, may_build, water_lethal;
	float water_damage;         /* health a second lost wading (water.damage) */
	uint8_t gaze_off;           /* gaze=0: heads follow the steering */
	uint8_t hold_fire;          /* fire=hold: the server forbids it; no trigger is pulled, no blow struck */
	uint8_t plan_stand;         /* plan.wait=stand: a bot waits for its route standing */
	float plan_greed;           /* plan.greed: nav's h_weight for every plan (1.5) */
	int plan_cap;               /* plan.cap: expansions a plan may take before the
	                               bot sets off toward the nearest place found (8000) */
	int spend;                  /* blocks a bot may spend on a route */

	bc_nav_moves *moves;
	bc_nav_fail fail;
	bc_nav_protect protect;
	bc_nav_protect parts[2];        /* each team's blueprints' voxels, for its routes (bc_parts_for) */
	bc_nav_protect held[2];         /* each team's held digs (skill_move.c, A HELD DIG), forgotten together */
	double held_at[2];              /* when the first of them was held; 0: none */
	uint32_t parts_version;         /* the blueprints' version they were taken at, + 1 */
	/* the edits sent this minute, by kind (BC_ED_*: logged each minute,
	 * bc_edit_sent) */
	uint32_t edit_min[6];
	double edit_said_at;
	/* STALE a minute: thinks of living bots, of stale ones; the longest
	 * stale stretch that ended or goes on, whose and why */
	uint32_t stale_n, alive_n;
	double stale_longest;
	char stale_longest_why[128];
	bc_nav_zone zones[BC_ZONES_MAX];
	int nzones;
	int nsearch;
	void *search_mem[BC_SEARCH_MAX];
	bc_nav_search *search[BC_SEARCH_MAX];
	int search_owner[BC_SEARCH_MAX];    /* bot index or -1 */
	/* A CLAIM (routes.h): the search asks this question for the team */
	uint8_t search_claim[BC_SEARCH_MAX];
	bc_route_key search_key[BC_SEARCH_MAX];
	bc_route_board routes;
	uint8_t plan_share;         /* plan.share: the route board is used (1) */
	bc_runner run;              /* the host's, for the think's jobs (engine.h); NULL: none */
	void *run_ctx;
	int16_t *turn;              /* the bots whose turn it is to decide, this think, in order */
	int nturn;

	bt_vocab *vocab;
	bt_forest *builtin, *custom, *fallback;

	bc_sense_cfg sense;
	bc_board board;
	bc_nav_danger danger[2][BC_DANGER_MAX];     /* where a team's men died */
	double danger_at[2][BC_DANGER_MAX];
	bl_vec3 hot[2];             /* where a team last met the other */
	double hot_at[2];
	/* A MAN SHOOTING THE TEAM FROM AFAR: the last of its men hit from
	 * beyond the fight (BC_FAR_SHOT), by whom, from where (the server's own
	 * place of the shot: the team saw where it came from), when */
	struct { int pid; bl_vec3 from; double at; } far_shot[2];
	bc_nade nades[BC_GRENADES_MAX];
	int32_t nnades;             /* nades[0 .. nnades): the slots ever filled since the map */
	bc_objstate obj[2];         /* [team - 1]: that team's own */
	bc_leaders lead[2];
	bc_rng rng;                 /* the engine's own dice: who leads */
	double lead_at;
	int lead_per;               /* leaders.per: members a leader (5; 0: none) */
	uint8_t hurt_by[BL_MAX_PLAYERS];    /* who last hurt each player, and when */
	double hurt_at[BL_MAX_PLAYERS];
	bc_unreach unreach[2][BC_UNREACH_MAX];
	bc_vantage vantage[2];
	bc_ambush ambush[2];        /* [team - 1]: its spots by the OTHER team's spawn */
	float visit[2][BC_VISIT_N * BC_VISIT_N];    /* when a team's man was last in a cell; 0: never */

	bc_itemdef idefs[BC_ITEMDEFS_MAX];
	int nidefs;
	char *base_text, *custom_text;      /* the trees as given, for recompiling */
	bc_fact facts[BC_FACTS_MAX];        /* the world's (THE BRIDGE) */
	bc_splace places[BC_SPLACES_MAX];
	bc_blueprints *blueprints;      /* structures to build (blueprint.h) */
	bc_structures *structures;      /* prefabs a leader may order (blueprint.h) */
	/* a setting too long for one record, arriving in pieces (engine.c,
	 * SETTINGS: "+key#total=..."): what has come so far */
	struct {
		char *buf;
		size_t len, want;
		int pid, active, bad;
		char key[64];
	} part;

	bc_setting settings[BC_SETTINGS_MAX];
	int nsettings;
	float trait_mul[BC_T_COUNT];        /* traits= for everybody (0: none said) */
	bc_kinds kinds_base;            /* the kinds of player: built-in, and the
	                                   files' (bc_engine_kinds) */
	bc_kinds kinds;                 /* ...and the setting archetype_table's over them */
	float archetypes[BC_KINDS_MAX]; /* the mix: a weight a kind */
	int have_archetypes;
	char archetypes_text[256];      /* the mix as said, read again over a new table */
	char tree_name[BT_NAME_MAX];
	int ping_takers;
	float ping_radius;

	double now;
	float world_dt;             /* thought time since the last new world */
	float world_dt_last;        /* and what it came to for the world in hand */
	double decided_at;          /* the last think that decided: whose turn came since (engine.c) */
	bl_world w;                 /* the newest world, copied */
	uint32_t last_tick;
	int have_world;
	int budget_left;
	int plan_per_bot;           /* a bot's share of a think's planner (engine.h) */
	int plan_bound;             /* the host's bound on a think's planner; 0: none */

	uint32_t chg_cells[BC_CHANGE_CELLS];
	bc_engine_stats stats;
};

/* --- engine.c --------------------------------------------------------- */

const bc_engine_stats *bc_engine_stats_get(const bc_engine *e);
bc_bot *bc_engine_bot(bc_engine *e, int pid);
/* THE BRIDGE, read: a fact's value (the bot's own, else the world's);
 * a script's place, without its `@`. 0 when there is none of that name
 * (or the player it follows is not alive). */
int bc_fact_get(const bc_bot *b, const char *name, float *out);
int bc_splace_get(const bc_bot *b, const char *name, bl_vec3 *out);
/* "route 14/31 RUNJUMP", "planning" or "no route": for a log and a view */
void bc_route_text(const bc_bot *b, char *out, size_t out_size);
const char *bc_engine_setting(const bc_engine *e, const char *key);
void bc_engine_log(bc_engine *e, int level, const char *fmt, ...);
/* the search a bot was lent goes back */
void bc_engine_search_release(bc_engine *e, bc_bot *b);
/* A batch of jobs (engine.h, THE THINK'S WORK AS JOBS): to the host's
 * runner, or run here one after the other */
void bc_engine_run(bc_engine *e, int kind, bc_job job, void *arg, int n);

static inline const bl_player *bc_me(const bc_bot *b) { return &b->e->w.players[b->pid]; }
static inline float bc_frand(bc_bot *b) { return bc_rng_float(&b->rng); }

/* --- skill_move.c ------------------------------------------------------ */

void bc_mover_reset(bc_bot *b);
/* Ask to be at `pos` (within `radius` columns). Asked again with the
 * same place it only reports: BC_MV_PLANNING, FOLLOWING, ARRIVED or
 * FAILED. A new place starts a new plan; the old route is walked
 * meanwhile if it leads the same way. */
int bc_move_to(bc_bot *b, bl_vec3 pos, float radius);
/* The same to the very floor under `pos`, there or not (no snapping to
 * the nearest place to stand): what build_at builds its way to. */
int bc_move_to_raw(bc_bot *b, bl_vec3 pos, float radius);
/* ...and that floor laid by the move if it is not there, whatever the
 * setting edit lets routes do -- only that floor (skill_move.c): a
 * building word's own block, stood on */
int bc_move_onto(bc_bot *b, bl_vec3 pos);
/* THE WAY OUT for a stranded man (`get_out`): bc_move_to with the route's
 * building allowed for this goal alone -- where the server lets a man,
 * the blocks it has -- whatever the setting `edit` says for routes'
 * building; digging as `edit` says, as every route's. bc_move_getting_out: on that way and edits still ahead of it
 * (planning it, or edit steps left on it): while so the bot is still
 * stranded, to its tree as to the mover. */
int bc_move_out(bc_bot *b, bl_vec3 pos, float radius);
int bc_move_getting_out(const bc_bot *b);
void bc_move_stop(bc_bot *b);
/* PLAN: every bot waiting for a route, longest first. */
void bc_movers_plan(bc_engine *e);
/* ACT: the follower's keys and facing for this world. 1 if it drives. */
int bc_mover_act(bc_bot *b, const bc_body *body, bc_nav_cmd *cmd);
/* in the air on its route's jump or drop: the route steers it till it lands */
int bc_mover_in_flight(const bc_bot *b);
/* A world direction as keys for the facing the body has, with hysteresis. */
uint8_t bc_keys_toward(float mx, float my, bl_vec3 ori, uint8_t prev);
/* Would walking that way for a third of a second keep the feet up? */
int bc_walk_safe(const bc_bot *b, float mx, float my);
/* in a team-mate's body (standing in one another): 1 and the way out
 * (a unit, safe to walk), else 0 */
int bc_crowd_away(const bc_bot *b, float *mx, float *my);
/* A place near `b` out of sight of `threat`. 0 if none. */
int bc_find_cover(bc_bot *b, bl_vec3 threat, bl_vec3 *out);
/* Somewhere worth walking to when nothing is known. */
int bc_roam_goal(bc_bot *b, bl_vec3 *out);
void bc_body_of(const bl_player *p, bc_body *body);

/* a body is wading in water that hurts */
int bc_in_harmful_water(const bc_bot *b);
/* the floor a body can walk to in column (x, y) from a floor at z: within
 * one voxel, not the sea. -1 if none. */
int bc_floor_near(const bc_map *m, int x, int y, int z);

/* --- skill_fight.c ----------------------------------------------------- */

/* DECIDE, before the tree: whom this bot is fighting (fight.target). */
void bc_fight_select(bc_bot *b);
/* ACT: bursts, the mate in the line, the trigger. Returns the mouse bits. */
uint8_t bc_fight_trigger(bc_bot *b, int on_target, float dist);
/* the trigger on the block bld.cut[0] a word shoots out (shoot_out), the
 * head along `ori`: when the round's line meets it first (skill_build.c) */
uint8_t bc_block_trigger(bc_bot *b, bl_vec3 ori);
/* the trigger on the place a word fires at (suppress: fight.sup_at), the
 * head along `ori`: when the round's line reaches it and no team-mate is
 * in that line, in the gun's own bursts */
uint8_t bc_place_trigger(bc_bot *b, bl_vec3 ori);
/* a point is in its gun's reach and in its sight (the air before it, for
 * a point on a surface): what it can fire at (suppress) */
int bc_place_in_reach(const bc_bot *b, bl_vec3 p);
/* A team-mate in the line of fire to a man `dist` off: 1 and the way to
 * step for a clear line (a unit across it, safe to walk), else 0 */
int bc_fight_clear_line(const bc_bot *b, float dist, float *mx, float *my);
/* ACT: reload discipline. 1 on the think the reload is asked. */
int bc_reload_act(bc_bot *b);
float bc_engage_range(const bc_bot *b);
/* a hit is from beyond the fight, from afar, when no living man of the
 * team stands within this of where it came from (bc_far_shooter) */
#define BC_FAR_SHOT 50.0f
/* how far it fires at its man: its opening range, or at the man who has
 * lately shot one of its team from afar, as far as its gun reaches */
float bc_fire_range(const bc_bot *b);
/* the man who has lately shot one of its team from afar, alive: his pid,
 * and where the shot came from in *from; -1 none */
int bc_far_shooter(const bc_bot *b, bl_vec3 *from);
/* the same for a team (1, 2) */
int bc_team_far_shooter(const bc_engine *e, int team, bl_vec3 *from);
/* the farthest this bot opens fire with its gun at its level, before the
 * whim of the man in hand (engage_range is this times that whim) */
float bc_gun_reach(const bc_bot *b);
/* rounds left, magazine and reserve, as a fraction of its gun's load at
 * spawn: 1 full, 0 none */
float bc_ammo_left(const bc_bot *b);
float bc_hold_range(const bc_bot *b);
/* a man nearer than this is close: inside it the fight drops its route
 * and strafes (the hold range and a margin past it) */
float bc_close_range(const bc_bot *b);
/* the man it would fight is in sight, in its engaging range, and it has a
 * round: it would fire at him now */
int bc_would_fire(const bc_bot *b);
/* opportunity fire for a skill that is doing something else */
void bc_fire_at_will(bc_bot *b);

/* --- skill_misc.c ------------------------------------------------------ */

/* A named place, for go_to / look / ping / use: "enemy" (nearest known),
 * "last_seen", "noise", "threat", "search" (the freshest of those),
 * "ping", "order", "mate", "caller", "enemy_group", "enemy_base",
 * "own_base", "enemy_intel", "own_intel", "cover", "hot", "self".
 * 0 when the bot knows of no such place now. */
int bc_place_of(bc_bot *b, const char *name, bl_vec3 *out);
/* the team whose man built that solid voxel: 1, 2; 0 the map's own, the
 * world's or a script's, one built before the map came, or no voxel there
 * (lib_block_filter's block_team, kept here from the block events) */
int bc_block_team(const bc_engine *e, int x, int y, int z);
/* a block a man of `team` may take down: one the other team built, above
 * the ground the server keeps, no zone keeping his hands off it */
int bc_theirs_at(const bc_engine *e, int team, int x, int y, int z);
/* ... any such within r of the place (a structure there to destroy) */
int bc_theirs_near(const bc_engine *e, int team, bl_vec3 at, int r);
/* an errand at that place is over: a ping it answered there (the place
 * `ping` or `caller`) is answered, and is nobody's now */
void bc_ping_answered(bc_bot *b, const char *place);
int bc_item_count(const bc_bot *b, const char *name);
bc_item *bc_item_find(bc_bot *b, const char *name, int make);
/* the centre of the tightest group of >= n known enemies within radius */
int bc_enemy_group(bc_bot *b, int n, float radius, bl_vec3 *out);
int bc_mates_within(const bc_bot *b, bl_vec3 at, float radius);
int bc_nearest_mate(const bc_bot *b, float *dist);

/* --- skill_look.c ------------------------------------------------------ */

/* ACT, on a plain stretch of route with nothing to aim at: where the head
 * looks. 0 when the follower must keep it (see the file); 1 a glance, at
 * `at`, the aim model's; 2 ON THE HEADING: the follower's facing, turned
 * to by bc_look_heading (a turn eased in, no reaction delay) */
int bc_look_travel(bc_bot *b, const bc_nav_cmd *cmd, bl_vec3 *at);
/* The head turned from where it is toward `want` (a unit vector) as far as
 * it turns in dt: most of the way at once, at most 400 degrees a second. */
bc_aim_v3 bc_look_heading(const bc_bot *b, bc_aim_v3 want, float dt);

/* --- skill_cover.c ----------------------------------------------------- */

/* Search for cover from `threat` (an eye), `budget` cells examined a
 * call: 0 while it searches, 1 when done -- then b->cq.found says whether
 * there is one, b->cq.best where, b->cq.crouch whether it only hides a
 * crouched body. `toward` (or NULL) is where the bot is going: with
 * BC_COVER_ADVANCE and BC_COVER_BACK only cover that brings it nearer
 * counts. Asked again with the same things it goes on, or answers from
 * what it found under a second ago. */
int bc_cover_query(bc_bot *b, bl_vec3 threat, int mode, const bl_vec3 *toward, int radius, int budget);
/* Cover in view (the condition cover_in_view, take_cover in_view): a
 * BC_COVER_VIEW search within `radius` walked steps and a cone of
 * `degrees` (the whole angle) about the bearing to the threat, run to its
 * end at once (cached a second, as any query). 1 found, b->cq says where. */
int bc_cover_view(bc_bot *b, bl_vec3 threat, int radius, float degrees);
/* What this bot is hiding from or would: the man it fights, where a hit
 * came from, the nearest enemy it knows of. 0 with none. */
int bc_threat_place(bc_bot *b, bl_vec3 *out);
/* Can an eye at `threat` see this bot's body as it stands? */
int bc_exposed_to(const bc_bot *b, bl_vec3 threat);

/* --- skill_ambush.c ---------------------------------------------------- */

/* PLAN: the ambush scans, a few columns a think; a new map: forget. */
void bc_ambush_think(bc_engine *e);
void bc_ambush_map(bc_engine *e);
/* the best free ambush spot for this bot (-1: none); `claim`: take it */
int bc_ambush_pick(bc_bot *b, int claim);
/* the reach that makes a spot close quarters: the shotgun's (the gun table) */
float bc_ambush_reach(void);
void bc_ambush_bot_gone(bc_bot *b);         /* died or left: its spot goes */
/* of `bearings` level bearings from a floor, how many meet a wall within
 * that reach (a face 3 high over the ground followed out; skill_ambush.c) */
int bc_ambush_walls(const bc_map *m, int x, int y, int z, int bearings);

/* --- skill_tactics.c --------------------------------------------------- */

/* PLAN: the vantage scans, a few columns a think. */
void bc_tactics_think(bc_engine *e);
void bc_tactics_map(bc_engine *e);          /* a new map: forget */
void bc_tactics_bot_gone(bc_bot *b);        /* died or left: its claims go */
/* (exact: the goal is that very floor, not the nearest place to stand to
 * it -- the mover's `exact`) */
void bc_unreach_note(bc_bot *b, bc_nav_node from, bc_nav_node to, int exact);
double bc_unreach_until(bc_bot *b, bc_nav_node from, bc_nav_node to, int exact);
/* where the enemy is expected: where the team last met him (under a
 * minute ago), else his base. 0 with neither. */
int bc_enemy_area(bc_bot *b, bl_vec3 *out);
/* the best free perch for this bot, or -1; with `claim` it is taken */
int bc_perch_pick(bc_bot *b, int claim);
/* the freshest rumour of the enemy: a noise, a team-mate's sighting, the
 * last meeting. Returns its freshness 0..1 (0: none). */
float bc_rumour(bc_bot *b, bl_vec3 *out);
int bc_flank_open(bc_bot *b);

/* --- skill_objective.c ------------------------------------------------- */

/* A new world: what became of the two objects. A change is news to
 * everybody: every bot's tree is entered afresh. */
void bc_objective_world(bc_engine *e);
/* 0 home, 1 carried, 2 dropped, -1 none: `own` this bot's team's or the other's */
int bc_obj_state(const bc_bot *b, int own);
/* the object (bl_world.intel index) a team goes for, and the one it keeps
 * (skill_objective.c: two, or one that is both); -1 none */
int bc_obj_theirs(const bc_engine *e, int team);
int bc_obj_ours(const bc_engine *e, int team);
/* a mate carries their intel, is going somewhere, and fewer than two
 * escort him (or this bot is one of them): skill_objective.c */
int bc_escort_open(bc_bot *b);
/* THE ONE CLAIM: a named duty held by at most n of a team -- babel's
 * platform (n 3), a blueprint's part (n 1). Asked with take, and free (or
 * this bot's already), it is this bot's: 1. A claim lapses 2 s after it
 * was last asked for; the first to come keep it. skill_tactics.c */
int bc_claim(bc_bot *b, const char *name, int n, int take);
/* the blueprint `name` for this bot: its team's ("name@1"), else the
 * world's; "leader": what its squad's leader (or it, a leader) ordered */
bc_blueprint *bc_blueprint_for(bc_bot *b, const char *name);
/* the voxels of the blueprints a team builds -- its own ("@team"), the
 * world's, its leaders' orders --, which its routes leave alone (nav.h,
 * policy.parts); taken again when the blueprints change */
const bc_nav_protect *bc_parts_for(bc_engine *e, int team);
/* AN EDIT SENT, counted: a block (x0..x1 one voxel) or a line from
 * (x0, y0, z0) to (x1, y1, z1), built or dug, by a route of the planner
 * or by a word of the tree; a build that is a part of a blueprint its
 * team builds (bc_parts_for) is counted as such. Each minute the engine
 * logs them: what a team builds as its structures, and what its routes
 * lay to get somewhere (engine.c, EDITS A MINUTE) */
enum { BC_ED_ROUTE_BUILD, BC_ED_ROUTE_PART, BC_ED_WORD_BUILD, BC_ED_WORD_PART, BC_ED_ROUTE_DIG, BC_ED_WORD_DIG };
void bc_edit_sent(bc_bot *b, int x0, int y0, int z0, int x1, int y1, int z1, int build, int route);
/* a body (anybody's, alive, but `self`'s) in the voxel: a block cannot go
 * there now (skill_move.c) */
int bc_body_in(const bc_engine *e, const bc_bot *self, int x, int y, int z);
/* A BLOCK PUT, or a line of them along one axis (both ends the same: one):
 * every build of a bot's goes out here, and none goes into a man, himself
 * or another. 1 sent, 0 somebody stands there: asked again when he has
 * gone. */
int bc_send_build(bc_bot *b, int x0, int y0, int z0, int x1, int y1, int z1, int route);
/* A DIG, and the spade's swing: every dig of a bot's goes out by
 * bc_send_dig, and no edit of a bot's takes down the team's own structure
 * (bc_parts_for) or a team-mate's floor (bc_dig_drops_team) -- but a word
 * whose purpose is to take things down (BC_DIG_TAKE_DOWN: fell). 1 sent, 0
 * held. bc_swing_ok: may a swing of the spade along `ori` go out -- it hits
 * an enemy in reach, or digs what it meets, as the server swings
 * (lib_botlink, trigger), and that dig would be sent (skill_move.c) */
enum { BC_DIG_KEEP = 0, BC_DIG_TAKE_DOWN = 1 };
int bc_dig_drops_team(bc_bot *b, int x, int y, int z);
/* the one rule under them, for any set of voxels taken out at once (own:
 * the bot's own floor counts), and a blast's crater as the server makes it
 * within `reach` of a point (lib_blast; a grenade's is reach 1) */
int bc_take_drops_team(bc_bot *b, const int (*set)[3], int n_set, int own);
int bc_blast_drops_team(bc_bot *b, bl_vec3 at, float reach);
int bc_send_dig(bc_bot *b, int x, int y, int z, int route, int purpose);
int bc_swing_ok(bc_bot *b, bl_vec3 ori);
/* A LEADER's order: the blueprint "order<pid>" his squad builds. A
 * structure (a prefab) set on the solid voxel (x, y, z), its front toward
 * him (look: the way from him to it); "stairs", a stair from where he
 * stands up onto the floor over that voxel (skill_build.c, A STAIR TO
 * HERE). 1 posted. */
int bc_order_build(bc_engine *e, int leader, const char *structure, int x, int y, int z, bl_vec3 look);
/* a ping "Build <structure> [here]" naming a structure botd loaded: a
 * leader's order there; 1 if it was such a ping (a non-leader's is
 * ignored, and still 1: it is no place to go) */
int bc_order_from_ping(bc_engine *e, int by, const char *reason, bl_vec3 at);
int bc_carrying(const bc_bot *b);
/* "thief" (who carries this team's), "carrier" (the team-mate who carries
 * the other's), "intercept" (where to cut the thief off) */
int bc_objective_place(bc_bot *b, const char *name, bl_vec3 *out);
/* ask for another route to the goal in hand, walking the old one meanwhile */
void bc_move_replan(bc_bot *b);

/* --- skill_squad.c ----------------------------------------------------- */

void bc_leaders_think(bc_engine *e);
void bc_leaders_died(bc_engine *e, int pid);
int bc_is_leader(const bc_engine *e, int pid);
/* the leader this bot follows (looked at again now and then), or -1 */
int bc_leader_of(bc_bot *b);
int bc_leader_fighting(const bc_engine *e, int leader);
/* whom its leader is fighting, if this bot sees him; else -1 */
int bc_squad_target(bc_bot *b);
bt_status bc_follow_leader(bc_bot *b);

/* --- skill_grenade.c --------------------------------------------------- */

/* the burst of the enemy grenade that threatens this bot most; damage */
float bc_grenade_threat(bc_bot *b, bl_vec3 *burst);
/* THE TEAM'S FLOORS: the voxels its living team-mates, itself among them,
 * stand on (under each corner of a body's soles). Into `on` (BC_FLOORS_MAX
 * at most); how many. (skill_build.c) */
enum { BC_FLOORS_MAX = BL_MAX_PLAYERS * 4 };
int bc_team_floors(const bc_bot *b, int (*on)[3]);
int bc_grenade_target(bc_bot *b, bl_vec3 *out);

#endif
