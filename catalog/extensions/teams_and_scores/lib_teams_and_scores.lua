-- lib_teams_and_scores.lua -- The Teams and Scores protocol extension
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- Speaks aosprotocol's Teams and Scores extension (id 0x37, version 1):
-- how many teams a map is played with, their colours and names, which of
-- them the scoreboard lists, every player's and team's score as the
-- server holds it, and the score that wins.
--
-- TWO SUB-PACKETS, server to client only, on packet 0x77 (64 + 0x37):
--
--   Teams   [0x77][0][listed][unlisted][(B, G, R, name NUL) x entries]
--           the listed teams first, from team 0, then the unlisted ones.
--           `listed` 0 is SOLO, which still carries one listed entry,
--           team 0. Once a map.
--   Scores  [0x77][1][LE uint32 target][team entries][player entries]
--           [(id, LE int32 score) x both], team entries first. Scores
--           are signed and absolute; target 0 is no target.
--
-- TEAM NUMBERS. This API counts teams as LSd's Lua does: 1 and 2 are the
-- base two (get_team, set_team_name), 3 is the first one past them. On
-- the wire they are 0, 1, 2: the packet's team id is the number here
-- minus one. lib_bot's people_in once compared the two countings and a
-- team's chat reached nobody (WORK.md item 30); nothing here takes a wire
-- id.
--
-- TEAMS ARE FIXED FOR A MAP. The spec has the client take the Teams
-- packet "once per map ... teams do not change until the next Map
-- Start", so what a script asks for (teams_scoreboard, teams_define) is
-- only what it WANTS: it becomes the map's teams when the next map is
-- loaded (finish_map_load, in the late chain so that a script that
-- decides in its own finish_map_load hook is heard first), and the map
-- in play keeps what it started with. A gamemode loaded at startup asks
-- from its on_load, before the first map, and has it from the first
-- map; one loaded onto a running server has it from the next. That is
-- the extension's limit and is not worked around here.
--
-- WHAT LSd CAN DO WITH A TEAM PAST THE SECOND, which is: name it. The
-- core has two teams and room for no more -- state.h holds
-- teamname[2], teamscore[2] and teamcolor[2], and every call that takes
-- a team refuses anything but 1, 2 and SPECTATOR (lua.c check_teamid,
-- check_gteamid: on_join, on_switch, spawn_player's team). So
-- teams_define(3, ...) puts a third team in the Teams packet, with its
-- colour, its name and a score a script sets, and makes the map one of
-- more than two teams with all that follows (below) -- but no player and
-- no bot (lib_bot and lib_botlink join theirs through the same on_join)
-- can be put on it. It is there for the day the core seats one. What
-- works in full today is everything about the base two: listing one of
-- them only (the zombie mode's horde is an unlisted team), SOLO, their
-- colours and names past State Data's nine bytes, and the scores.
--
-- CLIENTS WITHOUT THE EXTENSION. A client that did not negotiate it
-- knows two teams. On a map of one or two it plays as ever, on the
-- base protocol's own scoreboard. On a map with more, "a server may
-- show it a map with more as two, sending it one of teams 0 and 1 for
-- every player" (the team only shown, below, is that). "Otherwise the
-- server keeps it on the spectators, sends it no World Update and
-- nothing about another player, does not let it join a team, and tells
-- it in chat to update" -- which is this project's one path for an
-- outdated client.
-- And "in SOLO such a client would see every player as a teammate, so a
-- server may hold it the same way": this one does, a free-for-all in
-- which everybody wears a team-mate's name tag being no game. So this
-- module only says when: it registers the extension with a `floor` of
-- "required" while the map in play has more than two teams or is SOLO.
-- lib_ext_policy holds such a client in spectator and tells it;
-- lib_player_limit's filter, which asks every extension's floor, sends
-- it nothing that names another player. Neither is written twice.
--
-- A TEAM ONLY THE CLIENTS WITH THE EXTENSION ARE SHOWN
-- (teams_define_shown, teams_show). The core's two teams are who is on
-- whose side; a team past them can still be a way to DRAW somebody. Such
-- a team has its entry in the Teams packet like any other, and nobody
-- is on it for the server: a player is PRESENTED on it -- teams_show --
-- to the clients that speak the extension, whose Existing Player and
-- Create Player for him carry its id, while the core, every script and
-- every other client have him on his real team. The range's shot
-- targets are grey that way. A client without the extension is thereby
-- shown the same map as two teams, one of teams 0 and 1 for every
-- player, which is what the spec lets a server do in place of holding
-- it: such a team asks nothing of it, does not count towards "more than
-- two teams", and the floor stays nil.
--
-- WHEN A CLIENT LEARNS OF IT. The base protocol tells a client a
-- player's team in two packets and no other, Existing Player and Create
-- Player, so the core's own -- a join, a map load, a spawn -- are
-- rewritten on their way to the clients with the extension (send_packet)
-- and that is all there is to it for a player presented before he first
-- spawns. Two cases are left: a player who is already standing when
-- teams_show is called, and a client that agrees to the extension after
-- it was told of the players on their real teams: one whose answer
-- came after lib_ext stopped waiting for it (ext_negotiation_wait).
-- Nothing is respawned for either. The client is
-- OWED the player, and is given him at his next TELEPORT: set_position,
-- the one way this server moves a player in place (bot_teleport, the
-- range's swap, /tp, an elevator), which tells the others nothing but
-- the next World Update -- and, to a client owed him, is a Create Player
-- at the place he is teleported to, carrying the team, with his tool
-- and his keys behind it. So he changes team as he is teleported, and
-- as nothing else: no death, no kill feed line, no respawn where he
-- stood, and on an unlisted team no join message. A spawn of the core's
-- own in the meantime settles it the same way. The range's shot targets
-- are exactly this: the swap that puts the stand-in in the target's
-- place is a teleport.
--
-- JOINING A TEAM. "Unlisted teams are the server's to fill: a client
-- does not offer them, and a server grants no request for one or for a
-- team without an entry, whoever asks. Where that player goes instead is
-- the server's choice." So a person who asks for a team the scoreboard
-- does not list -- the second team where one is listed, or in SOLO --
-- by the join, a team change, /switch, team_balance or a team held and
-- released, is put on team 1, the listed one, with the gun he asked
-- for: what lib_team_lock does for a bots' team, and for the same
-- reason the last word before the core (the impl chain, under every
-- script's hook, lib_team_lock's too, so a mode that tells him why
-- still does). He is told nothing here: a client with the extension
-- never offers the team, and a mode with a reason gives it. Whether his
-- client speaks the extension makes no difference. A bot keeps the team
-- it was made on -- an unlisted team is the server's to fill, and that
-- is how it fills it -- and a script that means to put a person on one
-- says so: teams_place. A team without an entry needs no rule: the
-- core takes no team past the second.
--
-- THE SCORES ARE THE SERVER'S, found by comparing and not by hooks. A
-- player's score moves in the C core (kill, capture_intel) with no
-- setter and no event, a team's too, and a gamemode keeps its own
-- (zombie's points, tdm's kills). So once a tick the scores are read --
-- get_score, get_team_score, get_max_score, or what a script has put in
-- their place with scores_set_player, scores_set_team and
-- scores_set_target -- and compared with what the clients were last
-- told; only a difference goes out, in one Scores packet for everybody.
-- That one comparison is also what covers a join, a respawn, a team
-- change and a script's own arithmetic, with nothing hooked for any.
--
-- ONE INVARIANT keeps it right: every client that has been given the
-- full packet holds exactly `shown`. A client is given it after State
-- Data (send_state) when it has negotiated by then, else the moment it
-- does (the ready callback: "the extension may be negotiated after
-- State Data has gone"), and in both cases the others are brought up to
-- date first, so the full packet and `shown` are the same picture. A
-- map load empties `shown` and nobody is counted as given anything: Map
-- Start has just cleared every client's scores and target.
--
-- A script's scores (scores_set_player, scores_set_team) are dropped at
-- a map load as Map Start drops them on the client; the target it set
-- stays, being a rule of the game and not a count.
--
-- A CLIENT THAT MAY HOLD SCORES THIS MODULE DOES NOT KNOW OF. The full
-- packet lists the scores not at 0, which is all of them for a client
-- that holds none: after Map Start, and on negotiating ("before any of
-- its packets, a client sets every score and the target to 0"). It is
-- not for one that agreed long ago and is met again in the middle of a
-- map -- this module reloaded, or the extension withheld (ext_policy
-- "disabled") and offered again: whatever went back to 0 meanwhile
-- would stay on its scoreboard. Such a client (`stale`) is sent every
-- team's and every connected player's score, the zeros too, and the
-- Teams packet again. And what the scripts asked for, with the teams of
-- the map in play, is kept in a global across a reload, as lib_ext
-- keeps its registry: the gamemode that asked did so once, at its own
-- load.
--
-- PLAYER PROPERTIES carries a score too, and the spec makes it the same
-- one: "a server may send it either way, and a client keeps whichever
-- arrived last". So lib_player_properties asks scores_player for it
-- when this module is loaded -- one answer, sent both ways -- and sends
-- a negative one as its 32 bits to the clients that speak this
-- extension, who read them signed.
--
-- A PACKET THAT WOULD CARRY ONLY DEFAULTS IS NOT SENT: no Teams packet
-- for the base two teams, both listed, with State Data's colours and
-- names; no full Scores packet when there is no target and every score
-- is 0.
--
-- API (globals):
--   teams_scoreboard(n)      how many teams the scoreboard lists, from
--                            the next map: 0 is SOLO (no teams, one
--                            list; everybody plays on team 1), 1 a
--                            single team, nil the default (the base
--                            two). The teams past n are unlisted: drawn
--                            and in the kill feed, off the scoreboard,
--                            with no join or leave message
--   teams_solo()             teams_scoreboard(0)
--   teams_define(team, color, name)
--                            a team's colour ({r=, g=, b=}) and name in
--                            the Teams packet, from the next map. For
--                            team 1 or 2 it replaces State Data's for
--                            the clients that speak the extension (nil
--                            keeps the server's); for 3 and up it
--                            defines the team, and they are defined in
--                            order. See above for what LSd can do with
--                            one
--   teams_define_shown(team, color, name)
--                            the same for a team past the base two that
--                            only the clients with the extension are
--                            shown (see above): no player is on it, a
--                            player is presented on it, and it makes
--                            nobody outdated
--   teams_show(pid, team)    present a player on `team` to the clients
--                            that speak the extension, whatever team he
--                            is really on; nil, on his own again. From
--                            his next spawn or teleport (see above); a
--                            client that agrees later is sent his
--                            Existing Player again. It
--                            holds while the map in play has that team
--                            and he is on one of the base two
--   teams_shown(pid)         -> the team he is presented on, or nil
--   teams_reset()            back to the default, from the next map
--   teams_of_map()           -> listed, unlisted, total: the teams of
--                            the map in play (listed 0 is SOLO)
--   teams_supported(pid)     -> true once the extension is agreed
--   teams_may_join(team)     -> may a person ask for this team on the
--                            map in play: a listed one, or SPECTATOR
--   teams_place(pid, team, gun)
--                            put a player on a team whatever the
--                            scoreboard lists, an unlisted one too: the
--                            server's own filling of it (on_switch, or
--                            on_join for one not joined yet)
--   scores_set_player(pid, score)   a script's own score for a player,
--   scores_set_team(team, score)    a team, and the score that wins (0:
--   scores_set_target(score)        none); nil gives it back to the
--                                   server's own
--   scores_player(pid)       -> the player's score as clients are told
--   scores_team(team)        -> the team's
--   scores_target()          -> the score that wins, 0 for none
local mod = init_mod();

local EXT_ID = 0x37;
local EXT_VERSION = 1;

-- 64 + the extension id.
local PKT = 64 + EXT_ID;
local SUB_TEAMS = 0;
local SUB_SCORES = 1;

-- The base protocol's teams, and the most entries a Teams packet holds:
-- teams 0 to 253 on the wire, 255 staying the spectators.
local BASE = 2;
local MAX_TEAMS = 254;

local INT_MIN, INT_MAX = -2147483648, 2147483647;
local UINT_MAX = 4294967295;

--============================== BYTES ===============================--

local function u8(v)
	v = tonumber(v) or 0;
	if (v ~= v or v <= 0) then
		return 0;
	end
	return math.min(255, math.floor(v));
end

-- A whole number within [lo, hi], clamped rather than wrapped: a score
-- of three thousand million is told as the most the field holds.
local function whole(v, lo, hi)
	v = tonumber(v) or 0;
	if (v ~= v) then
		v = 0;
	end
	v = (v < 0) and math.ceil(v) or math.floor(v);
	return math.max(lo, math.min(hi, v));
end

-- Four bytes, little-endian, out of arithmetic (no string.pack in
-- LuaJIT). A negative value goes as its two's complement.
local function le32(v)
	if (v < 0) then
		v = v + 4294967296;
	end

	local out = {};
	for i = 1, 4 do
		out[i] = string.char(v % 256);
		v = math.floor(v / 256);
	end
	return table.concat(out);
end

-- A name as a Chat Message is encoded: plain when it is ASCII, which is
-- the same bytes in Code Page 437; UTF-8 behind 0xff for a client that
-- reads it; and for one that does not, a "?" for each character it could
-- not be shown (LSd gives Lua no CP437 encoder). Never a NUL inside: it
-- would end the name early and put the rest in the next entry.
local function wire_name(name, utf8)
	name = string.gsub(tostring(name or ""), "%z", "");

	if (not string.find(name, "[\128-\255]")) then
		return name;
	end
	if (utf8) then
		return "\255" .. name;
	end

	name = string.gsub(name, "[\192-\255][\128-\191]*", "?");
	return (string.gsub(name, "[\128-\191]", "?"));
end

-- entries: {{color = {r=, g=, b=}, name = }, ...}, the listed teams
-- first. `listed` is the wire value: 0 is SOLO.
local function encode_teams(listed, unlisted, entries, utf8)
	local out = {string.char(PKT, SUB_TEAMS, u8(listed), u8(unlisted))};

	for _, e in ipairs(entries) do
		local c = e.color or {};
		out[#out+1] = string.char(u8(c.b), u8(c.g), u8(c.r))
			.. wire_name(e.name, utf8) .. "\0";
	end

	return table.concat(out);
end

-- teams and players: {{id, score}, ...}, ids as the wire has them.
local function encode_scores(target, teams, players)
	local out = {string.char(PKT, SUB_SCORES) .. le32(whole(target, 0, UINT_MAX))
		.. string.char(#teams, #players)};

	for _, list in ipairs({teams, players}) do
		for _, e in ipairs(list) do
			out[#out+1] = string.char(u8(e[1])) .. le32(whole(e[2], INT_MIN, INT_MAX));
		end
	end

	return table.concat(out);
end

-- For the test, and for whoever wants the bytes without the sending (a
-- sub-table: every function stored directly in mod becomes a hook
-- chain).
mod.codec = {teams = encode_teams, scores = encode_scores};

--============================== TEAMS ===============================--

-- What the scripts want, from the next map: `listed` as teams_scoreboard
-- took it (nil: the default) and team number -> {color =, name =}.
-- And the teams of the map in play: the same, as it stood when the map
-- was loaded, with `total` worked out. Nothing changes it until the
-- next.
--
-- Kept in a global, as lib_ext keeps its registry and for its reason: a
-- module local would be the default again each time THIS module was
-- reloaded, with the clients still holding the map's Teams packet and
-- the gamemode that asked never asking again.
teams_and_scores_kept = teams_and_scores_kept or {
	want = {listed = nil, teams = {}},
	map = {listed = nil, teams = {}, total = BASE},
	presented = {},
};
local kept = teams_and_scores_kept;
local want, map = kept.want, kept.map;
-- pid -> the team he is presented on to the clients with the extension
-- (teams_show). Dropped when he leaves, below: ids are recycled.
local presented = kept.presented;

local function negotiated(pid)
	return ext_supported ~= nil and ext_supported(pid, EXT_ID) ~= nil;
end

-- Withheld (ext_policy 0x37 = "disabled"): no client is told of a third
-- team, so there is none to hold a client out for.
local function withheld()
	return ext_is_disabled ~= nil and ext_is_disabled(EXT_ID);
end

-- What `want` comes to: how many teams there are, and how many of them
-- are listed, which cannot be more than there are.
local function latch()
	local total = BASE;
	while (want.teams[total + 1] ~= nil) do
		total = total + 1;
	end

	local listed = want.listed;
	if (listed ~= nil and listed > total) then
		log("lib_teams_and_scores: the scoreboard was asked to list %d teams"
			.. " and the map has %d: it lists %d.", listed, total, total);
		listed = total;
	end

	local teams = {};
	for n, t in pairs(want.teams) do
		teams[n] = {color = t.color, name = t.name, shown = t.shown, like = t.like};
	end
	map = {listed = listed, teams = teams, total = total};
	kept.map = map;
end

-- The base protocol's map: two teams, both listed, State Data's colours
-- and names. Nothing to say about it.
local function plain()
	return map.total == BASE and (map.listed or BASE) == BASE
		and map.teams[1] == nil and map.teams[2] == nil;
end

-- listed (the wire value), unlisted, total. SOLO lists nobody and still
-- has its one entry, team 1.
local function counts()
	local listed = map.listed or BASE;
	return listed, map.total - math.max(listed, 1), map.total;
end

-- More than two teams, or none (SOLO): what a client without the
-- extension cannot be shown, or would be shown wrong. A team only the
-- clients with the extension are shown is not one of them: the others
-- are shown the map as the two teams it is played with.
local function crowded()
	if (withheld()) then
		return false;
	end
	if (map.listed == 0) then
		return true;
	end
	for n = BASE + 1, map.total do
		if (not map.teams[n].shown) then
			return true;
		end
	end
	return false;
end

-- May a person ask for this team: a listed one (in SOLO, team 1, where
-- everybody plays), or the spectators. Withheld, there is no scoreboard
-- to be off, and every team is as the base protocol has it.
local function may_join(team)
	if (team == SPECTATOR or withheld()) then
		return true;
	end
	-- and one of the core's two: it seats nobody on another
	return team >= 1 and team <= math.min(BASE, math.max(map.listed or BASE, 1));
end

-- One team's entry. The base two take the server's own colour and name
-- (State Data's) wherever a script gave none; a team past them has only
-- what teams_define gave it.
local function entry(n)
	local t = map.teams[n] or {};
	local color, name = t.color, t.name;

	if (n <= BASE) then
		color = color or get_team_color(n);
		name = name or get_team_name(n);
	elseif (t.like ~= nil) then
		-- a base team's colour, as that team's own entry has it
		color = (map.teams[t.like] or {}).color or get_team_color(t.like);
	end
	return {color = color, name = name};
end

-- Does this client read UTF-8 behind 0xff (UTF-8 Chat, which the core
-- knows as a quirk of the client)?
local function reads_utf8(pid)
	if (has_quirk == nil or QUIRK_UTF8 == nil) then
		return false;
	end
	local ok, v = pcall(has_quirk, pid, QUIRK_UTF8);
	return ok and v and true or false;
end

local function send_teams(pid)
	if (plain() or not negotiated(pid)) then
		return false;
	end

	local listed, unlisted, total = counts();
	local entries = {};
	for n = 1, total do
		entries[n] = entry(n);
	end

	send_packet(pid, encode_teams(listed, unlisted, entries, reads_utf8(pid)));
	return true;
end

local function valid_pid(pid)
	return type(pid) == "number" and pid >= 0 and pid < MAX_PLAYERS
		and pid % 1 == 0;
end

local function valid_team(team)
	return type(team) == "number" and team >= 1 and team <= MAX_TEAMS
		and team % 1 == 0;
end

--============================ PRESENTING ============================--

-- Player ids and their team, where the base protocol has them: Existing
-- Player [9][pid][team]..., Create Player [12][pid][gun][team]... (as
-- 1-based positions in the string).
local PKT_EXISTING, PKT_CREATE, PKT_SET_TOOL = 9, 12, 7;
local TEAM_AT = {[PKT_EXISTING] = 3, [PKT_CREATE] = 4};
local TOOL_GUN = 2;   -- what a client gives a player it creates

-- viewer -> {pid -> true}: the players this client has on another team
-- than the one it is to be shown (see the header), until their next
-- teleport or spawn.
local owes = {};

-- The team `pid` is presented on right now, or nil for his own: a team
-- of the map in play, not withheld.
local function team_shown(pid)
	local n = presented[pid];
	if (n == nil or n > map.total or withheld()) then
		return nil;
	end
	return n;
end

-- This client has every presented player on his real team: it was told
-- of them before it agreed, or by a copy of this module that is gone.
local function owe_everyone(viewer)
	for pid in pairs(presented) do
		if (pid ~= viewer and is_joined(pid)) then
			owes[viewer] = owes[viewer] or {};
			owes[viewer][pid] = true;
		end
	end
end

-- Every client with the extension has this player on the team he was
-- presented on until now.
local function owe_to_everyone(pid)
	for v in (people_in or piditer)(PID_BROADCAST) do
		if (v ~= pid and negotiated(v)) then
			owes[v] = owes[v] or {};
			owes[v][pid] = true;
		end
	end
end

local function settled(viewer, pid)
	local o = owes[viewer];
	if (o ~= nil) then
		o[pid] = nil;
		if (next(o) == nil) then
			owes[viewer] = nil;
		end
	end
end

-- The core's Existing Player and Create Player, on their way out: to a
-- client with the extension, a presented player's carries the team he
-- is presented on. One recipient at a time where it is a set, and only
-- for these two packets about such a player: nothing else is looked at
-- beyond its first byte.
function mod.send_packet(to, data)
	local at = TEAM_AT[string.byte(data, 1)];
	if (at == nil or (next(presented) == nil and next(owes) == nil)) then
		return mod.next.send_packet(to, data);
	end

	local who, real = string.byte(data, 2), string.byte(data, at);
	local n = who ~= nil and team_shown(who) or nil;
	-- on one of the base two, and presented on another team than it
	if (n == nil or real == nil or real >= BASE or real == n - 1) then
		-- as it is, then: and whoever was owed him has him now
		if (who ~= nil and next(owes) ~= nil) then
			if (valid_pid(to)) then
				settled(to, who);
			else
				for i in (people_in or piditer)(to) do
					settled(i, who);
				end
			end
		end
		return mod.next.send_packet(to, data);
	end

	local alt = string.sub(data, 1, at - 1) .. string.char(n - 1)
		.. string.sub(data, at + 1);

	if (valid_pid(to)) then
		if (negotiated(to)) then
			settled(to, who);
			return mod.next.send_packet(to, alt);
		end
		return mod.next.send_packet(to, data);
	end

	for i in (people_in or piditer)(to) do
		if (negotiated(i)) then
			settled(i, who);
			mod.next.send_packet(i, alt);
		else
			mod.next.send_packet(i, data);
		end
	end
	return 0;
end

-- A TELEPORT, which is where a client owed a player is given him: the
-- Create Player the base protocol changes a team with, at the place he
-- is teleported to. A client creates a player holding his gun and
-- pressing nothing, so his tool and his keys follow, as
-- send_connected_players sends them behind an Existing Player.
-- One player, to the one client owed him: the Create Player the base
-- protocol changes a team with, where he stands.
local function give(viewer, pid, pos, team)
	settled(viewer, pid);
	send_spawn_player(viewer, pos, get_gun(pid), team, get_name(pid), pid);

	local tool = get_tool(pid);
	if (tool ~= TOOL_GUN) then
		send_packet(viewer, string.char(PKT_SET_TOOL, pid, tool));
	end
	local keys = get_inputs(pid);
	if (keys ~= 0) then
		send_move_input(viewer, keys, pid);
	end
end

function mod.after.set_position(pid, pos)
	if (next(owes) == nil or not is_alive(pid)) then
		return;
	end

	local real = get_team(pid);
	if (real == SPECTATOR) then
		return;
	end
	local team = team_shown(pid) or real;

	for viewer, o in pairs(owes) do
		if (o[pid] and negotiated(viewer)) then
			give(viewer, pid, pos, team);
		end
	end
end

-- A client that agreed after it was told of everybody (owe_everyone) is
-- sent again, right after its Teams packet, the Existing Player of every
-- presented player, with the team he is shown on -- the spec's rule: it
-- would otherwise have him on his real team, on its scoreboard and as
-- its team-mate. What the core sends behind an Existing Player follows
-- (send_connected_players, funcs_send.c): his keys, and his death.
local KILL_FALL = 4;
local function give_owed(viewer)
	local o = owes[viewer];
	if (o == nil) then
		return;
	end
	local now = {};
	for pid in pairs(o) do now[#now + 1] = pid; end
	for _, pid in ipairs(now) do
		local team = team_shown(pid);
		settled(viewer, pid);
		if (team ~= nil and is_joined(pid) and get_team(pid) ~= SPECTATOR) then
			send_existing_player(viewer, team - 1, get_gun(pid), get_tool(pid),
				get_score(pid), get_block_color(pid), get_name(pid), pid);
			local keys = get_inputs(pid);
			if (keys ~= 0) then
				send_move_input(viewer, keys, pid);
			end
			if (not is_alive(pid)) then
				send_kill(viewer, 0, KILL_FALL, 0, pid);
			end
		end
	end
end

-- Ids are recycled: who leaves is presented nowhere, owed to nobody,
-- and owed nothing.
function mod.after.on_disconnect(pid)
	presented[pid] = nil;
	owes[pid] = nil;
	for viewer in pairs(owes) do
		settled(viewer, pid);
	end
end

--============================== SCORES ==============================--

-- A script's own scores, in place of the server's: pid -> score, team
-- number -> score, and the target. nil is the server's own.
local own_player = pid_connected_table();
local own_team = {};
local own_target = nil;

-- What every client given the full packet holds: the target, wire team
-- id -> score, pid -> score. A missing score is 0.
local shown = {target = 0, teams = {}, players = {}};
-- pid -> has it been given the full packet on this map
local synced = pid_connected_table(false);
-- pid -> may it hold scores this module does not know of (see the
-- header): its full packet says the zeros too
local stale = pid_connected_table(false);

-- The core counts a score in a uint32_t (state.h:211) and resets it at
-- the join, so one who has not joined yet has none: after a map load it
-- would be the last map's.
local function player_score(pid)
	local v = own_player[pid];
	if (v == nil) then
		v = is_joined(pid) and get_score(pid) or 0;
	end
	return whole(v, INT_MIN, INT_MAX);
end

-- The core holds a score for the base two and for no other.
local function team_score(team)
	local v = own_team[team];
	if (v == nil) then
		v = (team <= BASE) and get_team_score(team) or 0;
	end
	return whole(v, INT_MIN, INT_MAX);
end

local function target_score()
	local v = own_target;
	if (v == nil) then
		v = get_max_score();
	end
	return whole(v, 0, UINT_MAX);
end

-- The scores as they are now, keyed as `shown` is.
local function snapshot()
	local s = {target = target_score(), teams = {}, players = {}};

	for n = 1, map.total do
		s.teams[n - 1] = team_score(n);
	end
	for pid in piditer(PID_BROADCAST) do
		s.players[pid] = player_score(pid);
	end
	return s;
end

-- The entries of `now` that differ from `was`, in id order ({} for `was`
-- gives every score not at 0).
local function changed(now, was)
	local out = {};
	for id, v in pairs(now) do
		if ((was[id] or 0) ~= v) then
			out[#out+1] = {id, v};
		end
	end
	table.sort(out, function(a, b) return a[1] < b[1]; end);
	return out;
end

-- Everyone given the full packet, among the people only (lib_bot's
-- people_in: a bot agrees to nothing).
local function viewers()
	local out = {};
	for i in (people_in or piditer)(PID_BROADCAST) do
		if (synced[i] and negotiated(i)) then
			out[#out+1] = i;
		end
	end
	return out;
end

-- Bring `shown`, and every client that holds it, up to date: one packet
-- with the target and the scores that moved, or none.
local function update(to)
	local now = snapshot();
	local teams = changed(now.teams, shown.teams);
	local players = changed(now.players, shown.players);
	local moved = #teams > 0 or #players > 0 or now.target ~= shown.target;

	-- a player who left is not in `now`, so his score leaves `shown` with
	-- him and nothing is sent: Player Left cleared it on the client
	shown = now;

	if (moved and #to > 0) then
		local pkt = encode_scores(now.target, teams, players);
		for _, v in ipairs(to) do
			send_packet(v, pkt);
		end
	end
end

-- Every entry of `now`, the zeros too, in id order.
local function every(now)
	local out = {};
	for id, v in pairs(now) do
		out[#out+1] = {id, v};
	end
	table.sort(out, function(a, b) return a[1] < b[1]; end);
	return out;
end

-- The full packet: the target and every score not at 0 -- or, for a
-- client that may hold scores of its own (stale), every score there is.
-- The others are brought up to date first, so that what this client is
-- given is what they all hold (see the header).
local function sync(pid)
	if (not negotiated(pid)) then
		return false;
	end

	update(viewers());
	synced[pid] = true;

	if (stale[pid]) then
		stale[pid] = false;
		send_packet(pid, encode_scores(shown.target, every(shown.teams),
			every(shown.players)));
		return true;
	end

	local teams = changed(shown.teams, {});
	local players = changed(shown.players, {});
	if (shown.target == 0 and #teams == 0 and #players == 0) then
		return false;
	end

	send_packet(pid, encode_scores(shown.target, teams, players));
	return true;
end

local was_withheld = false;

function mod.after.tick()
	-- Withheld: nobody agrees to anything, and nothing is known any more
	-- of what the clients hold. Each is met again, when it is offered
	-- again, as one that may hold anything.
	if (withheld()) then
		if (not was_withheld) then
			was_withheld = true;
			for i in piditer(PID_BROADCAST) do
				synced[i], stale[i] = false, true;
			end
		end
		return;
	end
	was_withheld = false;

	-- Everyone given the full packet, and whoever agreed and was not: no
	-- client is in that state for longer than a call (the sequence
	-- below), but one met again in the middle of a map -- offered again,
	-- or this module reloaded -- is. Both packets, now.
	local to, late = {}, nil;
	for i in (people_in or piditer)(PID_BROADCAST) do
		if (negotiated(i)) then
			if (synced[i]) then
				to[#to+1] = i;
			else
				late = late or {};
				late[#late+1] = i;
			end
		end
	end

	-- nobody to tell (bots, and no client that agreed): no snapshot of
	-- anybody either -- one who agrees later is given everything (sync)
	if (#to > 0) then
		update(to);
	end
	for _, i in ipairs(late or {}) do
		send_teams(i);
		owe_everyone(i);
		give_owed(i);
		sync(i);
	end
end

--============================= SEQUENCE =============================--

-- THE ORDER THE SPEC ASKS FOR: the Teams packet "before State Data and
-- any Existing Player", the full Scores packet after State Data. The core's
-- send_state is exactly that sequence -- send_connected_players (an
-- Existing Player for everybody, funcs_send.c:335), then the version
-- request on the first map, then StateData -- and both are in the hook
-- chain, so going first in one and last in the other is the order on
-- the wire: all of it reliable and ordered.
function mod.before.send_connected_players(pid)
	-- one client, as send_state calls it; the hook takes a set as well
	if (valid_pid(pid)) then
		send_teams(pid);
		return;
	end
	for i in (people_in or piditer)(pid) do
		send_teams(i);
	end
end

function mod.after.send_state(pid)
	sync(pid);
end

-- And the other order: a client whose answer came after lib_ext
-- stopped waiting for it (ext_negotiation_wait) agrees after both
-- hooks above found it had not yet. Both packets go now.
local function on_ready(pid)
	-- lib_ext held this client's players and State Data for its answer
	-- (NEGOTIATE FIRST) and has just sent them: the sequence above ran
	-- with the extension agreed, in the spec's order, and owes nothing
	if (synced[pid]) then
		return;
	end
	send_teams(pid);
	owe_everyone(pid);
	give_owed(pid);
	sync(pid);
end

-- A new map. What the scripts want becomes the map's teams, before the
-- core sends anything of it (the late chain: after every other script's
-- own finish_map_load hook has had its say, see the header). Map Start
-- clears every score and the target on the client and drops its Teams
-- packet, so nobody holds anything any more; the sequence above, which
-- the core runs for every client from inside finish_map_load, gives it
-- all back.
function mod.late.before.finish_map_load()
	latch();

	for pid = 0, MAX_PLAYERS - 1 do
		own_player[pid] = nil;
	end
	own_team = {};

	shown = {target = 0, teams = {}, players = {}};
	for i in piditer(PID_BROADCAST) do
		synced[i], stale[i] = false, false;
	end

	-- and every player is told of again, by the core, on his team
	owes = {};
end

--============================== JOINING =============================--

-- No person on a team the scoreboard does not list (see the header):
-- the request is granted for team 1 instead. In the impl chain, under
-- every script's hook and just over the core's own, so whatever a
-- script made of the request -- /switch, team_balance, a held team
-- released, lib_team_lock's own answer and its message -- this is what
-- the core is handed.
local placing = nil;   -- the pid teams_place is putting somewhere

local function is_bot(pid)
	if (bot_is_bot ~= nil) then
		return bot_is_bot(pid) and true or false;
	end
	local ok, addr = pcall(get_ipaddr, pid);
	return ok and addr == 0;
end

local function team_for(pid, team)
	if (may_join(team) or placing == pid or is_bot(pid)) then
		return team;
	end
	return 1;
end

function mod.impl.on_join(pid, team, gun, name)
	return mod.impl.next.on_join(pid, team_for(pid, team), gun, name);
end

function mod.impl.on_switch(pid, team, gun)
	local use = team_for(pid, team);
	-- already where the rule puts him, with the gun he has: nothing to do
	-- (chained, it would be a gun change's death for nothing)
	if (use ~= team and get_team(pid) == use and gun == get_gun(pid)) then
		return;
	end
	return mod.impl.next.on_switch(pid, use, gun);
end

--============================= INTAKE ===============================--
-- No client-to-server form. Anything arriving on packet 0x77 is
-- swallowed rather than logged by the core as "Unknown packet ID" each
-- time (funcs_packetrecv.c:484); returning 0 hands it to on_sane_packet,
-- whose switch has no case for it.
function mod.on_any_packet(pid, data)
	if (string.byte(data, 1) == PKT) then
		return 0;
	end

	return mod.next.on_any_packet(pid, data);
end

--=============================== API ================================--

function teams_supported(pid)
	return negotiated(pid);
end

function teams_may_join(team)
	return may_join(team);
end

function teams_place(pid, team, gun)
	if (not valid_pid(pid)) then
		error("teams_place: pid must be a player id", 2);
	end

	placing = pid;
	local ok, err;
	if (is_joined(pid)) then
		ok, err = pcall(on_switch, pid, team, gun or get_next_gun(pid));
	else
		ok, err = pcall(on_join, pid, team, gun or 0, get_name(pid));
	end
	placing = nil;

	if (not ok) then
		error(err, 2);
	end
end

function teams_scoreboard(n)
	if (n ~= nil and (type(n) ~= "number" or n < 0 or n > MAX_TEAMS
	    or n % 1 ~= 0)) then
		error("teams_scoreboard: 0 (SOLO) to 254 teams, or nil for the default", 2);
	end
	want.listed = n;
end

function teams_solo()
	want.listed = 0;
end

local define;

function teams_define(team, color, name)
	define(team, color, name, false);
end

function teams_define_shown(team, color, name)
	if (type(team) ~= "number" or team <= BASE) then
		error("teams_define_shown: a team past the base two (3 and up)", 2);
	end
	define(team, color, name, true);
end

function teams_show(pid, team)
	if (not valid_pid(pid)) then
		error("teams_show: pid must be a player id", 2);
	end
	if (team ~= nil and not valid_team(team)) then
		error("teams_show: team must be 1 to 254, or nil for his own", 2);
	end
	if (presented[pid] == team) then
		return;
	end

	presented[pid] = team;
	-- already told of to the clients: theirs at his next teleport or spawn
	if (is_joined(pid)) then
		owe_to_everyone(pid);
	end
end

function teams_shown(pid)
	return team_shown(pid);
end

define = function(team, color, name, only_shown)
	if (not valid_team(team)) then
		error("teams_define: team must be 1 to 254 (1 and 2 are the base two)", 3);
	end
	if (team > BASE + 1 and want.teams[team - 1] == nil) then
		error(string.format("teams_define: team %d before team %d -- teams"
			.. " are defined in order", team, team - 1), 3);
	end
	-- a team past the base two may take the colour of one of them: its
	-- number in place of a colour, read when the Teams packet is made
	local like = nil;
	if (team > BASE and (color == 1 or color == BASE)) then
		like, color = color, nil;
	end
	if (color ~= nil and (type(color) ~= "table" or tonumber(color.r) == nil
	    or tonumber(color.g) == nil or tonumber(color.b) == nil)) then
		error("teams_define: color must be {r=, g=, b=}, or 1 or 2 for that team's", 3);
	end
	if (name ~= nil and type(name) ~= "string") then
		error("teams_define: name must be a string", 3);
	end

	-- nothing said about a base team is no entry at all: State Data's
	if (team <= BASE and color == nil and name == nil) then
		want.teams[team] = nil;
		return;
	end

	want.teams[team] = {
		color = color and {r = u8(color.r), g = u8(color.g), b = u8(color.b)}
			or (team > BASE and {r = 0, g = 0, b = 0} or nil),
		name = name or (team > BASE and "" or nil),
		shown = only_shown or nil,
		like = like,
	};
end

function teams_reset()
	want = {listed = nil, teams = {}};
	kept.want = want;
end

function teams_of_map()
	return counts();
end

function scores_set_player(pid, score)
	if (not valid_pid(pid)) then
		error("scores_set_player: pid must be a player id", 2);
	end
	own_player[pid] = score and whole(score, INT_MIN, INT_MAX) or nil;
end

function scores_set_team(team, score)
	if (not valid_team(team)) then
		error("scores_set_team: team must be 1 to 254", 2);
	end
	own_team[team] = score and whole(score, INT_MIN, INT_MAX) or nil;
end

function scores_set_target(score)
	own_target = score and whole(score, 0, UINT_MAX) or nil;
end

function scores_player(pid)
	return player_score(pid);
end

function scores_team(team)
	return team_score(team);
end

function scores_target()
	return target_score();
end

--============================ LIFECYCLE =============================--

-- What makes the extension required while the map has more than two
-- teams or is SOLO, whatever ext_policy says: lib_ext_policy asks this
-- of every extension that has one, and so does lib_player_limit's
-- filter.
local function floor()
	return crowded() and "required" or nil;
end

function mod.on_load()
	if (ext_register == nil) then
		error("lib_teams_and_scores needs lib_ext loaded first "
			.."(its script pulls lib_ext in; check with: lsdctl status)", 0);
	end

	ext_register("lib_teams_and_scores", EXT_ID, EXT_VERSION, on_ready,
		"Teams and Scores", floor);

	-- Loaded onto a running server: whoever agreed already did so with a
	-- copy of this module that is gone, and holds what it was last sent.
	-- lib_ext hands each of them to on_ready on the next tick, as at
	-- negotiation -- but these have not just set every score to 0.
	for i in piditer(PID_BROADCAST) do
		if (negotiated(i)) then
			stale[i] = true;
		end
	end
end

-- Every global this module defines, removed on unload: consumers test
-- `teams_scoreboard ~= nil` to learn whether the extension is there, and
-- a leftover would answer yes for a module that is gone.
local EXPORTS = {
	"teams_supported", "teams_scoreboard", "teams_solo", "teams_define",
	"teams_reset", "teams_of_map", "teams_may_join", "teams_place",
	"teams_define_shown", "teams_show", "teams_shown",
	"scores_set_player", "scores_set_team", "scores_set_target",
	"scores_player", "scores_team", "scores_target",
};

function mod.on_unload()
	if (ext_unregister ~= nil) then
		ext_unregister(EXT_ID);
	end

	for _, name in ipairs(EXPORTS) do
		_G[name] = nil;
	end
end

return mod;
