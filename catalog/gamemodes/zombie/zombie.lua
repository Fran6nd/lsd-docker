-- zombie.lua -- People against a horde of bots with spades
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- ctf underneath, for what a team game needs and the protocol only has
-- in ctf terms: the tents (spawns, restock) and the team score the
-- client shows. The intel is not played: it is parked in a corner and
-- nobody can pick it up.
--
-- TWO TEAMS. Team 1, the survivors: people, and by zombie_survivor_bots
-- some bots of tdm's tree. Team 2, the zombies: bots, and nobody else --
-- a person who asks for it, by the join, a team change, /switch,
-- team_balance or a team held and released, stays a survivor and is told
-- why (lib_team_lock, the range's rule too). The teams' names are
-- settings; the zombies' is "Zombie" unless said otherwise.
--
-- THE ZOMBIES are engine bots (lib_botlink) of the tree zombie.bt, kept
-- at zombie_zombies once a second, as engine_bots keeps its count. What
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
-- RESPAWNS. A zombie comes back as any dead bot does, by the core's
-- timing. A survivor, a person or a bot, after zombie_respawn seconds:
-- the core's respawn is switched off for him (get_spawn_time 0, the one
-- value that is no unit) and the mode puts him back itself.
--
-- THE SCORE. A kill of an enemy is zombie_zombie_points for the
-- survivors' team when it was a zombie, zombie_survivor_points for the
-- zombies' when it was a survivor; a team kill or a suicide is nothing.
-- The round lasts zombie_minutes. At its end the team with the higher
-- score wins -- the survivors on a tie, having outlasted the clock --
-- through capture_intel's winning case: the client's own victory, then
-- the next map, as in tdm. (It is the only way to a team score from Lua,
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
-- with no score that wins: the clock ends the round. Teams are a map's,
-- so on a server the mode is loaded onto while it runs, the scoreboard
-- changes at the next map.
local mod = init_mod();

getcfg("zombie_zombies", 20, "Zombies (bots, spade only) kept alive.");
getcfg("zombie_night", false, "Night instead of day: the people have their flashlights, the zombies need no light.");
getcfg("zombie_night_stealth", true, "By night the zombies know only the survivors who show themselves: a flashlight lit, or a gun firing. Night vision does not show.");
getcfg("zombie_survivor_bots", 0, "Bots on the survivors' side, beside the people.");
getcfg("zombie_minutes", 10, "Minutes a round lasts.");
getcfg("zombie_respawn", 10, "Seconds before a dead survivor respawns.");
getcfg("zombie_zombie_points", 1, "Points the survivors' team scores for a zombie killed.");
getcfg("zombie_survivor_points", 5, "Points the zombies' team scores for a survivor killed.");
getcfg("zombie_dig", true, "May the zombies dig: through what is in their way, and down what a man stands on out of their reach (a tower). Off: such a man is safe. They build nothing either way.");
getcfg("zombie_level", 10, "Skill level (1 to 10) of the bots.");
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

team_lock(ZOMBIES, locked_msg);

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

local function draw_column(around)
	if (around == nil) then
		return math.random(0, MAP_SIZE - 1), math.random(0, MAP_SIZE - 1);
	end
	local at, angle = get_position(around), math.random() * 2 * math.pi;
	local far = SPAWN_NEAR + math.random() * (SPAWN_FAR - SPAWN_NEAR);
	return at.x + far * math.cos(angle), at.y + far * math.sin(angle);
end

local function hidden_place()
	local people = living_survivors();
	local best, best_near;
	for _ = 1, SPAWN_DRAWS do
		local pos = stand_on(draw_column(people[math.random(math.max(1, #people))]));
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

function mod.get_spawn_position(pid)
	return get_next_team(pid) == ZOMBIES and hidden_place() or mod.next.get_spawn_position(pid);
end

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
-- digs only where the mode allows
function mod.may_edit_block(who, pos, type)
	if (who ~= nil and is_zombie(who) and (type == 0 or not zombie_dig)) then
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

-- `set` brought to `want`: made as `team` runs `tree`, the surplus sent away
local function keep(set, want, team, name, tree)
	local n = count(set);
	while (n < want) do
		local pid = botlink_add{team = team, name = name, tree = tree,
			level = zombie_level, seed = math.random(1, 2147483646)};
		if (pid == nil) then return; end
		set[pid] = true;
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

-- Not asked whether the engine is there (botlink_alive): the link to it
-- is made for the first bot, so the first one is simply added -- and
-- botlink_add answers nil where no bot can be had.
local function keep_bots()
	forget_gone(zombies);
	forget_gone(allies);
	keep(zombies, math.max(0, math.floor(tonumber(zombie_zombies) or 0)), ZOMBIES, "Zombie", ZOMBIE_TREE);
	keep(allies, math.max(0, math.floor(tonumber(zombie_survivor_bots) or 0)), SURVIVORS, "Survivor", SURVIVOR_TREE);
	-- what the horde may do to the map is the mode's rule, said to the
	-- tree and to each zombie's routes when it changes (the setting is live)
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

local function finish()
	over = true;
	local team = points[ZOMBIES] > points[SURVIVORS] and ZOMBIES or SURVIVORS;
	l10n_send_chat(PID_BROADCAST, win_msg, {
		team = get_team_name(team), s = points[SURVIVORS], z = points[ZOMBIES],
	});
	local who = champion(team);
	if (who ~= nil) then
		capture_intel(who, true);
	end
end

-- out of play: a corner, on the ground
local function park_intels()
	drop_move_intel(1, objgrav{x = 0.5, y = 0.5, z = 0});
	drop_move_intel(2, objgrav{x = 511.5, y = 511.5, z = 0});
end

local function reset()
	points[SURVIVORS], points[ZOMBIES] = 0, 0;
	over = false;
	for pid in pairs(waiting) do waiting[pid] = nil; end
	local now = get_time();
	ends_at = now + 60 * zombie_minutes;
	next_tell = now + TELL_EVERY;
	name_teams();
	show_points();
end

function mod.after.kill(pid, ktype, killer)
	local team = get_team(pid);
	if (team == SURVIVORS) then
		waiting[pid] = get_time() + zombie_respawn;
		if (is_person(pid)) then
			l10n_send_chat(pid, respawn_msg, {secs = zombie_respawn});
		end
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
-- in seconds; 0 is the one value that is safe): the tick puts him back
function mod.get_spawn_time(pid)
	if (get_team(pid) == SURVIVORS) then
		return 0;
	end
	return mod.next.get_spawn_time(pid);
end

function mod.after.on_disconnect(pid)
	waiting[pid] = nil;
	zombies[pid], allies[pid], edit_told[pid], knows_told[pid] = nil, nil, nil, nil;
end

local next_second = 0;
function mod.after.tick()
	local now = get_time();
	if (now >= next_second) then
		next_second = now + 1;
		name_teams();
		set_sky();
		keep_bots();
	end
	for pid, at in pairs(waiting) do
		if (not is_connected(pid) or is_alive(pid) or get_team(pid) ~= SURVIVORS) then
			waiting[pid] = nil;
		elseif (now >= at) then
			waiting[pid] = nil;
			spawn_player(pid, get_spawn_position(pid));
		end
	end
	if (over or ends_at == nil) then return; end
	if (now >= ends_at) then
		finish();
	elseif (now >= next_tell) then
		next_tell = now + TELL_EVERY;
		tell_score(now);
	end
end

function mod.after.on_join(pid, team, gun, name)
	if (is_person(pid)) then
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
