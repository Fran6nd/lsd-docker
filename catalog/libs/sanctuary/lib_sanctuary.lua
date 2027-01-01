-- lib_sanctuary.lua -- A safe place for one team, that another is kept out of
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- For a gamemode, which has it laid as its map loads, from its own
-- mod.late.before.finish_map_load (the tents are then where the modes below
-- and the map's own data put them, and neither the clients nor the bot engine
-- have been given the map):
--
--   sanctuary.lay(rules) -> the place      and from then on it is kept, until
--                           the next one laid, or:
--   sanctuary.lift()        no sanctuary any more: for the mode's on_unload.
--                           The blocks stay as they are, a bridge's too
--
--   the rules, all of them numbers:
--     safe      the team whose place it is, where its tent stands
--     shut      the team kept out of it
--     size      blocks across of it: 6 at least, to hold the tent
--     margin    blocks kept clear round it
--     acid      health a second lost in the map's water; 0: plain water
--
--   the place, to be read and not written:
--     x, y      its middle, a corner of four blocks
--     r, clear  the radius of it, and of the clearing round it
--     acid      does the water of this map hurt
--     land      where one walks to from it and back: a list of {x, y, z, d},
--               z the floor's block, d how far from the middle, the nearest
--               first; one column in LAND_GRID each way, none of the clearing
--               or in the water. As the map was when it was laid
--
--   sanctuary.holds(pos)    is it in the sanctuary, at whatever height
--   sanctuary.clears(pos)   is it in the clearing, or in the sanctuary
--   sanctuary.burn()        once a second, for as long as the mode plays: who
--                           of the team shut out is in it loses BURN health
--
-- What a mode's settings are called and what its players are told is the
-- mode's: this has no setting and no message of its own.
--
-- THE SANCTUARY is a disc where the safe team's tent was, at the foot of the
-- map (FLOOR: no player digs there). Everything over it and `margin` blocks
-- round it is taken away, up to the sky: THE CLEARING, with a way out cut on
-- each of its four sides. The clearing is THE WATER, a ring of the map's sea
-- all round the disc, and a dry SHORE round that.
--
-- THE BRIDGES carry the ways out on over the water, a deck each, five blocks
-- wide, with one block of air between it and the water. So it is a block over
-- the floors it joins, which a man walks up and down without a jump; it rests
-- on them with a row at each end. Nobody builds or digs on one, nor over it.
--
-- They are CLOSED: but for its ends, a bridge is not there. One of the safe
-- team who steps on an end opens it (`opens`, the one place that says who
-- does), and it is there until KEEP_OPEN seconds after the last of them has
-- left it. One shut out opens none, and crosses one that is open. Its span is
-- laid ONE BLOCK A TICK, sixty a second, from the end it was opened at: twelve
-- rows of it a second, ahead of who runs on it. It is taken a block a tick
-- too, the last laid first, so that what is left always holds on to that end;
-- no block is taken from under anybody, nor from under an intel, which would
-- fall in the water, and none laid where somebody is: it waits.
--
-- WHO IS IN IT. Nothing hurts one of the safe team who is in the disc, at
-- whatever height, and he always spawns there. One of the team shut out may
-- neither build nor dig in the clearing, and burns in the disc. The safe team
-- builds in the disc, but where the tent stands, so that there is always room
-- to spawn; in the ring round it nobody does. It gives nothing by itself,
-- neither rounds nor health, not at the tent either.
--
-- THE BOT ENGINE is told it (lib_botlink) as a zone with no entry for the team
-- shut out: they go round it, and who is in it is nobody to them. The water is
-- no part of it: they wade there as anybody. The four ways out are told as
-- places of a tree, `@gate1` to `@gate4`. And the bridges are told as open
-- (botlink_stands), which they are to who walks on one: told that they are
-- not there, no bot finds a way out or home.
--
-- THE ACID. All the water of the map, round the sanctuary or not, is acid
-- green and hurts both teams: the map's own water_damage, set until the place
-- is lifted, so that water_damage.lua takes it and the engine is told
-- (lib_botlink). Where the dry land is too small for a game, the water is let
-- be (pour_water).
local mod = init_mod();
require "lib_bulk_destroy";
local bit = require("bit");

