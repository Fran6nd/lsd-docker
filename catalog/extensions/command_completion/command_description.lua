-- command_description.lua -- What a command is called and what it takes
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- lib_command_completion sends what this says of a command, and
-- dev/l10n.lua, with no server around, asks it for the param names to
-- translate: only a param's `caps` and `choices` reach the server.
--
-- A command registered with commands.lua says what it takes in one of two
-- ways:
--
--   params   explicit, a list in the order they are typed:
--
--     params = {
--         {name = "corner", type = "block"},
--         {name = "shape", type = "choice", choices = {"box", "sphere"}},
--         {name = "why", optional = true},
--     }
--
--     type is text (the default), player, choice, block (x y z), point
--     (x y z) or ray (x y z dx dy dz); optional and secret are flags.
--     An optional param before a secret one is told as secret too.
--     The name is English, translated by the script's locales/<lang>.po
--     in the "param" context. The sets commands share are
--     catalog/core/command_sets.lua's.
--
--     choices is the list, or a function(pid) giving it, for a set known
--     only as the server runs (the languages installed) or that is the
--     player's own (what he holds). It answers nil when it cannot tell,
--     and such a param is text, as is one with more than MAX_CHOICES. An
--     empty set is a param nothing can be given to: it is not told, nor
--     are those after it.
--
--     caps is the capability a param needs when its command does not
--     (/kill is everybody's, /kill <player> an admin's): it is told, with
--     those after it, only to who has it.
--
--   usage    else, the text /help prints, read by parse_usage below. It
--     is enough for most commands; params is for what it cannot say, a
--     position above all: "x y z" may be a block, a point, or an offset.
local chat_string = require "chat_string";
local D = {};

-- The values of the protocol's Type field (command-completion.md "Types")
D.TYPES = {text = 0, player = 1, choice = 2, block = 3, point = 4, ray = 5};

-- The most values a choice from a function is told with; past it the param
-- is text. At a map's or an account's usual length (under 40 bytes) that
-- many still fit one 8 KiB packet.
D.MAX_CHOICES = 200;

-- The words of a usage that say more than "some text". Each of the first
-- is read with get_arg_pid by every command that has it.
local PLAYER_WORDS = {player = true, moveplayer = true, toplayer = true};
local SECRET_WORDS = {password = true, otp = true};

--============================ USAGE TEXTS ===========================--

