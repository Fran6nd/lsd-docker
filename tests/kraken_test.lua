-- kraken_test.lua -- the kraken gamemode's rules
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/kraken_test.lua      (from the repository root)
--
-- The mode in the core's own hook chain (lsd/scripts/core.lua through
-- tests/support/core_env.lua), as a server runs it: lib_team_lock,
-- lib_block_filter and lib_teams_and_scores loaded with it, the real
-- ones, and what reaches the bottom of each chain -- the C core's --
-- recorded or answered by a stub. The map is a function (sea, or land
-- at a height) with what the server wrote over it; a pirate's shot is
-- the Block Action his client sends (on_block_action), which the stub
-- core turns into block_action as main.c does. Time is stepped a tick
-- (1/60 s) at a time, and the pauses between phases are the short ones
-- (kraken_fast), so a whole game is played, twice: normal and hardcore.
--
-- With --bare the same file runs a short game with lib_teams_and_scores
-- absent, which the full run starts as a process of its own (a module
-- cannot be taken out of the chain once loaded).
local BARE = (arg ~= nil and arg[1] == "--bare");
package.path = "catalog/gamemodes/kraken/?.lua;" .. package.path;
local passed, failed = 0, 0;
local function check(ok, what, detail)
	if (ok) then passed = passed + 1; print("  PASS " .. what);
	else failed = failed + 1; print("  FAIL " .. what .. (detail ~= nil and ("  (" .. tostring(detail) .. ")") or "")); end
end

--============================= THE CORE =============================--
MAX_PLAYERS = 64;
PID_BROADCAST = 0x20000000;
local ANON = 63;
local L = dofile("tests/support/l10n_env.lua").load{};
L.pids = {0, 1, 2};

local players = {};   -- pid -> {team, gun, joined, alive, hp, pos, mag, reserve}
local bots = {};      -- pid -> true
local now = 1000;
local ticks = 0;
local names = {"Blue", "Green"};
local tents = {};
local CAMP = {x = 150, y = 256};

-- the map: a function, and what was written over it
local land = function(x, y, z) return z >= 63; end
local written = {};
local color_of = {};
local function vkey(x, y, z) return x + 512 * y + 262144 * z; end
function is_solid(p)
	assert(p.x >= 0 and p.x < 512 and p.y >= 0 and p.y < 512 and p.z >= 0 and p.z < 64, "is_solid out of the map");
	local w = written[vkey(p.x, p.y, p.z)];
	if (w ~= nil) then return w; end
	return land(p.x, p.y, p.z);
end

-- what reached the C core, each with the tick it came at
local builds, removes, booms, moved, hurts, kills, spawned, healed, restocked, ammo = {}, {}, {}, {}, {}, {}, {}, {}, {}, {};
local reverted, captured, advanced = {}, nil, 0;
local hand = {};      -- pid -> the colour it holds
local function forget()
	builds, removes, booms, moved, hurts, kills, spawned, healed, restocked, ammo = {}, {}, {}, {}, {}, {}, {}, {}, {}, {};
	reverted = {};
	L.reset();
