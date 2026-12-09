-- client_map_test.lua -- what the clients are told keeps their map the server's
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/client_map_test.lua      (from the repository root)
--
-- A client keeps its own map from the Block Actions it is sent, and after
-- each destroy runs its own collapse: any mass that no longer reaches z 62
-- falls (OpenSpades' and ZeroSpades' GameMap). The server keeps babel's
-- platform floating at z 1, held by its rules. So a block shown to the
-- clients only -- a railgun's tracer, a rocket's trail -- and taken away
-- again must never share a face with a real block: taking it away has
-- every client look again at what hung from it, and the platform falls on
-- their screens, whole, while the server keeps it (2026-12-09, the owner
-- live on ZeroSpades: "babel platform can be destroyed visually by
-- railgun"; dev/person showed it: 3200 voxels gone from a client's map
-- after the tracer's destroy at 215 250 2, under the platform).
--
-- Each case: a client's map fed with every Block Action the clients are
-- told, and at the end compared with the server's, voxel by voxel, over
-- the platform and every voxel any packet named.
package.path = "catalog/libs/player_effect/?.lua;catalog/libs/blast/?.lua;"
	.. "catalog/effects/player/railgun/?.lua;catalog/effects/player/rocket/?.lua;"
	.. package.path;

local passed, failed = 0, 0;
local function check(ok, what, detail)
	if (ok) then passed = passed + 1; print("  PASS " .. what);
	else failed = failed + 1; print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or "")); end
end

--============================= THE SERVER ===============================--
MAX_PLAYERS = 32;
PID_BROADCAST = 0x20000000;
function PID_BROADCAST_EXCEPT(p) return PID_BROADCAST; end
function pid_bitset_has() return false; end
function init_mod() return {impl = {}, after = {}, before = {}, next = {tick = function() end},
	early = {before = {}, after = {}, next = {}}, late = {before = {}, after = {}, next = {}},
	xearly = {before = {}, after = {}, next = {}}}; end
function getcfg(k, d) if (_G[k] == nil) then _G[k] = d; end end
function pid_connected_table(d) return setmetatable({}, {__index = function() return d; end}); end
function pid_spawn_table() return {}; end
function log() end
package.loaded["lib_bulk_destroy"] = true;
function edit_as(who, fn, ...) return fn(...); end
function server_edit(fn, ...) return fn(...); end
local NOW = 100;
function get_time() return NOW; end
function get_anon_pid() return 254; end

-- babel: the ground from z 50 down, the platform floating at z 1 over
-- x 206..305, y 240..271 -- the server keeps it, whatever is dug
local GROUND = 50;
local function platform_at(x, y, z) return z == 1 and x >= 206 and x <= 305 and y >= 240 and y <= 271; end
local dug = {};
local function key(x, y, z) return x .. "," .. y .. "," .. z; end
local function server_solid(x, y, z)
	if (dug[key(x, y, z)]) then return false; end
	return z >= GROUND or platform_at(x, y, z);
end
function is_solid(p) return server_solid(math.floor(p.x), math.floor(p.y), math.floor(p.z)); end
function bdestroy_block_action(p, t)
	-- what the server takes: never its platform (babel)
	if (not platform_at(p.x, p.y, p.z)) then dug[key(p.x, p.y, p.z)] = true; end
end
function bdestroy_finish() end

--============================= A CLIENT =================================--
-- its map: the server's when it joined, then what it is told
local client, named = {}, {};
local function client_solid(x, y, z)
	local v = client[key(x, y, z)];
	if (v ~= nil) then return v; end
	return z >= GROUND or platform_at(x, y, z);