-- One usage text into params, in the grammar commands already write it:
--
--   word            one argument, called that; a player when the word is
--                   one of PLAYER_WORDS, secret when of SECRET_WORDS
--   [ ... ]         what is inside is optional; brackets nest
--   a|b             literals to choose from: a choice of them
--   <word>, <a|b>   a placeholder: text, never a literal; <x y z> is
--                   three. A choice with a placeholder among its literals
--                   (<code>|auto) is not a fixed set, so it is text too
--   word...         the rest of the line: the last argument, text. A
--                   "..." on its own repeats what is before it, which the
--                   protocol cannot say, and is dropped
--
-- A coordinate stays text: the usage does not say what it is of.
function D.parse_usage(usage)
	local params, depth, at = {}, 0, 1;

	local function add(name, choices)
		params[#params+1] = {
			name = name,
			type = choices and "choice" or PLAYER_WORDS[name] and "player" or "text",
			choices = choices,
			optional = depth > 0,
			secret = SECRET_WORDS[name] or false,
		};
	end

	while (at <= #usage) do
		local c = string.sub(usage, at, at);
		if (string.find(c, "[%s%[%]]")) then
			depth = depth + (c == "[" and 1 or c == "]" and -1 or 0);
			at = at + 1;
		else
			-- a word; one <...> in it is whole, spaces and all
			local from = at;
			while (at <= #usage and not string.find(usage, "^[%s%[%]]", at)) do
				local _, close = string.find(usage, "^<[^>]*>", at);
				at = (close or at) + 1;
			end
			local word = string.gsub(string.sub(usage, from, at - 1), "%.%.%.$", "");
			local open = string.find(word, "<", 1, true);
			local text = string.gsub(word, "[<>]", "");

			if (not open and string.find(word, "|", 1, true)) then
				local choices = {};
				for x in string.gmatch(word, "[^|]+") do choices[#choices+1] = x; end
				add(word, choices);
			else
				for x in string.gmatch(text, "%S+") do add(x); end
			end
		end
	end

	return params;
end

--============================ DESCRIPTIONS ==========================--

-- Every param after an optional one is optional too, and arguments are
-- positional (spec "Param"): "[from] to" takes one argument or two, so it
-- is the first that is always there, whichever is written in brackets.
local function required_first(params)
	local required = 0;
	for _, p in ipairs(params) do
		if (not p.optional) then required = required + 1; end
	end
	for i, p in ipairs(params) do p.optional = i > required; end
end

-- servers read these two differently (spec "Names")
local UNSENDABLE = "[\"\\]";

-- What a param's function says it takes for this player: a list, or nil
-- for text. The values are names from outside (files, accounts, teams):
-- one that cannot be sent is left out, and may still be typed.
local function choices_now(p, pid)
	local set = p.choices(pid);
	if (set == nil) then return nil; end
	local list = {};
	for _, c in ipairs(set) do
		if (c ~= "" and chat_string.encode(c) and not string.find(c, UNSENDABLE)) then
			list[#list+1] = c;
		end
	end
	return #list <= D.MAX_CHOICES and list or nil;
end

-- The params of a command as they are for `pid`, declared or read from its
-- usage, each complete: {name=, type=, optional=, secret=, choices=}.
-- Raises (level 0) on a declaration that could not be sent.
function D.params(cmd, pid)
	local params = {};

	if (cmd.params == nil) then
		params = D.parse_usage(cmd.usage or "");
	else
		for i, p in ipairs(cmd.params) do
			local kind = p.type or "text";
			if (type(p.name) ~= "string") then
				error("param " .. i .. " has no name", 0);
			end
			if (D.TYPES[kind] == nil) then
				error(string.format("param %s: no type %q", p.name, tostring(kind)), 0);
			end
			if ((kind == "choice") ~= (p.choices ~= nil)) then
				error("param " .. p.name .. ": choices go with type = \"choice\"", 0);
			end
			if (p.caps ~= nil and not has_cap(pid, p.caps)) then break; end
			local choices = p.choices;
			if (type(choices) == "function") then
				choices = choices_now(p, pid);
				if (choices == nil) then kind = "text"; end
				if (choices ~= nil and #choices == 0) then break; end
			end
			for _, c in ipairs(choices or {}) do
				if (string.find(c, UNSENDABLE)) then
					error(string.format("param %s: %q cannot be a choice", p.name, c), 0);
				end
			end
			params[i] = {name = p.name, type = kind, choices = choices,
				optional = p.optional or false, secret = p.secret or false};
		end
	end

	required_first(params);
	-- the log keeps none of a sensitive command's arguments (commands.lua);
	-- a client is told the same
	if (cmd.sensitive) then
		for _, p in ipairs(params) do p.secret = true; end
	end
	-- a secret does not follow an optional param that is not one (spec
	-- "Param"): left out, it would have the secret typed in its place
	for i = #params, 2, -1 do
		if (params[i].secret and params[i-1].optional) then
			params[i-1].secret = true;
		end
	end
	return params;
end

-- The names a command answers to in `registry` (commands.lua's table),
-- its first name first. Not always all it was registered with: a later
-- command may have taken one, and handle_command looks a name up in lower
-- case, so one with a capital is never found.
local function names_of(cmd, registry)
	local names = {};
	for _, n in ipairs(type(cmd.name) == "table" and cmd.name or {cmd.name}) do
		if (registry[n] == cmd and n == string.lower(n)
		    and string.find(n, "^[^/%s][^%s]*$")) then
			names[#names+1] = n;
		end
	end
	return names;
end

-- A command as the client of `pid` is told of it, the one description of
-- it: names ({} when nothing typed reaches it), help and params. The help
-- and the params' names are the English the scripts are written in.
function D.describe(cmd, registry, pid)
	return {names = names_of(cmd, registry), help = cmd.desc or "",
		params = D.params(cmd, pid)};
end

-- The lib_l10n message of a param's name, in the "param" context. A
-- choice read from a usage is called by its literals, "on|off", which are
-- never translated: nil.
function D.name_msg(param)
	if (param.choices ~= nil and param.name == table.concat(param.choices, "|")) then
		return nil;
	end
	return {en = param.name, ctx = "param"};
end

return D;
