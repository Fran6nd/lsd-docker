-- lib_walk.lua -- The floors a man walks to from a place
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   walk_land(from, box, visit [, there_and_back [, dry]])
--
-- A flood over the ground from the floor under `from` {x, y, z}, inside the
-- columns of `box` {x0, y0, x1, y1}: a man steps or jumps up two voxels at
-- most and drops down as far as does not hurt him (nine), one column to the
-- next beside it, three voxels of air over each floor. visit(x, y, z)
-- is called once for each floor he gets to, the nearest by steps first; z is
-- the floor's own voxel, 63 for the bottom of the map.
--
-- With `there_and_back` only the floors he also comes back from: no drop
-- higher than what he climbs, and out of the water of the bottom, where he
-- stands a voxel deeper than on any other floor, a climb of one less.
--
-- With `dry` he does not go into that water at all (it hurts).
--
-- He neither digs nor builds. The whole map is some hundred thousand floors
-- and takes about half a second: as a map loads, not in the middle of a game.
local mod = init_mod();

local BOTTOM = 63;
local CLIMB = 2;
local DROP = 9;         -- fall_damage.lua charges nothing up to here (at 20, a death)
local BODY = 3;
local STEPS = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};

function walk_land(from, box, visit, there_and_back, dry)
	local p = {};
	local function solid(x, y, z)
		p.x, p.y, p.z = x, y, z;
		return z >= BOTTOM or z >= 0 and is_solid(p);
	end
	local function feet(z) return z == BOTTOM and z + 1 or z; end
	local seen, queue, n = {}, {}, 0;
	local function reach(x, y, z)
		local v = (z * 512 + y) * 512 + x;
		if (seen[v]) then return; end
		seen[v] = true;
		queue[n + 1], queue[n + 2], queue[n + 3] = x, y, z;
		n = n + 3;
		visit(x, y, z);
	end
	local fx, fy, fz = math.floor(from.x), math.floor(from.y), math.max(0, math.floor(from.z));
	while (not solid(fx, fy, fz)) do fz = fz + 1; end
	reach(fx, fy, fz);
	local down = there_and_back and CLIMB or DROP;
	local i = 1;
	while (i <= n) do
		local x, y, at = queue[i], queue[i + 1], queue[i + 2];
		i = i + 3;
		for _, d in ipairs(STEPS) do
			local nx, ny, air = x + d[1], y + d[2], 0;
			if (nx >= box.x0 and nx <= box.x1 and ny >= box.y0 and ny <= box.y1) then
				for nz = at - CLIMB - BODY, BOTTOM do
					if (not solid(nx, ny, nz)) then
						air = air + 1;
					else
						if (air >= BODY and nz >= at - CLIMB and feet(nz) - feet(at) <= down
						    and not (dry and nz == BOTTOM) and not (there_and_back and feet(at) - feet(nz) > CLIMB)) then
							reach(nx, ny, nz);
						end
						if (nz >= at) then break; end   -- down to there, no further
						air = 0;
					end
				end
			end
		end
	end
end

return mod;
