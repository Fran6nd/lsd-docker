-- command_sets.lua -- The sets of values several commands take
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- What a command says it takes (`params`, docs/developing.md) names here
-- the sets more than one command shares; a set only one command has is
-- written with that command.
--
--   local sets = require "command_sets";
--   {name = "map", type = "choice", choices = sets.maps}
--
-- A list is the set. A function gives it as the server stands when it is
-- asked, sorted, and is what `choices` takes: nil when it cannot be told,
-- {} when there is nothing in it. They read globals only when called, so
-- a script may require this before what it describes is loaded.
local S = {};

S.on_off = {"on", "off"};

-- {value = true} as a sorted list
local function sorted(set)
	local list = {};
	for v in pairs(set) do list[#list+1] = v; end
	table.sort(list);
	return list;
end

-- The files of `dir` ending in `suffix`, without it; those `refused`, a
-- pattern, matches are left out. nil when the folder cannot be read.
function S.files(dir, suffix, refused)
	local set = {};
	local ok = pcall(function()
		for f in require("lfs").dir(dir) do
			local name = string.sub(f, 1, -#suffix - 1);
			if (name ~= "" and string.sub(f, -#suffix) == suffix
			    and not (refused and string.find(name, refused))) then
				set[name] = true;
			end
		end
	end);
	return ok and sorted(set) or nil;
end

-- The maps the core finds by name (load_map: maps/<name>.vxl), else the
-- rotation's
function S.maps()
	local list = S.files("maps", ".vxl");
	if (list ~= nil and #list > 0) then return list; end
	return type(map_queue) == "table" and map_queue or nil;
end

-- The commands `pid` is shown, each by its first name, where typing that
-- reaches it (handle_command looks it up in lower case)
function S.commands(pid)
	local set = {};
	for name, cmd in pairs(commands) do
		local first = type(cmd.name) == "table" and cmd.name[1] or cmd.name;
		if (name == first and string.find(name, "^[^/%s%u][^%s%u]*$")
		    and can_see_command(pid, cmd)) then
			set[name] = true;
		end
	end
	return sorted(set);
end

-- The modules loaded
function S.modules()
	local set = {};
	for _, m in ipairs(modules) do
		if (m.name ~= nil) then set[m.name] = true; end
	end
	return sorted(set);
end

-- The modules there are to load: the scripts that make one, not the
-- libraries beside them, nor the core they are loaded into. The folder is put together before the
-- server starts, so it is read once.
local installed = nil;
function S.installed_modules()
	if (installed == nil) then
		local set = {};
		for _, name in ipairs(S.files("scripts", ".lua") or {}) do
			local f = io.open("scripts/" .. name .. ".lua");
			if (f ~= nil) then
				local text = f:read("*a");
				if (name ~= "core" and (string.find(text, "\n[%w_ ]+ = init_mod%(%)")
				    or string.find(text, "\n[%w_ ]+ = PlayerEffect {"))) then
					set[name] = true;
				end
				f:close();
			end
		end
		installed = sorted(set);
	end
	return #installed > 0 and installed or nil;
end

-- The accounts (auth.lua)
function S.accounts()
	if (auth_accounts == nil) then return nil; end
	local set = {};
	for _, a in ipairs(auth_accounts()) do set[a.name] = true; end
	return sorted(set);
end

-- The capabilities the server knows of: the groups, what they are made
-- of, and what a command or one of its params asks for. "ban=1h", one
-- with a value, is not a name. Each command's own "cmd:<name>" is one
-- too, not listed: that is every command again.
function S.caps()
	local set = {};
	local function add(cap)
		if (type(cap) == "string" and not string.find(cap, "[=%s]")) then set[cap] = true; end
	end
	for group, members in pairs(cap_groups) do
		add(group);
		for _, cap in ipairs(members) do add(cap); end
	end
	for _, cmd in pairs(commands) do
		add(cmd.caps);
		for _, p in ipairs(cmd.params or {}) do add(p.caps); end
	end
	return sorted(set);
end

-- Of those, the ones that take something away ("badcap:mute"), as the
-- commands that write the "badcap:" themselves take them
function S.badcaps()
	local set = {};
	for _, cap in ipairs(S.caps()) do
		set[string.match(cap, "^badcap:(.+)$") or false] = true;
	end
	set[false] = nil;
	return sorted(set);
end

return S;
