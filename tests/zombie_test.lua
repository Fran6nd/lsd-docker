-- zombie_test.lua -- the zombie gamemode's rules
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/zombie_test.lua      (from the repository root)
--
-- The mode in the core's own hook chain (lsd/scripts/core.lua through
-- tests/support/core_env.lua), as a server runs it: upstream's
-- team_balance and command_switch and lib_team_lock loaded with it, and
-- what reaches the bottom of each chain -- the C core's -- recorded or
-- answered by a stub. Every rule is a check: the zombies' team (no person
-- on it, by any way), what a zombie can hold and do, the score, the round,
-- the survivors' respawn, the settings; and zombie.bt, the zombies' tree,
-- is the tree the mode gives them. lib_teams_and_scores is loaded too,
-- the real one: the scoreboard the mode asks of it is read off the bytes
-- a client is sent.
local passed, failed = 0, 0;
local function check(ok, what)
	if (ok) then passed = passed + 1; print("  PASS " .. what);
	else failed = failed + 1; print("  FAIL " .. what); end
end

--============================= THE CORE =============================--
MAX_PLAYERS = 64;
PID_BROADCAST = 0x20000000;
local L = dofile("tests/support/l10n_env.lua").load{};
L.pids = {0, 1, 2, 3, 4, 5, 6, 50};

local players = {};   -- pid -> {team, gun, joined, alive, score, ammo}
local bots = {};      -- pid -> {team, data}
local core = {};      -- what reached the C core: {name, pid, team, gun}
local now = 1000;
local names = {"Blue", "Green"};
local made, removed, settings, spawned = {}, {}, {}, {};
local engine = true;     -- can a bot be added
local link = false;      -- the link file: made for the first bot, as lib_botlink makes it
local captured;
local tools = {};

