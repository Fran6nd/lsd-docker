-- map_bans_default_test.lua -- the map bans are there by default
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/map_bans_default_test.lua      (from the repository root)
--
-- A new server has map_bans installed; an older settings file is given
-- it, once (`lsdctl init`: removed by its owner afterwards, it stays
-- removed) -- as vote_peace_default_test says of vote_peace.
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
local function has(dir) return sh(ctl(dir) .. "get scripts"):find('"map_bans"', 1, true) ~= nil; end

print("\n1. a new server has it");
local dir = sh("mktemp -d"):gsub("%s+$", "");
sh(ctl(dir) .. "setup --defaults");
check(has(dir), "map_bans is in the default scripts", sh(ctl(dir) .. "get scripts"));
local out = sh(ctl(dir) .. "init");
check(not out:find("brought up to date", 1, true), "init leaves a new file alone", out);

print("\n2. an older server is given it, once");
local f = io.open(dir .. "/settings", "rb"); local text = f:read("*a"); f:close();
local old = text:gsub('\t"map_bans",\n', ""):gsub("\n# %-%-%-%- map_bans %-%-%-%-[^\n]*\n[^#]*", "\n");
old = old:gsub('(defaults_offered = [^\n]*), "map_bans"', "%1");
f = io.open(dir .. "/settings", "wb"); f:write(old); f:close();
check(not has(dir), "(the old file has no map_bans)");
check(sh(ctl(dir) .. "get defaults_offered"):find('"vote_peace"', 1, true) ~= nil
	and not sh(ctl(dir) .. "get defaults_offered"):find('"map_bans"', 1, true),
	"(and was offered vote_peace, not map_bans)", sh(ctl(dir) .. "get defaults_offered"));
out = sh(ctl(dir) .. "init");
check(out:find("brought up to date", 1, true) and has(dir), "init installs it", out);
check(sh(ctl(dir) .. "get scripts"):find('"vote_peace"', 1, true) ~= nil, "the rest kept");

print("\n3. and left alone after that");
sh(ctl(dir) .. "remove map_bans --no-restart");
check(not has(dir), "an owner removes it");
out = sh(ctl(dir) .. "init");
check(not out:find("brought up to date", 1, true) and not has(dir), "init does not put it back", out);
sh("rm -rf " .. dir);

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
