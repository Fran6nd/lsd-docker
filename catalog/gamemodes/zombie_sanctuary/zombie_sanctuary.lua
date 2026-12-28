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
--                   a way out cut on each of its four sides. Nothing hurts a
--                   survivor who is in the disc, at whatever height. A zombie
--                   may neither build nor dig in the clearing, and burns in
--                   the disc. The survivors build in the disc, but where the
--                   tent stands, so that there is always room to spawn; in
--                   the ring round it nobody does. It gives nothing by itself,
--                   neither rounds nor health: the crate does. The engine is
--                   told it as a zone with no entry for the zombies: they
--                   go round it, and a survivor in it is nobody to them.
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
-- The survivors' bots are of the tree survivor.bt: they fetch the crate and
-- go with its carrier. The zombies, with nobody they know of -- all dead,
-- hidden, or in the sanctuary -- wait round the crate.
--
-- zombie_sanctuary_waves = 0 is THE CLASSIC GAME: no sanctuary and no crate,
-- zombie_zombies zombies all the time, for zombie_sanctuary_minutes, and the
-- better score wins -- the survivors on a tie, having outlasted the clock.
-- Which of the two is played is
-- read as a map begins: the clearing is cut before anybody has the map. On a
-- server the mode is loaded onto while it runs, it is the classic game until
-- the next map.
local mod = init_mod();
require "lib_bulk_destroy";

getcfg("zombie_sanctuary_waves", 10, "Waves of zombies to fight from the sanctuary (0: the classic game, a fixed count of zombies until the time is up, and the score wins). Read as a map begins.");
getcfg("zombie_sanctuary_wave_secs", 240, "Seconds the survivors have to bring a wave's crate to the sanctuary.");
getcfg("zombie_sanctuary_lives", 3, "Waves the survivors may lose (the time up, or all of them dead at once): the last one lost, the zombies win.");
getcfg("zombie_sanctuary_run", 64, "Blocks from the sanctuary to the first wave's crate.");
getcfg("zombie_sanctuary_run_growth", 24, "Blocks farther each wave's crate is than the one before's (as far as the land goes).");
getcfg("zombie_sanctuary_size", 16, "Blocks across of the sanctuary, the safe disc at the foot of the map where the survivors' tent was (6 at least, to hold the tent). Read as a map begins.");
getcfg("zombie_sanctuary_margin", 8, "Blocks of open ground kept clear, up to the sky, round the sanctuary: nobody builds there. Read as a map begins.");
getcfg("zombie_sanctuary_minutes", 10, "Minutes a round of the classic game (zombie_sanctuary_waves 0) lasts.");

local SURVIVORS, ZOMBIES, EYE = horde.SURVIVORS, horde.ZOMBIES, horde.EYE;
local CRATE = ZOMBIES;       -- the intel the survivors can carry
local MAP_SIZE = 512;
local SEA = 63;
local TELL_EVERY = 60;       -- seconds between the classic game's score lines

