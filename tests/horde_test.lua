-- horde_test.lua -- what every zombie gamemode has: lib_horde
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/horde_test.lua      (from the repository root)
--
-- Every rule of the library is a check, in the core's own hook chain
-- (tests/support/horde_env.lua): the zombies' team (no person on it, by any
-- way), what a zombie can hold and do, the points, the survivors' respawn,
-- the settings, the scoreboard; and zombie.bt, the zombies' tree, is the tree
-- it gives them. Played with zombie_sanctuary's game without waves; the clock
-- of the waves is in zombie_sanctuary_test.
local T = dofile("tests/support/horde_env.lua");
local check, players, bots, core, names, made, removed, settings, spawned, tools, commands, at_pid, grenades,
	speaks, connect, person, reset, told, last_core, step, on_team, flat, told_of
	= T.check, T.players, T.bots, T.core, T.names, T.made, T.removed, T.settings, T.spawned, T.tools,
	T.commands, T.at_pid, T.grenades, T.speaks, T.connect, T.person, T.reset, T.told, T.last_core, T.step,
	T.on_team, T.flat, T.told_of;
zombie_sanctuary_waves = 0;
T.load("zombie_sanctuary");

check(team_balance_max_diff == math.huge, "team_balance is told a horde is not an imbalance");
check(gamemode_bots == false, "engine_bots is told the horde is the mode's own");
person(0); person(1); person(2);

--============================= CHECKS ===============================--
print("\n1. the setup");
local entry, asked, needs = T.entry("horde");
check(entry:is_a(C.Library), "the catalog has the library horde");
check(asked.zombie_zombies == 20 and asked.zombie_team_name == "Zombie" and asked.zombie_survivor_bots == 0
	and asked.zombie_level == 10 and asked.zombie_dig == true, "its setup asks the settings, with these defaults");
check(asked.zombie_night == false and asked.zombie_night_stealth == true and asked.zombie_build_secs == 90,
	"whether it is night, and the time to build");
