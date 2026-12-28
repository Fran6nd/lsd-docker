-- lib_command_completion.lua -- The Command Completion protocol extension
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- Speaks aosprotocol's Command Completion extension (id 0x38, version 1):
-- each client is told the commands its player may run now, their help and
-- what each takes, so it can complete them as they are typed. It only
-- describes them: the line still arrives as chat, and commands.lua reads
-- and checks it as before.
--
-- WHAT A COMMAND IS TOLD AS is command_description's: its names, its desc,
-- and its params -- declared (cmd.params) or read from its usage. Here
-- they are put in the player's language and in bytes.
--
-- WHAT A PLAYER IS TOLD OF is what can_see_command answers yes to, the
-- question /help and the pie menu ask. Each module that can refuse a
-- command answers it with the same rule it refuses by: caps, auth
-- (patches/lsd 0005), the console-only check, teamplay's /pingmark. There
-- is no copy of any of them here; tests/command_completion_test.lua runs
-- every command and compares.
--
-- ONE WAY TO BE TOLD. For each player that negotiated, `sent` holds the
-- commands their client has, as the bytes they were sent in. Whatever may
-- change the list -- the negotiation, a cap, a module, a language, a set
-- of choices its script says has changed -- only
-- marks the player; the next tick works the list out once, however many
-- marks there were (a login grants its caps one by one), and sends the
-- difference. A tick with nobody marked costs one next().
--
-- API (globals):
--   command_completion_refresh([pid])   look again at the next tick, for a
--        script whose can_see_command answer changed by itself, that
--        registered a command later than its own load, or that owns a set
--        of choices (a param's `choices` function) which has changed
local mod = init_mod();
local chat_string = require "chat_string";
local D = require "command_description";

local EXT_ID = 0x38;
local EXT_VERSION = 1;

local PKT = 64 + EXT_ID;
local SUB_COMMANDS = 0; -- S->C [PKT][0][commands...]
local SUB_REMOVE = 1;   -- S->C [PKT][1][names...]
local SUB_CLEAR = 2;    -- S->C [PKT][2]

local FLAG_OPTIONAL = 1;
local FLAG_SECRET = 2;

-- The most one packet holds, cut between commands: 8 KiB, the size the
-- core itself sends a map in (send_map), so one every client takes.
local PACKET_MAX = 8192;

--============================ THE CODEC =============================--

local function str(s)
	local bytes, err = chat_string.encode(s);
	if (bytes == nil) then
		error(string.format("%q %s", tostring(s), err), 0);
	end
	return bytes;
end

-- A count and the strings it counts, as Names and Choices are
local function strings(list, what)
	if (#list < 1 or #list > 255) then
		error(#list .. " " .. what .. ", 1 to 255 fit", 0);
	end
	local out = {string.char(#list)};
	for _, s in ipairs(list) do out[#out+1] = str(s); end
	return table.concat(out);
end

-- A description (command_description's) in one language, as a Command
-- record. Raises (level 0) on what cannot be sent.
local function encode_command(d, lang)
	if (#d.params > 255) then
		error(#d.params .. " params, at most 255 fit", 0);
	end

	local out = {strings(d.names, "names"),
		str(l10n_get_str_lang(lang, {en = d.help, ctx = "command"})),
		string.char(#d.params)};

	for _, p in ipairs(d.params) do
		local msg = D.name_msg(p);
		out[#out+1] = string.char(D.TYPES[p.type],
			(p.optional and FLAG_OPTIONAL or 0) + (p.secret and FLAG_SECRET or 0));
		out[#out+1] = str(msg and l10n_get_str_lang(lang, msg) or p.name);
		if (p.choices ~= nil) then
			out[#out+1] = strings(p.choices, "choices");
		end
	end

	return table.concat(out);
end

-- Send records under one sub-packet, in as few packets as they fit in. A
-- record is never cut: one larger than PACKET_MAX goes alone.
local function send_records(pid, sub, records)
	local head = string.char(PKT, sub);
	local batch, size = {}, #head;

	for _, r in ipairs(records) do
		if (#batch > 0 and size + #r > PACKET_MAX) then
			send_packet(pid, head .. table.concat(batch));
			batch, size = {}, #head;
		end
		batch[#batch+1] = r;
		size = size + #r;
	end
	if (#batch > 0) then
		send_packet(pid, head .. table.concat(batch));
	end
end

--============================= THE LISTS ============================--

-- pid -> {first name -> Command record}: what that client has. nil for a
-- client that did not negotiate. No two of its commands share a name, as
-- a name has one command in commands.lua's table.
local sent = pid_connected_table();

-- pid -> true: to be looked at again at the next tick
local dirty = {};

local function mark(pid)
	if (sent[pid] ~= nil) then dirty[pid] = true; end
end

local function mark_all()
	for pid in pairs(sent) do dirty[pid] = true; end
end

-- Commands that could not be described or sent, each logged once
local bad = setmetatable({}, {__mode = "k"});

-- What `pid` should have now, as `sent` holds it
local function list_for(pid)
	local lang = l10n_get_lang(pid);
	local list, seen = {}, {};

	for _, cmd in pairs(commands) do
		if (not seen[cmd]) then
			seen[cmd] = true;
			local ok, err = pcall(function()
				local d = can_see_command(pid, cmd) and D.describe(cmd, commands, pid);
				if (d and #d.names > 0) then
					list[d.names[1]] = encode_command(d, lang);
				end
			end);
			if (not ok and not bad[cmd]) then
				bad[cmd] = true;
				log("lib_command_completion: /%s left out: %s",
					tostring(type(cmd.name) == "table" and cmd.name[1] or cmd.name),
					tostring(err));
			end
		end
	end

	return list;
end

local function sorted_keys(t)
	local keys = {};
	for k in pairs(t) do keys[#keys+1] = k; end
	table.sort(keys);
	return keys;
end

local function update(pid)
	local have = sent[pid];
	if (have == nil or ext_supported(pid, EXT_ID) == nil) then
		return;
	end

	local want = list_for(pid);
	local gone, new = {}, {};
	for _, name in ipairs(sorted_keys(have)) do
		if (want[name] == nil) then gone[#gone+1] = str(name); end
	end
	for _, name in ipairs(sorted_keys(want)) do
		if (want[name] ~= have[name]) then new[#new+1] = want[name]; end
	end

	-- the removals first: a name one of them had may be a new command's
	if (next(want) == nil and #gone > 0) then
		send_packet(pid, string.char(PKT, SUB_CLEAR));
	else
		send_records(pid, SUB_REMOVE, gone);
	end
	send_records(pid, SUB_COMMANDS, new);
	sent[pid] = want;
end

function mod.after.tick()
	if (next(dirty) == nil) then
		return;
	end
	local due = dirty;
	dirty = {};
	for pid in pairs(due) do update(pid); end
end

--========================= WHAT CHANGES THEM ========================--

-- Negotiated: a client's commands start empty.
local function on_ready(pid)
	sent[pid] = {};
	mark(pid);
end

-- Rights.
mod.after.on_cap_grant = mark;
mod.after.on_cap_drop = mark;

-- The registry: a module registers its commands as it loads, and
-- commands.lua takes them out as it is unloaded. A module may also answer
-- can_see_command, so any of them counts.
mod.after.register = mark_all;
mod.after.unregister = mark_all;

-- The language: the client's locale, the version it is gated on
-- (l10n_clients), and /lang. "Commands sent before the locale arrives are
-- sent again after it": those whose words differ in it.
mod.after.on_version = mark;
mod.after.on_version_ext = mark;
mod.after.l10n_lang_changed = mark;

function command_completion_refresh(pid)
	if (pid ~= nil) then mark(pid); else mark_all(); end
end

--============================= INTAKE ===============================--

-- "Server to client only; a server that receives one drops it." Claimed,
-- as the core would log each as an unknown packet; 0 hands it to
-- on_sane_packet, which has no case for it.
function mod.on_any_packet(pid, data)
	if (string.byte(data, 1) == PKT) then
		return 0;
	end
	return mod.next.on_any_packet(pid, data);
end

--============================ LIFECYCLE =============================--

function mod.on_load()
	if (ext_register == nil) then
		error("lib_command_completion needs lib_ext loaded first "
			.."(its script pulls lib_ext in; check with: lsdctl status)", 0);
	end
	ext_register("lib_command_completion", EXT_ID, EXT_VERSION, on_ready,
		"Command Completion");
end

-- Nothing will keep the lists true any more, so they are taken back; a new
-- copy of this module starts from empty ones, as at a negotiation.
function mod.on_unload()
	for pid in pairs(sent) do
		send_packet(pid, string.char(PKT, SUB_CLEAR));
	end
	if (ext_unregister ~= nil) then
		ext_unregister(EXT_ID);
	end
	command_completion_refresh = nil;
end

return mod;
