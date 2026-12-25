-- lib_block_filter.lua -- The one question every edit of the map answers
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- A gamemode that keeps something standing -- babel's platform and tower
-- areas, a map's doors, the range's start wall, a course nobody may
-- build on -- says so ONCE, by answering one question:
--
--   function mod.may_edit_block(who, pos, type)
--       if (<pos is mine to guard>) then return false; end
--       local below = mod.next.may_edit_block;
--       return below == nil or below(who, pos, type);
--   end
--
--        who    the player the edit is for: a player's own action, a
--               bot's, an effect's owner's -- or nil, for the world's
--               own (the_fall) and for a script's
--        pos    one block {x, y, z}
--        type   0: that block would be built; 1: it would be taken
--
-- and the answer holds for everything that edits blocks, because it is
-- asked where they all meet, the three engine calls every edit ends in:
--
--   block_action_rm   every removal: a player's spade or gun, a grenade's
--                     crater, lib_bulk_destroy, a rocket's, a railgun's
--   block_action      every build (type 0)
--   block_line        every line of blocks
--
-- Asked per block: a spade's three and a grenade's 27 are each asked, and
-- when some are refused the rest are still taken, one by one, so a crater
-- beside a platform takes the ground and leaves the platform. Air is
-- never asked about, so a blast's cost is the solid blocks it reaches.
--
-- WHO. A player's own action carries its pid (the engine's `from`). What
-- the server does under the anonymous pid -- everything else -- says
-- whom it is for:
--
--   edit_as(who, fn, ...)    runs fn with its edits for `who` (a pid, or
--                            nil for the world): an effect's blast for
--                            its owner, a bot's dig for the bot. Without
--                            it, an anonymous edit is a script's: nobody's.
--   server_edit(fn, ...)     runs fn as the server rebuilding its own
--                            structures -- a door drawn, the range's wall
--                            raised -- which is not asked at all. Only
--                            the structure's owner has any business
--                            calling it.
--
-- tests/catalog_test.lua refuses an effect or a bot that edits blocks
-- without going through one of the two.
--
-- WHO BUILT IT. Every block standing that a player built -- a person or a
-- bot, by hand or in a line -- is his team's, and
--
--   block_team(x, y, z)      the team that built that block, or nil: the
--                            map's own, one the world or a script put
--                            (server_edit, an anonymous build), or air
--   built_each(fn)           fn(x, y, z, team) for every block standing
--                            that a player built (what lib_botlink tells
--                            an engine that attaches late)
--
-- says so. Every block that comes to be solid comes to be so here (main.c:
-- block_action's build and block_line are the only two that create one, and
-- a map loaded starts the record again), so what it answers is the latest
-- build of that voxel: one that fell and was put again by the world reads as
-- nobody's. A bot's rounds wear no block of its own team's (lib_bot).
-- The record is a table entry a block built (some 40 bytes), kept until the
-- next map.
--
-- WHO TOOK THE GROUND FROM UNDER WHOM. A player who was standing on
-- blocks before a removal and on none after it -- the block itself, or
-- what fell with it, since the core culls inside the same call -- was
-- dropped by whoever the removal was for. If the landing of that fall
-- kills him, the kill is that player's: the core's fall kill (type 4, by
-- the victim) goes on as a kill by him, of the type of what took the
-- block -- a grenade's, a spade's (melee), a gun's (weapon; an effect's
-- too) -- because a client credits nobody for a fall, whoever the packet
-- names. A team-mate's is a team kill. His own digging, the world's and
-- a script's are nobody's: a fall. Once he has landed alive it is over.
local mod = init_mod();

local NOBODY = false;       -- `actor` for the world and for scripts
local actor = NOBODY;       -- whom the anonymous pid's edits are for now
local serving = 0;          -- how deep in server_edit

function mod.impl.may_edit_block(who, pos, type)
	return true;
end

-- fn(...) with the context undone whether it returns or raises
local function finish(undo, ok, ...)
	undo();
	if (not ok) then
		error((...), 0);
	end
	return ...;
end

function mod.impl.edit_as(who, fn, ...)
	local before = actor;
	actor = who == nil and NOBODY or who;
	return finish(function() actor = before; end, pcall(fn, ...));
end

function mod.impl.server_edit(fn, ...)
	serving = serving + 1;
	return finish(function() serving = serving - 1; end, pcall(fn, ...));
end

-- Whom an edit by `from` is for, as may_edit_block takes it: nothing to
-- ask for the server's own, else true and the player (nil: nobody).
local function judge(from)
	if (serving > 0) then
		return false;
	end
	if (from == get_anon_pid()) then
		return true, actor ~= NOBODY and actor or nil;
	end
	return true, from;
