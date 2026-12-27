-- tips_test.lua -- a tip now and then, to people, drawn from the list
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/tips_test.lua      (from the repository root)
local failures, checks = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then print("  PASS " .. what);
	else failures = failures + 1; print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or "")); end
end

PID_BROADCAST = 0x20000000;
function init_mod()
	return {impl = {}, after = {}, before = {}, next = {}, early = {}, xearly = {},
		late = {before = {}, after = {}, next = {}}};
end
function getcfg(k, d) if (_G[k] == nil) then _G[k] = d; end end
function log() end
local NOW = 100;
function get_time() return NOW; end
-- the people on the server, as lib_bot's people_in gives them
local PEOPLE = {};
function people_in(set)
	local k = 0;
	return function() k = k + 1; return PEOPLE[k]; end
end

local L = dofile("tests/support/l10n_env.lua").load{};
local mod = dofile("catalog/tools/tips/tips.lua");
local function run(secs) for _ = 1, secs do NOW = NOW + 1; mod.after.tick(); end end
local function told() local n = 0; for _, s in ipairs(L.sent) do if (s.pid == 0) then n = n + 1; end end return n; end

print("\n1. nobody there: nothing is said, and no clock runs");
run(5000);
check(#L.sent == 0, "no tip to an empty server", #L.sent);

print("\n2. with somebody: one every tips_every seconds, give or take a quarter");
PEOPLE = {0}; L.pids = {0};
run(449);
check(told() == 0, "none before three quarters of the time, counted from his coming", told());
run(302);
check(told() == 1, "one by a quarter past it", told());
local first = L.sent[1].text;
check(first:find("lsd%-docker") or first:find("/help") or first:find("/lang"), "one of the tips it comes with", first);
run(6000);
check(told() >= 8 and told() <= 10, "and on at that pace: 8 to 10 in the next 6000 s", told());
L.clean(check);

print("\n3. drawn at random from the list, the hosting tip among them");
local seen = {};
for _, s in ipairs(L.sent) do seen[s.text] = true; end
run(60000);
for _, s in ipairs(L.sent) do seen[s.text] = true; end
local n = 0; for _ in pairs(seen) do n = n + 1; end
check(n == 3, "all three were told in time", n);
check(seen["Want to host a server like this one? See https://github.com/Fran6nd/lsd-docker"],
	"how to host a server like this one, with the address");

print("\n4. an owner's list replaces them; an empty one, or 0 seconds, says nothing");
L.reset();
tips = {"Join our Discord", {en = "Be kind", fr = "Soyez gentils"}};
run(6000);
local own = true;
for _, s in ipairs(L.sent) do own = own and (s.text == "Join our Discord" or s.text == "Be kind"); end
check(#L.sent > 0 and own, "only the owner's lines, a plain one and a language map", L.sent[1] and L.sent[1].text);
L.reset();
tips = {};
run(6000);
check(#L.sent == 0, "an empty list: nothing");
tips = {"x"}; tips_every = 0;
run(6000);
check(#L.sent == 0, "tips_every 0: nothing");

print("\n5. the clock starts again when the last person leaves");
tips_every = 600;
run(700);
L.reset();
PEOPLE = {};
run(5000);
PEOPLE = {0};
run(449);
check(#L.sent == 0, "who comes to an empty server waits a full turn, not what was left of the last", #L.sent);

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
