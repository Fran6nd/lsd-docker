-- zombie_sanctuary_test.lua -- fetch each wave's crate, back to the sanctuary
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/zombie_sanctuary_test.lua      (from the repository root)
--
-- The gamemode in the core's own hook chain, over lib_horde and ctf, on a map
-- (tests/support/horde_env.lua): the clock of the waves, the crate, the lives,
-- the sanctuary, and what its setup asks. What the horde is, whatever the
-- game, is horde_test's.
local T = dofile("tests/support/horde_env.lua");
local check, L, players, bots, core, made, settings, spawned, at_pid, person, reset, told, step, on_team, flat,
	told_of
	= T.check, T.L, T.players, T.bots, T.core, T.made, T.settings, T.spawned, T.at_pid, T.person, T.reset,
	T.told, T.step, T.on_team, T.flat, T.told_of;
T.load("zombie_sanctuary");
T.with_map();
local intel, level_of, vox, FLOOR, HOME, AWAY, zombies, run, park, take, bring, crate_dist, crate_out, new_map
	= T.intel, T.level_of, T.vox, T.FLOOR, T.HOME, T.AWAY, T.zombies, T.run, T.park, T.take, T.bring,
	T.crate_dist, T.crate_out, T.new_map;
-- loaded onto a map already out: nobody has a sanctuary to come to
person(0);
bots[41], players[41] = {team = 2}, {team = 2, gun = 0, joined = true, alive = false, score = 0};
run(200);
check(get_spawn_position(41).x == 1, "a bot of another script's on the horde's team spawns as ctf has it");
check(#zombies() == 0 and #L.chat == 0 and T.edits_as_server == 0 and get_spawn_position(0).x == 1,
	"loaded onto a map already out, it cuts nothing and plays nothing until the next");
bots[41], players[41] = nil, nil;
zombie_sanctuary_waves, zombie_zombies = 10, 20;

print("\n1. waves: the build phase");
new_map();
run(300);
check(#zombies() == 0 and T.captured == nil and not told(PID_BROADCAST, "Build phase"),
	"nobody there: no game, however long");
new_map(0);
check(told(0, "10 waves"), "who joins is told what awaits him");
step(1);
check(told(PID_BROADCAST, "Build phase: 90 s"), "with the first person the build phase begins, and is told");
check(on_team(2) == 0, "with no zombie, not a dead one either: those of the game before are sent away");
run(58);
check(not told(PID_BROADCAST, "Wave 1 of 10 in"), "nothing more is told until 30 s are left");
run(2);
check(told(PID_BROADCAST, "Wave 1 of 10 in 30 s"), "30 s left is told");
run(20);
check(told(PID_BROADCAST, "Wave 1 of 10 in 10 s"), "and 10 s left");
run(9);
check(on_team(2) == 0 and not told(PID_BROADCAST, "Wave 1 of 10:"), "no zombie to its last second");
step(1);
check(told(PID_BROADCAST, "Wave 1 of 10: the crate is at") and told(PID_BROADCAST, "in 240 s"),
	"then the first wave: where its crate is and how long there is");
