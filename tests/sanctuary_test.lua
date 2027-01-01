-- sanctuary_test.lua -- lib_sanctuary for a gamemode that is no zombie's
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/sanctuary_test.lua      (from the repository root)
--
-- The library under a caller of its own: a mode with no waves and no horde,
-- whose SECOND team is safe and first is kept out. What the place is, column
-- for column, its water and what may be done there are
-- zombie_sanctuary_test's, which plays over the same library.
local T = dofile("tests/support/horde_env.lua");
local check, players, at_pid, told_of, flat = T.check, T.players, T.at_pid, T.told_of, T.flat;
-- not by a join: the environment's horde holds its team to itself
local function person(pid, team) T.connect(pid); players[pid].team, players[pid].joined, players[pid].alive = team, true, true; end
T.with_map();
horde = nil;          -- the environment has one loaded; this mode has not
local FLOOR, EYE = T.FLOOR, 2.251;
local other = {x = 60, y = 60, z = 50};
function get_tentloc() return {other, T.tent}; end
function move_tent(team, pos) if (team == 2) then T.tent = pos; else other = pos; end end

local place, rules;
local mode = init_mod();
mode.name = "mode";
function mode.late.before.finish_map_load() if (rules ~= nil) then place = sanctuary.lay(rules); end end
register(mode);
local function zones() local n = 0; for _, s in ipairs(T.settings) do if (s[1] == "zone") then n = n + 1; end end return n; end

print("\n1. nothing is laid until a mode asks");
finish_map_load();
person(0, 2);
check(T.edits_as_server == 0 and zones() == 0 and get_spawn_position(0).x == 1 and may_edit_block(0, {x = 200, y = 256, z = 61}, 0) == true,
	"a map begins with the library there: nothing cut, told or kept");
check(not sanctuary.holds({x = 200.5, y = 256.5, z = 60}) and not sanctuary.clears({x = 200.5, y = 256.5, z = 60}), "nowhere is in it");
sanctuary.burn();
sanctuary.lift();
check(zones() == 0, "and there is nothing to burn or to lift");

print("\n2. laid for the second team");
rules = {safe = 2, shut = 1, size = 12, margin = 6, acid = 30};
T.land = function(p) return p.z >= 50 and p.x < 400; end
T.gone, T.laid, T.edits_as_server, T.culled, T.map_done = {}, {}, 0, 0, 0;
finish_map_load();
check(place.x == 200 and place.y == 256 and place.r == 6 and place.clear == 12 and T.tent.z == FLOOR and other.x == 72 and other.z == 50,
	"where its tent stood, of the size asked; the other team's is left where ctf put it");
check(place.acid and T.meta.water_damage == 30, "its water as strong as asked");
local sorted, out = true, 0;
for i, at in ipairs(place.land) do
	sorted = sorted and (i == 1 or place.land[i - 1].d <= at.d) and math.abs(flat(at, place) - at.d) < 1e-6;
	if (at.x >= 400 or sanctuary.clears(at) or at.z ~= 50 and at.d > 30) then out = out + 1; end
end
check(#place.land > 1000 and sorted and out == 0, "the land one walks to from it, the nearest first (" .. #place.land .. " places)");
check(sanctuary.holds({x = 205.5, y = 256.5, z = 3}) and not sanctuary.holds({x = 206.5, y = 256.5, z = 60}), "in it: its disc, at every height");
check(sanctuary.clears({x = 211.5, y = 256.5, z = 3}) and sanctuary.clears({x = 200.5, y = 256.5, z = 3}) and not sanctuary.clears({x = 212.5, y = 256.5, z = 3}),
	"in the clearing: as far as its margin");
check(string.find(told_of("zone"), "noentry team 1", 1, true) ~= nil and not string.find(told_of("zone"), "team 2", 1, true), "the bots of the first team are told to keep out");
check(told_of("place.gate1") ~= nil and told_of("place.gate4") ~= nil, "and where its ways out are");

print("\n3. each team's part");
person(1, 1);
local IN, RING = {x = 203.5, y = 256.5, z = FLOOR - EYE}, {x = 209.5, y = 256.5, z = FLOOR - EYE};
check(sanctuary.holds(get_spawn_position(0)) and get_spawn_position(1).x == 1, "the second team spawns in it, the first as the mode below has it");
local function hit(pid, at) at_pid[pid], players[pid].hp = at, 100; damage_player(pid, 40, 0, 1 - pid); return 100 - players[pid].hp; end
check(hit(0, IN) == 0 and hit(0, RING) == 40, "nothing hurts one of the second in it");
check(hit(1, IN) == 40, "but one of the first");
local function builds(pid, x) return may_edit_block(pid, {x = x, y = 256, z = 60}, 0); end
check(builds(0, 203) == true and builds(0, 209) == false and builds(1, 203) == false and builds(1, 209) == false and builds(1, 220) == true,
	"the second builds in it, nobody in the ring, the first past that");
at_pid[0], players[0].hp, players[1].hp = IN, 100, 100;
at_pid[1] = IN; sanctuary.burn();
local burnt = players[1].hp;
at_pid[1] = RING; sanctuary.burn();
check(burnt == 75 and players[1].hp == 75 and players[0].hp == 100, "who of the first is in it burns, when the mode says");

print("\n4. lifted");
sanctuary.lift();
check(told_of("zone") == "clear" and told_of("place.gate1") == "" and T.meta.water_damage == nil and told_of("water") == "safe", "the bots and the map are rid of it");
check(get_spawn_position(0).x == 1 and hit(0, IN) == 40 and builds(0, 209) == true and not sanctuary.holds(IN), "and so is everybody");
local n = zones();
sanctuary.lift();
check(zones() == n, "once");
T.done();
