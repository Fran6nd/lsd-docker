-- babel_world_test.lua -- the bot engine's simulated babel says what babel says
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/babel_world_test.lua      (from the repository root)
--
-- The engine's tests play babel on a simulated server whose babel is
-- rewritten in C (bot/tests/babel_world.h). bot/tests/babel_world.fixture is
-- what that C says, state by state: the ground, what stands, every setting
-- sent to the bots, every edit refused. Here the REAL scripts -- babel_plus
-- and lib_stairs, upstream's babel and babel_protect -- run on the same
-- ground and the same stairs, and must say the same: no key more, none
-- less, no other value. A change of the scripts fails this test until
-- babel_world.h follows it; a change of babel_world.h fails its own
-- (babel_parity_test) until the fixture is written again, and then this.
-- The fixture says WORLDS: the mode on the same ground with each kind of
-- stair the sim lays (babel_stairs: straight,
-- corridor, spiral), each laid from nothing by the scripts loaded anew.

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

-- said by one side only, and why that is right
local SIM_ONLY = {tree = "the server's own setting (bot_tree), not babel_plus's"};

--============================ THE FIXTURE ==============================--
local GROUND, SOLID, TENTS = {}, {}, nil;
local WORLDS, MAY, GRID = {{kinds = "straight", states = {}}}, {}, nil;
local function k3(x, y, z) return (z * 512 + y) * 512 + x; end
do
	local st;
	for line in io.lines("bot/tests/babel_world.fixture") do
		local word, rest = string.match(line, "^(%S+)%s?(.*)$");
		if (word == "ground") then
			local y, x0, tops = string.match(rest, "^(%d+) (%d+) (%S+)$");
			y, x0 = tonumber(y), tonumber(x0);
			for i = 1, #tops do GROUND[y * 512 + x0 + i - 1] = string.byte(tops, i) - string.byte("0"); end
		elseif (word == "tents") then
			local v = {};
			for n in string.gmatch(rest, "%S+") do v[#v+1] = tonumber(n); end
			TENTS = {{x = v[1], y = v[2], z = v[3]}, {x = v[4], y = v[5], z = v[6]}};
		elseif (word == "world") then
			WORLDS[#WORLDS+1] = {kinds = rest, states = {}};
		elseif (word == "state") then
			local t, name = string.match(rest, "^(%d+) (.*)$");
			st = {t = tonumber(t), name = name, edits = {}, sets = {}};
			local states = WORLDS[#WORLDS].states;
			states[#states+1] = st;
		elseif (word == "+" or word == "-") then
			local v = {word == "+"};
			for n in string.gmatch(rest, "%S+") do v[#v+1] = tonumber(n); end
			st.edits[#st.edits+1] = v;
		elseif (word == "intel") then
			local pid = string.match(rest, "^pid (%d+)$");
			local x, y, z = string.match(rest, "^(%S+) (%S+) (%S+)$");
			st.intel = pid and tonumber(pid) or {x = tonumber(x), y = tonumber(y), z = tonumber(z)};
		elseif (word == "set") then
			local key, value = string.match(rest, "^([^=]+)=(.*)$");
			st.sets[key] = value;
		elseif (word == "grid") then
			GRID = {};
			for list in string.gmatch(rest, "%S+") do
				local l = {};
				for n in string.gmatch(list, "%d+") do l[#l+1] = tonumber(n); end
				GRID[#GRID+1] = l;
			end
		elseif (word == "may") then
			local action, team, answers = string.match(rest, "^(%d) (%d) (%d+)$");
			MAY[#MAY+1] = {action = tonumber(action), team = tonumber(team), answers = answers};
		end
	end
end

--============================= THE SERVER ==============================--
local function hooks() return {before = {}, after = {}, next = {}}; end
function init_mod()
	local m = hooks();
	m.impl, m.late, m.early, m.xearly = hooks(), hooks(), hooks(), hooks();
	return m;
end
function getcfg(key, default)
	if (_G[key] == nil) then _G[key] = default; end
end
PID_BROADCAST, MAX_PLAYERS = 0x20000000, 64;
TEAMPLAY_FOREVER = math.huge;
local NOW, INTEL = 0, nil;
-- twenty engine bots a team: pids 0..19 team 1, 20..39 team 2
function get_team(pid) return pid < 20 and 1 or 2; end
function piditer()
	local i = -1;
	return function() i = i + 1; if (i < 40) then return i; end end;
end
function bot_get() return {data = {botlink = true}}; end
function botlink_alive() return true; end
function is_joined() return true; end
function is_alive() return true; end
function has_cap() return false; end
function get_position() return {x = 1, y = 1, z = 1}; end
function get_anon_pid() return -1; end
function get_time() return NOW; end
function get_tentloc() return TENTS; end
function get_1intel_loc() return INTEL; end
function log() end
function register_command() end
function l10n_send_chat() end
function teamplay_listen_ready() end
function teamplay_mark() end
function teamplay_clear() end
function get_team_color() return {r = 0, g = 0, b = 0}; end
function set_block_color() end
function iter_block_line(a) local n = 0; return function() n = n + 1; if (n == 1) then return a; end end; end
function is_solid(p)
	local e = SOLID[k3(p.x, p.y, p.z)];
	if (e ~= nil) then return e; end
	local g = GROUND[p.y * 512 + p.x];
	if (g == nil) then error(string.format("the fixture's ground does not reach column %d %d", p.x, p.y)); end
	return p.z >= g;
end
local SETS;
function botlink_set(key, value, pid)
	assert(pid == nil, "a setting for one bot: the sim says none");
	SETS[key] = tostring(value);
	return true;
end

dofile("catalog/libs/walk/lib_walk.lua");
dofile("catalog/libs/stairs/lib_stairs.lua");
local babel, protect, plus;
-- the mode loaded anew, as on a server started with these kinds of stair
local function load(kinds)
	babel_stairs = kinds;
	babel = dofile("lsd/scripts/babel.lua");
	protect = dofile("lsd/scripts/babel_protect.lua");
	plus = dofile("catalog/gamemodes/babel/babel_plus.lua");
	if (plus.on_load) then plus.on_load(); end
	if (plus.before.finish_map_load) then plus.before.finish_map_load(); end
	SOLID, SETS = {}, {};
end

--============================ WHAT IS SAID =============================--
-- the same value: numbers as numbers, a list whatever its last separator
local function same(a, b)
	if (a == b) then return true; end
	local x, y = tonumber(a), tonumber(b);
	return x ~= nil and y ~= nil and math.abs(x - y) < 1e-9;
end
local function short(v) return v == nil and "not said" or #v > 60 and string.sub(v, 1, 57) .. "..." or v; end

local nstates = 0;
for _, world in ipairs(WORLDS) do
load(world.kinds);
print("\n== babel_stairs = " .. world.kinds);
for _, st in ipairs(world.states) do
	nstates = nstates + 1;
	print("\n" .. st.name);
	for _, e in ipairs(st.edits) do
		for z = e[4], e[7] do for y = e[3], e[6] do for x = e[2], e[5] do SOLID[k3(x, y, z)] = e[1]; end end end
	end
	INTEL, NOW = st.intel, st.t;
	plus.after.tick();
	local keys = {};
	for key in pairs(SETS) do keys[#keys+1] = key; end
	for key in pairs(st.sets) do if (SETS[key] == nil) then keys[#keys+1] = key; end end
	table.sort(keys);
	for _, key in ipairs(keys) do
		if (SIM_ONLY[key]) then
			check(SETS[key] == nil, key .. ": the sim's alone, " .. SIM_ONLY[key]);
		else
			check(st.sets[key] ~= nil and SETS[key] ~= nil and same(st.sets[key], SETS[key]), key,
				string.format("babel_plus: %s; the sim: %s", short(SETS[key]), short(st.sets[key])));
		end
	end
end
end
check(nstates >= 9 and #WORLDS == 3, "the fixture has its worlds and their states", #WORLDS .. " worlds, " .. nstates .. " states");

--=========================== WHAT IS REFUSED ===========================--
-- each edit put to the scripts as the server puts it: a man's own action
-- through on_block_action, a grenade's crater through block_action and
-- block_action_rm, and the one question (may_edit_block)
local passed;
local function pass() passed = true; return 1; end
babel.early.next.on_block_action, protect.early.next.on_block_action = pass, pass;
babel.early.next.block_action, protect.early.next.block_action = pass, pass;
babel.next.block_action_rm = pass;
plus.next.may_edit_block = function() return true; end
local function goes(fn, ...) passed = false; fn(...); return passed; end
local PID = {[1] = 3, [2] = 23};
local function allowed(action, team, pos)
	local pid = PID[team];
	if (pid ~= nil and action <= 2 and not (goes(babel.early.on_block_action, pid, pos, action)
			and goes(protect.early.on_block_action, pid, pos, action))) then return false; end
	if (action == 3 and not (goes(babel.early.block_action, pos, 3, pid) and goes(protect.early.block_action, pos, 3, pid))) then return false; end
	if (action ~= 0 and not goes(babel.block_action_rm, pos, action, pid or -1)) then return false; end
	return action > 1 or plus.may_edit_block(pid, pos, action);
end
print("\nwho may edit what, round the platform and the tower areas");
for _, m in ipairs(MAY) do
	local at, wrong, first = 0, 0, nil;
	for _, x in ipairs(GRID[1]) do for _, y in ipairs(GRID[2]) do for _, z in ipairs(GRID[3]) do
		at = at + 1;
		local sim, real = string.sub(m.answers, at, at) == "1", allowed(m.action, m.team, {x = x, y = y, z = z});
		if (sim ~= real) then
			wrong = wrong + 1;
			first = first or string.format("first at %d %d %d: the scripts %s it, the sim %s", x, y, z,
				real and "allow" or "refuse", sim and "allows" or "refuses");
		end
	end end end
	check(wrong == 0 and at == #m.answers and at > 0, string.format("%s by %s: %d voxels",
		({[0] = "a block", "a block taken", "a spade's three", "a grenade"})[m.action],
		m.team == 0 and "nobody" or "a man of team " .. m.team, at), string.format("%d differ, %s", wrong, tostring(first)));
end
check(#MAY == 9, "the fixture has its answers", #MAY);

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures == 0 and 0 or 1);
