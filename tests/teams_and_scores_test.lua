-- teams_and_scores_test.lua -- the Teams and Scores extension, stubbed
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/teams_and_scores_test.lua      (from the repository root)
--
-- lib_teams_and_scores against a stubbed server: the bytes of both
-- sub-packets, what is and is not sent by default, the order round
-- State Data, changes only after the full packet, a client that
-- negotiates late, teams fixed for a map. Then with the real
-- lib_ext_policy and lib_player_limit beside it: the floor (required
-- only on a map of more than two teams) and what an outdated client is
-- sent, which is nothing that names another player. And the score
-- Player Properties carries, which is the same one.

package.path = "catalog/extensions/teams_and_scores/?.lua;"
	.. "catalog/extensions/player_limit/?.lua;"
	.. "catalog/extensions/player_properties/?.lua;"
	.. "catalog/libs/ext_policy/?.lua;" .. package.path;

local failures, checks = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then print("  PASS " .. what) else
		failures = failures + 1;
		print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or ""));
	end
end
local function eq(got, want, what)
	check(got == want, what, string.format("got %s, want %s", tostring(got), tostring(want)));
end
local function hex(s)
	if (s == nil) then return "nil"; end
	return (s:gsub(".", function(c) return string.format("%02x ", c:byte()); end));
end
local function eqb(got, want, what)
	check(got == want, what, "got " .. hex(got) .. ", want " .. hex(want));
end
local function ch(...) return string.char(...); end

--============================ THE STUBS =============================--

MAX_PLAYERS, PID_BROADCAST, SPECTATOR = 255, 0x20000000, 256;   -- as LSd
QUIRK_UTF8 = 7;
function init_mod()
	local function t() return {before = {}, after = {}, next = {}}; end
	local m = t();
	m.impl, m.late, m.early, m.xearly = t(), t(), t(), t();
	return m;
end
function getcfg(k, d) if (_G[k] == nil) then _G[k] = d; end end
function pid_connected_table(d) return {}; end
function log() end

