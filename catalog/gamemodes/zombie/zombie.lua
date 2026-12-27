-- zombie.lua -- People against a horde of bots with spades
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- ctf underneath, for what a team game needs and the protocol only has
-- in ctf terms: the tents (spawns, restock) and the team score the
-- client shows. The intel is not played: it is parked in a corner and
-- nobody can pick it up.
--
-- THE GAME (zombie_waves, 10). The survivors spawn in ONE SANCTUARY and
-- fight waves of zombies from it:
--
--   the sanctuary   a disc zombie_sanctuary_size blocks across, where the
--                   survivors' tent was, on the bottom of the map (z 63:
--                   nothing digs under it). As a map loads, everything over
--                   it and zombie_sanctuary_margin blocks round it is taken
--                   away, up to the sky: THE CLEARING (lay_sanctuary), with
--                   a way out cut on each of its four sides. Nothing hurts a
--                   survivor who is in the disc, at whatever height. A zombie
--                   may neither build nor dig in the clearing, and burns in
--                   the disc. The survivors build in the disc; in the
--                   ring round it nobody does. A survivor in the disc
--                   is restocked, and healed slowly: a restock there gives
--                   no health (the core's gives it all). The dead come back
--                   in it.
--   the build phase zombie_build_secs before the first wave, from the
--                   first person's coming: no zombie, time to fortify.
--   a wave          a BUDGET of zombies to kill (zombie_wave_size, and
--                   zombie_wave_growth more each wave; a tenth more for
--                   each survivor alive beyond the first, twice at most),
--                   of which only some are alive at once: ten in the first
--                   wave, three more each wave, zombie_zombies at most.
--                   The others come as those die. The last wave's are of
--                   level zombie_level, each wave before it one less (1 at
--                   least). However a zombie dies, it is one less.
--   the break       zombie_wave_break seconds once the last is dead:
--                   everybody restocked and healed, the dead back.
--   the end         the last wave cleared, the survivors win.
--
-- A game is for somebody: with no person among the survivors there is
-- none, and it begins again, from the build phase, with the next to come.
-- A wave cannot be stalled by zombies stuck where nobody finds them: see
-- unstall.
--
-- zombie_waves = 0 is THE CLASSIC GAME: zombie_zombies zombies all the
-- time, for zombie_minutes, and the better score wins. What follows is
-- true of both, but where it says which. Which of the two is played is
-- read as a map begins: the clearing is cut before anybody has the map. On a
-- server the mode is loaded onto while it runs, it is the classic game until
-- the next map.
--
-- TWO TEAMS. Team 1, the survivors: people, and by zombie_survivor_bots
-- some bots of tdm's tree. Team 2, the zombies: bots, and nobody else --
-- a person who asks for it, by the join, a team change, /switch,
-- team_balance or a team held and released, stays a survivor and is told
-- why (lib_team_lock, the range's rule too). The teams' names are
-- settings; the zombies' is "Zombie" unless said otherwise.
--
-- THE ZOMBIES are engine bots (lib_botlink) of the tree zombie.bt, in the
-- classic game kept at zombie_zombies once a second, as engine_bots keeps
-- its count. What
-- they may NOT do is the server's to see to, and is not left to the
-- tree: they are born with no round (set_ammo) on every spawn, the only
-- tool they can hold is the spade (on_tool_change, in the late chain
-- where nothing above can undo it), they throw no grenade (on_grenade
-- stops), they put no block and dig none unless zombie_dig, which is on by
-- default (the one question every edit answers to, lib_block_filter:
-- may_edit_block, so what the map or the mode protects stays protected;
-- told to the bot's routes as its own `edit`, and to the tree as the
-- setting zombie_dig, which makes zombies with no way to a man -- on a
-- tower -- cut what he stands on, together: the word `fell`). What they
-- DO is the tree's: `fight` with no round in the gun is a chase to
-- arm's length and the spade.
--
-- WHERE THEY COME FROM. Not their tent: anywhere round the living
-- survivors that none of them sees, another place each time
-- (get_spawn_position, below). They need not see anybody to come: a
-- zombie KNOWS where every living survivor is, whatever it faces, through
-- walls and in the dark (the engine's setting `knows`).
--
-- NIGHT. Day or night is the mode's while it runs (zombie_night, live):
-- the night extension's sky, and its flashlights for the people. The
-- zombies carry no light and need none.
--
-- BY NIGHT A SURVIVOR CAN HIDE (zombie_night_stealth, on): the zombies
-- then know only who shows himself -- a flashlight lit, or a gun firing,
-- and for three seconds after (the engine's `knows=shown`). Whoever keeps
-- his light out is not known, and they have no eyes in the dark; night
-- vision, a light nobody else sees, lets him walk among them -- until he
-- shoots. Where he was last known is where they go and look.
--
-- WITH NOBODY THEY KNOW OF -- all dead, or hidden -- they go looking about
-- the survivors' base.
--
-- RESPAWNS. In the classic game a zombie comes back as any dead bot does,
-- by the core's timing; in a wave, when the wave has more to send. A
-- survivor, a person or a bot, after zombie_respawn seconds, and
-- zombie_respawn_growth more for each wave past the first. Where the mode
-- decides, the core's respawn is switched off (get_spawn_time 0, the one
-- value that is no unit) and the mode puts the player back itself.
--
-- THE SCORE. A kill of an enemy is zombie_zombie_points for the
-- survivors' team when it was a zombie, zombie_survivor_points for the
-- zombies' when it was a survivor; a team kill or a suicide is nothing.
-- With waves the points decide nothing. The classic round lasts
-- zombie_minutes; at its end the team with the higher score wins -- the
-- survivors on a tie, having outlasted the clock. Every win goes through
-- capture_intel's winning case: the client's own victory, then the next
-- map, as in tdm. (It is the only way to a team score from Lua,
-- and a capture's jingle once a game, at the win, is right.)
--
-- THE SCOREBOARD, for a client with Teams and Scores
-- (lib_teams_and_scores, which comes with the mode): it lists ONE team,
-- the survivors -- teams_scoreboard(1). The zombies are the map's second
-- team and an unlisted one: sent with their colour and name, drawn and
-- in the kill feed, but off the scoreboard, and their coming and going
-- makes no join or leave message. Two teams in all, so a client without
-- the extension plays as ever, on the two-team scoreboard it has always
-- had. Both teams' points are sent as their scores (scores_set_team),
-- with no score that wins: the waves, or the clock, end the round. Teams are a map's,
-- so on a server the mode is loaded onto while it runs, the scoreboard
-- changes at the next map.
local mod = init_mod();
require "lib_bulk_destroy";

getcfg("zombie_waves", 10, "Waves of zombies to fight from the sanctuary (0: the classic game, a fixed count of zombies until the time is up, and the score wins). Read as a map begins.");
getcfg("zombie_build_secs", 90, "Seconds without zombies to build and get ready, before the first wave.");
getcfg("zombie_wave_size", 15, "Zombies to kill in the first wave (a tenth more for each survivor beyond the first, twice as many at most).");
getcfg("zombie_wave_growth", 10, "Zombies more in each wave than in the one before.");
getcfg("zombie_wave_break", 25, "Seconds without zombies between two waves.");
getcfg("zombie_sanctuary_size", 16, "Blocks across of the sanctuary, the safe disc on the bottom of the map where the survivors' tent was (6 at least, to hold the tent). Read as a map begins.");
getcfg("zombie_sanctuary_margin", 8, "Blocks of open ground kept clear, up to the sky, round the sanctuary: nobody builds there. Read as a map begins.");
getcfg("zombie_sanctuary_heal", 3, "Health a survivor in the sanctuary gets back each time (0: none).");
getcfg("zombie_sanctuary_heal_secs", 3, "Seconds between two of those.");
getcfg("zombie_respawn_growth", 2, "Seconds more before a dead survivor respawns, for each wave past the first.");
getcfg("zombie_zombies", 20, "Zombies (bots, spade only) kept alive; with waves, the most alive at once.");
getcfg("zombie_night", false, "Night instead of day: the people have their flashlights, the zombies need no light.");
getcfg("zombie_night_stealth", true, "By night the zombies know only the survivors who show themselves: a flashlight lit, or a gun firing. Night vision does not show.");
getcfg("zombie_survivor_bots", 0, "Bots on the survivors' side, beside the people.");
getcfg("zombie_minutes", 10, "Minutes a round of the classic game (zombie_waves 0) lasts.");
getcfg("zombie_respawn", 10, "Seconds before a dead survivor respawns.");
getcfg("zombie_zombie_points", 1, "Points the survivors' team scores for a zombie killed.");
getcfg("zombie_survivor_points", 5, "Points the zombies' team scores for a survivor killed.");
getcfg("zombie_dig", true, "May the zombies dig: through what is in their way, and down what a man stands on out of their reach (a tower). Off: such a man is safe. They build nothing either way.");
getcfg("zombie_level", 10, "Skill level (1 to 10) of the bots; with waves, the last wave's zombies', one less for each wave before it.");
getcfg("zombie_team_name", "Zombie", "Name of the zombie team (9 bytes at most).");
getcfg("zombie_survivors_name", "Survivors", "Name of the people's team (9 bytes at most).");

local SURVIVORS, ZOMBIES = 1, 2;
local SPADE = 0;            -- lib_bot's TOOL.spade
local ZOMBIE_TREE = "zombie";      -- bot/trees/zombie.bt
local SURVIVOR_TREE = "tdm";       -- how a bot beside the people fights
local TELL_EVERY = 60;      -- seconds between the score lines

local welcome_msg = {
	en = "ZOMBIE: the %(zombies) are bots with spades only, and they run at you. Shoot them down; the best score when the time is up wins.",
};
local locked_msg = {
	en = "%(team) is the horde's team: only bots play it. You are on %(own).",
};
local respawn_msg = {
	en = "You respawn in %(secs) s.",
};
local score_msg = {
	en = "%(survivors) %(s) - %(z) %(zombies), %(left) left",
};
local win_msg = {
	en = "%(team) wins, %(s) - %(z)!",
};
local waves_welcome_msg = {
	en = "ZOMBIE: %(waves) waves of bots with spades only. Nothing can hurt you in the sanctuary, round your tent.",
};
local build_msg = {
	en = "Build phase: %(secs) s to build and get ready, no zombies until then.",
};
local coming_msg = {
	en = "Wave %(wave) of %(waves) in %(secs) s",
};
local wave_msg = {
	en = "Wave %(wave) of %(waves): %(count) zombies",
};
local left_msg = {
	en = "Wave %(wave) of %(waves): %(count) zombies left",
};
local cleared_msg = {
	en = "Wave %(wave) cleared! The next one in %(secs) s.",
};
local survived_msg = {
	en = "The last wave is cleared: %(team) wins!",
};

team_lock(ZOMBIES, locked_msg);

-- the game of waves being played, or nil: the classic game (THE WAVES,
-- below, has what is in it)
local game = nil;

--================================ TEAMS ==============================--

-- a name as the protocol holds it: 9 bytes, never a character cut in two
local function fit(name)
	name = string.sub(tostring(name), 1, 9);
	local i = #name;
	while (i > 1 and string.byte(name, i) >= 128 and string.byte(name, i) < 192) do
		i = i - 1;   -- back to the character's first byte
	end
	local lead = string.byte(name, i) or 0;
	local need = lead >= 240 and 3 or lead >= 224 and 2 or lead >= 192 and 1 or 0;
	if (#name - i < need) then
		name = string.sub(name, 1, i - 1);
	end
	return name;
end

local function name_teams()
	for team, want in pairs({[SURVIVORS] = zombie_survivors_name, [ZOMBIES] = zombie_team_name}) do
		want = fit(want);
		if (want ~= "" and get_team_name(team) ~= want) then
			set_team_name(team, want);
		end
	end
end

local function is_person(pid)
	return bot_is_bot == nil or not bot_is_bot(pid);
end

local function is_zombie(pid)
	return get_team(pid) == ZOMBIES and not is_person(pid);
end

--============================ WHAT A ZOMBIE IS ========================--

-- no round, in the gun or beside it: every (re)spawn restocks
function mod.after.spawn_player(pid)
	if (is_zombie(pid)) then
		set_ammo(pid, 0, 0);
	end
end

-- WHERE A ZOMBIE APPEARS. A column drawn round a living survivor, himself
-- drawn, so that the horde comes from every side and to all of them: no
-- nearer than SPAWN_NEAR to any, no farther than SPAWN_FAR from the one
-- drawn, on land (the sea is the map's floor, z 63), and hidden from every
-- one of them -- past the client's fog, or with blocks between his eyes
-- and the whole of the zombie, whichever way he looks: he may turn round.
-- On a map too open for that, the farthest of the places drawn. With
-- nobody alive to come for, anywhere on the map.
local SPAWN_NEAR, SPAWN_FAR = 32, 160;
local FOG = 128;             -- what a client draws, in blocks across the ground
local SPAWN_DRAWS = 64;
local MAP_SIZE = 512;
local SEA = 63;
local EYE = 2.251;           -- a standing man's eye over his floor

-- the land at a column, as the position of who stands on it, or nil
local function stand_on(x, y)
	x, y = math.floor(x), math.floor(y);
	if (x < 0 or y < 0 or x >= MAP_SIZE or y >= MAP_SIZE) then
		return nil;
	end
	for z = 0, SEA - 1 do
		if (is_solid({x = x, y = y, z = z})) then
			return {x = x + 0.5, y = y + 0.5, z = z - EYE};
		end
	end
	return nil;
end

local function ground_distance(a, b)
	return math.sqrt((a.x - b.x)^2 + (a.y - b.y)^2);
end

-- does he see any of who stands at `pos`: the head, or the feet
local function sees(pid, pos)
	return ground_distance(get_position(pid), pos) < FOG
		and (bot_can_see(pid, pos) or bot_can_see(pid, {x = pos.x, y = pos.y, z = pos.z + EYE - 0.25}));
end

local function living_survivors()
	local list = {};
	for pid in piditer(PID_BROADCAST) do
		if (is_connected(pid) and get_team(pid) == SURVIVORS and is_alive(pid)) then
			list[#list + 1] = pid;
		end
	end
	return list;
end

local function draw_column(at, spawn_far)
	if (at == nil) then
		return math.random(0, MAP_SIZE - 1), math.random(0, MAP_SIZE - 1);
	end
	local angle = math.random() * 2 * math.pi;
	local far = SPAWN_NEAR + math.random() * (spawn_far - SPAWN_NEAR);
	return at.x + far * math.cos(angle), at.y + far * math.sin(angle);
end

-- round `centre` where it is given, no farther than `spawn_far` from it
local function hidden_place(centre, spawn_far)
	local people = living_survivors();
	local best, best_near;
	for _ = 1, SPAWN_DRAWS do
		local around = people[math.random(math.max(1, #people))];
		local pos = stand_on(draw_column(centre or (around ~= nil and get_position(around) or nil),
			spawn_far or SPAWN_FAR));
		if (pos ~= nil) then
			local near, seen = math.huge, false;
			for _, pid in ipairs(people) do
				near = math.min(near, ground_distance(get_position(pid), pos));
				seen = seen or sees(pid, pos);
			end
			if (near >= SPAWN_NEAR and not seen) then
				return pos;
			end
			if (best == nil or near > best_near) then
				best, best_near = pos, near;
			end
		end
	end
	return best;
end

--============================ THE SANCTUARY ==========================--

local FULL_HP = 100;
local RESTOCK_EVERY = 8;     -- seconds, as at a tent (restock.lua)
local BODY = 3;              -- blocks of air a standing man needs over his floor
local WAY_HALF = 2;          -- a way out is so many blocks wide each side of its middle one
local WAY_IN = 3;            -- it begins so many blocks inside the clearing, whose edge is round
local BURN = 25;             -- health a zombie in the sanctuary loses a second
local KILL_FALL = 4;         -- KillType, protocol.h: what the map does to a player
local SAFE_COLOR = {r = 214, g = 224, b = 232};    -- the sanctuary's floor
local CLEAR_COLOR = {r = 44, g = 92, b = 120};     -- and the ring's round it
local restock_at = {};       -- survivor pid -> when the sanctuary restocks him next
local heal_at = {};          -- survivor pid in the sanctuary -> when it heals him next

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
-- block out (its first step, out of the water of the bottom, takes a jump),
-- open to the sky, until it comes out on the ground.
local function cut_way(dx, dy)
	local n = 0;
	for step = 1 - WAY_IN, SEA do
		local floor = SEA - math.max(0, step);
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
	each_column(r, function(x, y) block_action({x = x, y = y, z = SEA}, 0, anon); end);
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
		each_column(clear, function(x, y) n = n + open_column(x, y, SEA); end);
		for _, d in ipairs({{1, 0}, {-1, 0}, {0, 1}, {0, -1}}) do n = n + cut_way(d[1], d[2]); end
	end);
	paint_floor(clear, CLEAR_COLOR);
	paint_floor(r, SAFE_COLOR);
	move_tent(SURVIVORS, {x = home.x, y = home.y, z = SEA});
	log("zombie: the sanctuary is at %d, %d: %d blocks cleared in %.0f ms", home.x, home.y, n,
		1000 * (os.clock() - began));
end

-- The last thing before the core ends the load: the tents are where the
-- modes below and the map's own data put them, and neither the clients nor
-- the bot engine have been given the map.
function mod.late.before.finish_map_load()
	home = nil;
	if ((tonumber(zombie_waves) or 0) >= 1) then
		server_edit(lay_sanctuary);
	end
end

-- where who stands lowest in a column is, on the bottom or on what was
-- built there: under a roof, not on it. On the bottom a man wades: his feet
-- are at the foot of z 63, which stops a body nowhere but there (demoncore's
-- clip_phys).
local function lowest_place(x, y)
	local air = 1;                   -- z 63 itself, to a body
	for z = SEA - 1, 0, -1 do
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

-- a place to stand in the sanctuary, drawn; nil when it has none
local function sanctuary_place()
	local places = {};
	each_column(home.r, function(x, y) places[#places + 1] = lowest_place(x, y); end);
	return #places > 0 and places[math.random(#places)] or nil;
end

function mod.get_spawn_position(pid)
	local team = get_next_team(pid);
	local pos;
	if (team == ZOMBIES) then
		-- with nobody alive to come for, the horde of a wave comes round
		-- the sanctuary
		pos = hidden_place(#living_survivors() == 0 and home or nil);
	elseif (team == SURVIVORS and home ~= nil) then
		pos = sanctuary_place();
	end
	return pos or mod.next.get_spawn_position(pid);
end

-- NOTHING HURTS WHO IS IN IT: a zombie's spade, a grenade, the fall into it,
-- water that hurts (the map's water_damage: the floor is under water). What
-- gives health goes on (a damage under 0).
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

-- The core's restock gives all the health back, and the tent in the middle
-- of the sanctuary restocks every few seconds: there a survivor keeps the
-- health he has, and gets it back slowly (tend).
function mod.restock(pid)
	if (home == nil or get_team(pid) ~= SURVIVORS) then
		return mod.next.restock(pid);
	end
	restock_at[pid] = get_time() + RESTOCK_EVERY;
	if (in_sanctuary(get_position(pid))) then
		return resupply(pid, mod.next.restock);
	end
	return mod.next.restock(pid);
end

-- once a second: what the sanctuary does for who is in it
local function tend(now)
	for _, pid in ipairs(living_survivors()) do
		if (not in_sanctuary(get_position(pid))) then
			heal_at[pid] = nil;
		else
			if (now >= (restock_at[pid] or 0)) then
				restock(pid);
			end
			if (heal_at[pid] == nil) then
				heal_at[pid] = now + zombie_sanctuary_heal_secs;
			elseif (now >= heal_at[pid]) then
				heal_at[pid] = now + zombie_sanctuary_heal_secs;
				local hp = get_hp(pid);
				if (hp < FULL_HP and zombie_sanctuary_heal > 0) then
					set_hp(pid, math.min(FULL_HP, hp + zombie_sanctuary_heal));
				end
			end
		end
	end
end

--========================== WHAT A ZOMBIE MAY DO ======================--

-- The spade, whatever asks for another -- and once: the engine wishes for
-- the gun at every tick it does not dig, and each change that goes on is
-- told to every client, which plays the sound of a tool drawn, the one
-- already in hand too.
function mod.late.on_tool_change(pid, tool)
	if (not is_zombie(pid)) then
		return mod.late.next.on_tool_change(pid, tool);
	end
	if (get_tool(pid) ~= SPADE) then
		return mod.late.next.on_tool_change(pid, SPADE);
	end
end

-- no reward for a zombie, earned or free (lib_rewards asks this)
function mod.rewards_for(pid)
	if (is_zombie(pid)) then
		return false;
	end
	local below = mod.next.rewards_for;
	return below == nil or below(pid);
end

-- not chaining is the veto: no grenade of a zombie's is thrown
function mod.on_grenade(pid, pos, vel, fuse)
	if (is_zombie(pid)) then return; end
	return mod.next.on_grenade(pid, pos, vel, fuse);
end

-- the one question every edit answers to: a zombie builds nothing, and
-- digs only where the mode allows. In the clearing nobody edits, nor does
-- the world: but the survivors, in the sanctuary
function mod.may_edit_block(who, pos, type)
	if (who ~= nil and is_zombie(who) and (type == 0 or not zombie_dig)) then
		return false;
	end
	if (home ~= nil and in_disc(pos.x, pos.y, home.clear)
	    and not (in_sanctuary(pos) and who ~= nil and get_team(who) == SURVIVORS)) then
		return false;
	end
	local below = mod.next.may_edit_block;
	return below == nil or below(who, pos, type);
end

-- not chaining is the veto: ctf's tick asks for every player who walks
-- over an intel, and nobody gets it
function mod.pickup_intel(pid)
end

--============================== THE BOTS ==============================--

-- the pids this mode made, by kind: pid -> true
local zombies, allies = {}, {};
local edit_told = {};   -- zombie pid -> the `edit` its routes were last told
local knows_told = {};  -- zombie pid -> the `knows` it was last told

-- What a zombie knows of the survivors: where every one is, or, on a
-- night they can hide in, only where those are who show themselves.
local function knows_rule()
	return (zombie_night and zombie_night_stealth) and "shown" or "1";
end

local function edit_rule()
	return zombie_dig and "dig" or "none";
end

-- the tree reads `setting zombie_dig on` (bot/trees/zombie.bt)
local tree_told;
local function tell_tree(rule)
	local word = rule == "dig" and "on" or "off";
	if (tree_told ~= word) then
		tree_told = word;
		botlink_set("zombie_dig", word);
	end
end

local function forget_gone(set)
	for pid in pairs(set) do
		if (bot_is_bot == nil or not bot_is_bot(pid)) then
			set[pid] = nil;
			edit_told[pid] = nil;
			knows_told[pid] = nil;
		end
	end
end

local function count(set)
	local n = 0;
	for _ in pairs(set) do n = n + 1; end
	return n;
end

-- one more, of a kind: its pid, or nil where no bot can be had. Not asked
-- whether the engine is there (botlink_alive): the link to it is made for
-- the first bot, so the first one is simply added.
local ZOMBIE_KIND = {set = zombies, team = ZOMBIES, name = "Zombie", tree = ZOMBIE_TREE};
local ALLY_KIND = {set = allies, team = SURVIVORS, name = "Survivor", tree = SURVIVOR_TREE};
local function add(kind, level)
	local pid = botlink_add{team = kind.team, name = kind.name, tree = kind.tree,
		level = level, seed = math.random(1, 2147483646)};
	if (pid ~= nil) then
		kind.set[pid] = true;
	end
	return pid;
end

-- a kind brought to `want`: the missing made, the surplus sent away
local function keep(kind, want)
	want = math.max(0, math.floor(tonumber(want) or 0));
	local set = kind.set;
	local n = count(set);
	while (n < want) do
		if (add(kind, zombie_level) == nil) then return; end
		n = n + 1;
	end
	for pid in pairs(set) do
		if (n <= want) then break; end
		botlink_remove(pid);
		set[pid] = nil;
		edit_told[pid] = nil;
		knows_told[pid] = nil;
		n = n - 1;
	end
end

-- what the horde may do to the map is the mode's rule, said to the tree
-- and to each zombie's routes when it changes (the setting is live)
local function tell_rules()
	local rule = edit_rule();
	tell_tree(rule);
	-- and what it knows of the people: the night is live too
	local knows = knows_rule();
	for pid in pairs(zombies) do
		if (edit_told[pid] ~= rule) then
			edit_told[pid] = rule;
			botlink_set("edit", rule, pid);
		end
		if (knows_told[pid] ~= knows) then
			knows_told[pid] = knows;
			botlink_set("knows", knows, pid);
		end
	end
end

--=============================== THE SKY ==============================--

local function set_sky()
	local night = zombie_night and true or false;
	if (daytime_is_night() ~= night) then
		daytime_set_night(night);
	end
end

--============================== THE ROUND =============================--

local points = {[SURVIVORS] = 0, [ZOMBIES] = 0};

-- the points as the teams' scores, where there is a scoreboard to hold
-- them (lib_teams_and_scores; it forgets them at a map load, and reset
-- gives them back)
local function show_points()
	if (scores_set_team ~= nil) then
		scores_set_team(SURVIVORS, points[SURVIVORS]);
		scores_set_team(ZOMBIES, points[ZOMBIES]);
	end
end
local over = false;
local ends_at = nil;
local next_tell = nil;
local waiting = {};     -- dead survivor pid -> when he is put back
local rises_at = {};    -- dead zombie pid -> when a wave may send it again

local function left_secs(now)
	return math.max(0, math.ceil(ends_at - now));
end

local function tell_score(now)
	local secs = left_secs(now);
	l10n_send_chat(PID_BROADCAST, score_msg, {
		survivors = get_team_name(SURVIVORS), zombies = get_team_name(ZOMBIES),
		s = points[SURVIVORS], z = points[ZOMBIES],
		left = string.format("%d:%02d", math.floor(secs / 60), secs % 60),
	});
end

-- the best of a team, to be the one the win is captured for: a person
-- before a bot, then the higher score
local function champion(team)
	local best, key;
	for pid in piditer(PID_BROADCAST) do
		if (is_connected(pid) and get_team(pid) == team) then
			local k = (bot_is_bot ~= nil and bot_is_bot(pid) and 0 or 1) * 1e9 + get_score(pid);
			if (best == nil or k > key) then best, key = pid, k; end
		end
	end
	return best;
end

local function win(team)
	over = true;
	local who = champion(team);
	if (who ~= nil) then
		capture_intel(who, true);
	end
end

-- the classic game's end: the time is up
local function finish()
	local team = points[ZOMBIES] > points[SURVIVORS] and ZOMBIES or SURVIVORS;
	l10n_send_chat(PID_BROADCAST, win_msg, {
		team = get_team_name(team), s = points[SURVIVORS], z = points[ZOMBIES],
	});
	win(team);
end

-- out of play: a corner, on the ground
local function park_intels()
	drop_move_intel(1, objgrav{x = 0.5, y = 0.5, z = 0});
	drop_move_intel(2, objgrav{x = 511.5, y = 511.5, z = 0});
end

-- a game from its beginning: of so many waves, or (0) the classic one
local function new_game(waves)
	points[SURVIVORS], points[ZOMBIES] = 0, 0;
	show_points();
	over = false;
	game = waves > 0 and {waves = waves, phase = "empty", wave = 0, to_come = 0} or nil;
end

local function reset()
	for pid in pairs(waiting) do waiting[pid] = nil; end
	local now = get_time();
	ends_at = now + 60 * zombie_minutes;
	next_tell = now + TELL_EVERY;
	name_teams();
	new_game(home ~= nil and math.floor(zombie_waves) or 0);
end

--=============================== THE WAVES ============================--
-- `game`, played once a second (play), is
--   waves       how many there are
--   phase       "empty": no person to play it; "build"; "wave"; "break"
--   ends, said  build and break: when it ends, and the seconds left when
--               they were last told
--   wave        the wave being fought, or the one last cleared
--   to_come     zombies of the wave not sent yet
--   stirred     when the wave last showed it is alive (unstall)

local ALIVE_FIRST, ALIVE_GROWTH = 10, 3;     -- zombies alive at once: the first wave's, more each wave
local CROWD_SHARE, CROWD_MOST = 0.1, 2;      -- a wave's budget grows by so much a survivor, to so many times
local RISE_SECS = 3;                         -- a dead zombie is seen dead so long before it is sent again
local TELL_AT = {30, 10};                    -- seconds left of a build phase or a break that are told
local FEW = 4;                               -- under so many zombies left, a wave can be waiting for stuck ones
local STALL_SECS, STALL_SECS_MANY = 45, 120; -- without a sign of life of it: with few left, with more
local STALL_FAR = 64;                        -- blocks from the sanctuary the stuck are put at most
local REACH = 4;                             -- blocks between two who can come to blows

-- to everybody, across the screen of a client that can (Message Types)
local function announce(msg, args)
	if (msg_big ~= nil) then
		msg_big(PID_BROADCAST, l10n_msg(msg, args));
	else
		l10n_send_chat(PID_BROADCAST, msg, args);
	end
end

local function anybody_to_play()
	for pid in piditer(PID_BROADCAST) do
		if (is_connected(pid) and is_joined(pid) and get_team(pid) == SURVIVORS and is_person(pid)) then
			return true;
		end
	end
	return false;
end

local function living_zombies()
	local list = {};
	for pid in pairs(zombies) do
		if (is_alive(pid)) then list[#list + 1] = pid; end
	end
	return list;
end

-- a zombie does not stay in the sanctuary: it is no cover from the
-- survivors' guns, and none to wait in for one who comes out
local function burn()
	for _, pid in ipairs(living_zombies()) do
		if (in_sanctuary(get_position(pid))) then
			damage_player(pid, BURN, KILL_FALL, pid);
		end
	end
end

local function wave_budget(wave, survivors)
	local crowd = math.min(CROWD_MOST, 1 + CROWD_SHARE * math.max(0, survivors - 1));
	return math.max(1, math.floor((zombie_wave_size + zombie_wave_growth * (wave - 1)) * crowd + 0.5));
end

-- a wave's zombies as it has them to send: the dead sent again and, up to
-- how many may be alive at once, new ones made
local function send_zombies(now)
	local level = math.max(1, zombie_level - (game.waves - game.wave));
	local at_once = math.min(math.max(1, zombie_zombies), ALIVE_FIRST + ALIVE_GROWTH * (game.wave - 1));
	local alive = #living_zombies();
	local function more()
		return game.to_come > 0 and alive < at_once;
	end
	local function sent()
		game.to_come, alive = game.to_come - 1, alive + 1;
	end
	for pid in pairs(zombies) do
		botlink_level(pid, level);
		if (more() and not is_alive(pid) and now >= (rises_at[pid] or 0)) then
			spawn_player(pid, get_spawn_position(pid));
			sent();
		end
	end
	while (more() and count(zombies) < at_once and add(ZOMBIE_KIND, level) ~= nil) do
		sent();
	end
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
-- those it has left put down again near the sanctuary. More than a few left
-- are given longer: they may only be on their way.
local function unstall(now, left)
	local alive, people = living_zombies(), living_survivors();
	for _, pid in ipairs(alive) do
		if (in_reach(pid, people)) then
			game.stirred = now;
			return;
		end
	end
	if (now - game.stirred < (left < FEW and STALL_SECS or STALL_SECS_MANY)) then
		return;
	end
	game.stirred = now;
	for _, pid in ipairs(alive) do
		spawn_player(pid, hidden_place(home, STALL_FAR) or get_spawn_position(pid));
	end
end

local function begin_pause(now, phase, secs)
	game.phase, game.ends, game.said = phase, now + secs, secs;
end

local function begin_wave(now)
	game.phase, game.wave = "wave", game.wave + 1;
	game.to_come = wave_budget(game.wave, #living_survivors());
	game.stirred = now;
	next_tell = now + TELL_EVERY;
	announce(wave_msg, {wave = game.wave, waves = game.waves, count = game.to_come});
	send_zombies(now);
end

-- everybody whole again, and the dead back at once (the tick puts them)
local function begin_break(now)
	begin_pause(now, "break", zombie_wave_break);
	announce(cleared_msg, {wave = game.wave, secs = zombie_wave_break});
	for _, pid in ipairs(living_survivors()) do
		restock(pid);
		set_hp(pid, FULL_HP);
	end
	for pid in pairs(waiting) do waiting[pid] = now; end
end

local function play_pause(now)
	if (now >= game.ends) then
		begin_wave(now);
		return;
	end
	local left = math.ceil(game.ends - now);
	for _, at in ipairs(TELL_AT) do
		if (left <= at and game.said > at) then
			game.said = left;
			announce(coming_msg, {wave = game.wave + 1, waves = game.waves, secs = left});
		end
	end
end

local function play_wave(now)
	send_zombies(now);
	local left = game.to_come + #living_zombies();
	if (left == 0) then
		if (game.wave >= game.waves) then
			announce(survived_msg, {team = get_team_name(SURVIVORS)});
			win(SURVIVORS);
		else
			begin_break(now);
		end
	else
		unstall(now, left);
		if (now >= next_tell) then
			next_tell = now + TELL_EVERY;
			l10n_send_chat(PID_BROADCAST, left_msg, {wave = game.wave, waves = game.waves, count = left});
		end
	end
end

-- once a second, until it is won
local function play(now)
	if (over) then return; end
	if (game.phase ~= "empty" and not anybody_to_play()) then
		new_game(game.waves);
	end
	tend(now);
	burn();
	if (game.phase == "wave") then
		play_wave(now);
		return;
	end
	if (game.wave == 0) then
		keep(ZOMBIE_KIND, 0);          -- those of the game before
	end
	if (game.phase ~= "empty") then
		play_pause(now);
	elseif (anybody_to_play()) then
		begin_pause(now, "build", zombie_build_secs);
		if (zombie_build_secs > 0) then
			announce(build_msg, {secs = zombie_build_secs});
		end
	end
end

-- a dead survivor's wait, longer as the waves go
local function respawn_secs()
	local past = game ~= nil and math.max(0, game.wave - 1) or 0;
	return zombie_respawn + zombie_respawn_growth * past;
end

function mod.after.kill(pid, ktype, killer)
	local team = get_team(pid);
	if (team == SURVIVORS) then
		local secs = respawn_secs();
		waiting[pid] = get_time() + secs;
		heal_at[pid] = nil;
		if (is_person(pid)) then
			l10n_send_chat(pid, respawn_msg, {secs = secs});
		end
	elseif (game ~= nil and zombies[pid]) then
		rises_at[pid] = get_time() + RISE_SECS;
		game.stirred = get_time();
	end
	if (over or killer == nil or killer == pid or not is_connected(killer)) then
		return;
	end
	local kteam = get_team(killer);
	if (kteam == team or points[kteam] == nil) then
		return;
	end
	points[kteam] = points[kteam] + (kteam == SURVIVORS and zombie_zombie_points or zombie_survivor_points);
	show_points();
end

-- the core's own respawn is off for a survivor (the clk it wants is not
-- in seconds; 0 is the one value that is safe): the tick puts him back.
-- And for a zombie of a wave: the wave does
function mod.get_spawn_time(pid)
	if (get_team(pid) == SURVIVORS or (game ~= nil and is_zombie(pid))) then
		return 0;
	end
	return mod.next.get_spawn_time(pid);
end

function mod.after.on_disconnect(pid)
	waiting[pid], rises_at[pid], restock_at[pid], heal_at[pid] = nil, nil, nil, nil;
	zombies[pid], allies[pid], edit_told[pid], knows_told[pid] = nil, nil, nil, nil;
end

local next_second = 0;
function mod.after.tick()
	local now = get_time();
	if (now >= next_second) then
		next_second = now + 1;
		name_teams();
		set_sky();
		forget_gone(zombies);
		forget_gone(allies);
		if (game ~= nil) then
			play(now);
		else
			keep(ZOMBIE_KIND, zombie_zombies);
		end
		keep(ALLY_KIND, zombie_survivor_bots);
		tell_rules();
	end
	for pid, at in pairs(waiting) do
		if (not is_connected(pid) or is_alive(pid) or get_team(pid) ~= SURVIVORS) then
			waiting[pid] = nil;
		elseif (now >= at) then
			waiting[pid] = nil;
			spawn_player(pid, get_spawn_position(pid));
		end
	end
	if (over or ends_at == nil or game ~= nil) then return; end
	if (now >= ends_at) then
		finish();
	elseif (now >= next_tell) then
		next_tell = now + TELL_EVERY;
		tell_score(now);
	end
end

function mod.after.on_join(pid, team, gun, name)
	if (not is_person(pid)) then return; end
	if (game ~= nil) then
		l10n_send_chat(pid, waves_welcome_msg, {waves = game.waves});
	else
		l10n_send_chat(pid, welcome_msg, {zombies = get_team_name(ZOMBIES)});
	end
end

function mod.after.finish_map_load()
	reset();
	park_intels();
end

local sky_before;      -- the server's own, back when the mode goes
function mod.on_load()
	masterlist_set_gamemode("zombie");
	-- a horde against a few people is unbalanced by design: team_balance,
	-- where it is installed, would send each zombie to the people's side
	team_balance_max_diff = math.huge;
	-- and the horde is the mode's own: engine_bots, where it is installed,
	-- would put armed bots on both teams
	gamemode_bots = false;
	-- the scoreboard lists the survivors only; the horde is the unlisted
	-- team (see the header). No score wins: ctf's capture limit is not
	-- this game's
	if (teams_scoreboard ~= nil) then
		teams_scoreboard(1);
		scores_set_target(0);
	end
	sky_before = daytime_is_night();
	set_sky();
	reset();
	park_intels();
end

function mod.on_unload()
	gamemode_bots = nil;
	if (teams_scoreboard ~= nil) then
		teams_scoreboard(nil);
		scores_set_target(nil);
		scores_set_team(SURVIVORS, nil);
		scores_set_team(ZOMBIES, nil);
	end
	if (daytime_set_night ~= nil) then
		daytime_set_night(sky_before);
	end
end

return mod;
