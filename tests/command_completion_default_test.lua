-- command_completion_default_test.lua -- Command Completion is there by default
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/command_completion_default_test.lua      (from the repository root)
--
-- A new server has the extension, as it has every listed extension; an
-- older settings file is given it, once (`lsdctl init`, which the
-- entrypoint runs at every start, so an update brings it), with its
-- policy, applied: no client is turned away for lacking it. Removed by its
-- owner afterwards, it stays removed -- as map_bans_default_test says of
-- map_bans.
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
local function has(dir) return sh(ctl(dir) .. "get scripts"):find('"command_completion"', 1, true) ~= nil; end
-- the extension's id is 0x38, 56
local function policy(dir) return sh(ctl(dir) .. "get ext_policy"):find('56:%s*"applied"') ~= nil; end

print("\n1. a new server has it");
local dir = sh("mktemp -d"):gsub("%s+$", "");
sh(ctl(dir) .. "setup --defaults");
check(has(dir) and policy(dir), "command_completion is in the default scripts, applied", sh(ctl(dir) .. "get scripts"));
local out = sh(ctl(dir) .. "init");
check(not out:find("brought up to date", 1, true), "init leaves a new file alone", out);

print("\n2. an older server is given it, once, with its policy");
local f = io.open(dir .. "/settings", "rb"); local text = f:read("*a"); f:close();
local old = text:gsub('\t"command_completion",\n', ""):gsub('\t56: [^\n]*\n', "");
old = old:gsub('(defaults_offered = [^\n]*), "command_completion"', "%1");
f = io.open(dir .. "/settings", "wb"); f:write(old); f:close();
check(not has(dir), "(the old file has no command_completion)");
check(not policy(dir), "(nor a policy for it)", sh(ctl(dir) .. "get ext_policy"));
check(sh(ctl(dir) .. "get defaults_offered"):find('"map_bans"', 1, true) ~= nil
	and not sh(ctl(dir) .. "get defaults_offered"):find('"command_completion"', 1, true),
	"(and was offered map_bans, not command_completion)", sh(ctl(dir) .. "get defaults_offered"));
out = sh(ctl(dir) .. "init");
check(out:find("brought up to date", 1, true) and has(dir), "init installs it", out);
check(policy(dir), "at the policy applied", sh(ctl(dir) .. "get ext_policy"));
check(sh(ctl(dir) .. "get scripts"):find('"map_bans"', 1, true) ~= nil, "the rest kept");

print("\n3. and left alone after that");
sh(ctl(dir) .. "remove command_completion --no-restart");
check(not has(dir), "an owner removes it");
out = sh(ctl(dir) .. "init");
check(not out:find("brought up to date", 1, true) and not has(dir), "init does not put it back", out);
sh("rm -rf " .. dir);

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