-- pid -> {team =, score =, joined =, bot =, utf8 =, hp =}
local P = {};
local NOW = 1000;
local TEAM_SCORE = {0, 0};
local MAX_SCORE = 0;
local NAMES = {"Blue", "Green"};
local COLORS = {{r = 0, g = 0, b = 255}, {r = 0, g = 255, b = 0}};
function get_time() return NOW; end
-- as main.c's pid_matches (state.h PID_SET_FLAG): everybody, everybody
-- but one, or the one
function piditer(set)
	local list = {};
	local flags, data = math.floor(set / 0x20000000), set % 0x20000000;
	for i = 0, MAX_PLAYERS - 1 do
		if (P[i] ~= nil and ((flags == 1) or (flags == 2 and i ~= data)
		    or (flags == 0 and i == set))) then
			list[#list+1] = i;
		end
	end
	local n = 0;
	return function() n = n + 1; return list[n]; end
end
-- lib_bot's people_in: piditer without the bots
function people_in(set)
	local it = piditer(set);
	return function()
		local i = it();
		while (i ~= nil and P[i].bot) do i = it(); end
		return i;
	end
end
function bot_is_bot(pid) return P[pid] ~= nil and P[pid].bot == true; end
function bot_is_nonhuman(pid) return bot_is_bot(pid); end
function get_ipaddr(pid) return bot_is_bot(pid) and 0 or 1; end
function is_connected(pid) return P[pid] ~= nil; end
function is_joined(pid) return P[pid] ~= nil and P[pid].joined ~= false; end
function get_team(pid) return P[pid].team or 1; end
function get_score(pid) return P[pid].score or 0; end
function get_hp(pid) return P[pid].hp or 100; end
function get_mag_ammo(pid) return 10; end
function get_reserve_ammo(pid) return 50; end
function get_team_score(team) return TEAM_SCORE[team]; end
function get_max_score() return MAX_SCORE; end
function get_team_name(team) return NAMES[team]; end
function get_team_color(team) return COLORS[team]; end
function has_quirk(pid, quirk) return quirk == QUIRK_UTF8 and P[pid] ~= nil and P[pid].utf8 == true; end

-- lib_ext, as much of it as its users reach
local SPEAKS, REPLIED, OFF = {}, {}, {};   -- pid -> {ext id -> true}
ext_registry = {};
function ext_register(name, id, version, ready, title, floor)
	ext_registry[id] = {name = name, version = version, ready = ready,
		title = title or name, floor = floor};
end
function ext_unregister(id) ext_registry[id] = nil; end
function ext_each(fn) for id, reg in pairs(ext_registry) do fn(id, reg); end end
function ext_supported(pid, id)
	return (not OFF[id]) and SPEAKS[pid] ~= nil and SPEAKS[pid][id] and 1 or nil;
end
function ext_replied(pid) return REPLIED[pid] == true; end
function ext_is_disabled(id) return OFF[id] == true; end
function ext_disable(id) if (OFF[id]) then return false; end OFF[id] = true; return true; end
function ext_enable(id) if (not OFF[id]) then return false; end OFF[id] = nil; return true; end

local sent = {};     -- {to, data, reliable}
function send_packet(to, data) sent[#sent+1] = {to = to, data = data}; end
local function to(pid, id)
	local out = {};
	for _, e in ipairs(sent) do
		if (e.to == pid and (id == nil or string.byte(e.data, 1) == id)) then
			out[#out+1] = e.data;
		end
	end
	return out;
end

local T, S, A = 0x37, 0x77, {[0x37] = true};

--=============================== BYTES ==============================--

print("\n1. the bytes");

local ts = require "lib_teams_and_scores";
ts.on_load();
ts.next.on_any_packet = function() return 1; end
local reg = ext_registry[T];
eq(reg ~= nil and reg.version, 1, "registered as extension 0x37, version 1");
eq(reg and reg.title, "Teams and Scores", "under the name the specification gives it");

local red, blue, grey = {r = 255, g = 0, b = 0}, {r = 0, g = 0, b = 255}, {r = 9, g = 8, b = 7};
eqb(ts.codec.teams(2, 1, {{color = blue, name = "Blue"}, {color = {r = 0, g = 255, b = 0}, name = "Green"},
		{color = red, name = "Red"}}),
	ch(S, 0, 2, 1) .. ch(255, 0, 0) .. "Blue\0" .. ch(0, 255, 0) .. "Green\0" .. ch(0, 0, 255) .. "Red\0",
	"Teams: [0x77][0][listed][unlisted], then B G R and a NUL-terminated name an entry");
eqb(ts.codec.teams(0, 0, {{color = grey, name = "Everyone"}}),
	ch(S, 0, 0, 0, 7, 8, 9) .. "Everyone\0",
	"SOLO: Teams 0, and still one listed entry, team 0");
eqb(ts.codec.teams(1, 1, {{color = blue, name = "Players"}, {color = red, name = "Bots"}}),
	ch(S, 0, 1, 1) .. ch(255, 0, 0) .. "Players\0" .. ch(0, 0, 255) .. "Bots\0",
	"a single team and an unlisted bots team: the listed one first");
eqb(ts.codec.teams(1, 0, {{color = blue, name = "Équipe"}}, true),
	ch(S, 0, 1, 0, 255, 0, 0) .. "\255Équipe\0",
	"a name that is not ASCII goes as UTF-8 behind 0xff to a client that reads it");
eqb(ts.codec.teams(1, 0, {{color = blue, name = "Équipe 火"}}, false),
	ch(S, 0, 1, 0, 255, 0, 0) .. "?quipe ?\0",
	"and with a ? for each such character to one that does not");
eqb(ts.codec.teams(1, 0, {{color = blue, name = ""}}),
	ch(S, 0, 1, 0, 255, 0, 0) .. "\0", "a name may be empty");
eqb(ts.codec.teams(1, 0, {{color = blue, name = "a\0b"}}),
	ch(S, 0, 1, 0, 255, 0, 0) .. "ab\0", "and never holds a NUL");
local long = string.rep("x", 300);
eq(#ts.codec.teams(1, 0, {{color = blue, name = long}}), 4 + 3 + 300 + 1, "nor is it cut: there is no length limit");

eqb(ts.codec.scores(10, {{0, 7}}, {{3, 2}, {40, -5}}),
	ch(S, 1, 10, 0, 0, 0, 1, 2) .. ch(0, 7, 0, 0, 0) .. ch(3, 2, 0, 0, 0) .. ch(40, 0xfb, 0xff, 0xff, 0xff),
	"Scores: [0x77][1][LE target][team entries][player entries], teams first; -5 is fb ff ff ff");
eqb(ts.codec.scores(0x01020304, {}, {}), ch(S, 1, 4, 3, 2, 1, 0, 0),
	"the target is little-endian, and a packet may carry no entry");
eq(#ts.codec.scores(0, {{0, 1}, {1, 2}}, {{5, 3}}), 8 + 5 * 3, "8 bytes and 5 an entry");
eqb(string.sub(ts.codec.scores(-4, {}, {{1, 3e9}, {2, -3e9}}), 3),
	ch(0, 0, 0, 0, 0, 2) .. ch(1, 0xff, 0xff, 0xff, 0x7f) .. ch(2, 0, 0, 0, 0x80),
	"out of range clamps: no target below 0, a score within 32 signed bits");

--============================== DEFAULTS ============================--

print("\n2. by default: the base two teams, and nothing to say");

P[0] = {team = 1}; P[1] = {team = 2}; P[2] = {team = 1};
SPEAKS[0] = A;
ts.late.before.finish_map_load();
local listed, unlisted, total = teams_of_map();
check(listed == 2 and unlisted == 0 and total == 2, "the map has two teams, both listed");
eq(reg.floor(), nil, "and no floor: nothing is asked of anyone");
ts.before.send_connected_players(0);
ts.after.send_state(0);
eq(#sent, 0, "no Teams packet, and no Scores packet while there is no target and no score");
reg.ready(0);
eq(#sent, 0, "nor when the client agrees");
ts.after.tick();
eq(#sent, 0, "nor on a tick");
eq(teams_supported(0), true, "teams_supported: it agreed");
eq(teams_supported(1), false, "and #1 did not");

--============================== SEQUENCE ============================--

print("\n3. a map load: Teams before the Existing Players, Scores after State Data");

teams_scoreboard(1);
ts.before.send_connected_players(0);
eq(#sent, 0, "teams are a map's: asked for now, nothing changes on the map in play");
listed = teams_of_map();
eq(listed, 2, "which still lists two");

MAX_SCORE = 10;
P[1].score, P[2].score = 3, 0;
TEAM_SCORE = {0, 4};
-- the core's send_state, as funcs_send.c: the Existing Players, then StateData
local function send_state(pid)
	ts.before.send_connected_players(pid);
	send_packet(pid, ch(9, 1));
	send_packet(pid, ch(15, pid));
	ts.after.send_state(pid);
end
sent = {};
ts.late.before.finish_map_load();
listed, unlisted, total = teams_of_map();
check(listed == 1 and unlisted == 1 and total == 2, "the next map lists one team; the second is unlisted");
eq(reg.floor(), nil, "two teams in all: still no floor");
send_state(0);
send_state(1);
local got = to(0);
eq(#got, 4, "the client that agreed is sent four packets");
eqb(got[1], ch(S, 0, 1, 1) .. ch(255, 0, 0) .. "Blue\0" .. ch(0, 255, 0) .. "Green\0",
	"first the Teams packet: one listed, one unlisted, State Data's colours and names");
eq(got[2]:byte(1), 9, "then the Existing Players");
eq(got[3]:byte(1), 15, "then State Data");
eqb(got[4], ch(S, 1, 10, 0, 0, 0, 1, 1) .. ch(1, 4, 0, 0, 0) .. ch(1, 3, 0, 0, 0),
	"then the full Scores packet: the target, and every team and player score not at 0");
eq(#to(1, S), 0, "a client that did not agree is sent neither");

print("\n4. during the game: only what changed");

sent = {};
ts.after.tick();
eq(#sent, 0, "nothing changed, nothing sent");
P[2].score = 1;
ts.after.tick();
eq(#sent, 1, "one score moved: one packet");
eqb(sent[1] and sent[1].data, ch(S, 1, 10, 0, 0, 0, 0, 1) .. ch(2, 1, 0, 0, 0),
	"carrying the target and that score, absolute");
eq(sent[1] and sent[1].to, 0, "to the client that agreed, and no other");

sent = {};
TEAM_SCORE[1] = 1;
P[1].score = 4;
ts.after.tick();
eqb(sent[1] and sent[1].data, ch(S, 1, 10, 0, 0, 0, 1, 1) .. ch(0, 1, 0, 0, 0) .. ch(1, 4, 0, 0, 0),
	"a team's and a player's in one packet, the team's first");

sent = {};
MAX_SCORE = 20;
ts.after.tick();
eqb(sent[1] and sent[1].data, ch(S, 1, 20, 0, 0, 0, 0, 0), "the target changed: a packet with no entry");

sent = {};
scores_set_player(2, -3);
scores_set_team(2, 50);
scores_set_target(0);
eq(scores_player(2), -3, "a script's own score for a player");
eq(scores_team(2), 50, "and for a team");
eq(scores_target(), 0, "and no target");
ts.after.tick();
eqb(sent[1] and sent[1].data,
	ch(S, 1, 0, 0, 0, 0, 1, 1) .. ch(1, 50, 0, 0, 0) .. ch(2, 0xfd, 0xff, 0xff, 0xff),
	"sent as the server's own are, the negative one signed");
scores_set_player(2, nil);
scores_set_team(2, nil);
scores_set_target(nil);
eq(scores_player(2), 1, "nil gives the player's back to the server");
check(scores_team(2) == 4 and scores_target() == 20, "the team's and the target too");
ts.after.tick();

sent = {};
P[1] = nil;                      -- he left: Player Left cleared his score on the client
ts.after.tick();
eq(#sent, 0, "a player who leaves: nothing sent");
P[1] = {team = 2, joined = false, score = 4};   -- the next one on that id, not joined yet
ts.after.tick();
eq(#sent, 0, "and the next holder of his id starts at 0, with nothing to send");
P[1].joined, P[1].score = true, 0;

print("\n5. a client that agrees after State Data is sent both at once");

sent = {};
P[3] = {team = 1, score = 6, utf8 = true};
send_state(3);
eq(#to(3, S), 0, "not agreed by State Data: neither packet");
sent = {};
SPEAKS[3] = A;
reg.ready(3);
got = to(3);
eq(#got, 2, "agreed: two packets");
eqb(got[1], ch(S, 0, 1, 1) .. ch(255, 0, 0) .. "Blue\0" .. ch(0, 255, 0) .. "Green\0", "the Teams packet");
eqb(got[2], ch(S, 1, 20, 0, 0, 0, 2, 2) .. ch(0, 1, 0, 0, 0) .. ch(1, 4, 0, 0, 0)
		.. ch(2, 1, 0, 0, 0) .. ch(3, 6, 0, 0, 0),
	"then the full Scores packet");
eqb(to(0)[1], ch(S, 1, 20, 0, 0, 0, 0, 1) .. ch(3, 6, 0, 0, 0),
	"and the others are brought up to date first: all hold the same");
sent = {};
ts.after.tick();
eq(#sent, 0, "after which there is nothing more to tell anybody");
P[3].score = 7;
ts.after.tick();
check(#to(0) == 1 and #to(3) == 1 and to(0)[1] == to(3)[1], "and a change goes to both, the same packet");

print("\n6. the teams a script defines");

teams_solo();
ts.late.before.finish_map_load();
listed, unlisted, total = teams_of_map();
check(listed == 0 and unlisted == 1 and total == 2, "SOLO: no team listed; the second team is an unlisted one");
eq(reg.floor(), nil, "SOLO is not more than two teams: no floor");
sent = {};
ts.before.send_connected_players(0);
eqb(sent[1] and sent[1].data, ch(S, 0, 0, 1) .. ch(255, 0, 0) .. "Blue\0" .. ch(0, 255, 0) .. "Green\0",
	"SOLO on the wire: Teams 0, one listed entry (team 0), then the unlisted");

teams_reset();
teams_define(1, nil, "The Survivors of the North");
teams_define(2, grey, nil);
NAMES[2] = "Zömbie";
ts.late.before.finish_map_load();
sent = {};
ts.before.send_connected_players(0);
ts.before.send_connected_players(3);
eqb(to(0)[1], ch(S, 0, 2, 0) .. ch(255, 0, 0) .. "The Survivors of the North\0" .. ch(7, 8, 9) .. "Z?mbie\0",
	"a base team's name past State Data's nine bytes, and a colour of its own");
eqb(to(3)[1], ch(S, 0, 2, 0) .. ch(255, 0, 0) .. "The Survivors of the North\0" .. ch(7, 8, 9) .. "\255Zömbie\0",
	"the server's own UTF-8 name, behind 0xff for the client that reads it");
NAMES[2] = "Green";

teams_reset();
check(not pcall(teams_define, 4, red, "Four"), "teams are defined in order: 4 before 3 is refused");
check(not pcall(teams_define, 0, red, "Zero"), "team 0 is the wire's: here they count from 1");
check(not pcall(teams_define, 3, "red", "Red"), "a colour is {r=, g=, b=}");
check(not pcall(teams_scoreboard, 255), "at most 254 teams");
teams_define(3, red, "Red");
teams_scoreboard(2);
ts.late.before.finish_map_load();
listed, unlisted, total = teams_of_map();
check(listed == 2 and unlisted == 1 and total == 3, "a third team, off the scoreboard: three teams");
sent = {};
ts.before.send_connected_players(0);
eqb(sent[1] and sent[1].data,
	ch(S, 0, 2, 1) .. ch(255, 0, 0) .. "Blue\0" .. ch(0, 255, 0) .. "Green\0" .. ch(0, 0, 255) .. "Red\0",
	"the Teams packet has its entry, after the listed ones");
scores_set_team(3, 9);
ts.after.send_state(0);
sent = {};
ts.after.tick();
eq(#sent, 0, "its score went with the full packet");
scores_set_team(3, 11);
ts.after.tick();
eqb(sent[1] and string.sub(sent[1].data, 7), ch(1, 0) .. ch(2, 11, 0, 0, 0), "and a change of it as team 2 on the wire");
teams_scoreboard(7);
ts.late.before.finish_map_load();
listed, unlisted, total = teams_of_map();
check(listed == 3 and unlisted == 0, "the scoreboard cannot list more teams than there are");
eq(scores_team(3), 0, "and a map load drops a script's scores, as Map Start does on the client");

--=============================== FLOOR ==============================--

print("\n7. the floor: required only on a map of more than two teams");

eq(reg.floor(), "required", "three teams: required, whatever the policy");
function l10n_msg(t, i)
	return (string.gsub(t.en, "%%%((%w+)%)", function(k) return tostring((i or {})[k]); end));
end
local said, switched = {}, {};
function server_msg(pid, text) said[#said+1] = {pid, text}; end
function on_switch(pid, team, gun) switched[#switched+1] = {pid, team, gun}; end
ext_policy = {[T] = "applied"};
local pol = require "lib_ext_policy";
local joined_team;
pol.next.on_join = function(pid, team) joined_team = team; end
pol.next.on_switch = function(pid, team) joined_team = team; end
pol.on_load();
eq(ext_policy_of(T), EXT_REQUIRED, "lib_ext_policy applies it over a policy of applied");
REPLIED[0], REPLIED[1] = true, true;
eq(ext_policy_ok(0), true, "a client with the extension may play");
eq(ext_policy_ok(1), false, "one without may not");
pol.on_join(1, 2, 0, "P1");
eq(joined_team, SPECTATOR, "it is kept on the spectators");
check(#said == 1 and said[1][1] == 1 and string.find(said[1][2], "outdated", 1, true) ~= nil
		and string.find(said[1][2], "Teams and Scores", 1, true) ~= nil,
	"and told in chat that its client is outdated, and what it lacks");
P[9] = {team = 2, bot = true};
pol.on_join(9, 2, 0, "Bot");
eq(joined_team, 2, "a bot is nobody's client: it joins");
P[9] = nil;
OFF[T] = true;
eq(reg.floor(), nil, "withheld (disabled): no floor, nobody is told of a third team");
OFF[T] = nil;

teams_reset();
teams_scoreboard(1);
ts.late.before.finish_map_load();
eq(reg.floor(), nil, "the next map has a single listed team and an unlisted one: no floor");
eq(ext_policy_of(T), EXT_APPLIED, "the policy is back to what the settings say");
eq(ext_policy_ok(1), true, "and the client without the extension may play");
pol.on_join(1, 2, 0, "P1");
eq(joined_team, 2, "on the team it asks for");

--============================== OUTDATED ============================--

print("\n8. an outdated client is sent nothing that names another player");

player_limit_max = 32;           -- every id fits every client: Player Limit asks nothing
local pl = require "lib_player_limit";
local wire = {};
pl.late.next.send_packet = function(pid, data) wire[#wire+1] = {to = pid, data = data, reliable = true}; return 1; end
pl.late.next.send_packet_unreliable = function(pid, data) wire[#wire+1] = {to = pid, data = data, reliable = false}; return 1; end
pl.on_load();
local function wired(pid)
	local out = {};
	for _, e in ipairs(wire) do if (e.to == pid) then out[#out+1] = e.data; end end
	return out;
end
-- every packet the server sends goes through the filter, the extension's too
function send_packet(pid, data) return pl.late.send_packet(pid, data); end
local world = ch(2) .. string.rep("w", 3 * 24);
local chat = ch(17, 0, 2) .. "Your client is outdated";

eq(ext_registry[192] ~= nil and ext_registry[192].floor(), nil, "32 seats: Player Limit asks nothing");
pl.late.send_packet(PID_BROADCAST, ch(9, 0, 1));
pl.late.send_packet_unreliable(1, world);
check(#wire == 2 and wire[1].to == PID_BROADCAST and wire[2].data == world,
	"two teams: every packet goes on whole, to everybody");

teams_reset();
teams_define(3, red, "Red");
ts.late.before.finish_map_load();
eq(reg.floor(), "required", "a map of three teams");
NOW = NOW + 1;
pl.after.tick();
wire = {};
pl.late.send_packet(PID_BROADCAST, ch(9, 0, 1) .. "x");          -- Existing Player #0
pl.late.send_packet(PID_BROADCAST, ch(12, 2, 0, 0) .. "x");       -- Create Player #2
pl.late.send_packet(PID_BROADCAST, ch(17, 0, 0) .. "hi");         -- #0's chat
pl.late.send_packet(PID_BROADCAST, ch(16, 2, 0, 0, 5));           -- a kill
pl.late.send_packet_unreliable(PID_BROADCAST, world);
eq(#wired(1), 0, "the client without the extension is sent no World Update and nothing about another player");
eq(#wired(0), 5, "the one with it is sent it all");
wire = {};
pl.late.send_packet(PID_BROADCAST, chat);
pl.late.send_packet(1, ch(15, 1) .. string.rep("s", 82));
pl.late.send_packet(PID_BROADCAST, ch(12, 1, 0, 255) .. "x");
got = wired(1);
eq(#got, 3, "it is sent the system chat, and what names only itself");
eqb(got[1], chat, "the notice, which is how it is told to update");
eq(got[2] and got[2]:byte(2), 1, "its State Data, as itself");
eqb(got[3], ch(12, 1, 0, 255) .. "x", "its own Create Player, on the spectators");

-- with an id of 32 or more it keeps it when it speaks Player Limit
player_limit_max = 64;
P[40] = {team = 1};
SPEAKS[40], REPLIED[40] = {[192] = true}, true;
wire = {};
pl.late.send_packet(PID_BROADCAST, ch(12, 40, 0, 255) .. "x");
eqb(wired(40)[1], ch(12, 40, 0, 255) .. "x", "a client that holds 255 players keeps its own id, whatever it is");
eq(#wired(1), 0, "and nobody else outdated is shown it");
P[40], SPEAKS[40], REPLIED[40] = nil, nil, nil;
player_limit_max = 32;

-- the extension's own packets: sent to nobody that did not agree, and
-- classified for a client outdated for another reason
wire = {};
ts.before.send_connected_players(1);
ts.after.send_state(1);
P[2].score = 30;
ts.after.send_state(0);
ts.after.tick();
eq(#wired(1), 0, "it is sent no Teams packet and no Scores packet");
check(#wired(0) >= 1, "which go to the client that agreed");
local F = pl.filter;
check(F.names_player(ts.codec.teams(2, 1, {})) == false, "to the filter a Teams packet names nobody");
local ids = F.ids_in(ts.codec.scores(5, {{0, 1}, {1, 2}}, {{7, 3}, {40, 4}}));
check(ids ~= nil and #ids == 2 and ids[1].id == 7 and ids[2].id == 40,
	"and a Scores packet names its player entries, not its team entries");
eq(F.outdated(ts.codec.scores(5, {{0, 1}}, {{7, 3}, {40, 4}}), 7), nil, "so one naming another player is not sent on");
eqb(F.outdated(ts.codec.scores(5, {{0, 1}}, {{7, 3}}), 7), ts.codec.scores(5, {{0, 1}}, {{7, 3}}),
	"and one naming only the client itself is");
eq(F.ids_in(ch(S, 1, 0, 0, 0, 0, 1, 1, 0)), nil, "a Scores packet of the wrong length is not classified");

teams_reset();
ts.late.before.finish_map_load();
wire = {};
pl.late.send_packet(PID_BROADCAST, ch(9, 0, 1) .. "x");
check(#wire == 1 and wire[1].to == PID_BROADCAST, "back on a map of two teams: whole, to everybody, again");
function send_packet(to_, data) sent[#sent+1] = {to = to_, data = data}; end

--========================= PLAYER PROPERTIES ========================--

print("\n9. Player Properties carries the same score");

local pp = require "lib_player_properties";
pp.on_load();
SPEAKS[0] = {[T] = true, [0] = true};      -- both extensions
SPEAKS[3] = {[0] = true};                  -- Player Properties only
ts.after.send_state(0);                    -- a new map since: the full packet again
P[2].score = 12;
sent = {};
pp.after.tick();
local function score_bytes(pid, about)
	for _, e in ipairs(sent) do
		if (e.to == pid and e.data:byte(1) == 0x40 and e.data:byte(3) == about) then
			return string.sub(e.data, 9, 12);
		end
	end
end
eqb(score_bytes(0, 2), ch(12, 0, 0, 0), "the server's own score, as ever");
scores_set_player(2, 99);
sent = {};
pp.after.tick();
eqb(score_bytes(0, 2), ch(99, 0, 0, 0), "a script's own score is the one both extensions send");
scores_set_player(2, -2);
sent = {};
pp.after.tick();
eqb(score_bytes(0, 2), ch(0xfe, 0xff, 0xff, 0xff), "below 0: its 32 bits, to a client that reads them signed");
eqb(score_bytes(3, 2), ch(0, 0, 0, 0), "and 0 to a client without Teams and Scores");
sent = {};
ts.after.tick();
eqb(to(0, S)[1] and string.sub(to(0, S)[1], -5), ch(2, 0xfe, 0xff, 0xff, 0xff),
	"the Scores packet says the same: the two do not fight");
scores_set_player(2, nil);

--============================== UNLOAD ==============================--

print("\n10. intake and unload");

eq(ts.on_any_packet(0, ch(S, 1, 0)), 0, "a packet 0x77 from a client is swallowed: there is no client form");
eq(ts.on_any_packet(0, ch(3, 0)), 1, "any other goes on");
ts.on_unload();
eq(ext_registry[T], nil, "unloading stops announcing it");
check(teams_scoreboard == nil and scores_set_team == nil and teams_of_map == nil,
	"and takes the API back out");

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
