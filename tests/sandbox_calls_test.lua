-- sandbox_calls_test.lua -- no script asks the system for what the sandbox refuses
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/sandbox_calls_test.lua      (from the repository root)
--
-- The server runs under seccomp where LSd's filter knows the machine
-- (x86: lsd/src/sandbox/linux_seccomp.c), and a system call that is not on
-- its list kills it on the spot ("Bad system call"). An image built on
-- arm64 has no filter, so neither a Mac's smoke test nor the Lua tests see
-- it: the calls that end there are refused here, by name.
--
--   os.clock     the process's CPU clock, a real clock_gettime (the wall
--                clock, get_time and os.time, never leaves the process)
--   os.execute, io.popen   a new process
local REFUSED = {"os%.clock", "os%.execute", "io%.popen"};

local failures, checks = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then print("  PASS " .. what) else
		failures = failures + 1;
		print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or ""));
	end
end

local p = io.popen("find catalog -name '*.lua' | sort");
local files = {};
for path in p:lines() do files[#files + 1] = path; end
p:close();
check(#files > 100, "the catalog's scripts are found", #files);

local found = {};
for _, path in ipairs(files) do
	local n = 0;
	for line in io.lines(path) do
		n = n + 1;
		local code = line:gsub("%-%-.*$", "");
		for _, call in ipairs(REFUSED) do
			if (code:find(call)) then found[#found + 1] = string.format("%s:%d: %s", path, n, (call:gsub("%%", ""))); end
		end
	end
end
check(#found == 0, "none calls os.clock, os.execute or io.popen", table.concat(found, "; "));

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
