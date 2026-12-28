-- install_gamemode_test.lua -- installing a gamemode switches to it
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/install_gamemode_test.lua      (from the repository root)
--
-- A server plays one gamemode: `lsdctl install <gamemode>` replaces the one
-- there is, its settings gone with it, as `lsdctl gamemode` does.
local failures, checks = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then print("  PASS " .. what) else
		failures = failures + 1;
		print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or ""));
	end
end

local function sh(cmd)
	local p = io.popen(cmd .. " 2>&1");
	local out = p:read("*a");
	p:close();
	return out;
end

local luajit = arg[-1] or "luajit";
local HOME = sh("pwd"):gsub("%s+$", "");
local function ctl(dir) return string.format("LSD_HOME=%q LSD_DATA=%q ", HOME, dir) .. luajit .. " image/ctl/lsdctl.lua "; end
local function get(dir, key) return (sh(ctl(dir) .. "get " .. key):gsub("%s+$", "")); end
local function settings(dir)
	local f = io.open(dir .. "/settings"); local text = f:read("*a"); f:close();
	return text;
end

local dir = sh("mktemp -d"):gsub("%s+$", "");
sh(ctl(dir) .. "setup --defaults");
local first = get(dir, "gamemode");

print("\n1. installing a gamemode switches to it");
local out = sh(ctl(dir) .. "install zombie_sanctuary --yes --no-restart");
check(get(dir, "gamemode") == "zombie_sanctuary", "the gamemode is zombie_sanctuary (it was " .. first .. ")", out);
check(out:find("gamemode: zombie_sanctuary", 1, true) ~= nil, "and it is said", out);
check(not get(dir, "scripts"):find('"zombie_sanctuary"', 1, true), "a gamemode is not listed among the scripts", get(dir, "scripts"));
check(get(dir, "scripts"):find('"night"', 1, true) ~= nil, "what it needs is installed with it", get(dir, "scripts"));
check(settings(dir):find("\nzombie_sanctuary_waves", 1, true) ~= nil and settings(dir):find("\nzombie_night ", 1, true) ~= nil,
	"its settings are written, and those of what it is made of");

print("\n1b. from one zombie mode to the other and back: what they share stays");
sh(ctl(dir) .. "set zombie_zombies 33 --no-restart");
sh(ctl(dir) .. "install zombie_basic --yes --no-restart");
check(get(dir, "gamemode") == "zombie_basic" and settings(dir):find("\nzombie_basic_waves", 1, true) ~= nil
	and not settings(dir):find("\nzombie_sanctuary_", 1, true), "the mode's own settings are replaced", settings(dir));
check(get(dir, "zombie_zombies") == "33", "the horde's are as they were", get(dir, "zombie_zombies"));
sh(ctl(dir) .. "install zombie_sanctuary --yes --no-restart");
check(get(dir, "zombie_zombies") == "33" and get(dir, "scripts"):find('"walk"', 1, true) ~= nil, "and back");

print("\n2. the next one replaces it, with a script in the same line");
sh(ctl(dir) .. "remove tips --no-restart");
out = sh(ctl(dir) .. "install tips tdm --yes --no-restart");
check(get(dir, "gamemode") == "tdm", "the gamemode is tdm", out);
check(not settings(dir):find("\nzombie_", 1, true) and not get(dir, "scripts"):find('"horde"', 1, true),
	"its settings went with it, and what only it needed", get(dir, "scripts"));
check(get(dir, "scripts"):find('"night"', 1, true) ~= nil, "a script that is no library stays", get(dir, "scripts"));
check(get(dir, "scripts"):find('"tips"', 1, true) ~= nil, "and the script was installed", get(dir, "scripts"));

print("\n3. one at a time");
out = sh(ctl(dir) .. "install ctf babel --yes --no-restart");
check(out:find("both gamemodes", 1, true) ~= nil, "two gamemodes in a line are refused", out);
check(get(dir, "gamemode") == "tdm", "and nothing changed", get(dir, "gamemode"));

sh("rm -rf " .. dir);
print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
