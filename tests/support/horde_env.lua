-- horde_env.lua -- the core under a zombie gamemode, for its tests
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- The core's own hook chain (lsd/scripts/core.lua through core_env.lua), as
-- a server runs it: upstream's team_balance and command_switch, lib_team_lock,
-- lib_teams_and_scores (the real one: the scoreboard asked of it is read off
-- the bytes a client is sent) and lib_horde loaded, and what reaches the
-- bottom of each chain -- the C core's -- recorded or answered by a stub.
--
--   local T = dofile("tests/support/horde_env.lua");
--   T.load("zombie_sanctuary")     the gamemode, over them
--   T.with_map([home])             and a map, intels and ctf under it, people
--                                  put at `home`
--
-- T has what the stubs keep (players, bots, made, settings, captured ...) and
-- the helpers; T.now is the clock.
local T = {passed = 0, failed = 0};
function T.check(ok, what)
	if (ok) then T.passed = T.passed + 1; print("  PASS " .. what);
	else T.failed = T.failed + 1; print("  FAIL " .. what); end
end
function T.done()
	T.L.clean(T.check);
	print(string.format("\n%d passed, %d failed", T.passed, T.failed));
	os.exit(T.failed == 0 and 0 or 1);
end

--============================= THE CORE =============================--
MAX_PLAYERS = 64;
PID_BROADCAST = 0x20000000;
local L = dofile("tests/support/l10n_env.lua").load{};
L.pids = {0, 1, 2, 3, 4, 5, 6, 50};

local players = {};   -- pid -> {team, gun, joined, alive, score, ammo}
local bots = {};      -- pid -> {team, data}
local core = {};      -- what reached the C core: {name, pid, team, gun}
T.now = 1000;
local names = {"Blue", "Green"};
local made, removed, settings, spawned = {}, {}, {}, {};
T.engine = true;     -- can a bot be added
T.link = false;      -- the link file: made for the first bot, as lib_botlink makes it
local tools = {};

