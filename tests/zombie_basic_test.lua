-- zombie_basic_test.lua -- the horde in waves, killed to the last; and the classic game
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/zombie_basic_test.lua      (from the repository root)
--
-- The gamemode in the core's own hook chain, over lib_horde and ctf
-- (tests/support/horde_env.lua): the classic game's score and clock, then on a
-- map the waves, how one is won and the game lost, and what its setup asks.
-- What the horde is, whatever the game, is horde_test's.
local T = dofile("tests/support/horde_env.lua");
local check, players, made, at_pid, person, reset, told, step, on_team
	= T.check, T.players, T.made, T.at_pid, T.person, T.reset, T.told, T.step, T.on_team;
zombie_basic_waves = 0;
T.load("zombie_basic");
person(0); person(1); person(2);
step();
local zp = made[1].pid;

print("\n1. the classic game: the score and the round");
local survivor, zombie = 0, zp;
T.captured = nil;
reset();
kill(zombie, 0, survivor);
T.now = T.now + 60 * zombie_basic_minutes - 70;
local points_before = T.captured;
-- a survivor kills a zombie: 1; a zombie kills a survivor: 5
kill(zombie, 0, survivor);   -- already dead: counted again, as the core would
players[survivor].alive = true;
kill(survivor, 4, zombie);
reset();
T.now = T.now + 80;
tick();
check(told(PID_BROADCAST, "wins"), "when the time is up, a team is told to have won");
check(T.captured ~= nil and T.captured.win == true, "through the core's winning capture");
check(told(PID_BROADCAST, "Zombie wins, 2 - 5") or told(PID_BROADCAST, "Zombie wins, 1 - 5"),
	"the zombies' 5 points for a survivor killed beat the survivors' for zombies");
check(T.captured ~= nil and players[T.captured.pid].team == 2, "captured for a zombie: the winners' team");

-- a fresh round
finish_map_load();
T.captured = nil;
for pid = 0, 2 do players[pid].alive = true; end
-- survivors score by zombie kills; team kills and suicides are nothing
local ztwo;
for _, b in ipairs(made) do if (players[b.pid] ~= nil and b.team == 2 and b.pid ~= zp) then ztwo = b.pid; break; end end
players[ztwo].alive, players[zp].alive = true, true;
kill(ztwo, 0, 0);
kill(zp, 0, 1);
players[1].alive = true;
kill(1, 0, 1);       -- a suicide
kill(1, 0, 2);       -- a team kill (same team)
T.now = T.now + 60 * zombie_basic_minutes + 1;
reset();
tick();
check(told(PID_BROADCAST, "Survivors wins, 2 - 0"), "two zombies killed: 2 - 0, no point for a suicide or a team kill");
check(T.captured ~= nil and players[T.captured.pid].team == 1 and T.captured.pid >= 0, "captured for a survivor");

finish_map_load();
zombie_zombie_points, zombie_survivor_points = 3, 7;
for pid = 0, 2 do players[pid].alive = true; end
players[ztwo].alive = true;
kill(ztwo, 0, 0);
players[0].alive = true;
kill(0, 4, ztwo);
T.now = T.now + 60 * zombie_basic_minutes + 1;
reset();
T.captured = nil;
tick();
check(told(PID_BROADCAST, "Zombie wins, 3 - 7"), "points per kill are settings");
zombie_zombie_points, zombie_survivor_points = 1, 5;

finish_map_load();
T.captured = nil;
T.now = T.now + 60 * zombie_basic_minutes + 1;
reset();
tick();
check(told(PID_BROADCAST, "Survivors wins, 0 - 0"), "a tie goes to the survivors, who outlasted the clock");
reset();
T.captured = nil;
tick();
check(T.captured == nil, "a round is won once");

finish_map_load();
T.now = T.now + 61;
reset();
tick();
check(told(PID_BROADCAST, "left"), "the score is told every minute, with the time left");
zombie_basic_minutes = 1;
finish_map_load();
T.now = T.now + 30;
tick();
check(T.captured == nil, "the round's length is a setting: not over at 30 s of one minute");
T.now = T.now + 31;
tick();
check(T.captured ~= nil, "and over at 61");
zombie_basic_minutes = 10;
finish_map_load();

zombie_basic_waves = 10;
T.with_map({x = 200.5, y = 256.5, z = 50 - 2.251});       -- by the tent
local level_of, HOME, zombies, run, park, new_map
	= T.level_of, T.HOME, T.zombies, T.run, T.park, T.new_map;
