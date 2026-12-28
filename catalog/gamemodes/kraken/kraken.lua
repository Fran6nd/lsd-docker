-- kraken.lua -- One crew against a kraken the server builds out of blocks
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
-- An adaptation of kraken(hompy; thepolm3, lecom, JohnRambozo, Monstarules, maybe others?)
-- Based upon a reverse engineering of existing intances.
--
-- ctf underneath, for the one team the protocol can show and a tent to
-- restock at; both intels are parked in corners and nobody picks one up.
--
-- ONE TEAM. Every person is a pirate, on team 1. Team 2 is the kraken's
-- and nobody is on it, person or bot: the kraken is no player, it is
-- blocks the server builds and takes away (lib_team_lock keeps people
-- off it, as off the zombies' and the range's targets' team). The kraken
-- goes for people only: a bot is never grabbed, hurt or counted.
--
-- THE TENTACLES rise from the water around the kraken and grow a section
-- at a time (2 x 2 x 2 blocks, a block further each step) toward a
-- pirate, turning at a limited rate and choosing again every 1.3 s. The
-- original turned a quaternion; here it is the direction itself that is
-- turned, at most TURN radians a second. Growing through land blasts it
-- away. A tip that touches a pirate grabs him: 40 damage, and he is
-- carried at the tip while the tentacle withdraws, to be killed when it
-- is all the way back in the water. A tentacle with nobody to go for
-- withdraws.
--
-- HURTING ONE is breaking its blocks, with a gun, a spade's single dig,
-- a grenade, a rocket. Each block broken is weighed against those broken
-- before it on that tentacle -- 1 for each within a block, 1/d further
-- off -- and when that sum passes the tentacle's toughness (3 to 10 with
-- the number of pirates; 5 to 13 in hardcore) it breaks there and dies.
-- So what kills it is many blocks broken close together, not blocks
-- anywhere. The block broken before is put back, green: the blood. A
-- spade's three-block dig on a tentacle is refused, as it was. Whoever
-- breaks a tentacle scores 1.
--
-- THE HEAD AND THE EYES. Later phases build a head -- stacked rings and
-- discs -- with eyes of 3 x 3 blocks facing the pirates. The head cannot
-- be broken. An eye's block broken while it is open is a hit: the eye
-- closes (black, and unbreakable) for a while, opens again with a scar,
-- and shifts a block sideways now and then. After its hits it is dead;
-- with every eye dead the kraken dies, its head taken away block by
-- block among explosions. Killing the kraken scores 10.
--
-- THE PHASES are the original's two tables, PHASES (normal) and
-- PHASES_HARDCORE (kraken_hardcore), kept as they were: tentacles by
-- twos and fours, a small head with one eye, tentacles that come back,
-- blocks falling from the sky, then the large head with two eyes.
-- Between rounds the crew is mended: the dead stand up where they lie,
-- the living are healed, the eaten are spat out.
--
-- DOWN, AND EATEN. A pirate killed in the water (z 61 or more) while the
-- head is up has been eaten: he is out for kraken_trapped_secs, then
-- back at the camp. Otherwise he is down where he fell, and a living
-- matey who walks onto him has him up on the spot (or kraken_respawn
-- seconds do). Every pirate eaten at once is the game lost. Nobody dies
-- of his own grenade (it leaves him 1 HP). Water hurts while the head is
-- up, except for 10 s after a spawn.
--
-- THE PLACE. The original was started by a map's own script, at a place
-- written in it. Here the mode starts by itself -- kraken_start_delay
-- seconds after the first pirate is in -- and finds the place: where the
-- maps it was made for say (kraken_maps.lua, by the map's name), where
-- the settings say (kraken_x, kraken_y), or else by looking round the
-- pirates' tent for open water: the middle of the ring its tentacles
-- rise in is drawn 48 to 128 blocks from the tent, in the direction and
-- at the distance with the most sea around it, the head 12 blocks
-- behind, looking at the tent. A map with no sea at all still has a
-- kraken: it comes up through the ground, which a tentacle blasts as it
-- grows (so on land a tentacle starts at the surface, not at the map's
-- floor under it, and its catch is killed when he is pulled back down
-- to that surface).
--
-- THE BLOCKS. Everything the kraken is made of is in `owner`: a packed
-- cell (x + 512 y + 512*512 z) -> the tentacle, the head or the eye it
-- is part of. Nothing is built or taken at once: every block goes
-- through one queue, kraken_block_budget of them a tick (each is a
-- packet to everybody), so eight tentacles and a head being built are a
-- steady stream and never one long tick. A block is built with the
-- anonymous player's hand and colour (get_anon_pid, set_block_color,
-- block_action), one block_action a block as lib_map_layout found
-- clients need, never over a solid cell, and is taken no sooner than
-- MIN_AGE ticks after it was built (a client that gets both in one
-- frame handles them in the wrong order). The kraken's own building is
-- the server's (server_edit); the land it blasts is asked of
-- may_edit_block like any script's edit, so what a map protects stands.
--
-- WHO BROKE WHAT is seen where every removal ends, block_action_rm,
-- under lib_block_filter: the kraken's cells an action is about to
-- take, then those it took. Whom for is the pid of the action, or for
-- an effect's blast the one may_edit_block was asked for. What it means
-- is worked out at the next tick, not inside the removal, where the map
-- may not be touched.
--
-- THE SCOREBOARD, for a client with Teams and Scores
-- (lib_teams_and_scores, which comes with the mode): it lists the
-- pirates only, the kraken's team unlisted, and shows the fight -- the
-- pirates' team score is the damage dealt to the kraken, the score to
-- reach its whole health. A pirate's score is 1 a tentacle and 10 for
-- the kraken. All of it is asked only where the extension is loaded,
-- and no client is kept out for lacking it.
--
-- NOT PORTED: the admin commands that rewrote constants, the daylight
-- cycle, the territory the original moved in front of each player as a
-- health bar (the scoreboard is that now), the fake player "a tentacle"
-- in seat 31 (so no kill feed line for a tentacle, and a client without
-- Teams and Scores or Player Properties is shown no point for one), and
-- its changed weapons (a shotgun as a slow cannon, a rifle that breaks
-- a block a shot): the stock guns break blocks through the client's own
-- Block Action, which is all a tentacle or an eye needs.
local mod = init_mod();
local MAPS = require "kraken_maps";

getcfg("kraken_hardcore", false, "The harder kraken: its own phases, tougher and faster tentacles, eyes that take more hits.");
getcfg("kraken_start_delay", 20, "Seconds from the first pirate's arrival on a map to the kraken's.");
getcfg("kraken_trapped_secs", 40, "Seconds a pirate the kraken ate is out before it spits him out.");
getcfg("kraken_respawn", 15, "Seconds before a pirate who is down stands up by himself (a matey walking onto him does it at once).");
getcfg("kraken_water_damage", 25, "Damage a second to a pirate in the water while the kraken's head is up (a map with a water_damage of its own keeps its own).");
getcfg("kraken_regen", true, "Pirates slowly get health back above the water, and rounds for their guns now and then.");
getcfg("kraken_fast", false, "The pauses between phases cut to a second, as the original's FAST_RUN did.");
getcfg("kraken_end_delay", 5, "Seconds from the end of a game, won or lost, to the next map.");
getcfg("kraken_block_budget", 12, "Blocks the kraken builds or takes away in one tick at most.");
getcfg("kraken_arena", 32, "How far round the pirates' camp the tentacles 'of the arena' rise, on a map that names no arena.");
getcfg("kraken_x", 0, "Where the kraken's head rises, x (with kraken_y; 0: the mode finds a place).");
getcfg("kraken_y", 0, "Where the kraken's head rises, y.");
getcfg("kraken_team_name", "Kraken", "Name of the kraken's team (9 bytes at most).");
getcfg("kraken_pirates_name", "Pirates", "Name of the people's team (9 bytes at most).");

local PIRATES, KRAKEN = 1, 2;
local SEA = 63;                 -- the map's floor: the water
local DEEPEST = 61;             -- the lowest land the kraken breaks: under it is the engine's own floor
local MAP = 512;
local EYE_HEIGHT = 2.251;       -- a standing man's eye over his floor
local KILL_FALL = 4;            -- KillType, protocol.h: the world's own damage, which a peace lets through
local MIN_AGE = 3;              -- ticks a block stands before it is taken, and a cell stays empty before it is built again

-- the original's numbers
local GRAB_DAMAGE = 40;
local FALLING_BLOCK_DAMAGE = 100;
local FALLING_BLOCK_COUNT = 15;
local FALLING_BLOCK_START_DELAY = 2;
local NO_WATER_DAMAGE_TIME = 10;
local RADIUS = 2;               -- of a tentacle
local SPREAD = RADIUS / 2;      -- how far a section is from the one before
local FOLLOW_INTERVAL = 1.3;
local GROWTH_INTERVAL = 0.2;
local TURN = 2.5;               -- radians a second a tentacle turns at most
local REGEN_ONSET, REGEN_FREQUENCY, REGEN_AMOUNT = 2.0, 0.15, 3;
-- the original counted these in position updates, which a client sends
-- once a second: a health point every 4, rounds every 12.5
local REGEN_EVERY, REGEN_PLAYER_RATIO = 4, 7;
local RESTOCK_EVERY, RESTOCK_PLAYER_RATIO = 12.5, 12;
local RESTOCK_COUNT = {[0] = 5, [1] = 20, [2] = 2};   -- reserve rounds, by gun: rifle, smg, shotgun