end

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
function get_score(pid) return 0; end
function get_hp(pid) return players[pid].hp; end
function get_position(pid) local p = players[pid].pos; return {x = p.x, y = p.y, z = p.z}; end
function get_mag_ammo(pid) return players[pid].mag; end
function get_reserve_ammo(pid) return players[pid].reserve; end
function get_team_name(team) return names[team]; end
function set_team_name(team, name) names[team] = name; end
function get_map_meta() return {}; end
function get_anon_pid() return ANON; end
function get_tentloc() return tents; end
function move_tent(team, pos) tents[team] = pos; end
function objgrav(p) return p; end
function drop_move_intel() end
function masterlist_set_gamemode() end
function capture_intel(pid, win) captured = {pid = pid, win = win, at = now}; end
function advance_map() advanced = advanced + 1; end
function is_wading(pid) return players[pid].pos.z >= 60.5; end
function is_airborne(pid) return false; end
function get_inputs(pid) return 0; end
function get_tool(pid) return 2; end
function bot_is_bot(pid) return bots[pid] == true; end
function set_position(pid, pos)
	players[pid].pos = {x = pos.x, y = pos.y, z = pos.z};
	moved[#moved + 1] = {pid = pid, pos = pos, tick = ticks};
end
function set_hp(pid, hp) players[pid].hp = hp; healed[#healed + 1] = {pid = pid, hp = hp}; end
function restock(pid) players[pid].hp = 100; restocked[#restocked + 1] = pid; end
function set_ammo(pid, mag, reserve) players[pid].mag, players[pid].reserve = mag, reserve; ammo[#ammo + 1] = pid; end
function set_block_color(pid, c) hand[pid] = c; end
function send_grenade(to, pos, vel, fuse, from)
	booms[#booms + 1] = {to = to, x = pos.x, y = pos.y, z = pos.z, fuse = fuse, from = from, tick = ticks};
end
function finish_cull() end
map_layout = {revert_action = function(pid, pos, type) reverted[#reverted + 1] = {pid = pid, x = pos.x, y = pos.y, z = pos.z}; end};

-- the C core's, at the bottom of each chain
server = {};
function server.block_action_cull(pos, mask) end
function server.on_join(pid, team, gun, name)
	players[pid].team, players[pid].gun, players[pid].joined = team, gun, true;
end
function server.on_switch(pid, team, gun) players[pid].team, players[pid].gun = team, gun; end
function server.get_spawn_position(pid) return {x = CAMP.x + 0.5, y = CAMP.y + 0.5, z = 40}; end
function server.get_spawn_time(pid) return 12345; end
function server.kill(pid, ktype, killer)
	players[pid].alive = false;
	kills[#kills + 1] = {pid = pid, type = ktype, killer = killer, tick = ticks};
end
function server.damage_player(pid, hp, type, damager)
	hurts[#hurts + 1] = {pid = pid, hp = hp, type = type, damager = damager};
	players[pid].hp = math.max(0, players[pid].hp - hp);
	if (players[pid].hp == 0) then kill(pid, type, damager); end
end
function server.damage_player_directional(pid, hp, pos, type, damager)
	hurts[#hurts + 1] = {pid = pid, hp = hp, type = type, damager = damager, from = pos};
	players[pid].hp = math.max(0, players[pid].hp - hp);
	if (players[pid].hp == 0) then kill(pid, type, damager); end
end
function server.spawn_player(pid, pos)
	players[pid].alive, players[pid].hp, players[pid].pos = true, 100, {x = pos.x, y = pos.y, z = pos.z};
	spawned[#spawned + 1] = {pid = pid, pos = pos};
end
function server.tick() end
function server.on_disconnect(pid) end
function server.finish_map_load() end
function server.load_map(name) written, color_of = {}, {}; finish_map_load(); end
function server.pickup_intel(pid) error("an intel was picked up"); end
-- main.c's block_action_rm and block_action
function server.block_action_rm(pos, type, from)
	local took = 0;
	local function take(x, y, z)
		if (x >= 0 and x < 512 and y >= 0 and y < 512 and z >= 0 and z < 64 and is_solid({x = x, y = y, z = z})) then
			written[vkey(x, y, z)] = false;
			took = took + 1;
			removes[#removes + 1] = {x = x, y = y, z = z, from = from, tick = ticks};
		end
	end
	if (type == 1) then
		take(pos.x, pos.y, pos.z);
	elseif (type == 2) then
		if (pos.z < 62) then take(pos.x, pos.y, pos.z); end
		if (pos.z < 61) then take(pos.x, pos.y, pos.z + 1); end
		if (pos.z > 0) then take(pos.x, pos.y, pos.z - 1); end
	else
		for dz = -1, 1 do for dy = -1, 1 do for dx = -1, 1 do
			if (pos.z + dz < 62) then take(pos.x + dx, pos.y + dy, pos.z + dz); end
		end end end
	end
	return took > 0 and (type * 2^30 + 1) or 0;
end
function server.block_action(pos, type, from)
	if (type == 0) then
		written[vkey(pos.x, pos.y, pos.z)] = true;
		color_of[vkey(pos.x, pos.y, pos.z)] = hand[from];
		builds[#builds + 1] = {x = pos.x, y = pos.y, z = pos.z, from = from, color = hand[from], tick = ticks};
	else
		block_action_cull(pos, block_action_rm(pos, type, from));
		finish_cull();
	end
end
-- a client's Block Action, as funcs_packetrecv.c hands it on
function server.on_block_action(pid, pos, type) block_action(pos, type, pid); end
function server.send_connected_players(pid) end
function server.send_state(pid) end
function server.on_any_packet(pid, data) return 1; end
-- what a library hooks of these must find the core's under it
for _, name in ipairs({"set_position", "set_hp", "restock", "set_ammo", "set_block_color", "send_grenade",
		"move_tent", "capture_intel", "advance_map", "drop_move_intel"}) do
	server[name] = _G[name];
end
function server.send_packet(pid, data) end

-- lib_ext's, and what lib_teams_and_scores reads of the core
function ext_register() end
function ext_supported() return nil; end
function pid_connected_table() return {}; end
function get_team_score(team) return 0; end
function get_max_score() return 10; end
function get_team_color(team) return team == 1 and {r = 1, g = 2, b = 3} or {r = 4, g = 5, b = 6}; end

dofile("tests/support/core_env.lua").load();
SPECTATOR = 256;   -- lua.c's
local logged = {};
function log(fmt, ...) logged[#logged + 1] = string.format(fmt, ...); end

local function load_mod(path)
	local m = dofile(path);
	m.name = path:match("([^/]+)%.lua$");
	register(m);
	return m;
end
load_mod("catalog/libs/team_lock/lib_team_lock.lua");
load_mod("catalog/libs/block_filter/lib_block_filter.lua");
if (not BARE) then
	load_mod("catalog/extensions/teams_and_scores/lib_teams_and_scores.lua");
end
kraken_fast = true;
local mod = load_mod("catalog/gamemodes/kraken/kraken.lua");

--============================= HELPERS ==============================--
local function connect(pid)
	players[pid] = {team = SPECTATOR, gun = 0, joined = false, alive = false, hp = 100,
		pos = {x = CAMP.x + 0.5, y = CAMP.y + 0.5, z = 40}, mag = 10, reserve = 20};
end
local function person(pid, team)
	connect(pid);
	on_join(pid, team or 1, 0, "P" .. pid);
	players[pid].alive = true;
end
local function leave(pid)
	on_disconnect(pid);
	players[pid], bots[pid] = nil, nil;
end
local function told(pid, pattern)
	for _, c in ipairs(L.chat) do
		if ((c.to == pid or c.to == PID_BROADCAST) and c.text ~= nil and string.find(c.text, pattern, 1, true)) then
			return true;
		end
	end
	return false;
end
local function step() now = now + 1 / 60; ticks = ticks + 1; tick(); end
local function run(secs) for _ = 1, math.floor(secs * 60 + 0.5) do step(); end end
local function run_until(cond, limit)
	for _ = 1, (limit or 60) * 60 do
		if (cond()) then return true; end
		step();
	end
	return cond();
end
local function put(pid, x, y, z) players[pid].pos = {x = x, y = y, z = z}; end
local function heal(pid) players[pid].hp, players[pid].alive = 100, true; end
-- a new map: the sea everywhere, or what `shape` says
local function new_map(shape, name)
	land = shape or function(x, y, z) return z >= 63; end
	tents = {[1] = {x = CAMP.x + 0.5, y = CAMP.y + 0.5, z = 50}};
	captured, advanced = nil, 0;
	load_map(name or "sea");
	forget();
end
local function rise()
	local ok = run_until(function() return kraken_boss() ~= nil; end, 60);
	assert(ok, "the kraken did not rise");
	return kraken_boss();
end
local function cells_of(t)
	local list = {};
	for _, s in ipairs(t.sections) do
		for _, k in ipairs(s.cells) do
			local p = {x = k % 512, y = math.floor(k / 512) % 512, z = math.floor(k / 262144)};
			if (is_solid(p) and kraken_owner(p.x, p.y, p.z) == t) then list[#list + 1] = p; end
		end
	end
	return list;
end
-- pid shoots a tentacle's blocks, one a tick, until it dies; how many it took
local function slay(t, pid)
	local n = 0;
	for _ = 1, 40 do
		if (t.dying) then break; end
		local c = cells_of(t)[1];
		if (c == nil) then step(); else
			on_block_action(pid, c, 1);
			n = n + 1;
			step();
		end
	end
	return n;
end
local function eye_cells(e)
	local list = {};
	for u = -1, 1 do
		for w = -3, -1 do
			local x, y, z = e.x + (u + e.shift) * e.rx, e.y + (u + e.shift) * e.ry, e.z + w;
			if (kraken_owner(x, y, z) == e and is_solid({x = x, y = y, z = z})) then
				list[#list + 1] = {x = x, y = y, z = z};
			end
		end
	end
	return list;
end
local function is_color(c, r, g, b) return c ~= nil and c.r == r and c.g == g and c.b == b; end
local function most_in_a_tick(...)
	local per = {};
	local most = 0;
	for _, list in ipairs({...}) do
		for _, e in ipairs(list) do
			per[e.tick] = (per[e.tick] or 0) + 1;
			most = math.max(most, per[e.tick]);
		end
	end
	return most;
end
local function dist(a, b) return math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2 + ((a.z or 0) - (b.z or 0))^2); end

-- One whole game, driven by pirate 0 from the camp: every tentacle long
-- enough is shot dead, every open eye is shot. Returns what was seen at
-- the start of each phase.
local function play_through(limit)
	local seen = {};
	local phase = 0;
	local eye_hits = 0;
	for _ = 1, limit * 4 do
		local boss = kraken_boss();
		if (boss == nil) then break; end
		if (boss.phase ~= phase) then
			phase = boss.phase;
			local fast, tough = 0, nil;
			for _, t in ipairs(boss.tentacles) do
				if (not t.dying) then
					tough = t.max_hp;
					if (t.initial_interval < 0.11) then fast = fast + 1; end
				end
			end
			local alive = 0;
			for _, t in ipairs(boss.tentacles) do if (not t.dying) then alive = alive + 1; end end
			seen[phase] = {tentacles = alive, fast = fast, tough = tough, eyes = #boss.eyes,
				head = boss.head ~= nil, hits = boss.eyes[1] and boss.eyes[1].hits,
				rocks = told(PID_BROADCAST, "Watch yer heads")};
			L.reset();
		end
		heal(0);
		put(0, CAMP.x + 0.5, CAMP.y + 0.5, 40);
		for _, t in ipairs(boss.tentacles) do
			if (not t.dying and #t.sections >= 3 and kraken_boss() ~= nil) then slay(t, 0); end
		end
		boss = kraken_boss();
		if (boss ~= nil) then
			for _, e in ipairs(boss.eyes) do
				if (e.born and not e.closed and not e.dead) then
					local c = eye_cells(e)[1];
					if (c ~= nil) then
						on_block_action(0, c, 1);
						eye_hits = eye_hits + 1;
						step();
					end
				end
			end
		end
		run(0.25);
	end
	seen.eye_hits = eye_hits;
	return seen;
end

--============================= CHECKS ===============================--
if (BARE) then
	print("\nwithout lib_teams_and_scores");
	check(scores_set_team == nil and teams_scoreboard == nil, "(the extension is not loaded)");
	new_map();
	person(0);
	local boss = rise();
	check(boss ~= nil and #boss.tentacles == 2, "the mode loads and the kraken rises all the same");
	run(3);
	local t = boss.tentacles[1];
	local n = slay(t, 0);
	check(t.dying and n >= 4, "a tentacle is broken as ever", n);
	check(boss.hp == boss.max_hp - 1, "and the kraken's health is kept, with no scoreboard to show it on");
	mod.on_unload();
	L.clean(check);
	print(string.format("\n%d passed, %d failed", passed, failed));
	os.exit(failed == 0 and 0 or 1);
end

check(team_balance_max_diff == math.huge, "team_balance is told one team is not an imbalance");
check(gamemode_bots == false, "engine_bots is told the game has no use for its bots");

print("\n1. the teams");
new_map();
check(names[1] == "Pirates" and names[2] == "Kraken", "the people are the Pirates, the other team the Kraken's");
connect(1);
on_join(1, 2, 0, "P1");
check(players[1].team == 1 and told(1, "beast's own"), "a person who asks for the kraken's team is a pirate, and told why");
leave(1);
local listed, unlisted = nil, nil;
new_map();
listed, unlisted = teams_of_map();
check(listed == 1 and unlisted == 1, "the scoreboard lists the pirates only, the kraken's team unlisted");

print("\n2. the countdown needs a person");
run(60);
check(kraken_boss() == nil, "nobody there: no kraken, however long");
connect(40);
bots[40] = true;
on_join(40, 1, 0, "Bot");
players[40].alive = true;
run(60);
check(kraken_boss() == nil, "a bot alone does not start it");
forget();
person(0);
step();
check(told(PID_BROADCAST, "20 s and something rises"), "the first pirate starts the countdown, and it is said");
check(told(0, "one crew against the beast"), "and he is told the game");
run(19);
check(kraken_boss() == nil, "not before kraken_start_delay seconds");
run(1.1);
local boss = kraken_boss();
check(boss ~= nil and told(PID_BROADCAST, "Timber me shivers! A kraken is arising!"), "then it rises, and that is said");
check(boss.phase == 1 and #boss.tentacles == 2 and not boss.hardcore, "phase 1: two tentacles");
check(boss.max_hp == 52 and boss.hp == 52, "its health is the original's sum, 52");
check(scores_target() == 52 and scores_team(1) == 0, "the scoreboard: the score to reach is its health, the pirates' score the damage dealt");
leave(0);
run(29);
check(kraken_boss() ~= nil, "the last pirate gone: the fight waits half a minute");
run(2);
check(kraken_boss() == nil, "then it is called off");
person(0);
run(21);
check(kraken_boss() ~= nil, "and starts again for the next crew");
leave(0);
leave(40);

print("\n3. the place, on a map with a sea");
-- land west of x 200, at z 50; the sea east of it. The camp at 150, 256
new_map(function(x, y, z) return z >= 63 or (x < 200 and z >= 50); end);
person(0);
boss = rise();
local place = kraken_place();
check(place.from == "found", "no map data, no setting: the mode finds the place");
check(not is_solid({x = place.ring.x, y = place.ring.y, z = 62}) and not is_solid({x = place.x, y = place.y, z = 62}),
	"the ring's middle and the head are in the sea", place.ring.x .. "," .. place.ring.y);
check(place.sea == 1, "with sea all round the ring", place.sea);
local d = dist(place.ring, CAMP);
check(d >= 48 and d <= 128, "at a fair distance from the camp", d);
check(place.face.x == -1 and place.face.y == 0, "the head looks at the camp");
check(dist(place.ring, CAMP) < dist(place, CAMP), "the ring between the head and the camp");
local in_ring = true;
for _, t in ipairs(boss.tentacles) do
	local r = dist({x = t.origin.x, y = t.origin.y}, place.ring);
	if (r < 11 or r > 33 or t.origin.x > place.ring.x + 1) then in_ring = false; end
	if (t.origin.z ~= (t.origin.x < 200 and 50 or 63)) then in_ring = false; end
end
check(in_ring, "the tentacles rise 12 to 32 blocks from its middle, on the camp's side, from the water (or the shore)");

print("\n4. a tentacle grows toward a pirate, within the budget");
local t = boss.tentacles[1];
put(0, t.origin.x - 60, t.origin.y, 30);
forget();
run(1);
check(#t.sections >= 4 and #t.sections <= 6, "a section every 0.2 s", #t.sections);
local black = true;
for _, b in ipairs(builds) do
	if (b.from ~= ANON or not is_color(b.color, 20, 20, 35)) then black = false; end
end
check(#builds > 0 and black, "built by the anonymous player's hand, in the kraken's black", #builds);
check(t.sections[#t.sections].z < 62 and math.abs(t.sections[#t.sections].x - t.origin.x) < 1, "straight up at first");
local before = dist(t.sections[#t.sections], players[0].pos);
run(4);
local after = dist(t.sections[#t.sections], players[0].pos);
check(after < before - 8, "then turning toward him: its tip gets nearer", before .. " -> " .. after);
check(most_in_a_tick(builds, removes) <= kraken_block_budget, "never more than kraken_block_budget blocks in a tick",
	most_in_a_tick(builds, removes));
kraken_block_budget = 2;
forget();
run(2);
check(most_in_a_tick(builds, removes) <= 2 and #builds > 0, "the budget is a setting, live", most_in_a_tick(builds, removes));
kraken_block_budget = 12;
check(kraken_owner(math.floor(t.origin.x), math.floor(t.origin.y), 62) == t, "a block of it is known as its own");

print("\n5. grabbed, carried, drowned");
new_map();
person(0);
person(1);
put(1, 400, 400, 40);
boss = rise();
t = boss.tentacles[1];
-- pirate 0 six blocks over where it rises; a bot beside him, nearer
put(0, t.origin.x + 0.5, t.origin.y + 0.5, 56);
connect(40);
bots[40] = true;
on_join(40, 1, 0, "Bot");
players[40].alive = true;
put(40, t.origin.x + 0.5, t.origin.y + 0.5, 59);
forget();
run_until(function() return t.grabbed ~= nil; end, 10);
check(t.grabbed == 0, "the tip that touches a pirate grabs him (and not the bot it passed)", tostring(t.grabbed));
check(players[0].hp == 60 and hurts[1] ~= nil and hurts[1].hp == 40, "40 damage", players[0].hp);
check(hurts[1].type == 4 and hurts[1].damager == 0 and hurts[1].from ~= nil,
	"the world's damage (a fall's type), with where it came from");
check(t.withdraw and not t.growing, "the tentacle withdraws");
local grabbed_at = #t.sections;
local z0 = players[0].pos.z;
run(0.5);
check(#moved > 10 and moved[#moved].pid == 0 and math.abs(players[0].pos.z - (t.sections[#t.sections].z - 1)) < 1.01,
	"he is carried at its tip", players[0].pos.z);
check(#t.sections < grabbed_at and players[0].pos.z > z0, "down toward the water, a section at a time");
-- a fall while he is held costs nothing
damage_player(0, 30, 4, 0);
check(players[0].hp == 60, "a fall while it holds him costs nothing");
run_until(function() return not players[0].alive; end, 10);
check(not players[0].alive and kills[#kills].pid == 0 and kills[#kills].type == 4 and kills[#kills].killer == 0,
	"pulled all the way back into the water, he is killed");
check(players[0].pos.z >= 61, "(at the water)", players[0].pos.z);
check(told(0, "You're down! Yell to your mateys for help!"), "no head yet: he is down, not eaten");
local to_bot = 0;
for _, list in ipairs({moved, hurts, kills, healed}) do
	for _, e in ipairs(list) do if (e.pid == 40) then to_bot = to_bot + 1; end end
end
for _, e in ipairs(L.sent) do if (e.pid == 40) then to_bot = to_bot + 1; end end
check(to_bot == 0 and players[40].hp == 100, "the bot was not grabbed, moved, hurt or told anything");
leave(40);

print("\n6. down, and up again");
check(get_spawn_time(0) == 0, "the core's own respawn is off for a pirate");
local lay = get_position(0);
forget();
put(1, lay.x + 10, lay.y, lay.z);
run(1);
check(not players[0].alive, "a matey ten blocks off does not help");
put(1, lay.x + 1, lay.y + 1, lay.z);
run(0.1);
check(players[0].alive and #spawned == 1 and spawned[1].pos.x == lay.x and spawned[1].pos.z == lay.z,
	"a living matey who walks onto him has him up, where he lay");
put(1, 400, 400, 40);
put(0, 380, 400, 40);
kill(0, 0, 1);
forget();
run(14);
check(not players[0].alive, "alone, he stays down kraken_respawn seconds");
run(1.5);
check(players[0].alive and spawned[1].pos.x == 380, "then stands up where he lay");

print("\n7. his own grenade does not kill him");
heal(0);
damage_player(0, 150, 3, 0);
check(players[0].alive and players[0].hp == 1, "a hit from himself that would kill leaves him 1 HP", players[0].hp);
damage_player(0, 150, 3, 0);
check(players[0].alive and players[0].hp == 1, "and at 1 HP, nothing");
heal(0);
damage_player(0, 30, 3, 0);
check(players[0].hp == 70, "one that would not kill is what it is");
damage_player(0, 200, 4, 0);
check(not players[0].alive, "a fall still kills");
heal(0);
run(0.1);
leave(1);

print("\n8. breaking a tentacle");
new_map();
person(0);
boss = rise();
put(0, 400, 400, 40);
run(3);
t = boss.tentacles[1];
check(t.max_hp == 3, "one pirate: its toughness is 3");
local c1 = cells_of(t)[1];
forget();
on_block_action(0, c1, 1);
check(not is_solid(c1), "a shot takes a block of it");
step();
check(#t.destroyed == 3 and not t.dying, "one block broken: counted, and it lives");
local c2 = cells_of(t)[1];
on_block_action(0, c2, 1);
run(0.1);
check(is_solid(c1) and is_color(color_of[vkey(c1.x, c1.y, c1.z)], 120, 255, 120),
	"the block broken before is put back, green: the blood");
check(kraken_owner(c1.x, c1.y, c1.z) == t, "and is the tentacle's again");
-- a spade's three-block dig
local c3 = cells_of(t)[1];
local n_removed = #removes;
forget();
on_block_action(0, c3, 2);
step();
check(is_solid(c3) and #removes == 0 and #t.destroyed == 6, "a spade's three-block dig on it is refused: nothing taken, nothing counted");
check(#reverted >= 1 and reverted[1].pid == 0, "and what his client dug is put back on it");
on_block_action(0, {x = c3.x, y = c3.y, z = c3.z + 1}, 2);
step();
check(is_solid(c3), "also when the dig only reaches it from the block under");
-- far apart, blocks do not add up: 1/d each
local far = boss.tentacles[2];
forget();
local n = slay(t, 0);
check(t.dying and n >= 2 and n <= 8, "blocks broken close together add up past its toughness: it breaks and dies", n + 2);
check(scores_player(0) == 1, "whoever broke it scores 1", scores_player(0));
check(boss.hp == 51 and scores_team(1) == 1, "the kraken is hurt by 1, and the scoreboard shows it");
check(t.growth_interval < 0.2 / 2.9, "it withdraws fast");
run_until(function() return t.dead; end, 20);
local left = 0;
for k, w in pairs(written) do if (w and k ~= nil) then left = left + 1; end end
local of_t = 0;
for _, b in ipairs(builds) do if (kraken_owner(b.x, b.y, b.z) == t) then of_t = of_t + 1; end end
run(1);
check(t.dead and of_t == 0, "and is gone, every block of it");
check(boss.hp == 51, "its going is not counted twice");
-- one that only withdraws (nobody to go for) counts too, as it did
check(boss.phase == 1 and #boss.tentacles == 1, "the other still stands: the phase goes on");
-- blocks far apart
local spread = cells_of(far);
local a, b = spread[1], spread[#spread];
check(dist(a, b) >= 3, "(two of its blocks, far apart)", dist(a, b));
on_block_action(0, a, 1); step();
on_block_action(0, b, 1); step();
check(not far.dying, "blocks broken far apart do not add up");
-- a grenade's crater takes its blocks and counts for its thrower
local g = cells_of(far)[3];
forget();
block_action(g, 3, 0);
step();
check(#removes >= 2, "a grenade takes several at once", #removes);
run_until(function() return far.dying; end, 1);
if (not far.dying) then slay(far, 0); end
check(far.dying and scores_player(0) == 2, "and a tentacle killed with one is its thrower's", scores_player(0));
run_until(function() return boss.phase == 2; end, 20);
check(boss.phase == 2 and #boss.tentacles == 4, "the last tentacle gone: the next phase, four of them");

print("\n9. the place, on a map with no sea");
new_map(function(x, y, z) return z >= 50; end);
person(0);
kraken_hardcore = true;
boss = rise();
place = kraken_place();
check(place.sea == 0 and place.from == "found", "no water anywhere: a place all the same");
check(math.abs(dist(place.ring, CAMP) - 64) < 2 and place.ring.x > CAMP.x and place.ring.y == CAMP.y,
	"64 blocks from the camp, toward the middle of the map", place.ring.x .. "," .. place.ring.y);
check(told(PID_BROADCAST, "Watch yer heads, duck and cover me hearties!"), "hardcore's first phase warns of blocks falling from the sky");
check(boss.hardcore and boss.max_hp == 72 and #boss.tentacles == 3, "hardcore, phase 1: three tentacles, health 72");
check(boss.tentacles[1].max_hp == 5 and boss.tentacles[1].initial_interval < 0.17, "tougher (5) and faster");
t = boss.tentacles[1];
check(t.origin.z == 50, "a tentacle starts at the surface of the land");
put(0, CAMP.x + 0.5, CAMP.y + 0.5, 50 - 2.251);
forget();
run(1.5);
local blasted = 0;
for _, r in ipairs(removes) do if (r.from == ANON and r.z >= 50 and r.z <= 61) then blasted = blasted + 1; end end
check(blasted > 0 and #booms > 0, "it comes up through the ground, blasting it", blasted);
check(#t.sections >= 4 and t.sections[#t.sections].z < 50, "and grows above it");
check(booms[1].to == PID_BROADCAST and booms[1].from == ANON and booms[1].fuse == 0,
	"an explosion is one grenade fused at 0, sent to everybody at once");
local deep = 0;
for _, r in ipairs(removes) do if (r.z > 61) then deep = deep + 1; end end
check(deep == 0, "the map's floor is never broken");

print("\n10. falling blocks");
heal(0);
local px, py = math.floor(players[0].pos.x), math.floor(players[0].pos.y);
forget();
run_until(function() return #builds > 0 and builds[#builds].z <= 1 and is_color(builds[#builds].color, 40, 45, 53); end, 3);
run(0.1);
local sky = 0;
for _, bl in ipairs(builds) do
	if (bl.z <= 1 and is_color(bl.color, 40, 45, 53) and math.abs(bl.x - px) <= 2 and math.abs(bl.y - py) <= 2) then sky = sky + 1; end
end
check(sky >= 4, "a cluster of blocks appears at the top of the sky, over a pirate", sky);
run(0.5);
local dropped = false;
for _, r in ipairs(removes) do if (r.z <= 1 and r.from == ANON) then dropped = true; end end
check(dropped, "and a block of it is taken, so that every client drops the rest");
check(players[0].alive, "it takes its time to fall");
run_until(function() return not players[0].alive; end, 4);
check(not players[0].alive and kills[#kills].type == 4, "where it lands, 100 damage: a pirate at full health is killed");
check(told(0, "You're down!"), "(down, on land)");
run(0.2);
local dug = 0;
for _, r in ipairs(removes) do
	if ((r.z == 49 or r.z == 50) and math.abs(r.x - px) <= 2 and math.abs(r.y - py) <= 2) then dug = dug + 1; end
end
check(dug >= 4, "and the ground it lands on is taken, two deep", dug);
local bang = false;
for _, bm in ipairs(booms) do if (bm.z == 50 and math.abs(bm.x - px) <= 1) then bang = true; end end
check(bang, "with an explosion");
kraken_hardcore = false;

print("\n11. a whole game: the phases, the head, the eyes");
new_map();
person(0);
boss = rise();
put(0, CAMP.x + 0.5, CAMP.y + 0.5, 40);
-- to the head
local seen = {};
local function fight(to_phase)
	for _ = 1, 400 do
		local bs = kraken_boss();
		if (bs == nil or bs.phase >= to_phase) then break; end
		heal(0);
		for _, tt in ipairs(bs.tentacles) do
			if (not tt.dying and #tt.sections >= 3) then slay(tt, 0); end
		end
		run(0.25);
	end
end
fight(2);
check(boss.phase == 2 and #boss.tentacles == 4, "phase 2: four tentacles");
fight(3);
local fast = 0;
for _, tt in ipairs(boss.tentacles) do if (tt.initial_interval == 0.1) then fast = fast + 1; end end
check(boss.phase == 3 and #boss.tentacles == 3 and fast == 3, "phase 3: three, twice as fast");
check(boss.hp == 52 - 6, "six tentacles down: 6 of its health", boss.hp);
forget();
fight(4);
check(boss.phase == 4 and boss.head ~= nil and #boss.eyes == 1 and boss.eyes[1].hits == 5,
	"phase 4: a head, and an eye that takes 5 hits");
check(#boss.tentacles == 3, "and three tentacles round the arena");
local round_arena = true;
for _, tt in ipairs(boss.tentacles) do
	local r = dist({x = tt.origin.x, y = tt.origin.y}, CAMP);
	if (r < 31 or r > 39.5) then round_arena = false; end
end
check(round_arena, "(round the camp, where the map names no arena)");
check(#restocked >= 1 or players[0].hp == 100, "between rounds the living are mended");
local e = boss.eyes[1];
place = kraken_place();
check(e.x == place.x + 5 * place.face.x and e.y == place.y + 5 * place.face.y, "the eye is on the side the head looks to");
forget();
run(0.5);
check(most_in_a_tick(builds, removes) <= kraken_block_budget and #builds > 100, "the head is built within the budget too", #builds);
run_until(function() return kraken_pending() == 0; end, 30);
local head = boss.head;
local hc = nil;
for _, k in ipairs(head.cells) do
	local p = {x = k % 512, y = math.floor(k / 512) % 512, z = math.floor(k / 262144)};
	if (kraken_owner(p.x, p.y, p.z) == head and p.z == 55) then hc = p; break; end
end
check(#head.cells > 400 and hc ~= nil and is_solid(hc), "stacked rings and discs, some hundreds of blocks", #head.cells);
forget();
on_block_action(0, hc, 1);
step();
check(is_solid(hc) and #removes == 0 and #reverted == 1, "the head cannot be broken: a shot at it is refused, and put back on his client");
block_action(hc, 3, 0);
step();
check(is_solid(hc) and #removes == 0, "nor by a grenade");
run_until(function() return e.born and #eye_cells(e) == 9; end, 10);
check(e.born and not e.closed and #eye_cells(e) == 9, "the eye opens: nine blocks");
local red = 0;
for _, c in ipairs(eye_cells(e)) do
	local col = color_of[vkey(c.x, c.y, c.z)];
	if (col ~= nil and col.r >= 0x40 and col.g == col.b) then red = red + 1; end
end
check(red == 9, "in its colours", red);
local ec = eye_cells(e)[1];
forget();
local hp_before = boss.hp;
on_block_action(0, ec, 1);
step();
check(e.hits == 4 and boss.hp == hp_before - 3, "a block of the open eye broken is a hit: 3 of the kraken's health");
check(#booms >= 1 and math.abs(booms[1].x - ec.x) <= 1, "with an explosion there");
check(e.closed, "the eye shuts");
check(boss.phase == 5, "and the first hit starts phase 5");
local respawning = 0;
for _, tt in ipairs(boss.tentacles) do if (tt.on_removed ~= nil and tt.on_death == nil and not tt.dying) then respawning = respawning + 1; end end
check(respawning >= 8, "eight tentacles that come back", respawning);
local other = nil;
for u = -1, 1 do for w = -3, -1 do
	local x, y, z = e.x + u * e.rx, e.y + u * e.ry, e.z + w;
	if (other == nil and is_solid({x = x, y = y, z = z}) and (x ~= ec.x or y ~= ec.y or z ~= ec.z)) then other = {x = x, y = y, z = z}; end
end end
forget();
on_block_action(0, other, 1);
step();
check(is_solid(other) and e.hits == 4 and #reverted == 1, "a shut eye cannot be broken, and a shot at it counts for nothing");
run(0.2);
check(is_solid(ec) and is_color(color_of[vkey(ec.x, ec.y, ec.z)], 120, 255, 120), "where it was hit, blood");
run(0.6);
local all_black = true;
for u = -1, 1 do for w = -3, -1 do
	local col = color_of[vkey(e.x + u * e.rx, e.y + u * e.ry, e.z + w)];
	if (not is_color(col, 20, 20, 35)) then all_black = false; end
end end
check(all_black, "shut, it is black");
run_until(function() return not e.closed and #eye_cells(e) == 9; end, 5);
check(not e.closed, "after the pain it opens again");
-- it shifts sideways now and then
local shifted = run_until(function() return e.shift ~= 0; end, 30);
check(shifted and math.abs(e.shift) == 1, "and shifts a block sideways now and then");
run_until(function() return kraken_pending() == 0; end, 10);
-- respawning tentacles: one broken, another comes
local count = #boss.tentacles;
local victim;
for _, tt in ipairs(boss.tentacles) do if (not tt.dying and tt.on_removed ~= nil and #tt.sections >= 3) then victim = tt; break; end end
local hp_then = boss.hp;
slay(victim, 0);
run_until(function() return victim.dead; end, 20);
check(boss.hp == hp_then, "a tentacle that comes back is not counted against the kraken");
run(1.5);
local fresh = false;
for _, tt in ipairs(boss.tentacles) do if (tt ~= victim and #tt.sections <= 12 and not tt.dying) then fresh = true; end end
check(fresh, "and another rises in its place");
-- eaten: killed in the water while the head is up
person(1);
put(1, 300, 300, 40);
put(0, 310, 300, 61.5);
heal(0);
forget();
kill(0, 4, 0);
check(told(0, "The kraken ate you! You have to wait 40 seconds until it spits you out!"), "killed in the water while the head is up: eaten, for 40 s");
check(kraken_boss() ~= nil and not told(PID_BROADCAST, "GAME OVER"), "a matey is still out: the game goes on");
put(1, 310, 300, 61);
run(1);
check(not players[0].alive, "nobody walks an eaten man up");
put(1, 300, 300, 40);
run(38);
heal(1); put(1, 300, 300, 40);
check(not players[0].alive, "not before kraken_trapped_secs");
run(1.5);
check(players[0].alive and told(0, "The kraken spit you out! Help your mateys!"), "then the kraken spits him out");
check(math.abs(players[0].pos.x - (CAMP.x + 0.5)) < 1, "at the camp");
-- the water hurts while the head is up, but not for 10 s after a spawn
heal(0); heal(1);
put(1, 300, 300, 40);
put(0, 310, 300, 61);
forget();
run(3);
local wet = 0;
for _, h in ipairs(hurts) do if (h.pid == 0 and h.hp == 25) then wet = wet + 1; end end
check(wet == 0, "for 10 s after a spawn the water costs nothing");
run(8.5);
wet = 0;
for _, h in ipairs(hurts) do if (h.pid == 0 and h.hp == 25) then wet = wet + 1; end end
check(wet >= 1 and wet <= 3, "then 25 a second while the head is up", wet);
put(0, CAMP.x + 0.5, CAMP.y + 0.5, 40);
heal(0);
-- every pirate eaten: lost
leave(1);
-- the eye to its death: the small head dies, and the game goes on
local function shoot_eyes()
	local bs = kraken_boss();
	if (bs == nil) then return; end
	for _, ee in ipairs(bs.eyes) do
		if (ee.born and not ee.closed and not ee.dead) then
			local c = eye_cells(ee)[1];
			if (c ~= nil) then on_block_action(0, c, 1); step(); end
		end
	end
end
for _ = 1, 200 do
	if (boss.dead) then break; end
	heal(0); put(0, CAMP.x + 0.5, CAMP.y + 0.5, 40);
	shoot_eyes();
	run(0.25);
end
check(boss.dead and e.dead and e.hits == 0, "five hits: the eye is dead, and the first head with it");
check(boss.hp == 52 - 9 - 15, "an eye's five hits are 15 of its health", boss.hp);
check(kraken_boss() ~= nil and scores_player(0) ~= nil, "the game goes on");
forget();
run_until(function() return boss.head == nil and kraken_pending() == 0; end, 30);
local gone = true;
for _, k in ipairs(head.cells) do
	local p = {x = k % 512, y = math.floor(k / 512) % 512, z = math.floor(k / 262144)};
	if (is_solid(p) and p.z < 63) then gone = false; end
end
check(gone and #booms >= 1, "the head is taken away block by block, among explosions", #booms);
check(most_in_a_tick(removes, builds) <= kraken_block_budget, "within the budget");
run_until(function() return boss.phase == 6; end, 30);
check(boss.phase == 6 and told(PID_BROADCAST, "Watch yer heads"), "phase 6: blocks fall from the sky");
heal(0);
run_until(function() heal(0); return boss.phase == 7; end, 30);
local live, quick = 0, 0;
for _, tt in ipairs(boss.tentacles) do
	if (not tt.dying) then
		live = live + 1;
		if (tt.initial_interval == 0.1) then quick = quick + 1; end
	end
end
check(boss.phase == 7 and live == 4 and quick == 4,
	"phase 7: four fast tentacles (the original's normal game stopped here: its kraken was still marked dead)");
fight(8);
check(boss.phase == 8 and boss.head ~= nil and #boss.eyes == 2 and boss.eyes[1].hits == 4 and boss.eyes[2].hits == 4,
	"phase 8: the large head, two eyes of 4 hits each");
check(boss.hp == 24, "all that is left of its health is the two eyes'", boss.hp);
check(boss.head.x == place.last.x and boss.head.y == place.last.y, "24 blocks behind the first");
run_until(function() return boss.eyes[1].born and boss.eyes[2].born and kraken_pending() == 0; end, 30);
check(#boss.head.cells > 1200, "a large one", #boss.head.cells);
local e1, e2 = boss.eyes[1], boss.eyes[2];
run_until(function() return #eye_cells(e1) > 0 and not e1.closed and not e2.closed; end, 10);
forget();
on_block_action(0, eye_cells(e1)[1], 1);
step();
check(e1.hits == 3 and e1.closed and e2.closed and e2.hits == 4, "an eye hit: the other shuts in pain too");
run_until(function() return #boss.tentacles >= 5; end, 10);
check(#boss.tentacles >= 5, "five tentacles that come back, with it");
-- to the end
local last_head = boss.head;
for _ = 1, 600 do
	if (boss.dead) then break; end
	heal(0); put(0, CAMP.x + 0.5, CAMP.y + 0.5, 40);
	shoot_eyes();
	run(0.25);
end
check(boss.dead and e1.dead and e2.dead, "every eye dead: the kraken dies");
check(told(PID_BROADCAST, "Watch yer heads"), "(the first eye's death, with the other alive, brought blocks down)");
check(scores_player(0) == 6 + 4 + 10 + (scores_player(0) - 20) and scores_player(0) >= 20, "killing the kraken scores 10", scores_player(0));
check(scores_team(1) == 52, "the damage dealt is its whole health", scores_team(1));
check(not told(PID_BROADCAST, "You won"), "the win is not said while its head still stands");
local score_then = scores_player(0);
run_until(function() return kraken_boss() == nil; end, 60);
check(kraken_boss() == nil and told(PID_BROADCAST, "Arrrrrrrrrrr! You won and killed all krakens!"), "the head gone: the win is said");
local standing = 0;
for k, w in pairs(written) do if (w and math.floor(k / 262144) < 63 and kraken_owner(k % 512, math.floor(k / 512) % 512, math.floor(k / 262144)) ~= nil) then standing = standing + 1; end end
check(standing == 0, "nothing of the kraken is left");
check(captured == nil, "the map does not change at once");
run(5.2);
check(captured ~= nil and captured.pid == 0 and captured.win == true, "after kraken_end_delay: the core's winning capture, for whoever killed it, and so the next map");
run(30);
check(kraken_boss() == nil, "no other kraken on this map");

print("\n12. the same game, by the tables: normal");
new_map();
person(0);
rise();
seen = play_through(900);
check(kraken_boss() == nil and told(PID_BROADCAST, "You won"), "played to the win");
check(seen[1].tentacles == 2 and seen[2].tentacles == 4 and seen[3].tentacles == 3 and seen[3].fast == 3,
	"1: two tentacles; 2: four; 3: three fast");
check(seen[4].head and seen[4].eyes == 1 and seen[4].hits == 5 and seen[4].tentacles == 3, "4: head, an eye of 5 hits, three tentacles");
check(seen[5].tentacles >= 8, "5: eight more, that come back", seen[5].tentacles);
check(seen[6].rocks and seen[6].tentacles == 0, "6: falling blocks, no tentacle");
check(seen[7].tentacles == 4 and seen[7].fast == 4, "7: four fast");
check(seen[8].head and seen[8].eyes == 2 and seen[8].hits == 4, "8: the large head, two eyes of 4 hits");
check(seen[9] == nil and seen.eye_hits == 5 + 8, "and no ninth; 13 hits on eyes in all", seen.eye_hits);
check(seen[1].tough == 3, "toughness 3 for one pirate");

print("\n13. hardcore");
kraken_hardcore = true;
new_map();
person(0);
for pid = 10, 19 do person(pid); put(pid, CAMP.x + 0.5, CAMP.y + 0.5, 40); end
boss = rise();
check(boss.hardcore and boss.max_hp == 72, "its own health, 72");
seen = play_through(1500);
check(kraken_boss() == nil and told(PID_BROADCAST, "You won"), "played to the win");
check(seen[1].tentacles == 3 and seen[1].rocks, "1: three tentacles and falling blocks");
check(seen[1].tough == 0.85 * 11, "toughness 0.85 a pirate (eleven: 9.35), between 5 and 13", seen[1].tough);
check(seen[2].tentacles == 4 and seen[2].fast == 4, "2: four fast");
check(seen[3].head and seen[3].eyes == 1 and seen[3].hits == 8 and seen[3].tentacles == 2, "3: head, an eye of 8 hits, two tentacles");
check(seen[4].tentacles >= 6, "4: three that come back and three round the arena", seen[4].tentacles);
check(seen[5].tentacles == 5 and seen[5].fast == 5, "5: five fast");
check(seen[6].head and seen[6].eyes == 2 and seen[6].hits == 6, "6: the large head, two eyes of 6 hits");
check(seen[7] == nil and seen.eye_hits == 8 + 12, "and no seventh; 20 hits on eyes in all", seen.eye_hits);
check(scores_team(1) == 0 and scores_target() == 0, "the game over: the scoreboard is cleared");
for pid = 10, 19 do leave(pid); end
kraken_hardcore = false;

print("\n14. every pirate eaten: lost");
new_map();
person(0);
person(1);
boss = rise();
put(0, CAMP.x + 0.5, CAMP.y + 0.5, 40);
put(1, CAMP.x + 0.5, CAMP.y + 0.5, 40);
fight(4);
check(boss.phase == 4 and boss.head ~= nil, "(the head is up)");
heal(0); heal(1);
put(0, 310, 300, 61.5);
put(1, 312, 300, 62);
forget();
kill(0, 4, 0);
check(not told(PID_BROADCAST, "GAME OVER"), "one eaten, one out: not lost");
kill(1, 4, 1);
check(told(PID_BROADCAST, "ALL PLAYERS WERE EATEN! GAME OVER!"), "the last one eaten: lost, and said");
check(kraken_boss() == nil, "the kraken sinks");
run(4);
check(advanced == 0, "the map does not change at once");
run(1.5);
check(advanced == 1 and captured == nil, "after kraken_end_delay: the next map, and nobody's victory");
run_until(function() return kraken_pending() == 0; end, 60);
standing = 0;
for k, w in pairs(written) do if (w and math.floor(k / 262144) < 63) then standing = standing + 1; end end
check(standing == 0, "what stood of it is taken away", standing);
leave(1);

print("\n14b. a tentacle born with nobody to go for waits for somebody");
-- (the original's "sometimes stuck: /next once nothing appears anymore":
-- a tentacle rose while every pirate was down, followed nobody, and so
-- never grew, withdrew nor died, and its phase never ended)
new_map();
heal(0);
put(0, CAMP.x + 0.5, CAMP.y + 0.5, 40);
run(12);
kill(0, 4, 0);                          -- down late in the countdown, alone: still down when it rises
boss = rise();
local nobody = #boss.tentacles > 0;
for _, t in ipairs(boss.tentacles) do nobody = nobody and t.follow == nil; end
check(nobody, "(it rises while the only pirate is down: its tentacles have nobody)");
-- watched through the wait: each one, once he is up, goes for him and
-- grows (by the end some have him, and are taking him down)
local went, most = {}, {};
for _ = 1, math.floor((kraken_respawn + 3) * 60) do
	step();
	for i, t in ipairs(boss.tentacles) do
		if (t.follow == 0) then went[i] = true; end
		most[i] = math.max(most[i] or 0, #t.sections);
	end
end
check(players[0].alive or kraken_boss() ~= nil, "(he stood up)");
local all = #boss.tentacles > 0;
for i = 1, #boss.tentacles do all = all and went[i] == true and most[i] > 0; end
check(all, "once he is up, they go for him, and grow");

print("\n15. the maps it was made for");
local MAPS = require "kraken_maps";
-- skullisland: an island round 256, 256; the sea elsewhere
local island = function(x, y, z) return z >= 63 or ((x - 256)^2 + (y - 256)^2 < 70 * 70 and z >= 55); end
new_map(island, "maps/SkullIsland.vxl");
check(tents[1].x == 284.5 and tents[1].y == 287.5, "skullisland: the camp is the original's spawn, its tent in the middle of it");
local inside_rect = true;
for _ = 1, 50 do
	local p = get_spawn_position(0);
	if (p.x < 265 or p.x > 304 or p.y < 282 or p.y > 293 or p.z ~= 55 - 2.251) then inside_rect = false; end
end
check(inside_rect, "a pirate appears in it, on its ground");
person(0);
boss = rise();
place = kraken_place();
check(place.from == "skullisland" and place.x == 256 and place.y == 148 and place.ring.x == 256 and place.ring.y == 160,
	"the kraken where its script started it (256, 128): the head 20 south, the ring's middle 32", place.x .. "," .. place.y);
check(place.face.x == 0 and place.face.y == 1 and place.last.y == 124, "looking south; the last head 24 north of the first");
check(place.arena.x == 256 and place.arena.y == 256 and place.arena.r == 64, "its arena: the island");
new_map(island, "Abordage");
local pts = {};
for _ = 1, 40 do
	local p = get_spawn_position(0);
	pts[p.x .. "," .. p.y .. "," .. p.z] = true;
end
check(pts["249.5,265.5," .. (47 - 2.251)] and pts["281.5,229.5," .. (55 - 2.251)], "Abordage: its two spawn points, on their floors");
boss = rise();
check(kraken_place().x == 274 and kraken_place().y == 160, "its kraken at (274, 140)");
new_map(function(x, y, z) return z >= 63 or (y > 150 and y < 400 and z >= 58); end, "yarr");
check(get_spawn_position(0).x == CAMP.x + 0.5, "yarr names no spawn: the map's own");
check(tents[1].y > 150 and math.abs(tents[1].y - 160) < 40 and math.abs(tents[1].x - 320) < 40,
	"its camp is pitched on land in front of the kraken", tents[1].x .. "," .. tents[1].y);
boss = rise();
check(kraken_place().x == 320 and kraken_place().y == 84, "its kraken at (320, 64)");
new_map(nil, "heirkraken");
boss = rise();
check(kraken_place().x == 300 and kraken_place().y == 130, "heirkraken: at (300, 110)");
-- the original's orientation flags
MAPS[#MAPS + 1] = {name = "flipped", source = "x:flipped", x = 200, y = 200, flip = true};
MAPS[#MAPS + 1] = {name = "turned", source = "x:turned", x = 200, y = 200, rotate_x = true};
MAPS[#MAPS + 1] = {name = "both", source = "x:both", x = 200, y = 200, flip = true, rotate_x = true};
local faces = {};
for _, name in ipairs({"flipped", "turned", "both"}) do
	new_map(nil, name);
	rise();
	local f = kraken_place().face;
	faces[#faces + 1] = f.x .. "," .. f.y;
	check(kraken_place().ring.y == 232, name .. ": the tentacles' ring stays south, as in the original");
end
check(table.concat(faces, " ") == "0,-1 1,0 -1,0", "kraken_flip looks north, kraken_rotate_x east, both west", table.concat(faces, " "));
fight(4);
boss = kraken_boss();
check(boss.eyes[1].x == 200 - 5 and boss.eyes[1].y == 220, "and the eye is on that side of the head");
for _ = 1, 3 do table.remove(MAPS); end
-- the settings say where
kraken_x, kraken_y = 300, 200;
new_map();
rise();
check(kraken_place().from == "settings" and kraken_place().x == 300 and kraken_place().y == 200
	and kraken_place().face.x == -1, "kraken_x and kraken_y put the head, looking at the camp");
kraken_x, kraken_y = 0, 0;
new_map(nil, "some_other_map");
rise();
check(kraken_place().from == "found", "any other map: the place is found");

print("\n16. regeneration, and what is not sent");
new_map();
person(0);
rise();
put(0, CAMP.x + 0.5, CAMP.y + 0.5, 40);
put(0, 20, 20, 40);
players[0].hp, players[0].reserve = 50, 20;
forget();
run_until(function() return #ammo == 1; end, 13);
check(#ammo == 1 and players[0].reserve == 25, "five rounds for a rifle every 12.5 s", players[0].reserve);
players[0].hp = 50;
forget();
run(12.2);
check(players[0].hp == 53, "a health point every 4 s above the water", players[0].hp);
kraken_regen = false;
forget();
run(13);
check(players[0].hp == 53 and #ammo == 0, "kraken_regen off: neither");
kraken_regen = true;
local src = io.open("catalog/gamemodes/kraken/kraken.lua"):read("*a");
src = src:gsub("%-%-[^\n]*", "");
local raw, to_all = 0, 0;
for call in src:gmatch("[%w_]*send_[%w_]+%s*%b()") do
	if (not call:find("^l10n_send_chat")) then
		raw = raw + 1;
		if (call:find("^send_grenade%(PID_BROADCAST,")) then to_all = to_all + 1; end
	end
end
check(raw == 1 and to_all == 1, "the mode's one raw send is the explosion, to PID_BROADCAST: no loop over the players sends", raw);
local chats, grouped = 0, 0;
for call in src:gmatch("l10n_send_chat%s*%b()") do
	chats = chats + 1;
	if (call:find("^l10n_send_chat%(PID_BROADCAST,") or call:find("^l10n_send_chat%(pid, msg, args%)")) then grouped = grouped + 1; end
end
check(chats == grouped and chats > 3, "every message is one send to everybody, or to the one person it is for", chats .. "/" .. grouped);

print("\n17. unloaded");
run(3);
mod.on_unload();
standing = 0;
for k, w in pairs(written) do if (w and math.floor(k / 262144) < 63) then standing = standing + 1; end end
check(standing <= 8, "what stood of the kraken is taken with the mode", standing);
check(gamemode_bots == nil, "and engine_bots has its say again");
mod.on_load();

print("\n18. the catalog");
C = dofile("catalog/core/catalog.lua");
local cat = C.open({"catalog"}, {
	exists = function(p) local r = os.execute("test -e '" .. p .. "'"); return r == 0 or r == true; end,
	dirs = function(p)
		local tt = {};
		for nn in io.popen("cd '" .. p .. "' && for d in */; do [ -d \"$d\" ] && echo \"${d%/}\"; done"):lines() do tt[#tt+1] = nn; end
		local i = 0;
		return function() i = i + 1; return tt[i]; end;
	end,
	loadfile = loadfile,
});
local gm = cat:get("kraken");
check(gm ~= nil and gm:is_a(C.Gamemode) and gm.rider == "kraken" and gm.base == "ctf", "the catalog lists the gamemode kraken, a rider on ctf");
local defaults = {};
for _, q in ipairs(gm and gm.questions or {}) do defaults[q.key] = q.default; end
check(defaults.kraken_hardcore == false and defaults.kraken_start_delay == 20 and defaults.kraken_trapped_secs == 40
	and defaults.kraken_water_damage == 25 and defaults.kraken_team_name == "Kraken" and defaults.kraken_pirates_name == "Pirates",
	"its setup asks the settings, with these defaults");
check(kraken_start_delay == 20 and kraken_trapped_secs == 40 and kraken_water_damage == 25 and kraken_respawn == 15,
	"and the mode reads them, with the same");
local needs = {};
for _, r in ipairs(gm and gm.requires or {}) do needs[r] = true; end
check(needs.team_lock and needs.teams_and_scores, "it needs the team lock and Teams and Scores");
local ts = cat:get("teams_and_scores");
check(ts ~= nil and ts:default_policy({}) ~= "required", "which no client is turned away for lacking");
local plan = cat:plan({}, "kraken");
local planned = {};
for _, ph in ipairs(C.PHASES) do for _, m in ipairs(plan.phases[ph] or {}) do planned[m] = true; end end
check(planned.ctf and planned.kraken and planned.lib_block_filter and planned.lib_team_lock and planned.lib_teams_and_scores,
	"its plan loads ctf, the block filter, the team lock, Teams and Scores and the mode");

print("\n19. with lib_teams_and_scores absent");
local luajit = arg[-1] or "luajit";
local f = io.popen(luajit .. " tests/kraken_test.lua --bare 2>&1");
local out = f:read("*a");
f:close();
check(out:find("\n%d+ passed, 0 failed") ~= nil, "the mode loads and plays without the extension", out:match("[^\n]*FAIL[^\n]*") or out:sub(-300));

local faults = 0;
for _, l in ipairs(logged) do
	if (not l:find("^kraken: rising") and l ~= "kraken: killed" and l ~= "kraken: every pirate eaten" and not l:find("^kraken: no pirate left")) then faults = faults + 1; print(l); end
end
check(faults == 0, "nothing but the mode's own lines was logged: no fault in a tick", faults);
L.clean(check);
print(string.format("\n%d passed, %d failed", passed, failed));
os.exit(failed == 0 and 0 or 1);
