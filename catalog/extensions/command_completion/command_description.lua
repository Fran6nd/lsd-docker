-- command_description.lua -- What a command is called and what it takes
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- Pure Lua, no server API: lib_command_completion sends what this says of
-- a command, and dev/l10n.lua asks it for the param names to translate.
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
--     choices is the list, or a function giving it, for a set the script
--     knows only as it runs (the languages installed). The
--     name is English, translated by the script's locales/<lang>.po in
--     the "param" context.
--
--   usage    else, the text /help prints, read by parse_usage below. It
--     is enough for most commands; params is for what it cannot say, a
--     position above all: "x y z" may be a block, a point, or an offset.
local D = {};

-- The values of the protocol's Type field (command-completion.md "Types")
D.TYPES = {text = 0, player = 1, choice = 2, block = 3, point = 4, ray = 5};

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

-- The params of a command, declared or read from its usage, each complete:
-- {name=, type=, optional=, secret=, choices=}. Raises (level 0) on a
-- declaration that could not be sent.
function D.params(cmd)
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
			-- a set only the running server knows is asked for now
			local choices = p.choices;
			if (type(choices) == "function") then choices = choices(); end
			-- servers read these two differently (spec "Names")
			for _, c in ipairs(choices or {}) do
				if (string.find(c, "[\"\\]")) then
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

-- A command as a client is told of it, the one description of it: names
-- ({} when nothing typed reaches it), help and params. The help and the
-- params' names are the English the scripts are written in.
function D.describe(cmd, registry)
	return {names = names_of(cmd, registry), help = cmd.desc or "",
		params = D.params(cmd)};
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
