-- zombie_sanctuary.lua -- Fetch each wave's crate through the zombies, back to a safe place
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- One game of lib_horde's: what a zombie is and does, the teams, the points
-- and the clock of the waves are there. Here is what the survivors play for.
-- They spawn in ONE SANCTUARY and, each wave, fetch a CRATE through the
-- zombies and carry it home:
--
--   the sanctuary   a disc zombie_sanctuary_size blocks across, where the
--                   survivors' tent was, at the foot of the map (FLOOR:
--                   no player digs there). As a map loads, everything over
--                   it and zombie_sanctuary_margin blocks round it is taken
--                   away, up to the sky: THE CLEARING (lay_sanctuary), with
--                   a way out cut on each of its four sides. The clearing is
--                   THE WATER, a ring of the map's sea round the disc, a dry
--                   SHORE round that, and the ways out carried on over the
--                   water, dry: with no way home by land a bot's search
--                   for one looks at half the map before it wades, and
--                   the crate is lost meanwhile. Nothing hurts a
--                   survivor who is in the disc, at whatever height. A zombie
--                   may neither build nor dig in the clearing, and burns in
--                   the disc. The survivors build in the disc, but where the
--                   tent stands, so that there is always room to spawn; in
--                   the ring round it nobody does. It gives nothing by itself,
--                   neither rounds nor health: the crate does. The engine is
--                   told it as a zone with no entry for the zombies: they
--                   go round it, and a survivor in it is nobody to them. The
--                   water is no part of it: they wade there as anybody.
--   the acid        all the water of the map, round the sanctuary or not, is
--                   acid green and costs zombie_sanctuary_acid health a
--                   second, the zombies' too: the map's own water_damage,
--                   set for as long as the mode has the map, so that
--                   water_damage.lua takes it and the engine is told
--                   (lib_botlink). No crate asks for a way through it.
--   the crate       the zombies' intel, which a client shows on its map and
--                   a survivor picks up by walking over it. Each wave puts it
--                   out on dry land one can walk to from the sanctuary and
--                   back, where no survivor sees it: zombie_sanctuary_run
--                   blocks away in the first wave, zombie_sanctuary_run_growth
--                   farther each wave. Where its carrier falls it stays.
--   won             the crate is carried into the sanctuary: everybody is
--                   restocked and healed, the dead are back.
--   lost            zombie_sanctuary_wave_secs are up, or no survivor is
--                   alive: one of the survivors' zombie_sanctuary_lives goes,
--                   everybody spawns again, in the sanctuary, and the wave is
--                   to be fought again, its crate somewhere else.
--   the end         the last wave won, the survivors win; no life left, the
--                   zombies do. The points decide nothing.
--
-- Half of the wave's zombies are the crate's GUARDS while it lies, where the
-- wave put it or where its carrier fell: they appear round it and keep by it
-- until a survivor comes near. The others appear round the survivors, go for
-- whoever is out of the sanctuary and, with nobody out, wait before one of
-- its ways out after another. Once the crate is carried they are all after the
-- survivors.
--
-- The survivors' bots are of the tree survivor.bt: they fetch the crate and
-- go with its carrier.
--
-- A game begins with a map: the clearing is cut before anybody has it. On a
-- server the mode is loaded onto while it runs there is none until the next.
local mod = init_mod();
require "lib_bulk_destroy";

getcfg("zombie_sanctuary_waves", 10, "Waves of zombies, each with a crate to bring home. Read as a map begins.");
getcfg("zombie_sanctuary_wave_secs", 240, "Seconds the survivors have to bring a wave's crate to the sanctuary.");
getcfg("zombie_sanctuary_lives", 3, "Waves the survivors may lose (the time up, or all of them dead at once): the last one lost, the zombies win.");
getcfg("zombie_sanctuary_run", 160, "Blocks from the sanctuary to the first wave's crate.");
getcfg("zombie_sanctuary_run_growth", 16, "Blocks farther each wave's crate is than the one before's (as far as the land goes).");
getcfg("zombie_sanctuary_size", 16, "Blocks across of the sanctuary, the safe disc at the foot of the map where the survivors' tent was (6 at least, to hold the tent). Read as a map begins.");
getcfg("zombie_sanctuary_margin", 8, "Blocks kept clear, up to the sky, round the sanctuary, where nobody builds: water, but for a dry shore two blocks wide at its edge and the four ways out. Read as a map begins.");

