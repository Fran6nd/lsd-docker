-- teams_and_scores_migrate_test.lua -- zombie came to need Teams and Scores
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/teams_and_scores_migrate_test.lua      (from the repository root)
--
-- A new server has the extension, applied: no client is turned away for
-- lacking it. A server set up on zombie (or the range) before the mode needed it loads
-- it all the same (the plan pulls in what a mode requires), and `lsdctl
-- init` -- which the entrypoint runs at every start, so after an update
-- of the image -- installs it: named in the scripts, its ext_policy
-- entry at the default. Nothing else of the file moves, a policy its
-- owner chose is kept, and a server on another mode is left alone.

package.path = "catalog/core/?.lua;" .. package.path;
local C = require "catalog";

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
local function read(dir) local f = io.open(dir .. "/settings", "rb"); local t = f:read("*a"); f:close(); return t; end
local function write(dir, text) local f = io.open(dir .. "/settings", "wb"); f:write(text); f:close(); end
local function policy_of(dir) return string.match(sh(ctl(dir) .. "get ext_policy"), '55: *"(%a+)"'); end

-- the settings as a setup wrote them before the extension existed: not
-- in the scripts, no section, no ext_policy entry
local function before(text)
	local n1, n2;
	text, n1 = text:gsub('\t"teams_and_scores",\n', "");
	text, n2 = text:gsub('\n\t55: [^\n]*', "");
	text = text:gsub("\n# %-%-%-%- teams_and_scores %-%-%-%-[^\n]*\n[^#]*", "\n");
	return text, n1 == 1 and n2 == 1;
end

print("\n1. a new server has it, applied");
local dir = sh("mktemp -d"):gsub("%s+$", "");
sh(ctl(dir) .. "setup --defaults");
check(sh(ctl(dir) .. "get scripts"):find('"teams_and_scores"', 1, true), "teams_and_scores is in the default scripts");
check(policy_of(dir) == "applied", "at the silent level: applied, never required", policy_of(dir));
sh(ctl(dir) .. "gamemode zombie_sanctuary --yes --no-restart");
check(sh(ctl(dir) .. "get gamemode"):find("zombie", 1, true), "(the server plays zombie)");
check(policy_of(dir) == "applied", "choosing zombie leaves it applied: a client without it plays", policy_of(dir));
local out = sh(ctl(dir) .. "init");
check(not out:find("brought up to date", 1, true), "init leaves such a file alone", out);