local BLACK = {r = 20, g = 20, b = 35};
local BLOOD = {r = 120, g = 255, b = 120};
local ROCK = {r = 40, g = 45, b = 53};
local function rgb(n)
	return {r = math.floor(n / 65536), g = math.floor(n / 256) % 256, b = n % 256};
end
-- an eye: across (u), up (w), colour; the middle column first, as it opens
local EYE_OPEN = {
	{0, -1, rgb(0xC00000)}, {0, -2, rgb(0x400000)}, {0, -3, rgb(0xC00000)},
	{-1, -1, rgb(0xFF0000)}, {-1, -2, rgb(0xC00000)}, {-1, -3, rgb(0x800000)},
	{1, -1, rgb(0xFF0000)}, {1, -2, rgb(0xC00000)}, {1, -3, rgb(0xFFFFFF)},
};

local welcome_msg = {
	en = "KRAKEN: all hands are one crew against the beast. Break its tentacles block by block, then shoot its eyes. A matey who is down gets up when you walk onto him.",
};
local locked_msg = {
	en = "%(team) is the beast's own: no pirate sails under it. You are with the %(own).",
};
local soon_msg = {en = "The sea is too quiet, me hearties... %(secs) s and something rises."};
local rise_msg = {en = "Timber me shivers! A kraken is arising!"};
local heads_msg = {en = "Watch yer heads, duck and cover me hearties!"};
local ate_msg = {en = "The kraken ate you! You have to wait %(secs) seconds until it spits you out!"};
local spit_msg = {en = "The kraken spit you out! Help your mateys!"};
local down_msg = {en = "You're down! Yell to your mateys for help!"};
local lose_msg = {en = "ALL PLAYERS WERE EATEN! GAME OVER!"};
local win_msg = {en = "Arrrrrrrrrrr! You won and killed all krakens!"};

team_lock(KRAKEN, locked_msg);

--=============================== STATE ==============================--

local boss = nil;        -- the kraken, while there is one
local place = nil;       -- where it is on this map (choose_place)
local map_name = nil;    -- the map in play, as it was loaded
local over = false;      -- won or lost: nothing more until the next map
local rise_at = nil;     -- when the countdown ends
local empty_since = nil; -- when the last pirate was seen to be gone, in a fight
local killer = nil;      -- who killed the kraken
local faults = 0;

local owner = {};        -- packed cell -> what of the kraken it is part of
local born = {};         -- packed cell -> the tick it was built at
local ops, op_head, op_tail = {}, 1, 0;   -- the blocks to build and take, in order
local held = {};         -- those that wait for a tick of their own
local tick_no = 0;
local busy = false;      -- inside an edit of the mode's own
local asking = nil;      -- whom the removal being judged is for (may_edit_block)
local asked = false;
local struck = {};       -- the kraken's cells players broke since the last tick: {k, who}
local timers = {};       -- {at, fn}

local points = {};       -- pid -> his score
local trapped = {};      -- pid -> when the kraken spits him out
local lying = {};        -- pid -> {pos =, at =}: down, and when he stands up by himself
local grabbed_by = {};   -- pid -> the tentacle that holds him
local regenerating = {}; -- pid -> true between rounds; "done" once healed
local last_hit = {};     -- pid -> when he was last hurt
local spawned_at = {};   -- pid -> when he last spawned
local next_regen, next_restock, next_wet, next_mend = {}, {}, {}, {};

local function is_person(pid)
	return bot_is_bot == nil or not bot_is_bot(pid);
end

local function tell(pid, msg, args)
	if (is_person(pid)) then
		l10n_send_chat(pid, msg, args);
	end
end

local function is_pirate(pid)
	return is_connected(pid) and is_person(pid) and is_joined(pid) and get_team(pid) == PIRATES;
end