getcfg("zombie_sanctuary_acid", 20, "Health a second lost in the water, all the map's, which is acid and green (0: plain water). A map with a water_damage of its own keeps its own. Read as a map begins.");

local SURVIVORS, ZOMBIES, EYE = horde.SURVIVORS, horde.ZOMBIES, horde.EYE;
local CRATE = ZOMBIES;       -- the intel the survivors can carry
local MAP_SIZE = 512;
local SEA = 63;

local welcome_msg = {
	en = "ZOMBIE: %(waves) waves of bots with spades only. Each wave, bring the supply crate (the intel) back to the sanctuary round your tent. Nothing can hurt you in there.",
};
local acid_msg = {
	en = "The green water is acid: it burns whoever wades in it.",
};
local wave_msg = {
	en = "Wave %(wave) of %(waves): the crate is at %(grid). Bring it home in %(secs) s!",
};
local left_msg = {
	en = "%(secs) s left to bring the crate home",
};
local won_msg = {
	en = "The crate is home: everybody resupplied! Wave %(wave) of %(waves) in %(secs) s.",
};
local time_up_msg = {
	en = "Too late for the crate! Lives left: %(lives). Wave %(wave) again in %(secs) s.",
};
local all_dead_msg = {
	en = "Nobody is left alive! Lives left: %(lives). Wave %(wave) again in %(secs) s.",
};
local out_msg = {
	en = "You are out until the crate is home, or the wave is lost.",
};
local lives_msg = {
	en = "Lives left: %(lives)",
};
local lost_msg = {
	en = "No life left: %(team) wins!",
};
local survived_msg = {
	en = "The last crate is home: %(team) wins!",
};

--============================ THE SANCTUARY ==========================--

-- The sanctuary of this map: its middle x, y (a corner of four blocks),
-- its radius r, and that of the clearing. nil before the first map.
local home = nil;

-- is the column in the disc of that radius round the middle
local function in_disc(x, y, r)
	return (math.floor(x) + 0.5 - home.x)^2 + (math.floor(y) + 0.5 - home.y)^2 <= r * r;
end

-- every height of its columns: who stands on what they built in it is in it
local function in_sanctuary(pos)
	return home ~= nil and in_disc(pos.x, pos.y, home.r);
end

local FLOOR = 62;            -- the sanctuary's: the lowest a man stands on dry and builds on, and no player digs
local BODY = 3;              -- blocks of air a standing man needs over his floor
local SHORE = 2;             -- blocks of the clearing's edge that stay dry: out of the water a man climbs no higher than FLOOR
local WAY_HALF = 2;          -- a way out is so many blocks wide each side of its middle one
local WAY_IN = 3;            -- it begins so many blocks inside the clearing, whose edge is round
local WAYS = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};   -- toward which it goes, dx, dy
local GATE_OFF = 8;          -- blocks out of the clearing the zombies wait at on it
local BURN = 25;             -- health a zombie in the sanctuary loses a second
local KILL_FALL = 4;         -- KillType, protocol.h: what the map does to a player
local SAFE_COLOR = {r = 214, g = 224, b = 232};    -- the sanctuary's floor
local WATER_COLOR = {r = 44, g = 92, b = 120};     -- the bottom's under the water: a client draws the water in it
local ACID_COLOR = {r = 110, g = 220, b = 30};
local SHORE_COLOR = {r = 194, g = 178, b = 128};