local EYE = 2.251;           -- a standing man's eye over his floor
local MAP_SIZE = 512;
local SEA = 63;

-- the sanctuary of this map (above), with its rules' safe and shut; nil: none
local home = nil;

-- is the column in the disc of that radius round the middle
local function in_disc(x, y, r)
	return (math.floor(x) + 0.5 - home.x)^2 + (math.floor(y) + 0.5 - home.y)^2 <= r * r;
end

-- every height of its columns: who stands on what they built in it is in it
local function holds(pos)
	return home ~= nil and in_disc(pos.x, pos.y, home.r);
end

local FLOOR = 62;            -- the sanctuary's: the lowest a man stands on dry and builds on, and no player digs
local BODY = 3;              -- blocks of air a standing man needs over his floor
local SHORE = 2;             -- blocks of the clearing's edge that stay dry: out of the water a man climbs no higher than FLOOR
local WAY_HALF = 2;          -- a way out is so many blocks wide each side of its middle one
local DECK = FLOOR - 1;      -- a bridge's blocks: a block of air under them, then the water
local WAY_IN = 3;            -- it begins so many blocks inside the clearing, whose edge is round
local WAYS = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};   -- toward which it goes, dx, dy
local GATE_OFF = 8;          -- blocks out of the clearing its gate is
local BURN = 25;             -- health one shut out loses a second in it
local KILL_FALL = 4;         -- KillType, protocol.h: what the map does to a player
local SAFE_COLOR = {r = 214, g = 224, b = 232};    -- the sanctuary's floor
local WATER_COLOR = {r = 44, g = 92, b = 120};     -- the bottom's under the water: a client draws the water in it
local ACID_COLOR = {r = 110, g = 220, b = 30};
local SHORE_COLOR = {r = 194, g = 178, b = 128};
local BRIDGE_COLOR = {r = 120, g = 82, b = 48};
local KEEP_OPEN = 5;         -- seconds a bridge stays after the last who may open it has left it
local KEY_CROUCH = 32;
local FEET, FEET_CROUCHED = 2.25, 1.35;             -- a body's feet under its position
local HALF_BODY = 0.45;
local JUMP = 3;              -- he is still over a bridge so high up

-- is the column in the water round the sanctuary: not on the shore at the
-- clearing's edge
local function is_wet(x, y)
	return in_disc(x, y, home.clear - SHORE) and not in_disc(x, y, home.r);
end

-- the column `out` blocks from the middle toward a way, the first 1, and
-- `side` beside the way's own line
local function on_way(way, out, side)
	local dx, dy = way[1], way[2];
	return dx ~= 0 and (dx > 0 and home.x + out - 1 or home.x - out) or home.x + side,
		dy ~= 0 and (dy > 0 and home.y + out - 1 or home.y - out) or home.y + side;
end

local function each_column(r, fn)
	for x = math.floor(home.x - r), math.ceil(home.x + r) do
		for y = math.floor(home.y - r), math.ceil(home.y + r) do
			if (in_disc(x, y, r)) then fn(x, y); end
		end
	end
end

-- everything over that floor, from the sky down; how many blocks
local function open_column(x, y, floor)
	local n = 0;
	local z = get_floor({x = x, y = y, z = 0});          -- itself, or the first block under it
	while (z < floor) do
		bdestroy_block_action({x = x, y = y, z = z}, 1);
		n = n + 1;
		z = get_floor({x = x, y = y, z = z});
	end
	return n;
end

-- the top of the ground, of what goes down unbroken to the map's bottom: a
-- tree or a bridge over it is none
local function ground_top(x, y)
	local z = SEA;
	while (z > 0 and is_solid({x = x, y = y, z = z - 1})) do z = z - 1; end
	return z;
end