end

local function may(who, x, y, z, type)
	return may_edit_block(who, {x = x, y = y, z = z}, type);
end

--========================== WHAT AN ACTION TAKES ========================--
-- The blocks main.c's block_action_rm takes for each type: those that are
-- solid now, which is all a removal is about.

local function take(cells, x, y, z)
	if (x >= 0 and x < 512 and y >= 0 and y < 512 and z >= 0 and z < 64
	    and is_solid({x = x, y = y, z = z})) then
		cells[#cells+1] = {x = x, y = y, z = z};
	end
end

local function footprint(pos, type)
	local cells = {};
	local x, y, z = pos.x, pos.y, pos.z;
	if (type == 1) then
		take(cells, x, y, z);
	elseif (type == 2) then
		if (z < 62) then take(cells, x, y, z); end
		if (z < 61) then take(cells, x, y, z + 1); end
		if (z > 0) then take(cells, x, y, z - 1); end
	elseif (type == 3) then
		for dz = -1, 1 do
			for dy = -1, 1 do
				for dx = -1, 1 do
					if (z + dz < 62) then take(cells, x + dx, y + dy, z + dz); end
				end
			end
		end
	end
	return cells;
end

--============================== WHO BUILT IT ============================--

local built = {};           -- voxel -> the team that built it last

local function in_map(x, y, z)
	return x >= 0 and x < 512 and y >= 0 and y < 512 and z >= 0 and z < 64;
end

local function key(x, y, z)
	return x + 512 * y + 262144 * z;
end

-- the team a build by `from` is for: a player's; nil for the server's own,
-- the world's and a script's
local function builder_team(from)
	local asked, who = judge(from);
	if (not asked or who == nil) then
		return nil;
	end
	return get_team(who);
end

function mod.impl.block_team(x, y, z)
	if (not in_map(x, y, z) or not is_solid({x = x, y = y, z = z})) then
		return nil;
	end
	return built[key(x, y, z)];
end

-- every block standing that a player built: fn(x, y, z, team), in no order
function mod.impl.built_each(fn)
	for k, team in pairs(built) do
		local x, y, z = k % 512, math.floor(k / 512) % 512, math.floor(k / 262144);
		if (is_solid({x = x, y = y, z = z})) then
			fn(x, y, z, team);
		end
	end
end

local forget_falls;         -- below

function mod.after.load_map()
	built = {};
	forget_falls();
end

function mod.on_unload()
	built = {};
	forget_falls();
end

--==================== WHO TOOK THE GROUND FROM UNDER WHOM ===============--

local bit = require("bit");
local KILL_WEAPON, KILL_MELEE, KILL_GRENADE, KILL_FALL = 0, 2, 3, 4;
local TOOL_GUN, KEY_CROUCH = 2, 32;
local HALF = 0.45;          -- half a body's width (demoncore)
local FEET, FEET_CROUCHED = 2.25, 1.35;  -- a body's feet under its position
local NEVER_FELL = 30;      -- ticks after which one who did not fall was not dropped

local tick_n = 0;
local standing = nil;       -- pid -> the blocks under its feet, as this tick began; nil: not looked yet
local last = nil;           -- {who=, ktype=}: whom the removal now being made is for
local dropped = {};         -- victim -> {by=, ktype=, at=, air=, landed=}

forget_falls = function()
	standing, last, dropped = nil, nil, {};
end

-- the solid blocks under a standing player's feet; nil for one in the
-- air or on none (wading on the sea's floor is on z 62's)
local function footing(pid)
	if (not is_alive(pid) or is_airborne(pid)) then
		return nil;
	end
	local pos = get_position(pid);
	local crouched = bit.band(get_inputs(pid) or 0, KEY_CROUCH) ~= 0;
	local z = math.floor(pos.z + (crouched and FEET_CROUCHED or FEET) + 0.05);
	local cells, seen = {}, {};
	for dx = -1, 1, 2 do
		for dy = -1, 1, 2 do
			local x, y = math.floor(pos.x + dx * HALF), math.floor(pos.y + dy * HALF);
			local c = {x = x, y = y, z = z};
			if (not seen[x + 512 * y] and x >= 0 and x < 512 and y >= 0 and y < 512
			    and z >= 0 and z < 62 and is_solid(c)) then
				seen[x + 512 * y] = true;
				cells[#cells+1] = c;
			end
		end
	end
	return #cells > 0 and cells or nil;
end

-- After blocks went, for `last.who`: whoever stood on some and stands on
-- none now is dropped by him. Looked at once a tick, at its first
-- removal: where everybody stood is where they stood as the tick began.
local function drop()
	if (last == nil or standing == nil) then return; end
	for pid, cells in pairs(standing) do
		if (pid ~= last.who) then
			local left = false;
			for i = 1, #cells do
				if (is_solid(cells[i])) then left = true; break; end
			end
			if (not left) then
				dropped[pid] = {by = last.who, ktype = last.ktype, at = tick_n};
				standing[pid] = nil;
			end
		end
	end
end

-- a removal for somebody is about to be made: where everybody stands,
-- if not looked at yet this tick, and what a kill by it would be
local function removing(who, type, from)
	if (who == nil) then
		last = nil;
		return;
	end
	if (standing == nil) then
		standing = {};
		for i in piditer(PID_BROADCAST) do
			standing[i] = footing(i);
		end
	end
	local ktype = type == 3 and KILL_GRENADE or type == 2 and KILL_MELEE
		or (from ~= get_anon_pid() and get_tool(from) ~= TOOL_GUN) and KILL_MELEE or KILL_WEAPON;
	last = {who = who, ktype = ktype};
end

function mod.before.tick()
	tick_n = tick_n + 1;
	standing, last = nil, nil;
	-- a fall is over a tick after its landing (the tick of the landing
	-- is the fall damage's, wherever its hook stands in the chain)
	for pid, d in pairs(dropped) do
		if (not is_connected(pid) or not is_alive(pid)) then
			dropped[pid] = nil;
		elseif (is_airborne(pid)) then
			d.air = true;
		elseif (d.landed or (not d.air and tick_n - d.at > NEVER_FELL)) then
			dropped[pid] = nil;
		elseif (d.air) then
			d.landed = true;
		end
	end
end

-- xearly: every other module hears of the kill as it goes on from here
function mod.xearly.kill(pid, ktype, killer)
	local d = dropped[pid];
	dropped[pid] = nil;
	if (d ~= nil and ktype == KILL_FALL and killer == pid and is_connected(d.by)) then
		return mod.xearly.next.kill(pid, d.ktype, d.by);
	end
	return mod.xearly.next.kill(pid, ktype, killer);
end

function mod.early.block_action_cull(pos, mask)
	local r = mod.early.next.block_action_cull(pos, mask);
	drop();
	return r;
end

--================================= HOOKS ================================--

local function remove(pos, type, from)
	local asked, who = judge(from);
	if (not asked or type == 0) then
		last = nil;
		return mod.early.next.block_action_rm(pos, type, from);
	end
	removing(who, type, from);

	local cells = footprint(pos, type);
	local yes = {};
	for i = 1, #cells do
		local c = cells[i];
		if (may(who, c.x, c.y, c.z, 1)) then
			yes[#yes+1] = c;
		end
	end

	if (#yes == #cells) then
		return mod.early.next.block_action_rm(pos, type, from);
	end
	-- some refused: the rest are taken one by one, each with its cull
	for i = 1, #yes do
		local mask = mod.early.next.block_action_rm(yes[i], 1, from);
		if (mask ~= 0) then
			block_action_cull(yes[i], mask);
		end
	end
	return 0;
end

function mod.early.block_action_rm(pos, type, from)
	local mask = remove(pos, type, from);
	drop();
	return mask;
end

function mod.early.block_action(pos, type, from)
	if (type ~= 0) then
		return mod.early.next.block_action(pos, type, from);
	end
	local asked, who = judge(from);
	if (asked and not may(who, pos.x, pos.y, pos.z, 0)) then
		return;
	end
	local x, y, z = pos.x, pos.y, pos.z;
	local was = not in_map(x, y, z) or is_solid(pos);
	local r = mod.early.next.block_action(pos, type, from);
	if (not was and is_solid(pos)) then
		built[key(x, y, z)] = builder_team(from);
	end
	return r;
end

function mod.early.block_line(start, stop, from)
	local asked, who = judge(from);
	local air = {};
	for p in iter_block_line(start, stop) do
		-- a half-drawn line is worse than none
		if (asked and not may(who, p.x, p.y, p.z, 0)) then
			return;
		end
		if (in_map(p.x, p.y, p.z) and not is_solid(p)) then
			air[#air+1] = {x = p.x, y = p.y, z = p.z};
		end
	end
	local r = mod.early.next.block_line(start, stop, from);
	local team = builder_team(from);
	for i = 1, #air do
		local p = air[i];
		if (is_solid(p)) then
			built[key(p.x, p.y, p.z)] = team;
		end
	end
	return r;
end

return mod;
