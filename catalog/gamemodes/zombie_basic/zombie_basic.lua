-- zombie_basic.lua -- Kill the horde, wave after wave
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- One game of lib_horde's: what a zombie is and does, the teams, the points
-- and the clock of the waves are there. There is no place to hold and nothing
-- to fetch: the tents, the spawns and the restock are ctf's.
--
--   a wave          so many zombies, and no more: zombie_basic_wave_size in
--                   the first, zombie_basic_wave_growth more in each, a tenth
--                   more for each survivor beyond the first, twice as many at
--                   most (wave_size). It has no clock.
--   won             they are all dead: the dead survivors are back, and
--                   after a break the next one comes.
--   the end         the last wave won, the survivors win; no survivor alive
--                   in a wave, the zombies do. The points decide nothing.
--
-- zombie_basic_waves = 0 is THE CLASSIC GAME: zombie_zombies zombies all the
-- time, for zombie_basic_minutes, and the better score wins -- the survivors
-- on a tie, having outlasted the clock. Which of the two is played is read as
-- a map begins. The survivors' bots fight as in tdm in both, and the zombies,
-- with nobody they know of, go looking about the survivors' base.
local mod = init_mod();

getcfg("zombie_basic_waves", 10, "Waves of zombies to kill (0: the classic game, a fixed count of zombies until the time is up, and the score wins). Read as a map begins.");
getcfg("zombie_basic_wave_size", 15, "Zombies to kill in the first wave (a tenth more for each survivor beyond the first, twice as many at most).");
getcfg("zombie_basic_wave_growth", 10, "Zombies more in each wave than in the one before.");
getcfg("zombie_basic_minutes", 10, "Minutes a round of the classic game (zombie_basic_waves 0) lasts.");

local SURVIVORS, ZOMBIES = horde.SURVIVORS, horde.ZOMBIES;
local TELL_EVERY = 60;       -- seconds between two tellings of the zombies left, or of the score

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
	en = "ZOMBIE: %(waves) waves of bots with spades only, each bigger than the one before. Kill them all; if you are all dead at once, the game is lost.",
};
local wave_msg = {
	en = "Wave %(wave) of %(waves): %(count) zombies",
};
local left_msg = {
	en = "Wave %(wave) of %(waves): %(count) zombies left",
};
local cleared_msg = {
	en = "Wave cleared! Wave %(wave) of %(waves) in %(secs) s.",
};
local out_msg = {
	en = "You are out until the wave is over.",
};
local lost_msg = {
	en = "Nobody is left alive: %(team) wins!",
};
local survived_msg = {
	en = "The last wave is cleared: %(team) wins!",
};

--=============================== THE WAVES ============================--

local CROWD_SHARE, CROWD_MOST = 0.1, 2;      -- a wave is bigger by so much a survivor, to so many times
local FEW = 4;                               -- under so many zombies left, a wave can be waiting for stuck ones
local STALL_SECS, STALL_SECS_MANY = 45, 120; -- without a sign of life of it: with few left, with more
local REACH = 4;                             -- blocks between two who can come to blows

local game = nil;           -- the waves of the game being played (lib_horde)
local next_tell = 0;        -- when the zombies left, or the score, are told
local stirred = 0;          -- when the wave last showed it is alive (unstall)

local function wave_size(survivors)
	local crowd = math.min(CROWD_MOST, 1 + CROWD_SHARE * math.max(0, survivors - 1));
	return math.max(1, math.floor((zombie_basic_wave_size + zombie_basic_wave_growth * (game.wave - 1)) * crowd + 0.5));
end

local function wave_told()
	return {wave = game.wave, waves = game.waves, count = game.to_come + #horde.living_zombies()};
end

local function in_reach(pid, people)
	local a = get_position(pid);
	for _, other in ipairs(people) do
		local b = get_position(other);
		if ((a.x - b.x)^2 + (a.y - b.y)^2 + (a.z - b.z)^2 <= REACH * REACH) then
			return true;
		end
	end
	return false;
end

-- A zombie stuck in a hole or on an island nobody goes to would keep its
-- wave open for good. A wave shows it is alive when one of its zombies dies
-- or comes within reach of a survivor; one that has not for a while has
-- those it has left put down again, as if they came now. More than a few
-- left are given longer: they may only be on their way.
local function unstall(now, people)
	local alive = horde.living_zombies();
	for _, pid in ipairs(alive) do
		if (in_reach(pid, people)) then
			stirred = now;
			return;
		end
	end
	local left = game.to_come + #alive;
	if (now - stirred < (left < FEW and STALL_SECS or STALL_SECS_MANY)) then
		return;
	end
	stirred = now;
	for _, pid in ipairs(alive) do
		spawn_player(pid, get_spawn_position(pid));
	end
end

function mod.after.kill(pid)
	if (horde.is_zombie(pid)) then stirred = get_time(); end
end

local WAVES = {
	tree = "tdm",
	out_msg = out_msg,
	welcome = function(pid)
		l10n_send_chat(pid, welcome_msg, {waves = game.waves});
	end,
	start = function(waves)
		game = waves;
	end,
	wave_begins = function(now)
		game.to_come = wave_size(#horde.living_survivors());
		stirred, next_tell = now, now + TELL_EVERY;
		horde.announce(wave_msg, wave_told());
		return math.huge;
	end,
	wave_second = function(now)
		local people = horde.living_survivors();
		if (game.to_come + #horde.living_zombies() == 0) then
			if (game.wave >= game.waves) then
				horde.announce(survived_msg, {team = get_team_name(SURVIVORS)});
				horde.win(SURVIVORS);
				return;
			end
			game.wave = game.wave + 1;
			horde.wave_over(cleared_msg, {});
		elseif (#people == 0) then
			horde.announce(lost_msg, {team = get_team_name(ZOMBIES)});
			horde.win(ZOMBIES);
		else
			unstall(now, people);
			if (now >= next_tell) then
				next_tell = now + TELL_EVERY;
				l10n_send_chat(PID_BROADCAST, left_msg, wave_told());
			end
		end
	end,
	wave_state = function(pid)
		l10n_send_chat(pid, left_msg, wave_told());
	end,
};

--=========================== THE CLASSIC GAME =========================--

local ends_at = 0;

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
		local now = get_time();
		ends_at = now + 60 * zombie_basic_minutes;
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
	WAVES.waves = math.floor(zombie_basic_waves);
	horde.play(WAVES.waves >= 1 and WAVES or CLASSIC);
end

function mod.after.finish_map_load()
	begin();
end

function mod.on_load()
	begin();
end

return mod;