local letter, digit = string.match(L.chat[#L.chat].text, "at (%u)(%d)");
check(letter == string.char(65 + math.floor(intel[2].x / 64)) and tonumber(digit) == 1 + math.floor(intel[2].y / 64),
	"by its square of the map (" .. tostring(letter) .. tostring(digit) .. ")");

print("\n2. a wave: the horde, the crate, what a death is");
check(#zombies() == 10, "ten zombies at once in the first wave");
local levels = true;
for _, pid in ipairs(zombies()) do levels = levels and level_of[pid] == 1; end
check(levels, "at level 1: nine waves under the last one's, zombie_level (10)");
check(get_spawn_time(zombies()[1]) == 0, "the core respawns none of them: the wave does");
-- the wave's guards, told to hold the crate where it lies; are all of them
-- round it, and how many of the others are
local function guards()
	local held = string.format("%.2f %.2f %.2f", intel[2].x, intel[2].y, intel[2].z - 2.251);
	local n, far, strays = 0, 0, 0;
	for _, pid in ipairs(zombies()) do
		local d = flat(at_pid[pid], intel[2]);
		if (told_of("place.held", pid) == held) then n, far = n + 1, math.max(far, d); elseif (d <= 33) then strays = strays + 1; end
	end
	return n, far, strays;
end
local n, far, strays = guards();
check(n == 5 and far <= 33, "half of them are the crate's guards, and appear round it");
check(strays <= 1, "the others do not");
local first = zombies()[1];
kill(first, 0, 0);
step(1);
check(#zombies() == 9 and on_team(2) == 10, "one killed is seen dead first, and no other is made for it");
run(3);
check(#zombies() == 10 and players[first].alive and players[first].ammo[1] == 0, "then sent again, with no round");
for _ = 1, 15 do
	for _, pid in ipairs(zombies()) do kill(pid, 0, 0); end
	run(4);
end
check(#zombies() == 10 and crate_out(), "150 killed: they keep coming, no wave is won by killing");
n, far = guards();
check(n == 5 and far <= 33, "half of them round the crate again, as long as it lies");
check(crate_dist() >= 160 and crate_dist() <= 160 + 32 and intel[2].z == 50, "the crate lies on the land, 160 blocks and a bit from the sanctuary");
pickup_intel(zombies()[1]);
check(type(intel[1]) == "table" and type(intel[2]) == "table", "no zombie picks an intel up");
local far_off = intel[2];
person(1); at_pid[1] = AWAY;
take(1);
check(intel[2] == 1, "a survivor who walks over it carries it");
at_pid[1] = AWAY;
local lay, by_crate, by_men = far_off, 0, 0;
for _ = 1, 100 do
	local p = get_spawn_position(first);
	if (flat(p, lay) <= 33) then by_crate = by_crate + 1; end
	if (flat(p, AWAY) <= 161 or flat(p, HOME) <= 161) then by_men = by_men + 1; end
end
check(by_men == 100 and by_crate < 30, "carried, they appear round the survivors");
step(1);
local holding = 0;
for _, pid in ipairs(zombies()) do if ((told_of("place.held", pid) or "") ~= "") then holding = holding + 1; end end
check(holding == 0, "and there is nothing to guard: they are all after him");
reset();
kill(1, 0, zombies()[1]);
check(type(intel[2]) == "table" and flat(intel[2], AWAY) < 1 and intel[2].z == 50, "its carrier dead, it lies where he fell");
local open_was = bot_can_see;
bot_can_see = function() return false; end
check(flat(get_spawn_position(first), AWAY) <= 33, "and round it there once more, if nobody sees them");
bot_can_see = open_was;
check(told(1, "You are out until"), "and he is told he is out until the wave's end");
run(60);
check(not players[1].alive and flat(intel[2], AWAY) < 1, "out he is, however long, and there it stays");

print("\n3. the crate brought home, and the next wave");
players[0].hp, T.restocks = 20, {};
T.captured = nil;
take(0);
at_pid[0] = {x = 214.5, y = 256.5, z = HOME.z};
step(0.1);
check(intel[2] == 0 and T.captured == nil, "in the ring round it he is not home yet");
at_pid[0] = {x = 207.5, y = 256.5, z = HOME.z};
reset();
step(0.1);
check(T.captured ~= nil and T.captured.pid == 0 and T.captured.win == false, "a step into the sanctuary he is: a capture, which does not end the game");
check(told(PID_BROADCAST, "The crate is home: everybody resupplied! Wave 2 of 10 in 25 s"), "told to all");
check(players[0].hp == 100 and T.restocks[0] == 1, "the living are restocked and whole again");
check(players[1].alive, "the dead are back");
check(#zombies() == 0 and not crate_out(), "the horde is struck down, the crate away");
players[1].hp = 100;
run(14);
check(#zombies() == 0, "no zombie during the break");
kill(1, 0, 1);
check(told(1, "respawn in 10 s"), "who dies in it is back after zombie_respawn");
take(0);
check(type(intel[2]) == "table", "no crate to be had: the parked intel is nobody's");
at_pid[0] = HOME;
run(11);
check(told(PID_BROADCAST, "Wave 2 of 10 in 10 s"), "its last 10 s are told");
check(told(PID_BROADCAST, "Wave 2 of 10: the crate is at") and players[1].alive, "wave 2, whoever died in the break in it");
check(#zombies() == 13 and level_of[zombies()[1]] == 2, "three zombies more at once, a level higher, those there already too");
check(crate_dist() >= 176 and crate_dist() <= 176 + 32, "the crate 16 blocks farther (" .. math.floor(crate_dist()) .. ")");
for wave = 3, 5 do bring(0); run(27); end
check(#zombies() == 20, "wave 5: zombie_zombies is the most at once");
zombie_zombies, zombie_level = 5, 3;
bring(0); run(27);
check(#zombies() == 5 and level_of[zombies()[1]] == 1, "lowered, live, and no level under 1");
zombie_zombies, zombie_level = 20, 10;
T.restocks = {};
run(30);
check(next(T.restocks) == nil, "nothing is free: no restock at the tent, however long");
players[0].hp = 40;
run(30);
check(players[0].hp == 40, "nor any health");
restock(0);
check(players[0].hp == 100, "a restock got another way (a reward) is the core's");

print("\n4. a wave lost, and the game");
zombie_build_secs = 0;
new_map(0, 1);
run(2);
check(#zombies() == 10 and not told(PID_BROADCAST, "Build phase"), "no build phase with zombie_build_secs 0");
reset();
run(120);
check(told(PID_BROADCAST, "120 s left to bring the crate home"), "the time left is told, by halves");
run(110);
check(told(PID_BROADCAST, "10 s left to bring"), "to its last ten seconds");
take(1);
at_pid[1], at_pid[0], players[0].hp = AWAY, AWAY, 30;
run(10);
check(told(PID_BROADCAST, "Too late for the crate! Lives left: 2. Wave 1 again in 25 s"), "the time up: a life of three gone, the same wave again");
check(#zombies() == 0 and not crate_out() and flat(at_pid[0], HOME) < 12 and flat(at_pid[1], HOME) < 12 and players[0].hp == 100,
	"the horde struck down, the crate off its carrier, everybody spawned anew in the sanctuary");
local before_dist = crate_dist();
run(27);
check(told(PID_BROADCAST, "Wave 1 of 10: the crate is at") and crate_out(), "then wave 1 again, a crate out again");
reset();
kill(0, 0, zombies()[1]);
step(1);
check(not told(PID_BROADCAST, "Nobody is left"), "one dead of two: the wave goes on");
kill(1, 0, zombies()[1]);
step(1);
check(told(PID_BROADCAST, "Nobody is left alive! Lives left: 1. Wave 1 again"), "both: a life gone");
check(players[0].alive and players[1].alive, "and both are back");
run(27);
T.captured = nil;
kill(0, 0, zombies()[1]); kill(1, 0, zombies()[1]);
step(1);
check(told(PID_BROADCAST, "No life left: Zombie wins!") and T.captured ~= nil and T.captured.win == true and players[T.captured.pid].team == 2,
	"the last life: the zombies win, by the core's winning capture");
T.captured = nil;
run(30);
check(T.captured == nil, "once");
zombie_sanctuary_lives = 1;
new_map(0);
run(2);
kill(0, 0, zombies()[1]);
step(1);
check(T.captured ~= nil and T.captured.win == true, "zombie_sanctuary_lives is a setting");
zombie_sanctuary_lives = 3;
zombie_sanctuary_wave_secs = 30;
new_map(0);
run(2);
reset();
run(30);
check(told(PID_BROADCAST, "Too late"), "zombie_sanctuary_wave_secs too");
zombie_sanctuary_wave_secs = 240;

print("\n5. who joins is told where the game is");
zombie_build_secs = 90;
new_map(0);
check(not told(0, "Wave 1 of 10"), "the first one: the build phase begins with him, and is told to all");
run(11);
person(1);
check(told(1, "10 waves") and told(1, "Wave 1 of 10 in 80 s"), "in the build phase: when the first wave comes");
check(not told(1, "Lives left"), "and no more than that");
run(80);
reset();
run(40);
person(2); at_pid[2] = HOME;
check(told(2, "Wave 1 of 10: the crate is at " .. string.char(65 + math.floor(intel[2].x / 64)) .. 1 + math.floor(intel[2].y / 64)
	.. ". Bring it home in 200 s!"), "in a wave: which, where its crate is, the seconds left");
check(told(2, "Lives left: 3"), "and the lives left");
check(not told(1, "Lives left"), "he alone is told");
take(2);
at_pid[2] = AWAY;
reset();
person(3); at_pid[3] = HOME;
check(told(3, "the crate is at " .. string.char(65 + math.floor(AWAY.x / 64)) .. 1 + math.floor(AWAY.y / 64) .. "."),
	"carried, it is where its carrier is");
for _ = 1, 210 do at_pid[2] = AWAY; step(1); end
check(told(PID_BROADCAST, "Lives left: 2"), "(the wave lost)");
reset();
person(4); at_pid[4] = HOME;
check(told(4, "Wave 1 of 10 in ") and not told(4, "the crate is at"), "in a break: when the wave comes, and no crate");
for _ = 1, 30 do step(1); end
reset();
person(5); at_pid[5] = HOME;
check(told(5, "Lives left: 2"), "a life gone: two left");
zombie_build_secs = 0;

print("\n6. every life of a survivor begins in the sanctuary");
local spawn_was, lives_seen, outside = T.on_spawn, 0, 0;
T.on_spawn = function(pid, pos)
	if (spawn_was ~= nil) then spawn_was(pid, pos); end
	if (players[pid].team == 1) then
		lives_seen = lives_seen + 1;
		if (flat(pos, {x = 200, y = 256}) > 8) then outside = outside + 1; end
	end
end
-- as the core's on_join ends
local function comes(pid, team) person(pid, team); spawn_player(pid, get_spawn_position(pid)); at_pid[pid] = HOME; end
new_map();
comes(0, 1);
comes(1, 2);
check(lives_seen == 2 and outside == 0, "his first, whichever team he asked for");
kill(1, 0, 1);
run(11);
check(lives_seen == 3 and outside == 0, "after a death between waves");
zombie_survivor_bots = 2;
run(1);
for pid, b in pairs(bots) do if (players[pid].team == 1) then spawn_player(pid, get_spawn_position(pid)); end end
check(lives_seen == 5 and outside == 0, "a bot's too");
zombie_survivor_bots = 0;
run(3);
kill(1, 0, zombies()[1]);
bring(0);
check(lives_seen == 6 and players[1].alive and outside == 0, "back as the crate is home");
run(27);
kill(1, 0, zombies()[1]);
run(241);
check(told(PID_BROADCAST, "Too late") and lives_seen >= 8 and outside == 0, "and all of them as a wave is lost");
T.on_spawn = spawn_was;

print("\n7. where a crate may be");
-- an island of 100 round the sanctuary with a mesa on it of sheer sides and a
-- beach to the west; across the sea a beach there, and a cliff to the east
local flat_was = T.land;
T.land = function(p)
	local d = flat(p, {x = 200, y = 256});
	if (d < 100) then return p.z >= ((p.x > 240 and p.x < 270) and 40 or 55 + math.max(0, math.ceil((115 - p.x) / 2))); end
	return p.x > 400 and p.z >= 50 or p.x < 60 and p.z >= 62;
end
zombie_sanctuary_run, zombie_sanctuary_run_growth = 0, 60;
zombie_sanctuary_acid = 0;
new_map(0);
run(2);
local mesa, over_sea, shore, wet, near, seen_it = 0, 0, 0, 0, 0, 0;
for wave = 1, 9 do
	local c = intel[2];
	if (c.x > 241 and c.x < 270) then mesa = mesa + 1; end
	if (c.x > 400) then over_sea = over_sea + 1; end
	if (c.x < 60) then shore = shore + 1; end
	if (c.z >= 63) then wet = wet + 1; end
	if (crate_dist() <= 16) then near = near + 1; end
	bring(0); run(27);
end
check(mesa == 0 and over_sea == 0, "never where nobody walks up to: a mesa, a coast of cliffs");
check(shore > 0, "but a beach across the sea is walked to");
check(wet == 0 and near == 0, "never in the water, nor in the clearing");
zombie_sanctuary_acid = 20;
new_map(0);
run(2);
shore = 0;
for wave = 1, 9 do
	if (intel[2].x < 60) then shore = shore + 1; end
	bring(0); run(27);
end
check(shore == 0 and T.meta.water_damage == 20, "with acid in it, never across the water");
zombie_sanctuary_run, zombie_sanctuary_run_growth = 160, 16;
T.land = flat_was;
bot_can_see = function(_, pos) return pos.x < 200; end
local open = 0;
zombie_sanctuary_run = 64;       -- nearer than the fog
for _ = 1, 12 do
	new_map(0);
	run(2);
	if (intel[2].x < 200) then open = open + 1; end
end
check(open == 0, "out of the survivors' sight");
zombie_sanctuary_run = 160;
bot_can_see = function() return true; end
T.land = function() return false; end
new_map(0);
run(2);
check(crate_out() and flat(intel[2], {x = 217, y = 257}) < 2, "a map with no land at all: right outside the clearing");
T.land = flat_was;
zombie_build_secs = 90;

print("\n8. the sanctuary: cleared to the sky as the map loads, before anybody has it");
-- a rock hung over it, a wall of the map's through it, and land 13 over the bottom
T.land = function(p)
	return p.z >= 50 or (p.x == 205 and p.z >= 30) or (p.z == 10 and math.abs(p.x - 200) < 40 and math.abs(p.y - 256) < 40);
end
-- the bridges of a sanctuary of 8 in a clearing of 16: on each side five wide,
-- over the six rows of water and a row of land at each end; dx, dy from the middle
local function bridged(dx, dy)
	local function out(a) return a >= 7 and a <= 14 or a >= -15 and a <= -8; end
	return out(dx) and math.abs(dy) <= 2 or out(dy) and math.abs(dx) <= 2;
end
-- the rows on the land, which are there when it is closed too
local function bridge_end(dx, dy)
	local function last(a) return a == 7 or a == 14 or a == -15 or a == -8; end
	return bridged(dx, dy) and (last(dx) and math.abs(dy) <= 2 or last(dy) and math.abs(dx) <= 2);
end
-- a survivor on each of them in turn: open for five seconds more (who opens
-- them, and how, is sanctuary_test's)
local function open_bridges()
	for _, at in ipairs{{207, 256}, {192, 256}, {200, 263}, {200, 248}} do
		at_pid[0] = {x = at[1] + 0.5, y = at[2] + 0.5, z = FLOOR - 1 - 2.251};
		for _ = 1, 30 do step(1 / 60); end
	end
	at_pid[0] = HOME;
end
-- how many voxels stand over the floor in the disc of that radius round x, y,
-- but for the bridges
local function standing(x0, y0, r)
	local n = 0;
	for x = x0 - r - 1, x0 + r do for y = y0 - r - 1, y0 + r do
		if ((x + 0.5 - x0)^2 + (y + 0.5 - y0)^2 <= r * r) then
			for z = 0, FLOOR - 1 do if (is_solid({x = x, y = y, z = z}) and not (z == FLOOR - 1 and bridged(x - x0, y - y0))) then n = n + 1; end end
		end
	end end
	return n;
end
new_map(0, 1);
check(standing(200, 256, 16) == 0 and is_solid({x = 200, y = 256, z = FLOOR}),
	"nothing over the floor in the sanctuary and eight blocks round it, up to the sky");
check(is_solid({x = 200 + 12, y = 256 + 12, z = 50}) and standing(200, 256, 18) > 0, "and the land goes on past that");
check(T.culled == T.edits_as_server and T.culled > 0, "what hung on it is left to the server's collapse");
check(T.map_done == 1, "then the map is given to the clients and the bots");
check(T.tent.x == 200 and T.tent.y == 256 and T.tent.z == FLOOR, "the tent on its floor, where it stood");
-- a man's walk: up a block as he goes, no jump
local function walks_out(dx, dy)
	local x, y, feet = 200, 256, FLOOR;
	for _ = 1, 56 do
		x, y = x + dx, y + dy;
		local top = get_floor({x = x, y = y, z = 11});        -- under the rock
		if (math.abs(feet - top) > 1) then return false; end
		feet = top;
	end
	return feet == 50;
end
check(not walks_out(1, 0) and not walks_out(0, -1), "its bridges closed there is no way out but through the water");
open_bridges();
check(walks_out(1, 0) and walks_out(-1, 0) and walks_out(0, 1) and walks_out(0, -1), "a way out on each side, from the tent over the water and up onto the land, without a jump");
check(not walks_out(1, 1), "(and cliffs elsewhere)");
local function gate(i, x, y, z) return told_of("place.gate" .. i) == string.format("%.2f %.2f %.2f", x + 0.5, y + 0.5, z - 2.251); end
check(gate(1, 223, 256, 54) and gate(2, 176, 256, 54) and gate(3, 200, 279, 54) and gate(4, 200, 232, 54),
	"the zombies are told the four, eight blocks up each, on the slope and not on the rock");
-- how the clearing lies, one column wrong or more: dry in the disc of r and on
-- the shore of two at the edge, water all round between, and the bridges over
-- it, open or not
local function wrong_ground(r, clear, open)
	local wrong, wet = 0, 0;
	for x = 200 - clear, 199 + clear do for y = 256 - clear, 255 + clear do
		local d = (x + 0.5 - 200)^2 + (y + 0.5 - 256)^2;
		if (d <= clear * clear) then
			local water = d > r * r and d <= (clear - 2)^2;
			local top, over = get_floor({x = x, y = y, z = 11}), (open and bridged or bridge_end)(x - 200, y - 256);
			if (water) then wet = wet + 1; end
			if (over and top ~= FLOOR - 1) then wrong = wrong + 1; end
			if (over) then top = get_floor({x = x, y = y, z = FLOOR}); end
			if (top ~= (water and 63 or FLOOR)) then wrong = wrong + 1; end
		end
	end end
	return wrong, wet;
end
zombie_sanctuary_acid = 0;
new_map(0, 1);
local wrong, wet = wrong_ground(8, 16);
check(wrong == 0 and wet > 350, "water all round it, but for a shore two blocks wide; over it the ends of four bridges, on the land");
open_bridges();
check(wrong_ground(8, 16, true) == 0, "and open, the four of them, a block of air under them");
local function laid(x, y, z) return T.laid[vox({x = x, y = y, z = z})] or {r = 0, g = 0, b = 0}; end
local blue, under, sand, wood = laid(208, 264, 63), laid(210, 256, 63), laid(215, 256, FLOOR), laid(210, 256, FLOOR - 1);
check(blue.b > blue.r and under.b == blue.b and sand.r > sand.b, "the bottom of it blue, with no acid (a client draws the water in it), under a bridge too, the shore sand");
check(wood.r > wood.b and wood.r < sand.r, "and the bridges a colour of their own");
-- the clearing's columns walked to from the sanctuary, and back
local function waded()
	local n, all = 0, 0;
	local function within(x, y) return (x + 0.5 - 200)^2 + (y + 0.5 - 256)^2 <= 16 * 16; end
	for x = 184, 215 do for y = 240, 271 do if (within(x, y)) then all = all + 1; end end end
	walk_land({x = 200, y = 256, z = FLOOR}, {x0 = 184, y0 = 240, x1 = 215, y1 = 271}, function(x, y)
		if (within(x, y)) then n = n + 1; end
	end, true);
	return n == all;
end
check(waded(), "one gets out of the water on every side of it");
local rock = T.land;
T.land = function(p) return p.z >= 55 and flat(p, {x = 200, y = 256}) < 5; end
new_map(0);
wrong = wrong_ground(8, 16);
open_bridges();
check(wrong == 0 and wrong_ground(8, 16, true) == 0 and waded(), "in the open sea the same: the sanctuary, the bridges and the shore laid in it");
T.land = rock;
T.put_tent = {x = 5, y = 509};
new_map(0);
check(T.tent.x == 16 and T.tent.y == 496 and standing(16, 496, 16) == 0, "by the map's edge: kept whole inside the map");
check(gate(1, 39, 496, 54) and gate(2, 0, 496, 62) and gate(3, 16, 511, 62) and gate(4, 16, 472, 54),
	"and the zombies wait on the shore where a way would leave it");
T.put_tent = {x = 200, y = 256};
zombie_sanctuary_size, zombie_sanctuary_margin = 6, 0;
new_map(0);
check(standing(200, 256, 3) == 0 and standing(200, 256, 8) > 0, "its size and the clear ring's width are settings");
check(select(2, wrong_ground(3, 3)) == 0 and wrong_ground(3, 3) == 0, "(and with no ring there is no water)");
zombie_sanctuary_size, zombie_sanctuary_margin = 16, 8;

print("\n8b. the acid");
-- land in the west to x 330, the sea east of it, an islet in that
local function shores(p) return p.z >= 50 and (p.x < 330 or p.x > 400 and p.x < 420); end
T.land, zombie_sanctuary_acid = shores, 20;
new_map(0, 1);
local function green(x, y) local c = T.laid[vox({x = x, y = y, z = 63})]; return c ~= nil and c.g > 2 * c.b and c.g > c.r; end
check(green(208, 264) and green(331, 1) and green(511, 511) and not green(300, 256) and not green(410, 256),
	"all the water of the map is green, round the sanctuary and out at sea, and nothing under the land");
check(T.meta.water_damage == 20, "and hurts: the map's own water_damage, which water_damage.lua takes");
reset(); person(2); at_pid[2] = HOME;
check(told(2, "acid"), "who joins is told");
run(100);
take(1);
at_pid[1] = {x = 370.5, y = 200.5, z = 63 - 2.25};
kill(1, 4, 1);
check(intel[2].z == 50 and flat(intel[2], {x = 370, y = 200}) < 48 and intel[2].x < 330, "a crate dropped out at sea washes up on the nearest land one walks to");
run(3);        -- ctf lets nobody pick it up for two
take(0);
at_pid[0] = {x = 208.5, y = 264.5, z = 63 - 2.25};
kill(0, 4, 0);
check(flat(intel[2], {x = 208.5, y = 264.5}) < 1 and intel[2].z >= 63, "in the water round the sanctuary it stays");
settings[#settings + 1] = {"water", "lethal"};
T.leave();
check(T.meta.water_damage == nil and told_of("water") == "safe" and told_of("water.damage") == "0", "the mode gone, the water is as the map had it, and the bots know");
check(told_of("place.gate1") == "" and told_of("place.gate4") == "", "and the ways out are forgotten");
T.back();
T.meta = {water_damage = 5};
new_map(0);
check(T.meta.water_damage == 5 and green(208, 264), "a map's own damage is kept, green all the same");
T.leave();
check(T.meta.water_damage == 5, "and left there");
T.back();
T.meta = {};
T.land = function(p) return p.z >= 50 and (flat(p, {x = 200, y = 256}) < 40 or p.x > 260) and p.x < 480 or p.x > 255 and p.x <= 260 and p.z >= 62; end
new_map(0);
check(T.meta.water_damage == 20, "land that ends near the sanctuary, and cliffs across the water: acid");
T.land = function(p) return p.z >= 62 and (flat(p, {x = 200, y = 256}) < 40 or p.x > 260); end
new_map(0);
check(T.meta.water_damage == nil and not green(250, 256), "and a beach there: harmless, or no crate could be far");
T.meta = {};
print("\n9. the sanctuary: what may be done there");
T.land = function(p) return p.z >= 50; end
new_map(0, 1);
step(1);
players[0].hp, players[1].hp = 40, 40;
at_pid[1] = AWAY;
at_pid[1] = AWAY;
run(100);
local digger = zombies()[1];
local function safe_at(pos)
	at_pid[0], players[0].hp = pos, 100;
	damage_player(0, 50, 0, digger);
	damage_player_directional(0, 50, AWAY, 2, digger);
	damage_player(0, 10, 4, 0);
	return players[0].hp == 100;
end
check(safe_at(HOME), "nothing hurts who is in it: no blow, no blast, no fall, no water");
check(safe_at({x = 207.5, y = 256.5, z = 20}), "to its edge, and at every height");
at_pid[0], players[0].hp = {x = 208.5, y = 256.5, z = HOME.z}, 100;
damage_player(0, 30, 0, digger);
check(players[0].hp == 70, "a step out of it he is hurt as anywhere");
at_pid[0] = HOME;
damage_player(0, -10, 0, 0);
check(players[0].hp == 80, "in it what gives health still does");
local function may(who, x, y, z) return may_edit_block(who, {x = x, y = y, z = z}, 0), may_edit_block(who, {x = x, y = y, z = z}, 1); end
local function refused(who, x, y, z) local b, d = may(who, x, y, z); return b == false and d == false; end
check(refused(digger, 200, 256, 60) and refused(digger, 214, 256, 61) and refused(digger, 214, 256, 3),
	"a zombie neither builds nor digs in it nor in the ring round it, at any height");
check(select(2, may(digger, 216, 256, 55)) == true and select(2, may(digger, 183, 256, 55)) == true, "but right beside the ring it digs");
local b, d = may(0, 203, 256, 60);
check(b == true and d == true, "a survivor builds in the sanctuary, and takes down");
check(refused(0, 200, 256, 61) and refused(0, 199, 255, 59) and may(0, 200, 256, 58) == true and may(0, 201, 256, 61) == true,
	"but not where the tent stands, a body high");
check(refused(0, 207, 256, 61) and refused(0, 207, 258, 60) and refused(0, 212, 256, 61) and refused(digger, 212, 256, 61) and refused(nil, 212, 256, 61)
	and may(0, 206, 259, 61) == true, "nor on a bridge, nor over it, its end in the sanctuary neither");
check(refused(0, 214, 256, 60) and refused(0, 209, 256, 20), "and not in the ring: it stays clear");
b, d = may(0, 216, 256, 49);
check(b == true and d == true, "past it he builds as anywhere");
check(refused(nil, 203, 256, 60), "nor does the world (a blast of nobody's) break what is built there");
T.protected = 203;
check(refused(0, 203, 256, 60), "what the mode below protects stays protected in it");
T.protected = nil;
-- a zombie in it burns
local h = zombies();
park(h, AWAY);
at_pid[1] = HOME;
at_pid[h[1]], players[h[1]].hp = HOME, 100;
at_pid[h[2]], players[h[2]].hp = {x = 214.5, y = 256.5, z = HOME.z}, 100;
local score_then = scores_team(1);
step(1);
check(players[h[1]].hp == 75 and players[h[2]].hp == 100, "a zombie in the sanctuary burns, one in the ring does not");
run(3);
check(not players[h[1]].alive and scores_team(1) == score_then, "four seconds and it is dead, no point to anybody");
-- where the survivors come back
local out, places = 0, {};
for _ = 1, 200 do
	local p = get_spawn_position(0);
	if (flat(p, {x = 200, y = 256}) > 8 or p.z ~= HOME.z) then out = out + 1; end
	places[p.x .. " " .. p.y] = true;
end
check(out == 0 and next(places, (next(places))) ~= nil, "a survivor spawns in it, standing on its floor");
local flat_land = T.land;
-- the whole disc built full, to the sky: every block a survivor may put
local cut = T.gone;
T.gone = {};
T.land = function(p)
	return p.z >= FLOOR or (p.x + 0.5 - 200)^2 + (p.y + 0.5 - 256)^2 <= 64 and may_edit_block(0, p, 0) == true;
end
local full = 0;
for x = 192, 207 do for y = 248, 263 do if (is_solid({x = x, y = y, z = FLOOR - 1})) then full = full + 1; end end end
out = 0;
for _ = 1, 200 do
	local p = get_spawn_position(0);
	if (flat(p, {x = 200, y = 256}) > 8 or p.z ~= HOME.z) then out = out + 1; end
end
check(full == 204 and out == 0, "built full of blocks, he still does: in the tent's room");
T.gone, T.land = cut, flat_land;
T.land = function(p) return p.z >= 50 or p.z == 57; end
T.gone = {}; for x = 180, 220 do for y = 236, 276 do for z = 50, FLOOR - 1 do if (z ~= 57) then T.gone[vox({x = x, y = y, z = z})] = true; end end end end
check(get_spawn_position(0).z == HOME.z, "under the roof they built, not on it");
T.gone = {}; for x = 180, 220 do for y = 236, 276 do for z = 50, FLOOR - 2 do if (z ~= 57) then T.gone[vox({x = x, y = y, z = z})] = true; end end end end
check(get_spawn_position(0).z == HOME.z - 1, "on the floor they built, where there is one");
T.land = flat_land;
local inside = 0;
at_pid[0], at_pid[1] = {x = 240.5, y = 256.5, z = HOME.z}, {x = 240.5, y = 256.5, z = HOME.z};
T.walls = {};
T.land = function(p) return p.z >= 50 or p.z == 45; end       -- a floor put over it all since
for _ = 1, 300 do if (flat(get_spawn_position(digger), {x = 200, y = 256}) <= 16) then inside = inside + 1; end end
T.land = flat_land;
check(inside == 0, "no zombie appears in the clearing");
-- what the engine is told of it: the zombies' zone with no entry is the disc,
-- column for column
local function shut_as(r)
	local wrong, boxes = 0, {};
	for box in string.gmatch(told_of("zone") .. ";", "([^;]*);") do
		local x0, y0, x1, y1 = string.match(box, "^%s*(%d+) (%d+) (%d+) (%d+) noentry team 2$");
		boxes[#boxes + 1] = {tonumber(x0), tonumber(y0), tonumber(x1), tonumber(y1)};
	end
	local out = math.ceil(r) + 3;
	for x = 200 - out, 199 + out do for y = 256 - out, 255 + out do
		local shut = false;
		for _, b in ipairs(boxes) do shut = shut or x >= b[1] and x <= b[3] and y >= b[2] and y <= b[4]; end
		if (shut ~= ((x + 0.5 - 200)^2 + (y + 0.5 - 256)^2 <= r * r)) then wrong = wrong + 1; end
	end end
	return wrong == 0, #boxes;
end
check(shut_as(8), "the engine is told: no zombie enters the sanctuary, all of it and nothing round it");
zombie_sanctuary_size = 64;
new_map(0, 1);
local whole, n_boxes = shut_as(32);
check(whole and n_boxes <= 32, "the largest the setup allows too, in no more boxes than the engine holds (" .. n_boxes .. ")");
zombie_sanctuary_size = 9;
new_map(0, 1);
check(shut_as(4.5), "and one of an odd size");
zombie_sanctuary_size = 16;
new_map(0, 1);
zombie_survivor_bots = 2;
step(1);
check(on_team(1) == 2 and made[#made].tree == "survivor", "the bots beside the people play the run");
zombie_survivor_bots = 0;
step(1);
zombie_build_secs = 0;

print("\n10. the last wave");
zombie_sanctuary_waves = 2;
new_map(0);
run(2);
bring(0);
check(T.captured.win == false, "the first of two won: not the game yet");
run(27);
reset();
check(level_of[zombies()[1]] == 10, "the last wave's are of zombie_level");
T.captured = nil;
bring(0);
check(told(PID_BROADCAST, "The last crate is home: Survivors wins") and T.captured ~= nil and T.captured.win == true
	and T.captured.pid == 0, "the last crate home: the survivors win, by its carrier's capture");
T.captured = nil;
run(30);
check(T.captured == nil, "once");
zombie_sanctuary_waves = 10;
new_map(0);
run(2);
take(0);
at_pid[0] = AWAY;
kill(zombies()[1], 0, 0);
after_player_destroy(0);
on_disconnect(0);
players[0] = nil;
run(2);
check(#zombies() == 0 and not crate_out(), "the last person gone: the game is over with him, the crate away");
reset();
person(0);
at_pid[0] = HOME;
run(2);
check(told(PID_BROADCAST, "Wave 1 of 10") and scores_team(1) == 0, "and begins again with the next");
print("\n11. the setup asks for them");
local entry, asked, needs = T.entry("zombie_sanctuary");
check(entry:is_a(C.Gamemode) and entry.rider == "zombie_sanctuary", "the catalog lists the gamemode zombie_sanctuary");
check(asked.zombie_sanctuary_waves == 10 and asked.zombie_sanctuary_size == 16, "the waves and the sanctuary's size");
check(asked.zombie_sanctuary_wave_secs == zombie_sanctuary_wave_secs and asked.zombie_sanctuary_lives == zombie_sanctuary_lives,
	"a wave's time and the lives");
check(needs.horde and needs.sanctuary, "and it needs the horde and lib_sanctuary");

T.done();