function piditer()
	local list = {};
	for pid in pairs(players) do list[#list + 1] = pid; end
	table.sort(list);
	local k = 0;
	return function() k = k + 1; return list[k]; end
end
function get_time() return now; end
function is_connected(pid) return players[pid] ~= nil; end
function is_joined(pid) return players[pid] ~= nil and players[pid].joined; end
function is_alive(pid) return players[pid] ~= nil and players[pid].alive; end
function get_team(pid) return players[pid].team; end
function get_next_team(pid) return players[pid].team; end
function get_gun(pid) return players[pid].gun; end
function get_next_gun(pid) return players[pid].gun; end
function get_name(pid) return "P" .. pid; end
function get_score(pid) return players[pid].score; end
function get_team_name(team) return names[team]; end
function set_team_name(team, name) names[team] = name; end
function get_map_meta() return {}; end
function objgrav(p) return p; end
function drop_move_intel() end
function masterlist_set_gamemode() end
function capture_intel(pid, win) captured = {pid = pid, win = win}; end
function set_ammo(pid, mag, reserve) players[pid].ammo = {mag, reserve}; end
local commands = {};
function register_command(cmd) commands[cmd.name] = cmd; end
function cmd_assert(pid, cmd, ok) assert(ok); end
function get_arg_pid_opt(name, pid, cmd, arg) return arg ~= nil and tonumber(arg) or nil; end

-- lib_bot's and lib_botlink's
function bot_is_bot(pid) return bots[pid] ~= nil; end
function bot_get(pid) return bots[pid]; end
function botlink_alive() return engine and link; end
function botlink_add(opts)
	if (not engine) then return nil; end
	link = true;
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
function get_position(pid) return at_pid[pid] or {x = 200.5, y = 200.5, z = 40}; end
function botlink_set(key, value, pid) settings[#settings + 1] = {key, value, pid}; end
function team_balance_noop() end

-- lib_night's
local sky, skies = false, 0;
function daytime_is_night() return sky; end
function daytime_set_night(on) sky = on; skies = skies + 1; end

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
local drawn = 0;     -- how often every client was told a tool (each time, it plays the sound of it)
function server.on_tool_change(pid, tool) tools[pid] = tool; drawn = drawn + 1; end
function get_tool(pid) return tools[pid] or 2; end   -- the core's: the gun, on a spawn
local grenades = {};
function server.on_grenade(pid) grenades[#grenades + 1] = pid; end
function server.get_spawn_position(pid) return {x = 1, y = 2, z = 3}; end
function server.get_spawn_time(pid) return 12345; end
local protected;   -- an x the mode below refuses
function server.may_edit_block(who, pos) return pos.x ~= protected; end
function server.kill(pid, ktype, killer) players[pid].alive = false; end
function server.spawn_player(pid, pos)
	players[pid].alive = true;
	spawned[#spawned + 1] = pid;
end
function server.tick() end
function server.on_disconnect(pid) end
function server.finish_map_load() end
function server.pickup_intel(pid) core[#core + 1] = {"pickup", pid}; end
function server.send_connected_players(pid) core[#core + 1] = {"existing", pid}; end
function server.send_state(pid) core[#core + 1] = {"state", pid}; end
function server.on_any_packet(pid, data) return 1; end

-- lib_ext's, and what lib_teams_and_scores reads of the core
local ext = {};           -- what it registered: ready, floor
local speaks = {};        -- pid -> it negotiated Teams and Scores
local wire = {};          -- {to, data}: the extension's packets
function ext_register(name, id, version, ready, title, floor)
	ext = {id = id, version = version, ready = ready, floor = floor};
end
function ext_supported(pid, id) return speaks[pid] and id == 0x37 and 1 or nil; end
function server.send_packet(pid, data) wire[#wire + 1] = {pid, data}; end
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
load_mod("lsd/scripts/team_balance.lua");
load_mod("lsd/scripts/command_switch.lua");
load_mod("catalog/libs/team_lock/lib_team_lock.lua");
load_mod("catalog/extensions/teams_and_scores/lib_teams_and_scores.lua");
local mod = load_mod("catalog/gamemodes/zombie/zombie.lua");

--============================= HELPERS ==============================--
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
local function step(secs) now = now + (secs or 1); tick(); end
local function on_team(team)
	local n = 0;
	for pid, b in pairs(bots) do if (players[pid].team == team) then n = n + 1; end end
	return n;
end

check(team_balance_max_diff == math.huge, "team_balance is told a horde is not an imbalance");
check(gamemode_bots == false, "engine_bots is told the horde is the mode's own");
person(0); person(1); person(2);

--============================= CHECKS ===============================--
print("\n1. the teams' names");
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

print("\n2. no person on the zombie team: the join");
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

print("\n3. the client's team change");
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

print("\n4. /switch and team_balance");
reset();
commands.switch.func(1, {"1", "zombie"});
check(players[1].team == 1 and told(1, "horde's team"), "/switch to the zombies leaves the player a survivor, told why");
team_balance_max_diff = 0;
connect(6);
reset();
on_join(6, 1, 0, "P6");
check(players[6].team == 1, "a joiner team_balance would move to the smaller team is a survivor");
team_balance_max_diff = math.huge;

print("\n5. the zombies and the survivors' bots");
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
engine = false;
local before = #made;
zombie_zombies = 12;
step();
check(#made == before, "no engine, no zombies made (and no error)");
engine = true;
step();
check(on_team(2) == 12, "the engine back: made");

print("\n6. what a zombie holds and does");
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
check(drawn == 1, "told once to the clients, however often the engine asks for another (" .. drawn .. ")");
tools[zp] = nil;        -- it died: the core gives a new life the gun
on_tool_change(zp, 2);
check(tools[zp] == 0 and drawn == 2, "and once for a new life");
on_tool_change(0, 2);
check(tools[0] == 2, "a person's tool is his own");
on_tool_change(0, 2);
check(drawn == 4, "told as he changes it");
on_grenade(zp, {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, 3);
check(#grenades == 0, "a zombie throws no grenade");
on_grenade(0, {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, 3);
check(#grenades == 1 and grenades[1] == 0, "a person does");
local at = {x = 1, y = 1, z = 1};
local function told_of(key, pid)
	local v;
	for _, s in ipairs(settings) do if (s[1] == key and s[3] == pid) then v = s[2]; end end
	return v;
end
check(zombie_dig == true, "zombie_dig is on by default: a man out of their reach is not safe");
check(mod.rewards_for(zp) == false and mod.rewards_for(0) == true, "a zombie holds no reward; a survivor may");
check(may_edit_block(zp, at, 1) == true, "so by default a zombie digs");
check(may_edit_block(zp, at, 0) == false, "and builds nothing, ever");
check(may_edit_block(0, at, 0) == true and may_edit_block(0, at, 1) == true, "a person edits as the mode below says");
check(may_edit_block(nil, at, 1) == true, "the world's edits are the mode below's too");
check(told_of("edit", zp) == "dig", "each zombie's routes are told they may dig");
local world_told;
for _, s in ipairs(settings) do if (s[1] == "zombie_dig" and s[3] == nil) then world_told = s[2]; end end
check(world_told == "on", "and the tree is told `zombie_dig on` (it digs what a man out of its reach stands on)");
-- what the mode below protects stays protected: the zombies' dig is asked of it
protected = 7;
check(may_edit_block(zp, {x = 7, y = 1, z = 1}, 1) == false and may_edit_block(zp, at, 1) == true,
	"a block the map or the mode protects is not dug by a zombie either");
protected = nil;
zombie_dig = false;
step();
check(may_edit_block(zp, at, 1) == false, "zombie_dig off: a zombie digs nothing (a tower is safe)");
check(may_edit_block(zp, at, 0) == false, "and builds nothing");
check(told_of("edit", zp) == "none", "its routes are told not to dig, live");
for _, s in ipairs(settings) do if (s[1] == "zombie_dig" and s[3] == nil) then world_told = s[2]; end end
check(world_told == "off", "and the tree is told `zombie_dig off`");
zombie_dig = true;
step();
pickup_intel(0);
check(last_core() == nil or last_core()[1] ~= "pickup", "nobody picks the intel up");

print("\n7. the score and the round");
local survivor, zombie = 0, zp;
captured = nil;
reset();
kill(zombie, 0, survivor);
now = now + 60 * zombie_minutes - 70;
local points_before = captured;
-- a survivor kills a zombie: 1; a zombie kills a survivor: 5
kill(zombie, 0, survivor);   -- already dead: counted again, as the core would
players[survivor].alive = true;
kill(survivor, 4, zombie);
reset();
now = now + 80;
tick();
check(told(PID_BROADCAST, "wins"), "when the time is up, a team is told to have won");
check(captured ~= nil and captured.win == true, "through the core's winning capture");
check(told(PID_BROADCAST, "Zombie wins, 2 - 5") or told(PID_BROADCAST, "Zombie wins, 1 - 5"),
	"the zombies' 5 points for a survivor killed beat the survivors' for zombies");
check(captured ~= nil and players[captured.pid].team == 2, "captured for a zombie: the winners' team");

-- a fresh round
finish_map_load();
captured = nil;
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
now = now + 60 * zombie_minutes + 1;
reset();
tick();
check(told(PID_BROADCAST, "Survivors wins, 2 - 0"), "two zombies killed: 2 - 0, no point for a suicide or a team kill");
check(captured ~= nil and players[captured.pid].team == 1 and captured.pid >= 0, "captured for a survivor");

finish_map_load();
zombie_zombie_points, zombie_survivor_points = 3, 7;
for pid = 0, 2 do players[pid].alive = true; end
players[ztwo].alive = true;
kill(ztwo, 0, 0);
players[0].alive = true;
kill(0, 4, ztwo);
now = now + 60 * zombie_minutes + 1;
reset();
captured = nil;
tick();
check(told(PID_BROADCAST, "Zombie wins, 3 - 7"), "points per kill are settings");
zombie_zombie_points, zombie_survivor_points = 1, 5;

finish_map_load();
captured = nil;
now = now + 60 * zombie_minutes + 1;
reset();
tick();
check(told(PID_BROADCAST, "Survivors wins, 0 - 0"), "a tie goes to the survivors, who outlasted the clock");
reset();
captured = nil;
tick();
check(captured == nil, "a round is won once");

finish_map_load();
now = now + 61;
reset();
tick();
check(told(PID_BROADCAST, "left"), "the score is told every minute, with the time left");
zombie_minutes = 1;
finish_map_load();
now = now + 30;
tick();
check(captured == nil, "the round's length is a setting: not over at 30 s of one minute");
now = now + 31;
tick();
check(captured ~= nil, "and over at 61");
zombie_minutes = 10;
finish_map_load();

print("\n8. the survivors' respawn");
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

print("\n9. where a zombie appears");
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
local function flat(a, b) return math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2); end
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

print("\n10. a zombie knows where the people are");
check(told_of("knows", zp) == "1", "the engine is told so of a zombie");
for k in pairs(settings) do settings[k] = nil; end
zombie_survivor_bots = 1;
step();
check(made[#made].team == 1 and told_of("knows", made[#made].pid) == nil, "and not of a survivors' bot");
zombie_survivor_bots = 0;
step();

print("\n11. day or night");
check(sky == false and skies == 0, "day by default, and nothing sent");
zombie_night = true;
step();
check(sky == true, "zombie_night: night, applied live");
step(5);
check(skies == 1, "said once");
check(told_of("knows", zp) == "shown", "by night a zombie knows only who shows himself");
zombie_night_stealth = false;
step();
check(told_of("knows", zp) == "1", "zombie_night_stealth off: it knows everybody again, live");
zombie_night_stealth = true;
step();
zombie_night = false;
step();
check(sky == false, "and day again");
check(told_of("knows", zp) == "1", "by day it knows where everybody is");
mod.on_unload();
sky = true;                       -- a server whose own night is on
mod.on_load();
check(sky == false, "the mode's day, on a server set to night");
mod.on_unload();
check(sky == true, "its own sky back when the mode goes");
mod.on_load();

print("\n12. the tree");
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

print("\n13. the catalog");
C = dofile("catalog/core/catalog.lua");
local cat = C.open({"catalog"}, {
	exists = function(p) local r = os.execute("test -e '" .. p .. "'"); return r == 0 or r == true; end,
	dirs = function(p)
		local t = {};
		for n in io.popen("cd '" .. p .. "' && for d in */; do [ -d \"$d\" ] && echo \"${d%/}\"; done"):lines() do t[#t+1] = n; end
		local i = 0;
		return function() i = i + 1; return t[i]; end;
	end,
	loadfile = loadfile,
});
local g = cat:get("zombie");
check(g ~= nil and g:is_a(C.Gamemode) and g.rider == "zombie", "the catalog lists the gamemode zombie");
local defaults = {};
for _, q in ipairs(g and g.questions or {}) do defaults[q.key] = q.default; end
check(defaults.zombie_zombies == 20 and defaults.zombie_team_name == "Zombie" and defaults.zombie_survivor_bots == 0
	and defaults.zombie_level == 10 and defaults.zombie_dig == true, "its setup asks the settings, with these defaults");
check(zombie_zombies ~= nil and zombie_minutes ~= nil and zombie_respawn ~= nil and zombie_zombie_points ~= nil
	and zombie_survivor_points ~= nil, "and the mode reads them");
local needs = {};
for _, r in ipairs(g and g.requires or {}) do needs[r] = true; end
check(needs.botlink and needs.team_lock and needs.night, "it needs the engine link, the team lock and the night");
check(needs.teams_and_scores, "and Teams and Scores, for its scoreboard");
check(defaults.zombie_night == false, "its setup asks whether it is night");

print("\n14. the scoreboard: the survivors listed, the horde an unlisted team");
local function hex(str)
	return (string.gsub(str, ".", function(c) return string.format("%02x ", string.byte(c)); end));
end
local function sent_to(pid, sub)
	for i = #wire, 1, -1 do
		local to, data = wire[i][1], wire[i][2];
		if (to == pid and string.byte(data, 1) == 0x77 and string.byte(data, 2) == sub) then
			return data;
		end
	end
end
check(ext.id == 0x37 and ext.version == 1, "Teams and Scores is registered, 0x37 version 1");
-- teams are a map's: what the mode asked at its load is the next map's
finish_map_load();
local listed, unlisted, total = teams_of_map();
check(listed == 1 and unlisted == 1 and total == 2, "the map has one listed team and one unlisted: two in all");
check(ext.floor() == nil, "two teams: no client is held out for lacking the extension");
check(scores_target() == 0, "no score wins (the clock does), whatever ctf's capture limit is");
speaks[0] = true;
wire = {};
send_connected_players(0);
check(hex(sent_to(0, 0) or "") == hex(string.char(0x77, 0, 1, 1, 3, 2, 1) .. "Survivors\0"
		.. string.char(6, 5, 4) .. "Zombie\0"),
	"the Teams packet: Teams 1, Unlisted Teams 1, the survivors then the zombies, each B G R and its name");
check(wire[1] ~= nil and wire[1][2] == sent_to(0, 0) and core[#core][1] == "existing",
	"sent before the Existing Players");
wire = {};
send_connected_players(1);
check(#wire == 0, "a client without the extension is sent no Teams packet, and plays");
wire = {};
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

L.clean(check);
print(string.format("\n%d passed, %d failed", passed, failed));
os.exit(failed == 0 and 0 or 1);