-- A WAY OUT: a slope a man walks up, a block higher each
-- block out, open to the sky, until it comes out on the ground.
local function cut_way(way)
	local n = 0;
	for step = 1 - WAY_IN, FLOOR do
		local floor = FLOOR - math.max(0, step);
		local out = math.ceil(home.clear) + step;
		local row, buried = {}, false;
		for side = -WAY_HALF, WAY_HALF do
			local x, y = on_way(way, out, side);
			if (x < 0 or y < 0 or x >= MAP_SIZE or y >= MAP_SIZE) then return n; end
			row[#row + 1] = {x, y};
			buried = buried or ground_top(x, y) < floor;
		end
		if (step > 0 and not buried) then return n; end
		for _, c in ipairs(row) do n = n + open_column(c[1], c[2], floor); end
	end
	return n;
end

-- the clearing's floor at z where is_there(x, y) says, laid if there is none
local function lay_floor(z, color, is_there)
	local anon = get_anon_pid();
	set_block_color(anon, color);
	each_column(home.clear, function(x, y)
		if (is_there(x, y)) then block_action({x = x, y = y, z = z}, 0, anon); end
	end);
end

-- A BRIDGE of this place, nil where no water is in the way:
--
--   blocks      all of it, {x, y, z} in order, row after row from the
--               sanctuary to the shore: the water's rows, and one more at each
--               end that lies on the floor
--   x0 y0 x1 y1 the ground it takes
--   along_x     does it go along x; `across`: how far its middle is out of the
--               sanctuary's
--   span        those of its blocks that come and go (close_bridges), in order
--   laid        how many of the span are there, from the sanctuary's end on or,
--               `from_shore`, from the other
--   closes      when it does
local function plan_bridge(way)
	local first, last;
	for out = 1, math.ceil(home.clear) do
		for side = -WAY_HALF, WAY_HALF do
			if (is_wet(on_way(way, out, side))) then first, last = first or out, out; end
		end
	end
	if (first == nil) then return nil; end
	local ax, ay = on_way(way, first - 1, -WAY_HALF);
	local bx, by = on_way(way, last + 1, WAY_HALF);
	local blocks = {};
	local bridge = {blocks = blocks, span = {}, laid = 0, from_shore = false, closes = 0, along_x = way[1] ~= 0, across = (first + last) / 2,
		x0 = math.min(ax, bx), y0 = math.min(ay, by), x1 = math.max(ax, bx) + 1, y1 = math.max(ay, by) + 1};
	for out = first - 1, last + 1 do
		for side = -WAY_HALF, WAY_HALF do
			local x, y = on_way(way, out, side);
			blocks[#blocks + 1] = {x = x, y = y, z = DECK};
		end
	end
	return bridge;
end

-- the four of them, whole: `home.bridges`, and `home.bridged`, how many of
-- them take a column
local function lay_bridges()
	home.bridges, home.bridged = {}, {};
	local anon = get_anon_pid();
	set_block_color(anon, BRIDGE_COLOR);
	for _, way in ipairs(WAYS) do
		local bridge = plan_bridge(way);
		home.bridges[#home.bridges + 1] = bridge;
		for _, at in ipairs(bridge ~= nil and bridge.blocks or {}) do
			local column = at.y * MAP_SIZE + at.x;
			home.bridged[column] = (home.bridged[column] or 0) + 1;
			block_action(at, 0, anon);
		end
	end
end

local function on_bridge(x, y)
	return home.bridged[math.floor(y) * MAP_SIZE + math.floor(x)] ~= nil;
end

-- The span of each taken away: its blocks over the water, but for the corner
-- that two bridges of a small sanctuary share, which stays as their ends do.
local function close_bridges()
	local spans = {};
	bdestroy_session(function()
		for _, bridge in ipairs(home.bridges) do
			for _, at in ipairs(bridge.blocks) do
				if (is_wet(at.x, at.y) and home.bridged[at.y * MAP_SIZE + at.x] == 1) then
					bridge.span[#bridge.span + 1], spans[#spans + 1] = at, at;
					bdestroy_block_action(at, 1);
				end
			end
		end
	end);
	botlink_stands(spans);
end

-- is a body there over some of that ground
local function is_over(at, x0, y0, x1, y1)
	return at.x + HALF_BODY > x0 and at.x - HALF_BODY < x1 and at.y + HALF_BODY > y0 and at.y - HALF_BODY < y1;
end

local function feet_of(pid, at)
	return at.z + (bit.band(get_inputs(pid), KEY_CROUCH) ~= 0 and FEET_CROUCHED or FEET);
end

-- do those feet stand on a deck, or go over it in a jump
local function is_up(feet)
	return feet > DECK - JUMP and feet < DECK + 0.5;
end

-- WHO OPENS A BRIDGE, and holds it open: one of the safe team, on it
local function opens(pid, at, bridge)
	return get_team(pid) == home.safe and is_over(at, bridge.x0, bridge.y0, bridge.x1, bridge.y1) and is_up(feet_of(pid, at));
end

local function is_there(pid)
	return is_connected(pid) and is_alive(pid);
end

-- does an intel lie on that block
local function has_intel(block)
	local intels = get_intelloc();
	for team = 1, 2 do
		local at = intels[team];
		if (type(at) == "table" and math.floor(at.x) == block.x and math.floor(at.y) == block.y and is_up(at.z)) then return true; end
	end
	return false;
end

-- is something in the way of that block: a body where it would be laid, or
-- feet or an intel on it as it would be taken
local function in_the_way(block, laying)
	if (not laying and has_intel(block)) then return true; end
	for pid in piditer(PID_BROADCAST) do
		local at = is_there(pid) and get_position(pid);
		if (at and is_over(at, block.x, block.y, block.x + 1, block.y + 1)) then
			local feet = feet_of(pid, at);
			if (laying and feet > DECK + 0.05 or not laying and is_up(feet)) then return true; end
		end
	end
	return false;
end

-- the next block of its span laid, or taken, if there is one to be
local function move_bridge(bridge, laying)
	local n = laying and bridge.laid + 1 or bridge.laid;
	local block = bridge.span[bridge.from_shore and #bridge.span + 1 - n or n];
	if (block == nil or in_the_way(block, laying)) then return; end
	local anon = get_anon_pid();
	if (laying) then set_block_color(anon, BRIDGE_COLOR); end
	block_action(block, laying and 0 or 1, anon);
	bridge.laid = laying and n or n - 1;
end

function mod.after.tick()
	if (home == nil or #home.bridges == 0) then return; end
	local now = get_time();
	for pid in piditer(PID_BROADCAST) do
		local at = is_there(pid) and get_position(pid);
		for _, bridge in ipairs(home.bridges) do
			if (at and opens(pid, at, bridge)) then
				if (bridge.laid == 0) then
					bridge.from_shore = math.abs(bridge.along_x and at.x - home.x or at.y - home.y) > bridge.across;
				end
				bridge.closes = now + KEEP_OPEN;
			end
		end
	end
	for _, bridge in ipairs(home.bridges) do
		server_edit(move_bridge, bridge, now < bridge.closes);
	end
end

-- The clearing cut round the safe team's tent, kept whole inside the map, and
-- the tent put on its floor. What hung on what is gone falls with it: the
-- server's own collapse, at the end of the session.
local function lay_ground(rules)
	local tent = get_tentloc()[rules.safe];
	local r = math.max(6, math.floor(rules.size)) / 2;
	local clear = r + math.max(0, math.floor(rules.margin));
	local function fit(at)
		return math.max(math.ceil(clear), math.min(MAP_SIZE - math.ceil(clear), math.floor(at)));
	end
	home = {x = fit(tent.x), y = fit(tent.y), r = r, clear = clear, safe = rules.safe, shut = rules.shut, acid = false, land = {}};
	local n = 0;
	bdestroy_session(function()
		each_column(clear, function(x, y) n = n + open_column(x, y, is_wet(x, y) and SEA or FLOOR); end);
		for _, way in ipairs(WAYS) do n = n + cut_way(way); end
	end);
	lay_floor(FLOOR, SAFE_COLOR, function(x, y) return in_disc(x, y, r); end);
	lay_floor(FLOOR, SHORE_COLOR, function(x, y) return not in_disc(x, y, r) and not is_wet(x, y); end);
	lay_bridges();
	move_tent(home.safe, {x = home.x, y = home.y, z = FLOOR});
	log("sanctuary: it is at %d, %d: %d blocks cleared", home.x, home.y, n);
end

-- THE LAND round it: the floors a man walks to from the sanctuary and back,
-- dry-shod or not, but in the clearing and in the water. Read as the map
-- loads, since it takes a while (lib_walk).
local LAND_GRID = 4;
local function find_land(dry)
	local land = {};
	walk_land({x = home.x, y = home.y, z = FLOOR}, {x0 = 1, y0 = 1, x1 = MAP_SIZE - 2, y1 = MAP_SIZE - 2}, function(x, y, z)
		if (x % LAND_GRID == 0 and y % LAND_GRID == 0 and z < SEA and not in_disc(x, y, home.clear)) then
			land[#land + 1] = {x = x + 0.5, y = y + 0.5, z = z, d = math.sqrt((x + 0.5 - home.x)^2 + (y + 0.5 - home.y)^2)};
		end
	end, true, dry);
	table.sort(land, function(a, b) return a.d < b.d; end);
	return land;
end

-- how far the farthest of it is
local function reach(land)
	return #land > 0 and land[#land].d or 0;
end

-- THE WATER of this map: acid, or as the map has it. Round acid the land is
-- what one gets to dry; where that ends DRY_LEAST from the sanctuary, and
-- there is more across the water, the water is let be and that is the land.
-- (A map's own water_damage is the map's to say.)
local DRY_LEAST = 64;
local acid_map = nil;        -- the metadata water_damage was put in

-- the water as the map has it: was it ours?
local function drain_acid()
	local ours = acid_map ~= nil and acid_map == get_map_meta();
	if (ours) then acid_map.water_damage = nil; end
	acid_map = nil;
	return ours;
end

local function pour_water(acid)
	drain_acid();
	local meta = get_map_meta();
	local own = tonumber(meta.water_damage) or 0;
	home.acid = own > 0 or acid > 0;
	home.land = find_land(home.acid);
	if (home.acid and reach(home.land) < DRY_LEAST) then
		local across = find_land(false);
		if (reach(across) > reach(home.land)) then
			home.acid = own > 0;
			log("sanctuary: dry land goes %.0f blocks from it, and %.0f across the water, which %s",
				reach(home.land), reach(across), home.acid and "hurts" or "is harmless");
			home.land = across;
		end
	end
	if (home.acid and own <= 0) then
		meta.water_damage, acid_map = acid, meta;
	end
	local anon = get_anon_pid();
	set_block_color(anon, home.acid and ACID_COLOR or WATER_COLOR);
	local function pour(x, y)
		if (not is_solid({x = x, y = y, z = FLOOR})) then block_action({x = x, y = y, z = SEA}, 0, anon); end
	end
	if (home.acid) then
		for x = 0, MAP_SIZE - 1 do for y = 0, MAP_SIZE - 1 do pour(x, y); end end
	else
		each_column(home.clear, pour);
	end
end

local function lay(rules)
	server_edit(lay_ground, rules);
	server_edit(pour_water, rules.acid);          -- over the bridges: the land is where they lead
	server_edit(close_bridges);
	return home;
end

-- where who stands lowest in a column of the sanctuary is, on its floor or on
-- what was built there: under a roof, not on it
local function lowest_place(x, y)
	local air = 0;
	for z = FLOOR - 1, 0, -1 do
		if (is_solid({x = x, y = y, z = z})) then
			air = 0;
		else
			air = air + 1;
			if (air == BODY) then
				return {x = x + 0.5, y = y + 0.5, z = z + BODY - EYE};
			end
		end
	end
	return nil;
end

-- The tent's own room: a body's height over the floor of the four columns
-- it stands on. Nobody builds in it (may_edit_block, below), so that the
-- sanctuary has a place to stand whatever is built in it.
local function in_tent_room(pos)
	local x, y, z = math.floor(pos.x), math.floor(pos.y), math.floor(pos.z);
	return x >= home.x - 1 and x <= home.x and y >= home.y - 1 and y <= home.y and z >= FLOOR - BODY and z < FLOOR;
end

-- a place to stand in the sanctuary, drawn, off the bridges: there is always
-- the tent's room
local function sanctuary_place()
	local places = {};
	each_column(home.r, function(x, y)
		if (not on_bridge(x, y)) then places[#places + 1] = lowest_place(x, y); end
	end);
	return places[math.random(#places)];
end

-- one of the safe team always comes in it, at his join and after a death
function mod.get_spawn_position(pid)
	if (home ~= nil and get_next_team(pid) == home.safe) then
		return sanctuary_place();
	end
	return mod.next.get_spawn_position(pid);
end

-- NOTHING HURTS WHO IS IN IT: a blow, a grenade, the fall into it, water
-- that hurts (the map's water_damage). What gives health goes on (a
-- damage under 0).
local function is_safe(pid, hp)
	return home ~= nil and hp > 0 and get_team(pid) == home.safe and holds(get_position(pid));
end

function mod.damage_player(pid, hp, type, damager)
	if (is_safe(pid, hp)) then return; end
	return mod.next.damage_player(pid, hp, type, damager);
end

function mod.damage_player_directional(pid, hp, pos, type, damager)
	if (is_safe(pid, hp)) then return; end
	return mod.next.damage_player_directional(pid, hp, pos, type, damager);
end

-- The tent is in it to be seen, and gives nothing, nor does any other: no
-- restock (restock.lua), and no capture in ctf's way either
function mod.tent_in_range(pos, tent)
	if (home ~= nil) then return false; end
	return mod.next.tent_in_range(pos, tent);
end

-- in the clearing nobody edits, nor does the world: but the safe team, in the
-- sanctuary, clear of the tent and of the bridges' ends
function mod.may_edit_block(who, pos, type)
	if (home ~= nil and in_disc(pos.x, pos.y, home.clear)
	    and not (holds(pos) and not in_tent_room(pos) and not on_bridge(pos.x, pos.y) and who ~= nil and get_team(who) == home.safe)) then
		return false;
	end
	return mod.next.may_edit_block(who, pos, type);
end

-- The sanctuary, told to the engine: no route or step of the team shut out
-- enters it, and whoever is in it is no target (the setting `zone`, noentry).
-- Its disc as boxes about its middle, each the full depth of its outermost
-- columns; the engine holds 32, a disc 100 across.
local function tell_sanctuary()
	local boxes, deep = {}, 0;
	for a = math.ceil(home.r), 1, -1 do
		local b = 0;
		while (in_disc(home.x + a - 1, home.y + b, home.r)) do b = b + 1; end
		if (b > deep) then
			deep = b;
			boxes[#boxes + 1] = string.format("%d %d %d %d noentry team %d",
				home.x - a, home.y - b, home.x + a - 1, home.y + b - 1, home.shut);
		end
	end
	botlink_set("zone", table.concat(boxes, "; "));
end

-- The four ways out, told to the trees (`@gate1` to `@gate4`): each GATE_OFF
-- out of the clearing, nearer where that is water or past the map's edge; the
-- shore is neither
local function tell_gates()
	for i, way in ipairs(WAYS) do
		for off = GATE_OFF, 0, -1 do
			local x, y = on_way(way, math.ceil(home.clear) + off, 0);
			local z = x >= 0 and y >= 0 and x < MAP_SIZE and y < MAP_SIZE and ground_top(x, y) or SEA;
			if (z < SEA) then
				botlink_set("place.gate" .. i, string.format("%.2f %.2f %.2f", x + 0.5, y + 0.5, z - EYE));
				break;
			end
		end
	end
end

local function forget_gates()
	for i = 1, #WAYS do botlink_set("place.gate" .. i, ""); end
end

-- one shut out does not stay in it: it is no cover from the guns of those it is
-- for, and none to wait in for one who comes out
local function burn()
	if (home == nil) then return; end
	for pid in piditer(PID_BROADCAST) do
		if (is_connected(pid) and get_team(pid) == home.shut and is_alive(pid) and holds(get_position(pid))) then
			damage_player(pid, BURN, KILL_FALL, pid);
		end
	end
end

function mod.after.finish_map_load()
	if (home == nil) then return; end
	tell_sanctuary();
	tell_gates();
end

local function lift()
	if (home == nil) then return; end
	home = nil;
	botlink_stands({});
	botlink_set("zone", "clear");
	forget_gates();
	if (drain_acid()) then
		botlink_set("water", "safe");
		botlink_set("water.damage", "0");
	end
end
mod.on_unload = lift;

sanctuary = {
	lay = lay,
	lift = lift,
	holds = holds,
	clears = function(pos) return home ~= nil and in_disc(pos.x, pos.y, home.clear); end,
	burn = burn,
};

return mod;
