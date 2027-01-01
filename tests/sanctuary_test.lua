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

print("\n5. the bridges: closed until one of the safe team steps on an end");
local DECK = FLOOR - 1;
local function lay(size)
	rules = {safe = 2, shut = 1, size = size, margin = 8, acid = 20};
	T.gone, T.laid, T.edits_as_server, T.culled, T.map_done = {}, {}, 0, 0, 0;
	finish_map_load();
end
local function deck(dx, dy)      -- in the clearing: past it is the land
	return (dx + 0.5)^2 + (dy + 0.5)^2 <= place.clear^2 and is_solid({x = 200 + dx, y = 256 + dy, z = DECK});
end
local function on(dx, dy, floor) return {x = 200.5 + dx, y = 256.5 + dy, z = (floor or DECK) - EYE}; end
local function ticks(k) for _ = 1, k do T.step(1 / 60); end end
-- the blocks of the decks there are, and how many of them hold on to no end
local function decks()
	local all, held, queue = 0, {}, {};
	for dx = -17, 16 do for dy = -17, 16 do
		if (deck(dx, dy)) then
			all = all + 1;
			if (is_solid({x = 200 + dx, y = 256 + dy, z = FLOOR})) then held[dx .. " " .. dy] = true; queue[#queue + 1] = {dx, dy}; end
		end
	end end
	local i = 1;
	while (queue[i] ~= nil) do
		for _, d in ipairs{{1, 0}, {-1, 0}, {0, 1}, {0, -1}} do
			local x, y = queue[i][1] + d[1], queue[i][2] + d[2];
			if (deck(x, y) and not held[x .. " " .. y]) then held[x .. " " .. y] = true; queue[#queue + 1] = {x, y}; end
		end
		i = i + 1;
	end
	return all, all - #queue;
end
-- ticks in which more or less than a block came (or went, by = -1), or one hung on nothing
local function uneven(k, by)
	local wrong, was = 0, (decks());
	for _ = 1, k do
		ticks(1);
		local all, loose = decks();
		if (all ~= was + by or loose > 0) then wrong = wrong + 1; end
		was = all;
	end
	return wrong;
end
local ENDS, SPAN = 40, 30;       -- four bridges, two rows of five each; six rows over the water
T.land = function(p) return p.z >= 50; end
at_pid[0], at_pid[1] = on(0, 0, FLOOR), on(40, 0, 50);
lay(16);
ticks(120);
check(decks() == ENDS and deck(7, 0) and not deck(8, 0) and not deck(13, 0) and deck(14, 0) and deck(-8, 0) and not deck(-9, 0),
	"laid, and somebody in the sanctuary: only their ends are there");
local told_blocks = 0;
for _, at in ipairs(T.stands) do if (at.z == DECK and not is_solid(at)) then told_blocks = told_blocks + 1; end end
check(told_blocks == 4 * SPAN and #T.stands == 4 * SPAN, "the bots are told they are open");
at_pid[1] = on(7, 0); ticks(30);
at_pid[1] = on(14, 0); ticks(30);
check(decks() == ENDS, "one of the team shut out opens none");
at_pid[0] = on(10, 0, 64); ticks(30);
check(decks() == ENDS, "nor does who wades under it");
at_pid[1] = on(40, 0, 50);
at_pid[0] = on(7, 0);
check(uneven(1, 1) == 0 and deck(8, -2), "one of the safe team on its end: a block, next to that end");
check(uneven(SPAN - 1, 1) == 0 and uneven(10, 0) == 0 and decks() == ENDS + SPAN and deck(13, 2),
	"then a block a tick, each on the last ones, until it is whole; the other three stay closed");
at_pid[0] = on(11, 1); ticks(600);
check(decks() == ENDS + SPAN, "it stays as long as he is on it");
at_pid[0] = on(11, 1, DECK - 2); ticks(400);
check(decks() == ENDS + SPAN, "or jumps there");
at_pid[0] = on(20, 0, 55); ticks(295);
check(decks() == ENDS + SPAN, "he has left it: five seconds more");
ticks(6);
local left = decks();
check(left < ENDS + SPAN and not deck(13, 2) and deck(8, -2) and uneven(left - ENDS, -1) == 0 and uneven(10, 0) == 0 and decks() == ENDS,
	"then it goes a block a tick, the last laid first, what is left always holding on to an end");
at_pid[0] = on(14, 1);
check(uneven(1, 1) == 0 and deck(13, 2) and uneven(SPAN - 1, 1) == 0, "opened at the shore it comes from the shore");
at_pid[0] = on(0, 0, FLOOR); ticks(310);
left = decks();
at_pid[0] = on(7, 0); ticks(40);
check(left < ENDS + SPAN and left > ENDS and decks() == ENDS + SPAN, "stepped on as it closes, it is laid whole again");

print("\n6. nobody is dropped, nor built into");
at_pid[0], at_pid[1] = on(0, 0, FLOOR), on(10, 0);
ticks(600);
local _, loose = decks();
check(deck(10, 0) and deck(13, 0) and not deck(8, 0) and loose == 0 and decks() > ENDS, "one shut out stands on it: it closes as far as him, and waits");
at_pid[1] = on(10.45, 0); ticks(60);
check(deck(10, 0) and deck(11, 0), "the blocks his body only overlaps too");
at_pid[1] = on(40, 0, 50); ticks(SPAN);
check(decks() == ENDS, "he goes on, and so does it");
at_pid[0] = on(7, 0); ticks(SPAN);
at_pid[0] = on(0, 0, FLOOR);
move_intel(1, {x = 210.5, y = 256.5, z = DECK}); ticks(600);
check(deck(10, 0) and decks() > ENDS, "nor does an intel that lies on it fall in the water");
move_intel(1, {x = 210.5, y = 256.5, z = 50}); ticks(SPAN);
check(decks() == ENDS, "gone, it closes");
at_pid[1] = on(10, 0, 64);
at_pid[0] = on(7, 0); ticks(60);
check(deck(9, 2) and not deck(10, 0), "one wades where it would be laid: it waits for him");
at_pid[1] = on(40, 0, 50); ticks(SPAN);
check(decks() == ENDS + SPAN, "until he is gone");
players[0].keys = 32;
at_pid[0] = {x = 207.5, y = 256.5, z = DECK - 1.351};
ticks(400);
check(decks() == ENDS + SPAN, "one who crouches on its end holds it open as well");
at_pid[0] = {x = 200.5, y = 256.5, z = FLOOR - 1.351}; ticks(400);
at_pid[0] = {x = 207.9, y = 256.5, z = DECK - 1.351}; ticks(SPAN);
check(decks() == ENDS + SPAN, "and opens it, over its edge as he is");
players[0].keys = nil;
at_pid[0] = on(0, 0, FLOOR); ticks(320);
left = decks();
sanctuary.lift(); ticks(600);
_, loose = decks();
check(left > ENDS and left < ENDS + SPAN and decks() == left and loose == 0 and #T.stands == 0,
	"lifted half closed: what is there stays, and the bots are told what there is");

print("\n7. a small sanctuary, whose bridges share a corner");
lay(6);
local closed = decks();
_, loose = decks();
check(deck(2, 2) and not is_solid({x = 202, y = 258, z = FLOOR}) and loose == 0, "the block over the water that is in two of them is there when they are closed");
at_pid[0] = on(1, 0); ticks(60);
local one = decks();
at_pid[0] = on(0, 1); ticks(60);
local both = decks();
at_pid[0] = on(0, 20, 50); ticks(275);
local still = decks();
ticks(600);
_, loose = decks();
check(one > closed and both > one and still < both and decks() == closed and deck(2, 2) and deck(2, 1) and deck(1, 2) and loose == 0,
	"each opens and closes by itself, and takes nothing of the other's");
T.done();
