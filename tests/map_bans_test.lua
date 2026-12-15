-- map_bans_test.lua -- a map that kills whoever spawns on it is banned
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/map_bans_test.lua      (from the repository root)
--
-- The module against a stubbed server that plays as the real one does: a
-- rotation whose advance_map loads the next map through the module's
-- load_map, water that hurts through its damage_player, deaths through
-- its kill hook.
local failures, checks = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then print("  PASS " .. what);
	else failures = failures + 1; print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or "")); end
end

--============================= STUBS ================================--
PID_BROADCAST = 0x20000000;
function init_mod()
	return {impl = {}, after = {}, before = {}, next = {}, early = {}, xearly = {next = {}},
		late = {before = {}, after = {}, next = {}}};
end
function getcfg(k, d) if (_G[k] == nil) then _G[k] = d; end end
local LOG = {};
function log(...) LOG[#LOG+1] = string.format(...); end
local function logged(what) return string.find(table.concat(LOG, "\n"), what, 1, true) ~= nil; end
local NOW = 100;
function get_time() return NOW; end
function get_name(i) return "P" .. i; end
-- 0..5: team 1; 6..11: team 2
function get_team(i) return i < 6 and 1 or 2; end
local ALIVE = {};
function is_alive(i) return ALIVE[i] == true; end
local cmds = {};
function register_command(c) local n = c.name; if (type(n) ~= "table") then n = {n}; end for _, x in ipairs(n) do cmds[x] = c; end end
function cmd_assert(pid, cmd, ok) if (not ok) then error("usage") end end

local FILE = os.tmpname();
os.remove(FILE);
map_bans_file = FILE;

local L = dofile("tests/support/l10n_env.lua").load{};
local mod;
local LOADED;        -- the maps the core was given, in order
local HEARD;         -- the maps the other scripts' load_map hooks were told of
local idx;
map_queue = {"lake", "hills", "river"};
function advance_map()
	local name = map_queue[idx];
	idx = idx % #map_queue + 1;
	load_map(name);
end
-- the module loaded as on a server start: the list read from its file
local function start()
	mod = dofile("catalog/tools/map_bans/map_bans.lua");
	LOADED, HEARD, idx, LOG = {}, {}, 1, {};
	-- the chain as the core links it (core.lua, process_before_after): the
	-- module's xearly link first, then the other scripts' before hooks
	-- (map_meta's reads the metadata and names the map to the players),
	-- the load, and the after hooks -- the module's own among them
	check(mod.load_map == nil and mod.before.load_map == nil,
		"(no load_map beside after.load_map in one table: the core would keep one of them)");
	mod.xearly.next.load_map = function(name)
		HEARD[#HEARD+1] = name;
		LOADED[#LOADED+1] = name;
		mod.after.load_map();
		return 0;
	end
	mod.next.damage_player = function() end
	function load_map(name) return mod.xearly.load_map(name); end
	mod.on_load();
end
local function playing() return LOADED[#LOADED]; end
local function tick(secs)
	for _ = 1, (secs or 1) do NOW = NOW + 1; mod.after.tick(); end
end
local function spawn(pid) ALIVE[pid] = true; mod.after.spawn_player(pid); end
local function hurt(pid, type) mod.damage_player(pid, 100, type or 4, pid); end
local function die(pid, type) ALIVE[pid] = false; mod.after.kill(pid, type or 4, pid); end
-- a spawn in water that hurts: hurt at once, dead a second later
local function drowned(pid) spawn(pid); hurt(pid); tick(1); die(pid); end
local function last() return L.chat[#L.chat] and L.chat[#L.chat].text or ""; end

--============================= CHECKS ===============================--
print("\n1. a map that kills every spawn is banned, and the next loaded");
start();
advance_map();
check(playing() == "lake", "the rotation's first map plays");
for pid = 0, 4 do drowned(pid); end
tick(1);
check(playing() == "lake", "five spawns killed: not yet");
drowned(5);
check(playing() == "lake", "the sixth: nothing inside the kill itself");
tick(1);
check(playing() == "hills", "then the next map is loaded", playing());
check(last() == "lake kills whoever spawns on it: it is banned from this server. On to the next map.", "everybody is told", last());
check(logged("lake banned: killed 6 spawns of team 1, each within 10 s, and nobody of it lived"), "and the log says why");
local f = io.open(FILE); local text = f and f:read("*a") or ""; if (f) then f:close(); end
check(string.find(text, "^lake\tkilled 6 spawns") ~= nil, "kept in the file: its name, a tab, why", text);

print("\n2. banned for good: the rotation passes over it");
advance_map();   -- river
advance_map();   -- lake: banned -> hills
check(playing() == "hills" and LOADED[#LOADED-1] == "river", "after river, hills: lake is not loaded", table.concat(LOADED, " "));
check(logged("lake is banned"), "said in the log");
local heard = false;
for i = 2, #HEARD do heard = heard or HEARD[i] == "lake"; end
check(not heard, "and no other script hears of it: its metadata unread, its name untold", table.concat(HEARD, " "));
check(load_map("maps/lake.vxl") == 0 and playing() == "river", "nor by its path (an admin's /loadmap, /va's map): the next instead", playing());
start();
advance_map();
check(playing() == "hills", "after a restart too: the list is read from its file", playing());

print("\n3. what is not the map killing everyone");
-- somebody of the team lived: water one can walk out of
spawn(0); hurt(0); tick(11);
for pid = 1, 5 do drowned(pid); drowned(pid); end
tick(2);
check(playing() == "hills", "one survivor clears the team: ten drowned after it, no ban", playing());
advance_map();   -- river: a new map, counted anew
for pid = 0, 5 do spawn(pid); tick(1); die(pid, 0); end
tick(2);
check(playing() == "river", "shot at the spawn: not the map");
for pid = 0, 5 do spawn(pid); tick(4); hurt(pid); tick(1); die(pid); end
tick(2);
check(playing() == "river", "a fall five seconds after spawning: not hurt at the spawn");
for pid = 0, 5 do spawn(pid); hurt(pid); tick(11); die(pid); end
tick(2);
check(playing() == "river", "hurt at the spawn, dead after map_bans_secs: lived");

print("\n4. each team counted alone: a map that kills one team is banned");
advance_map();   -- (lake: banned) hills
check(playing() == "hills", "(hills plays)", playing());
spawn(0); tick(11);                       -- team 1 lives
for pid = 6, 11 do drowned(pid); end      -- team 2 dies at its spawn
tick(1);
check(playing() == "river" and logged("hills banned: killed 6 spawns of team 2"), "team 2's spawn kills: banned", playing());

print("\n5. every map banned: the last is loaded all the same");
cmds.banmap.func(40, {"river"});
check(last() == "river is banned.", "/banmap river", last());
check(playing() ~= nil and logged("every map tried is banned"), "a map plays, and the log says so", playing());
local n = #LOADED;
advance_map();
check(#LOADED == n + 1, "and again at the next change: one map loaded, no loop");

print("\n6. the commands");
L.sent = {};
cmds.bannedmaps.func(40, {});
local lines = {};
for _, s in ipairs(L.sent) do lines[#lines+1] = s.text; end
check(#lines == 3 and string.find(lines[1], "^hills: killed 6") ~= nil and string.find(lines[3], "^river: banned by the console") ~= nil,
	"/bannedmaps: each with why, in name order", table.concat(lines, " | "));
cmds.unbanmap.func(40, {"lake"});
check(last() == "lake is no longer banned.", "/unbanmap lake", last());
cmds.unbanmap.func(40, {"lake"});
check(last() == "lake is not banned.", "twice: not banned");
idx = 1;
advance_map();
check(playing() == "lake", "and it plays again", playing());
cmds.banmap.func(0, {});
check(last() == "lake is banned." and playing() ~= "lake" and logged("lake banned: banned by P0"), "/banmap with no name: the map playing, and on to the next", playing());
cmds.unbanmap.func(40, {"lake"}); cmds.unbanmap.func(40, {"hills"}); cmds.unbanmap.func(40, {"river"});
cmds.bannedmaps.func(40, {});
check(last() == "No map is banned.", "none left", last());

os.remove(FILE);
print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