-- is the column in the water round the sanctuary: not on the shore at the
-- clearing's edge, nor on a way out, which goes on to the sanctuary
local function is_wet(x, y)
	return in_disc(x, y, home.clear - SHORE) and not in_disc(x, y, home.r)
		and math.abs(x - home.x) > WAY_HALF and math.abs(y - home.y) > WAY_HALF;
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

-- A WAY OUT, toward dx, dy: a slope a man walks up, a block higher each
-- block out, open to the sky, until it comes out on the ground.
local function cut_way(dx, dy)
	local n = 0;
	for step = 1 - WAY_IN, FLOOR do
		local floor = FLOOR - math.max(0, step);
		local out = math.ceil(home.clear) + step;
		local row, buried = {}, false;
		for side = -WAY_HALF, WAY_HALF do
			local x = dx ~= 0 and (dx > 0 and home.x + out - 1 or home.x - out) or home.x + side;
			local y = dy ~= 0 and (dy > 0 and home.y + out - 1 or home.y - out) or home.y + side;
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

-- The clearing cut round the survivors' tent, kept whole inside the map, and
-- the tent put on its floor. What hung on what is gone falls with it: the
-- server's own collapse, at the end of the session.
local function lay_sanctuary()
	local tent = get_tentloc()[SURVIVORS];
	local r = math.max(6, math.floor(zombie_sanctuary_size)) / 2;
	local clear = r + math.max(0, math.floor(zombie_sanctuary_margin));
	local function fit(at)
		return math.max(math.ceil(clear), math.min(MAP_SIZE - math.ceil(clear), math.floor(at)));
	end
	home = {x = fit(tent.x), y = fit(tent.y), r = r, clear = clear};
	local n = 0;
	bdestroy_session(function()
		each_column(clear, function(x, y) n = n + open_column(x, y, is_wet(x, y) and SEA or FLOOR); end);
		for _, d in ipairs(WAYS) do n = n + cut_way(d[1], d[2]); end
	end);
	lay_floor(FLOOR, SAFE_COLOR, function(x, y) return in_disc(x, y, r); end);
	lay_floor(FLOOR, SHORE_COLOR, function(x, y) return not in_disc(x, y, r) and not is_wet(x, y); end);
	move_tent(SURVIVORS, {x = home.x, y = home.y, z = FLOOR});
	log("zombie_sanctuary: the sanctuary is at %d, %d: %d blocks cleared", home.x, home.y, n);
end

-- WHERE A CRATE MAY BE: the floors a survivor walks to from the sanctuary and
-- back, dry-shod or not, but in the clearing and in the water; one column in
-- CRATE_GRID each way will do. By their distance d from the sanctuary, the nearest first.
-- Read as the map loads, since it takes a while (lib_walk); a crate is put
-- where one still stands.
local CRATE_GRID = 4;
local crate_places = {};
local function find_crate_places(dry)
	crate_places = {};
	walk_land({x = home.x, y = home.y, z = FLOOR}, {x0 = 1, y0 = 1, x1 = MAP_SIZE - 2, y1 = MAP_SIZE - 2}, function(x, y, z)
		if (x % CRATE_GRID == 0 and y % CRATE_GRID == 0 and z < SEA and not in_disc(x, y, home.clear)) then
			crate_places[#crate_places + 1] = {x = x + 0.5, y = y + 0.5, z = z,
				d = horde.distance(home, {x = x + 0.5, y = y + 0.5})};
		end
	end, true, dry);
	table.sort(crate_places, function(a, b) return a.d < b.d; end);
end

-- how far the farthest of them is
local function crates_reach()
	local n = #crate_places;
	return n > 0 and crate_places[n].d or 0;
end

-- THE WATER of this map: acid, or as the map has it. The crates of acid are
-- on land one gets to dry; where that ends DRY_LEAST from the sanctuary, and
-- goes on across the water, the water is let be and the crates are there.
-- (A map's own water_damage is the map's to say.)
local DRY_LEAST = 64;
local acid_map = nil;        -- the metadata water_damage was put in
local acid = false;          -- does the water of this map hurt