end
local F = {{1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}, {0, 0, 1}, {0, 0, -1}};
-- the client's own collapse from one voxel: its mass falls unless it
-- reaches z 62
local function collapse(x0, y0, z0)
	if (not client_solid(x0, y0, z0)) then return; end
	local seen, queue, head = {[key(x0, y0, z0)] = true}, {{x0, y0, z0}}, 1;
	while (head <= #queue) do
		local v = queue[head]; head = head + 1;
		if (v[3] >= 62) then return; end
		for _, f in ipairs(F) do
			local x, y, z = v[1] + f[1], v[2] + f[2], v[3] + f[3];
			local k = key(x, y, z);
			if (z >= 0 and z <= 63 and not seen[k] and client_solid(x, y, z)) then
				seen[k] = true;
				queue[#queue + 1] = {x, y, z};
				if (#queue > 200000) then return; end
			end
		end
	end
	for _, v in ipairs(queue) do client[key(v[1], v[2], v[3])] = false; end
end
function send_set_block_color() end
local built, built_touching = 0, 0;
function send_block_action(_, p, t)
	named[#named + 1] = {p.x, p.y, p.z};
	if (t == 0) then
		built = built + 1;
		for _, f in ipairs(F) do
			if (server_solid(p.x + f[1], p.y + f[2], p.z + f[3])) then built_touching = built_touching + 1; break; end
		end
	end
	if (t == 0) then
		client[key(p.x, p.y, p.z)] = true;
	else
		client[key(p.x, p.y, p.z)] = false;
		for _, f in ipairs(F) do collapse(p.x + f[1], p.y + f[2], p.z + f[3]); end
	end
end

-- the client's map and the server's, over the platform and what it was told
local function agree()
	local off, platform = 0, 0;
	for x = 206, 305 do
		for y = 240, 271 do
			platform = platform + (client_solid(x, y, 1) and 1 or 0);
		end
	end
	for _, v in ipairs(named) do
		if (client_solid(v[1], v[2], v[3]) ~= server_solid(v[1], v[2], v[3])) then off = off + 1; end
	end
	return platform, off;
end
local function reset() client, named, dug, built, built_touching = {}, {}, {}, 0, 0; end

--============================= PLAYERS ==================================--
local POS, ORI = {}, {};
function piditer() local i = -1; return function() i = i + 1; if (i <= 1) then return i; end end; end
function get_team(p) return p == 0 and 1 or 2; end
function get_team_color() return {r = 1, g = 2, b = 3}; end
function get_position(p) return POS[p] or {x = 0, y = 0, z = 0}; end
function get_orientation(p) return ORI[p] or {x = 1, y = 0, z = 0}; end
function is_alive(p) return p == 0; end
function is_connected() return true; end
function get_name(p) return "P" .. p; end
function get_tool() return 2; end
function get_gun() return 0; end
function damage_player_directional() end
function damage_player() end
local L = dofile("tests/support/l10n_env.lua").load{};
local listeners = {};
function shot_listen(n, f) listeners[n] = f; end
function shot_unlisten(n) listeners[n] = nil; end

dofile("catalog/libs/player_effect/lib_player_effect.lua");

--============================= CHECKS ===================================--
print("\n1. a railgun shot that runs under the platform, its tracer up and down again");
local rail = require "rifle_is_a_rail_gun";
rail.name = "rifle_is_a_rail_gun";
rail.on_load();
local fx = PlayerEffect.get("railgun");
fx.everyone = true;
local fire;
for _, f in pairs(listeners) do fire = f; end
check(fire ~= nil, "the railgun listens for shots");
reset();
-- from the ground at 200 250, up to just under the platform's edge (the
-- shot dev/person made live)
POS[0] = {x = 200.5, y = 250.5, z = 47.75};
do
	local t = {x = 215.5 - 200.5, y = 0, z = 2.6 - 47.75};
	local l = math.sqrt(t.x * t.x + t.y * t.y + t.z * t.z);
	ORI[0] = {x = t.x / l, y = t.y / l, z = t.z / l};
end
fire(0, 0);
for _ = 1, 20 do rail.tick(); end
local platform, off = agree();
check(built > 0, "the tracer is drawn in open air", built);
check(built_touching == 0, "no dash is sent where a solid voxel touches one of its faces", built_touching);
check(platform == 3200, "the platform is whole on the client's screen", platform);
check(off == 0, "every voxel the client was told of is as the server has it", off);

print("\n1b. the rule itself (PlayerEffect.show_fits)");
reset();
check(PlayerEffect.show_fits({x = 150, y = 150, z = 20}), "a cell in open air may be shown");
check(not PlayerEffect.show_fits({x = 220, y = 250, z = 2}), "one under the platform may not");
check(not PlayerEffect.show_fits({x = 150, y = 150, z = GROUND - 1}), "nor one on the ground");
check(not PlayerEffect.show_fits({x = 220, y = 250, z = 1}), "nor a solid one");
PlayerEffect.show_put({x = 150, y = 150, z = 20});
check(not PlayerEffect.show_fits({x = 151, y = 150, z = 20}), "nor one beside a block already shown");
check(PlayerEffect.show_fits({x = 151, y = 151, z = 20}), "one that meets it at an edge may");
PlayerEffect.show_take({x = 150, y = 150, z = 20});

print("\n2. a rocket flying under the platform, its trail up and down again");
local blast = dofile("catalog/libs/blast/lib_blast.lua");
for k, v in pairs(blast.impl) do _G[k] = v; end
reset();
blast_fire(0, {x = 200.5, y = 250.5, z = 2.5}, {x = 1, y = 0, z = 0}, {speed = 2, range = 60});
for _ = 1, 60 do blast.after.tick(); end
platform, off = agree();
check(built > 0, "the trail is drawn in open air", built);
check(built_touching == 0, "no trail block is sent where a solid voxel touches one of its faces", built_touching);
check(platform == 3200, "the platform is whole on the client's screen", platform);
check(off == 0, "every voxel the client was told of is as the server has it", off);

print(string.format("\nclient_map_test: %d passed, %d failed", passed, failed));
os.exit(failed == 0 and 0 or 1);
