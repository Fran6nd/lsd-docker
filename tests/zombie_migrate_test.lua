-- zombie_migrate_test.lua -- the gamemode zombie became zombie_sanctuary and zombie_basic
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/zombie_migrate_test.lua      (from the repository root)
--
-- `lsdctl init` on a settings file from when there was one zombie gamemode:
-- the server plays zombie_sanctuary, or zombie_basic if it had no waves; what
-- every zombie game has keeps its
-- name and its value in the horde's section, the mode's own settings have the
-- mode's name, and those of the game that is gone are gone.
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

-- the section a setup of 2026.12.27 wrote, `set` over it
local function released(set)
	local v = {zombie_waves = 10, zombie_build_secs = 90, zombie_sanctuary_size = 8, zombie_zombies = 20,
		zombie_night = "False", zombie_night_stealth = "True", zombie_survivor_bots = 0, zombie_minutes = 10,
		zombie_respawn = 10, zombie_zombie_points = 1, zombie_survivor_points = 5, zombie_dig = "True",
		zombie_level = 10, zombie_team_name = "'Zombie'", zombie_survivors_name = "'Survivors'"};
	for key, value in pairs(set) do v[key] = value; end
	local lines = {"# ---- zombie ----  Zombie, gamemode"};
	for key, value in pairs(v) do lines[#lines + 1] = key .. " = " .. tostring(value); end
	return table.concat(lines, "\n") .. "\n";
end

-- a server of then: its settings after init, and how to ask for one
local function migrated(set, elsewhere)
	local dir = sh("mktemp -d"):gsub("%s+$", "");
	local ctl = string.format("LSD_HOME=%q LSD_DATA=%q ", HOME, dir) .. luajit .. " image/ctl/lsdctl.lua ";
	sh(ctl .. "setup --defaults");
	local f = io.open(dir .. "/settings", "rb");
	local text, n = f:read("*a"):gsub("\ngamemode = [^\n]*", "");
	f:close();
	f = io.open(dir .. "/settings", "wb");
	f:write((text:gsub("\n# %-%-%-%- ", "\ngamemode = 'zombie'\n" .. (elsewhere or "") .. "%0", 1)) .. "\n" .. released(set));
	f:close();
	local get = function(key) return (sh(ctl .. "get " .. key):gsub("%s+$", "")); end
	check(get("gamemode") == "zombie", "(a server on the gamemode zombie)", get("gamemode"));
	local out = sh(ctl .. "init");
	f = io.open(dir .. "/settings", "rb");
	text = f:read("*a");
	f:close();
	return text, get, out, function() return sh(ctl .. "init"); end, function() sh("rm -rf " .. dir); end;
end
local function section(text, id)
	return string.match(text .. "\n# ---- ", "# %-%-%-%- " .. id .. " %-%-%-%-[^\n]*\n(.-)\n# %-%-%-%- ") or "";
end

print("\n1. as every setup wrote it");
local text, get, out, again, done = migrated({});
check(out:find("brought up to date", 1, true) ~= nil, "init brings it up to date", out);
check(get("gamemode") == "zombie_sanctuary", "the server plays zombie_sanctuary", get("gamemode"));
check(get("scripts"):find('"horde"', 1, true) ~= nil, "with the library it is made of", get("scripts"));
check(not text:find("---- zombie ----", 1, true), "the old section is gone", text);
check(section(text, "horde"):find("zombie_zombies = 20", 1, true) ~= nil
	and section(text, "zombie_sanctuary"):find("zombie_sanctuary_waves = 10", 1, true) ~= nil,
	"the horde's settings are in its section, the mode's in the mode's", text);
check(get("zombie_sanctuary_size") == "16", "the 8 blocks across nobody chose are today's 16", get("zombie_sanctuary_size"));
check(get("zombie_sanctuary_lives") == "3", "what is new has its default", get("zombie_sanctuary_lives"));
check(not again():find("brought up to date", 1, true), "a second init changes nothing");
done();

print("\n2. with values of its owner's");
text, get, out, again, done = migrated({zombie_waves = 4, zombie_sanctuary_size = 20, zombie_zombies = 33, zombie_night = "True",
	zombie_dig = "False", zombie_team_name = "'Zoombie'", zombie_wave_size = 9, zombie_overrun_secs = 5,
	zombie_sanctuary_heal = 1, zombie_wave_break = 40}, "zombie_build_secs = 30\nzombie_respawn_growth = 9\n");
check(get("zombie_sanctuary_waves") == "4" and get("zombie_sanctuary_size") == "20", "the mode's own are kept under its name");
check(get("zombie_zombies") == "33" and get("zombie_night") == "true" and get("zombie_dig") == "false", "the horde's under theirs");
check(get("zombie_wave_break") == "40", "one no setup asks for too", get("zombie_wave_break"));
check(get("zombie_team_name") == "Zombie", "the oldest name of the team is today's", get("zombie_team_name"));
local left = {};
for key in text:gmatch("\n(zombie_[%w_]+) =") do
	if (key == "zombie_waves" or key == "zombie_minutes" or key == "zombie_wave_size" or key == "zombie_overrun_secs"
	    or key == "zombie_sanctuary_heal" or key == "zombie_respawn_growth") then left[#left + 1] = key; end
end
check(#left == 0, "and none is left that nothing reads, wherever in the file it was", table.concat(left, " "));
check(not again():find("brought up to date", 1, true), "a second init changes nothing");
done();

print("\n3. the classic game, waves 0");
text, get, out, again, done = migrated({zombie_waves = 0, zombie_minutes = 25, zombie_wave_size = 9, zombie_wave_growth = 4,
	zombie_zombies = 33});
check(get("gamemode") == "zombie_basic" and get("zombie_basic_waves") == "0" and get("zombie_basic_minutes") == "25",
	"goes on as it was, on zombie_basic, its minutes too", get("gamemode"));
check(get("zombie_basic_wave_size") == "9" and get("zombie_basic_wave_growth") == "4" and get("zombie_zombies") == "33",
	"with the size of its waves for the day it has some, and its horde");
check(not text:find("zombie_sanctuary", 1, true), "and nothing of the other mode's", text);
check(not again():find("brought up to date", 1, true), "a second init changes nothing");
done();

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
