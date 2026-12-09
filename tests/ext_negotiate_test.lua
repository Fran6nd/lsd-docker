-- tests/ext_negotiate_test.lua -- lib_ext holds a client's first state for its answer
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- NEGOTIATE FIRST (lib_ext): on a client's first map the players and
-- State Data wait, behind the demand for its version, until its
-- extension list arrives, its version shows it is not sent ours, or
-- ext_negotiation_wait runs out. Against a stubbed core.

local failed, count = 0, 0;
local function check(ok, what)
	count = count + 1;
	if (not ok) then
		failed = failed + 1;
		print("  FAIL " .. what);
	end
end

MAX_PLAYERS = 8;
PID_BROADCAST = 1000;
function getcfg(k, d) if (_G[k] == nil) then _G[k] = d; end end
ext_negotiation_wait = 1;     -- the wait is off by default; these checks are of the wait itself
function pid_connected_table(d) local t = {}; for i = 0, MAX_PLAYERS - 1 do t[i] = d; end return t; end
function piditer() return function() end; end
function log() end
local now = 100;
function get_time() return now; end
local bots = {};
function is_bot(pid) return bots[pid] == true; end

local sent, states, demands = {}, {}, {};
function send_packet(pid, data) sent[#sent + 1] = {pid = pid, data = data}; end

local mod;
function init_mod()
	local m = {before = {}, after = {}, next = {}, impl = {}};
	m.xearly = {before = {}, after = {}, next = {}};
	m.late = {before = {}, after = {}, next = {}};
	return m;
end
-- the scripts' chain on demand_fingerprint, down to the core's
function demand_fingerprint(pid) return mod.xearly.demand_fingerprint(pid); end

mod = dofile("catalog/libs/ext/lib_ext.lua");
-- the core under the chain: send_state demands the fingerprint itself
-- while the client has had no state yet (funcs_send.c)
local had_state = {};
mod.xearly.next.demand_fingerprint = function(pid) demands[#demands + 1] = pid; end
mod.xearly.next.send_state = function(pid)
	if (not had_state[pid]) then demand_fingerprint(pid); end
	had_state[pid] = true;
	states[#states + 1] = pid;
end
mod.next.on_any_packet = function() return 1; end
local function send_state(pid) return mod.xearly.send_state(pid); end
local function count_of(list, pid)
	local n = 0;
	for _, p in ipairs(list) do if (p == pid) then n = n + 1; end end
	return n;
end

local ready_saw = nil;
ext_register("T", 0x37, 1, function(pid) ready_saw = count_of(states, pid); end, "T");

-- a client that negotiates
send_state(0);
check(#states == 0 and count_of(demands, 0) == 1 and ext_state_held(0),
	"a first state is held, and the demand for the version goes out in its place");
mod.after.on_version(0, string.byte("o"), 1, 0, 0, "x");
check(#sent == 1 and sent[1].pid == 0 and sent[1].data:byte(1) == 60 and #states == 0,
	"its version in, it is sent our list, and the state still waits for its own");
mod.on_any_packet(0, string.char(60, 1, 0x37, 1));
check(count_of(states, 0) == 1 and not ext_state_held(0), "its list in: the state goes at once");
check(count_of(demands, 0) == 1, "and the demand the core makes with a first state is not made twice");
check(ready_saw == 1, "the ready callbacks run after the state went, the extension agreed");
check(ext_supported(0, 0x37) ~= nil, "(agreed it is)");
send_state(0);
check(count_of(states, 0) == 2 and count_of(demands, 0) == 1, "the next map's state is not held");
demand_fingerprint(0);
check(count_of(demands, 0) == 2, "and a demand made later goes through");

-- a client that answers nothing
now = 200;
send_state(1);
now = 200.5;
mod.after.tick();
check(count_of(states, 1) == 0, "one that answers nothing waits");
now = 201;
mod.after.tick();
check(count_of(states, 1) == 1 and count_of(demands, 1) == 1 and not ext_state_held(1),
	"ext_negotiation_wait later it has its state, the demand made once");
mod.after.tick();
check(count_of(states, 1) == 1, "once");

-- a client too old to be sent the list
send_state(2);
mod.after.on_version(2, string.byte("o"), 0, 1, 0, "x");
check(count_of(states, 2) == 1, "a client that is not sent our list has its state when its version says so");

-- a new map while it waited
send_state(5);
send_state(5);
check(count_of(states, 5) == 1 and not ext_state_held(5), "a map change while it waited: that state is its state");
now = 300;
mod.after.tick();
check(count_of(states, 5) == 1, "and nothing more is owed");

-- a bot, and the wait switched off
bots[4] = true;
send_state(4);
check(count_of(states, 4) == 1, "a bot is held for nothing");
ext_negotiation_wait = 0;
send_state(3);
check(count_of(states, 3) == 1 and count_of(demands, 3) == 1, "ext_negotiation_wait 0: as the core does it");

print(string.format("%d checks, %d failed", count, failed));
os.exit(failed == 0 and 0 or 1);
