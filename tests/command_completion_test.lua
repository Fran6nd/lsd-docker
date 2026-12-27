-- command_completion_test.lua -- what a client is told of the commands
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/command_completion_test.lua      (from the repository root)
--
-- The chain is the image's: upstream's scripts with patches/lsd applied
-- (in a temporary copy), the catalog's overrides, and the core's own
-- register() and hooks. So a login is /login, a right is caps.lua's, and
-- a refusal is the one a player gets. What is sent goes to a client
-- written from the specification (command-completion.md), which shares
-- nothing with the encoder and refuses what is malformed; after every
-- change that client must hold exactly the commands its player can run.

local failures, checks = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then print("  PASS " .. what) else
		failures = failures + 1;
		print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or ""));
	end
end
local function eq(got, want, what)
	check(got == want, what, string.format("got %q, want %q", tostring(got), tostring(want)));
end
local function lines(cmd)
	local out = {};
	for l in io.popen(cmd):lines() do out[#out+1] = l; end
	return out;
end
local function read(p)
	local f = assert(io.open(p));
	local s = f:read("*a");
	f:close();
	return s;
end

--=========================== THE SCRIPTS ============================--
-- Upstream's as the image has them, and the French of the overrides and
-- votekick, installed as the entrypoint does.

local TMP = os.tmpname();
os.remove(TMP);
local function sh(cmd)
	local r = os.execute("{ " .. cmd .. "; } >/dev/null 2>&1");
	return r == 0 or r == true;
end
assert(sh("mkdir -p '" .. TMP .. "/src' && cp -R lsd/scripts lsd/gen_lua_binding.awk '" .. TMP
	.. "' && cp lsd/src/*.[ch] '" .. TMP .. "/src'"), "copying lsd");
for _, p in ipairs(lines("ls patches/lsd/*.patch")) do
	check(sh("patch -p1 --forward -d '" .. TMP .. "' < " .. p), p .. " applies");
end
sh("mkdir -p '" .. TMP .. "/locales/fr'"
	.. " && cp catalog/overrides/locales/fr.po '" .. TMP .. "/locales/fr/lsd.po'"
	.. " && cp catalog/tools/votekick/locales/fr.po '" .. TMP .. "/locales/fr/votekick.po'");

local PATH = "catalog/overrides/?.lua;catalog/core/?.lua;catalog/libs/ext/?.lua;"
	.. "catalog/extensions/command_completion/?.lua;" .. TMP .. "/scripts/?.lua;" .. package.path;

--======================== A CLIENT, BY THE SPEC =====================--

local EXT, PACKET = 0x38, 0x78;
local TYPES = {[0] = "TEXT", "PLAYER", "CHOICE", "BLOCK", "POINT", "RAY"};

local function parse_packet(b)
	local at = 1;
	local function u8()
		local c = b:byte(at);
		if (c == nil) then error("a record runs past the end", 0); end
		at = at + 1;
		return c;
	end
	local function str()
		local z = b:find("\0", at, true);
		if (z == nil) then error("a string runs past the end", 0); end
		local s = b:sub(at, z - 1);
		at = z + 1;
		if (s:byte(1) == 0xff) then return s:sub(2); end
		if (s:find("[\128-\255]")) then error("raw UTF-8 without its prefix", 0); end
		return s;
	end
	if (u8() ~= PACKET) then error("not a Command Completion packet", 0); end
	local p = {sub = u8(), commands = {}, names = {}};
	if (p.sub == 2) then
		if (at <= #b) then error("a Clear is two bytes", 0); end
	elseif (p.sub == 1) then
		while (at <= #b) do p.names[#p.names+1] = str(); end
	elseif (p.sub == 0) then
		while (at <= #b) do
			local c = {names = {}, params = {}};
			for i = 1, u8() do
				local n = str();
				if (n == "" or n:find("%s") or n:sub(1, 1) == "/") then
					error("a bad name: " .. n, 0);
				end
				c.names[i] = n;
			end
			if (#c.names == 0) then error("a command with no name", 0); end
			c.help = str();
			local optional = false;
			for i = 1, u8() do
				local type, flags = TYPES[u8()], u8();
				if (type == nil or flags > 3) then error("a reserved value", 0); end
				local q = {type = type, optional = flags % 2 == 1, secret = flags >= 2, name = str()};
				if (optional and not q.optional) then error("a required param after an optional one", 0); end
				optional = q.optional;
				if (type == "CHOICE") then
					q.choices = {};
					for k = 1, u8() do
						q.choices[k] = str();
						if (q.choices[k]:find('["\\]')) then error("a bad choice", 0); end
					end
				end
				c.params[i] = q;
			end
			p.commands[#p.commands+1] = c;
		end
	else
		error("sub packet " .. p.sub, 0);
	end
	return p;
end

local function new_client()
	local c = {has = {}, packets = {}};   -- has: name -> command
	local function drop(name)
		local old = c.has[name];
		if (old == nil) then return; end
		for _, n in ipairs(old.names) do c.has[n] = nil; end
	end
	function c.receive(b)
		local p = parse_packet(b);
		p.bytes = b;
		c.packets[#c.packets+1] = p;
		if (p.sub == 2) then c.has = {}; end
		for _, n in ipairs(p.names) do drop(n); end
		for _, cmd in ipairs(p.commands) do
			for _, n in ipairs(cmd.names) do drop(n); end
			for _, n in ipairs(cmd.names) do c.has[n] = cmd; end
		end
	end
	-- what arrived since last asked: "+a b -c !" (added, removed, cleared)
	function c.news()
		local out = {};
		for _, p in ipairs(c.packets) do
			for _, cmd in ipairs(p.commands) do out[#out+1] = "+" .. cmd.names[1]; end
			for _, n in ipairs(p.names) do out[#out+1] = "-" .. n; end
			if (p.sub == 2) then out[#out+1] = "!"; end
		end
		c.packets = {};
		return table.concat(out, " ");
	end
	return c;
end

--============================= THE SERVER ===========================--

MAX_PLAYERS = 32; PID_BROADCAST = 0x20000000;
local CLIENTS = {};     -- pid -> a client above
local LANG = {};        -- pid -> the locale it sent
local OTHER = 0;        -- packets of other extensions
local said = {};        -- server_msg lines
local logged = {};
local now = 0;

function get_name(pid) return "p" .. pid; end
function get_time() return now; end
function get_client_msg() return "Darwin | ZeroSpades 0.0.9 b3432453 (arm64)"; end
function get_client_ext_language(pid) return LANG[pid] or ""; end
function get_client_char() return nil; end
function get_client_ext_supported() return false; end
function is_connected(pid) return CLIENTS[pid] ~= nil; end
is_joined = is_connected;
function piditer(set)
	local list, i = {}, 0;
	for pid in pairs(CLIENTS) do
		if (set == PID_BROADCAST or set == pid) then list[#list+1] = pid; end
	end
	return function() i = i + 1; return list[i]; end;
end

server = {};
for _, f in ipairs({"on_version", "on_version_ext", "on_successful_connect", "on_disconnect",
	"tick", "on_chat", "load_initial_map", "send_chat", "player_msg"}) do
	server[f] = function() end;
end
function server.on_any_packet() return 1; end
function server.server_msg(pid, s) said[#said+1] = tostring(s); end
function server.send_packet(pid, data)
	if (data:byte(1) == PACKET) then CLIENTS[pid].receive(data); else OTHER = OTHER + 1; end
end

dofile("tests/support/core_env.lua").load();
package.path = PATH;
bit = require "bit";
function log(fmt, ...) logged[#logged+1] = string.format(fmt, ...); end
local real_stderr = io.stderr;
io.stderr = setmetatable({write = function() end}, {__index = real_stderr});

-- lfs as the image has it, for lib_l10n's catalogs
package.loaded.lfs = {
	attributes = function(p) return sh("test -d '" .. p .. "'") and "directory" or nil; end,
	dir = function(p)
		local t, i = lines("ls '" .. p .. "'"), 0;
		return function() i = i + 1; return t[i]; end;
	end,
};
l10n_dir = TMP .. "/locales";

-- the accounts, without SQLite and libsodium: "secret" is every password
local ACCOUNTS = {bob = "kick", ann = "all", eve = ""};
package.loaded.luasodium = {crypto_pwhash_str_verify = function(_, p) return p == "secret"; end};
package.loaded.lib_totp = {};
package.loaded.lib_db = {
	open = function() return {}; end, close = function() end, init_schema = function() end,
	prepare_0ret = function() return function() return 1; end; end,
	prepare_xret = function() return function() return function() end; end; end,
	prepare_1ret = function() return function(name)
		if (ACCOUNTS[name]) then return {name, ACCOUNTS[name], "hash"}; end
	end; end,
};

-- the core's load(), over the paths of an image
local function load_all(...)
	for _, m in ipairs({...}) do load(m); end
end
load_all("commands", "pid_tables", "caps", "lib_l10n", "command_cmds", "command_kick",
	"command_ping", "command_tp", "command_pm", "auth", "lib_ext", "lib_command_completion");

local function connect(pid)
	CLIENTS[pid] = new_client();
	on_successful_connect(pid);
	on_version(pid, 111, 0, 1, 5, get_client_msg());
end
local function negotiate(pid, ext)
	on_any_packet(pid, string.char(60, 1, ext or EXT, 1));
end
local function say(pid, line) now = now + 100; on_chat(pid, line, 0); end
local function has(pid, name) return CLIENTS[pid].has[name] ~= nil; end
local function names(pid)
	local t = {};
	for n in pairs(CLIENTS[pid].has) do t[#t+1] = n; end
	table.sort(t);
	return table.concat(t, " ");
end
-- What the player can run, found by running: every name of the table, with
-- a function that only notes it was reached.
local function runs(pid, cmd)
	local ran = false;
	local probe = setmetatable({func = function() ran = true; end}, {__index = cmd});
	try_run_command(probe, pid, {}, "");
	return ran;
end
local function runnable(pid)
	local t = {};
	for n, cmd in pairs(commands) do
		if (runs(pid, cmd)) then t[#t+1] = n; end
	end
	table.sort(t);
	return table.concat(t, " ");
end

print("\n1. negotiation");
connect(0); connect(1);
negotiate(0); negotiate(1, 0x31);
tick();
check(#CLIENTS[0].packets > 0, "a client that speaks it is told");
eq(#CLIENTS[1].packets, 0, "one that does not is sent nothing");
eq(names(0), runnable(0), "it has exactly what its player can run, by name");
check(has(0, "ping") and has(0, "help") and has(0, "man") and has(0, "login"), "/ping, /help, /man and /login are there");
check(not has(0, "kick") and not has(0, "logout"), "/kick and /logout are not: no right to them");
eq(CLIENTS[0].has.help, CLIENTS[0].has.man, "a command is told once, with all its names");
eq(CLIENTS[0].has.man.names[1], "help", "its first name first");
eq(on_any_packet(0, "\120\0"), 0, "a client that sends one: dropped");
CLIENTS[0].news();
tick();
eq(CLIENTS[0].news(), "", "nothing changed: nothing sent");

print("\n2. what a command is told as");
local function sig(cmd)
	local out = {};
	for i, p in ipairs(cmd.params) do
		out[i] = p.name .. ":" .. p.type:upper() .. (p.choices and "(" .. table.concat(p.choices, " ") .. ")" or "")
			.. (p.optional and "?" or "") .. (p.secret and "*" or "");
	end
	return table.concat(out, ", ");
end
eq(CLIENTS[0].has.ping.help, "Print a player's (or your) round-trip time.", "the help is its desc");
eq(sig(CLIENTS[0].has.ping), "player:PLAYER?", "/ping [player]");
eq(sig(CLIENTS[0].has.login), "name:TEXT*, password:TEXT*, otp:TEXT?*", "/login name password [otp], secret");
eq(sig(CLIENTS[0].has.pm), "player:PLAYER, msg:TEXT", "/pm player msg...");

print("\n3. rights: a login, a logout, a grant");
say(0, "/login bob wrong");
tick();
eq(CLIENTS[0].news(), "", "a failed login changes nothing");
say(0, "/login bob secret");
eq(CLIENTS[0].news(), "", "nothing goes out before the tick");
tick();
eq(#CLIENTS[0].packets, 1, "a login is one packet, however many rights it grants");
eq(CLIENTS[0].news(), "+chpasswd +id +kick +logout +totpgen +totprm", "only what it added");
eq(names(0), runnable(0), "and the list is what the player can run");
say(0, "/logout");
tick();
eq(CLIENTS[0].news(), "-chpasswd -id -kick -logout -totpgen -totprm", "a logout takes the same away");
eq(names(0), runnable(0), "and the list is what the player can run");
grant_cap(0, "kick"); drop_cap(0, "kick");
tick();
eq(CLIENTS[0].news(), "", "a right given and taken within a tick: nothing");
grant_cap(0, "cmd:kick");
tick();
eq(CLIENTS[0].news(), "", "cmd:kick without a login: auth refuses /kick, so it is not told");
say(0, "/login eve secret");
tick();
check(has(0, "kick"), "with one, it is");
say(0, "/logout"); drop_cap(0, "cmd:kick");
CLIENTS[0].news();
drop_cap(0, "default");
tick();
eq(CLIENTS[0].packets[1] and CLIENTS[0].packets[1].bytes, "\120\2", "no command left: a Clear");
eq(names(0), "", "and the client has none");
grant_cap(0, "default");
tick();
eq(names(0), runnable(0), "all of them back");
CLIENTS[0].news();

print("\n4. modules at run time");
local function module_of(cmds, name)
	local m = init_mod();
	m.name = name;
	for _, c in ipairs(cmds) do
		c.func = c.func or function() end;
		register_command(c, m);
	end
	return m;
end
local a = module_of({{name = {"warp", "w"}, desc = "Go", usage = "player"}}, "a");
register(a);
tick();
eq(CLIENTS[0].news(), "+warp", "a module loaded: its command alone");
-- takes /w from the first
local b = module_of({{name = {"walk", "w"}, desc = "Walk"}}, "b");
register(b);
tick();
eq(CLIENTS[0].has.w and CLIENTS[0].has.w.names[1], "walk", "a name taken by a later command is that one's");
check(has(0, "warp") and #CLIENTS[0].has.warp.names == 1, "the first keeps the names left to it");
eq(names(0), runnable(0), "and the list is what the player can run");
CLIENTS[0].news();
unregister(a);
tick();
eq(CLIENTS[0].news(), "-warp", "a module unloaded: its command alone");
unregister(b);
tick();
eq(CLIENTS[0].news(), "-walk", "and the other");
local taken = module_of({{name = {"pong", "ping"}, desc = "Pong"}}, "c");
register(taken);
tick();
eq(CLIENTS[0].news(), "-ping +pong", "a command all of whose names were taken goes");
check(has(0, "ping") and CLIENTS[0].has.ping == CLIENTS[0].has.pong, "its name is the new one's");
unregister(taken);
load("command_ping");
tick();
eq(CLIENTS[0].news(), "-pong +ping", "reloaded, it is back");
load("command_ping");
tick();
eq(CLIENTS[0].news(), "", "a reload that changes nothing sends nothing");
local late = module_of({}, "late");
register(late);
tick();
register_command({name = "late", desc = "Late", func = function() end}, late);
tick();
eq(CLIENTS[0].news(), "", "a command registered after its module's load waits");
command_completion_refresh();
tick();
eq(CLIENTS[0].news(), "+late", "for command_completion_refresh");
unregister(late);

print("\n5. languages");
connect(2); negotiate(2); tick();
eq(CLIENTS[2].has.kick, nil, "the slot starts from its own rights");
eq(CLIENTS[2].has.ping.params[1].name, "player", "sent before the locale: English");
CLIENTS[2].news();
LANG[2] = "fr_FR";
on_version_ext(2, 0, 1, 5, 0, "", "fr_FR");
tick();
check(#CLIENTS[2].packets > 0, "the locale arrives: sent again");
eq(CLIENTS[2].has.ping.params[1].name, "joueur", "a param's name in French");
check(CLIENTS[2].has.ping.help ~= CLIENTS[0].has.ping.help, "the help too", CLIENTS[2].has.ping.help);
eq(names(2), runnable(2), "the commands' names are not translated");
CLIENTS[2].news();
on_version_ext(2, 0, 1, 5, 0, "", "fr_FR");
tick();
eq(CLIENTS[2].news(), "", "the same locale again changes no word: nothing");
say(2, "/lang en");
tick();
eq(CLIENTS[2].has.ping.params[1].name, "player", "/lang: the client follows");

print("\n6. the slot is somebody else's next");
on_disconnect(2);
CLIENTS[2] = nil; LANG[2] = nil;
command_completion_refresh();
tick();
connect(2);
tick();
eq(#CLIENTS[2].packets, 0, "nothing until they negotiate");

print("\n7. a list over several packets");
local many = {};
for i = 1, 300 do
	many[i] = {name = string.format("bulk%03d", i), desc = string.rep("x", 90)};
end
many[301] = {name = "bulky", desc = string.rep("y", 9000)};
local bulk = module_of(many, "bulk");
CLIENTS[0].news();
register(bulk);
tick();
local largest, alone = 0, false;
for _, p in ipairs(CLIENTS[0].packets) do
	if (p.commands[1].names[1] == "bulky") then alone = #p.commands == 1;
	else largest = math.max(largest, #p.bytes); end
end
check(#CLIENTS[0].packets >= 5, "300 commands take several packets", #CLIENTS[0].packets);
check(largest <= 8192 and largest > 8000, "each of at most 8192 bytes, and full", largest);
check(alone, "a command larger than that goes alone, whole");
eq(names(0), runnable(0), "all of them arrived, none cut");
CLIENTS[0].news();
unregister(bulk);
tick();
eq(names(0), runnable(0), "and all are taken away");

print("\n8. what cannot be sent");
local odd = module_of({
	{name = "Shout", desc = "capital"}, {name = "/slash"}, {name = "two words"},
	{name = "badchoice", params = {{name = "x", type = "choice", choices = {'a"b'}}}},
	{name = "badtype", params = {{name = "x", type = "colour"}}},
	{name = "nochoices", params = {{name = "x", type = "choice"}}},
	{name = "badutf", desc = "\200"},
	{name = "accent", desc = "É", params = {{name = "r", type = "ray", secret = true}}},
}, "odd");
CLIENTS[0].news();
logged = {};
register(odd);
tick();
eq(CLIENTS[0].news(), "+accent", "only the well-formed one is told of");
eq(CLIENTS[0].has.accent.help, "É", "text past ASCII goes as UTF-8 behind 0xff");
eq(sig(CLIENTS[0].has.accent), "r:RAY*", "a declared ray, secret");
eq(#logged, 4, "each declaration that cannot be sent is logged", table.concat(logged, "; "));
command_completion_refresh();
tick();
eq(#logged, 4, "once");
unregister(odd);
tick();
CLIENTS[0].news();

print("\n9. unloaded and loaded again");
unload("lib_command_completion");
eq(CLIENTS[0].news(), "!", "unloaded: the list is taken back");
eq(command_completion_refresh, nil, "and its function");
load("lib_command_completion");
tick(); tick();
eq(names(0), runnable(0), "loaded again: told again");
eq(#CLIENTS[1].packets + #CLIENTS[2].packets, 0, "and still nobody else");

--============================ EVERY COMMAND =========================--
-- Every script of the tree that registers commands is run, for its
-- commands alone: whatever else it asks of a server answers with a value
-- that is anything it wants.

local ANY = setmetatable({}, {});
do
	local mt = getmetatable(ANY);
	local function any() return ANY; end
	mt.__index, mt.__call, mt.__newindex = any, any, function() end;
	for _, op in ipairs({"add", "sub", "mul", "div", "mod", "pow", "unm"}) do mt["__" .. op] = any; end
	mt.__concat = function() return ""; end
	mt.__lt = function() return false; end
	mt.__le = mt.__lt;
end

local function commands_of(file)
	local got, src = {}, read(file);
	local env;
	env = setmetatable({
		getcfg = function(k, d) rawset(env, k, d); end,
		register_command = function(c) got[#got+1] = c; end,
		require = function(m)
			local ok, r = pcall(require, m);
			return ok and r or ANY;
		end,
	}, {__index = function(_, k)
		local v = _G[k];
		if (v == nil) then return ANY; end
		return v;
	end});
	local mod = setfenv(assert(loadstring(src, "@" .. file)), env)();
	local want = 0;
	for l in src:gmatch("[^\n]+") do
		if (l:find("^%s*register_command%(")) then want = want + 1; end
	end
	if (#got < want) then mod.on_load(); end   -- lib_l10n's /lang
	return got, want;
end

print("\n10. every usage text of the tree");
-- what each is read as; a new one is added here, checked against the code
-- of its command
local USAGE = {
	["<key>"] = "key:TEXT",
	["<number|key>"] = "number|key:TEXT",
	["[algorithm] [period] [digits]"] = "algorithm:TEXT?, period:TEXT?, digits:TEXT?",
	["[component] [args...]"] = "component:TEXT?, args:TEXT?",
	["[map]"] = "map:TEXT?",
	["[moveplayer] toplayer"] = "moveplayer:PLAYER, toplayer:PLAYER?",
	["[name]"] = "name:TEXT?",
	["[new_time]"] = "new_time:TEXT?",
	["[page]"] = "page:TEXT?",
	["[player]"] = "player:PLAYER?",
	["[player] [on|off]"] = "player:PLAYER?, on|off:CHOICE(on off)?",
	["[player] [team]"] = "player:PLAYER?, team:TEXT?",
	["command"] = "command:TEXT",
	["comment"] = "comment:TEXT",
	["dist"] = "dist:TEXT",
	["id"] = "id:TEXT",
	["image"] = "image:TEXT",
	["lua"] = "lua:TEXT",
	["map"] = "map:TEXT",
	["module"] = "module:TEXT",
	["msg"] = "msg:TEXT",
	["name"] = "name:TEXT",
	["name password"] = "name:TEXT*, password:TEXT*",
	["name password [caps...]"] = "name:TEXT*, password:TEXT*, caps:TEXT?*",
	["name password [otp]"] = "name:TEXT*, password:TEXT*, otp:TEXT?*",
	["noise"] = "noise:TEXT",
	["on|off"] = "on|off:CHOICE(on off)",
	["otp"] = "otp:TEXT*",
	["password"] = "password:TEXT*",
	["path"] = "path:TEXT",
	["path..."] = "path:TEXT",
	["pattern"] = "pattern:TEXT",
	["player"] = "player:PLAYER",
	["player caps..."] = "player:PLAYER, caps:TEXT",
	["player comment..."] = "player:PLAYER, comment:TEXT",
	["player duration comment badcaps..."] = "player:PLAYER, duration:TEXT, comment:TEXT, badcaps:TEXT",
	["player duration comment caps..."] = "player:PLAYER, duration:TEXT, comment:TEXT, caps:TEXT",
	["player duration comment..."] = "player:PLAYER, duration:TEXT, comment:TEXT",
	["player msg..."] = "player:PLAYER, msg:TEXT",
	["r g b"] = "r:TEXT, g:TEXT, b:TEXT",
	["range"] = "range:TEXT",
	["range comment..."] = "range:TEXT, comment:TEXT",
	["range duration comment badcaps..."] = "range:TEXT, duration:TEXT, comment:TEXT, badcaps:TEXT",
	["range duration comment caps..."] = "range:TEXT, duration:TEXT, comment:TEXT, caps:TEXT",
	["range duration comment..."] = "range:TEXT, duration:TEXT, comment:TEXT",
	["user"] = "user:TEXT",
	["user caps..."] = "user:TEXT, caps:TEXT",
	["user nick"] = "user:TEXT, nick:TEXT",
	["x y z"] = "x:TEXT, y:TEXT, z:TEXT",       -- /selmv, an offset
};
-- the commands that declare what their usage cannot say
local AXES = "CHOICE(+x -x +y -y +z -z)";
local PERM = "permission:CHOICE(ro rw rw:1 rw:2)";
local DECLARED = {
	marks = "position:BLOCK, next position:BLOCK?",
	pingmark = "position:POINT, reason:TEXT?",
	ups = "freq:CHOICE(60 30 20 15 12 10)?",
	-- a set asked of the running server: here English alone is installed
	lang = "language:CHOICE(auto en)?",
	reward = "name:TEXT?, target:POINT?",
	inv = "number or name:TEXT?, target:POINT?",
	hostage = "action:CHOICE(reset)?",
	selcpy = "times:TEXT?, direction:" .. AXES .. "?",
	reselcpy = "times:TEXT?, direction:" .. AXES .. "?",
	sel = "first corner:BLOCK?, other corner:BLOCK?",
	selstart = "corner:BLOCK?",
	selend = "corner:BLOCK?",
	here = "position:BLOCK?",
	chunk = "shape:CHOICE(box cylinder sphere circle rect), " .. PERM .. ", name:TEXT?",
	componentperm = PERM, chunkperm = PERM, defaultperm = PERM,
	selshape = "shape:CHOICE(box cube cylinderx cylindery cylinderz fn sphere)",
	selswiz = "x:" .. AXES .. ", y:" .. AXES .. ", z:" .. AXES,
};

local D = require "command_description";
local ALL, bare = {}, 0;
local unused = {};
for u in pairs(USAGE) do unused[u] = true; end
for n in pairs(DECLARED) do unused["/" .. n] = true; end

for _, f in ipairs(lines("grep -rl 'register_command(' '" .. TMP .. "/scripts' catalog --include='*.lua' | sort")) do
	local base = f:match("[^/]+$");
	local replaced = f:sub(1, #TMP) == TMP and io.open("catalog/overrides/" .. base);
	if (replaced) then
		replaced:close();
	else
		local ok, got, want = pcall(commands_of, f);
		if (not ok or #got ~= want) then
			check(false, f .. ": its commands are read", ok and (#got .. " of " .. want) or got);
			got = {};
		end
		for _, cmd in ipairs(got) do
			local name = type(cmd.name) == "table" and cmd.name[1] or cmd.name;
			local s = sig({params = D.params(cmd)});
			ALL[#ALL+1] = cmd;
			if (cmd.params ~= nil) then
				unused["/" .. name] = nil;
				eq(s, DECLARED[name], "/" .. name .. " declares its params");
			elseif (cmd.usage == nil) then
				bare = bare + 1;
				if (s ~= "") then check(false, "/" .. name .. " takes nothing", s); end
			else
				unused[cmd.usage] = nil;
				eq(s, USAGE[cmd.usage], "/" .. name .. " " .. cmd.usage);
			end
		end
	end
end
check(#ALL > 120 and bare > 30, "the whole tree was read", #ALL .. " commands, " .. bare .. " without arguments");
eq(next(unused), nil, "no expectation here is for a usage that is gone");

print("\n11. every command: told of exactly when it runs");
do
	-- /pingmark refuses in its own function, not in the chain
	local rights = {
		{"nothing", {}}, {"default", {"default"}},
		{"default, cmd:kick, no login", {"default", "cmd:kick"}},
		{"default, bans, no login", {"default", "bans"}},
		{"a login alone", {"login"}},
		{"a login, cmd:kick", {"default", "login", "cmd:kick"}},
		{"a guard's login", {"default", "login", "guard"}},
		{"a mod's login", {"default", "login", "mod"}},
		{"all, no login", {"default", "all"}},
		{"an admin's login", {"default", "login", "admin"}},
	};
	for _, r in ipairs(rights) do
		clear_caps(1);
		for _, c in ipairs(r[2]) do grant_cap(1, c); end
		local yes, wrong = 0, {};
		for _, cmd in ipairs(ALL) do
			local ran = runs(1, cmd);
			if (ran) then yes = yes + 1; end
			if (ran ~= (can_see_command(1, cmd) and true or false)) then
				wrong[#wrong+1] = type(cmd.name) == "table" and cmd.name[1] or cmd.name;
			end
		end
		eq(#wrong, 0, string.format("%s: %d of %d run, and are the ones told of", r[1], yes, #ALL)
			.. (#wrong > 0 and " -- not " .. table.concat(wrong, " ") or ""));
	end
end
do
	-- and all of them on the wire, to a client that refuses what is malformed
	local m = module_of(ALL, "all");
	clear_caps(0);
	for _, c in ipairs({"default", "login", "admin"}) do grant_cap(0, c); end
	register(m);
	logged = {};
	tick();
	eq(names(0), runnable(0), "an admin's client has every command of the tree");
	eq(#logged, 0, "none was left out", logged[1]);
	local size = 0;
	for _, p in ipairs(CLIENTS[0].packets) do size = size + #p.bytes; end
	print(string.format("       (%d names, %d bytes in %d packets)",
		select(2, names(0):gsub("%S+", "")), size, #CLIENTS[0].packets));
end

os.execute("rm -rf '" .. TMP .. "'");
print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures > 0 and 1 or 0);
