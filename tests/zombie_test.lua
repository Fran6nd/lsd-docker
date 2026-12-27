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
function get_position(pid)      -- a table of its own each time, as the core's: lib_ctf writes in it
	local p = at_pid[pid] or {x = 200.5, y = 200.5, z = 40};
	return {x = p.x, y = p.y, z = p.z};
end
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
function server.kill(pid, ktype, killer) players[pid].alive = false; after_player_destroy(pid); end
function server.after_player_destroy(pid) end
local on_spawn;            -- the waves' sections keep health and places too
function server.spawn_player(pid, pos)
	players[pid].alive = true;
	spawned[#spawned + 1] = pid;
	if (on_spawn ~= nil) then on_spawn(pid, pos); end
end
local restocks = {};
function server.restock(pid) players[pid].hp = 100; restocks[pid] = (restocks[pid] or 0) + 1; end
function server.tick() end
function server.after_map_altered() end       -- lib_ctf's
local function hurt(pid, hp, ktype, by)
	players[pid].hp = (players[pid].hp or 100) - hp;
	if (players[pid].hp <= 0) then kill(pid, ktype, by); end
end
function server.damage_player(pid, hp, ktype, by) hurt(pid, hp, ktype, by); end
function server.damage_player_directional(pid, hp, pos, ktype, by) hurt(pid, hp, ktype, by); end
-- the waves' sections keep a map
local on_rm, on_cull, on_map_done = function() return 0; end, function() end, function() end;
function server.block_action_rm(pos) return on_rm(pos); end
function server.block_action_cull() on_cull(); end
function server.finish_cull() end
function server.block_action() end
function server.on_disconnect(pid) end
function server.finish_map_load() on_map_done(); end
local on_pickup, on_capture = function() end, function() end;      -- the waves' sections keep the intels
function server.pickup_intel(pid) core[#core + 1] = {"pickup", pid}; on_pickup(pid); end
function server.capture_intel(pid, win) captured = {pid = pid, win = win}; on_capture(pid, win); end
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
zombie_waves = 0;     -- sections 1 to 14 are the classic game's; the waves are 15 on
load_mod("catalog/libs/walk/lib_walk.lua");
package.loaded.lib_bulk_destroy = load_mod("lsd/scripts/lib_bulk_destroy.lua");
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

check(string.find(code, "guard our_intel", 1, true) ~= nil and not string.find(code, "@sanctuary", 1, true),
	"with nobody to go for it waits round the crate");
-- a setting of the world as last told
local function world_setting(key)
	local v;
	for _, s in ipairs(settings) do if (s[1] == key and s[3] == nil) then v = s[2]; end end
	return v;
end
check(world_setting("zone") == "clear", "and the classic game keeps it out of nowhere");
f = io.open("bot/trees/survivor.bt");
text = f and f:read("*a") or "";
if (f) then f:close(); end
check(string.find(text, "tree survivor:", 1, true) ~= nil and string.find(text, "do fetch", 1, true) ~= nil
	and string.find(text, "do escort", 1, true) ~= nil and string.find(text, "do carry_home", 1, true) ~= nil,
	"bot/trees/survivor.bt: the bots beside the people fetch the crate, bring it home, and go with who has it");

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

--============================= THE WAVES ============================--
-- lib_ctf's tent, lib_botlink's level, and the core's health, restock and intels
local tent, put_tent = {x = 200, y = 256, z = 50}, {x = 200, y = 256};
function get_tentloc() return {tent, {x = 440, y = 256, z = 50}}; end
function move_tent(team, pos) if (team == 1) then tent = pos; end end
function get_col_top(p) local z = p.z; while (z > 0 and is_solid({x = p.x, y = p.y, z = z - 1})) do z = z - 1; end return z; end
local intel = {{x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}};     -- each a place, or the pid that has it
function get_intelloc() return {intel[1], intel[2]}; end
function move_intel(team, pos) intel[team] = pos; end
function drop_intel(pid, pos) intel[3 - players[pid].team] = pos; end
on_pickup = function(pid) intel[3 - players[pid].team] = pid; end
on_capture = function(pid) intel[3 - players[pid].team] = {x = 0, y = 0, z = 0}; end
local walls = {};          -- lib_block_filter's: "x y z" -> the team that built it
function block_team(x, y, z) return walls[x .. " " .. y .. " " .. z]; end
local level_of = {};
function botlink_level(pid, level) level_of[pid] = level; return level; end
function get_hp(pid) return players[pid].hp or 100; end
function set_hp(pid, hp) players[pid].hp = hp; end
-- the map: `land`, less the voxels gone, which a new map has again
local land = function(p) return p.z >= 50; end    -- flat, at the tent's level
local gone, edits_as_server, culled, map_done = {}, 0, 0, 0;
local function vox(p) return (p.z * 512 + p.y) * 512 + p.x; end
is_solid = function(p) return p.z >= 63 or (p.z >= 0 and land(p) and not gone[vox(p)]); end
local serving = false;
function server_edit(fn, ...) serving = true; fn(...); serving = false; end   -- lib_block_filter's
function get_anon_pid() return 255; end
function set_block_color() end
on_rm = function(pos)
	if (not is_solid(pos)) then return 0; end
	assert(serving and pos.z < 62 and map_done == 0, "cut as the server, over the floor, before the map is given out");
	gone[vox(pos)] = true;
	edits_as_server = edits_as_server + 1;
	return 1;
end
on_cull = function() culled = culled + 1; end
on_map_done = function() map_done = map_done + 1; end
function get_floor(p)
	for z = p.z, 63 do if (is_solid({x = p.x, y = p.y, z = z})) then return z; end end
	return 64;
end
bot_can_see = function() return true; end
on_spawn = function(pid, pos) players[pid].hp, at_pid[pid] = 100, pos; end
local real_add = botlink_add;
function botlink_add(opts)      -- a bot spawns where the chain says, as lib_bot has it
	local pid = real_add(opts);
	if (pid ~= nil) then level_of[pid] = opts.level; at_pid[pid] = get_spawn_position(pid); end
	return pid;
end
local FLOOR = 62;          -- the mode's: the sanctuary's floor
local HOME = {x = 200.5, y = 256.5, z = FLOOR - 2.251};  -- in the sanctuary
local AWAY = {x = 300.5, y = 256.5, z = 50 - 2.251};     -- and not
local function horde()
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
function place.before.finish_map_load() tent = {x = put_tent.x, y = put_tent.y, z = 50}; end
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
	gone, edits_as_server, culled, map_done = {}, 0, 0, 0;
	finish_map_load();
	captured = nil;
	reset();
	for _, pid in ipairs{...} do person(pid); at_pid[pid] = HOME; players[pid].hp = 100; end
end
zombie_waves, zombie_zombies = 10, 20;

print("\n15. waves: the build phase");
new_map();
run(300);
check(#horde() == 0 and captured == nil and not told(PID_BROADCAST, "Build phase"),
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

print("\n16. a wave: the horde, the crate, what a death is");
check(#horde() == 10, "ten zombies at once in the first wave");
local levels = true;
for _, pid in ipairs(horde()) do levels = levels and level_of[pid] == 1; end
check(levels, "at level 1: nine waves under the last one's, zombie_level (10)");
check(get_spawn_time(horde()[1]) == 0, "the core respawns none of them: the wave does");
local first = horde()[1];
kill(first, 0, 0);
step(1);
check(#horde() == 9 and on_team(2) == 10, "one killed is seen dead first, and no other is made for it");
run(3);
check(#horde() == 10 and players[first].alive and players[first].ammo[1] == 0, "then sent again, with no round");
for _ = 1, 15 do
	for _, pid in ipairs(horde()) do kill(pid, 0, 0); end
	run(4);
end
check(#horde() == 10 and crate_out(), "150 killed: they keep coming, no wave is won by killing");
check(crate_dist() >= 64 and crate_dist() <= 64 + 32 and intel[2].z == 50, "the crate lies on the land, 64 blocks and a bit from the sanctuary");
pickup_intel(horde()[1]);
check(type(intel[1]) == "table" and type(intel[2]) == "table", "no zombie picks an intel up");
local far_off = intel[2];
person(1); at_pid[1] = AWAY;
take(1);
check(intel[2] == 1, "a survivor who walks over it carries it");
at_pid[1] = AWAY;
reset();
kill(1, 0, horde()[1]);
check(type(intel[2]) == "table" and flat(intel[2], AWAY) < 1 and intel[2].z == 50, "its carrier dead, it lies where he fell");
check(told(1, "You are out until"), "and he is told he is out until the wave's end");
run(60);
check(not players[1].alive and flat(intel[2], AWAY) < 1, "out he is, however long, and there it stays");

print("\n17. the crate brought home, and the next wave");
players[0].hp, restocks = 20, {};
captured = nil;
take(0);
at_pid[0] = {x = 214.5, y = 256.5, z = HOME.z};
step(0.1);
check(intel[2] == 0 and captured == nil, "in the ring round it he is not home yet");
at_pid[0] = {x = 207.5, y = 256.5, z = HOME.z};
reset();
step(0.1);
check(captured ~= nil and captured.pid == 0 and captured.win == false, "a step into the sanctuary he is: a capture, which does not end the game");
check(told(PID_BROADCAST, "The crate is home: everybody resupplied! Wave 2 of 10 in 25 s"), "told to all");
check(players[0].hp == 100 and restocks[0] == 1, "the living are restocked and whole again");
check(players[1].alive, "the dead are back");
check(#horde() == 0 and not crate_out(), "the horde is struck down, the crate away");
players[1].hp = 100;
run(14);
check(#horde() == 0, "no zombie during the break");
kill(1, 0, 1);
check(told(1, "respawn in 10 s"), "who dies in it is back after zombie_respawn");
take(0);
check(type(intel[2]) == "table", "no crate to be had: the parked intel is nobody's");
at_pid[0] = HOME;
run(11);
check(told(PID_BROADCAST, "Wave 2 of 10 in 10 s"), "its last 10 s are told");
check(told(PID_BROADCAST, "Wave 2 of 10: the crate is at") and players[1].alive, "wave 2, whoever died in the break in it");
check(#horde() == 13 and level_of[horde()[1]] == 2, "three zombies more at once, a level higher, those there already too");
check(crate_dist() >= 88 and crate_dist() <= 88 + 32, "the crate 24 blocks farther (" .. math.floor(crate_dist()) .. ")");
for wave = 3, 5 do bring(0); run(27); end
check(#horde() == 20, "wave 5: zombie_zombies is the most at once");
zombie_zombies, zombie_level = 5, 3;
bring(0); run(27);
check(#horde() == 5 and level_of[horde()[1]] == 1, "lowered, live, and no level under 1");
zombie_zombies, zombie_level = 20, 10;
restocks = {};
run(30);
check(next(restocks) == nil, "nothing is free: no restock at the tent, however long");
players[0].hp = 40;
run(30);
check(players[0].hp == 40, "nor any health");
restock(0);
check(players[0].hp == 100, "a restock got another way (a reward) is the core's");

print("\n18. a wave lost, and the game");
zombie_build_secs = 0;
new_map(0, 1);
run(2);
check(#horde() == 10 and not told(PID_BROADCAST, "Build phase"), "no build phase with zombie_build_secs 0");
reset();
run(120);
check(told(PID_BROADCAST, "120 s left to bring the crate home"), "the time left is told, by halves");
run(110);
check(told(PID_BROADCAST, "10 s left to bring"), "to its last ten seconds");
take(1);
at_pid[1], at_pid[0], players[0].hp = AWAY, AWAY, 30;
run(10);
check(told(PID_BROADCAST, "Too late for the crate! Lives left: 2. Wave 1 again in 25 s"), "the time up: a life of three gone, the same wave again");
check(#horde() == 0 and not crate_out() and flat(at_pid[0], HOME) < 12 and flat(at_pid[1], HOME) < 12 and players[0].hp == 100,
	"the horde struck down, the crate off its carrier, everybody spawned anew in the sanctuary");
local before_dist = crate_dist();
run(27);
check(told(PID_BROADCAST, "Wave 1 of 10: the crate is at") and crate_out(), "then wave 1 again, a crate out again");
reset();
kill(0, 0, horde()[1]);
step(1);
check(not told(PID_BROADCAST, "Nobody is left"), "one dead of two: the wave goes on");
kill(1, 0, horde()[1]);
step(1);
check(told(PID_BROADCAST, "Nobody is left alive! Lives left: 1. Wave 1 again"), "both: a life gone");
check(players[0].alive and players[1].alive, "and both are back");
run(27);
captured = nil;
kill(0, 0, horde()[1]); kill(1, 0, horde()[1]);
step(1);
check(told(PID_BROADCAST, "No life left: Zombie wins!") and captured ~= nil and captured.win == true and players[captured.pid].team == 2,
	"the last life: the zombies win, by the core's winning capture");
captured = nil;
run(30);
check(captured == nil, "once");
zombie_lives = 1;
new_map(0);
run(2);
kill(0, 0, horde()[1]);
step(1);
check(captured ~= nil and captured.win == true, "zombie_lives is a setting");
zombie_lives = 3;
zombie_wave_secs = 30;
new_map(0);
run(2);
reset();
run(30);
check(told(PID_BROADCAST, "Too late"), "zombie_wave_secs too");
zombie_wave_secs = 240;

print("\n18a. who joins is told where the game is");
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

print("\n18aa. every life of a survivor begins in the sanctuary");
local spawn_was, lives_seen, outside = on_spawn, 0, 0;
on_spawn = function(pid, pos)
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
kill(1, 0, horde()[1]);
bring(0);
check(lives_seen == 6 and players[1].alive and outside == 0, "back as the crate is home");
run(27);
kill(1, 0, horde()[1]);
run(241);
check(told(PID_BROADCAST, "Too late") and lives_seen >= 8 and outside == 0, "and all of them as a wave is lost");
on_spawn = spawn_was;

print("\n18b. where a crate may be");
-- an island of 100 round the sanctuary with a mesa on it of sheer sides and a
-- beach to the west; across the sea a beach there, and a cliff to the east
local flat_was = land;
land = function(p)
	local d = flat(p, {x = 200, y = 256});
	if (d < 100) then return p.z >= ((p.x > 240 and p.x < 270) and 40 or 55 + math.max(0, math.ceil((115 - p.x) / 2))); end
	return p.x > 400 and p.z >= 50 or p.x < 60 and p.z >= 62;
end
zombie_run, zombie_run_growth = 0, 60;
new_map(0);
run(2);
local mesa, over_sea, shore, wet, near, seen_it = 0, 0, 0, 0, 0, 0;
for wave = 1, 9 do
	local c = intel[2];
	if (c.x > 240 and c.x < 270) then mesa = mesa + 1; end
	if (c.x > 400) then over_sea = over_sea + 1; end
	if (c.x < 60) then shore = shore + 1; end
	if (c.z >= 63) then wet = wet + 1; end
	if (crate_dist() <= 16) then near = near + 1; end
	bring(0); run(27);
end
check(mesa == 0 and over_sea == 0, "never where nobody walks up to: a mesa, a coast of cliffs");
check(shore > 0, "but a beach across the sea is walked to");
check(wet == 0 and near == 0, "never in the water, nor in the clearing");
zombie_run, zombie_run_growth = 64, 24;
land = flat_was;
bot_can_see = function(_, pos) return pos.x < 200; end
local open = 0;
for _ = 1, 12 do
	new_map(0);
	run(2);
	if (intel[2].x < 200) then open = open + 1; end
end
check(open == 0, "out of the survivors' sight");
bot_can_see = function() return true; end
land = function() return false; end
new_map(0);
run(2);
check(crate_out() and flat(intel[2], {x = 217, y = 257}) < 2, "a map with no land at all: right outside the clearing");
land = flat_was;
zombie_build_secs = 90;

print("\n19. the sanctuary: cleared to the sky as the map loads, before anybody has it");
-- a rock hung over it, a wall of the map's through it, and land 13 over the bottom
land = function(p)
	return p.z >= 50 or (p.x == 205 and p.z >= 30) or (p.z == 10 and math.abs(p.x - 200) < 40 and math.abs(p.y - 256) < 40);
end
-- how many voxels stand over the floor in the disc of that radius round x, y
local function standing(x0, y0, r)
	local n = 0;
	for x = x0 - r - 1, x0 + r do for y = y0 - r - 1, y0 + r do
		if ((x + 0.5 - x0)^2 + (y + 0.5 - y0)^2 <= r * r) then
			for z = 0, FLOOR - 1 do if (is_solid({x = x, y = y, z = z})) then n = n + 1; end end
		end
	end end
	return n;
end
new_map(0, 1);
check(standing(200, 256, 16) == 0 and is_solid({x = 200, y = 256, z = FLOOR}),
	"nothing over the floor in the sanctuary and eight blocks round it, up to the sky");
check(is_solid({x = 200 + 12, y = 256 + 12, z = 50}) and standing(200, 256, 18) > 0, "and the land goes on past that");
check(culled == edits_as_server and culled > 0, "what hung on it is left to the server's collapse");
check(map_done == 1, "then the map is given to the clients and the bots");
check(tent.x == 200 and tent.y == 256 and tent.z == FLOOR, "the tent on its floor, where it stood");
-- a man's walk: up a block as he goes, no jump
local function walks_out(dx, dy)
	local x, y, feet = 200 + (dx < 0 and -16 or dx * 15), 256 + (dy < 0 and -16 or dy * 15), FLOOR;
	for _ = 1, 40 do
		x, y = x + dx, y + dy;
		local top = get_floor({x = x, y = y, z = 11});        -- under the rock
		if (feet - top > 1) then return false; end
		feet = top;
	end
	return feet == 50;
end
check(walks_out(1, 0) and walks_out(-1, 0) and walks_out(0, 1) and walks_out(0, -1), "a way out on each side, up onto the land");
check(not walks_out(1, 1), "(and cliffs elsewhere)");
put_tent = {x = 5, y = 509};
new_map(0);
check(tent.x == 16 and tent.y == 496 and standing(16, 496, 16) == 0, "by the map's edge: kept whole inside the map");
put_tent = {x = 200, y = 256};
zombie_sanctuary_size, zombie_sanctuary_margin = 6, 0;
new_map(0);
check(standing(200, 256, 3) == 0 and standing(200, 256, 8) > 0, "its size and the clear ring's width are settings");
zombie_sanctuary_size, zombie_sanctuary_margin = 16, 8;

print("\n20. the sanctuary: what may be done there");
land = function(p) return p.z >= 50; end
new_map(0, 1);
step(1);
players[0].hp, players[1].hp = 40, 40;
at_pid[1] = AWAY;
at_pid[1] = AWAY;
run(100);
local digger = horde()[1];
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
check(refused(0, 214, 256, 60) and refused(0, 209, 256, 20), "and not in the ring: it stays clear");
b, d = may(0, 216, 256, 49);
check(b == true and d == true, "past it he builds as anywhere");
check(refused(nil, 203, 256, 60), "nor does the world (a blast of nobody's) break what is built there");
protected = 203;
check(refused(0, 203, 256, 60), "what the mode below protects stays protected in it");
protected = nil;
-- a zombie in it burns
local h = horde();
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
local flat_land = land;
-- the whole disc built full, to the sky: every block a survivor may put
local cut = gone;
gone = {};
land = function(p)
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
gone, land = cut, flat_land;
land = function(p) return p.z >= 50 or p.z == 57; end
gone = {}; for x = 180, 220 do for y = 236, 276 do for z = 50, FLOOR - 1 do if (z ~= 57) then gone[vox({x = x, y = y, z = z})] = true; end end end end
check(get_spawn_position(0).z == HOME.z, "under the roof they built, not on it");
gone = {}; for x = 180, 220 do for y = 236, 276 do for z = 50, FLOOR - 2 do if (z ~= 57) then gone[vox({x = x, y = y, z = z})] = true; end end end end
check(get_spawn_position(0).z == HOME.z - 1, "on the floor they built, where there is one");
land = flat_land;
local inside = 0;
at_pid[0], at_pid[1] = {x = 240.5, y = 256.5, z = HOME.z}, {x = 240.5, y = 256.5, z = HOME.z};
walls = {};
land = function(p) return p.z >= 50 or p.z == 45; end       -- a floor put over it all since
for _ = 1, 300 do if (flat(get_spawn_position(digger), {x = 200, y = 256}) <= 16) then inside = inside + 1; end end
land = flat_land;
check(inside == 0, "no zombie appears in the clearing");
-- what the engine is told of it: the zombies' zone with no entry is the disc,
-- column for column
local function shut_as(r)
	local wrong, boxes = 0, {};
	for box in string.gmatch(world_setting("zone") .. ";", "([^;]*);") do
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

print("\n21. the last wave");
zombie_waves = 2;
new_map(0);
run(2);
bring(0);
check(captured.win == false, "the first of two won: not the game yet");
run(27);
reset();
check(level_of[horde()[1]] == 10, "the last wave's are of zombie_level");
captured = nil;
bring(0);
check(told(PID_BROADCAST, "The last crate is home: Survivors wins") and captured ~= nil and captured.win == true
	and captured.pid == 0, "the last crate home: the survivors win, by its carrier's capture");
captured = nil;
run(30);
check(captured == nil, "once");
zombie_waves = 10;
new_map(0);
run(2);
take(0);
at_pid[0] = AWAY;
kill(horde()[1], 0, 0);
after_player_destroy(0);
on_disconnect(0);
players[0] = nil;
run(2);
check(#horde() == 0 and not crate_out(), "the last person gone: the game is over with him, the crate away");
reset();
person(0);
at_pid[0] = HOME;
run(2);
check(told(PID_BROADCAST, "Wave 1 of 10") and scores_team(1) == 0, "and begins again with the next");
zombie_waves = 0;
new_map(0);
step(1);
check(#horde() == 20 and get_spawn_time(horde()[1]) == 12345 and get_spawn_position(0).x == 1
	and may_edit_block(horde()[1], {x = 200, y = 256, z = 50}, 1) == true,
	"zombie_waves 0, at the next map: the classic game, with no sanctuary");
zombie_survivor_bots = 1;
step(1);
check(world_setting("zone") == "clear" and made[#made].tree == "tdm", "nor any for the engine; and the bots beside the people fight as in tdm");
zombie_survivor_bots = 0;
step(1);

mod.on_unload();
zombie_waves = 10;
mod.on_load();
person(0);
step(1);
check(told(0, "best score") and edits_as_server == 0, "loaded onto a map already out: the classic game, and nothing cut, until the next");

print("\n22. the setup asks for them");
check(defaults.zombie_waves == 10 and defaults.zombie_build_secs == 90 and defaults.zombie_sanctuary_size == 16,
	"the waves, the time to build and the sanctuary's size");
check(defaults.zombie_wave_secs == zombie_wave_secs and defaults.zombie_lives == zombie_lives and needs.walk, "a wave's time and the lives; and it needs lib_walk");

L.clean(check);
print(string.format("\n%d passed, %d failed", passed, failed));
os.exit(failed == 0 and 0 or 1);
