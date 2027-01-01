-- zombie_sanctuary.lua -- Fetch each wave's crate through the zombies, back to a safe place
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- One game of lib_horde's: what a zombie is and does, the teams, the points
-- and the clock of the waves are there. Here is what the survivors play for.
-- They spawn in ONE SANCTUARY and, each wave, fetch a CRATE through the
-- zombies and carry it home:
--
--   the sanctuary   lib_sanctuary's, for the survivors, kept from the
--                   zombies: a safe disc where their tent was, acid round it
--                   and in all the map's water. It gives nothing by itself,
--                   neither rounds nor health: the crate does.
--   the crate       the zombies' intel, which a client shows on its map and
--                   a survivor picks up by walking over it. Each wave puts it
--                   out on dry land one can walk to from the sanctuary and
--                   back, where no survivor sees it: zombie_sanctuary_run
--                   blocks away in the first wave, zombie_sanctuary_run_growth
--                   farther each wave. Where its carrier falls it stays. No
--                   crate asks for a way through the acid.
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
-- A game begins with a map: the sanctuary is laid before anybody has it. On a
-- server the mode is loaded onto while it runs there is none until the next.
local mod = init_mod();

getcfg("zombie_sanctuary_waves", 10, "Waves of zombies, each with a crate to bring home. Read as a map begins.");
getcfg("zombie_sanctuary_wave_secs", 240, "Seconds the survivors have to bring a wave's crate to the sanctuary.");
getcfg("zombie_sanctuary_lives", 3, "Waves the survivors may lose (the time up, or all of them dead at once): the last one lost, the zombies win.");
getcfg("zombie_sanctuary_run", 160, "Blocks from the sanctuary to the first wave's crate.");
getcfg("zombie_sanctuary_run_growth", 16, "Blocks farther each wave's crate is than the one before's (as far as the land goes).");
getcfg("zombie_sanctuary_size", 16, "Blocks across of the sanctuary, the safe disc at the foot of the map where the survivors' tent was (6 at least, to hold the tent). Read as a map begins.");
getcfg("zombie_sanctuary_margin", 8, "Blocks kept clear, up to the sky, round the sanctuary, where nobody builds: water, a bridge over it on each side, and a dry shore two blocks wide at its edge. Read as a map begins.");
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

--================================ THE RUN =============================--

local TELL_WAVE = {120, 60, 30, 10};         -- seconds left of a wave that are told
local CRATE_SPREAD = 32;                     -- a crate is so many blocks farther than asked at most
local CRATE_DRAWS = 64;

-- The sanctuary of this map (sanctuary.lay), nil before the first. A crate may
-- be where its land is, as long as that stands.
local home = nil;
local game = nil;       -- the waves of the game being played (lib_horde), or nil: none yet
local lives = 0;        -- how many more waves may be lost, the last one the game

function mod.late.before.finish_map_load()
	home = sanctuary.lay{safe = SURVIVORS, shut = ZOMBIES, size = zombie_sanctuary_size,
		margin = zombie_sanctuary_margin, acid = zombie_sanctuary_acid};
	local n = #home.land;
	log("zombie_sanctuary: %d places for a crate, up to %.0f blocks away", n, n > 0 and home.land[n].d or 0);
end

-- A place for the wave's crate: about as far as the wave asks, or as the
-- land goes, that no survivor sees. On a map with none, the foot of the way
-- out toward its middle.
local function crate_place()
	local land = home.land;
	local n = #land;
	if (n == 0) then
		local out = math.ceil(home.clear);
		return {x = (home.x < MAP_SIZE / 2 and home.x + out or home.x - out - 1) + 0.5, y = home.y + 0.5, z = 0};
	end
	local want = math.min(zombie_sanctuary_run + zombie_sanctuary_run_growth * (game.wave - 1), land[n].d - CRATE_SPREAD);
	local first = 1;
	while (land[first].d < want) do first = first + 1; end
	local last = first;
	while (last < n and land[last + 1].d <= want + CRATE_SPREAD) do last = last + 1; end
	local people, place = horde.living_survivors(), nil;
	for _ = 1, CRATE_DRAWS do
		local at = land[math.random(first, last)];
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
	if (home ~= nil and home.acid and pos.z >= SEA and pos.x < MAP_SIZE and get_intelloc()[CRATE] == pid
	    and not sanctuary.clears(pos)) then
		local fell, best = pos, math.huge;
		for _, at in ipairs(home.land) do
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
	keep_off = sanctuary.clears,
	-- the crate as long as it lies, for half of them to be there when it is
	-- come for; once somebody has it they are all after him
	held_place = function()
		local crate = get_intelloc()[CRATE];
		if (game.phase ~= "wave" or type(crate) == "number") then return nil; end
		return {x = crate.x, y = crate.y, z = crate.z - EYE};
	end,
	welcome = function(pid)
		l10n_send_chat(pid, welcome_msg, {waves = game.waves});
		if (home.acid) then l10n_send_chat(pid, acid_msg, {}); end
	end,
	start = function(waves)
		game = waves;
		lives = math.max(1, math.floor(zombie_sanctuary_lives));
	end,
	-- every tick: he runs through it in less than a second
	tick = function(now)
		local carrier = get_intelloc()[CRATE];
		if (game.phase == "wave" and type(carrier) == "number" and sanctuary.holds(get_position(carrier))) then
			win_wave(carrier);
		end
	end,
	second = sanctuary.burn,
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
	RUN.waves = math.max(1, math.floor(zombie_sanctuary_waves));
	horde.play(RUN);
end

mod.on_unload = sanctuary.lift;

return mod;
