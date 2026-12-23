-- callouts_test.lua -- lib_callouts: its pies, and pings only through Teamplay
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
package.path = "catalog/libs/callouts/?.lua;" .. package.path;

local passed, failed = 0, 0;
local function check(ok, what, detail)
	if (ok) then passed = passed + 1; print("  PASS " .. what);
	else failed = failed + 1; print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or "")); end
end

--============================= STUBS ================================--
function init_mod() return {after = {}, before = {}, next = {}}; end
function getcfg(k, d) if (_G[k] == nil) then _G[k] = d; end end
function pid_connected_table(d) return setmetatable({}, {__index = function() return d; end}); end
function log() end
MAX_PLAYERS = 32;
PID_BROADCAST = 0x20000000;
local teams = {[0] = 1, [1] = 1, [2] = 2};
function get_team(pid) return teams[pid]; end
local now = 100;
function get_time() return now; end

-- the real lib_l10n: send_chat and l10n_send_chat deliver finished text,
-- as players read it (and so does piditer: the players 0..2 are connected)
local chat = {};
local L = dofile("tests/support/l10n_env.lua").load{
	send_chat = function(to, line, kind, from) chat[#chat+1] = {to = to, line = line, from = from}; end,
};
L.pids = {0, 1, 2};
function PID_BROADCAST_TEAM(t) return 3 * 0x20000000 + t; end
L.matches = function(set, p) return set == PID_BROADCAST_TEAM(teams[p]); end
local said = L.chat;

local added, sliced = {}, {};
function pie_menu_add(name, pie, order) added[name] = pie; end
function pie_menu_slice(name, slices, order) sliced[name] = slices; end
function pie_menu_remove(name) added[name], sliced[name] = nil, nil; end

local supported = {[0] = true};
function teamplay_supported(pid) return supported[pid] == true; end
-- any ping a callout made would land here: none may
local pinged = 0;
function teamplay_ping() pinged = pinged + 1; return true; end

-- marks as lib_teamplay would send them, and what the bot engine is told
local marks, calls = {}, {};
function teamplay_mark(viewer, target, secs, opts)
	marks[#marks + 1] = {viewer = viewer, target = target, secs = secs, opts = opts};
	return true;
end
function botlink_ping(pid, pos, reason) calls[#calls + 1] = {pid = pid, pos = pos, reason = reason}; end
function get_position(pid) return {x = 100 + pid, y = 200, z = 30}; end

local cmd;
function register_command(c) cmd = c; end

local function run(...) cmd.func(0, {...}); end

--============================= CHECKS ===============================--
print("\n1. ctf: a callouts pie, and its own pings in the Mark pie");
gamemode = "ctf";
local mod = dofile("catalog/libs/callouts/lib_callouts.lua");
mod.on_load();
check(added.callouts ~= nil, "the callouts pie is added");
local pings = sliced.callouts_pings;
check(pings ~= nil and #pings == 6, "six ping wedges");
check(pings ~= nil and pings[5].text.en == "/pingmark %h Suppress", "covering fire on a place in its fifth, where Build here was");
check(pings[2].pie.id == "mark" and type(pings[2].text) == "table"
	and pings[2].text.en == "/pingmark %h Intel here",
	"into the Mark pie, as Teamplay's own /pingmark %h <reason>");
check(pings[1].show(0) == true and pings[1].show(1) == false,
	"shown only to a client with Teamplay");

print("\n2. a callout is words only: no position, no ping");
run("enemy");
check(#chat == 2 and chat[1].to == 0 and chat[2].to == 1, "said to the team only");
check(chat[1].line == "Enemy here!", "as text the player reads", chat[1].line);
check(pinged == 0, "and nothing pinged");
for _, sl in ipairs(added.callouts.slices) do
	check(not string.find(sl.text, "%h", 1, true), "the callout wedge " .. sl.text .. " sends no position");
end
local c = #chat;
run("enemy");
check(#chat == c, "callouts_gap holds the next one back");
check(#marks == 0 and #calls == 0, "nobody marked, the bots told nothing");

print("\n2a. a callout that asks the team to him: marked for his team-mates, and the bots hear a call there");
now = now + 10;
run("cover");
check(#marks == 1 and marks[1].viewer == 1 and marks[1].target == 0,
	"marked for his team-mate: not for himself, not for the other team", #marks);
check(marks[1].secs == 5 and marks[1].opts.reason.en == "I have intel" and marks[1].opts.clear_on_respawn == true,
	"for callouts_here_secs, the callout's label beside him, gone if he spawns again");
check(marks[1].opts.color ~= nil, "in a colour of its own");
check(#calls == 1 and calls[1].pid == 0 and calls[1].pos.x == 100 and calls[1].reason == "Need help",
	"the engine is told a call for help of his, where he stands");
check(pinged == 0, "and still nothing pinged");
now = now + 10;
callouts_here_secs = 0;
run("cover");
check(#marks == 1 and #calls == 2, "callouts_here_secs = 0: not marked, the bots still called");
callouts_here_secs = 5;
now = now + 10;

print("\n4. a gamemode without pings of its own gets the default ones");
mod.on_unload();
gamemode = "editor";
package.loaded["callouts.ctf"] = nil;
mod = dofile("catalog/libs/callouts/lib_callouts.lua");
mod.on_load();
check(added.callouts == nil, "no callouts pie");
check(sliced.callouts_pings ~= nil and sliced.callouts_pings[1].text.en == "/pingmark %h Enemy",
	"the default pings");

print("\n5. ffa: pings = {} means none");
mod.on_unload();
gamemode = "ffa";
mod = dofile("catalog/libs/callouts/lib_callouts.lua");
mod.on_load();
check(added.callouts ~= nil and sliced.callouts_pings == nil, "a callouts pie, no pings");
do
	-- said to everybody: a callout may not show him, whatever its file says
	local first = package.loaded["callouts.ffa"].callouts[1];
	local m, c = #marks, #calls;
	first.here = true;
	now = now + 10;
	run(first.key);
	first.here = nil;
	check(#marks == m and #calls == c, "a mode that says its callouts to everybody marks nobody");
end

print("\n6. the Build pie: leaders' orders to their bots, as pings; none in babel");
mod.on_unload();
gamemode = "tdm";
mod = dofile("catalog/libs/callouts/lib_callouts.lua");
mod.on_load();
local builds = sliced.callouts_builds;
check(builds ~= nil and #builds == 4 and builds[1].pie.id == "build"
	and builds[1].text.en == "/pingmark %h Build mirador here"
	and builds[3].text.en == "/pingmark %h Build stairs here"
	and builds[4].text.en == "/pingmark %h Destroy this",
	"tdm: the default build wedges -- mirador, bunker, stairs -- and the enemy's structure taken down, through /pingmark");
check(sliced.callouts_pings ~= nil and #sliced.callouts_pings == 6
	and sliced.callouts_pings[6].text.en == "/pingmark %h Suppress",
	"tdm: covering fire on a place, in the Mark pie");
check(builds ~= nil and builds[2].show(0) == true and builds[2].show(1) == false, "shown only to a client with Teamplay");
check(callouts_canonical("Build bunker here") == "Build bunker here", "an English reason is itself");
check(callouts_canonical(l10n_get_str_lang("fr", {en = "Build mirador here"})) == "Build mirador here",
	"a French player's build ping: its English label, for the bot engine",
	callouts_canonical(l10n_get_str_lang("fr", {en = "Build mirador here"})));
check(callouts_canonical("whatever he typed") == "whatever he typed", "a reason of nobody's: as it came");
mod.on_unload();
gamemode = "babel";
package.loaded["callouts.babel"] = nil;
mod = dofile("catalog/libs/callouts/lib_callouts.lua");
mod.on_load();
check(sliced.callouts_builds ~= nil and #sliced.callouts_builds == 2
	and sliced.callouts_builds[1].text.en == "/pingmark %h Build stairs here"
	and sliced.callouts_builds[2].text.en == "/pingmark %h Destroy this",
	"babel: its Build pie, a stair to the spot pinged (no prefabs), and their structure taken down");

print("\n6a. a ping's reason in any language comes back as its English label (what the bot engine reads)");
-- every wedge of the Mark and Build pies, in every language, of the
-- modes whose bots answer covering fire and take structures down: the
-- engine knows the call by the English word in it (bot/core/senses.c,
-- bc_ping_kind: "suppress", "destroy")
for _, name in ipairs({"tdm", "ctf", "babel"}) do
	mod.on_unload();
	gamemode = name;
	package.loaded["callouts." .. name] = nil;
	mod = dofile("catalog/libs/callouts/lib_callouts.lua");
	mod.on_load();
	local labels, bad, seen = {}, {}, {};
	for _, list in ipairs({sliced.callouts_pings or {}, sliced.callouts_builds or {}}) do
		for _, w in ipairs(list) do
			local en = w.label.en;
			labels[#labels + 1] = en;
			for _, lang in ipairs(l10n_languages()) do
				local said = l10n_get_str_lang(lang, w.label);
				if (callouts_canonical(said) ~= en) then bad[#bad + 1] = lang .. ":" .. said; end
			end
			seen[en] = true;
		end
	end
	check(#bad == 0, name .. ": every wedge, said in each language, is its English label again", table.concat(bad, ", "));
	check(seen["Destroy this"] and (name == "babel") == not seen["Suppress"],
		name .. (name == "babel" and ": Destroy this, no Suppress" or ": Suppress and Destroy this"), table.concat(labels, ", "));
end


print("\n7. no Build pie where nobody may build (the range, parkour: may_edit_block is no)");
for _, name in ipairs({"range", "parkour"}) do
	mod.on_unload();
	gamemode = name;
	package.loaded["callouts." .. name] = nil;
	mod = dofile("catalog/libs/callouts/lib_callouts.lua");
	mod.on_load();
	check(sliced.callouts_builds == nil, name .. ": no Build pie",
		sliced.callouts_builds and #sliced.callouts_builds);
end

L.clean(check);
print(string.format("\n%d checks, %d failed", passed + failed, failed));
os.exit(failed == 0 and 0 or 1);
