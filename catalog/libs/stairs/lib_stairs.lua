-- lib_stairs.lua -- Stairs from the ground up to a top step, as voxels
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- A script that wants a stair built -- babel's, up to its platform in the
-- sky -- says where the stair's TOP step is and which way it runs down,
-- and is given the voxels to build and the floors a body climbs:
--
--   stair_lay(kind, spec)  -> a stair; or nil and why it cannot be laid there
--
--     spec.top     {x, y, z}: the top step, the floor a body steps off
--                  onto the place the stair leads to
--     spec.dx      -1 or 1: the way along x the stair runs DOWN, away from
--                  that place
--     spec.rows    {y, y2}: the rows it may take. y is the top's own; y2,
--                  beside it (y - 1 or y + 1), a switchback's second row
--     spec.ground  function(x, y): the z of the top of the ground in that
--                  column (63 where there is none)
--     spec.refuse  function(x, y, z): true for a voxel the stair may not
--                  use -- z nil asks for the whole column (its foot's) --
--                  (optional; the map's edge is refused anyway). What a
--                  stair needs to be climbed refused, it is not laid; a
--                  corridor's wall goes without what is refused of it
--     spec.wide    a straight stair's second row, to widen it (optional)
--     spec.far     true: a straight stair or a corridor that ends on no foot
--                  at a voxel a step is laid THE LENGTH THERE IS (THE KINDS)
--                  (optional)
--
--     stair.kind   as asked
--     stair.top    the top step (spec.top)
--     stair.steps  the floors a body stands on, from the bottom to the top:
--                  each the solid voxel under its feet, the next always a
--                  column beside it and at most one voxel higher, with
--                  three voxels of air over each that no voxel of the
--                  stair takes. The lowest stands on the ground.
--     stair.cells  every voxel to build, SUPPORT FIRST: each, when it is
--                  put, touches by a face one put before it or the ground.
--                  A straight run of them along one axis comes one after
--                  the other, so that a builder can lay it as one line.
--                  Those that are steps say so (`floor`): where a body
--                  stands, and the rest -- a corridor's walls -- not.
--     stair.widen  voxels that make it hold better, built after it, in the
--                  same order (empty when the kind needs none)
--     stair.foot   {x, y, z}: the ground a body climbs onto its lowest step
--                  from: a column beside it, not refused, its ground at
--                  most a voxel under that step and a body's height over it
--                  (higher, the stair has run into a wall: the foot of a
--                  cliff, not a way onto it), with air for a body over it.
--                  None: the stair is not laid.
--
--   stair_kinds()  -> the kinds, {"straight", "corridor", ...}
--
-- The map's z grows DOWN: z 0 is the sky, 63 the bottom; a step one voxel
-- up is one less z. A body is three voxels tall and climbs one voxel a
-- step. Columns under the ground are left out of every list (the ground
-- is there already), and what is in the way -- a tree, a rock -- is the
-- caller's to judge (it alone sees the map): the stair is laid on the
-- ground the caller describes.
--
-- THE KINDS (each drawn as seen from the side, the top on the right at
-- the place it leads to; # a voxel to build, = the ground):
--
--   straight    one column and one voxel a step, down and away from the
--               top along its row until a step rests on the ground: each
--               step and the voxel under it, a band two voxels deep. The
--               fewest voxels for the climb; a cut anywhere drops all over
--               it. Widened by the same band on the row beside it.
--                                    ##
--                                   ##
--                                  ##
--                                 ==
--               Where that ends on no foot -- a rock too steep, a cliff's
--               wall, the sea -- and the caller lets it (spec.far), it takes
--               THE LENGTH THERE IS: from the nearest ground out along its
--               row that serves and is far enough, up at a voxel a step at
--               once, then level to the top (a floor alone a step there: it
--               needs no riser), high over what lies between:
--                                 #########
--                                ##
--                               ==        (rock, sea)
--   corridor    the straight stair walled on both sides: beside each step,
--               on the row either side of it, a column from the step's
--               level up through the three voxels a body stands in over
--               it -- climbing it is going up a corridor, shielded from the
--               side. Four high: the three of the body (a man stands in
--               three voxels; as he steps up, his head rises into the next
--               column's, a voxel higher), and the one beside the step
--               itself, face to face with it, on which the wall stands: no
--               lower, as nothing over the step's level needs it. Each
--               column is laid with its step, before the next step: the
--               corridor rises shielded as it is built. Seen from the side,
--               the wall hides the steps (# the wall, = the ground):
--                                     #
--                                    ##
--                                   ###
--                                  ####
--                                  ###
--                                  ##
--                                  #
--                                 ==
--               What holds it: the walls join each step to the ones beside
--               it on both sides, so a cut must go through the step and
--               both walls; nothing to widen.
--   tapered     the straight stair's floors with everything under them
--               filled: a wedge, laid as one LINE a level, from the ground
--               up -- the bottom line the stair's whole length, the top
--               one a single block. Every column stands on the ground, so
--               a cut drops little; more voxels, but a line apiece.
--                                    #
--                                   ##
--                                  ###
--                                 ====
--   switchback  climbs in a small footprint: legs of LEG steps along x on
--               two rows side by side, turning at a landing at each end,
--               so it rises within LEG + 1 columns of the top (its pillars
--               counted) instead of running out to the ground. Widened by
--               a pillar beside each outer landing, from the ground up.
--   spiral      steps round a pillar, a ring of the 8 columns round it,
--               one voxel up a step and the last at the top; the pillar a
--               column from the ground up to the top's level, laid with the
--               steps: at each step's level just before it. The smallest
--               footprint: 3 by 3. Its pillar holds it; nothing to widen.
local mod = init_mod();

-- the map, in voxels: x and y 0 to 511, z 0 (the sky) to 63 (the bottom)
local MAP_XY, MAP_Z = 512, 64;
local BODY = 3;             -- voxels of air a body stands in over its floor

-- A SWITCHBACK'S LEG, in steps along a row. Each column of it is walked
-- once a round (out along one row, back along the other), which takes it
-- 2 * (LEG - 1) voxels down; under a floor and its riser a body on the
-- floor a round below needs its three voxels of air and one more to jump
-- up a step: 2 * (LEG - 1) - 2 >= BODY + 1, so LEG >= 4. The shortest that
-- does is the smallest footprint, and its runs are still four blocks.
local LEG = 4;

-- A SPIRAL'S RING round its pillar, as it is walked down from the top:
-- (along dx, along y) from the pillar. The top is the column toward the
-- place the stair leads to, (-1, 0); each the next round, face to face.
local RING = {{-1, 0}, {-1, 1}, {0, 1}, {1, 1}, {1, 0}, {1, -1}, {0, -1}, {-1, -1}};

local KINDS = {"straight", "corridor", "tapered", "switchback", "spiral"};
local FACES = {{1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}, {0, 0, 1}, {0, 0, -1}};

local function on_map(x, y)
	return x >= 0 and x < MAP_XY and y >= 0 and y < MAP_XY;
end

local function refused(spec, x, y, z)
	return spec.refuse ~= nil and spec.refuse(x, y, z) == true;
end

local function key(x, y, z)
	return (z * MAP_XY + y) * MAP_XY + x;
end

-- step i of a list of floors (bottom first) on row `y`: its riser (the
-- voxel under it, which the next floor down meets face to face; none where
-- that one is level with it) and then the floor, those under the ground
-- left out
local function put_step(cells, steps, i, y, ground)
	local p, under = steps[i], steps[i - 1];
	local g = ground(p.x, y);
	if (p.z + 1 < g and (under == nil or under.z ~= p.z)) then
		cells[#cells + 1] = {x = p.x, y = y, z = p.z + 1};
	end
	if (p.z < g) then cells[#cells + 1] = {x = p.x, y = y, z = p.z}; end
end

-- the band under a list of floors, bottom first. On row `y` if given (a
-- straight stair's second row), else each on its own.
local function band(steps, ground, y)
	local cells = {};
	for i, p in ipairs(steps) do put_step(cells, steps, i, y or p.y, ground); end
	return cells;
end

local LAY = {};

-- THE FLOORS OF A RUN out along the top's row, bottom first. Step k at (top
-- x + dx * k, the top's row, top z + k), from the top down to the first that
-- rests on the ground (or sinks into it: kept, its band left out -- the
-- ground is its band); a body would come from the column past it.
local function run_down(spec)
	local t, dx, ground = spec.top, spec.dx, spec.ground;
	local steps = {};
	for k = 0, MAP_Z - 2 - t.z do
		local x, z = t.x + dx * k, t.z + k;
		if (x < 1 or x > MAP_XY - 2) then return nil, "it runs off the map"; end
		table.insert(steps, 1, {x = x, y = t.y, z = z});
		if (z >= ground(x, t.y) - 1) then return steps; end
	end
	return nil, "its top is under the map";
end

-- A run as long as it takes (`far`): its foot the nearest column n out
-- that the stair may use, with n floors before it to come up from its
-- ground: at a voxel a step from there until level with the top. All of
-- them over the ground: with g the foot's ground, floor k is at
-- max(top z, g - n + k), so g - n may be no more than any column's
-- ground - 1 - k (`low`).
local function run_far(spec)
	local t, dx, ground = spec.top, spec.dx, spec.ground;
	local low, n = t.z, 0;
	while (true) do
		local over = ground(t.x + dx * n, t.y);
		if (over <= t.z) then return nil, "the ground is over its top"; end
		low = math.min(low, over - 1 - n);
		n = n + 1;
		local x = t.x + dx * n;
		if (x < 1 or x > MAP_XY - 2) then return nil, "it runs off the map"; end
		local g = ground(x, t.y);
		if (g >= t.z and g - n <= low and not refused(spec, x, t.y, nil)) then
			local steps = {};
			for k = n - 1, 0, -1 do
				steps[#steps + 1] = {x = t.x + dx * k, y = t.y, z = math.max(t.z, g - n + k)};
			end
			return steps;
		end
	end
end

function LAY.straight(spec, far)
	local steps, why = (far and run_far or run_down)(spec);
	if (steps == nil) then return nil, why; end
	return {
		steps = steps,
		cells = band(steps, spec.ground),
		widen = spec.wide ~= nil and band(steps, spec.ground, spec.wide) or {},
		want = {x = steps[1].x + spec.dx, y = spec.top.y},
	};
end

-- the straight stair, and with each step's band its walls: on each side,
-- from the step's level up through a body's height over it (BODY), from
-- the bottom up -- the first face to face with the step, each next on the
-- one under it. A voxel of a wall in the ground is left out (the ground
-- is there), one off the map or refused too, and with it what would then
-- rest on nothing put before it
function LAY.corridor(spec, far)
	local st, why = LAY.straight(spec, far);
	if (st == nil) then return nil, why; end
	local ground = spec.ground;
	local cells, put = {}, {};
	local function add(c)
		cells[#cells + 1] = c;
		put[key(c.x, c.y, c.z)] = true;
	end
	local function rests(x, y, z)
		if (z + 1 >= ground(x, y)) then return true; end
		for _, d in ipairs(FACES) do
			if (put[key(x + d[1], y + d[2], z + d[3])]) then return true; end
		end
		return false;
	end
	for i, p in ipairs(st.steps) do
		local step = {};
		put_step(step, st.steps, i, p.y, ground);
		for _, c in ipairs(step) do add(c); end
		for _, y in ipairs({p.y - 1, p.y + 1}) do
			for z = p.z, p.z - BODY, -1 do
				if (on_map(p.x, y) and z >= 0 and z < ground(p.x, y) and not refused(spec, p.x, y, z)
						and rests(p.x, y, z)) then
					add({x = p.x, y = y, z = z});
				end
			end
		end
	end
	return {steps = st.steps, cells = cells, widen = {}, want = st.want};
end

-- the straight stair's floors, and under them, level by level from the
-- ground up, the columns whose floor is at that level or higher: one line
-- a level, from the foot's side toward the top (the way the stair is
-- climbed, so its outer end is the newest step)
function LAY.tapered(spec)
	local st, why = LAY.straight(spec);
	if (st == nil) then return nil, why; end
	local ground = spec.ground;
	local low, high = -1, MAP_Z;        -- the wedge's lowest level and its highest
	for _, p in ipairs(st.steps) do
		low = math.max(low, ground(p.x, p.y) - 1);
		high = math.min(high, p.z);
	end
	local cells = {};
	for z = low, high, -1 do
		for _, p in ipairs(st.steps) do         -- bottom step first: the foot's side
			if (p.z <= z and z < ground(p.x, p.y)) then
				cells[#cells + 1] = {x = p.x, y = p.y, z = z};
			end
		end
	end
	return {steps = st.steps, cells = cells, widen = {}, want = st.want};
end

-- A stair that follows a PATH: path(i) is the column of the i-th floor
-- down from the top and how far under the one before it that floor is
-- (1, or 0 for a landing). Down from the top to the first floor that
-- rests on the ground; one that would be in the ground ends it at the one
-- before, with this column its foot. -> the floors bottom first and the
-- column a body would come from (the path's next), or nil and why.
local function walk(spec, path)
	local t, ground = spec.top, spec.ground;
	local steps, z, i = {}, t.z, 0;
	while (true) do
		local x, y, under = path(i);
		if (i > 0) then z = z + under; end
		if (not on_map(x, y)) then return nil, "it runs off the map"; end
		local g = ground(x, y);
		if (z >= g) then
			if (i == 0) then return nil, "its top is in the ground"; end
			return steps, {x = x, y = y};
		end
		table.insert(steps, 1, {x = x, y = y, z = z});
		if (z == g - 1) then
			local nx, ny = path(i + 1);
			return steps, {x = nx, y = ny};
		end
		i = i + 1;
	end
end

-- out along the top's row, LEG floors a voxel apart; a landing, the
-- second row's column beside the last, level with it; back along the
-- second row; a landing on the top's row again; and so round, down to
-- the ground. Widened by a pillar from the ground beside each row's outer
-- landings (the column past the legs), up to the highest landing there:
-- every leg then hangs on a pillar at its outer end as well as on the leg
-- under it
function LAY.switchback(spec)
	local t, dx = spec.top, spec.dx;
	local y2 = spec.rows ~= nil and spec.rows[2] or nil;
	if (y2 == nil or math.abs(y2 - t.y) ~= 1) then
		return nil, "a switchback takes a second row beside its top's";
	end
	local function path(i)
		local q = i % (2 * LEG);
		if (q < LEG) then
			return t.x + dx * q, t.y, q == 0 and 0 or 1;
		end
		return t.x + dx * (2 * LEG - 1 - q), y2, q == LEG and 0 or 1;
	end
	local steps, want = walk(spec, path);
	if (steps == nil) then return nil, want; end
	local widen = {};
	local outer, pillar = t.x + dx * (LEG - 1), t.x + dx * LEG;
	for _, y in ipairs({t.y, y2}) do
		local top = nil;                -- the highest landing on this row
		for _, p in ipairs(steps) do
			if (p.x == outer and p.y == y and (top == nil or p.z < top)) then top = p.z; end
		end
		if (top ~= nil and on_map(pillar, y)) then
			for z = spec.ground(pillar, y) - 1, top, -1 do
				widen[#widen + 1] = {x = pillar, y = y, z = z};
			end
		end
	end
	return {steps = steps, cells = band(steps, spec.ground), widen = widen, want = want};
end

-- the pillar a column out from the top (so the top is the ring's column
-- toward the place it leads to), from the ground up to the top's level, and
-- the ring's band round it, bottom first, the pillar's voxel at a step's
-- level before that step: they rise together. (The whole pillar first is
-- one line, but builders have no stand to lay it from before the ring is
-- there: its last voxels were seen from the place the stair leads to alone,
-- and three builders waited under it 160 s of 231.)
function LAY.spiral(spec)
	local t, dx, ground = spec.top, spec.dx, spec.ground;
	local cx, cy = t.x + dx, t.y;
	local function path(i)
		local o = RING[i % #RING + 1];
		return cx + dx * o[1], cy + o[2], 1;
	end
	local steps, want = walk(spec, path);
	if (steps == nil) then return nil, want; end
	if (not on_map(cx, cy) or ground(cx, cy) <= t.z) then
		return nil, "no room for its pillar";
	end
	local cells, up = {}, ground(cx, cy) - 1;       -- the pillar's next voxel
	for i, p in ipairs(steps) do
		for z = up, p.z, -1 do cells[#cells + 1] = {x = cx, y = cy, z = z}; end
		up = math.min(up, p.z - 1);
		put_step(cells, steps, i, p.y, ground);
	end
	return {steps = steps, cells = cells, widen = {}, want = want};
end

-- the ground a body climbs onto the lowest step from: the column the path
-- would have gone on to if it serves, else any column beside the lowest
-- step that does -- on the map, not refused, its ground at most a voxel
-- under the step and BODY over it, and air for a body over it that no voxel
-- of the stair takes
local function foot_of(spec, bottom, want, taken)
	local around = {
		want,
		{x = bottom.x + 1, y = bottom.y}, {x = bottom.x - 1, y = bottom.y},
		{x = bottom.x, y = bottom.y + 1}, {x = bottom.x, y = bottom.y - 1},
	};
	for _, c in ipairs(around) do
		if (on_map(c.x, c.y) and not refused(spec, c.x, c.y, nil)) then
			local g = spec.ground(c.x, c.y);
			local clear = g - bottom.z <= 1 and bottom.z - g <= BODY;
			for z = g - BODY, g - 1 do
				if (taken[key(c.x, c.y, z)]) then clear = false; end
			end
			if (clear) then return {x = c.x, y = c.y, z = g}; end
		end
	end
end

-- every voxel of a list on the map and in a column the stair may use
local function allowed(spec, list)
	for _, c in ipairs(list) do
		if (not on_map(c.x, c.y) or c.z < 0 or c.z >= MAP_Z) then
			return false, "it runs off the map";
		end
		if (refused(spec, c.x, c.y, c.z)) then
			return false, string.format("voxel %d %d %d is refused to it", c.x, c.y, c.z);
		end
	end
	return true;
end

local RUNS = {straight = true, corridor = true};       -- the kinds spec.far is for

local function lay(kind, spec, far)
	local st, why = LAY[kind](spec, far);
	if (st == nil) then return nil, why; end
	for _, list in ipairs({st.steps, st.cells}) do
		local ok, no = allowed(spec, list);
		if (not ok) then return nil, no; end
	end
	-- what widens it is no part of it: where it may not go, it goes without
	if (not allowed(spec, st.widen)) then st.widen = {}; end
	-- every kind's foot by the one rule; what widens the stair goes without
	-- where it would take the only one
	local function foot(...)
		local taken = {};
		for _, list in ipairs({...}) do
			for _, c in ipairs(list) do taken[key(c.x, c.y, c.z)] = true; end
		end
		return foot_of(spec, st.steps[1], st.want, taken);
	end
	st.foot = foot(st.cells, st.widen);
	if (st.foot == nil and #st.widen > 0) then
		st.widen = {};
		st.foot = foot(st.cells);
	end
	st.want = nil;
	if (st.foot == nil) then return nil, "no way onto its lowest step"; end
	st.kind, st.top = kind, st.steps[#st.steps];
	local step = {};
	for _, p in ipairs(st.steps) do step[key(p.x, p.y, p.z)] = true; end
	for _, c in ipairs(st.cells) do c.floor = step[key(c.x, c.y, c.z)]; end
	return st;
end

function stair_lay(kind, spec)
	if (LAY[kind] == nil) then return nil, "no such kind of stair: " .. tostring(kind); end
	local st, why = lay(kind, spec, false);
	if (st == nil and spec.far and RUNS[kind]) then st = lay(kind, spec, true); end
	return st, st == nil and why or nil;
end

function stair_kinds()
	local out = {};
	for i, k in ipairs(KINDS) do out[i] = k; end
	return out;
end

return mod;