function piditer()
	local list = {};
	for pid in pairs(players) do list[#list + 1] = pid; end
	table.sort(list);
	local k = 0;
	return function() k = k + 1; return list[k]; end
end
function get_time() return T.now; end
function is_connected(pid) return players[pid] ~= nil; end
function is_joined(pid) return players[pid] ~= nil and players[pid].joined; end
function get_inputs(pid) return players[pid].keys or 0; end
function is_alive(pid) return players[pid] ~= nil and players[pid].alive; end
function get_team(pid) return players[pid].team; end
function get_next_team(pid) return players[pid].team; end
function get_gun(pid) return players[pid].gun; end
function get_next_gun(pid) return players[pid].gun; end
function get_name(pid) return "P" .. pid; end
function get_score(pid) return players[pid].score; end
function get_team_name(team) return names[team]; end
function set_team_name(team, name) names[team] = name; end
T.meta = {};          -- the map's own, of its .txt
function get_map_meta() return T.meta; end
function objgrav(p) return p; end
function drop_move_intel() end
function masterlist_set_gamemode(name)      -- the core's: eight bytes, the last a 0
	assert(#name < 8, "masterlist_set_gamemode: gamemode length should be less than 8");
	T.listed_as = name;
end
function set_ammo(pid, mag, reserve) players[pid].ammo = {mag, reserve}; end
local commands = {};
function register_command(cmd) commands[cmd.name] = cmd; end
function cmd_assert(pid, cmd, ok) assert(ok); end
function get_arg_pid_opt(name, pid, cmd, arg) return arg ~= nil and tonumber(arg) or nil; end

-- lib_bot's and lib_botlink's
function bot_is_bot(pid) return bots[pid] ~= nil; end
function bot_get(pid) return bots[pid]; end
function botlink_alive() return T.engine and T.link; end
function botlink_add(opts)
	if (not T.engine) then return nil; end
	T.link = true;
	local pid = 10;
	while (players[pid] ~= nil) do pid = pid + 1; end
	if (pid > 40) then return nil; end
	bots[pid] = {team = opts.team, data = {botlink = true}};
	players[pid] = {team = opts.team, gun = 0, joined = true, alive = true, score = 0};
	made[#made + 1] = {pid = pid, team = opts.team, tree = opts.tree, name = opts.name, level = opts.level};
	return pid;
end
function botlink_remove(pid)
	bots[pid], players[pid] = nil, nil;
	removed[#removed + 1] = pid;
end
local at_pid = {};
function get_position(pid)      -- a table of its own each time, as the core's: lib_ctf writes in it
	local p = at_pid[pid] or {x = 200.5, y = 200.5, z = 40};
	return {x = p.x, y = p.y, z = p.z};
end
T.stands = {};        -- what the engine is told stands
function botlink_stands(blocks) T.stands = blocks; end
function botlink_set(key, value, pid) settings[#settings + 1] = {key, value, pid}; end
function team_balance_noop() end

-- lib_night's
T.sky, T.skies = false, 0;
function daytime_is_night() return T.sky; end
function daytime_set_night(on) T.sky = on; T.skies = T.skies + 1; end

-- the C core's, at the bottom of each chain
server = {};
function server.on_join(pid, team, gun, name)
	core[#core + 1] = {"on_join", pid, team, gun};
	players[pid].team, players[pid].gun, players[pid].joined = team, gun, true;
end
function server.on_switch(pid, team, gun)
	core[#core + 1] = {"on_switch", pid, team, gun};
	players[pid].team, players[pid].gun = team, gun;
end
T.drawn = 0;     -- how often every client was told a tool (each time, it plays the sound of it)
function server.on_tool_change(pid, tool) tools[pid] = tool; T.drawn = T.drawn + 1; end
function get_tool(pid) return tools[pid] or 2; end   -- the core's: the gun, on a spawn
local grenades = {};
function server.on_grenade(pid) grenades[#grenades + 1] = pid; end
function server.get_spawn_position(pid) return {x = 1, y = 2, z = 3}; end
function server.get_spawn_time(pid) return 12345; end
function server.may_edit_block(who, pos) return pos.x ~= T.protected; end
function server.kill(pid, ktype, killer) players[pid].alive = false; after_player_destroy(pid); end
function server.after_player_destroy(pid) end
function server.spawn_player(pid, pos)
	players[pid].alive = true;
	spawned[#spawned + 1] = pid;
	if (T.on_spawn ~= nil) then T.on_spawn(pid, pos); end
end
T.restocks = {};
function server.restock(pid) players[pid].hp = 100; T.restocks[pid] = (T.restocks[pid] or 0) + 1; end
function server.tick() end
function server.after_map_altered() end       -- lib_ctf's
local function hurt(pid, hp, ktype, by)
	players[pid].hp = (players[pid].hp or 100) - hp;
	if (players[pid].hp <= 0) then kill(pid, ktype, by); end
end
function server.damage_player(pid, hp, ktype, by) hurt(pid, hp, ktype, by); end
function server.damage_player_directional(pid, hp, pos, ktype, by) hurt(pid, hp, ktype, by); end
-- the waves' sections keep a map
T.on_rm, T.on_build, T.on_cull, T.on_map_done = function() return 0; end, function() end, function() end, function() end;
function server.block_action_rm(pos) return T.on_rm(pos); end
function server.block_action_cull() T.on_cull(); end
function server.finish_cull() end
function server.block_action(pos, type, from)
	if (type == 0) then T.on_build(pos); else block_action_cull(pos, block_action_rm(pos, type, from)); end
end
function server.on_disconnect(pid) end
function server.finish_map_load() T.on_map_done(); end
T.on_pickup, T.on_capture, T.on_drop = function() end, function() end, function() end;      -- the waves' sections keep the intels
function server.pickup_intel(pid) core[#core + 1] = {"pickup", pid}; T.on_pickup(pid); end
function server.drop_intel(pid, pos) T.on_drop(pid, pos); end
function server.capture_intel(pid, win) T.captured = {pid = pid, win = win}; T.on_capture(pid, win); end
function server.send_connected_players(pid) core[#core + 1] = {"existing", pid}; end
function server.send_state(pid) core[#core + 1] = {"state", pid}; end
function server.on_any_packet(pid, data) return 1; end

-- lib_ext's, and what lib_teams_and_scores reads of the core
T.ext = {};           -- what it registered: ready, floor
local speaks = {};        -- pid -> it negotiated Teams and Scores
T.wire = {};          -- {to, data}: the extension's packets
function ext_register(name, id, version, ready, title, floor)
	T.ext = {id = id, version = version, ready = ready, floor = floor};
end
function ext_supported(pid, id) return speaks[pid] and id == 0x37 and 1 or nil; end
function server.send_packet(pid, data) T.wire[#T.wire + 1] = {pid, data}; end
function pid_connected_table() return {}; end
function get_team_score(team) return 0; end
function get_max_score() return 10; end
function get_team_color(team) return team == 1 and {r = 1, g = 2, b = 3} or {r = 4, g = 5, b = 6}; end

dofile("tests/support/core_env.lua").load();
SPECTATOR = 256;   -- lua.c's
function log() end

local function load_mod(path)
	local m = dofile(path);
	m.name = path:match("([^/]+)%.lua$");
	register(m);
	return m;
end
local function connect(pid)
	players[pid] = {team = SPECTATOR, gun = 0, joined = false, alive = false, score = 0};
end
local function person(pid, team)
	connect(pid);
	on_join(pid, team or 1, 0, "P" .. pid);
	players[pid].alive = true;
end
local function reset() for k in pairs(core) do core[k] = nil; end L.reset(); end
local function told(pid, pattern)
	for _, c in ipairs(L.chat) do
		if ((c.to == pid or c.to == PID_BROADCAST) and c.text ~= nil and string.find(c.text, pattern, 1, true)) then
			return true;
		end
	end
	return false;
end
local function last_core() return core[#core]; end
local function step(secs) T.now = T.now + (secs or 1); tick(); end
local function on_team(team)
	local n = 0;
	for pid, b in pairs(bots) do if (players[pid].team == team) then n = n + 1; end end
	return n;
end

local function flat(a, b) return math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2); end
-- a setting of the engine as last told: a bot's, or the world's
local function told_of(key, pid)
	local v;
	for _, s in ipairs(settings) do if (s[1] == key and s[3] == pid) then v = s[2]; end end
	return v;
end

load_mod("lsd/scripts/team_balance.lua");
load_mod("lsd/scripts/command_switch.lua");
load_mod("catalog/libs/team_lock/lib_team_lock.lua");
load_mod("catalog/extensions/teams_and_scores/lib_teams_and_scores.lua");
load_mod("catalog/libs/walk/lib_walk.lua");
package.loaded.lib_bulk_destroy = load_mod("lsd/scripts/lib_bulk_destroy.lua");
local lib = load_mod("catalog/libs/horde/lib_horde.lua");
load_mod("catalog/libs/sanctuary/lib_sanctuary.lua");

-- the gamemode `id`, over the library
function T.load(id)
	T.mod = load_mod("catalog/gamemodes/" .. id .. "/" .. id .. ".lua");
	return T.mod;
end
-- both of them taken away, and put back
function T.leave() if (T.mod.on_unload ~= nil) then T.mod.on_unload(); end lib.on_unload(); end
function T.back() lib.on_load(); if (T.mod.on_load ~= nil) then T.mod.on_load(); end end

-- the catalog, as lsdctl reads it, and the defaults of the questions of `id`
C = dofile("catalog/core/catalog.lua");
local function open_catalog()
	return C.open({"catalog"}, {
		exists = function(p) local r = os.execute("test -e '" .. p .. "'"); return r == 0 or r == true; end,
		dirs = function(p)
			local t = {};
			for n in io.popen("cd '" .. p .. "' && for d in */; do [ -d \"$d\" ] && echo \"${d%/}\"; done"):lines() do t[#t+1] = n; end
			local i = 0;
			return function() i = i + 1; return t[i]; end;
		end,
		loadfile = loadfile,
	});
end
function T.entry(id)
	local e = open_catalog():get(id);
	local defaults, needs = {}, {};
	for _, q in ipairs(e.questions) do defaults[q.key] = q.default; end
	for _, r in ipairs(e.requires) do needs[r] = true; end
	return e, defaults, needs;
end

-- THE MAP, for a game of waves: land with what stands in it, the tents, the
-- intels, the real ctf and restock, a bot's level, everybody's health
function T.with_map(home)
	-- lib_ctf's tent, lib_botlink's level, and the core's health, restock and intels
	T.tent, T.put_tent = {x = 200, y = 256, z = 50}, {x = 200, y = 256};
	function get_tentloc() return {T.tent, {x = 440, y = 256, z = 50}}; end
	function move_tent(team, pos) if (team == 1) then T.tent = pos; end end
	function get_col_top(p) local z = p.z; while (z > 0 and is_solid({x = p.x, y = p.y, z = z - 1})) do z = z - 1; end return z; end
	local intel = {{x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}};     -- each a place, or the pid that has it
	function get_intelloc() return {intel[1], intel[2]}; end
	function move_intel(team, pos) intel[team] = pos; end
	T.on_drop = function(pid, pos) intel[3 - players[pid].team] = pos; end
	T.on_pickup = function(pid) intel[3 - players[pid].team] = pid; end
	T.on_capture = function(pid) intel[3 - players[pid].team] = {x = 0, y = 0, z = 0}; end
	T.walls = {};          -- lib_block_filter's: "x y z" -> the team that built it
	function block_team(x, y, z) return T.walls[x .. " " .. y .. " " .. z]; end
	local level_of = {};
	function botlink_level(pid, level) level_of[pid] = level; return level; end
	function get_hp(pid) return players[pid].hp or 100; end
	function set_hp(pid, hp) players[pid].hp = hp; end
	-- the map: `land`, less the voxels gone and with those laid (each its
	-- colour), as long as it is out
	T.land = function(p) return p.z >= 50; end    -- flat, at the tent's level
	T.gone, T.laid, T.edits_as_server, T.culled, T.map_done = {}, {}, 0, 0, 0;
	local function vox(p) return (math.floor(p.z) * 512 + math.floor(p.y)) * 512 + math.floor(p.x); end      -- as the core, any place in it
	is_solid = function(p) return p.z >= 63 or (p.z >= 0 and (T.laid[vox(p)] ~= nil or T.land(p) and not T.gone[vox(p)])); end
	T.serving = false;
	function server_edit(fn, ...) T.serving = true; fn(...); T.serving = false; end   -- lib_block_filter's
	function get_anon_pid() return 255; end
	local ink;
	function set_block_color(_, color) ink = color; end
	T.on_build = function(pos) T.laid[vox(pos)] = ink; end
	T.on_rm = function(pos)
		if (not is_solid(pos)) then return 0; end
		assert(T.serving and pos.z < 63 and (T.map_done == 0 or pos.z == 61), "cut as the server, over the map's bottom, before the map is given out (a bridge's block: whenever)");
		T.gone[vox(pos)], T.laid[vox(pos)] = true, nil;
		T.edits_as_server = T.edits_as_server + 1;
		return 1;
	end
	T.on_cull = function() T.culled = T.culled + 1; end
	T.on_map_done = function() T.map_done = T.map_done + 1; end
	function get_floor(p)
		for z = p.z, 63 do if (is_solid({x = p.x, y = p.y, z = z})) then return z; end end
		return 64;
	end
	bot_can_see = function() return true; end
	T.on_spawn = function(pid, pos) players[pid].hp, at_pid[pid] = 100, pos; end
	local real_add = botlink_add;
	function botlink_add(opts)      -- a bot spawns where the chain says, as lib_bot has it
		local pid = real_add(opts);
		if (pid ~= nil) then level_of[pid] = opts.level; at_pid[pid] = get_spawn_position(pid); end
		return pid;
	end
	local FLOOR = 62;          -- the mode's: the sanctuary's floor
	local HOME = home or {x = 200.5, y = 256.5, z = FLOOR - 2.251};  -- where people are put: in the sanctuary
	local AWAY = {x = 300.5, y = 256.5, z = 50 - 2.251};     -- and not
	local function zombies()
		local list = {};
		for pid in piditer() do
			if (bots[pid] ~= nil and players[pid].team == 2 and players[pid].alive) then list[#list + 1] = pid; end
		end
		return list;
	end
	-- the real ctf under the mode, and the core's restock at a tent. The map's own
	-- place for the tent, said after ctf's
	local place = init_mod();
	place.name = "place";
	function place.before.finish_map_load() T.tent = {x = T.put_tent.x, y = T.put_tent.y, z = 50}; end
	register(place);
	function pid_spawn_table(v) return setmetatable({}, {__index = function() return v; end}); end
	getcfg("lib_ctf_tent_radius", 3);
	load_mod("lsd/scripts/lib_ctf.lua");
	load_mod("lsd/scripts/ctf.lua");
	load_mod("lsd/scripts/restock.lua");
	local function run(secs) for _ = 1, secs do step(1); end end
	local function park(pids, pos) for _, pid in ipairs(pids) do at_pid[pid] = pos; end end
	-- he walks over the crate, the others at home, and home with it
	local function take(pid)
		for other in piditer() do
			if (bots[other] == nil and players[other].alive) then at_pid[other] = HOME; end
		end
		at_pid[pid] = {x = intel[2].x, y = intel[2].y, z = intel[2].z - 2.25};
		step(0.1);
	end
	local function bring(pid) take(pid); at_pid[pid] = HOME; step(0.1); end
	local function crate_dist() return flat(intel[2], {x = 200, y = 256}); end
	-- out of play it is out of the map: no place on a client's map, nor for a bot
	local function crate_out() return type(intel[2]) == "number" or intel[2].x < 512; end
	-- a new map, with these people on it, at home, and nobody else
	local function new_map(...)
		for pid in pairs(players) do
			if (bots[pid] == nil) then on_disconnect(pid); players[pid] = nil; end
		end
		T.gone, T.laid, T.edits_as_server, T.culled, T.map_done = {}, {}, 0, 0, 0;
		finish_map_load();
		T.captured = nil;
		reset();
		for _, pid in ipairs{...} do person(pid); at_pid[pid] = HOME; players[pid].hp = 100; end
	end

	for k, v in pairs({intel = intel, level_of = level_of, vox = vox, FLOOR = FLOOR, HOME = HOME, AWAY = AWAY, zombies = zombies, run = run, park = park, take = take, bring = bring, crate_dist = crate_dist, crate_out = crate_out, new_map = new_map}) do T[k] = v; end
end

for k, v in pairs({L = L, players = players, bots = bots, core = core, names = names, made = made, removed = removed, settings = settings, spawned = spawned, tools = tools, commands = commands, at_pid = at_pid, grenades = grenades, speaks = speaks, connect = connect, person = person, reset = reset, told = told, last_core = last_core, step = step, on_team = on_team, load_mod = load_mod, flat = flat, told_of = told_of, lib = lib}) do T[k] = v; end
return T;
