-- lib_horde.lua -- A horde of bots with spades against people
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- What every zombie gamemode is made of, once: the two teams, the zombies,
-- the points, and the clock of a game of waves. A gamemode over ctf (its
-- tents, its team score, its intels) says what is its own in one table of
-- RULES, and has it played each time a map begins:
--
--   horde.play(rules)       a new game, by these rules
--
--   what a game may have (each can be left out, but the first two):
--     tree                  the behaviour tree of the bots beside the people
--     welcome(pid)          tell him what the game is, as he joins
--     start(game)           a game begins, on this map or anew on it; `game`
--                           is where its waves are (below), nil without
--     tick(now)             every tick, until it is won
--     second(now)           every second, until it is won
--     keep_off(pos)         true where no zombie may appear
--     held_place()          where a man would stand (a position) that half of
--                           the zombies hold now: they appear round it, and
--                           keep by it until a survivor comes near. nil, or
--                           without it: none, they all go for the survivors
--     may_carry(pid)        true for who may pick an intel up now; without it,
--                           nobody
--   and a game of waves:
--     waves                 how many there are
--     out_msg               told to who dies in one
--     wave_begins(now)      put out and say what it needs; returns the
--                           seconds it lasts (math.huge: no clock). One that
--                           sends so many zombies and no more says how many
--                           in game.to_come
--     wave_second(now)      every second of it: is it over? (wave_over)
--     wave_state(pid, now)  tell who joins during it
--
-- A game with no `waves` has zombie_zombies zombies all the time, and ends
-- when its rules say so (horde.win).
--
-- TWO TEAMS. Team 1, the survivors: people, and by zombie_survivor_bots
-- some bots. Team 2, the zombies: bots, and nobody else -- a person who asks
-- for it, by the join, a team change, /switch, team_balance or a team held
-- and released, stays a survivor and is told why (lib_team_lock, the range's
-- rule too). The teams' names are settings; the zombies' is "Zombie" unless
-- said otherwise.
--
-- THE ZOMBIES are engine bots (lib_botlink) of the tree zombie.bt. What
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
-- GUARDS. Where the rules name a place to hold (held_place), every other
-- zombie, by pid, is a guard: half of them, or one more. It is so for as
-- long as the zombies are the same, in all its lives. Its place is told to
-- it alone (the engine's `place.held`), and what it does there is the tree's.
--
-- WHERE THEY COME FROM. Not their tent: anywhere round the living
-- survivors, or for a guard round its place, that none of them sees, another
-- place each time (get_spawn_position, below). They need not see anybody to
-- come: a zombie KNOWS where every living survivor is, whatever it faces,
-- through walls and in the dark (the engine's setting `knows`).
--
-- NIGHT. Day or night is the mode's while it runs (zombie_night, live):
-- the night extension's sky, and its flashlights for the people. The
-- zombies carry no light and need none.
--
-- BY NIGHT A SURVIVOR CAN HIDE (zombie_night_stealth, on): the zombies
-- then know only who shows himself -- a flashlight lit, a gun firing, or
-- an intel in his hands, and for three seconds after (the engine's
-- `knows=shown`). Whoever keeps
-- his light out is not known, and they have no eyes in the dark; night
-- vision, a light nobody else sees, lets him walk among them -- until he
-- shoots. Where he was last known is where they go and look.
--
-- A GAME OF WAVES, played once a second, is a table (`game`):
--   waves       how many there are
--   wave        the one being fought, or the next to be
--   phase       "empty": no person to play it; "build", from the first
--               person's coming: zombie_build_secs without a zombie; "wave";
--               "break": zombie_wave_break seconds after each, the horde
--               struck down
--   to_come     zombies of the wave not sent yet, or nil: they keep coming
--   ends, said  when it ends, and the seconds left when they were last told
-- In a wave ten zombies are alive at once in the first, three more each
-- wave, zombie_zombies at most, the dead sent again RISE_SECS after they
-- died. The last wave's are of level zombie_level, each wave before it one
-- less (1 at least). A survivor who dies in a wave is out until its end. A
-- game is for somebody: with no person among the survivors there is none,
-- and it begins again, from the build phase, with the next to come.
--
-- RESPAWNS. Outside a wave a survivor, a person or a bot, comes back after
-- zombie_respawn seconds. Where the mode decides, the core's respawn is
-- switched off (get_spawn_time 0, the one value that is no unit) and the
-- mode puts the player back itself.
--
-- THE POINTS. A kill of an enemy is zombie_zombie_points for the
-- survivors' team when it was a zombie, zombie_survivor_points for the
-- zombies' when it was a survivor; a team kill or a suicide is nothing.
-- What they decide is the rules' to say. Every win goes through
-- capture_intel's winning case: the client's own victory, then the next
-- map, as in tdm. (It is the only way to a team score from Lua.)
--
-- THE INTELS are out of play, out of the map, until the rules put one out.
--
-- THE SCOREBOARD, for a client with Teams and Scores
-- (lib_teams_and_scores, which comes with the library): it lists ONE team,
-- the survivors -- teams_scoreboard(1). The zombies are the map's second
-- team and an unlisted one: sent with their colour and name, drawn and
-- in the kill feed, but off the scoreboard, and their coming and going
-- makes no join or leave message. Two teams in all, so a client without
-- the extension plays as ever, on the two-team scoreboard it has always
-- had. Both teams' points are sent as their scores (scores_set_team),
-- with no score that wins. Teams are a map's,
-- so on a server the mode is loaded onto while it runs, the scoreboard
-- changes at the next map.
local mod = init_mod();

getcfg("zombie_zombies", 20, "Zombies (bots, spade only) kept alive; with waves, the most alive at once.");
getcfg("zombie_build_secs", 90, "Seconds without zombies to build and get ready, before the first wave.");
getcfg("zombie_wave_break", 25, "Seconds without zombies between two waves.");
getcfg("zombie_night", false, "Night instead of day: the people have their flashlights, the zombies need no light.");
getcfg("zombie_night_stealth", true, "By night the zombies know only the survivors who show themselves: a flashlight lit, or a gun firing. Night vision does not show.");
getcfg("zombie_survivor_bots", 0, "Bots on the survivors' side, beside the people.");
getcfg("zombie_respawn", 10, "Seconds before a dead survivor respawns; with waves, one who dies in a wave waits for its end.");
getcfg("zombie_zombie_points", 1, "Points the survivors' team scores for a zombie killed.");
getcfg("zombie_survivor_points", 5, "Points the zombies' team scores for a survivor killed.");
getcfg("zombie_dig", true, "May the zombies dig: through what is in their way, and down what a man stands on out of their reach (a tower). Off: such a man is safe. They build nothing either way.");
getcfg("zombie_level", 10, "Skill level (1 to 10) of the bots; with waves, the last wave's zombies', one less for each wave before it.");
getcfg("zombie_team_name", "Zombie", "Name of the zombie team (9 bytes at most).");
getcfg("zombie_survivors_name", "Survivors", "Name of the people's team (9 bytes at most).");

local SURVIVORS, ZOMBIES = 1, 2;
local SPADE = 0;            -- lib_bot's TOOL.spade
local KILL_FALL = 4;        -- KillType, protocol.h: what the map does to a player

local locked_msg = {
	en = "%(team) is the horde's team: only bots play it. You are on %(own).",
};
local respawn_msg = {
	en = "You respawn in %(secs) s.",
};
local build_msg = {
	en = "Build phase: %(secs) s to build and get ready, no zombies until then.",
};
local coming_msg = {
	en = "Wave %(wave) of %(waves) in %(secs) s",
};

team_lock(ZOMBIES, locked_msg);

local rules = nil;      -- of the game being played, or nil: none is, before the first map of a mode that needs one
local game = nil;       -- the waves of it, or nil: it has none
local zombies, allies = {}, {};     -- the pids this mode made, by kind: pid -> true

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
-- drawn, on land (the sea is the map's floor, z 63), not where the rules
-- keep them off, and hidden from every
-- one of them -- past the client's fog, or with blocks between his eyes
-- and the whole of the zombie, whichever way he looks: he may turn round.
-- On a map too open for that, the farthest of the places drawn. With
-- nobody alive to come for, anywhere on the map. A guard (guard_place):
-- RISE_ROUND from its place at most, by the same conditions; with no such
-- column in RISE_DRAWS, round the survivors after all.
local SPAWN_NEAR, SPAWN_FAR = 32, 160;
local RISE_ROUND = 32;
local FOG = 128;             -- what a client draws, in blocks across the ground
local SPAWN_DRAWS, RISE_DRAWS = 64, 32;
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

-- a column from near to far blocks from `at`; without it, any of the map's
local function draw_column(at, near, far)
	if (at == nil) then
		return math.random(0, MAP_SIZE - 1), math.random(0, MAP_SIZE - 1);
	end
	local angle = math.random() * 2 * math.pi;
	far = near + math.random() * (far - near);
	return at.x + far * math.cos(angle), at.y + far * math.sin(angle);
end

-- the place he holds, or nil: he is no guard, or there is none to hold now.
-- Every other zombie by pid, the first of them one
local function guard_place(pid)
	local place = rules.held_place ~= nil and rules.held_place() or nil;
	if (place == nil) then return nil; end
	local before = 0;
	for other in pairs(zombies) do
		if (other < pid) then before = before + 1; end
	end
	return before % 2 == 0 and place or nil;
end

local function hidden_place(pid)
	local people = living_survivors();
	local place = guard_place(pid);
	local best, best_near;
	for draw = place ~= nil and 1 - RISE_DRAWS or 1, SPAWN_DRAWS do
		local pos;
		if (draw <= 0) then
			pos = stand_on(draw_column(place, 0, RISE_ROUND));
		else
			local around = people[math.random(math.max(1, #people))];
			pos = stand_on(draw_column(around ~= nil and get_position(around) or nil, SPAWN_NEAR, SPAWN_FAR));
		end
		if (pos ~= nil and not (rules.keep_off ~= nil and rules.keep_off(pos))) then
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

-- ctf's tick asks for every player who walks over an intel (not chaining is
-- the veto)
function mod.pickup_intel(pid)
	if (rules ~= nil and rules.may_carry ~= nil and rules.may_carry(pid)) then
		return mod.next.pickup_intel(pid);
	end
end

-- the one question every edit answers to: a zombie builds nothing, and
-- digs only where the mode allows
function mod.may_edit_block(who, pos, type)
	if (who ~= nil and is_zombie(who) and (type == 0 or not zombie_dig)) then
		return false;
	end
	local below = mod.next.may_edit_block;
	return below == nil or below(who, pos, type);
end

--============================== THE BOTS ==============================--

local told = {};        -- zombie pid -> the engine's settings of its own, as last told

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
			set[pid], told[pid] = nil, nil;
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
local ZOMBIE_KIND = {set = zombies, team = ZOMBIES, name = "Zombie", tree = "zombie"};
local ALLY_KIND = {set = allies, team = SURVIVORS, name = "Survivor", tree = nil};      -- the rules' (play)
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
		set[pid], told[pid] = nil, nil;
		n = n - 1;
	end
end

-- a setting of one zombie's own, when it changes; nil: none, forgotten
local function tell(pid, key, value)
	local mine = told[pid] or {};
	told[pid] = mine;
	if (mine[key] ~= value) then
		mine[key] = value;
		botlink_set(key, value or "", pid);
	end
end

-- what the horde may do to the map is the mode's rule, said to the tree
-- and to each zombie's routes when it changes (the setting is live)
local function tell_rules()
	local rule = edit_rule();
	tell_tree(rule);
	-- and what it knows of the people (the night is live too), and holds
	local knows = knows_rule();
	for pid in pairs(zombies) do
		local held = guard_place(pid);
		tell(pid, "edit", rule);
		tell(pid, "knows", knows);
		tell(pid, "place.held", held ~= nil and string.format("%.2f %.2f %.2f", held.x, held.y, held.z) or nil);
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
-- them (lib_teams_and_scores; it forgets them at a map load, and begin
-- gives them back)
local function show_points()
	if (scores_set_team ~= nil) then
		scores_set_team(SURVIVORS, points[SURVIVORS]);
		scores_set_team(ZOMBIES, points[ZOMBIES]);
	end
end

local over = false;
local waiting = {};     -- dead survivor pid -> when he is put back
local rises_at = {};    -- dead zombie pid -> when a wave may send it again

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

-- the game is `team`'s, by `who` of it or by its best
local function win(team, who)
	over = true;
	who = who or champion(team);
	if (who ~= nil) then
		capture_intel(who, true);
	end
end

-- out of play: out of the map, as babel has its second one. A corner of the
-- map would be a place, which a client shows and a bot goes to
local NOWHERE = {x = math.huge, y = math.huge, z = math.huge};
local function park(intel)
	drop_move_intel(intel, NOWHERE);
end

-- a game from its beginning
local function begin()
	points[SURVIVORS], points[ZOMBIES] = 0, 0;
	show_points();
	over = false;
	game = rules.waves ~= nil and {waves = rules.waves, wave = 1, phase = "empty"} or nil;
	park(SURVIVORS);
	park(ZOMBIES);
	if (rules.start ~= nil) then rules.start(game); end
end

local function play(by)
	rules = by;
	for pid in pairs(waiting) do waiting[pid] = nil; end
	name_teams();
	if (ALLY_KIND.tree ~= rules.tree) then
		keep(ALLY_KIND, 0);          -- made anew, with the game's own tree
		ALLY_KIND.tree = rules.tree;
	end
	begin();
end

--=============================== THE WAVES ============================--

local ALIVE_FIRST, ALIVE_GROWTH = 10, 3;     -- zombies alive at once: the first wave's, more each wave
local RISE_SECS = 3;                         -- a dead zombie is seen dead so long before it is sent again
local TELL_PAUSE = {30, 10};                 -- seconds left of a build phase or a break that are told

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

-- the wave's zombies: the dead sent again and, up to how many may be alive
-- at once, new ones made, as long as there are any to come
local function send_zombies(now)
	local level = math.max(1, zombie_level - (game.waves - game.wave));
	local at_once = math.min(math.max(1, zombie_zombies), ALIVE_FIRST + ALIVE_GROWTH * (game.wave - 1));
	local free = math.min(at_once - #living_zombies(), game.to_come or math.huge);
	local sent = 0;
	for pid in pairs(zombies) do
		botlink_level(pid, level);
		if (sent < free and not is_alive(pid) and now >= (rises_at[pid] or 0)) then
			spawn_player(pid, get_spawn_position(pid));
			sent = sent + 1;
		end
	end
	while (sent < free and count(zombies) < at_once and add(ZOMBIE_KIND, level) ~= nil) do
		sent = sent + 1;
	end
	if (game.to_come ~= nil) then game.to_come = game.to_come - sent; end
end

local function begin_phase(now, phase, secs)
	game.phase, game.ends, game.said = phase, now + secs, secs;
end

-- whoever is dead comes back at the next tick
local function bring_back(now)
	for pid in pairs(waiting) do waiting[pid] = now; end
end

local function begin_wave(now)
	bring_back(now);        -- who died as the break ended is in it
	begin_phase(now, "wave", rules.wave_begins(now));
	send_zombies(now);
end

-- A wave over, said to everybody: the horde struck down, the dead back, and
-- game.wave, which the rules have moved on or not, next after the break.
local function wave_over(msg, args)
	local now = get_time();
	begin_phase(now, "break", zombie_wave_break);
	for _, pid in ipairs(living_zombies()) do kill(pid, KILL_FALL, pid); end
	args.wave, args.waves, args.secs = game.wave, game.waves, zombie_wave_break;
	announce(msg, args);
	bring_back(now);
end

-- the seconds left, said to everybody as each of `marks` is passed
local function tell_left(now, marks, msg, args)
	local left = math.ceil(game.ends - now);
	for _, at in ipairs(marks) do
		if (left <= at and game.said > at) then
			game.said, args.secs = left, left;
			announce(msg, args);
		end
	end
end

local function play_pause(now)
	if (now >= game.ends) then
		begin_wave(now);
	else
		tell_left(now, TELL_PAUSE, coming_msg, {wave = game.wave, waves = game.waves});
	end
end

-- once a second, until it is won
local function play_waves(now)
	if (game.phase ~= "empty" and not anybody_to_play()) then
		begin();
	end
	if (game.phase == "wave") then
		rules.wave_second(now);
		if (game.phase == "wave" and not over) then send_zombies(now); end
		return;
	end
	if (game.phase ~= "break") then
		keep(ZOMBIE_KIND, 0);          -- those of the game before
	end
	if (game.phase ~= "empty") then
		play_pause(now);
	elseif (anybody_to_play()) then
		begin_phase(now, "build", zombie_build_secs);
		if (zombie_build_secs > 0) then
			announce(build_msg, {secs = zombie_build_secs});
		end
	end
end

--=============================== THE GAME =============================--

function mod.after.kill(pid, ktype, killer)
	local team = get_team(pid);
	if (team == SURVIVORS) then
		local out = game ~= nil and game.phase == "wave";
		waiting[pid] = out and math.huge or get_time() + zombie_respawn;
		if (is_person(pid)) then
			l10n_send_chat(pid, out and rules.out_msg or respawn_msg, {secs = zombie_respawn});
		end
	elseif (game ~= nil and zombies[pid]) then
		rises_at[pid] = get_time() + RISE_SECS;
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

-- a zombie out of sight; a survivor where the mode says, or by his tent
function mod.get_spawn_position(pid)
	return rules ~= nil and get_next_team(pid) == ZOMBIES and hidden_place(pid) or mod.next.get_spawn_position(pid);
end

function mod.after.on_disconnect(pid)
	waiting[pid], rises_at[pid] = nil, nil;
	zombies[pid], allies[pid], told[pid] = nil, nil, nil;
end

local function every_second(now)
	name_teams();
	set_sky();
	forget_gone(zombies);
	forget_gone(allies);
	if (game == nil) then
		keep(ZOMBIE_KIND, zombie_zombies);
	elseif (not over) then
		play_waves(now);
	end
	if (rules.second ~= nil and not over) then rules.second(now); end
	keep(ALLY_KIND, zombie_survivor_bots);
	tell_rules();
end

local next_second = 0;
function mod.after.tick()
	if (rules == nil) then return; end
	local now = get_time();
	if (rules.tick ~= nil and not over) then rules.tick(now); end
	if (now >= next_second) then
		next_second = now + 1;
		every_second(now);
	end
	for pid, at in pairs(waiting) do
		if (not is_connected(pid) or is_alive(pid) or get_team(pid) ~= SURVIVORS) then
			waiting[pid] = nil;
		elseif (now >= at) then
			waiting[pid] = nil;
			spawn_player(pid, get_spawn_position(pid));
		end
	end
end

-- What the game is and where it is, for who comes into it: what the others
-- were told as it happened. (With nobody before him the build phase begins
-- with him, and is told to all.)
function mod.after.on_join(pid, team, gun, name)
	if (rules == nil or not is_person(pid)) then return; end
	rules.welcome(pid);
	if (game == nil or over) then return; end
	local now = get_time();
	if (game.phase == "wave") then
		rules.wave_state(pid, now);
	elseif (game.phase ~= "empty") then
		l10n_send_chat(pid, coming_msg, {wave = game.wave, waves = game.waves,
			secs = math.max(0, math.ceil(game.ends - now))});
	end
end

local sky_before;      -- the server's own, back when the mode goes
function mod.on_load()
	-- one name for them all on the server list, which takes seven letters
	masterlist_set_gamemode("zombie");
	-- a horde against a few people is unbalanced by design: team_balance,
	-- where it is installed, would send each zombie to the people's side
	team_balance_max_diff = math.huge;
	-- and the horde is the mode's own: engine_bots, where it is installed,
	-- would put armed bots on both teams
	gamemode_bots = false;
	-- the scoreboard lists the survivors only; the horde is the unlisted
	-- team (see the header). No score wins: ctf's capture limit is not
	-- these games'
	if (teams_scoreboard ~= nil) then
		teams_scoreboard(1);
		scores_set_target(0);
	end
	sky_before = daytime_is_night();
	set_sky();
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

-- what the rules are written with
horde = {
	SURVIVORS = SURVIVORS, ZOMBIES = ZOMBIES,
	EYE = EYE,                              -- a standing man's eye over his floor
	play = play,
	win = win,                              -- (team, who): the game is over
	points = points,                        -- by team
	is_zombie = is_zombie,
	living_survivors = living_survivors,    -- lists of pids
	living_zombies = living_zombies,
	distance = ground_distance,             -- (a, b): over the ground
	sees = sees,                            -- (pid, pos): any of who stands there
	park = park,                            -- (intel): out of play
	announce = announce,                    -- (msg, args): to everybody
	wave_over = wave_over,                  -- (msg, args): won or lost
	tell_left = tell_left,                  -- (now, marks, msg, args): the wave's seconds left
};

return mod;