local classic_welcome_msg = {
	en = "ZOMBIE: the %(zombies) are bots with spades only, and they run at you. Shoot them down; the best score when the time is up wins.",
};
local score_msg = {
	en = "%(survivors) %(s) - %(z) %(zombies), %(left) left",
};
local win_msg = {
	en = "%(team) wins, %(s) - %(z)!",
};
local welcome_msg = {
	en = "ZOMBIE: %(waves) waves of bots with spades only. Each wave, bring the supply crate (the intel) back to the sanctuary round your tent. Nothing can hurt you in there.",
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
-- its radius r, and that of the clearing. nil in the classic game.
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
local WAY_HALF = 2;          -- a way out is so many blocks wide each side of its middle one
local WAY_IN = 3;            -- it begins so many blocks inside the clearing, whose edge is round
local BURN = 25;             -- health a zombie in the sanctuary loses a second
local KILL_FALL = 4;         -- KillType, protocol.h: what the map does to a player
local SAFE_COLOR = {r = 214, g = 224, b = 232};    -- the sanctuary's floor
local CLEAR_COLOR = {r = 44, g = 92, b = 120};     -- and the ring's round it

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

local function paint_floor(r, color)
	local anon = get_anon_pid();
	set_block_color(anon, color);
	each_column(r, function(x, y) block_action({x = x, y = y, z = FLOOR}, 0, anon); end);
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
	local began, n = os.clock(), 0;
	bdestroy_session(function()
		each_column(clear, function(x, y) n = n + open_column(x, y, FLOOR); end);
		for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do n = n + cut_way(d[1], d[2]); end
	end);
	paint_floor(clear, CLEAR_COLOR);
	paint_floor(r, SAFE_COLOR);
	move_tent(SURVIVORS, {x = home.x, y = home.y, z = FLOOR});
	log("zombie_sanctuary: the sanctuary is at %d, %d: %d blocks cleared in %.0f ms", home.x, home.y, n,
		1000 * (os.clock() - began));
end

-- WHERE A CRATE MAY BE: the floors a survivor walks to from the sanctuary and
-- back, but in the clearing and in the water; one column in CRATE_GRID each
-- way will do. By their distance d from the sanctuary, the nearest first.
-- Read as the map loads, since it takes a while (lib_walk); a crate is put
-- where one still stands.
local CRATE_GRID = 4;
local crate_places = {};
local function find_crate_places()
	local began = os.clock();
	crate_places = {};
	walk_land({x = home.x, y = home.y, z = FLOOR}, {x0 = 1, y0 = 1, x1 = MAP_SIZE - 2, y1 = MAP_SIZE - 2}, function(x, y, z)
		if (x % CRATE_GRID == 0 and y % CRATE_GRID == 0 and z < SEA and not in_disc(x, y, home.clear)) then
			crate_places[#crate_places + 1] = {x = x + 0.5, y = y + 0.5, z = z,
				d = horde.distance(home, {x = x + 0.5, y = y + 0.5})};
		end
	end, true);
	table.sort(crate_places, function(a, b) return a.d < b.d; end);
	local n = #crate_places;
	log("zombie_sanctuary: %d places for a crate, up to %.0f blocks away, found in %.0f ms", n,
		n > 0 and crate_places[n].d or 0, 1000 * (os.clock() - began));
end

-- The last thing before the core ends the load: the tents are where the
-- modes below and the map's own data put them, and neither the clients nor
-- the bot engine have been given the map.
function mod.late.before.finish_map_load()
	home = nil;
	if ((tonumber(zombie_sanctuary_waves) or 0) >= 1) then
		server_edit(lay_sanctuary);
		find_crate_places();
	end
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
-- at a wave's end; in the classic game, by his tent as in ctf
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
-- engine holds 32, a disc 100 across. None in the classic game.
local function tell_sanctuary()
	local boxes = {};
	if (home ~= nil) then
		local deep = 0;
		for a = math.ceil(home.r), 1, -1 do
			local b = 0;
			while (in_disc(home.x + a - 1, home.y + b, home.r)) do b = b + 1; end
			if (b > deep) then
				deep = b;
				boxes[#boxes + 1] = string.format("%d %d %d %d noentry team %d",
					home.x - a, home.y - b, home.x + a - 1, home.y + b - 1, ZOMBIES);
			end
		end
	end
	botlink_set("zone", #boxes > 0 and table.concat(boxes, "; ") or "clear");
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

local game = nil;       -- the waves of the game being played (lib_horde), or nil: the classic one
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

-- ctf's tick asks for every player who walks over an intel: a survivor gets
-- the crate, and nobody anything else (not chaining is the veto)
function mod.pickup_intel(pid)
	if (game ~= nil and game.phase == "wave" and get_team(pid) == SURVIVORS) then
		return mod.next.pickup_intel(pid);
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
	keep_off = function(pos) return in_disc(pos.x, pos.y, home.clear); end,
	welcome = function(pid)
		l10n_send_chat(pid, welcome_msg, {waves = game.waves});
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

--=========================== THE CLASSIC GAME =========================--

local ends_at, next_tell;

-- the points as the messages have them
local function score(args)
	args.s, args.z = horde.points[SURVIVORS], horde.points[ZOMBIES];
	return args;
end

local CLASSIC = {
	tree = "tdm",
	welcome = function(pid)
		l10n_send_chat(pid, classic_welcome_msg, {zombies = get_team_name(ZOMBIES)});
	end,
	start = function()
		game = nil;
		local now = get_time();
		ends_at = now + 60 * zombie_sanctuary_minutes;
		next_tell = now + TELL_EVERY;
	end,
	tick = function(now)
		if (now >= ends_at) then
			local team = horde.points[ZOMBIES] > horde.points[SURVIVORS] and ZOMBIES or SURVIVORS;
			l10n_send_chat(PID_BROADCAST, win_msg, score{team = get_team_name(team)});
			horde.win(team);
		elseif (now >= next_tell) then
			next_tell = now + TELL_EVERY;
			local secs = math.ceil(ends_at - now);
			l10n_send_chat(PID_BROADCAST, score_msg, score{
				survivors = get_team_name(SURVIVORS), zombies = get_team_name(ZOMBIES),
				left = string.format("%d:%02d", math.floor(secs / 60), secs % 60)});
		end
	end,
};

local function begin()
	tell_sanctuary();
	RUN.waves = math.floor(zombie_sanctuary_waves);
	horde.play(home ~= nil and RUN or CLASSIC);
end

function mod.after.finish_map_load()
	begin();
end

function mod.on_load()
	masterlist_set_gamemode("zombie_sanctuary");
	begin();
end

function mod.on_unload()
	botlink_set("zone", "clear");
end

return mod;
