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
-- --say: the blueprints the bots are told there with babel_stairs = <kinds>,
-- a line each, which bot/tools/babelgames plays the map with (-m, -S).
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
	return p.z > 63 or not SOLID[p.y * 512 + p.x][p.z];
end
function init_mod()
	return {before = {}, after = {}, next = {}, early = {next = {}, before = {}, after = {}}, impl = {}, late = {}, xearly = {}};
end
function getcfg(key, default) if (_G[key] == nil) then _G[key] = default; end end
PID_BROADCAST, MAX_PLAYERS = 0, 40;
local NOW = 0;
function get_time() return NOW; end
function piditer() local i = -1; return function() i = i + 1; if (i < 40) then return i; end end; end
function get_team(pid) return pid < 20 and 1 or 2; end
function bot_get() return {data = {botlink = true}}; end
function botlink_alive() return true; end
function is_alive() return true; end
function get_position() return {x = 1, y = 1, z = 1}; end
function botlink_set(key, value)
	if (say ~= nil and string.sub(key, 1, 10) == "blueprint.") then print(key .. "=" .. value); end
	return true;
end
function set_block_color() end
function get_team_color() return {r = 0, g = 0, b = 0}; end
babel_camp_marks = false;
babel_protect_zones = {{{{x = 128, y = 240}, {x = 225, y = 271}}}, {{{x = 286, y = 240}, {x = 383, y = 271}}}};
babel_width, babel_height, babel_z = 100, 32, 1;
function log(...)
	if (say == nil) then print(string.format("  %-10s ", babel_stairs) .. string.format(...)); end
end

dofile("catalog/libs/walk/lib_walk.lua");
dofile("catalog/libs/stairs/lib_stairs.lua");
local plus = dofile("catalog/gamemodes/babel/babel_plus.lua");
for i = say and 3 or 1, #arg do
	load_map(arg[i]);
	-- the platform, as babel builds it
	for y = 240, 271 do for x = 206, 305 do SOLID[y * 512 + x][babel_z] = nil; end end
	if (say == nil) then print(string.match(arg[i], "([^/]+)%.vxl$") or arg[i]); end
	for _, wanted in ipairs(say and {say} or {"random", unpack(stair_kinds())}) do
		babel_stairs = wanted;
		plus.before.finish_map_load();
		NOW = NOW + 10;
		plus.after.tick();
	end
end
