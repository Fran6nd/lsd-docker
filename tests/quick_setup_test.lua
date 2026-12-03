-- quick_setup_test.lua -- lsdctl's quick setup, answered question by question
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/quick_setup_test.lua      (from the repository root)
--
-- The real lsdctl on a data directory of its own, its questions answered
-- on standard input (LSDCTL_ASK). The map asked for is of a source there
-- is none of, so nothing is fetched.

local failures, checks = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then print("  PASS " .. what) else
		failures = failures + 1;
		print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or ""));
	end
end

local function sh(cmd)
	local f = assert(io.popen(cmd .. " 2>&1"));
	local out = f:read("*a");
	f:close();
	return out;
end
local luajit = arg[-1] or "luajit";
local HOME = sh("pwd"):gsub("%s+$", "");
local DIR = sh("mktemp -d"):gsub("%s+$", "");
local CTL = string.format("LSD_HOME=%q LSD_DATA=%q ", HOME, DIR) .. luajit .. " image/ctl/lsdctl.lua ";
local function ctl(args) return (sh(CTL .. args):gsub("%s+$", "")); end
-- the answers, one a line; "" is Enter
local function quick(answers)
	return sh("printf '%s\\n' " .. "'quick' '" .. table.concat(answers, "' '") .. "' | LSDCTL_ASK=1 " .. CTL .. "setup");
end
local MAP = "nowhere:1";

print("\n1. a new server, for zombies");
local out = quick{"First", "n", "zombie", MAP, "33", "night", "n", "on"};
check(not out:find("Start over", 1, true), "nothing to start over from: not asked", out);
check(ctl("get gamemode") == "zombie" and ctl("get zombie_zombies") == "33", "the game, and how many zombies", out);
check(ctl("get zombie_night") == "true", "at night, as answered", ctl("get zombie_night"));
check(ctl("get zombie_dig") == "false", "the zombies break nothing, as answered", ctl("get zombie_dig"));
check(ctl("get engine_bots_count"):find("%d") == nil, "no engine bots beside them", ctl("get engine_bots_count"));
check(ctl("get masterlist_name") == "First" and ctl("get masterlist_enabled") == "false", "the name, unlisted");

check(ctl("get zombie_team_name") == "Zombie", "the horde's team is named Zombie", ctl("get zombie_team_name"));
ctl("set zombie_team_name Zoombie --no-restart");   -- as a release before wrote it
ctl("init");
check(ctl("get zombie_team_name") == "Zombie", "the name older setups wrote, Zoombie, is brought up to date", ctl("get zombie_team_name"));
ctl("set zombie_team_name Undead --no-restart");
ctl("init");
check(ctl("get zombie_team_name") == "Undead", "a name of one's own is kept");

print("\n2. again, keeping the rest");
ctl("set port 32899 --no-restart");
ctl("set auth_db \"'/shared/auth.db'\" --no-restart");
ctl("set zombie_minutes 3 --no-restart");
ctl("install infinite_blocks --yes --no-restart");
out = quick{"", "", "", "zombie", MAP, "40", "", "", "on"};
check(out:find("Start over", 1, true) ~= nil, "a server set up before is asked whether to start over", out);
check(ctl("get zombie_minutes") == "3" and ctl("get scripts"):find('"infinite_blocks"', 1, true) ~= nil,
	"Enter keeps what was set and installed", ctl("get scripts"));
check(ctl("get masterlist_name") == "First" and ctl("get zombie_zombies") == "40", "and the answers are the new ones");
local dug = ctl("get zombie_dig");
check(ctl("get zombie_night") == "true", "Enter at the sky keeps the night it had", ctl("get zombie_night"));
out = quick{"", "", "", "zombie", MAP, "40", "day", "y", "on"};
check(ctl("get zombie_night") == "false", "and day is day", ctl("get zombie_night"));
check(dug == "false" and ctl("get zombie_dig") == "true", "Enter keeps what they may break, y lets them", dug);

print("\n3. starting over");
out = quick{"y", "Second", "", "tdm", MAP, "5", "on"};
check(ctl("get scripts"):find('"infinite_blocks"', 1, true) == nil, "the scripts are a new server's", ctl("get scripts"));
check(ctl("get zombie_minutes"):find("^3$") == nil, "the settings too", ctl("get zombie_minutes"));
check(ctl("get gamemode") == "tdm" and ctl("get engine_bots_count") == "5" and ctl("get masterlist_name") == "Second",
	"with the answers given");
check(ctl("get port") == "32899" and ctl("get auth_db") == "/shared/auth.db",
	"but the port it is reached on and where its accounts are", ctl("get port") .. " " .. ctl("get auth_db"));
check(ctl("get masterlist_enabled") == "false", "and Enter does not list a server that was not listed");
local f = io.open(DIR .. "/settings.before");
local before = f and f:read("*a") or "";
if (f) then f:close(); end
check(before:find("zombie_minutes", 1, true) ~= nil, "the settings it had are in settings.before");

sh("rm -rf '" .. DIR .. "'");
print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures == 0 and 0 or 1);
