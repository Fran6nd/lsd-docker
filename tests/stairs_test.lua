-- stairs_test.lua -- lib_stairs' promises, for every kind, on uneven ground
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/stairs_test.lua      (from the repository root)
--
-- What a stair is said to be (the header of lib_stairs.lua): floors each
-- beside the last and at most a voxel up, air for a body over each, its
-- voxels support first, its top where asked, nothing it may not use
-- -- and a FOOT a body can climb from: beside the lowest step, not
-- refused, its ground at most a voxel under that step. babel_test lays
-- each kind on flat ground; here the ground has a pit, a rise and a
-- refused strip where a stair would end; and the corridor's walls (E).

function init_mod() return {}; end
dofile("catalog/libs/stairs/lib_stairs.lua");

local checks, failures = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then
		print("  ok   " .. what);
	else
		failures = failures + 1;
		print("  FAIL " .. what .. (detail ~= nil and ("  (" .. tostring(detail) .. ")") or ""));
	end
end

local function key(x, y, z) return x .. "," .. y .. "," .. z; end
local FACES = {{1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}, {0, 0, 1}, {0, 0, -1}};

-- every promise of one laid stair, on `ground`, `refuse`
local function promises(name, st, spec)
	local ground, top = spec.ground, spec.top;
	local cells = {};
	for _, c in ipairs(st.cells) do cells[key(c.x, c.y, c.z)] = true; end
	local climb, room = true, true;
	for i, p in ipairs(st.steps) do
		local q = st.steps[i - 1];
		if (q ~= nil and (math.abs(p.x - q.x) + math.abs(p.y - q.y) ~= 1 or q.z - p.z > 1 or q.z < p.z)) then
			climb = false;
		end
		for z = p.z - 3, p.z - 1 do
			if (cells[key(p.x, p.y, z)]) then room = false; end
		end
	end
	local support, put = true, {};
	for _, list in ipairs({st.cells, st.widen}) do
		for _, c in ipairs(list) do
			local ok = c.z + 1 >= ground(c.x, c.y);
			for _, d in ipairs(FACES) do
				if (put[key(c.x + d[1], c.y + d[2], c.z + d[3])]) then ok = true; end
			end
			if (not ok) then support = false; end
			put[key(c.x, c.y, c.z)] = true;
		end
	end
	local refused = false;
	for _, list in ipairs({st.steps, st.cells, st.widen}) do
		for _, c in ipairs(list) do
			if (spec.refuse ~= nil and spec.refuse(c.x, c.y, c.z)) then refused = true; end
		end
	end
	local last, b, f = st.steps[#st.steps], st.steps[1], st.foot;
	check(climb, name .. ": each floor beside the last, at most one voxel up");
	check(room, name .. ": three voxels of air over every floor");
	check(support, name .. ": every voxel touches the ground or one put before it");
	check(last.x == top.x and last.y == top.y and last.z == top.z, name .. ": its top where asked");
	check(not refused, name .. ": nothing it may not use");
	local step, floors = {}, true;
	for _, p in ipairs(st.steps) do step[key(p.x, p.y, p.z)] = true; end
	for _, c in ipairs(st.cells) do
		if ((c.floor == true) ~= (step[key(c.x, c.y, c.z)] == true)) then floors = false; end
	end
	check(floors, name .. ": its steps said floors, nothing else");
	check(f ~= nil and math.abs(f.x - b.x) + math.abs(f.y - b.y) == 1,
		name .. ": its foot beside its lowest step");
	check(f ~= nil and f.z == ground(f.x, f.y) and f.z - b.z <= 1,
		name .. ": its foot's ground at most a voxel under the lowest step",
		f and string.format("foot z %d, step z %d", f.z, b.z));
	check(f ~= nil and not (spec.refuse ~= nil and spec.refuse(f.x, f.y)), name .. ": its foot not refused");
	local clear = f ~= nil;
	for z = (f and f.z or 0) - 3, (f and f.z or 0) - 1 do
		if (f ~= nil and cells[key(f.x, f.y, z)]) then clear = false; end
	end
	check(clear, name .. ": air for a body over its foot");
end

local TOP = {x = 200, y = 255, z = 40};

print("A. every kind on flat ground (the ground's top at z 50)");
for _, kind in ipairs(stair_kinds()) do
	local spec = {top = TOP, dx = -1, rows = {255, 256}, ground = function() return 50; end};
	local st, why = stair_lay(kind, spec);
	check(st ~= nil, kind .. ": laid", why);
	if (st ~= nil) then promises(kind, st, spec); end
end

print("B. a pit where the stair would end: the foot is a column a body climbs from");
for _, kind in ipairs(stair_kinds()) do
	-- the straight stair's lowest step lands at z 49 on column 191, and
	-- the column past it is a pit 10 deep
	local function pit(x, y) return (y == 255 and x == 190) and 60 or 50; end
	local spec = {top = TOP, dx = -1, rows = {255, 256}, ground = pit};
	local st, why = stair_lay(kind, spec);
	if (kind == "corridor") then
		-- walled on both sides of its lowest step, and the next step's
		-- riser behind it: its mouth is its only way in
		check(st == nil and why ~= nil, "corridor: its mouth a pit, not laid, and why", why);
	else
		check(st ~= nil, kind .. ": laid", why);
		if (st ~= nil) then promises(kind .. " (pit)", st, spec); end
	end
end

-- (straight and tapered: a switchback's or a spiral's foot is a column of
-- the stair's own footprint, which a refusal would take from the stair)
print("C. the column past the lowest step refused: the foot is another");
for _, kind in ipairs({"straight", "tapered"}) do
	local spec = {top = TOP, dx = -1, rows = {255, 256}, ground = function() return 50; end};
	local st = stair_lay(kind, spec);
	local want = st and {x = st.foot.x, y = st.foot.y};
	spec.refuse = function(x, y) return want ~= nil and x == want.x and y == want.y; end;
	local st2, why = stair_lay(kind, spec);
	check(st2 ~= nil, kind .. ": laid", why);
	if (st2 ~= nil) then promises(kind .. " (refused)", st2, spec); end
end

print("D. no way onto it: not laid, and why");
do
	-- the straight stair's bottom step on a one-column ledge in a deep pit
	local function ledge(x, y) return (x == 191 and y == 255) and 50 or 60; end
	local st, why = stair_lay("straight", {top = TOP, dx = -1, rows = {255}, ground = ledge});
	check(st == nil and why ~= nil, "straight on a ledge with nothing to climb from", why);
	local _, why2 = stair_lay("switchback", {top = TOP, dx = -1, rows = {255}, ground = function() return 50; end});
	check(why2 ~= nil, "a switchback with no second row", why2);
	local _, why3 = stair_lay("straight", {top = {x = 2, y = 255, z = 10}, dx = -1, rows = {255}, ground = function() return 50; end});
	check(why3 ~= nil, "a straight stair that runs off the map", why3);
	local _, why4 = stair_lay("winding", {top = TOP, dx = -1, ground = function() return 50; end});
	check(why4 ~= nil, "a kind there is none of", why4);
end

do
	-- the straight stair runs into a sheer wall, its top far over it: the
	-- step inside the wall is no way onto the stair, nor is the wall's top
	local function wall(x, y) return x <= 185 and 20 or 60; end
	for _, kind in ipairs({"straight", "corridor"}) do
		local st, why = stair_lay(kind, {top = TOP, dx = -1, rows = {255}, ground = wall});
		check(st == nil and why ~= nil, kind .. ": into the foot of a cliff: not laid, and why",
			why or st.foot.x .. " " .. st.foot.y .. " " .. st.foot.z);
	end
	local st, why = stair_lay("straight", {top = TOP, dx = -1, rows = {255},
		ground = function(x, y) return x <= 185 and 52 or 60; end});
	check(st ~= nil and st.foot.z == 52, "straight: into a bank it comes out on: laid, its foot on the bank", why);
end

print("E. the corridor: the straight stair's steps, a wall each side of each, laid with its step");
do
	local flat = function() return 50; end
	local spec = {top = TOP, dx = -1, rows = {255}, ground = flat};
	local st = stair_lay("corridor", spec);
	local straight = stair_lay("straight", spec);
	local at = {};
	for i, c in ipairs(st.cells) do at[key(c.x, c.y, c.z)] = i; end
	local same = #st.steps == #straight.steps;
	for i, p in ipairs(st.steps) do
		local q = straight.steps[i];
		same = same and q.x == p.x and q.y == p.y and q.z == p.z;
	end
	check(same, "corridor: the straight stair's steps");
	-- each step: its riser and floor, then its walls, before the next step
	local walled, ordered, n = true, true, 0;
	for i, p in ipairs(st.steps) do
		local floor, nxt = at[key(p.x, p.y, p.z)], st.steps[i + 1];
		local next_riser = nxt and at[key(nxt.x, nxt.y, nxt.z + 1)];
		for _, y in ipairs({p.y - 1, p.y + 1}) do
			for z = p.z, p.z - 3, -1 do
				local w = at[key(p.x, y, z)];
				if (w == nil) then walled = false; end
				if (w ~= nil and (w < floor or (next_riser ~= nil and w > next_riser))) then ordered = false; end
				n = n + 1;
			end
		end
	end
	check(walled, "corridor: beside every step, on both sides, a wall from its level to 3 over it");
	check(ordered, "corridor: each step's walls after its floor, before the next step");
	check(#st.cells == #straight.cells + n, "corridor: nothing more", #st.cells .. " voxels");
	check(#st.widen == 0, "corridor: nothing to widen (its walls tie each step to the next)");
	-- nothing of it in the way from the top onto the place it leads to
	local place = true;
	for _, c in ipairs(st.cells) do
		if (c.x == TOP.x + 1 and c.y == TOP.y) then place = false; end
	end
	check(place, "corridor: nothing of it past its top, where a body steps off");

	-- at the top of the map: what would be over it left out, the rest holds
	local high = {top = {x = 200, y = 255, z = 2}, dx = -1, rows = {255}, ground = flat};
	local h = stair_lay("corridor", high);
	check(h ~= nil, "corridor: laid up to the top of the map");
	if (h ~= nil) then promises("corridor (top of the map)", h, high); end

	-- a voxel refused (a server's own rule: babel's, at the platform's
	-- level round it): left out, and what would rest on nothing without
	-- it; the stair laid all the same
	local b = st.steps[1];
	local function no(x, y, z)
		return z ~= nil and ((x == TOP.x and y == TOP.y + 1 and z == TOP.z - 1)
			or (x == b.x and y == b.y - 1 and z == b.z));
	end
	local spec2 = {top = TOP, dx = -1, rows = {255}, ground = flat, refuse = no};
	local r, why = stair_lay("corridor", spec2);
	check(r ~= nil, "corridor: laid with voxels of its walls refused", why);
	if (r ~= nil) then
		promises("corridor (refused voxels)", r, spec2);
		local rc = {};
		for _, c in ipairs(r.cells) do rc[key(c.x, c.y, c.z)] = true; end
		check(not rc[key(TOP.x, TOP.y + 1, TOP.z - 1)] and rc[key(TOP.x, TOP.y + 1, TOP.z - 2)],
			"corridor: the refused voxel beside its top left out, the one over it kept (on the wall below)");
		check(not rc[key(b.x, b.y - 1, b.z)] and not rc[key(b.x, b.y - 1, b.z - 1)] and rc[key(b.x, b.y + 1, b.z - 1)],
			"corridor: the lowest wall's refused foot left out, with what stood on it");
	end

	-- its mouth refused: no other way in
	local mouth = st.foot;
	local _, why2 = stair_lay("corridor", {top = TOP, dx = -1, rows = {255}, ground = flat,
		refuse = function(x, y) return x == mouth.x and y == mouth.y; end});
	check(why2 ~= nil, "corridor: its mouth refused, not laid, and why", why2);
end

print("F. the spiral: its pillar rises with its steps");
do
	local spec = {top = TOP, dx = -1, rows = {255}, ground = function() return 50; end};
	local st = stair_lay("spiral", spec);
	local up, level, n = 50, true, 0;
	for _, c in ipairs(st.cells) do
		if (c.x == TOP.x - 1 and c.y == TOP.y) then
			up, n = c.z, n + 1;
		elseif (c.floor) then
			-- the pillar as high as the step, and no higher: it is laid
			-- from the steps, by the men who climb them
			level = level and up == c.z;
		end
	end
	check(level, "spiral: at each step, the pillar at that step's level and no higher");
	check(n == 50 - TOP.z, "spiral: its pillar from the ground up to its top's level", n);
end

print("G. what widens a stair takes its only foot: the stair without it");
do
	-- the straight stair's lowest step at (191, 255, 49); a pit all round
	-- it but on the row that would widen it
	local function pit(x, y) return (x == 190 or y == 254) and 60 or 50; end
	local st, why = stair_lay("straight", {top = TOP, dx = -1, rows = {255}, ground = pit, wide = 256});
	check(st ~= nil and st.foot.y == 256, "straight: laid, its foot on that row", why);
	check(st ~= nil and #st.widen == 0, "straight: and not widened");
end

print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures == 0 and 0 or 1);
