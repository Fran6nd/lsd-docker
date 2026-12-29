-- babel_test.lua -- babel_plus: the spawn colour and the camper marks
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/babel_test.lua      (from the repository root)
--
-- Loads babel_plus against a stub of the LSd and Teamplay globals, moves
-- players about by hand and advances a fake clock, recording what it
-- asks Teamplay and the core for.

local failures, checks = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then
		print("  PASS " .. what);
	else
		failures = failures + 1;
		print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or ""));
	end
end
local function eq(got, want, what)
	check(got == want, what, string.format("got %q, want %q", tostring(got), tostring(want)));
end

local function hooks() return {before = {}, after = {}, next = {}}; end
function init_mod()
	local m = hooks();
	m.impl, m.late, m.early, m.xearly = hooks(), hooks(), hooks(), hooks();
	return m;
end
function getcfg(key, default)
	if (_G[key] == nil) then _G[key] = default; end
end

PID_BROADCAST = 0x20000000;   -- PID_SET_FLAG(1), as state.h
TEAMPLAY_FOREVER = math.huge;
-- 0, 1: team 1; 2, 3: team 2 (3 has no Teamplay); 4: spectator
local TEAM = {[0] = 1, [1] = 1, [2] = 2, [3] = 2, [4] = 3};
local POS, ALIVE, NOW = {}, {}, 0;
for i = 0, 4 do POS[i] = {x = 256, y = 256, z = 30}; ALIVE[i] = true; end
function get_team(pid) return TEAM[pid]; end
function get_position(pid) return POS[pid]; end
function is_alive(pid) return ALIVE[pid]; end
function get_time() return NOW; end
local TENT_Z = 30;
function get_tentloc() return {[1] = {x = 118, y = 256, z = TENT_Z}, [2] = {x = 394, y = 256, z = TENT_Z}}; end
function get_team_color(t) return t == 1 and {b = 1, g = 2, r = 3} or {b = 4, g = 5, r = 6}; end
function PID_BROADCAST_TEAM(t) return 3 * 0x20000000 + t; end
function piditer(set)
	local i = -1;
	return function()
		while (true) do
			i = i + 1;
			if (TEAM[i] == nil) then return nil; end
			if (set == nil or set < 3 * 0x20000000 or set == PID_BROADCAST_TEAM(TEAM[i])) then return i; end
		end
	end;
end

babel_protect_zones = {
	{{{x = 128, y = 240}, {x = 225, y = 271}}},
	{{{x = 287, y = 240}, {x = 383, y = 271}}},
};

