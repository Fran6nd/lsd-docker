-- babel-stairs.lua -- where babel's stairs have room, map by map
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit dev/babel-stairs.lua <map.vxl> ...           (from the repository root)
--   luajit dev/babel-stairs.lua --say <kinds> <map.vxl>
--
-- For each map, the setting babel_stairs at its default and at each kind:
-- each team's first stair as the gamemode lays it, in its own words (the
-- server's log's). One with something in its way cannot be made: babel_protect
-- lets no team break blocks in its own tower area.
-- The tents are where babel puts them (its own finish_map_load: on the TOP of
-- their column), and each team's spawns where tentspawns draws them: how high
-- they are, against the foot of its stair, is said too; and NOBODY CAN LAY,
-- a stair whose first voxel touches nothing.
-- --say: the blueprints the bots are told there with babel_stairs = <kinds>,
-- a line each, and each team's tent and SPAWNS places drawn, which
-- bot/tools/babelgames plays the map with (-m, -S).
jit.off();      -- (a quarter of a million tables: LuaJIT 2.1 on macOS arm64 was seen to compile a wrong answer now and then)
local say = arg[1] == "--say" and arg[2] or nil;
local SOLID;
local function load_map(path)
	local f = assert(io.open(path, "rb"));
	local d = f:read("*a");
	f:close();
	local b, at = string.byte, 1;
	SOLID = {};
	for col = 0, 512 * 512 - 1 do
		local air, z = {}, 0;
		while (true) do
			local n, s, a = b(d, at), b(d, at + 1), b(d, at + 3);
			local e = b(d, at + 2);
			for k = a, s - 1 do air[k] = true; end
			if (n == 0) then
				at = at + 4 * (e - s + 2);
				break;
			end
			at = at + 4 * n;
		end
		SOLID[col] = air;
	end
end

function is_solid(p)
	if (p.z < 0) then return false; end
	local z = math.floor(p.z);
	return z > 63 or not SOLID[math.floor(p.y) * 512 + math.floor(p.x)][z];
end
function init_mod()
	return {before = {}, after = {}, next = {}, early = {next = {}, before = {}, after = {}}, impl = {}, late = {}, xearly = {}};
end
function getcfg(key, default) if (_G[key] == nil) then _G[key] = default; end end
PID_BROADCAST, MAX_PLAYERS, SPECTATOR = 0, 40, 3;
local NOW = 0;
function get_time() return NOW; end
function piditer() local i = -1; return function() i = i + 1; if (i < 40) then return i; end end; end
function get_team(pid) return pid < 20 and 1 or 2; end
function bot_get() return {data = {botlink = true}}; end
function botlink_alive() return true; end
function is_alive() return true; end
function get_position() return {x = 1, y = 1, z = 1}; end
local FOOT = {};
function botlink_set(key, value)
	if (say ~= nil and string.sub(key, 1, 10) == "blueprint.") then print(key .. "=" .. value); end
	local team = string.match(key, "^place%.stair_foot@(%d)$");
	local stair, x, y, z = string.match(key, "^blueprint%.(stair%d?@%d)$"), string.match(value, "^(%d+) (%d+) (%d+)");
	if (say == nil and stair ~= nil and x ~= nil) then
		x, y, z = tonumber(x), tonumber(y), tonumber(z);
		local held = false;
		for _, d in ipairs({{1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}, {0, 0, 1}, {0, 0, -1}}) do
			held = held or is_solid({x = x + d[1], y = y + d[2], z = z + d[3]});
		end
		if (not held) then print(string.format("  %-10s NOBODY CAN LAY %s: its first voxel, %d %d %d, touches nothing", babel_stairs, stair, x, y, z)); end
	end
	if (team ~= nil) then FOOT[tonumber(team)] = tonumber(string.match(value, "%S+$")) + 2.25; end
	return true;
end
function set_block_color() end
function get_team_color() return {r = 0, g = 0, b = 0}; end
babel_camp_marks = false;
function log(...)
	if (say == nil) then print(string.format("  %-10s ", babel_stairs) .. string.format(...)); end
end

-- what upstream's babel and lib_ctf ask of the core
local TENTS = {{x = 0, y = 0, z = -1}, {x = 0, y = 0, z = -1}};
function get_tentloc() return TENTS; end
function move_tent(team, loc) TENTS[team] = loc; end
function get_floor(p)
	local z = math.max(0, math.floor(p.z));
	while (z < 64 and not is_solid({x = p.x, y = p.y, z = z})) do z = z + 1; end
	return z;
end
function get_col_top(p)
	local z = math.floor(p.z);
	while (z > 0 and is_solid({x = p.x, y = p.y, z = z - 1})) do z = z - 1; end
	return z;
end
function block_action(p) SOLID[p.y * 512 + p.x][p.z] = nil; end
function get_anon_pid() return -1; end
function register_command() end
for name, f in pairs(dofile("lsd/scripts/lib_ctf.lua").impl) do _G[name] = f; end
function drop_move_intel() end
function get_1intel_loc() end
local babel = dofile("lsd/scripts/babel.lua");
for name, f in pairs(babel.impl) do _G[name] = f; end
dofile("lsd/scripts/babel_protect.lua");          -- (its zones)
local SPAWNS, SPAWN_TEAM = 200, 1;
function get_next_team() return SPAWN_TEAM; end
local tentspawns = dofile("catalog/overrides/tentspawns.lua");
-- SPAWNS places tentspawns draws for a team, each {x, y, z}: the floor under it
local function spawns(team)
	local out = {};
	SPAWN_TEAM = team;
	for i = 1, SPAWNS do
		local p = tentspawns.get_spawn_position(0);
		out[i] = {math.floor(p.x), math.floor(p.y), math.floor(p.z + 2.75)};
	end
	return out;
end

dofile("catalog/libs/walk/lib_walk.lua");
dofile("catalog/libs/stairs/lib_stairs.lua");
local plus = dofile("catalog/gamemodes/babel/babel_plus.lua");
for i = say and 3 or 1, #arg do
	load_map(arg[i]);
	babel.before.finish_map_load();         -- the platform, and the tents on their columns' tops
	if (say == nil) then print(string.match(arg[i], "([^/]+)%.vxl$") or arg[i]); end
	for team = 1, 2 do
		local t, places = TENTS[team], {};
		local at = spawns(team);
		table.sort(at, function(a, b) return a[3] < b[3]; end);
		for k, p in ipairs(at) do places[k] = table.concat(p, " "); end
		if (say == nil) then
			print(string.format("  team %d's tent at %d %d %d; it spawns on floors %d to %d, half of them no lower than %d",
				team, t.x, t.y, t.z, at[1][3], at[#at][3], at[#at / 2][3]));
		else
			print(string.format("tent@%d=%d %d %d", team, t.x, t.y, t.z));
			print(string.format("spawn@%d=%s", team, table.concat(places, "; ")));
		end
	end
	for _, wanted in ipairs(say and {say} or {"random", unpack(stair_kinds())}) do
		babel_stairs = wanted;
		plus.before.finish_map_load();
		NOW = NOW + 10;
		plus.after.tick();
		if (say == nil) then
			print(string.format("  %-10s the feet of their stairs on floors %s and %s", wanted, tostring(FOOT[1]), tostring(FOOT[2])));
		end
	end
end