-- the water as the map has it: was it the mode's?
local function drain_acid()
	local ours = acid_map ~= nil and acid_map == get_map_meta();
	if (ours) then acid_map.water_damage = nil; end
	acid_map = nil;
	return ours;
end

local function pour_water()
	drain_acid();
	local meta = get_map_meta();
	local own = tonumber(meta.water_damage) or 0;
	acid = own > 0 or zombie_sanctuary_acid > 0;
	find_crate_places(acid);
	if (acid and crates_reach() < DRY_LEAST) then
		local dry, reach = crate_places, crates_reach();
		find_crate_places(false);
		if (crates_reach() > reach) then
			acid = own > 0;
			log("zombie_sanctuary: dry land goes %.0f blocks from the sanctuary, the crates are across the water, which %s",
				reach, acid and "hurts" or "is harmless");
		else
			crate_places = dry;
		end
	end
	if (acid and own <= 0) then
		meta.water_damage, acid_map = zombie_sanctuary_acid, meta;
	end
	local anon = get_anon_pid();
	set_block_color(anon, acid and ACID_COLOR or WATER_COLOR);
	local function pour(x, y)
		if (not is_solid({x = x, y = y, z = FLOOR})) then block_action({x = x, y = y, z = SEA}, 0, anon); end
	end
	if (acid) then
		for x = 0, MAP_SIZE - 1 do for y = 0, MAP_SIZE - 1 do pour(x, y); end end
	else
		each_column(home.clear, pour);
	end
	log("zombie_sanctuary: %d places for a crate, up to %.0f blocks away", #crate_places, crates_reach());
end

-- The last thing before the core ends the load: the tents are where the
-- modes below and the map's own data put them, and neither the clients nor
-- the bot engine have been given the map.
function mod.late.before.finish_map_load()
	server_edit(lay_sanctuary);
	server_edit(pour_water);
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

-- a place to stand in the sanctuary, drawn: there is always the tent's room
local function sanctuary_place()
	local places = {};
	each_column(home.r, function(x, y) places[#places + 1] = lowest_place(x, y); end);
	return places[math.random(#places)];
end

-- a survivor always comes in the sanctuary, at his join, after a death and
-- at a wave's end
function mod.get_spawn_position(pid)
	if (home ~= nil and get_next_team(pid) == SURVIVORS) then
		return sanctuary_place();
	end
	return mod.next.get_spawn_position(pid);
end

-- NOTHING HURTS WHO IS IN IT: a zombie's spade, a grenade, the fall into it,
-- water that hurts (the map's water_damage). What gives health goes on (a
-- damage under 0).
local function is_safe(pid, hp)
	return hp > 0 and get_team(pid) == SURVIVORS and in_sanctuary(get_position(pid));
end

function mod.damage_player(pid, hp, type, damager)
	if (is_safe(pid, hp)) then return; end
	return mod.next.damage_player(pid, hp, type, damager);
end

function mod.damage_player_directional(pid, hp, pos, type, damager)
	if (is_safe(pid, hp)) then return; end
	return mod.next.damage_player_directional(pid, hp, pos, type, damager);
end

-- The survivors' tent is in it to be seen, and gives nothing: no restock
-- (restock.lua), and no capture in ctf's way either (bring_home, below)
function mod.tent_in_range(pos, tent)
	if (home ~= nil) then return false; end
	return mod.next.tent_in_range(pos, tent);
end

-- in the clearing nobody edits, nor does the world: but the survivors, in
-- the sanctuary, clear of the tent
function mod.may_edit_block(who, pos, type)
	if (home ~= nil and in_disc(pos.x, pos.y, home.clear)
	    and not (in_sanctuary(pos) and not in_tent_room(pos) and who ~= nil and get_team(who) == SURVIVORS)) then
		return false;
	end
	return mod.next.may_edit_block(who, pos, type);
end

-- The sanctuary, told to the engine: no zombie's route or step enters it,
-- and whoever is in it is no target (the setting `zone`, noentry). Its disc
-- as boxes about its middle, each the full depth of its outermost columns; the
-- engine holds 32, a disc 100 across.
local function tell_sanctuary()
	local boxes, deep = {}, 0;
	for a = math.ceil(home.r), 1, -1 do
		local b = 0;
		while (in_disc(home.x + a - 1, home.y + b, home.r)) do b = b + 1; end
		if (b > deep) then
			deep = b;
			boxes[#boxes + 1] = string.format("%d %d %d %d noentry team %d",
				home.x - a, home.y - b, home.x + a - 1, home.y + b - 1, ZOMBIES);
		end
	end
	botlink_set("zone", table.concat(boxes, "; "));
end

-- The four ways out, told to the zombies' tree (`@gate1` to `@gate4`): with
-- nobody to go for they wait before one after another. Each GATE_OFF out of
-- the clearing, nearer where that is water or past the map's edge; the shore
-- is neither
local function tell_gates()
	for i, d in ipairs(WAYS) do
		for off = GATE_OFF, 0, -1 do
			local out = math.ceil(home.clear) - 1 + off;
			local x = home.x + d[1] * out - (d[1] < 0 and 1 or 0);
			local y = home.y + d[2] * out - (d[2] < 0 and 1 or 0);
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

-- a zombie does not stay in it: it is no cover from the survivors' guns, and
-- none to wait in for one who comes out
local function burn()
	for _, pid in ipairs(horde.living_zombies()) do
		if (in_sanctuary(get_position(pid))) then
			damage_player(pid, BURN, KILL_FALL, pid);
		end
	end
end

--================================ THE RUN =============================--

local TELL_WAVE = {120, 60, 30, 10};         -- seconds left of a wave that are told
local CRATE_SPREAD = 32;                     -- a crate is so many blocks farther than asked at most
local CRATE_DRAWS = 64;

local game = nil;       -- the waves of the game being played (lib_horde), or nil: none yet
local lives = 0;        -- how many more waves may be lost, the last one the game

-- A place for the wave's crate: about as far as the wave asks, or as the
-- land goes, that no survivor sees. On a map with none, the foot of the way
-- out toward its middle.
local function crate_place()
	local n = #crate_places;
	if (n == 0) then
		local out = math.ceil(home.clear);
		return {x = (home.x < MAP_SIZE / 2 and home.x + out or home.x - out - 1) + 0.5, y = home.y + 0.5, z = 0};
	end
	local want = math.min(zombie_sanctuary_run + zombie_sanctuary_run_growth * (game.wave - 1), crate_places[n].d - CRATE_SPREAD);
	local first = 1;
	while (crate_places[first].d < want) do first = first + 1; end
	local last = first;
	while (last < n and crate_places[last + 1].d <= want + CRATE_SPREAD) do last = last + 1; end
	local people, place = horde.living_survivors(), nil;
	for _ = 1, CRATE_DRAWS do
		local at = crate_places[math.random(first, last)];
		local stands = is_solid({x = math.floor(at.x), y = math.floor(at.y), z = at.z})
			and not is_solid({x = math.floor(at.x), y = math.floor(at.y), z = at.z - 1});
		if (stands or place == nil) then
			local seen = false;
			for _, pid in ipairs(people) do
				seen = seen or horde.sees(pid, {x = at.x, y = at.y, z = at.z - EYE});
			end
			place = at;
			if (stands and not seen) then return place; end
		end
	end
	return place;
end

-- Dropped far out in the acid it would be out of reach for good: it washes up
-- on the nearest dry land. In the water round the sanctuary, a few steps
-- wide, it stays.
function mod.drop_intel(pid, pos)
	if (acid and pos.z >= SEA and pos.x < MAP_SIZE and get_intelloc()[CRATE] == pid and not in_disc(pos.x, pos.y, home.clear)) then
		local fell, best = pos, math.huge;
		for _, at in ipairs(crate_places) do
			local d = horde.distance(fell, at);
			if (d < best) then best, pos = d, objgrav({x = at.x, y = at.y, z = at.z}); end
		end
	end
	return mod.next.drop_intel(pid, pos);
end

-- the crate is in the sanctuary, carried by him
local function win_wave(pid)
	if (game.wave >= game.waves) then
		horde.announce(survived_msg, {team = get_team_name(SURVIVORS)});
		horde.win(SURVIVORS, pid);
		return;
	end
	capture_intel(pid, false);
	horde.park(CRATE);
	game.wave = game.wave + 1;
	horde.wave_over(won_msg, {});
	for _, other in ipairs(horde.living_survivors()) do restock(other); end      -- and all his health
end

local function lose_wave(msg)
	lives = lives - 1;
	if (lives <= 0) then
		horde.announce(lost_msg, {team = get_team_name(ZOMBIES)});
		horde.win(ZOMBIES);
		return;
	end
	horde.park(CRATE);
	horde.wave_over(msg, {lives = lives});
	for pid in piditer(PID_BROADCAST) do
		if (is_connected(pid) and is_joined(pid) and get_team(pid) == SURVIVORS) then
			spawn_player(pid, get_spawn_position(pid));
		end
	end
end

-- the square of the client's map it is in: A1 to H8
local function grid_square(pos)
	return string.char(65 + math.floor(pos.x / 64)) .. (1 + math.floor(pos.y / 64));
end

local function crate_told(pos, secs)
	return {wave = game.wave, waves = game.waves, grid = grid_square(pos), secs = secs};
end

local RUN = {
	tree = "survivor",
	out_msg = out_msg,
	may_carry = function(pid) return game.phase == "wave" and get_team(pid) == SURVIVORS; end,
	keep_off = function(pos) return in_disc(pos.x, pos.y, home.clear); end,
	-- the crate as long as it lies, for half of them to be there when it is
	-- come for; once somebody has it they are all after him
	held_place = function()
		local crate = get_intelloc()[CRATE];
		if (game.phase ~= "wave" or type(crate) == "number") then return nil; end
		return {x = crate.x, y = crate.y, z = crate.z - EYE};
	end,
	welcome = function(pid)
		l10n_send_chat(pid, welcome_msg, {waves = game.waves});
		if (acid) then l10n_send_chat(pid, acid_msg, {}); end
	end,
	start = function(waves)
		game = waves;
		lives = math.max(1, math.floor(zombie_sanctuary_lives));
	end,
	-- every tick: he runs through it in less than a second
	tick = function(now)
		local carrier = get_intelloc()[CRATE];
		if (game.phase == "wave" and type(carrier) == "number" and in_sanctuary(get_position(carrier))) then
			win_wave(carrier);
		end
	end,
	second = burn,
	wave_begins = function(now)
		local at = objgrav(crate_place());
		drop_move_intel(CRATE, at);
		horde.announce(wave_msg, crate_told(at, zombie_sanctuary_wave_secs));
		return zombie_sanctuary_wave_secs;
	end,
	wave_second = function(now)
		if (now >= game.ends) then
			lose_wave(time_up_msg);
		elseif (#horde.living_survivors() == 0) then
			lose_wave(all_dead_msg);
		else
			horde.tell_left(now, TELL_WAVE, left_msg, {});
		end
	end,
	wave_state = function(pid, now)
		local crate = get_intelloc()[CRATE];
		l10n_send_chat(pid, wave_msg, crate_told(
			type(crate) == "number" and get_position(crate) or crate, math.max(0, math.ceil(game.ends - now))));
		l10n_send_chat(pid, lives_msg, {lives = lives});
	end,
};

function mod.after.finish_map_load()
	tell_sanctuary();
	tell_gates();
	RUN.waves = math.max(1, math.floor(zombie_sanctuary_waves));
	horde.play(RUN);
end

function mod.on_unload()
	botlink_set("zone", "clear");
	forget_gates();
	if (drain_acid()) then
		botlink_set("water", "safe");
		botlink_set("water.damage", "0");
	end
end

return mod;