print("\n2. a zombie server from before: it loads all the same");
local new = read(dir);
local old, seeded = before(new);
check(seeded, "(the old file is seeded: no script, no policy entry)", old);
write(dir, old);
local scripts = sh(ctl(dir) .. "get scripts");
check(not scripts:find("teams_and_scores", 1, true) and policy_of(dir) == nil, "(it names the extension nowhere)", scripts);
local reader = {
	exists = function(p) local r = os.execute("test -e '" .. p .. "'"); return r == 0 or r == true; end,
	dirs = function(p)
		local t = {};
		for n in io.popen("cd '" .. p .. "' && for d in */; do [ -d \"$d\" ] && echo \"${d%/}\"; done"):lines() do
			t[#t+1] = n;
		end
		local i = 0;
		return function() i = i + 1; return t[i]; end;
	end,
	loadfile = loadfile,
};
local cat = C.open({"catalog"}, reader);
local installed = {};
for id in scripts:gmatch('"([%w_]+)"') do installed[#installed+1] = id; end
local plan = cat:plan(installed, "zombie_sanctuary");
local flat = {};
for _, p in ipairs(C.PHASES) do
	for _, m in ipairs(plan.phases[p]) do flat[#flat+1] = m; end
end
local function index_of(x) for i, v in ipairs(flat) do if (v == x) then return i; end end end
check(index_of("lib_teams_and_scores") ~= nil and index_of("zombie_sanctuary") ~= nil
		and index_of("lib_teams_and_scores") < index_of("zombie_sanctuary")
		and index_of("lib_ext") < index_of("lib_teams_and_scores")
		and index_of("lib_player_limit") ~= nil,
	"the plan loads lib_teams_and_scores, after lib_ext and before the mode", table.concat(flat, " "));
plan = cat:plan(installed, "tdm");
flat = {};
for _, p in ipairs(C.PHASES) do
	for _, m in ipairs(plan.phases[p]) do flat[#flat+1] = m; end
end
check(index_of("lib_teams_and_scores") == nil, "(tdm, which does not need it, would not)");

print("\n3. and init installs it, at its defaults");
out = sh(ctl(dir) .. "init");
check(out:find("brought up to date", 1, true), "init brings the file up to date", out);
scripts = sh(ctl(dir) .. "get scripts");
check(scripts:find('"teams_and_scores"', 1, true), "teams_and_scores is installed", scripts);
check(scripts:find('"night"', 1, true) and scripts:find('"player_limit"', 1, true) and scripts:find('"votekick"', 1, true),
	"the rest is kept", scripts);
check(policy_of(dir) == "applied", "its policy is the default, applied: nobody is turned away", policy_of(dir));
check(sh(ctl(dir) .. "get gamemode"):find("zombie", 1, true) and sh(ctl(dir) .. "get zombie_zombies"):find("20", 1, true),
	"the mode and its settings are as they were");
check(string.match(sh(ctl(dir) .. "get ext_policy"), '192: *"(%a+)"') == "required", "and the other policies");
out = sh(ctl(dir) .. "init");
check(not out:find("brought up to date", 1, true), "a second init changes nothing", out);

print("\n4. a policy its owner chose is kept");
-- (required: a "recommended" is taken by init for the default every
-- extension once had, and moved to today's, as for any extension)
sh(ctl(dir) .. "set ext_policy \"" .. sh(ctl(dir) .. "get ext_policy"):gsub('55: *"applied"', '55: "required"'):gsub("%s+$", ""):gsub('"', '\\"') .. "\"");
local chosen = policy_of(dir);
sh(ctl(dir) .. "init");
check(chosen ~= nil and policy_of(dir) == chosen, "init does not move it", tostring(chosen) .. " -> " .. tostring(policy_of(dir)));

print("\n5. a server on another mode is left alone");
write(dir, new);
sh(ctl(dir) .. "gamemode tdm --yes --no-restart");
old, seeded = before(read(dir));
check(seeded, "(a tdm server from before is seeded)");
write(dir, old);
sh(ctl(dir) .. "init");
check(not sh(ctl(dir) .. "get scripts"):find("teams_and_scores", 1, true),
	"tdm does not need it: init does not install it");
sh(ctl(dir) .. "gamemode zombie_sanctuary --yes --no-restart");
check(sh(ctl(dir) .. "get scripts"):find('"teams_and_scores"', 1, true) and policy_of(dir) == "applied",
	"choosing zombie on it does, applied", policy_of(dir));

print("\n6. a range server from before: the same");
write(dir, new);
sh(ctl(dir) .. "gamemode range --yes --no-restart");
check(sh(ctl(dir) .. "get gamemode"):find("range", 1, true), "(the server is a shooting range)");
old, seeded = before(read(dir));
check(seeded, "(the old file is seeded)");
write(dir, old);
installed = {};
for id in sh(ctl(dir) .. "get scripts"):gmatch('"([%w_]+)"') do installed[#installed+1] = id; end
plan = cat:plan(installed, "range");
flat = {};
for _, p in ipairs(C.PHASES) do
	for _, m in ipairs(plan.phases[p]) do flat[#flat+1] = m; end
end
check(index_of("lib_teams_and_scores") ~= nil and index_of("range") ~= nil
		and index_of("lib_teams_and_scores") < index_of("range"),
	"the plan loads lib_teams_and_scores before the range", table.concat(flat, " "));
out = sh(ctl(dir) .. "init");
check(out:find("brought up to date", 1, true), "init brings the file up to date", out);
check(sh(ctl(dir) .. "get scripts"):find('"teams_and_scores"', 1, true), "teams_and_scores is installed");
check(policy_of(dir) == "applied", "applied: a client without it shoots as before", policy_of(dir));
sh("rm -rf " .. dir);

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