local function crew()
	local list = {};
	for pid in piditer(PID_BROADCAST) do
		if (is_pirate(pid)) then list[#list + 1] = pid; end
	end
	return list;
end

-- somebody a tentacle goes for, a rock falls on, a matey can be helped by
local function is_valid(pid)
	return is_pirate(pid) and is_alive(pid) and grabbed_by[pid] == nil and regenerating[pid] == nil;
end

local function pause(secs)
	return kraken_fast and 1 or secs;
end

local function after(secs, fn)
	timers[#timers + 1] = {at = get_time() + secs, fn = fn};
end

--============================== THE MAP =============================--

local function key(x, y, z)
	return x + 512 * y + 262144 * z;
end

local function cell(k)
	return {x = k % 512, y = math.floor(k / 512) % 512, z = math.floor(k / 262144)};
end

local function inside(x, y)
	return x >= 0 and y >= 0 and x < MAP and y < MAP;
end

-- the z of the ground at a column: its first solid voxel from the sky,
-- the sea (63) where there is none above it
local function ground(x, y)
	x, y = math.floor(x), math.floor(y);
	if (not inside(x, y)) then
		return SEA;
	end
	local p = {x = x, y = y, z = 0};
	for z = 0, SEA - 1 do
		p.z = z;
		if (is_solid(p)) then return z; end
	end
	return SEA;
end

-- open sea at a column: nothing on the map's floor
local function is_sea(x, y)
	x, y = math.floor(x), math.floor(y);
	return inside(x, y) and not is_solid({x = x, y = y, z = SEA - 1});
end

-- a name as the protocol holds it: 9 bytes, never a character cut in two
local function fit(name)
	name = string.sub(tostring(name), 1, 9);
	local i = #name;
	while (i > 1 and string.byte(name, i) >= 128 and string.byte(name, i) < 192) do
		i = i - 1;   -- back to the character's first byte
	end
	local lead = string.byte(name, i) or 0;
	local need = lead >= 240 and 3 or lead >= 224 and 2 or lead >= 192 and 1 or 0;
	if (#name - i < need) then
		name = string.sub(name, 1, i - 1);
	end
	return name;
end

local function name_teams()
	for team, want in pairs({[PIRATES] = kraken_pirates_name, [KRAKEN] = kraken_team_name}) do
		want = fit(want);
		if (want ~= "" and get_team_name(team) ~= want) then
			set_team_name(team, want);
		end
	end
end

--============================= THE BLOCKS ===========================--

local function push(op)
	op_tail = op_tail + 1;
	ops[op_tail] = op;
end

-- a cell is the kraken's from now, and built when its turn comes
local function claim(k, obj, color, force)
	owner[k] = obj;
	push({k = k, color = color, obj = obj, force = force});
end

-- a cell is the kraken's no more, and taken when its turn comes
local function release(k)
	owner[k] = nil;
	push({k = k});
end

-- land in the kraken's way: taken if the map lets a script take it
local function blast(k)
	push({k = k, terrain = true});
end

-- one edit of the mode's own, which its own look at every removal
-- (block_action_rm, below) is not to read as a pirate's
local function edit(as_server, p, type)
	local anon = get_anon_pid();
	busy = true;
	local ok, err;
	if (as_server) then
		ok, err = pcall(server_edit, block_action, p, type, anon);
	else
		ok, err = pcall(block_action, p, type, anon);
	end
	busy = false;
	if (not ok) then error(err, 0); end
end

-- One block of the queue. True if it cost a packet.
local function do_op(op, hand)
	local k = op.k;
	local p = cell(k);
	if (op.color ~= nil) then
		if (owner[k] ~= op.obj) then
			return false;   -- the kraken let go of it meanwhile
		end
		if (is_solid(p)) then
			if (not op.force) then
				return false;   -- never over a solid cell
			end
			-- another colour: taken now, built again once the clients
			-- have seen it gone
			edit(true, p, 1);
			born[k] = nil;
			held[#held + 1] = {k = k, color = op.color, obj = op.obj, at = tick_no + MIN_AGE};
			return true;
		end
		-- the hand's colour is said for every run of a colour, every
		-- tick, and never remembered longer: other scripts move it
		-- (map_layout/blocks.lua)
		if (hand.color ~= op.color) then
			set_block_color(get_anon_pid(), op.color);
			hand.color = op.color;
		end
		edit(true, p, 0);
		born[k] = tick_no;
		return true;
	end
	if (owner[k] ~= nil or not is_solid(p)) then
		return false;   -- the kraken's again, or gone already (it fell)
	end
	if (op.terrain) then
		if (p.z > DEEPEST) then return false; end
		edit(false, p, 1);
		return true;
	end
	if (born[k] ~= nil and tick_no - born[k] < MIN_AGE) then
		held[#held + 1] = {k = k, at = born[k] + MIN_AGE};
		return false;
	end
	edit(true, p, 1);
	born[k] = nil;
	return true;
end

local function run_ops()
	local left = math.max(1, math.floor(tonumber(kraken_block_budget) or 12));
	local hand = {};
	-- those whose tick has come, first
	if (#held > 0) then
		local wait = {};
		for _, op in ipairs(held) do
			if (op.at <= tick_no and left > 0) then
				if (do_op(op, hand)) then left = left - 1; end
			else
				wait[#wait + 1] = op;
			end
		end
		held = wait;
	end
	while (left > 0 and op_head <= op_tail) do
		local op = ops[op_head];
		ops[op_head] = nil;
		op_head = op_head + 1;
		if (do_op(op, hand)) then left = left - 1; end
	end
	if (op_head > op_tail) then
		op_head, op_tail = 1, 0;
	end
end

local function queue_empty()
	return op_head > op_tail and #held == 0;
end

-- the look and the sound of an explosion: a grenade fused to go off at
-- once, sent to the clients only, so it hurts nobody (lib_blast's way)
local function explode(pos)
	if (send_grenade ~= nil) then
		send_grenade(PID_BROADCAST, pos, {x = 0, y = 0, z = 0}, 0, get_anon_pid());
	end
end

--============================ HURTING PIRATES =======================--

local dealing = false;   -- the kraken's own damage, which the rules below let through

-- The kraken's damage is the world's (a fall's type, from himself): a
-- peace lets it through, and nobody is credited with the kill.
local function hurt(pid, amount, from)
	if (not is_alive(pid)) then
		return;
	end
	dealing = true;
	local ok, err;
	if (get_hp(pid) <= amount) then
		ok, err = pcall(kill, pid, KILL_FALL, pid);
	elseif (from ~= nil) then
		ok, err = pcall(damage_player_directional, pid, amount, from, KILL_FALL, pid);
	else
		ok, err = pcall(damage_player, pid, amount, KILL_FALL, pid);
	end
	dealing = false;
	if (not ok) then error(err, 0); end
end

-- What a hit on a pirate is worth, or nil for nothing. His own grenade
-- leaves him 1 HP; a fall costs nothing while a tentacle holds him or
-- while he is being mended; and the water (the map's own too) costs
-- nothing for 10 s after a spawn, since a man who went down in it
-- stands up in it.
local function judge(pid, hp, type, damager)
	if (dealing or hp <= 0 or not is_pirate(pid)) then
		return hp;
	end
	if (type == KILL_FALL) then
		if (grabbed_by[pid] ~= nil or regenerating[pid] ~= nil) then
			return nil;
		end
		if (spawned_at[pid] ~= nil and get_time() - spawned_at[pid] < NO_WATER_DAMAGE_TIME
		    and is_wading ~= nil and is_wading(pid)) then
			return nil;
		end
	elseif (damager == pid and hp >= get_hp(pid)) then
		hp = get_hp(pid) - 1;
		if (hp <= 0) then return nil; end
	end
	last_hit[pid] = get_time();
	return hp;
end

function mod.damage_player(pid, hp, type, damager)
	hp = judge(pid, hp, type, damager);
	if (hp == nil) then return; end
	return mod.next.damage_player(pid, hp, type, damager);
end

function mod.damage_player_directional(pid, hp, pos, type, damager)
	hp = judge(pid, hp, type, damager);
	if (hp == nil) then return; end
	return mod.next.damage_player_directional(pid, hp, pos, type, damager);
end

--============================= THE SCORE ============================--

local function show_fight()
	if (scores_set_team == nil) then
		return;
	end
	if (boss ~= nil) then
		scores_set_target(boss.max_hp);
		scores_set_team(PIRATES, math.floor(boss.max_hp - boss.hp + 0.5));
	else
		scores_set_target(0);
		scores_set_team(PIRATES, 0);
	end
	scores_set_team(KRAKEN, 0);
end

local function score(pid, n)
	if (pid == nil or not is_pirate(pid)) then
		return;
	end
	points[pid] = (points[pid] or 0) + n;
	if (scores_set_player ~= nil) then
		scores_set_player(pid, points[pid]);
	end
end

--============================= TENTACLES ============================--

local function tentacle_tip(t)
	local s = t.sections[#t.sections];
	return s or t.origin;
end

-- nearest to where it rises; one no tentacle follows before one that is
-- followed (the original's test, as it was)
local function find_target(t)
	local best, best_dist, best_followed;
	for _, pid in ipairs(crew()) do
		if (is_valid(pid)) then
			local p = get_position(pid);
			local o = t.origin;
			local dist = math.sqrt((p.x - o.x)^2 + (p.y - o.y)^2 + (p.z - o.z)^2);
			local followed = false;
			for _, other in ipairs(boss.tentacles) do
				if (other.follow == pid) then followed = true; end
			end
			if (best == nil or dist < best_dist or (best_followed and not followed)) then
				best, best_dist, best_followed = pid, dist, followed;
			end
		end
	end
	t.follow = best;
end

-- the direction turned toward where it aims, TURN radians a second
local function turn(t, dt)
	local a, d = t.aim, t.dir;
	if (a == nil) then
		return;
	end
	local dot = math.max(-1, math.min(1, d.x * a.x + d.y * a.y + d.z * a.z));
	local angle = math.acos(dot);
	local step = TURN * dt;
	if (angle <= step or angle < 1e-4) then
		d.x, d.y, d.z = a.x, a.y, a.z;
		return;
	end
	local sin = math.sin(angle);
	if (sin < 1e-3) then
		-- straight behind: any way round will do, so sideways
		d.x, d.y, d.z = d.x + 0.1, d.y + 0.1, d.z;
	else
		local f, g = math.sin(angle - step) / sin, math.sin(step) / sin;
		d.x, d.y, d.z = d.x * f + a.x * g, d.y * f + a.y * g, d.z * f + a.z * g;
	end
	local len = math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z);
	d.x, d.y, d.z = d.x / len, d.y / len, d.z / len;
end

local function let_go(t)
	if (t.grabbed ~= nil) then
		grabbed_by[t.grabbed] = nil;
		t.grabbed = nil;
	end
end

local function tentacle_die(t)
	t.follow, t.aim = nil, nil;
	let_go(t);
	t.growth_timer = 0.66;
	t.growth_interval = t.initial_interval / (2.0 + math.max(#t.sections / 140.0, 1.0));
	t.growing, t.withdraw, t.dying = false, true, true;
end

local function drop_cell(t, k)
	if (owner[k] == t) then
		release(k);
	end
	if (t.cells[k]) then
		t.cells[k] = nil;
		t.n = t.n - 1;
	end
end

-- One more section at the tip. Returns the new tip.
local function grow(t, tip)
	tip = {x = tip.x, y = tip.y, z = tip.z};
	if (#t.sections > 0) then
		tip.x, tip.y, tip.z = tip.x + t.dir.x * SPREAD, tip.y + t.dir.y * SPREAD, tip.z + t.dir.z * SPREAD;
	end
	-- out of the water first, for a man who swims
	if (tip.z > 60 and t.n < 20 and t.follow ~= nil and get_position(t.follow).z >= 62) then
		tip.z = 60;
	end
	local ix, iy, iz = math.floor(tip.x), math.floor(tip.y), math.floor(tip.z);
	local cells, in_the_way = {}, 0;
	local p = {};
	for dz = 0, 1 do
		for dy = 0, 1 do
			for dx = 0, 1 do
				local x, y, z = ix + dx, iy + dy, iz + dz;
				if (inside(x, y) and z >= 0 and z < SEA) then
					local k = key(x, y, z);
					if (owner[k] ~= t) then
						p.x, p.y, p.z = x, y, z;
						if (not is_solid(p)) then
							if (owner[k] == nil) then
								claim(k, t, BLACK);
								t.cells[k] = true;
								t.n = t.n + 1;
								cells[#cells + 1] = k;
							end
						elseif (owner[k] == nil) then
							in_the_way = in_the_way + 1;
						end
					end
				end
			end
		end
	end
	if (in_the_way >= RADIUS) then
		-- through land: what is round the section goes, with a bang
		for dz = -1, 2 do
			for dy = -1, 2 do
				for dx = -1, 2 do
					local x, y, z = ix + dx, iy + dy, iz + dz;
					if (dx * dx + dy * dy + dz * dz >= RADIUS * RADIUS and inside(x, y) and z >= 0 and z <= DEEPEST) then
						local k = key(x, y, z);
						p.x, p.y, p.z = x, y, z;
						if (owner[k] == nil and is_solid(p)) then blast(k); end
					end
				end
			end
		end
		explode(tip);
	end
	for _, pid in ipairs(crew()) do
		if (is_valid(pid)) then
			local at = get_position(pid);
			local reach = RADIUS * 0.75;
			if (math.abs(at.x - tip.x) < reach and math.abs(at.y - tip.y) < reach and math.abs(at.z - tip.z) < reach) then
				t.follow, t.aim = nil, nil;
				t.growth_timer = 0.4;
				t.growing, t.withdraw = false, true;
				t.grabbed = pid;
				grabbed_by[pid] = t;
				set_position(pid, {x = tip.x, y = tip.y, z = tip.z - 1});
				hurt(pid, GRAB_DAMAGE, boss.origin);
				break;
			end
		end
	end
	tip.cells = cells;
	t.sections[#t.sections + 1] = tip;
	return tip;
end

local function tentacle_think(t, dt)
	local tip = tentacle_tip(t);

	t.follow_timer = t.follow_timer - dt;
	if (t.follow ~= nil and not is_valid(t.follow)) then
		find_target(t);
		if (t.follow == nil) then
			t.growth_timer = 0.66;
			t.growing, t.withdraw = false, true;
		end
	elseif (t.follow == nil and t.growing and t.follow_timer <= 0) then
		-- born with nobody to go for (every pirate down, held or eaten):
		-- it looks again until somebody stands up. Found once, as the
		-- original did, it waited for good, grew nothing, never died, and
		-- its phase never ended ("stuck: /next once nothing appears").
		-- The wait has an end: one down stands up in kraken_respawn, all
		-- eaten lose the game, all gone call it off.
		t.follow_timer = FOLLOW_INTERVAL;
		find_target(t);
	elseif (t.follow ~= nil and t.follow_timer <= 0) then
		t.follow_timer = FOLLOW_INTERVAL;
		local at = get_position(t.follow);
		local dx, dy, dz = at.x - tip.x, at.y - tip.y, at.z - tip.z;
		local len = math.sqrt(dx * dx + dy * dy + dz * dz);
		if (len > 1e-6) then
			t.aim = {x = dx / len, y = dy / len, z = dz / len};
		end
	end
	turn(t, dt);

	t.growth_timer = t.growth_timer - dt;
	if (t.growth_timer <= 0) then
		t.growth_timer = t.growth_interval;
		if (t.growing and t.follow ~= nil) then
			tip = grow(t, tip);
		elseif (t.withdraw) then
			local s = table.remove(t.sections);
			if (s ~= nil) then
				tip = s;
				for _, k in ipairs(s.cells) do drop_cell(t, k); end
			else
				for k in pairs(t.cells) do
					if (owner[k] == t) then release(k); end
				end
				t.cells, t.n = {}, 0;
				t.dead = true;
				let_go(t);
				if (t.on_removed ~= nil) then t.on_removed(t); end
				return;
			end
		end
	end

	local pid = t.grabbed;
	if (pid ~= nil) then
		if (not is_connected(pid) or not is_alive(pid)) then
			let_go(t);
		else
			set_position(pid, {x = tip.x, y = tip.y, z = tip.z - 1});
			-- all the way back where it rose: under
			if (tip.z >= t.origin.z) then
				hurt(pid, math.huge);
			end
		end
	end
end

-- it breaks where it was hit: that place, and everything from there to
-- the tip, and a section more
local function fracture(t, x, y, z)
	local p = {};
	for dz = -1, 1 do
		for dy = -1, 1 do
			for dx = -1, 1 do
				local u, v, w = x + dx, y + dy, z + dz;
				if (inside(u, v) and w >= 0 and w < SEA) then
					local k = key(u, v, w);
					p.x, p.y, p.z = u, v, w;
					if (owner[k] == t or t.cells[k]) then
						drop_cell(t, k);
					elseif (owner[k] == nil and w <= DEEPEST and is_solid(p)) then
						blast(k);
					end
				end
			end
		end
	end
	local found = false;
	while (#t.sections > 0) do
		local s = table.remove(t.sections);
		for _, k in ipairs(s.cells) do drop_cell(t, k); end
		if (found) then break; end
		local i, j, l = math.floor(s.x), math.floor(s.y), math.floor(s.z);
		found = math.abs(x - i) <= RADIUS and math.abs(y - j) <= RADIUS and math.abs(z - l) <= RADIUS;
	end
end

-- A block of it was broken, for `who`. True if that killed it.
local function tentacle_struck(t, k, who)
	if (owner[k] == t) then owner[k] = nil; end
	if (t.cells[k]) then
		t.cells[k] = nil;
		t.n = t.n - 1;
	end
	if (t.dying or t.dead) then
		return false;
	end
	local c = cell(k);
	local total = 0;
	local d = t.destroyed;
	for i = 1, #d, 3 do
		local dist = math.sqrt((c.x - d[i])^2 + (c.y - d[i + 1])^2 + (c.z - d[i + 2])^2);
		total = total + (dist >= 1 and 1 / dist or 1);
		if (total > t.max_hp) then
			fracture(t, c.x, c.y, c.z);
			t.last = nil;
			tentacle_die(t);
			if (t.on_death ~= nil) then t.on_death(t); end
			score(who, 1);
			return true;
		end
	end
	-- the one broken before is put back, bleeding
	if (t.last ~= nil and owner[t.last] == nil) then
		claim(t.last, t, BLOOD);
		if (not t.cells[t.last]) then
			t.cells[t.last] = true;
			t.n = t.n + 1;
		end
	end
	t.last = k;
	d[#d + 1], d[#d + 2], d[#d + 3] = c.x, c.y, c.z;
	return false;
end

local function new_tentacle(x, y)
	x, y = math.max(2, math.min(MAP - 3, x)), math.max(2, math.min(MAP - 3, y));
	local t = {
		kind = "tentacle",
		origin = {x = x, y = y, z = ground(x, y)},
		dir = {x = 0, y = 0, z = -1},
		sections = {}, cells = {}, n = 0, destroyed = {},
		follow_timer = FOLLOW_INTERVAL,
		initial_interval = GROWTH_INTERVAL,
		growth_interval = GROWTH_INTERVAL,
		growth_timer = GROWTH_INTERVAL,
		growing = true, withdraw = false, dead = false, dying = false,
	};
	boss.tentacles[#boss.tentacles + 1] = t;
	find_target(t);
	return t;
end

--=============================== EYES ===============================--

local function eye_cell(e, i)
	local c = EYE_OPEN[i];
	local x = e.x + (c[1] + e.shift) * e.rx;
	local y = e.y + (c[1] + e.shift) * e.ry;
	return key(x, y, e.z + c[2]), x, y, e.z + c[2];
end

local function eye_cells(e)
	local list = {};
	for i = 1, #EYE_OPEN do
		local k, x, y, z = eye_cell(e, i);
		if (inside(x, y) and z >= 0 and z < SEA) then list[#list + 1] = {k = k, i = i}; end
	end
	return list;
end

-- its nine blocks in their colours (a scar where it was hit)
local function eye_open(e)
	if (e.dead or boss == nil or boss.eyes_of ~= e.head) then
		return;
	end
	e.closed, e.born = false, true;
	for _, c in ipairs(eye_cells(e)) do
		claim(c.k, e, e.colors[c.i], true);
	end
end

local function eye_black(e)
	if (boss == nil or boss.eyes_of ~= e.head) then
		return;
	end
	for _, c in ipairs(eye_cells(e)) do
		if (owner[c.k] == e or owner[c.k] == e.head) then
			claim(c.k, owner[c.k], BLACK, true);
		end
	end
end

-- shut at once (and unbreakable), black half a second later
local function eye_close(e)
	e.closed = true;
	after(0.5, function() eye_black(e); end);
end

local function eye_pain(e)
	if (e.dead or not e.born) then
		return;
	end
	eye_close(e);
	local secs = pause(8.0);
	after(secs, function() eye_open(e); end);
	e.look_timer = secs + e.look_min;
end

-- a block to the side and back, now and then
local function eye_think(e, dt)
	if (e.dead or e.closed or not e.born) then
		return;
	end
	e.look_timer = e.look_timer - dt;
	if (e.look_timer > 0) then
		return;
	end
	e.look_timer = e.look_min + math.random() * (e.look_max - e.look_min);
	local shift = e.shift + (math.random(2) == 1 and 1 or -1);
	if (math.abs(shift) >= 2) then
		return;
	end
	-- where it was is the head's again
	for _, c in ipairs(eye_cells(e)) do
		if (owner[c.k] == e) then claim(c.k, e.head, BLACK, true); end
	end
	e.shift = shift;
	eye_open(e);
end

local function eye_struck(e, k, who)
	if (e.dead or e.closed or owner[k] ~= e) then
		return;
	end
	local c = cell(k);
	explode({x = c.x + 0.5, y = c.y + 0.5, z = c.z + 0.5});
	claim(k, e, BLOOD);
	e.hits = e.hits - 1;
	if (e.hits > 0) then
		for _, ec in ipairs(eye_cells(e)) do
			if (ec.k == k) then e.colors[ec.i] = BLOOD; end
		end
		eye_pain(e);
	else
		eye_close(e);
		e.dead = true;
		-- what it was made of is head now, and goes with it
		for _, ec in ipairs(eye_cells(e)) do
			if (owner[ec.k] == e) then
				owner[ec.k] = e.head;
				e.head.cells[#e.head.cells + 1] = ec.k;
			end
		end
	end
	if (e.on_hit ~= nil) then e.on_hit(e, who); end
end

--============================= THE KRAKEN ===========================--

local function hit(value)
	boss.hp = math.max(boss.hp - value, 0);
	show_fight();
end

-- The head's layers, bottom first, each a list of {u, v}: u across, v
-- toward where it looks. The original's two shapes, number for number.
local function disc(rr, off, min_rr)
	local list = {};
	local r0, r1 = math.floor(-rr / 2) + 1, math.floor(rr / 2);
	for u = r0, r1 do
		for v = r0, r1 do
			local d = u * u + v * v;
			if (d <= rr and (min_rr <= 0 or d >= min_rr)) then
				list[#list + 1] = {u, v + off};
			end
		end
	end
	return list;
end

local function squid_head()
	local h = {};
	for i = 37, 7, -2 do h[#h + 1] = disc(i, 0, i - 15); end
	return h;
end

local function squid_head_large()
	local h = {};
	for i = 42, 4, -2 do
		h[#h + 1] = disc(math.floor(i ^ 1.3), math.floor(math.sqrt(i)), i + 10);
	end
	return h;
end

-- A head at (x, y), looking along f: every cell of it that is air is the
-- kraken's and built, bottom up. Land in it stays land.
local function create_head(layers, x, y)
	local f = place.face;
	local rx, ry = f.y, -f.x;
	local head = {kind = "head", cells = {}, x = x, y = y, z = ground(x, y)};
	local p = {};
	for n, layer in ipairs(layers) do
		local z = head.z - (n - 1);
		if (z >= 0 and z < SEA) then
			for _, c in ipairs(layer) do
				local cx, cy = x + c[1] * rx + c[2] * f.x, y + c[1] * ry + c[2] * f.y;
				if (inside(cx, cy)) then
					local k = key(cx, cy, z);
					p.x, p.y, p.z = cx, cy, z;
					if (owner[k] == nil and not is_solid(p)) then
						claim(k, head, BLACK);
						head.cells[#head.cells + 1] = k;
					end
				end
			end
		end
	end
	boss.head = head;
	boss.eyes_of = head;
	boss.origin = {x = x + 0.5, y = y + 0.5, z = head.z};
	return head;
end

-- an eye on the head: `forward` blocks in front of its middle, `up`
-- over its foot
local function new_eye(head, forward, up, hits)
	local f = place.face;
	local e = {
		kind = "eye", head = head,
		x = head.x + forward * f.x, y = head.y + forward * f.y, z = head.z + up,
		rx = f.y, ry = -f.x,
		shift = 0, hits = hits, colors = {},
		look_min = 0.8, look_max = 2.5, look_timer = 2.5,
		closed = true, born = false, dead = false,
	};
	for i, c in ipairs(EYE_OPEN) do e.colors[i] = c[3]; end
	boss.eyes[#boss.eyes + 1] = e;
	return e;
end

-- the head comes down, top first, among explosions; `then` when the
-- last of it is gone
local function remove_head(then_fn)
	local head = boss.head;
	if (head ~= nil) then
		table.sort(head.cells);
		for _, k in ipairs(head.cells) do
			if (owner[k] == head) then release(k); end
		end
		local left = 10;
		local function bang()
			if (boss == nil or left <= 0) then return; end
			left = left - 1;
			explode({x = head.x + math.random() * 10 - 5, y = head.y + math.random() * 10 - 5,
				z = head.z - math.random() * 15});
			after(0.3 + math.random() * 0.5, bang);
		end
		bang();
	end
	boss.head = nil;
	boss.sinking = then_fn or true;
end

local function kraken_die(who)
	boss.dead = true;
	boss.wave = boss.wave + 1;
	killer = who;
	remove_head(boss.on_removed);
	for _, t in ipairs(boss.tentacles) do
		tentacle_die(t);
	end
	if (boss.on_death ~= nil) then boss.on_death(); end
end

local function kraken_think(dt)
	for _, e in ipairs(boss.eyes) do eye_think(e, dt); end
	local died = false;
	for _, t in ipairs(boss.tentacles) do
		tentacle_think(t, dt);
		-- its catch may have been the last pirate out of the kraken
		if (boss == nil) then return; end
		died = died or t.dead;
	end
	if (died) then
		local alive = {};
		for _, t in ipairs(boss.tentacles) do
			if (not t.dead) then alive[#alive + 1] = t; end
		end
		boss.tentacles = alive;
		if (#alive == 0 and boss.on_last_tentacle_death ~= nil) then
			boss.on_last_tentacle_death();
		end
	end
	-- the head taken away to the last block
	if (boss ~= nil and boss.sinking ~= nil and queue_empty()) then
		local then_fn = boss.sinking;
		boss.sinking = nil;
		if (type(then_fn) == "function") then then_fn(); end
	end
end

-- what the pirates broke since the last tick
local function read_struck()
	asking, asked = nil, false;
	if (#struck == 0) then
		return;
	end
	local list = struck;
	struck = {};
	for _, s in ipairs(list) do
		local o = owner[s.k];
		if (boss ~= nil and o ~= nil) then
			if (o.kind == "tentacle") then
				tentacle_struck(o, s.k, s.who);
			elseif (o.kind == "eye") then
				eye_struck(o, s.k, s.who);
				local alive = {};
				for _, e in ipairs(boss.eyes) do
					if (not e.dead) then alive[#alive + 1] = e; end
				end
				if (#alive < #boss.eyes) then
					boss.eyes = alive;
					if (#alive == 0) then
						score(s.who, 10);
						kraken_die(s.who);
					end
				end
			end
		elseif (o ~= nil) then
			owner[s.k] = nil;
		end
	end
end

--============================ FALLING BLOCKS ========================--

local function fall_eta(height)
	return 2.0 * (math.max(0, height) / 64.0) ^ 0.75;
end

local function rock_lands(x, y, z, size)
	if (over) then
		return;
	end
	-- the ground went meanwhile: it falls on
	local now_z = ground(x, y);
	if (now_z > z) then
		after(fall_eta(now_z - z), function() rock_lands(x, y, now_z, size); end);
		return;
	end
	local s = size + 3.0;
	for _, pid in ipairs(crew()) do
		if (is_alive(pid)) then
			local p = get_position(pid);
			if (not (p.x < x - 1.5 or p.x > x - 1.5 + s or p.y < y - 1.5 or p.y > y - 1.5 + s
			    or p.z < z - 5.0 or p.z > z + 1.0)) then
				hurt(pid, FALLING_BLOCK_DAMAGE, {x = x + 0.5, y = y + 0.5, z = z});
			end
		end
	end
	local half = math.ceil(size / 2);
	local p = {};
	for u = x - half, x - half + size - 1 do
		for v = y - half, y - half + size - 1 do
			for w = z - 1, z do
				p.x, p.y, p.z = u, v, w;
				if (inside(u, v) and w >= 0 and w <= DEEPEST and owner[key(u, v, w)] == nil and is_solid(p)) then
					blast(key(u, v, w));
				end
			end
		end
	end
	explode({x = x, y = y, z = z});
end

-- A cluster built at the top of the sky, then one block of it taken: the
-- rest hangs on nothing, and every client drops it.
local function falling_block(x, y, size, height)
	local rock = {kind = "rock"};
	local half = math.ceil(size / 2);
	local cells = {};
	local p = {};
	for u = x - half, x - half + size - 1 do
		for v = y - half, y - half + size - 1 do
			for w = 0, height - 1 do
				p.x, p.y, p.z = u, v, w;
				if (inside(u, v) and owner[key(u, v, w)] == nil and not is_solid(p)) then
					claim(key(u, v, w), rock, ROCK);
					cells[#cells + 1] = key(u, v, w);
				end
			end
		end
	end
	after(0.25, function()
		for _, k in ipairs(cells) do
			if (owner[k] == rock) then release(k); end
		end
	end);
	local z = ground(x, y);
	after(fall_eta(z), function() rock_lands(x, y, z, size); end);
end

local function falling_blocks_cycle()
	if (boss == nil) then
		return;
	end
	local alive = {};
	for _, pid in ipairs(crew()) do
		if (is_valid(pid)) then alive[#alive + 1] = pid; end
	end
	if (#alive == 0) then
		return;
	end
	local p = get_position(alive[math.random(#alive)]);
	falling_block(math.floor(p.x), math.floor(p.y), math.random(2, 3), 2);
end

local function falling_blocks_start()
	l10n_send_chat(PID_BROADCAST, heads_msg);
	for i = 0, FALLING_BLOCK_COUNT - 1 do
		after(i * 0.4 + FALLING_BLOCK_START_DELAY, falling_blocks_cycle);
	end
end

--============================== THE CREW ============================--

local function stand_up(pid, pos)
	lying[pid], trapped[pid] = nil, nil;
	spawn_player(pid, pos);
end

local function spit_out(pid)
	trapped[pid] = nil;
	if (is_pirate(pid) and not is_alive(pid)) then
		stand_up(pid, get_spawn_position(pid));
		tell(pid, spit_msg);
	end
end

-- between rounds: the eaten are spat out, the dead stand up where they
-- lie, the living are healed
local function regenerate_players()
	local now = get_time();
	for _, pid in ipairs(crew()) do
		if (trapped[pid] ~= nil) then spit_out(pid); end
		last_hit[pid] = now;
		regenerating[pid] = true;
		if (not is_alive(pid)) then
			stand_up(pid, lying[pid] ~= nil and lying[pid].pos or get_spawn_position(pid));
		end
	end
end

local function round_start()
	regenerating = {};
end

local finish;

-- every pirate in the kraken at once
local function check_eaten()
	if (boss == nil or over) then
		return;
	end
	local n, eaten = 0, 0;
	for _, pid in ipairs(crew()) do
		n = n + 1;
		if (trapped[pid] ~= nil) then eaten = eaten + 1; end
	end
	if (n > 0 and eaten >= n) then
		l10n_send_chat(PID_BROADCAST, lose_msg);
		finish(false);
	end
end

function mod.after.kill(pid, ktype, by)
	if (not is_connected(pid) or not is_person(pid) or get_team(pid) ~= PIRATES) then
		return;
	end
	local t = grabbed_by[pid];
	if (t ~= nil) then
		t.grabbed = nil;
		grabbed_by[pid] = nil;
	end
	regenerating[pid] = nil;
	local pos = get_position(pid);
	local now = get_time();
	if (ktype ~= nil and ktype >= 5) then
		-- another team or another gun, not a death of the game's: back
		-- at the camp at once
		lying[pid] = {at = now + 1};
	elseif (boss ~= nil and not boss.dead and boss.head ~= nil and pos.z >= 61) then
		lying[pid] = nil;
		trapped[pid] = now + kraken_trapped_secs;
		tell(pid, ate_msg, {secs = kraken_trapped_secs});
		check_eaten();
	elseif (trapped[pid] == nil) then
		lying[pid] = {pos = boss ~= nil and pos or nil, at = now + kraken_respawn};
		if (boss ~= nil) then tell(pid, down_msg); end
	end
end

-- the core's own respawn is off for a pirate (the clk it wants is not
-- in seconds; 0 is the one value that is safe): the mode puts him back
function mod.get_spawn_time(pid)
	if (is_person(pid) and get_team(pid) == PIRATES) then
		return 0;
	end
	return mod.next.get_spawn_time(pid);
end

function mod.after.spawn_player(pid)
	if (is_person(pid)) then
		spawned_at[pid] = get_time();
		lying[pid], trapped[pid] = nil, nil;
	end
end

-- the dead: up when a matey walks onto them, when their time has come,
-- or when the kraken spits them out
local function look_after_the_dead(now)
	for pid, at in pairs(trapped) do
		if (not is_pirate(pid) or is_alive(pid)) then
			trapped[pid] = nil;
		elseif (now >= at) then
			spit_out(pid);
		end
	end
	local mates;
	for pid, l in pairs(lying) do
		if (not is_pirate(pid) or is_alive(pid)) then
			lying[pid] = nil;
		elseif (now >= l.at) then
			stand_up(pid, l.pos or get_spawn_position(pid));
		elseif (boss ~= nil and l.pos ~= nil) then
			mates = mates or crew();
			for _, m in ipairs(mates) do
				if (m ~= pid and is_alive(m) and grabbed_by[m] == nil) then
					local p = get_position(m);
					if (math.abs(p.x - l.pos.x) < 3 and math.abs(p.y - l.pos.y) < 3 and math.abs(p.z - l.pos.z) < 3) then
						stand_up(pid, l.pos);
						break;
					end
				end
			end
		end
	end
end

-- health and rounds, by the second
local function look_after_the_living(now)
	local list = crew();
	local n = #list;
	local head_up = boss ~= nil and not boss.dead and boss.head ~= nil;
	local own_water = get_map_meta ~= nil and get_map_meta().water_damage ~= nil;
	for _, pid in ipairs(list) do
		if (is_alive(pid)) then
			-- between rounds: 3 health every 0.15 s, 2 s after the last hit
			if (regenerating[pid] == true and now >= (next_mend[pid] or 0)) then
				next_mend[pid] = now + REGEN_FREQUENCY;
				if (now - (last_hit[pid] or 0) >= REGEN_ONSET) then
					if (get_hp(pid) < 100 - REGEN_AMOUNT) then
						set_hp(pid, get_hp(pid) + REGEN_AMOUNT);
					else
						restock(pid);
						regenerating[pid] = "done";
					end
				end
			end
			if (kraken_regen) then
				if (get_position(pid).z < 61 and get_hp(pid) < 100) then
					if (next_regen[pid] == nil) then
						next_regen[pid] = now + REGEN_EVERY * math.max(1, n / REGEN_PLAYER_RATIO);
					elseif (now >= next_regen[pid]) then
						next_regen[pid] = nil;
						set_hp(pid, get_hp(pid) + 1);
					end
				else
					next_regen[pid] = nil;
				end
				if (next_restock[pid] == nil) then
					next_restock[pid] = now + RESTOCK_EVERY * math.max(1, n / RESTOCK_PLAYER_RATIO);
				elseif (now >= next_restock[pid]) then
					next_restock[pid] = nil;
					local more = RESTOCK_COUNT[get_gun(pid)];
					if (more ~= nil and get_reserve_ammo ~= nil) then
						set_ammo(pid, get_mag_ammo(pid), math.min(255, get_reserve_ammo(pid) + more));
					end
				end
			end
			-- the water, while the head is up (a map with its own rule keeps it)
			if (head_up and not own_water and kraken_water_damage > 0 and is_wading ~= nil
			    and not is_airborne(pid) and is_wading(pid)
			    and now - (spawned_at[pid] or 0) >= NO_WATER_DAMAGE_TIME) then
				if (next_wet[pid] == nil or now >= next_wet[pid]) then
					next_wet[pid] = (next_wet[pid] or now) + 1;
					hurt(pid, kraken_water_damage);
				end
			else
				next_wet[pid] = nil;
			end
		end
	end
end

--============================== THE PLACE ===========================--

local function entry_of_map()
	if (map_name == nil) then
		return nil;
	end
	local base = string.lower(string.gsub(string.match(map_name, "([^/]+)$") or map_name, "%.vxl$", ""));
	for _, m in ipairs(MAPS) do
		if (string.lower(m.name) == base) then return m; end
	end
end

-- the axis nearest to a direction
local function axis(dx, dy)
	if (math.abs(dx) >= math.abs(dy)) then
		return {x = dx < 0 and -1 or 1, y = 0};
	end
	return {x = 0, y = dy < 0 and -1 or 1};
end

local function tent()
	local t = get_tentloc ~= nil and get_tentloc()[PIRATES] or nil;
	if (t == nil or t.x ~= t.x or math.abs(t.x) == math.huge) then
		return {x = MAP / 2, y = MAP / 2};
	end
	return {x = t.x, y = t.y};
end

-- how much of what is round a point is sea, 0 to 1
local function sea_round(x, y)
	local wet, all = 0, 0;
	for dy = -24, 24, 6 do
		for dx = -24, 24, 6 do
			if (dx * dx + dy * dy <= 24 * 24) then
				all = all + 1;
				if (is_sea(x + dx, y + dy)) then wet = wet + 1; end
			end
		end
	end
	return wet / all;
end

local RING_BACK = 12;        -- the ring's middle, in front of the first head
local LAST_HEAD_BACK = 24;   -- the last head, behind the first
local DISTANCES = {48, 56, 64, 72, 80, 96, 112, 128};

-- A place of the mode's own finding: the ring's middle where there is
-- the most sea round it, at a fair distance from the camp; on a map
-- with no sea, 64 blocks from the camp toward the middle of the map.
local function find_place(camp)
	local best, best_score;
	local to_mid = math.atan2(MAP / 2 - camp.y, MAP / 2 - camp.x);
	for _, d in ipairs(DISTANCES) do
		for a = 0, 23 do
			local angle = to_mid + a * math.pi / 12;
			local rx, ry = math.floor(camp.x + d * math.cos(angle)), math.floor(camp.y + d * math.sin(angle));
			local t = axis(camp.x - rx, camp.y - ry);
			local hx, hy = rx - RING_BACK * t.x, ry - RING_BACK * t.y;
			local lx, ly = hx - LAST_HEAD_BACK * t.x, hy - LAST_HEAD_BACK * t.y;
			if (rx >= 40 and ry >= 40 and rx < MAP - 40 and ry < MAP - 40
			    and lx >= 16 and ly >= 16 and lx < MAP - 16 and ly < MAP - 16) then
				local s = sea_round(rx, ry) + (is_sea(hx, hy) and 0.25 or 0)
					- math.abs(d - 64) / 1000 - math.min(a, 24 - a) / 10000;
				if (best == nil or s > best_score) then
					best_score = s;
					best = {x = hx, y = hy, face = t, toward = t, sea = sea_round(rx, ry)};
				end
			end
		end
	end
	if (best == nil) then
		local t = axis(camp.x - MAP / 2, camp.y - MAP / 2);
		best = {x = MAP / 2, y = MAP / 2, face = t, toward = t, sea = 0};
	end
	return best;
end

-- Where the kraken is on this map: the first head's column, where head
-- and eyes look (face), where the tentacles' ring and the pirates are
-- from it (toward), and the arena.
local function choose_place()
	local camp = tent();
	local m = entry_of_map();
	local p;
	local x, y = math.floor(tonumber(kraken_x) or 0), math.floor(tonumber(kraken_y) or 0);
	if (x > 0 and y > 0) then
		local t = axis(camp.x - x, camp.y - y);
		p = {x = math.min(MAP - 17, math.max(16, x)), y = math.min(MAP - 17, math.max(16, y)),
			face = t, toward = t, from = "settings"};
	elseif (m ~= nil) then
		-- the original's sum: start_kraken(x, y) is y + 32 for the ring,
		-- and 12 less for the head
		local face = {x = 0, y = 1};
		if (m.rotate_x) then face = {x = 1, y = 0}; end
		if (m.flip) then face = {x = 0 - face.x, y = 0 - face.y}; end
		p = {x = m.x, y = m.y + 20, face = face, toward = {x = 0, y = 1}, from = m.name};
	else
		p = find_place(camp);
		p.from = "found";
	end
	p.ring = {x = p.x + RING_BACK * p.toward.x, y = p.y + RING_BACK * p.toward.y};
	p.last = {x = p.x - LAST_HEAD_BACK * p.toward.x, y = p.y - LAST_HEAD_BACK * p.toward.y};
	if (m ~= nil and m.arena ~= nil) then
		local a = m.arena;
		p.arena = {x = math.floor((a[1] + a[3]) / 2), y = math.floor((a[2] + a[4]) / 2),
			r = math.min(a[3] - a[1], a[4] - a[2]) / 2};
	else
		p.arena = {x = camp.x, y = camp.y, r = math.max(8, tonumber(kraken_arena) or 32)};
	end
	return p;
end

-- a place in the ring: 12 to 32 blocks from its middle, on the pirates' side
local function randring()
	local r, a = 12 + math.random() * 20, math.random() * math.pi;
	local t = place.toward;
	local sx, sy = t.y, -t.x;
	return math.floor(place.ring.x + r * (math.cos(a) * sx + math.sin(a) * t.x)),
		math.floor(place.ring.y + r * (math.cos(a) * sy + math.sin(a) * t.y));
end

local function randring_arena()
	local ar = place.arena;
	local r, a = ar.r * (1 + math.random() * 0.2), math.random() * 2 * math.pi;
	return math.floor(ar.x + r * math.cos(a)), math.floor(ar.y + r * math.sin(a));
end

-- The camp of a map the mode knows: the tent at its first spawn, or, for
-- a map that names none, on land in front of the kraken.
local function land_near(x, y)
	for r = 0, 48, 4 do
		for a = 0, 15 do
			local u, v = math.floor(x + r * math.cos(a * math.pi / 8)), math.floor(y + r * math.sin(a * math.pi / 8));
			if (inside(u, v) and ground(u, v) < SEA - 1) then return u, v; end
		end
	end
	return x, y;
end

local function pitch_camp()
	local m = entry_of_map();
	if (m == nil) then
		return;
	end
	local x, y;
	local s = m.spawns ~= nil and m.spawns[1] or nil;
	if (s == nil) then
		x, y = land_near(m.x, m.y + 32 + 64);
	elseif (#s == 4) then
		x, y = math.floor((s[1] + s[3]) / 2), math.floor((s[2] + s[4]) / 2);
	else
		x, y = s[1], s[2];
	end
	move_tent(PIRATES, {x = x + 0.5, y = y + 0.5, z = ground(x, y)});
end

function mod.get_spawn_position(pid)
	local m = entry_of_map();
	if (m == nil or m.spawns == nil or not is_person(pid) or get_next_team(pid) ~= PIRATES) then
		return mod.next.get_spawn_position(pid);
	end
	local s = m.spawns[math.random(#m.spawns)];
	if (#s == 4) then
		local x, y = math.random(s[1], s[3] - 1), math.random(s[2], s[4] - 1);
		return {x = x + 0.5, y = y + 0.5, z = ground(x, y) - EYE_HEIGHT};
	end
	return {x = s[1] + 0.5, y = s[2] + 0.5, z = s[3] - EYE_HEIGHT};
end

--============================== THE PHASES ==========================--

local progress;

local function round_end()
	if (boss == nil) then return; end
	regenerate_players();
	after(pause(8.0), progress);
end

local function round_end_delay()
	after(pause(10.0), round_end);
end

local function progress_delay()
	after(pause(6.0), progress);
end

local function minor_hit(t)
	hit(1.0);
	t.on_death, t.on_removed = nil, nil;
end

local function major_hit()
	hit(3.0);
end

local function major_hit_and_progress(e)
	e.on_hit = major_hit;
	major_hit();
	progress();
end

local function major_hit_and_pain(e)
	major_hit();
	local others = false;
	for _, other in ipairs(boss.eyes) do
		if (other ~= e and not other.dead) then
			eye_pain(other);
			others = true;
		end
	end
	if (others and e.dead) then
		falling_blocks_start();
	end
end

local spawn_tentacles;

-- Another for one that is gone, as long as the head it came with lives:
-- the original asked only whether the kraken was dead, which is no
-- longer so once the next phase has cleared that mark.
local function respawn_tentacle(t)
	if (boss ~= nil and not boss.dead and t.wave == boss.wave) then
		local b, wave = boss, boss.wave;
		after(pause(5.0), function()
			if (boss == b and b.wave == wave) then spawn_tentacles(1, {respawn = true}); end
		end);
	end
end

-- o.respawn: another comes when one is gone, and none of them counts;
-- o.fast: twice the pace; o.arena: round the arena; o.no_hit: not counted
function spawn_tentacles(amount, o)
	o = o or {};
	if (boss == nil or boss.dead) then
		return;
	end
	local n = #crew();
	local toughness;
	if (not boss.hardcore) then
		toughness = math.max(3.0, math.min(10.0, n * 0.5));
	else
		toughness = math.max(5.0, math.min(13.0, n * 0.85));
	end
	for i = 0, amount - 1 do
		local x, y;
		if (o.arena) then x, y = randring_arena(); else x, y = randring(); end
		local t = new_tentacle(x, y);
		t.wave = boss.wave;
		t.max_hp = toughness;
		t.growth_timer = i * (1.0 + math.random() * 0.2);
		if (boss.hardcore) then t.initial_interval = t.initial_interval * 0.8; end
		if (o.fast) then
			t.initial_interval = t.initial_interval * 0.5;
		else
			t.follow_timer = 2.0;
		end
		t.growth_interval = t.initial_interval;
		if (o.respawn) then
			t.on_removed = respawn_tentacle;
		elseif (not o.no_hit) then
			t.on_death, t.on_removed = minor_hit, minor_hit;
		end
	end
end

local function small_head(hits, quick)
	local head = create_head(squid_head(), place.x, place.y);
	local e = new_eye(head, 5, -1, hits);
	if (quick) then e.look_min, e.look_max = e.look_min * 0.8, e.look_max * 0.6; end
	e.on_hit = major_hit_and_progress;
	after(pause(7.0), function() eye_open(e); end);
end

local function victory()
	regenerate_players();
end

local function cleanup()
	round_start();
	finish(true);
end

local function large_head(hits, quick)
	boss.on_last_tentacle_death = nil;
	boss.on_death = victory;
	boss.on_removed = cleanup;
	local head = create_head(squid_head_large(), place.last.x, place.last.y);
	for _, at in ipairs({{16, -2}, {14, -6}}) do
		local e = new_eye(head, at[1], at[2], hits);
		if (quick) then e.look_min, e.look_max = e.look_min * 0.8, e.look_max * 0.6; end
		e.on_hit = major_hit_and_pain;
		after(pause(16.0), function() eye_open(e); end);
	end
	local b = boss;
	after(pause(18.0), function()
		if (boss == b) then spawn_tentacles(5, {respawn = true}); end
	end);
end

local PHASES = {
	function()
		boss.on_last_tentacle_death = progress_delay;
		spawn_tentacles(2);
	end,
	function()
		boss.on_last_tentacle_death = round_end;
		spawn_tentacles(4);
	end,
	function()
		boss.on_last_tentacle_death = round_end;
		spawn_tentacles(3, {fast = true});
	end,
	function()
		boss.on_last_tentacle_death = nil;
		boss.on_death = round_end_delay;
		small_head(5, false);
		spawn_tentacles(3, {arena = true, no_hit = true});
	end,
	function()
		spawn_tentacles(8, {respawn = true});
	end,
	function()
		falling_blocks_start();
		after(pause(15.0), round_end);
	end,
	function()
		-- the first head is dead by now, and the original left the
		-- kraken marked dead here: its normal game spawned nothing in
		-- this phase and stopped. Its hardcore table clears the mark at
		-- the same point, and so does this
		boss.dead = false;
		boss.on_last_tentacle_death = round_end;
		spawn_tentacles(4, {fast = true, arena = true});
	end,
	function()
		large_head(4, false);
	end,
};

local PHASES_HARDCORE = {
	function()
		boss.on_last_tentacle_death = progress_delay;
		spawn_tentacles(3);
		falling_blocks_start();
	end,
	function()
		boss.on_last_tentacle_death = round_end;
		spawn_tentacles(4, {fast = true});
	end,
	function()
		boss.on_last_tentacle_death = nil;
		boss.on_death = round_end_delay;
		small_head(8, true);
		spawn_tentacles(2);
	end,
	function()
		spawn_tentacles(3, {respawn = true});
		spawn_tentacles(3, {arena = true, no_hit = true});
	end,
	function()
		boss.dead = false;
		boss.on_last_tentacle_death = round_end;
		spawn_tentacles(5, {fast = true, arena = true});
	end,
	function()
		large_head(6, true);
		local b = boss;
		after(pause(14.0), function()
			if (boss == b) then falling_blocks_start(); end
		end);
	end,
};

function progress()
	if (boss == nil or over) then
		return;
	end
	boss.phase = boss.phase + 1;
	round_start();
	local phase = (boss.hardcore and PHASES_HARDCORE or PHASES)[boss.phase];
	if (phase ~= nil) then phase(); end
end

--============================== THE GAME ============================--

local function start_kraken()
	place = choose_place();
	local hardcore = kraken_hardcore and true or false;
	boss = {
		phase = 0, hardcore = hardcore, dead = false, wave = 0,
		tentacles = {}, eyes = {},
		origin = {x = place.x + 0.5, y = place.y + 0.5, z = SEA},
	};
	-- the original's sums: what its tentacles and eyes are worth
	if (not hardcore) then
		boss.max_hp = 2.0 + 4.0 + 3.0 + 5 * 3.0 + 4.0 + (4 + 4) * 3.0;
	else
		boss.max_hp = 3.0 + 4.0 + 8 * 3.0 + 5.0 + (6 + 6) * 3.0;
	end
	boss.hp = boss.max_hp;
	killer = nil;
	show_fight();
	l10n_send_chat(PID_BROADCAST, rise_msg);
	log("kraken: rising at %d, %d (%s), %s", place.x, place.y, place.from, hardcore and "hardcore" or "normal");
	progress();
end

-- everything of the kraken's let go of, and taken as the queue gets to it
local function sink()
	for k in pairs(owner) do release(k); end
	for pid, t in pairs(grabbed_by) do
		t.grabbed = nil;
		grabbed_by[pid] = nil;
	end
	boss = nil;
	timers = {};
	regenerating = {};
	show_fight();
end

-- the next map, or this one again where it is the only one
local function next_map()
	if (not over) then
		return;
	end
	local who = killer;
	if (who ~= nil and is_pirate(who)) then
		-- the client's own victory, then the next map, as tdm and the horde
		capture_intel(who, true);
	elseif (advance_map ~= nil) then
		advance_map();
	end
end

function finish(won)
	if (over) then
		return;
	end
	over = true;
	local who = killer;
	if (won) then
		l10n_send_chat(PID_BROADCAST, win_msg);
		log("kraken: killed");
	else
		log("kraken: every pirate eaten");
	end
	sink();
	killer = won and who or nil;
	after(kraken_end_delay, next_map);
end

-- out of play: a corner, on the ground
local function park()
	drop_move_intel(1, objgrav{x = 0.5, y = 0.5, z = 0});
	drop_move_intel(2, objgrav{x = 511.5, y = 511.5, z = 0});
	move_tent(KRAKEN, objgrav{x = 0.5, y = 511.5, z = 0});
end

-- a new map: nothing of the last one's kraken is left, in the map or here
local function reset()
	boss, place, over, rise_at, empty_since, killer = nil, nil, false, nil, nil, nil;
	owner, born, ops, op_head, op_tail, held, struck, timers = {}, {}, {}, 1, 0, {}, {}, {};
	trapped, lying, grabbed_by, regenerating, last_hit = {}, {}, {}, {}, {};
	next_regen, next_restock, next_wet, next_mend = {}, {}, {}, {};
	points = {};
	name_teams();
	show_fight();
end

local CALL_OFF = 30;   -- seconds with no pirate before a fight is called off

local function run_timers(now)
	if (#timers == 0) then
		return;
	end
	local list = timers;
	local due = {};
	timers = {};
	for _, t in ipairs(list) do
		if (now >= t.at) then due[#due + 1] = t; else timers[#timers + 1] = t; end
	end
	for _, t in ipairs(due) do
		-- a timer may end the game, which drops the rest
		if (not over or t.fn == next_map) then t.fn(); end
	end
end

local last_tick = nil;
local next_second = 0;

local function think(now)
	local dt = last_tick ~= nil and math.max(0, math.min(0.1, now - last_tick)) or 0;
	last_tick = now;
	tick_no = tick_no + 1;

	if (now >= next_second) then
		next_second = now + 1;
		name_teams();
	end
	read_struck();
	run_timers(now);

	local n = #crew();
	if (boss == nil and not over) then
		-- the countdown, from the first pirate
		if (n == 0) then
			rise_at = nil;
		elseif (rise_at == nil) then
			rise_at = now + kraken_start_delay;
			if (kraken_start_delay >= 5) then
				l10n_send_chat(PID_BROADCAST, soon_msg, {secs = kraken_start_delay});
			end
		elseif (now >= rise_at) then
			rise_at = nil;
			start_kraken();
		end
	elseif (boss ~= nil) then
		if (n > 0) then
			empty_since = nil;
		elseif (empty_since == nil) then
			empty_since = now;
		elseif (now - empty_since >= CALL_OFF) then
			-- nobody left to fight: it goes under, and waits for a crew
			empty_since = nil;
			log("kraken: no pirate left, the fight is called off");
			sink();
		end
	end
	if (boss ~= nil) then
		kraken_think(dt);
	end
	look_after_the_dead(now);
	look_after_the_living(now);
	run_ops();
end

-- a fault here must not end the tick for every script after this one
function mod.after.tick()
	local ok, err = pcall(think, get_time());
	if (not ok) then
		busy, dealing = false, false;
		faults = faults + 1;
		if (faults <= 3) then log("kraken: %s", tostring(err)); end
	end
end

--============================ WHO BROKE WHAT ========================--

-- The head and a shut eye are never broken; a tentacle and an open eye
-- are, and whom for is noted for the removal that follows.
function mod.may_edit_block(who, pos, type)
	if (type == 1) then
		local o = owner[key(pos.x, pos.y, pos.z)];
		if (o ~= nil) then
			if (o.kind ~= "tentacle" and not (o.kind == "eye" and not o.closed and not o.dead)) then
				return false;
			end
			asking, asked = who, true;
		end
	end
	local below = mod.next.may_edit_block;
	return below == nil or below(who, pos, type);
end

-- the cells an action takes (main.c's block_action_rm), the kraken's
-- solid ones among them
local function kraken_cells(pos, type)
	local list;
	local p = {};
	local function look(x, y, z)
		if (inside(x, y) and z >= 0 and z < 64) then
			local k = key(x, y, z);
			if (owner[k] ~= nil) then
				p.x, p.y, p.z = x, y, z;
				if (is_solid(p)) then
					list = list or {};
					list[#list + 1] = k;
				end
			end
		end
	end
	local x, y, z = pos.x, pos.y, pos.z;
	if (type == 1) then
		look(x, y, z);
	elseif (type == 2) then
		if (z < 62) then look(x, y, z); end
		if (z < 61) then look(x, y, z + 1); end
		if (z > 0) then look(x, y, z - 1); end
	elseif (type == 3) then
		for dz = -1, 1 do
			for dy = -1, 1 do
				for dx = -1, 1 do
					if (z + dz < 62) then look(x + dx, y + dy, z + dz); end
				end
			end
		end
	end
	return list;
end

-- Where every removal ends. What it took of the kraken is only noted:
-- the map may not be touched until the cull that follows is done.
function mod.block_action_rm(pos, type, from)
	if (busy or next(owner) == nil) then
		return mod.next.block_action_rm(pos, type, from);
	end
	local mine = kraken_cells(pos, type);
	local mask = mod.next.block_action_rm(pos, type, from);
	if (mine ~= nil) then
		local who = from;
		if (from == get_anon_pid()) then
			who = asked and asking or nil;
		end
		local p;
		for _, k in ipairs(mine) do
			p = cell(k);
			if (not is_solid(p)) then
				struck[#struck + 1] = {k = k, who = who};
			end
		end
	end
	return mask;
end

-- what a client already did of an edit that is refused, put back on it
local function put_back(pid, cells)
	if (map_layout == nil or not is_person(pid)) then
		return;
	end
	for _, p in ipairs(cells) do
		if (p.z >= 0 and p.z < 64 and is_solid(p)) then map_layout.revert_action(pid, p, 1); end
	end
end

-- A spade's three-block dig on a tentacle is refused whole, as it was,
-- and so is any dig at the head or a shut eye. In the late chain, as
-- map_layout's guard is: every observer above still sees the action.
function mod.late.on_block_action(pid, pos, type)
	if (type == 1 or type == 2) then
		local cells = {pos};
		if (type == 2) then
			cells = {pos, {x = pos.x, y = pos.y, z = pos.z - 1}, {x = pos.x, y = pos.y, z = pos.z + 1}};
		end
		for _, p in ipairs(cells) do
			local o = owner[key(p.x, p.y, p.z)];
			if (o ~= nil and ((type == 2 and o.kind == "tentacle") or o.kind == "head" or o.kind == "rock"
			    or (o.kind == "eye" and (o.closed or o.dead)))) then
				put_back(pid, cells);
				return;
			end
		end
	end
	return mod.late.next.on_block_action(pid, pos, type);
end

--============================= LIFECYCLE ============================--

-- not chaining is the veto: nobody gets an intel
function mod.pickup_intel(pid)
end

function mod.after.on_join(pid, team, gun, name)
	if (is_person(pid)) then
		tell(pid, welcome_msg);
		if (scores_set_player ~= nil and points[pid] ~= nil) then
			scores_set_player(pid, points[pid]);
		end
	end
end

function mod.after.on_disconnect(pid)
	local t = grabbed_by[pid];
	if (t ~= nil) then t.grabbed = nil; end
	grabbed_by[pid], trapped[pid], lying[pid], regenerating[pid] = nil, nil, nil, nil;
	last_hit[pid], spawned_at[pid], points[pid] = nil, nil, nil;
	next_regen[pid], next_restock[pid], next_wet[pid], next_mend[pid] = nil, nil, nil, nil;
	if (killer == pid) then killer = nil; end
	check_eaten();
end

-- the map in play, by the name it is loaded under: the maps the mode
-- knows are found by it
function mod.before.load_map(name)
	map_name = name;
end

function mod.after.finish_map_load()
	reset();
	park();
	pitch_camp();
end

function mod.on_load()
	masterlist_set_gamemode("kraken");
	-- one team is as unbalanced as teams get: team_balance, where it is
	-- installed, would send every other pirate to the kraken's side
	team_balance_max_diff = math.huge;
	-- and the kraken is the server's own: engine_bots, where it is
	-- installed, adds no bot to a game that has no use for one
	gamemode_bots = false;
	-- the scoreboard lists the pirates only; the kraken's team is the
	-- unlisted one (see the header)
	if (teams_scoreboard ~= nil) then
		teams_scoreboard(1);
	end
	reset();
	park();
	pitch_camp();
end

function mod.on_unload()
	-- what stands of the kraken is taken at once: nothing will after
	local hand = {};
	for k in pairs(owner) do
		owner[k] = nil;
		pcall(do_op, {k = k}, hand);
	end
	boss = nil;
	gamemode_bots = nil;
	if (teams_scoreboard ~= nil) then
		teams_scoreboard(nil);
		scores_set_target(nil);
		scores_set_team(PIRATES, nil);
		scores_set_team(KRAKEN, nil);
	end
end

-- for other scripts, and the tests: the kraken (nil when there is
-- none), where it is on this map, and what of it a cell is part of
function kraken_boss() return boss; end
function kraken_place() return place; end
function kraken_owner(x, y, z) return owner[key(x, y, z)]; end
function kraken_pending() return (op_tail - op_head + 1) + #held; end

return mod;
