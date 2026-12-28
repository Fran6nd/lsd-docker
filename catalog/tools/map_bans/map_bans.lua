-- map_bans.lua -- A map that kills whoever spawns on it is banned
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- Some maps cannot be played here: a water map whose metadata says the
-- water hurts (water_damage) has every spawn in the water, and everybody
-- dies where they stand, again and again, until the map changes. Nobody
-- is there to see it on a server of bots, and whoever joins finds it so.
--
-- DETECTED from what happens, not from the map: a spawn KILLED BY THE
-- MAP is one hurt by the environment (KillTypeFall = 4: water_damage.lua
-- and fall_damage.lua both report it) within HURT_SECS of spawning -- it
-- spawned in what hurts -- and dead of it within map_bans_secs. A team
-- with map_bans_deaths such spawns since the map loaded, and NOBODY of
-- it who lived map_bans_secs past a spawn, cannot play the map: it is
-- banned, and the next map loaded. One survivor clears the team for the
-- map: water one can walk out of, a cliff by the spawn somebody jumps
-- off, a parkour fall are not the map killing everyone.
--
-- BANNED is for good: the names are kept in rw/banned_maps (a line a
-- map: its name, a tab, why), and a banned map is refused where every
-- map is loaded (load_map: the rotation, /va's map from the web, an
-- admin's /loadmap), the rotation's next taken instead. A map is banned
-- by its name; when every map tried is banned -- a rotation of one, or a
-- game on its one generated map (parkour, range: a new course under the
-- same name each time) -- the map is loaded all the same: a server with
-- a deadly map is better than one with none, and the log says so.
--
-- Commands (map_queue's cap, as /advance): /bannedmaps lists them,
-- /banmap [name] bans one (the map playing, with no name: and moves on),
-- /unbanmap <name> takes one back.
local mod = init_mod();
local sets = require "command_sets";

getcfg("map_bans_deaths", 6, "Spawns of one team killed by the map itself, with none surviving, before the map is banned.");
getcfg("map_bans_secs", 10, "Seconds past a spawn within which dying of the map counts, and past which the spawn survived.");
getcfg("map_bans_file", (os.getenv("LSD_DATA") or "/data") .. "/rw/banned_maps",
	"Where the banned maps are kept: a line a map, its name, a tab, why.");

-- hurt by the environment this soon after spawning: it spawned in it
local HURT_SECS = 3;
local ENVIRONMENT = 4;   -- KillTypeFall: fall_damage.lua, water_damage.lua

local banned_msg = {en = "%(map) kills whoever spawns on it: it is banned from this server. On to the next map."};
local none_msg = {en = "No map is banned."};
local now_banned_msg = {en = "%(map) is banned."};
local unbanned_msg = {en = "%(map) is no longer banned."};
local not_banned_msg = {en = "%(map) is not banned."};

--=============================== THE LIST ===========================--

-- a map as the list names it: no folder, no .vxl
local function key_of(name)
	if (type(name) ~= "string") then return nil; end
	local key = string.gsub(string.match(name, "([^/]*)$"), "%.vxl$", "");
	return key ~= "" and key or nil;
end

local banned = {};   -- key -> why

local function read_list()
	banned = {};
	local f = io.open(map_bans_file, "r");
	if (f == nil) then return; end
	for line in f:lines() do
		local key, why = string.match(line, "^([^\t]+)\t?(.*)$");
		if (key ~= nil) then banned[key] = why; end
	end
	f:close();
end

-- the banned maps, in order
local function banned_keys()
	local keys = {};
	for key in pairs(banned) do keys[#keys+1] = key; end
	table.sort(keys);
	return keys;
end

-- the list changed: the file, and what /unbanmap takes
local function write_list()
	if (command_completion_refresh ~= nil) then command_completion_refresh(); end
	local keys = banned_keys();
	local f = io.open(map_bans_file, "w");
	if (f == nil) then
		log("map_bans: cannot write %s: the bans last until the server stops", map_bans_file);
		return;
	end
	for _, key in ipairs(keys) do f:write(key, "\t", banned[key], "\n"); end
	f:close();
end

local function ban(key, why)
	banned[key] = (string.gsub(why, "[\t\n]", " "));
	write_list();
	log("map_bans: %s banned: %s", key, why);
end

local function unban(key)
	if (banned[key] == nil) then return false; end
	banned[key] = nil;
	write_list();
	log("map_bans: %s no longer banned", key);
	return true;
end

--=============================== LOADING ============================--

local current = nil;    -- the map playing, as the list names it
local loading = nil;
local refused = 0;      -- banned maps refused in a row

-- as many refusals in a row as the rotation has maps: every one of them
-- was tried
local function all_tried()
	return refused > (type(map_queue) == "table" and #map_queue or 1);
end

-- The one place a map is loaded from. A banned one: the rotation's next
-- instead -- which comes back here, so a run of banned maps is passed
-- over one by one.
--
-- From the xearly chain, before every other hook on load_map: a map
-- refused is one no script hears of -- map_meta would read its metadata
-- and tell the players its name, the masterlist would show it. (And not
-- mod.load_map: the core makes mod.after.load_map, below, the module's
-- load_map, over one written here.)
local rc = 0;
function mod.xearly.load_map(name)
	local key = key_of(name);
	if (key ~= nil and banned[key] ~= nil) then
		refused = refused + 1;
		if (not all_tried()) then
			log("map_bans: %s is banned (%s): the next map instead", key, banned[key]);
			advance_map();
			return rc;
		end
		log("map_bans: every map tried is banned: %s is loaded all the same", key);
	end
	refused = 0;
	loading = key;
	rc = mod.xearly.next.load_map(name);
	return rc;
end

--============================== DETECTION ===========================--

local spawned = {};     -- pid -> {t = when, hurt = by the map, at its spawn}
local died = {};        -- team -> spawns killed by the map
local survived = {};    -- team -> somebody lived past a spawn
local verdict = nil;    -- why the map playing is to be banned
local next_look = 0;

function mod.after.load_map()
	current, loading = loading, nil;
	spawned, died, survived, verdict = {}, {}, {}, nil;
end

function mod.after.spawn_player(pid)
	spawned[pid] = {t = get_time(), hurt = false};
end

function mod.damage_player(pid, hp, type, from)
	local s = spawned[pid];
	if (type == ENVIRONMENT and s ~= nil and get_time() - s.t <= HURT_SECS) then
		s.hurt = true;
	end
	return mod.next.damage_player(pid, hp, type, from);
end

function mod.after.kill(pid, type)
	local s = spawned[pid];
	spawned[pid] = nil;
	if (s == nil or verdict ~= nil or type ~= ENVIRONMENT or not s.hurt
	    or get_time() - s.t > map_bans_secs) then
		return;
	end
	local team = get_team(pid);
	died[team] = (died[team] or 0) + 1;
	if (died[team] >= map_bans_deaths and not survived[team]) then
		verdict = string.format("killed %d spawns of team %d, each within %d s, and nobody of it lived",
			died[team], team, map_bans_secs);
	end
end

function mod.after.tick()
	local now = get_time();
	-- the verdict is acted on here, not inside the kill it came from
	if (verdict ~= nil) then
		local why = verdict;
		verdict, died = nil, {};
		if (current == nil) then
			log("map_bans: a map with no name %s", why);
		else
			ban(current, why);
			l10n_send_chat(PID_BROADCAST, banned_msg, {map = current});
			advance_map();
		end
		return;
	end
	if (now < next_look) then return; end
	next_look = now + 1;
	for pid, s in pairs(spawned) do
		if (now - s.t > map_bans_secs) then
			spawned[pid] = nil;
			if (is_alive(pid)) then survived[get_team(pid)] = true; end
		end
	end
end

--============================== COMMANDS ============================--

local cmd = {name = "bannedmaps", caps = "map_queue", fakepid = true,
	desc = "List the maps banned from this server, and why."};
function cmd.func(pid, argv)
	cmd_assert(pid, cmd, #argv == 0);
	local keys = banned_keys();
	if (#keys == 0) then
		l10n_send_chat(pid, none_msg);
		return;
	end
	for _, key in ipairs(keys) do server_msg(pid, key .. ": " .. banned[key]); end
end
register_command(cmd, mod);

local cmd = {name = "banmap", caps = "map_queue", fakepid = true, usage = "[map]",
	params = {{name = "map", type = "choice", choices = sets.maps, optional = true}},
	desc = "Ban a map from this server: the one playing, with no name (and move on)."};
function cmd.func(pid, argv)
	cmd_assert(pid, cmd, #argv <= 1);
	local key = key_of(argv[1]) or current;
	cmd_assert(pid, cmd, key ~= nil);
	ban(key, "banned by " .. (is_fakepid ~= nil and is_fakepid(pid) and "the console" or get_name(pid)));
	l10n_send_chat(pid, now_banned_msg, {map = key});
	if (key == current) then advance_map(); end
end
register_command(cmd, mod);

local cmd = {name = "unbanmap", caps = "map_queue", fakepid = true, usage = "map",
	params = {{name = "map", type = "choice", choices = banned_keys}},
	desc = "Take a map off the banned ones."};
function cmd.func(pid, argv)
	cmd_assert(pid, cmd, #argv == 1);
	local key = key_of(argv[1]);
	cmd_assert(pid, cmd, key ~= nil);
	l10n_send_chat(pid, unban(key) and unbanned_msg or not_banned_msg, {map = key});
end
register_command(cmd, mod);

function mod.on_load()
	read_list();
	local n = 0;
	for _ in pairs(banned) do n = n + 1; end
	log("map_bans: %d map(s) banned", n);
end

return mod;
