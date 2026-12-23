-- engine_bots.lua -- Bots decided by the bot engine, kept at a count per team
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- Nothing here but how many: each bot's behaviour is the engine's, through
-- lib_botlink. Levels are drawn around engine_bots_level, each bot its own
-- seed, and follow it live. Brought to the count once a second, as the guards are -- topped
-- up, and taken down when the count is lowered live; a dead bot still
-- counts. One team may have its own count (engine_bots_team1/_team2):
-- a single bot on one side to try things against, a fleet on the other.
--
-- And four things an operator may say about how they play, each empty
-- by default (the gamemode's tree, every kind of bot, characters as
-- rolled) and applied live, within a second of being set:
--   engine_bots_tree        a behaviour tree by name: a built-in one, or
--                           the operator's own -- a file <name>.bt in the
--                           data volume's trees/ directory (bot/TREES.md)
--   engine_bots_archetypes  the mix of characters, "camper:2,pusher:1"
--   engine_bots_traits      every bot's weights scaled, "aggression:2,
--                           caution:0.5"
--   engine_bots_edit        what a bot's route may do to the map: "dig"
--                           (cut a bank down to climb out of the water,
--                           go through a wall), "build" (a step, a
--                           bridge), "all", or nothing. What the gamemode
--                           protects stays protected: the server refuses
--                           the block and the bot goes another way.
--
-- THE LEVEL MAY SET ITSELF (engine_bots_level_auto, off by default). It
-- then starts at engine_bots_level and follows how the people do against
-- the bots, the whole server as one: once a minute, when people and bots
-- have ten kills on each other between them, people ahead of
-- engine_bots_level_target (their kills on bots for each of the bots' on
-- them) by a quarter puts every bot one level up, behind by a quarter
-- one down, never under engine_bots_level_floor. The count starts again
-- after each look, so a level is judged on what happened at that level.
-- Kills of one's own side and one's own death count for nothing, nor do
-- people's on people or bots' on bots: with nobody playing, it stays.
--
-- A gamemode that makes its own bots (the zombies, the range's targets)
-- says so, gamemode_bots = false, and none are added beside them; the
-- count is the next gamemode's again.
local mod = init_mod();

getcfg("engine_bots_count", 6, "Engine bots kept alive per team.");
getcfg("engine_bots_team1", -1, "Engine bots on team 1 (blue), when not engine_bots_count; -1: that count.");
getcfg("engine_bots_team2", -1, "Engine bots on team 2 (green), when not engine_bots_count; -1: that count.");
getcfg("engine_bots_level", 10, "Skill level (1 to 10) the engine bots are drawn around.");
getcfg("engine_bots_level_spread", 0, "How far a bot's level may fall from that, either way.");
getcfg("engine_bots_level_auto", false, "Whether the level sets itself by how the people do against the bots, starting at engine_bots_level.");
getcfg("engine_bots_level_floor", 3, "The lowest level it may then come down to.");
getcfg("engine_bots_level_target", 1, "People's kills on bots for each kill of a bot on a person that it holds them near.");

getcfg("engine_bots_tree", "", "The behaviour tree the bots run, by name (yours: <name>.bt in the data volume's trees/); empty: the gamemode's.");
getcfg("engine_bots_archetypes", "", "The mix of characters, as camper:2,pusher:1 (soldier, camper, pusher, flanker, support, sapper, scout, and the operator's own in /data/trees/archetypes.txt); empty: every kind.");
getcfg("engine_bots_traits", "", "Every bot's trait weights scaled, as aggression:2,caution:0.5; empty: as rolled.");
getcfg("engine_bots_edit", "", "What a bot's route may do to the map: dig, build or all; empty: nothing, it only walks and jumps.");

local mine = {}; -- pid -> team
local off = {};  -- pid -> how far its level is from the centre (the spread's draw)

-- the level setting itself: how often it looks, the kills it wants
-- before it judges, and how far from the target is far enough to move
local LOOK_SECS, LOOK_KILLS, LOOK_BAND = 60, 10, 1.25;
local auto = nil;        -- the centre it has come to; nil while it is off
local auto_from = nil;   -- the engine_bots_level it started from
local by_people, by_bots = 0, 0;
local next_look = 0;
local said = nil;        -- the centre the bots were last given

-- what the engine was last told of the four, to tell it only a change
-- (nothing, at first: an empty setting says nothing at all)
local told = {};
local function tell(key, value, unset)
	value = tostring(value or "");
	if ((told[key] or "") == value) then return; end
	told[key] = value;
	botlink_set(key, value ~= "" and value or unset);
end

local function count(team)
	local n = 0;
	for pid, t in pairs(mine) do
		if (t == team) then n = n + 1; end
	end
	return n;
end

-- how many a team should have: none in a gamemode whose bots are its own
-- affair (gamemode_bots = false, set by the mode while it is loaded, as
-- gamemode_rewards is for lib_rewards)
local function wanted(team)
	if (gamemode_bots == false) then return 0; end
	local own = tonumber(team == 1 and engine_bots_team1 or engine_bots_team2);
	if (own ~= nil and own >= 0) then
		return math.floor(own);
	end
	return math.max(0, math.floor(tonumber(engine_bots_count) or 0));
end

local function within(l, low)
	return math.max(low, math.min(10, math.floor(l)));
end

local function draw_off()
	local s = math.max(0, math.floor(tonumber(engine_bots_level_spread) or 0));
	return math.random(-s, s);
end

-- The level the bots are drawn around now: the operator's, or the one
-- the count of kills has come to. It starts over from the operator's
-- whenever that is changed or the setting is turned on.
local function centre(now)
	local set = within(tonumber(engine_bots_level) or 10, 1);
	if (not engine_bots_level_auto) then
		auto = nil;
		return set;
	end
	local floor = within(tonumber(engine_bots_level_floor) or 1, 1);
	if (auto == nil or auto_from ~= set) then
		auto, auto_from = set, set;
		by_people, by_bots, next_look = 0, 0, now + LOOK_SECS;
	end
	if (now >= next_look) then
		next_look = now + LOOK_SECS;
		if (by_people + by_bots >= LOOK_KILLS) then
			local aim = by_bots * (tonumber(engine_bots_level_target) or 1);
			local to = auto;
			if (by_people > aim * LOOK_BAND) then
				to = auto + 1;
			elseif (by_people * LOOK_BAND < aim) then
				to = auto - 1;
			end
			to = within(to, floor);
			if (to ~= auto) then
				log("engine_bots: level %d -> %d (people's kills on bots %d, bots' on people %d)",
					auto, to, by_people, by_bots);
			end
			auto = to;
			by_people, by_bots = 0, 0;
		end
	end
	auto = within(auto, floor);
	return auto;
end

-- what the level setting itself counts: a person's kill of an enemy
-- bot, a bot of ours' kill of an enemy person
function mod.after.kill(pid, ktype, killer)
	if (auto == nil or killer == nil or killer == pid or not is_connected(killer)) then
		return;
	end
	if (get_team(killer) == get_team(pid)) then return; end
	local bot_died, bot_killed = bot_is_bot(pid), bot_is_bot(killer);
	if (mine[pid] ~= nil and not bot_killed) then
		by_people = by_people + 1;
	elseif (mine[killer] ~= nil and not bot_died) then
		by_bots = by_bots + 1;
	end
end

-- Asked for more than the seats hold: as many as fit, said once in the
-- log for each shortfall rather than every second, and said again when
-- it is made up. Seats are player_limit_max, people and bots together
-- (lib_player_limit; 255 by default), less the one lib_bot keeps free
-- for the server's own hand (bot_seats_free counts both), and a person
-- who finds them all taken gets a bot's (lib_bot), so the fleet is what
-- is left over.
local short = nil;
local function seats_full()
	return bot_seats_free() == 0;
end

local function say_short(want, have)
	local missing = want - have;
	if (missing <= 0) then
		if (short ~= nil) then
			log("engine_bots: all %d bots in", want);
			short = nil;
		end
		return;
	end
	local ok, full = pcall(seats_full);
	if (not ok or not full or short == missing) then
		return; -- not for want of seats (a map loading, no engine yet)
	end
	short = missing;
	log("engine_bots: %d bots asked for, %d fit: every seat is taken but the"
		.. " server's own (player_limit_max %s; people get a bot's seat when they come)",
		want, have, tostring(player_limit_max));
end

local next_count = 0;
function mod.after.tick()
	local now = get_time();
	if (now < next_count) then return; end
	next_count = now + 1;

	-- an empty tree is the gamemode's again, as lib_botlink names it
	tell("tree", engine_bots_tree, tostring(gamemode or "default"));
	tell("archetypes", engine_bots_archetypes, "");
	tell("traits", engine_bots_traits, "");
	tell("edit", engine_bots_edit, "none");

	-- drop the ones the server took away (a kick, a reload of lib_bot)
	for pid in pairs(mine) do
		if (bot_is_bot == nil or not bot_is_bot(pid)) then mine[pid], off[pid] = nil, nil; end
	end

	-- the level, to the bots there are when it is another
	local level = centre(now);
	if (level ~= said) then
		for pid in pairs(mine) do botlink_level(pid, within(level + off[pid], 1)); end
		said = level;
	end

	local want_all, have_all = 0, 0;
	for team = 1, 2 do
		local n, want = count(team), wanted(team);
		while (n < want) do
			local d = draw_off();
			local pid = botlink_add{team = team, level = within(level + d, 1),
				seed = math.random(1, 2147483646)};
			if (pid == nil) then break; end
			mine[pid], off[pid] = team, d;
			n = n + 1;
		end
		-- the count was lowered: the surplus leaves
		if (n > want) then
			for pid, t in pairs(mine) do
				if (n <= want) then break; end
				if (t == team) then
					botlink_remove(pid);
					mine[pid], off[pid] = nil, nil;
					n = n - 1;
				end
			end
		end
		want_all, have_all = want_all + want, have_all + n;
	end
	say_short(want_all, have_all);
end

function mod.on_unload()
	local pids = {};
	for pid in pairs(mine) do pids[#pids+1] = pid; end
	for _, pid in ipairs(pids) do
		if (botlink_remove ~= nil) then botlink_remove(pid); end
	end
	mine, off = {}, {};
end

return mod;