check(needs.botlink and needs.team_lock and needs.night, "it needs the engine link, the team lock and the night");
check(needs.teams_and_scores, "and Teams and Scores, for its scoreboard");
local unread = {};
for key, default in pairs(asked) do if (_G[key] ~= default) then unread[#unread + 1] = key; end end
check(#unread == 0, "every one of them is a setting it reads, of the same default " .. table.concat(unread, " "));

print("\n2. the teams' names");
check(names[2] == "Zombie", "the zombie team is named Zombie");
check(names[1] == "Survivors", "the people's team is named Survivors");
zombie_team_name = "Undead";
step();
check(names[2] == "Undead", "the zombie team's name is a setting, applied live");
zombie_team_name = "Zombie";
step();
check(names[2] == "Zombie", "and back");
zombie_survivors_name = "Les Humains !";
step();
check(#names[1] <= 9 and names[1] == "Les Humai", "a name over nine bytes is cut");
zombie_survivors_name = "Éléphants";   -- 9 characters, 12 bytes
step();
check(#names[1] <= 9 and not string.find(names[1], "[\128-\191]$") or names[1] == "Éléph",
	"and never in the middle of a character");
zombie_survivors_name = "Survivors";
step();

print("\n3. no person on the zombie team: the join");
connect(3);
reset();
on_join(3, 2, 1, "P3");
check(#core == 1 and last_core()[3] == 1 and last_core()[4] == 1,
	"a person joining on team 2 is put on team 1 with his gun");
check(told(3, "horde's team"), "and told why");
connect(4);
reset();
on_join(4, 1, 0, "P4");
check(last_core()[3] == 1 and not told(4, "horde's team"), "joining on team 1: team 1, nothing said");
connect(5);
reset();
on_join(5, SPECTATOR, 0, "P5");
check(last_core()[3] == SPECTATOR, "joining as a spectator: a spectator");

print("\n4. the client's team change");
reset();
on_switch(0, 2, 0);
check(#core == 0 and players[0].team == 1 and told(0, "horde's team"),
	"on team 1, asking for team 2: nothing changes, told why");
reset();
on_switch(0, 2, 2);
check(#core == 1 and last_core()[3] == 1 and last_core()[4] == 2, "with another gun: the gun changes, the team stays 1");
reset();
on_switch(5, 2, 0);
check(players[5].team == 1 and told(5, "horde's team"), "a spectator asking for team 2 comes in on team 1");
reset();
on_switch(5, SPECTATOR, 0);
check(last_core()[3] == SPECTATOR, "going to the spectators: allowed");
on_switch(5, 1, 0);

print("\n5. /switch and team_balance");
reset();
commands.switch.func(1, {"1", "zombie"});
check(players[1].team == 1 and told(1, "horde's team"), "/switch to the zombies leaves the player a survivor, told why");
team_balance_max_diff = 0;
connect(6);
reset();
on_join(6, 1, 0, "P6");
check(players[6].team == 1, "a joiner team_balance would move to the smaller team is a survivor");
team_balance_max_diff = math.huge;

print("\n6. the zombies and the survivors' bots");
step();
check(on_team(2) == 20, "twenty zombies by default");
local z = made[1];
check(z.tree == "zombie" and z.team == 2 and z.name == "Zombie", "a zombie is of team 2 and the tree zombie");
check(z.level == 10, "at bot level 10");
check(on_team(1) == 0, "no bot on the survivors' side by default");
check(players[z.pid].team == 2, "a bot joins the zombie team");
reset();
bots[50] = {team = 2, data = {}};
players[50] = {team = 2, gun = 0, joined = false, alive = false, score = 0};
on_join(50, 2, 0, "Z");
check(last_core()[3] == 2 and not told(50, "horde's team"), "a bot joining team 2 stays there, told nothing");
reset();
on_switch(50, 2, 0);
check(players[50].team == 2, "and stays there");
bots[50], players[50] = nil, nil;

zombie_zombies = 5;
step();
check(on_team(2) == 5 and #removed == 15, "the count lowered live: the surplus leaves");
zombie_zombies = 8;
step();
check(on_team(2) == 8, "raised: topped up");
zombie_survivor_bots = 2;
step();
check(on_team(1) == 2 and made[#made].tree == "tdm", "survivor bots by the setting, of tdm's tree");
zombie_survivor_bots = 0;
step();
check(on_team(1) == 0, "and none again");
T.engine = false;
local before = #made;
zombie_zombies = 12;
step();
check(#made == before, "no engine, no zombies made (and no error)");
T.engine = true;
step();
check(on_team(2) == 12, "the engine back: made");

print("\n7. what a zombie holds and does");
local zp = z.pid;
for _, b in ipairs(made) do if (players[b.pid] ~= nil and b.team == 2) then zp = b.pid; break; end end
spawn_player(zp, {x = 0, y = 0, z = 0});
check(players[zp].ammo ~= nil and players[zp].ammo[1] == 0 and players[zp].ammo[2] == 0, "a zombie spawns with no round at all");
on_tool_change(zp, 2);
check(tools[zp] == 0, "asked for the gun, it holds the spade");
on_tool_change(zp, 1);
check(tools[zp] == 0, "asked for the blocks, the spade");
on_tool_change(zp, 3);
check(tools[zp] == 0, "asked for the grenade, the spade");
check(T.drawn == 1, "told once to the clients, however often the engine asks for another (" .. T.drawn .. ")");
tools[zp] = nil;        -- it died: the core gives a new life the gun
on_tool_change(zp, 2);
check(tools[zp] == 0 and T.drawn == 2, "and once for a new life");
on_tool_change(0, 2);
check(tools[0] == 2, "a person's tool is his own");
on_tool_change(0, 2);
check(T.drawn == 4, "told as he changes it");
on_grenade(zp, {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, 3);
check(#grenades == 0, "a zombie throws no grenade");
on_grenade(0, {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, 3);
check(#grenades == 1 and grenades[1] == 0, "a person does");
local at = {x = 1, y = 1, z = 1};
check(zombie_dig == true, "zombie_dig is on by default: a man out of their reach is not safe");
check(T.lib.rewards_for(zp) == false and T.lib.rewards_for(0) == true, "a zombie holds no reward; a survivor may");
check(may_edit_block(zp, at, 1) == true, "so by default a zombie digs");
check(may_edit_block(zp, at, 0) == false, "and builds nothing, ever");
check(may_edit_block(0, at, 0) == true and may_edit_block(0, at, 1) == true, "a person edits as the mode below says");
check(may_edit_block(nil, at, 1) == true, "the world's edits are the mode below's too");
check(told_of("edit", zp) == "dig", "each zombie's routes are told they may dig");
check(told_of("zombie_dig") == "on", "and the tree is told `zombie_dig on` (it digs what a man out of its reach stands on)");
-- what the mode below protects stays protected: the zombies' dig is asked of it
T.protected = 7;
check(may_edit_block(zp, {x = 7, y = 1, z = 1}, 1) == false and may_edit_block(zp, at, 1) == true,
	"a block the map or the mode protects is not dug by a zombie either");
T.protected = nil;
zombie_dig = false;
step();
check(may_edit_block(zp, at, 1) == false, "zombie_dig off: a zombie digs nothing (a tower is safe)");
check(may_edit_block(zp, at, 0) == false, "and builds nothing");
check(told_of("edit", zp) == "none", "its routes are told not to dig, live");
check(told_of("zombie_dig") == "off", "and the tree is told `zombie_dig off`");
zombie_dig = true;
step();
pickup_intel(0);
check(last_core() == nil or last_core()[1] ~= "pickup", "nobody picks the intel up");

print("\n8. the score and the round");
local survivor, zombie = 0, zp;
T.captured = nil;
reset();
kill(zombie, 0, survivor);
T.now = T.now + 60 * zombie_sanctuary_minutes - 70;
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
T.now = T.now + 60 * zombie_sanctuary_minutes + 1;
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
T.now = T.now + 60 * zombie_sanctuary_minutes + 1;
reset();
T.captured = nil;
tick();
check(told(PID_BROADCAST, "Zombie wins, 3 - 7"), "points per kill are settings");
zombie_zombie_points, zombie_survivor_points = 1, 5;

finish_map_load();
T.captured = nil;
T.now = T.now + 60 * zombie_sanctuary_minutes + 1;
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
zombie_sanctuary_minutes = 1;
finish_map_load();
T.now = T.now + 30;
tick();
check(T.captured == nil, "the round's length is a setting: not over at 30 s of one minute");
T.now = T.now + 31;
tick();
check(T.captured ~= nil, "and over at 61");
zombie_sanctuary_minutes = 10;
finish_map_load();

print("\n9. the survivors' respawn");
for pid = 0, 2 do players[pid].alive = true; end
for k in pairs(spawned) do spawned[k] = nil; end
check(get_spawn_time(0) == 0, "the core's own respawn is off for a survivor");
check(get_spawn_time(zp) == 12345, "and not for a zombie");
kill(0, 0, zp);
check(told(0, "respawn in 10 s"), "a dead survivor is told when he comes back");
step(5);
check(#spawned == 0 and not players[0].alive, "not before zombie_respawn seconds");
step(6);
check(#spawned == 1 and spawned[1] == 0 and players[0].alive, "then he is put back");
step(1);
check(#spawned == 1, "once");
kill(1, 0, zp);
on_disconnect(1);
players[1] = nil;
step(30);
check(#spawned == 1, "a survivor who left is not put back");
zombie_respawn = 0;
players[2].alive = true;
kill(2, 0, zp);
step(1);
check(players[2].alive, "zombie_respawn 0: back at the next tick");
zombie_respawn = 10;

print("\n10. where a zombie appears");
-- flat land at z 50, the sea west of x 100, and a wall across the map at
-- x 280 to 281, up to z 30; a survivor each side of it, or one
local wall = true;
function is_solid(p)
	if (p.z >= 63) then return true; end
	if (wall and (p.x == 280 or p.x == 281) and p.z >= 30) then return true; end
	return p.x >= 100 and p.z >= 50;
end
-- lib_bot's, on this land: the line walked in small steps
local function clear(a, b)
	for k = 1, 2000 do
		local t = k / 2001;
		if (is_solid({x = math.floor(a.x + (b.x - a.x) * t), y = math.floor(a.y + (b.y - a.y) * t),
			z = math.floor(a.z + (b.z - a.z) * t)})) then return false; end
	end
	return true;
end
function bot_can_see(pid, pos) return clear(at_pid[pid], pos); end
local function draw(n)
	local list = {};
	for k = 1, n do list[k] = get_spawn_position(zp); end
	return list;
end
for pid = 0, 5 do if (players[pid] ~= nil) then players[pid].alive = false; end end
players[0].alive = true;
at_pid[0] = {x = 256.5, y = 256.5, z = 50 - 2.251};
check(get_spawn_position(0).x == 1, "a survivor: his tent, as ctf has it");
math.randomseed(7);
local seen, near, wet, off, east, west, columns = 0, 0, 0, 0, 0, 0, {};
for _, p in ipairs(draw(300)) do
	local d = flat(p, at_pid[0]);
	if (d < 128 and clear(at_pid[0], p)) then seen = seen + 1; end
	if (d < 32) then near = near + 1; end
	if (p.x < 100) then wet = wet + 1; end
	if (p.z ~= 50 - 2.251 and p.z ~= 30 - 2.251) then off = off + 1; end
	if (p.x > 281) then east = east + 1; else west = west + 1; end
	columns[p.x .. " " .. p.y] = true;
end
local different = 0;
for _ in pairs(columns) do different = different + 1; end
check(seen == 0, "never where the survivor can see it: behind the wall, or past the fog");
check(near == 0, "nor at arm's length of him");
check(wet == 0 and off == 0, "on land, standing on it");
check(different > 250 and east > 50 and west > 20, "another place each time, on every side (" .. east .. " behind the wall, " .. west .. " in the fog)");
players[2].alive = true;
at_pid[2] = {x = 330.5, y = 256.5, z = 50 - 2.251};
seen = 0;
for _, p in ipairs(draw(300)) do
	for _, pid in ipairs{0, 2} do
		if (flat(p, at_pid[pid]) < 128 and clear(at_pid[pid], p)) then seen = seen + 1; end
	end
end
check(seen == 0, "hidden from every survivor, not only the nearest");
wall = false;
bot_can_see = function() return true; end
check(draw(20)[20] ~= nil, "on open land there is always a place");
for pid = 0, 5 do if (players[pid] ~= nil) then players[pid].alive = false; end end
check(get_spawn_position(zp).x >= 100, "nobody alive: anywhere on the land");
is_solid = function(p) return p.z >= 63; end
check(get_spawn_position(zp).x == 1, "no land at all: the tent");

print("\n11. a zombie knows where the people are");
check(told_of("knows", zp) == "1", "the engine is told so of a zombie");
for k in pairs(settings) do settings[k] = nil; end
zombie_survivor_bots = 1;
step();
check(made[#made].team == 1 and told_of("knows", made[#made].pid) == nil, "and not of a survivors' bot");
zombie_survivor_bots = 0;
step();

print("\n12. day or night");
check(T.sky == false and T.skies == 0, "day by default, and nothing sent");
zombie_night = true;
step();
check(T.sky == true, "zombie_night: night, applied live");
step(5);
check(T.skies == 1, "said once");
check(told_of("knows", zp) == "shown", "by night a zombie knows only who shows himself");
zombie_night_stealth = false;
step();
check(told_of("knows", zp) == "1", "zombie_night_stealth off: it knows everybody again, live");
zombie_night_stealth = true;
step();
zombie_night = false;
step();
check(T.sky == false, "and day again");
check(told_of("knows", zp) == "1", "by day it knows where everybody is");
T.leave();
T.sky = true;                       -- a server whose own night is on
T.back();
check(T.sky == false, "the mode's day, on a server set to night");
T.leave();
check(T.sky == true, "its own sky back when the mode goes");
T.back();

print("\n13. the tree");
local f = io.open("bot/trees/zombie.bt");
local text = f and f:read("*a") or "";
if (f) then f:close(); end
check(text ~= "" and string.find(text, "^# zombie.bt") ~= nil or string.find(text, "tree zombie:", 1, true) ~= nil,
	"bot/trees/zombie.bt is the tree the mode names");
local code = string.gsub(text, "#[^\n]*", "");
check(not string.find(code, "throw_grenade") and not string.find(code, "build") and not string.find(code, "take_cover")
	and not string.find(code, "dig_at") and not string.find(code, "camp"),
	"it throws, builds and takes no cover");
check(string.find(text, "do fight", 1, true) ~= nil, "it fights (with no round in the gun: the spade)");
check(string.find(code, "fell enemy", 1, true) ~= nil and string.find(code, "setting zombie_dig on", 1, true) ~= nil,
	"and cuts what a man out of its reach stands on, where the mode lets it dig");

check(string.find(code, "guard our_intel", 1, true) ~= nil and not string.find(code, "@sanctuary", 1, true),
	"with nobody to go for it waits round the crate");
check(told_of("zone") == "clear", "and the classic game keeps it out of nowhere");
f = io.open("bot/trees/survivor.bt");
text = f and f:read("*a") or "";
if (f) then f:close(); end
check(string.find(text, "tree survivor:", 1, true) ~= nil and string.find(text, "do fetch", 1, true) ~= nil
	and string.find(text, "do escort", 1, true) ~= nil and string.find(text, "do carry_home", 1, true) ~= nil,
	"bot/trees/survivor.bt: the bots beside the people fetch the crate, bring it home, and go with who has it");

print("\n14. the scoreboard: the survivors listed, the horde an unlisted team");
local function hex(str)
	return (string.gsub(str, ".", function(c) return string.format("%02x ", string.byte(c)); end));
end
local function sent_to(pid, sub)
	for i = #T.wire, 1, -1 do
		local to, data = T.wire[i][1], T.wire[i][2];
		if (to == pid and string.byte(data, 1) == 0x77 and string.byte(data, 2) == sub) then
			return data;
		end
	end
end
check(T.ext.id == 0x37 and T.ext.version == 1, "Teams and Scores is registered, 0x37 version 1");
-- teams are a map's: what the mode asked at its load is the next map's
finish_map_load();
local listed, unlisted, total = teams_of_map();
check(listed == 1 and unlisted == 1 and total == 2, "the map has one listed team and one unlisted: two in all");
check(T.ext.floor() == nil, "two teams: no client is held out for lacking the extension");
check(scores_target() == 0, "no score wins (the clock does), whatever ctf's capture limit is");
speaks[0] = true;
T.wire = {};
send_connected_players(0);
check(hex(sent_to(0, 0) or "") == hex(string.char(0x77, 0, 1, 1, 3, 2, 1) .. "Survivors\0"
		.. string.char(6, 5, 4) .. "Zombie\0"),
	"the Teams packet: Teams 1, Unlisted Teams 1, the survivors then the zombies, each B G R and its name");
check(T.wire[1] ~= nil and T.wire[1][2] == sent_to(0, 0) and core[#core][1] == "existing",
	"sent before the Existing Players");
T.wire = {};
send_connected_players(1);
check(#T.wire == 0, "a client without the extension is sent no Teams packet, and plays");
T.wire = {};
send_state(0);
check(sent_to(0, 1) == nil, "no score yet and no target: no Scores packet");
players[survivor].alive, players[zombie].alive = true, true;
kill(zombie, 0, survivor);
check(scores_team(1) == zombie_zombie_points and scores_team(2) == 0, "a zombie killed: the survivors' team score is their points");
kill(survivor, 0, zombie);
check(scores_team(2) == zombie_survivor_points, "a survivor killed: the zombies' are theirs");
tick();
local sc = sent_to(0, 1);
check(sc ~= nil and hex(string.sub(sc, 1, 8)) == hex(string.char(0x77, 1, 0, 0, 0, 0, 2, 0))
		and hex(string.sub(sc, 9)) == hex(string.char(0, zombie_zombie_points, 0, 0, 0, 1, zombie_survivor_points, 0, 0, 0)),
	"the change goes out as one Scores packet: no target, both teams' points");
-- the horde's team is unlisted: no request for it is granted, whoever
-- asks -- and the mode's own reason is still the one told
connect(5);
reset();
on_join(5, 2, 1, "P5");
check(last_core()[1] == "on_join" and last_core()[3] == 1 and last_core()[4] == 1,
	"a person asking for the unlisted team (a client without the extension) is put on the survivors, with his gun");
check(told(5, "horde's team"), "and told why by the mode, as before");
speaks[6] = true;
connect(6);
reset();
on_join(6, 2, 0, "P6");
check(last_core()[3] == 1, "a client with the extension the same");
check(teams_may_join(1) and not teams_may_join(2), "teams_may_join: the survivors, not the horde");
bots[41] = {team = 2, data = {botlink = true}};
players[41] = {team = SPECTATOR, gun = 0, joined = false, alive = false, score = 0};
reset();
on_join(41, 2, 0, "Z");
check(last_core()[3] == 2, "a zombie, a bot, joins the horde: the unlisted team is the server's to fill");
bots[41], players[41] = nil, nil;
finish_map_load();
check(scores_team(1) == 0 and scores_team(2) == 0, "a new map: the points are back at 0");
listed, unlisted = teams_of_map();
check(listed == 1 and unlisted == 1, "and the scoreboard is the same on it");

T.done();