-- all there are shot down, and the next ones sent, until `n` are dead or none comes
local function shoot(n)
	local dead = 0;
	while (dead < n and #zombies() > 0) do
		for _, pid in ipairs(zombies()) do
			if (dead < n) then kill(pid, 0, 0); dead = dead + 1; end
		end
		if (dead < n) then run(4); end
	end
	return dead;
end

print("\n2. the waves: a pause, then so many zombies and no more");
new_map();
run(200);
check(#zombies() == 0 and T.captured == nil, "nobody there: no game");
new_map(0);
check(told(0, "10 waves of bots") and told(0, "Kill them all"), "who joins is told what the game is");
step(1);
check(told(PID_BROADCAST, "Build phase: 90 s"), "with the first person the pause before the first wave begins");
run(60);
check(told(PID_BROADCAST, "Wave 1 of 10 in 30 s") and on_team(2) == 0, "told as it ends, no zombie until then");
run(30);
check(told(PID_BROADCAST, "Wave 1 of 10: 15 zombies") and #zombies() == 10, "the first wave: 15 zombies, ten of them at once");
check(level_of[zombies()[1]] == 1, "at level 1, nine under the last one's");
check(get_spawn_position(0).x == 1, "a survivor spawns where ctf has it: by his tent");
check(T.intel[2].x > 512 and T.intel[1].x > 512, "no intel is in play");
check(may_edit_block(zombies()[1], {x = 200, y = 256, z = 50}, 1) == true, "no place is safe: a zombie digs at the tent");
players[0].hp = 100;
damage_player(0, 30, 0, zombies()[1]);
check(players[0].hp == 70, "and a blow there hurts");
T.restocks = {};
run(30);
check((T.restocks[0] or 0) >= 1, "the tent restocks, as ctf's does");
person(1); at_pid[1] = HOME;
check(told(1, "Wave 1 of 10: 15 zombies left"), "who joins in a wave is told how many are left");
check(shoot(5) == 5, "(five shot down)");
run(4);
check(#zombies() == 10, "the ones still to come take their places");
reset();
shoot(4);
kill(1, 0, zombies()[1]);
check(told(1, "You are out until the wave is over"), "a survivor who dies is out, and told");
run(31);
check(not players[1].alive and #zombies() == 6, "for as long as the wave lasts; and no more zombies than it has");
check(told(PID_BROADCAST, "6 zombies left"), "how many are left is told every minute");
shoot(5);
run(4);
check(#zombies() == 1 and not told(PID_BROADCAST, "Wave cleared"), "with one left it goes on");
shoot(1);
step(1);
check(told(PID_BROADCAST, "Wave cleared! Wave 2 of 10 in 25 s"), "the last one dead: the wave is won, and the next one told");
step(1);
check(players[1].alive and T.captured == nil, "the dead are back");
run(24);
check(told(PID_BROADCAST, "Wave 2 of 10: 28 zombies") and #zombies() == 13,
	"wave 2: ten more, and a tenth more for the second survivor; three more at once");
check(shoot(1000) == 28, "28 it is, to the last");

print("\n3. the end");
run(30);
kill(0, 0, zombies()[1]);
step(1);
check(T.captured == nil, "one dead of two: the wave goes on");
kill(1, 0, zombies()[1]);
step(1);
check(told(PID_BROADCAST, "Nobody is left alive: Zombie wins") and T.captured ~= nil and T.captured.win and players[T.captured.pid].team == 2,
	"both at once: the zombies win");
T.captured = nil;
run(60);
check(T.captured == nil, "once");
zombie_basic_waves, zombie_build_secs, zombie_basic_wave_size, zombie_basic_wave_growth = 2, 0, 3, 0;
new_map(0);
run(2);
check(#zombies() == 3 and level_of[zombies()[1]] == 9, "the waves, their size and their growth are settings");
shoot(3);
run(27);
check(T.captured == nil and #zombies() == 3 and level_of[zombies()[1]] == 10, "the first of two won is not the game; the last is of zombie_level");
shoot(3);
step(1);
check(told(PID_BROADCAST, "The last wave is cleared: Survivors wins") and T.captured ~= nil and T.captured.win and T.captured.pid == 0,
	"the last one won: the survivors win");
new_map(0);
run(2);
on_disconnect(0);
players[0] = nil;
run(2);
check(#zombies() == 0, "the last person gone, the game is over with him");

print("\n4. a stuck zombie does not keep a wave open");
zombie_basic_waves = 10;
new_map(0);
run(2);
local STUCK = {x = 20.5, y = 20.5, z = 50 - 2.251};
park(zombies(), STUCK);
run(43);
check(at_pid[zombies()[1]] == STUCK, "three stuck far away are left there for a while");
run(3);
local moved = true;
for _, pid in ipairs(zombies()) do moved = moved and at_pid[pid] ~= STUCK; end
check(#zombies() == 3 and moved, "after 45 s they are put down anew, no more and no fewer");
park(zombies(), STUCK);
run(30);
kill(zombies()[1], 0, 0);
run(30);
check(at_pid[zombies()[1]] == STUCK, "a kill begins the count again");
at_pid[zombies()[1]] = {x = HOME.x + 2, y = HOME.y, z = HOME.z};
run(100);
check(at_pid[zombies()[2]] == STUCK, "a zombie in reach of a survivor: nobody is moved");
zombie_basic_wave_size = 8;
new_map(0);
run(2);
park(zombies(), STUCK);
run(60);
check(at_pid[zombies()[1]] == STUCK, "with more left, they are given longer: on their way");
run(62);
check(at_pid[zombies()[1]] ~= STUCK, "but not for ever");

print("\n5. which game is played is read as a map begins");
zombie_basic_waves = 0;
new_map(0);
run(2);
check(told(0, "best score") and #zombies() == 20 and get_spawn_time(zombies()[1]) == 12345, "zombie_basic_waves 0: the classic game");
zombie_survivor_bots = 1;
step(1);
check(made[#made].tree == "tdm", "the bots beside the people fight as in tdm");

print("\n6. the setup asks for them");
local entry, asked, needs = T.entry("zombie_basic");
check(entry:is_a(C.Gamemode) and entry.rider == "zombie_basic" and needs.horde, "the catalog lists the gamemode zombie_basic, over the horde");
check(asked.zombie_basic_waves == 10 and asked.zombie_basic_wave_size == 15 and asked.zombie_basic_wave_growth == 10
	and asked.zombie_basic_minutes == 10, "the waves, their size, and the classic game's minutes");

T.done();