local LOG, READY, COLORS = {}, nil, {};
function set_block_color(pid, c) COLORS[pid] = c; end
function teamplay_listen_ready(name, fn) READY = fn; end
function teamplay_mark(v, t, secs, o)
	if (v == 3) then return false; end
	LOG[#LOG+1] = {"mark", v, t, secs, o};
	return true;
end
function teamplay_clear(v, t) LOG[#LOG+1] = {"clear", v, t}; end
local LOGGED = {};
function log(fmt, ...) LOGGED[#LOGGED+1] = string.format(fmt, ...); end

dofile("catalog/libs/walk/lib_walk.lua");
dofile("catalog/libs/stairs/lib_stairs.lua");          -- its stairs (the gamemode requires it)
-- the sections below lay the straight stair (the default is random: B2)
babel_stairs = "straight";
local mod = dofile("catalog/gamemodes/babel/babel_plus.lua");
mod.on_load();
eq(gamemode_shotguns, 20, "engine_bots is told: a shotgun for one bot in five at most");

local function count(kind, v, t)
	local n = 0;
	for _, e in ipairs(LOG) do
		if (e[1] == kind and (v == nil or e[2] == v) and (t == nil or e[3] == t)) then n = n + 1; end
	end
	return n;
end
local function find(kind, v, t)
	for _, e in ipairs(LOG) do
		if (e[1] == kind and e[2] == v and e[3] == t) then return e; end
	end
end
-- run the clock to `t`, a second at a time
local function run(t)
	while (NOW < t) do NOW = NOW + 1; mod.after.tick(); end
end
local function reset()
	LOG = {}; NOW = 0;
	mod.before.finish_map_load();
	for i = 0, 4 do POS[i] = {x = 256, y = 256, z = 30}; ALIVE[i] = true; end
end

print("\n1. spawning, holding the team's colour");
mod.after.spawn_player(0);
mod.after.spawn_player(2);
mod.after.spawn_player(4);
eq(COLORS[0].r, 3, "team 1 holds team 1's colour");
eq(COLORS[2].r, 6, "team 2 holds team 2's colour");
eq(COLORS[4], nil, "a spectator is left alone");

print("\n2. a team 2 player camping in team 1's tower area");
reset();
POS[2] = {x = 200, y = 255, z = 30};
run(19);
eq(count("mark"), 0, "nothing before babel_camp_secs");
run(21);
eq(count("mark", 0, 2), 1, "team 1 player 0 is told");
eq(count("mark", 1, 2), 1, "and player 1");
eq(count("mark", 2), 0, "the camper is not");
eq(count("mark", 4), 0, "nor the spectator");
local m = find("mark", 0, 2);
eq(m[5].reason.en, "Camping by your tower", "reason");
eq(m[5].clear_on_respawn, true, "cleared on respawn");
eq(m[4], TEAMPLAY_FOREVER, "until something clears it");
run(40);
eq(count("mark", 0, 2), 1, "not marked again every second");

print("\n3. moving a little does not reset the clock, moving enough does");
reset();
POS[2] = {x = 200, y = 255, z = 30};
run(10);
POS[2] = {x = 201, y = 255, z = 30};
run(21);
eq(count("mark", 0, 2), 1, "one block of fidgeting still counts");
POS[2] = {x = 205, y = 255, z = 30};
run(22);
eq(count("clear", 0, 2), 1, "walking off clears the mark");
run(41);
eq(count("mark", 0, 2), 1, "and the clock starts over");

print("\n4. leaving the area, dying, disconnecting");
reset();
POS[2] = {x = 200, y = 255, z = 30};
run(21);
POS[2] = {x = 300, y = 255, z = 30};
run(22);
eq(count("clear", 0, 2), 1, "leaving the area clears");
POS[2] = {x = 200, y = 255, z = 30};
run(44);
eq(count("mark", 0, 2), 2, "back in, marked again after the wait");
LOG = {};
mod.after.kill(2);
eq(count("clear", 1, 2), 1, "death clears");
reset();
POS[2] = {x = 200, y = 255, z = 30};
run(21);
mod.after.after_player_destroy(2);
eq(count("clear", 0, 2), 1, "a disconnect clears");

print("\n5. your own tower area, and the other side's, are not camping");
reset();
POS[2] = {x = 300, y = 255, z = 30};
POS[0] = {x = 200, y = 255, z = 30};
run(60);
eq(count("mark"), 0, "own area is no offence");

print("\n6. the enemy spawn: faster, with its own reason");
reset();
POS[2] = {x = 110, y = 256, z = 30};
run(14);
eq(count("mark"), 0, "not at 14 s");
run(16);
eq(count("mark", 0, 2), 1, "marked at babel_spawn_secs");
eq(find("mark", 0, 2)[5].reason.en, "In your spawn", "reason");
POS[0] = {x = 400, y = 256, z = 30};
run(40);
eq(count("mark", 2, 0), 1, "team 1 in team 2's spawn is marked for team 2");

print("\n7. a defender whose Teamplay negotiates late");
reset();
POS[2] = {x = 200, y = 255, z = 30};
run(21);
LOG = {};
READY(1);
eq(count("mark", 1, 2), 1, "is sent the standing mark");
READY(2);
eq(count("mark", 2), 0, "a viewer on the camper's own team is sent none");

print("\n8. babel_camp_marks off");
reset();
babel_camp_marks = false;
POS[2] = {x = 200, y = 255, z = 30};
run(60);
eq(count("mark"), 0, "nothing marked");
babel_camp_marks = true;

print("\nN. what babel keeps, said to the one question every edit answers (may_edit_block)");
babel_width, babel_height, babel_z = 100, 32, 1;
mod.next.may_edit_block = function() return true; end
local may = mod.may_edit_block;
-- platform: x 206..305, y 240..271, at z 1
check(not may(0, {x = 250, y = 250, z = 1}, 1), "the platform: nobody breaks it");
check(not may(nil, {x = 250, y = 250, z = 1}, 1), "nor does the world's effect, nor a script");
check(may(2, {x = 250, y = 250, z = 2}, 1), "the block under it is another matter");
check(not may(2, {x = 250, y = 250, z = 2}, 0) and not may(2, {x = 250, y = 250, z = 0}, 0),
	"but nobody builds above or below it");
check(not may(2, {x = 205, y = 250, z = 1}, 0) and may(2, {x = 205, y = 239, z = 1}, 0),
	"nor beside it, but for the corners");
check(may(nil, {x = 250, y = 250, z = 1}, 0), "a script builds the platform where it likes (its rebuild, its paintings)");
check(may(0, {x = 250, y = 250, z = 4}, 1), "further off the platform: yes");
-- team 1's tower area x 128..225, team 2's x 287..383 (y 240..271)
check(not may(0, {x = 150, y = 250, z = 40}, 1), "team 1 breaks nothing in its own tower area");
check(may(2, {x = 150, y = 250, z = 40}, 1), "team 2 breaks team 1's tower: that is the game");
check(not may(2, {x = 150, y = 250, z = 40}, 0), "and builds nothing in it");
check(may(0, {x = 150, y = 250, z = 40}, 0), "team 1 builds there");
check(not may(nil, {x = 150, y = 250, z = 40}, 1) and not may(nil, {x = 300, y = 250, z = 40}, 1),
	"the world's own effects break neither team's area");
check(may(nil, {x = 50, y = 50, z = 40}, 1), "and anything outside them");
function has_cap(pid, cap) return pid == 0 and cap == "no_babel_protect"; end
check(may(0, {x = 150, y = 250, z = 40}, 1), "a player with the no_babel_protect cap breaks his own team's area");
has_cap = nil;
mod.next.may_edit_block = function() return false; end
check(not may(0, {x = 50, y = 50, z = 40}, 1), "and what another script protects stays protected (the chain goes on)");

print("\nB. engine bots: each team's stair, told through the bridge -- only when there are bots");
do
	-- a blueprint as the bots read it, its floors' word left out
	local function bare(t) return (string.gsub(t, " floor", "")); end
	local SETS = {};
	local BUILT = {};
	local INTEL = {x = 256, y = 256, z = 1};
	local function k3(x, y, z) return x .. "," .. y .. "," .. z; end
	function is_solid(p) return p.z >= 50 or BUILT[k3(p.x, p.y, p.z)] == true; end
	function get_1intel_loc() return INTEL; end
	function botlink_set(key, value, pid) SETS[#SETS + 1] = {key, tostring(value), pid}; return true; end
	local ALIVE_LINK, BOTS = false, {};
	function botlink_alive() return ALIVE_LINK; end
	function bot_get(pid) return BOTS[pid] and {data = {botlink = true}} or nil; end
	local function last(key, pid)
		for i = #SETS, 1, -1 do
			if (SETS[i][1] == key and SETS[i][3] == pid) then return SETS[i][2]; end
		end
	end
	local function sets_of(key)
		local n = 0;
		for _, e in ipairs(SETS) do if (e[1] == key) then n = n + 1; end end
		return n;
	end
	reset();
	run(5);
	eq(#SETS, 0, "no engine bots: nothing is told, nothing asked of the link");
	ALIVE_LINK = true;
	run(10);
	eq(#SETS, 0, "a link but no engine bot among the players: still nothing");
	BOTS[0], BOTS[2] = true, true;
	run(15);
	eq(last("edit", nil), "dig", "edit=dig: routes dig their way, the stair is the way up");
	eq(sets_of("edit"), 1, "said once");
	eq(last("zone", nil), "206 240 305 271; 205 239 306 272 z 1 1 nobuild; "
		.. "128 240 225 271 nodig team 1; 128 240 225 271 nobuild team 2; "
		.. "287 240 383 271 nodig team 2; 287 240 383 271 nobuild team 1",
		"one zone list: the platform for everybody, and its layer one round it unbuilt; "
		.. "each tower area undug by its team and unbuilt by the other");
	eq(sets_of("zone"), 1, "said once");
	-- team 1's stair: step k at (205 - k, 240, 2 + k), down to the ground at 50
	-- each team's, once for the team: the world's "<name>@<team>"
	-- a stair is a blueprint: each step and the voxel under it, from the
	-- ground up (the lowest step's riser is the ground)
	eq(string.sub(bare(last("blueprint.stair@1", nil)), 1, 41), "158 255 49; 159 255 49; 159 255 48; 160 2",
		"team 1's stair, from its lowest step (on the platform's middle row, clear)");
	eq(string.sub(bare(last("blueprint.stair@2", nil)), 1, 23), "353 255 49; 352 255 49;", "team 2's: the mirror of it");
	eq(select(2, string.gsub(last("blueprint.stair@1", nil), ";", "")), 2 * 48 - 2, "48 steps, each with its riser but the lowest");
	eq(select(2, string.gsub(last("blueprint.stair@1", nil), " floor", "")), 48, "its 48 steps said floors (where a body stands), and nothing else");
	eq(last("fact.stair_done@1", nil), "0", "not done");
	eq(last("place.platform_edge@1", nil), "206.50 256.50 -1.25", "team 1's look-up on spawn: the platform's west edge, its tent's row");
	eq(last("place.platform_edge@2", nil), "305.50 256.50 -1.25", "team 2's: the east edge");
	eq(last("place.platform_watch@1", nil), "304.50 256.50 -1.25", "team 1 waits up there over the other side: the east edge");
	eq(last("place.platform_watch@2", nil), "207.50 256.50 -1.25", "team 2: the west edge");
	eq(last("place.intel", nil), "256.00 256.00 -1.25", "the intel where it lies, for everybody");
	eq(last("blueprint.stair", 0), nil, "nothing for one bot: a bot reads its team's");
	eq(string.sub(last("blueprint.widen@1", nil), 1, 11), "158 256 49;", "the second row, beside the first, from its lowest block (the row up: as clear)");
	eq(last("fact.widen@1", nil), "1", "a second row to build");
	eq(last("blueprint.prop@1", nil), nil, "no props laid out by the script: the bots link the stair themselves (`brace`)");
	eq(last("fact.breach@2", nil), "0", "nothing of team 1's to break");
	-- team 1 builds its three lowest steps
	BUILT[k3(158, 255, 49)], BUILT[k3(159, 255, 48)], BUILT[k3(160, 255, 47)] = true, true, true;
	run(16);
	eq(sets_of("blueprint.stair@1"), 1, "the stair, as it was: not said again");
	eq(last("place.stair_top@1", nil), "160.50 255.50 44.75", "the top of what is built");
	eq(last("fact.breach@2", nil), "1", "team 2 is told team 1's stair is worth breaking");
	eq(last("place.breach@2", nil), "160.50 255.50 47.50",
		"where it is weakest: the step held by nothing but the stair (the two under it stand on the ground)");
	eq(last("fact.breach@1", nil), "0", "team 1: nothing of team 2's to break");
	-- a link stands beside that step (a column from the ground up to its
	-- level, as `brace` lays one): nothing left held by the stair alone
	BUILT[k3(160, 254, 49)], BUILT[k3(160, 254, 48)], BUILT[k3(160, 254, 47)] = true, true, true;
	run(17);
	eq(last("place.breach@2", nil), "158.50 255.50 49.50", "linked: team 2 is pointed at its foot");
	INTEL = 2;
	run(18);
	eq(last("place.intel", nil), "pid 2", "the intel: the man who carries it (who that is, the engine reads from the world)");
	-- the whole stair
	for k = 0, 47 do BUILT[k3(205 - k, 255, 2 + k)] = true; end
	run(19);
	eq(last("fact.stair_done@1", nil), "1", "team 1's stair reaches the platform");
	-- something in the way of the middle row (a tree in team 1's own
	-- area, which it may not break): the next clear row instead
	BUILT = {};
	BUILT[k3(180, 255, 25)] = true;          -- over the step at (180, 255, 27)
	mod.before.finish_map_load();
	run(20);
	eq(string.sub(bare(last("blueprint.stair@1", nil)), 1, 11), "158 254 49;", "a tree on the middle row: the stair on the next row out, clear");
	eq(string.sub(bare(last("blueprint.stair@2", nil)), 1, 11), "353 255 49;", "team 2's row is clear: its own as it was");
	-- RAIDERS: team 1's stair built three steps up, then one cut by team
	-- 2: it gets a second stair, apart from the first; the first stays as
	-- it was (mended where cut)
	local first = last("blueprint.stair@1", nil);
	BUILT[k3(158, 254, 49)], BUILT[k3(159, 254, 48)], BUILT[k3(160, 254, 47)] = true, true, true;
	run(21);
	BUILT[k3(159, 254, 48)] = nil;
	run(22);
	check(last("blueprint.stair@1", nil) == first, "cut: the first stair as it was");
	local second = last("blueprint.stair2@1", nil);
	check(second ~= nil and second ~= "" and not string.find(second, " 254 ", 1, true)
		and not string.find(second, " 253 ", 1, true) and not string.find(second, " 255 ", 1, true),
		"and a second stair for the team, a row apart at least", second and string.sub(second, 1, 24));
	-- the rows between the two are filled, with what widens the first: one
	-- broad stair when both are up, not two with a slot between them
	do
		local function rows_in(text)
			local rows = {};
			for y in string.gmatch(text, "%d+ (%d+) %d+") do rows[tonumber(y)] = true; end
			return rows;
		end
		local r1, r2, wide = rows_in(first), rows_in(second), rows_in(last("blueprint.widen@1", nil));
		local lo, hi;
		for ya in pairs(r1) do
			for yb in pairs(r2) do
				if (lo == nil or math.abs(yb - ya) < math.abs(hi - lo)) then lo, hi = ya, yb; end
			end
		end
		local n, filled = 0, true;
		for y = math.min(lo, hi) + 1, math.max(lo, hi) - 1 do
			n = n + 1;
			filled = filled and wide[y] == true;
		end
		check(n >= 1 and filled, "the rows between the two stairs: with what widens the first, to be filled",
			string.format("%d between rows %d and %d", n, lo, hi));
		eq(last("fact.widen@1", nil), "1", "and said to build");
	end
	check(string.find(table.concat(LOGGED, "\n"), "was cut", 1, true) ~= nil, "said in the log, with why");
	eq(last("fact.stairs_wanted@1", nil), "1", "and its leaders are told a stair is wanted (a bot leader orders one)");
	eq(last("fact.stairs_wanted@2", nil), "0", "team 2: none wanted");
	-- a bot builds: its blocks are given back (infinite_blocks refills
	-- players behind the botlink's count)
	local restocked = {};
	function restock(pid) restocked[#restocked + 1] = pid; end
	function get_hp() return 70; end
	function get_mag_ammo() return 3; end
	function get_reserve_ammo() return 20; end
	local hp_set, ammo_set;
	function set_hp(pid, hp) hp_set = hp; end
	function set_ammo(pid, m, r) ammo_set = m .. "/" .. r; end
	mod.after.on_block_action(0, {x = 1, y = 1, z = 1}, 0);
	mod.after.on_block_action(1, {x = 1, y = 1, z = 1}, 0);
	eq(#restocked, 1, "a bot that builds is restocked; a person is not");
	eq(hp_set, 70, "its health as it was");
	eq(ammo_set, "3/20", "its ammunition as it was");

	print("\nB2. babel_stairs: the kinds a team's stairs may be, preferred first");
	local function said_log(what) return string.find(table.concat(LOGGED, "\n"), what, 1, true) ~= nil; end
	local function new_map(kinds)
		babel_stairs, BUILT, LOGGED = kinds, {}, {};
		mod.before.finish_map_load();
		run(NOW + 1);
	end
	new_map("corridor");
	local c = last("blueprint.stair@1", nil);
	eq(string.sub(bare(c), 1, 70), "158 255 49; 158 254 49; 158 254 48; 158 254 47; 158 254 46; 158 256 49",
		"a corridor: its lowest step, then the wall beside it on each side, from the step's level up");
	check(select(2, string.gsub(c, " floor", "")) == 48 and not string.find(c, "254 %d+ floor") and not string.find(c, "256 %d+ floor"),
		"a corridor's steps said floors, never its walls");
	check(string.find(c, "; 205 254 2; 205 254 0", 1, true) ~= nil and string.find(c, "205 254 1;", 1, true) == nil
		and string.find(c, "205 256 1", 1, true) == nil,
		"nothing at the platform's level round it (babel refuses it there): beside the top, the wall goes without it");
	eq(last("blueprint.widen@1", nil), "", "nothing to widen: its walls tie each step to the next");
	eq(last("fact.widen@1", nil), "0", "and nothing said to build");
	check(said_log("first stair is corridor, from row 255"), "said in the log: a corridor, on the middle row");
	-- cut: a second corridor, a row apart from the first's walls
	BUILT[k3(158, 255, 49)], BUILT[k3(159, 255, 48)], BUILT[k3(160, 255, 47)] = true, true, true;
	run(NOW + 1);
	BUILT[k3(159, 255, 48)] = nil;
	run(NOW + 1);
	local second = last("blueprint.stair2@1", nil);
	local apart = second ~= nil and second ~= "";
	for y = 253, 257 do apart = apart and not string.find(second, " " .. y .. " ", 1, true); end
	check(apart and string.find(second, " 251 ", 1, true) ~= nil,
		"its second a corridor too, a row apart from the first's walls (row 251: its walls on 250 and 252, 253 between)", second and string.sub(second, 1, 24));
	new_map("tapered corridor straight");
	eq(string.sub(bare(last("blueprint.stair@1", nil)), 1, 23), "158 255 49; 158 254 49;", "the first kind the bots finish: a corridor");
	check(said_log("tapered is no kind of stair the bots finish"), "a kind they do not finish: left out, and said");
	new_map("spiral");
	eq(string.sub(bare(last("blueprint.stair@1", nil)), 1, 11), "204 255 49;", "a spiral asked for: a spiral, its pillar's foot first");
	eq(last("fact.widen@1", nil), "0", "and nothing to widen");
	new_map("tapered");
	eq(string.sub(bare(last("blueprint.stair@1", nil)), 1, 23), "158 255 49; 159 255 49;", "none they finish: straight");
	new_map("straight");
	eq(string.sub(bare(last("blueprint.stair@1", nil)), 1, 23), "158 255 49; 159 255 49;", "straight: as before");
	check(last("blueprint.widen@1", nil) ~= "", "and widened");
	-- random: each map's stair a kind the bots finish, drawn
	local drawn, other = {}, false;
	for _ = 1, 40 do
		new_map("random");
		local head = string.sub(bare(last("blueprint.stair@1", nil)), 1, 23);
		if (head == "158 255 49; 158 254 49;") then drawn.corridor = true;
		elseif (head == "158 255 49; 159 255 49;") then drawn.straight = true;
		else other = true; end
	end
	check(drawn.corridor and drawn.straight and not other, "random: over 40 maps, now a corridor, now a straight stair, nothing else");
	check(said_log("drawn at random"), "and said in the log");

	print("\nB3. ground where the straight stair does not fit: a spiral; and stairs from where men walk to");
	-- the ground of a map in `solid(x, y, z)`, over the flat one or in its place
	local solid_was = is_solid;
	local function on(solid, kinds)
		is_solid = function(p) return BUILT[k3(p.x, p.y, p.z)] == true or solid(p.x, p.y, p.z); end;
		new_map(kinds);
		return bare(last("blueprint.stair@1", nil)), bare(last("blueprint.stair@2", nil));
	end
	local function foot_z(team) return tonumber(string.match(last("place.stair_foot@" .. team, nil), "%S+$")) + 2.25; end
	-- a roof over every row, halfway up each run
	local function roof(x, y, z)
		return z >= 50 or z >= 16 and z <= 17 and (x >= 186 and x <= 194 or x >= 317 and x <= 325);
	end
	for _, kinds in ipairs({"straight", "corridor", "random"}) do
		local a, b = on(roof, kinds);
		check(string.sub(a, 1, 11) == "204 255 49;" and string.sub(b, 1, 11) == "307 255 49;",
			kinds .. ": a roof over every run: a spiral, under the platform's edge", string.sub(a, 1, 24));
	end
	check(said_log("first stair is spiral") and said_log("no clear place for a kind preferred to it"), "said in the log, with why");
	-- a rock in every run, sheer: a stair down onto its top is one no
	-- builder gets to, clear as it is; there is ground behind it, and the
	-- run goes on over the rock to there
	local a = on(function(x, y, z) return z >= 50 or z >= 30 and x >= 165 and x <= 195 and y >= 230 and y <= 281; end, "straight");
	eq(string.sub(a, 1, 11), "145 255 49;", "a sheer rock where every run would end: over it, from the ground behind");
	eq(foot_z(1), 50, "the stair's foot on the ground men walk");
	-- the same with a way up it, two voxels a step: on it, as before
	a = on(function(x, y, z)
		return z >= 50 or x >= 165 and x <= 195 and y >= 230 and y <= 281 and z >= 30
			or x >= 145 and x < 165 and z >= 50 - (x - 144) and y >= 250 and y <= 260;
	end, "straight");
	eq(foot_z(1), 30, "a slope up to it: the stair starts on it");
	-- a floating island over the sea: men walk on it, not on the sea's bed
	a = on(function(x, y, z) return z >= 63 or z == 31 and (x <= 215 or x >= 296); end, "straight");
	eq(foot_z(1), 31, "a floating island: the stair starts on it, not in the sea under it");
	eq(string.sub(a, 1, 11), "177 255 30;", "a straight one, on the middle row");
	-- the sea under the platform's edge, land further out: no spiral's foot
	-- in the water; nothing with a dry foot has room: as it can
	a = on(function(x, y, z)
		return z >= 63 or z >= 50 and (x <= 170 or x >= 341) or roof(x, y, z) and z < 50;
	end, "straight");
	check(string.sub(a, 1, 4) == "158 ", "the only dry feet are a blocked run's: that one, the least in its way", string.sub(a, 1, 24));

	print("\nB4. a stair takes the length there is, from the level the team spawns on");
	-- a stair as it was told: each step beside the last, level with it or a
	-- voxel up, over the ground, its lowest a step up from the foot
	local function climbs(team, solid)
		local text, before, n = last("blueprint.stair@" .. team, nil), nil, 0;
		local fx, fy, fz = string.match(last("place.stair_foot@" .. team, nil), "(%S+) (%S+) (%S+)");
		before = {x = math.floor(fx), y = math.floor(fy), z = fz + 2.25};
		for x, y, z in string.gmatch(text, "(%d+) (%d+) (%d+) floor") do
			x, y, z = tonumber(x), tonumber(y), tonumber(z);
			if (math.abs(x - before.x) + math.abs(y - before.y) ~= 1 or before.z - z > 1 or before.z < z) then
				return false, string.format("%d %d %d after %d %d %d", x, y, z, before.x, before.y, before.z);
			end
			for up = 0, 3 do if (solid(x, y, z - up)) then return false, "in the ground at " .. x; end end
			before, n = {x = x, y = y, z = z}, n + 1;
		end
		return before.z == 2 and (before.x == 205 or before.x == 306), n .. " steps, to z " .. before.z;
	end
	-- each team's tent on a mesa 45 over the low ground, hollow; down its face
	-- ledges a man drops from, one to the next, and does not climb back
	local function mesa(x, y, z)
		x = x > 255 and 511 - x or x;
		if (z >= 62) then return true; end
		if (x <= 124) then return z >= 5 and not (x >= 90 and x <= 120 and z >= 20 and z <= 60); end
		return z >= math.min(50, 5 + 8 * math.floor((x - 121) / 4));
	end
	TENT_Z = 5;
	for _, kinds in ipairs({"straight", "corridor", "random"}) do
		on(mesa, kinds);
		check(foot_z(1) == 5 and foot_z(2) == 5, kinds .. ": a tent on a cliff: its stair from up there, not from the ground under it",
			foot_z(1) .. " " .. foot_z(2));
		local a, why = climbs(1, mesa);
		local b, why2 = climbs(2, mesa);
		check(a and b, kinds .. ": climbed from there to the platform, a voxel a step at most", why .. "; " .. why2);
	end
	check(said_log("from the level its men spawn on"), "said in the log");
	-- a slope down the same face: men walk down it and back up, and a stair
	-- a voxel a step stands on the low ground, the shorter to build
	local function hill(x, y, z)
		x = x > 255 and 511 - x or x;
		return z >= 62 or z >= math.max(5, math.min(50, 5 + 2 * (x - 124)));
	end
	on(hill, "straight");
	eq(foot_z(1), 50, "a slope down: the stair on the low ground, as ever");
	-- a tent low down, a hill, and past it a step down of eight onto ground
	-- still higher than the tent: they do not climb back over it, but they
	-- were not brought under their tent's cliff either (blueresort)
	TENT_Z = 40;
	on(function(x, y, z)
		x = x > 255 and 511 - x or x;
		return z >= (x > 150 and 28 or math.max(20, math.min(40, 40 - 2 * (x - 124))));
	end, "straight");
	check(foot_z(1) == 28 and foot_z(2) == 28, "a step down, over the tent's level: the stair on the ground past it, not up on the hill",
		foot_z(1) .. " " .. foot_z(2));
	-- the shore short of where a run at a voxel a step comes down: it goes on,
	-- level, over the channel to it
	TENT_Z = 30;
	local function channel(x, y, z)
		x = x > 255 and 511 - x or x;
		return z >= 63 or z >= 40 and x <= 150;
	end
	on(channel, "straight");
	eq(foot_z(1), 40, "a channel where the run would end: from the shore, not from the water");
	local ok, why = climbs(1, channel);
	check(ok, "climbed from there to the platform", why);
	-- a ledge two voxels thick out from the level they spawn on, over the low
	-- ground, where a run at a voxel a step comes down into it: under it is
	-- air, and a stair begun there would hang from nothing (Groznii's houses)
	TENT_Z = 52;
	local function ledge(x, y, z)
		x = x > 255 and 511 - x or x;
		return z >= 61 or z >= 52 and x <= 151 or x == 152 and (z == 52 or z == 53);
	end
	for _, kinds in ipairs({"straight", "corridor"}) do
		on(ledge, kinds);
		for team = 1, 2 do
			local x, y, z = string.match(last("blueprint.stair@" .. team, nil), "(%d+) (%d+) (%d+)");
			x, y, z = tonumber(x), tonumber(y), tonumber(z);
			check(ledge(x - 1, y, z) or ledge(x + 1, y, z) or ledge(x, y, z + 1),
				kinds .. ": its first voxel, by a thin ledge, laid against the ground, team " .. team, x .. " " .. y .. " " .. z);
		end
	end
	-- WHERE MEN WALK (lib_walk): no drop that hurts is a walk
	local deep = 0;
	is_solid = function(p) return p.z >= (p.x <= 100 and 20 or p.x <= 110 and 29 or p.x <= 120 and 39 or 48); end
	walk_land({x = 95, y = 256, z = 10}, {x0 = 90, y0 = 250, x1 = 130, y1 = 260}, function(x, y, z) deep = math.max(deep, z); end);
	eq(deep, 29, "a man drops nine, and not ten");
	is_solid = solid_was;
end

print("\nC. the kinds of stair (lib_stairs): each climbable, built support first, its top where asked");
do
	local function flat(x, y) return 50; end        -- the ground's top at z 50 everywhere
	local function key(c) return c.x .. "," .. c.y .. "," .. c.z; end
	local top = {x = 205, y = 255, z = 2};
	local spec = {top = top, dx = -1, rows = {255, 256}, ground = flat};
	for _, kind in ipairs(stair_kinds()) do
		local st, why = stair_lay(kind, spec);
		check(st ~= nil, kind .. ": laid on flat ground", why);
		if (st ~= nil) then
			local cells, climb, room, support, onmap = {}, true, true, true, true;
			for _, c in ipairs(st.cells) do cells[key(c)] = true; end
			-- floors: each beside the last, at most a voxel up, air for a body over it
			for i, p in ipairs(st.steps) do
				local q = st.steps[i - 1];
				if (q ~= nil and (math.abs(p.x - q.x) + math.abs(p.y - q.y) ~= 1 or q.z - p.z > 1 or q.z - p.z < 0)) then
					climb = false;
				end
				for z = p.z - 3, p.z - 1 do
					if (cells[key({x = p.x, y = p.y, z = z})]) then room = false; end
				end
			end
			-- support first: each cell touches the ground or one put before it
			local put = {};
			for _, c in ipairs(st.cells) do
				local ok = c.z + 1 >= 50;
				for _, d in ipairs({{1,0,0},{-1,0,0},{0,1,0},{0,-1,0},{0,0,1},{0,0,-1}}) do
					if (put[key({x = c.x + d[1], y = c.y + d[2], z = c.z + d[3]})]) then ok = true; end
				end
				if (not ok) then support = false; end
				put[key(c)] = true;
				if (c.x >= 206 and c.x <= 305 and c.y >= 240 and c.y <= 271) then onmap = false; end
			end
			local last = st.steps[#st.steps];
			check(climb, kind .. ": each floor beside the last, at most one voxel up");
			check(room, kind .. ": three voxels of air over every floor");
			check(support, kind .. ": every voxel touches the ground or one put before it");
			check(last.x == top.x and last.y == top.y and last.z == top.z, kind .. ": its top where asked");
			check(onmap, kind .. ": nothing on or round the platform");
			print(string.format("    %s: %d floors, %d voxels to build, %d more to widen it", kind, #st.steps, #st.cells, #st.widen));
			if (kind == "tapered") then
				-- one run a level: the cells of a level come together, a straight line
				local levels, runs = {}, true;
				for i, c in ipairs(st.cells) do
					local n = st.cells[i + 1];
					if (n ~= nil and n.z == c.z and (n.x - c.x ~= 1 or n.y ~= c.y)) then runs = false; end
					if (levels[c.z] == "done") then runs = false; end
					if (n == nil or n.z ~= c.z) then levels[c.z] = "done"; end
				end
				check(runs, "tapered: each level one straight line, laid once");
			end
			if (kind == "switchback" or kind == "spiral") then
				local far = 0;
				for _, c in ipairs(st.cells) do far = math.max(far, top.x - c.x); end
				check(far <= 5, kind .. ": in a few columns from the platform's edge (" .. far .. ")");
			end
		end
	end
	local _, why = stair_lay("switchback", {top = top, dx = -1, rows = {255}, ground = flat});
	check(why ~= nil, "a switchback with no second row: not laid, and why", why);
end

mod.on_unload();
eq(gamemode_shotguns, nil, "and unloaded, the next gamemode has its say");

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures == 0 and 0 or 1);
