-- lib_bot.lua -- Base API for server-side bots
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- So bot scripts read as intent instead of protocol calls.
--
-- A bot is an ordinary player slot with no ENet peer: the C core runs full
-- demoncore physics for every joined+alive player, and broadcasts
-- them in WorldUpdate -- so to every client (and almost every script)
-- a bot is just a player. Bots are created by calling the same
-- chained events a real connection would fire (on_successful_connect,
-- on_join, on_move_input, ...), which is why other modules -- scores,
-- masterlist counts, kill feeds -- see them like humans.
--
-- A bot is never sent a packet: the core sends to the slots that have a
-- peer (patches/lsd 0002, pid_recipient), and what it would send to one bot
-- -- its HP, a restock, a map -- never reaches the scripts. A script's send
-- at a bot is stopped by this module's guard (THE BROADCASTER, below).
--
-- API (all globals, pids are ordinary player pids):
--   bot_create{team=, name=, gun=, tool=, block_color=,
--              spawn_at=function(pid) -> pos|nil,
--              think=function(pid), data={},
--              silent={roster=,presence=,killfeed=,stats=}} -> pid | nil
--   bot_silence(pid, {roster=,...})  -- change it later; nil = visible
--   bot_resilence()                  -- re-apply every bot's, after
--                                       lib_silent_player (re)loads
--   bot_destroy(pid)                 -- idempotent
--   bot_is_bot(pid) / bot_get(pid)   -- bot_get(pid).data is yours
--   people_in(set)                   -- piditer(set) without the bots: every
--                                       loop that sends, builds or walks for
--                                       a client's sake uses it (THE PEOPLE)
--   broadcast(set, data [, unreliable]) -- one raw packet to a group, handed
--                                       to the core once; nothing is sent
--                                       if no person is in it. NEVER loop
--                                       over the players to send: this, a
--                                       typed send_*(set, ...) or, when the
--                                       packet differs per recipient,
--   broadcast_each(set, fn)          -- fn(pid) for each PERSON of the set
--   bot_guard_drops() -> n, by_name, from -- the sends a script made at a
--                                       bot (dropped, and logged once a
--                                       minute if any: a bug to fix)
--   bot_seats_free()                 -- the seats a bot may still take (one
--                                       is the server's own: GIVE WAY)
--   bot_walk(pid, {forward=, back=, left=, right=, jump=, crouch=,
--                  sneak=, sprint=})  -- unset keys mean released
--   bot_keys(pid, mask)              -- the whole key set as one number
--                                       (1 fwd, 2 back, 4 left, 8 right,
--                                       16 jump, 32 crouch, 64 sneak,
--                                       128 sprint), for a caller that has
--                                       the keys as a mask already (lib_botlink)
--   bot_stop(pid)                    -- release everything
--   bot_crouch(pid)                  -- stop and hold crouch
--   bot_look_toward(pid, dir)        -- unit vector
--   bot_look_at(pid, pos)            -- world position
--   bot_set_tool(pid, "spade"|"block"|"gun"|"grenade")
--   bot_set_block_color(pid, {r=,g=,b=})
--   bot_chat(pid, msg)
--   bot_teleport(pid, pos)
--   bot_heal(pid)
--   bot_distance_to(pid, pos_or_pid) -> dist
--   bot_solid(x, y, z) / bot_dig_block(x, y, z, pid)  -- off-map safe;
--        a dig is the bot's own edit (lib_block_filter's edit_as), so
--        what a gamemode protects stays; false where refused
--   bot_body_center_z(pid) -> z      -- middle of the 3-block body
--   bot_nearest_player(pid, {team=, within=, include_bots=, visible=, reject=}) -> pid, dist | nil
--
-- Combat (see the COMBAT section for the AoS math):
--   bot_can_see(pid, target)         -- line of sight to a pid or pos
--   bot_look_horizontal(pid, dest)   -- level gaze toward a pid or pos
--   bot_aim_at(pid, target, rate, tol) -> on_target  -- smooth turn
--   bot_shoot(pid, {range=, spread_mult=, reject=}) -> hits | false
--        fires the gun along the current aim with client-like spread,
--        recoil and cadence, and damages whoever the ray strikes
--   bot_melee(pid, {reach=}) -> true | false | nil
--        one spade swing along the aim: true if it hit an enemy (through
--        on_hit, as a client's would), false if it swung at nothing (the
--        caller may dig then), nil while the spade is still cycling
--   bot_lob_grenade(pid, target, {accuracy=1..4, tolerance=}) -> thrown
--        aims and throws; 1 = crude lob, 4 = searched + cooked
--   bot_grenade_solution(pid, target, accuracy) -> {vel=,fuse=,err=}|nil
--        the raw ballistics (virtual-tick sim over lsd's own physics)
--   bot_incoming_grenade(pid, {radius=, ignore_chance=}) -> pos | nil
--        nearest live enemy blast to flee, precomputed on each throw
--
-- The lib owns the lifecycle: spawn position (spawn_at is consulted
-- on every spawn, so respawns return there), per-tick think, input
-- reconciliation (on_move_input only fires on change; the jump key
-- auto-releases once airborne so it acts as one-shot), rejoining
-- after map-change limbo, and destruction on unload/disconnect. (A bot
-- is never away from its keyboard: afkick, catalog/overrides, gives it
-- no timer -- there is nothing to fake for it.) It also keeps bots out of the
-- player count published to the masterlist (see MASTERLIST below):
-- only humans are population.
--
-- LIMITATIONS:
-- * Bots occupy real player slots, so a full server starves
--   bot_create (it returns nil; retry later) -- and the capacity
--   advertised to the masterlist shrinks by the number of live bots.
--   They never keep a person out, though: a person who connects when
--   every seat is taken gets a bot's (GIVE WAY, below), and the bot's
--   owner puts it back when a seat comes free.
-- * A bot has no peer, so the engine's disconnect can't touch it.
--   This lib hooks disconnect()/disconnect_now() and destroys the bot
--   instead, so a kick from anywhere does what the caller meant. Left
--   to the engine it is a silent no-op, and a kicker with a timer
--   behind it then repeats forever.
-- * There is no client behind the slot: version/handshake/quirks
--   never arrive (mods keying on client identity see zeroes, RTT
--   reads 500), and since AoS hit detection is client-side, bots
--   never deal damage by "shooting" -- a bot script must raycast and
--   damage_player itself. Bots take damage normally: enemy clients
--   report hits on them like on anyone.
-- * Movement is straight-line demoncore physics at server tick rate:
--   no pathfinding, only the 1-block step-up and the jump key. Bots
--   drown, take water and fall damage, and get stuck on cliffs.
-- * Names are truncated to 15 bytes here because the C on_join
--   copies them unbounded.
-- * Reload this lib together with every script that uses it
--   (lsdctl load lib_bot hostage ...): reloading the lib alone
--   destroys the registry under its dependents' feet, which is also
--   why bot_destroy is idempotent.
local mod = init_mod();

require "lib_bulk_destroy";   -- bdestroy_* for bot_dig_block below

getcfg("bot_shoot_range", 128);     -- max bullet reach, in blocks
getcfg("bot_grenade_speed", 1.0);   -- throw speed (|vel|); a client's orientation throw is ~1
getcfg("bot_grenade_max_fuse", 3.0);-- longest fuse a bot will cook toward
getcfg("bot_grenade_danger_ttl", 6);-- forget a tracked live grenade after this long
getcfg("bot_hide_from_masterlist", true);-- advertise humans only, not bots

local KEY = {up=1, down=2, left=4, right=8,
             jump=16, crouch=32, sneak=64, sprint=128};
local TOOL = {spade=0, block=1, gun=2, grenade=3};

local bots = {};    -- pid -> bot table
local ready = true; -- false while a map is loading

-- pid -> true for a client that has a real peer but is not a person:
-- a headless client driven by a script, which is population no more
-- than a scripted bot is. Nothing here detects them -- it cannot, the
-- evidence is in the version handshake -- so another module marks
-- them and this one only has to agree about what the count means.
-- lib_headless is that module.
local nonhuman = {};

-- Defined in the MASTERLIST section at the bottom, declared here
-- because bot_mark_nonhuman above it calls it. A forward local and not
-- a global: a global would be one more name in a table this file
-- otherwise keeps clean, and nothing outside has any business calling
-- it.
local advertise_humans;

-- Who has a client behind him (THE PEOPLE, below): pid -> true, and the
-- same as a list in id order (nil: to be listed again). Declared here
-- because the disconnect hooks above that section forget a person.
local person = {};
local people = nil;

local function forget_person(pid)
	if (person[pid]) then
		person[pid] = nil;
		people = nil;
	end
end

local function has_bit(bits, key)
	return bits % (2*key) >= key;
end

function bot_is_bot(pid)
	return bots[pid] ~= nil;
end

-- Mark (or unmark) a pid as a client that must not be advertised as a
-- player. Separate from bot_is_bot on purpose: these have a peer, a
-- handshake and an RTT, so everything else in the server should keep
-- treating them as the clients they are. The masterlist count is the
-- one place the distinction matters.
function bot_mark_nonhuman(pid, yes)
	nonhuman[pid] = yes and true or nil;
	advertise_humans();
end

function bot_is_nonhuman(pid)
	return bots[pid] ~= nil or nonhuman[pid] == true;
end

-- Headless and nothing else: a client with a peer and a handshake, but
-- no person. NOT the same question as bot_is_nonhuman, which also
-- answers yes for this lib's own bots, and the difference matters to
-- anything a scripted bot genuinely takes part in. A guard bot on
-- hallwayatnight carries a lit flashlight that every client has to be
-- told about; a headless client carries nothing and cannot read the
-- extension that would describe it.
function bot_is_headless(pid)
	return nonhuman[pid] == true;
end

function bot_get(pid)
	return bots[pid];
end

local function bot_join(pid, b)
	-- tool and color ride the spawn_player hook below, which this
	-- triggers too
	on_join(pid, b.team, b.gun, b.name);
end

-- every (re)spawn resets tool and block color in the C core; put the
-- bot's own back
function mod.after.spawn_player(pid)
	local b = bots[pid];
	if (b ~= nil) then
		on_tool_change(pid, b.tool);
		if (b.block_color ~= nil) then
			on_color_change(pid, b.block_color);
		end
	end
end

--=========================== VISIBILITY =============================--
-- What a client is told to make of a bot, as opposed to what the game
-- makes of it. A bot is a player in every way that matters -- it is
-- drawn, shot at, killed, and every packet about it is ordinary -- but
-- it has no business on a scoreboard or in a player count, and the
-- aosprotocol Silent Player extension is the way to say so.
--
-- Expressed as a table of names rather than a bitmask on purpose. The
-- numbers belong to lib_silent_player, and a caller that spelled them
-- out would break the moment that module was not loaded: SILENT_HIDE_ROSTER
-- is nil then, and `nil + nil` is an error inside whoever was only
-- trying to make a bot. Names cost nothing and cannot be nil.
--
--   silent = {roster=true, presence=true, stats=true}
--
-- Each key is a thing to HIDE, so an omitted key is a thing left shown:
-- the table above hides a bot everywhere but the kill feed, which is the
-- Fall's case -- fallers are scenery, but killing one is the whole point
-- of being down there and the feed is where that gets said.
local SILENT_KEYS = {
	roster   = "SILENT_HIDE_ROSTER",
	presence = "SILENT_HIDE_PRESENCE",
	killfeed = "SILENT_HIDE_KILLFEED",
	stats    = "SILENT_NO_STATS",
};

-- CLIENTS THAT DO NOT SPEAK THE EXTENSION are the normal case today --
-- it is unreleased, so that is all of them -- and they are handled by
-- there being nothing to handle. lib_silent_player sends its packets
-- only to clients that negotiated ext 3, so a client that did not simply
-- sees the bot as an ordinary player, exactly as it did before any of
-- this existed. There is no fallback and there cannot be one: a
-- scoreboard row is drawn by the client out of packets it must keep
-- receiving, and the server cannot un-draw it.
--
-- The same is true one level up, when lib_silent_player is not loaded at
-- all: this returns nothing and every bot is visible. A visibility
-- request is a preference, never a requirement, and no bot fails to be
-- created over one.
local function silent_mask(silent)
	if (silent == nil or silent_set == nil) then
		return nil;
	end

	local mask = 0;
	for key,global in pairs(SILENT_KEYS) do
		if (silent[key]) then
			mask = mask + (_G[global] or 0);
		end
	end

	return mask;
end

-- Apply a bot's stored preference. Safe to call at any time and as often
-- as you like: lib_silent_player holds the mask per player id and says
-- nothing on the wire when it is already what was asked for.
local function apply_silence(pid)
	local b = bots[pid];
	if (b == nil) then
		return;
	end

	local mask = silent_mask(b.silent);
	if (mask ~= nil) then
		silent_set(pid, mask);
	end
end

-- Change what a bot is hidden from after the fact, in the same shape
-- bot_create takes. Passing nil makes it an ordinary visible player
-- again.
function bot_silence(pid, silent)
	local b = bots[pid];
	if (b == nil) then
		return false;
	end

	b.silent = silent;

	if (silent_set ~= nil) then
		silent_set(pid, silent_mask(silent) or 0);
	end
	return true;
end

-- Re-apply every bot's preference. The hook for lib_silent_player having
-- arrived, or come back, after the bots did: it starts with an empty
-- table and knows nothing about anybody until it is told again.
function bot_resilence()
	for pid in pairs(bots) do
		apply_silence(pid);
	end
end

-- Seats nobody holds, of get_effective_max_players.
local function free_seats()
	local n = 0;
	for _ in piditer(PID_BROADCAST) do n = n + 1; end
	return get_effective_max_players() - n;
end

-- The seats a bot may still take: the free ones but the last, which is
-- the server's own hand (GIVE WAY, below). The one place that rule is
-- counted: bot_create below, and an owner that says why its fleet is
-- short (engine_bots).
function bot_seats_free()
	return math.max(0, free_seats() - 1);
end

function bot_create(opts)
	if (opts.team ~= 1 and opts.team ~= 2) then
		error("bot_create: team must be 1 or 2", 2);
	end
	if (type(opts.name) ~= "string") then
		error("bot_create: name required", 2);
	end
	if (opts.tool ~= nil and TOOL[opts.tool] == nil) then
		error("bot_create: unknown tool "..tostring(opts.tool), 2);
	end

	if (not ready) then
		return nil; -- map loading
	end

	-- the last free seat is the server's own hand (GIVE WAY, below)
	if (bot_seats_free() == 0) then
		return nil; -- server full
	end
	local pid = server.assign_new_pid();
	if (pid >= MAX_PLAYERS) then
		return nil; -- server full
	end

	-- register before joining so spawn_at is consulted for the
	-- very first spawn already
	bots[pid] = {
		team = opts.team,
		name = string.sub(opts.name, 1, 15),
		gun = opts.gun or 0,
		tool = TOOL[opts.tool or "block"],
		block_color = opts.block_color,
		spawn_at = opts.spawn_at,
		think = opts.think,
		silent = opts.silent,
		data = opts.data or {},
		want = 0,
	};

	on_successful_connect(pid);
	bot_join(pid, bots[pid]);

	-- after the join, not before it: the flags are about a player id the
	-- clients have been told about, and there is nothing to be silent
	-- about until they have
	apply_silence(pid);

	return pid;
end

function bot_destroy(pid)
	if (bots[pid] ~= nil) then
		-- the chained disconnect tells every module the "player"
		-- left; our own after-hook then drops the registry entry
		on_disconnect(pid);
	end
end

-- GIVE WAY. A person who connects when every seat is taken would be
-- turned away: the core's assign_new_pid finds no free id below
-- get_effective_max_players and answers MAX_PLAYERS, which
-- on_any_connect turns into a disconnect with reason 4, "server full"
-- (funcs_event.c:28-35). Bots are not worth that. So one bot leaves
-- and its id is the person's: one of the bot engine's fleet if there
-- is one (lib_botlink marks its own), since they are many and alike;
-- else any. Its owner finds it gone and tops up again when a seat
-- comes free -- engine_bots, guards, a gamemode's own bots all do.
--
-- Only people reach this hook: bot_create asks the core's own
-- server.assign_new_pid, which is not the chain, so a bot never makes
-- another give way. Seats are never more than get_effective_max_players
-- either way: the person gets the id the bot had.
--
-- AND ONE SEAT STAYS FREE while there are bots. The server acts through
-- a free slot when nobody does (get_anon_pid: map_layout's doors, every
-- block a script places), and with no slot free that is 255, which the
-- Lua API refuses -- a door would stop the tick that moved it. So a bot
-- is never made into the last free seat, and a person who takes it
-- makes a bot give way to keep one. With no bots left, people may fill
-- every seat: 255 people on one server is not a case worth a reserve.
local function give_way_victim()
	local any, fleet;
	for pid, b in pairs(bots) do
		if (any == nil or pid > any) then
			any = pid;
		end
		if (b.data ~= nil and b.data.botlink and (fleet == nil or pid > fleet)) then
			fleet = pid;
		end
	end
	return fleet or any;
end

local function give_way()
	local victim = give_way_victim();
	local name = bots[victim].name;
	local ok, err = pcall(bot_destroy, victim);
	if (not ok) then
		log("lib_bot: every seat taken, and bot #%d could not give way: %s",
			victim, tostring(err));
		return false;
	end

	log("lib_bot: every seat taken: bot #%d (%s) gives way to a person",
		victim, tostring(name));
	return true;
end

function mod.assign_new_pid()
	local pid = mod.next.assign_new_pid();
	if (next(bots) == nil) then
		return pid;
	end

	if (pid >= MAX_PLAYERS) then
		if (not give_way()) then
			return pid;
		end
		pid = mod.next.assign_new_pid();
	end

	-- the person is not connected yet, so the seat it is given still
	-- counts as free: one free means it was the last
	if (pid < MAX_PLAYERS and next(bots) ~= nil and free_seats() <= 1) then
		give_way();
	end
	return pid;
end

function bot_walk(pid, keys)
	local want = 0;

	if (keys.forward) then want = want + KEY.up;     end
	if (keys.back)    then want = want + KEY.down;   end
	if (keys.left)    then want = want + KEY.left;   end
	if (keys.right)   then want = want + KEY.right;  end
	if (keys.jump)    then want = want + KEY.jump;   end
	if (keys.crouch)  then want = want + KEY.crouch; end
	if (keys.sneak)   then want = want + KEY.sneak;  end
	if (keys.sprint)  then want = want + KEY.sprint; end

	bots[pid].want = want;
end

function bot_keys(pid, mask)
	bots[pid].want = mask;
end

function bot_stop(pid)
	bots[pid].want = 0;
end

function bot_crouch(pid)
	bots[pid].want = KEY.crouch;
end

function bot_look_toward(pid, dir)
	on_orientation(pid, dir);
end

function bot_look_at(pid, pos)
	local p = get_position(pid);
	local dx, dy, dz = pos.x-p.x, pos.y-p.y, pos.z-p.z;
	local len = math.sqrt(dx*dx + dy*dy + dz*dz);

	if (len > 0.001) then
		on_orientation(pid, {x=dx/len, y=dy/len, z=dz/len});
	end
end

function bot_set_tool(pid, tool)
	bots[pid].tool = TOOL[tool] or tool;
	on_tool_change(pid, bots[pid].tool);
end

function bot_set_block_color(pid, color)
	bots[pid].block_color = color;
	on_color_change(pid, color);
end

function bot_chat(pid, msg)
	on_chat(pid, msg, 0);
end

function bot_teleport(pid, pos)
	set_position(pid, pos);
end

function bot_heal(pid)
	set_hp(pid, 100);
end

-- Is that voxel solid? Off the map, the answer is no.
--
-- is_solid does NOT tolerate being asked about a cell outside the world:
-- get_ivec3 (lsd/src/lua.c) raises a Lua error for x or y outside
-- [0,512) and for z >= 64, which surfaces as
--   PANIC: unprotected error in call to Lua API (ivec3 is out of bounds)
-- and takes the server with it. Only z < 0 is answered gracefully, by
-- is_solid itself.
--
-- Bots probe the cell in front of them, under their feet, above their
-- head -- all derived from a float position and an orientation, so all
-- capable of landing a block outside the map when a bot walks near an
-- edge. Every such probe goes through here.
function bot_solid(x, y, z)
	if (x < 0 or x >= 512) then return false; end
	if (y < 0 or y >= 512) then return false; end
	if (z < 0 or z >= 64) then return false; end
	return is_solid({x=x, y=y, z=z});
end

-- Same guard for a cell a bot wants to dig: silently skip anything off
-- the map rather than letting bdestroy_block_action raise.
-- A bot digging is the server breaking a block for the bot: as the bot,
-- so the question every edit answers to (may_edit_block) is asked of it
-- and what a gamemode protects stands. Whether it dug is whether it was
-- allowed.
function bot_dig_block(x, y, z, pid)
	if (not bot_solid(x, y, z)) then return false; end
	return edit_as(pid, bdestroy_block_action, {x=x, y=y, z=z}, 1);
end

-- THE BODY, relative to pos (the eye; z grows down): the box demoncore
-- moves (boxclipmove), 0.45 over the eye and 0.45 to a side; the feet 2.25
-- under it standing (the spawn height, main.c's highest_point_spawn, 2.251
-- over the ground, agrees), 1.35 crouched -- change_crouch lowers the eye
-- 0.9 and leaves the feet where they were. The server's inputs are the
-- body's real crouch state: on_move_input moves the body exactly when the
-- crouch bit changes (funcs_event.c). Where a bot stands and digs, and
-- where a bullet meets a man (COMBAT), are both this body.
--
-- FIXME (WORK.md item 35): this mirrors LSd's body geometry. When LSd is
-- updated (dev/bump-lsd.sh) and the code named below changes -- its body,
-- its crouch, or LSd judging hits itself -- this body, the judge in COMBAT and
-- brain_sim.h's bs_ray_hits must be made to match again.
-- tests/hit_judge_test.lua fails until these lines name the new code's
-- checksums:
-- lsd: src/demoncore.c boxclipmove fnv1a32 9ff6863f
-- lsd: src/demoncore.c check_collision fnv1a32 7484eb58
-- lsd: src/demoncore.c change_crouch fnv1a32 3437006c
-- lsd: src/demoncore.c try_uncrouch fnv1a32 39e15a99
local BODY_TOP, BODY_RADIUS = -0.45, 0.45;
local BODY_FEET = {[false] = 2.25, [true] = 1.35};

-- The z of the block at the middle of a bot's body, with the block
-- above it and the one below making the three a standing body fills --
-- which is what a bot has to dig to walk on through a wall. Measured up
-- from the feet and not down from the eye, because the eye moves when the
-- body crouches and the feet do not.
--
-- The 0.01 keeps feet resting on a floor in the block above it instead
-- of rounding them into the floor itself.
function bot_body_center_z(pid)
	local p = get_position(pid);
	local crouched = has_bit(get_inputs(pid), KEY.crouch);
	local feet = p.z + BODY_FEET[crouched];

	return math.floor(feet - 0.01) - 1;
end

function bot_distance_to(pid, target)
	local a = get_position(pid);
	local b = type(target) == "number" and get_position(target) or target;
	local dx, dy, dz = a.x-b.x, a.y-b.y, a.z-b.z;

	return math.sqrt(dx*dx + dy*dy + dz*dz);
end

-- opts: team=, within=, include_bots=, visible= (require line of sight),
-- reject=function(pid) skip a candidate when it returns true
function bot_nearest_player(pid, opts)
	opts = opts or {};
	local best, bestdist = nil, opts.within or math.huge;

	-- Cheapest test first: a line of sight is a raycast across the map,
	-- the costliest thing a bot does, so it is cast only for a candidate
	-- nearer than the best so far -- never for one that could not win.
	for i in piditer(PID_BROADCAST) do
		if (i ~= pid and is_alive(i)
		    and (opts.include_bots or bots[i] == nil)
		    and (opts.team == nil or get_team(i) == opts.team)
		    and (opts.reject == nil or not opts.reject(i))) then
			local d = bot_distance_to(pid, i);
			if (d < bestdist and (not opts.visible or bot_can_see(pid, i))) then
				best, bestdist = i, d;
			end
		end
	end

	return best, best ~= nil and bestdist or nil;
end

--============================ COMBAT ============================--
-- lsd runs bullet hit-detection on the CLIENT, so a peerless bot deals
-- no bullet damage on its own -- we raycast and damage here, mirroring
-- the AoS spread/recoil/damage the client would apply. Grenades are the
-- opposite: the server detonates them and deals blast damage itself, so
-- a bot only has to compute a good throw and call on_grenade().

-- AoS weapon feel. spread/recoil are the client-side numbers (lsd has
-- none server-side); fire is the cadence lsd already enforces
-- (main.c fireTime); dmg mirrors get_hit_damage's dmgmap[gun][part].
local WEAPON = {
	[0] = {fire=0.5, spread=0.006, recoil=0.060, pellets=1,
	       dmg={head=100, torso=49, limb=33}}, -- rifle
	[1] = {fire=0.1, spread=0.012, recoil=0.018, pellets=1,
	       dmg={head=75,  torso=29, limb=18}}, -- smg
	[2] = {fire=1.0, spread=0.024, recoil=0.045, pellets=8,
	       dmg={head=37,  torso=27, limb=16}}, -- shotgun
};

-- The body a bullet meets is THE BODY (above), cut into parts at the
-- heights of the client's hit boxes (zerospades Player::GetHitBoxes, the
-- gaze level): the head to 0.2 under the eye, the torso down to where the
-- legs begin -- 1.05 standing, 0.55 crouched, the thighs out in front of
-- a crouched man's belly, so nearer a shot from the front -- the legs
-- below. The server judges no hit itself (clients do): this is ours.
local HEAD_BOTTOM = 0.2;
local LEGS_TOP = {[false] = 1.05, [true] = 0.55};

local function vlen(v) return math.sqrt(v.x*v.x + v.y*v.y + v.z*v.z); end

local function normalize(v)
	local l = vlen(v);
	if (l < 1e-9) then return {x=0, y=0, z=0}; end
	return {x=v.x/l, y=v.y/l, z=v.z/l};
end

local function dir_to(from, to)
	return normalize({x=to.x-from.x, y=to.y-from.y, z=to.z-from.z});
end

-- add a random cube offset scaled by `spread` and renormalize -- the
-- same thing the AoS client does to a bullet's direction
local function apply_spread(dir, spread)
	return normalize({
		x = dir.x + (math.random()*2-1)*spread,
		y = dir.y + (math.random()*2-1)*spread,
		z = dir.z + (math.random()*2-1)*spread,
	});
end

-- rotate a direction: pitch up by `up` radians (z is down, so up is
-- -z) and yaw by `yaw` radians about vertical
local function aim_offset(dir, up, yaw)
	local hlen = math.sqrt(dir.x*dir.x + dir.y*dir.y);
	local e = math.atan2(-dir.z, hlen) + up;      -- new elevation
	local a = math.atan2(dir.y, dir.x) + yaw;      -- new heading
	local ch = math.cos(e);
	return {x=ch*math.cos(a), y=ch*math.sin(a), z=-math.sin(e)};
end

-- does the ray from `start` along `dir` (a unit vector) strike enemy
-- `tgt` before any wall? returns the body part ("head"/"torso"/"limb") or
-- nil. The body is upright: the ray is taken where it passes nearest his
-- axis.
local function ray_hits_player(start, dir, tgt, range)
	local p = get_position(tgt);
	local crouched = has_bit(get_inputs(tgt), KEY.crouch);
	local h = dir.x*dir.x + dir.y*dir.y;
	if (h < 1e-9) then return nil; end
	local t = ((p.x-start.x)*dir.x + (p.y-start.y)*dir.y) / h;  -- along the ray, to his axis
	if (t <= 0 or t > range) then return nil; end

	local c = {x=start.x+dir.x*t, y=start.y+dir.y*t, z=start.z+dir.z*t};
	local hd = math.sqrt((c.x-p.x)^2 + (c.y-p.y)^2); -- horizontal miss
	if (hd > BODY_RADIUS) then return nil; end

	local zrel = c.z - p.z;
	if (zrel < BODY_TOP or zrel > BODY_FEET[crouched]) then return nil; end

	-- wall in the way? raycast to the impact point; a solid nearer than
	-- the target blocks the shot
	local wall = raycast(start, c, false);
	if (wall ~= nil) then
		local wd2 = (wall.x-start.x)^2 + (wall.y-start.y)^2 + (wall.z-start.z)^2;
		if (wd2 < t*t*0.98) then return nil; end
	end

	if (zrel < HEAD_BOTTOM) then return "head";
	elseif (zrel >= LEGS_TOP[crouched]) then return "limb";
	else return "torso"; end
end
-- the judge, for a test or a script that shoots for a bot
bot_hit_part = ray_hits_player;

-- clear line of sight from pid's eyes to a target (a pid or a pos)?
-- false when a wall sits nearer than the target
function bot_can_see(pid, target)
	local a = get_position(pid);
	local b = type(target) == "number" and get_position(target) or target;
	local hit = raycast(a, b, false);
	if (hit == nil) then
		return true;
	end
	local hd2 = (hit.x-a.x)^2 + (hit.y-a.y)^2 + (hit.z-a.z)^2;
	local td2 = (b.x-a.x)^2 + (b.y-a.y)^2 + (b.z-a.z)^2;
	return hd2 >= td2 - 1.0;
end

-- face a target (a pid or a pos) on the horizontal plane, gaze level
-- -- for walking without terrain slopes tilting the aim
function bot_look_horizontal(pid, dest)
	local p = get_position(pid);
	local d = type(dest) == "number" and get_position(dest) or dest;
	local dx, dy = d.x-p.x, d.y-p.y;
	local l = math.sqrt(dx*dx + dy*dy);
	if (l > 0.001) then
		on_orientation(pid, {x=dx/l, y=dy/l, z=0});
	end
end

-- turn smoothly toward a target (a fraction `rate` of the way each
-- call); returns true once within `tol` radians. This is the "aim".
function bot_aim_at(pid, target, rate, tol)
	local want = dir_to(get_position(pid), target);
	local cur = get_orientation(pid);
	rate = rate or 0.35;

	local blended = normalize({
		x = cur.x + (want.x-cur.x)*rate,
		y = cur.y + (want.y-cur.y)*rate,
		z = cur.z + (want.z-cur.z)*rate,
	});
	on_orientation(pid, blended);

	local dot = cur.x*want.x + cur.y*want.y + cur.z*want.z;
	return dot >= math.cos(tol or 0.05);
end

-- A ROUND ON A BLOCK, as the client wears one (OpenSpades Sources/Client/
-- Player.cpp, FireWeapon, 664-705): the block the ray meets first, if no
-- man is nearer, loses the gun's damage (Weapon.cpp GetDamage(HitTypeBlock),
-- the 0.75 guns: rifle 50 line 216, SMG 34 line 243, shotgun 22 a pellet
-- line 273) off its health -- 100 to begin with (GameMap.cpp swapColor 516,
-- World.cpp ApplyBlockActions 233/237), back to 100 ten seconds after its
-- last hit (World.cpp MarkBlockForRegeneration 136-141, the queue 70-87) --
-- and at 0 or under the shooter sends its destroy, one a shot (Player.cpp
-- blockDestroyed); the blocks at z 62 and 63 are never worn. The client's
-- own health is in its map; the server keeps none, so the bots' is here.
-- The destroy goes in as a client's BlockAction does (on_block_action):
-- whatever a gamemode keeps (may_edit_block, its zones) stays, and a block
-- left at 0 is asked again at its next hit, as the client asks. NOT A
-- BLOCK OF ITS OWN TEAM'S (the owner, 2026-12-15: "yes. but not their
-- team's"): the round stops there and wears nothing (block_team,
-- lib_block_filter). Stray rounds wear too: they are rounds.
local BLOCK_DMG = {[0] = 50, [1] = 34, [2] = 22};
local BLOCK_HP, BLOCK_HEAL = 100, 10;
local worn, nworn = {}, 0;   -- voxel -> {hp, at}: blocks hit in the last BLOCK_HEAL s

local function forget_healed(now)
	local left = 0;
	for k, w in pairs(worn) do
		if (now - w.at >= BLOCK_HEAL) then worn[k] = nil; else left = left + 1; end
	end
	nworn = left;
end

-- a round of `gun` from `pid` on the solid block (x, y, z); true when it
-- sent the destroy (may_break: none sent yet for this shot)
function bot_round_on_block(pid, x, y, z, gun, may_break)
	local dmg = BLOCK_DMG[gun];
	if (dmg == nil or z >= 62 or not bot_solid(x, y, z)) then return false; end
	if (block_team ~= nil and block_team(x, y, z) == get_team(pid)) then return false; end
	local now, k = get_time(), x + 512 * y + 262144 * z;
	local w = worn[k];
	if (w == nil or now - w.at >= BLOCK_HEAL) then
		if (w == nil) then
			if (nworn >= 4096) then forget_healed(now); end
			nworn = nworn + 1;
		end
		w = {hp = BLOCK_HP};
		worn[k] = w;
	end
	w.hp, w.at = math.max(0, w.hp - dmg), now;
	if (w.hp > 0 or not may_break) then return false; end
	on_block_action(pid, {x = x, y = y, z = z}, 1);
	if (not bot_solid(x, y, z)) then
		worn[k] = nil;
		nworn = nworn - 1;
	end
	return true;
end

-- fire the equipped gun along the current aim, respecting cadence,
-- spread, recoil and (for a moving shooter) doubled spread. Damages
-- whoever the perturbed ray strikes. Returns hits, or false if the gun
-- is still cycling.
function bot_shoot(pid, opts)
	opts = opts or {};
	local b = bots[pid];
	local w = WEAPON[get_gun(pid)];
	local now = get_time();

	if (b == nil or w == nil or get_tool(pid) ~= TOOL.gun) then return false; end
	if (now - (b.lastfire or 0) < w.fire) then return false; end
	b.lastfire = now;

	local base = get_orientation(pid);
	local team = get_team(pid);
	local range = opts.range or bot_shoot_range;

	local v = get_velocity(pid);
	local moving = (v.x*v.x + v.y*v.y + v.z*v.z) > 0.0004;
	local spread = w.spread * (moving and 2 or 1) * (opts.spread_mult or 1);

	-- current recoil kick (climbs with sustained fire, decays in tick)
	local kick = b.recoil or 0;

	local hits, broke = 0, false;
	local start = get_position(pid);
	for _=1, w.pellets do
		local dir = aim_offset(base, kick, (math.random()*2-1)*kick*0.5);
		dir = apply_spread(dir, spread);

		local best, bestpart, bestt;
		for i in piditer(PID_BROADCAST) do
			if (i ~= pid and is_alive(i) and get_team(i) ~= team
			    and (opts.reject == nil or not opts.reject(i))) then
				local part = ray_hits_player(get_position(pid), dir, i, range);
				if (part ~= nil) then
					local d = bot_distance_to(pid, i);
					if (best == nil or d < bestt) then
						best, bestpart, bestt = i, part, d;
					end
				end
			end
		end

		if (best ~= nil) then
			damage_player_directional(best, w.dmg[bestpart],
				get_position(pid), bestpart == "head" and 1 or 0, pid);
			hits = hits + 1;
		else
			-- no man before a wall (ray_hits_player): the block it meets
			-- (the server's ray goes round the map's edges, its voxel not)
			local vox = raycast(start, {x = start.x + dir.x * range, y = start.y + dir.y * range,
				z = start.z + dir.z * range}, false);
			if (vox ~= nil and bot_round_on_block(pid, vox.x % 512, vox.y % 512, vox.z, get_gun(pid), not broke)) then
				broke = true;
			end
		end
	end

	-- climb the recoil, and show the muzzle to clients for one tick
	b.recoil = kick + w.recoil;
	send_mouse_input(PID_BROADCAST, 1, pid);
	b.muzzle = now;

	return hits;
end

-- One spade swing: AoS spade cadence and reach, the same body test a
-- bullet uses. The hit goes through on_hit, which is what a client's
-- Hit packet becomes, so team checks and every damage hook apply.
local SPADE_FIRE, SPADE_REACH = 0.25, 3.0;

function bot_melee(pid, opts)
	local b = bots[pid];
	if (b == nil or get_tool(pid) ~= TOOL.spade) then return nil; end
	local now = get_time();
	if (now - (b.lastswing or 0) < SPADE_FIRE) then return nil; end
	b.lastswing = now;

	local reach = opts and opts.reach or SPADE_REACH;
	local start, dir, team = get_position(pid), get_orientation(pid), get_team(pid);
	local best, bestd;
	for i in piditer(PID_BROADCAST) do
		if (i ~= pid and is_alive(i) and get_team(i) ~= team
		    and ray_hits_player(start, dir, i, reach) ~= nil) then
			local d = bot_distance_to(pid, i);
			if (best == nil or d < bestd) then best, bestd = i, d; end
		end
	end
	if (best == nil) then return false; end
	on_hit(pid, 4, best);
	return true;
end

-- step lsd's own grenade physics for up to `fuse` seconds, tracking the
-- point of closest approach to `target` (nil = don't care). Returns the
-- detonation position, the time of closest approach (for cooking), and
-- the miss distance.
local function sim_grenade(startpos, vel, target, fuse)
	local pos = {x=startpos.x, y=startpos.y, z=startpos.z};
	local v = {x=vel.x, y=vel.y, z=vel.z};
	local dt, t = 1/60, 0;
	local best_d2, best_t = math.huge, fuse;

	while (t < fuse) do
		pos, v = simulate_grenade_physics(pos, v, dt);
		t = t + dt;
		if (target ~= nil) then
			local d2 = (pos.x-target.x)^2 + (pos.y-target.y)^2 + (pos.z-target.z)^2;
			if (d2 < best_d2) then best_d2, best_t = d2, t; end
		end
	end

	return pos, best_t, target and math.sqrt(best_d2) or 0;
end

-- Solve for a throw that lands a grenade on `target`, at one of four
-- accuracy tiers (1 = crude lob, 4 = searched + cooked). Returns
-- {vel=, fuse=, err=} or nil. Uses the real physics simulator, so it
-- respects walls and bounces for free.
function bot_grenade_solution(pid, target, accuracy)
	accuracy = accuracy or 3;
	local start = get_position(pid);
	local speed = bot_grenade_speed;
	local maxf = bot_grenade_max_fuse;

	local dx, dy = target.x-start.x, target.y-start.y;
	local hlen = math.sqrt(dx*dx + dy*dy);
	if (hlen < 1e-6) then return nil; end
	local hx, hy = dx/hlen, dy/hlen;

	-- tier 1: no search -- a fixed 35-degree lob straight at the target,
	-- deliberately sloppy and left uncooked
	if (accuracy <= 1) then
		local e = 0.6 + (math.random()*2-1)*0.25;
		local ch = math.cos(e);
		return {vel={x=hx*ch*speed, y=hy*ch*speed, z=-math.sin(e)*speed},
		        fuse=maxf, err=hlen};
	end

	-- tiers 2-4: sweep launch elevation and keep the best landing; finer
	-- sweeps and cooking at higher tiers
	local steps = ({[2]=8, [3]=18, [4]=36})[accuracy] or 18;
	local best;
	for i=0, steps do
		local e = -0.2 + (1.5 * i/steps);          -- slightly down .. ~85 up
		local ch, cz = math.cos(e), -math.sin(e);
		local vel = {x=hx*ch*speed, y=hy*ch*speed, z=cz*speed};
		local _, tclose, err = sim_grenade(start, vel, target, maxf);
		if (best == nil or err < best.err) then
			best = {vel=vel, fuse=tclose, err=err};
		end
	end

	if (best == nil) then return nil; end
	-- cook (detonate on arrival) only at tier 3+; tier 2 throws long-fused
	if (accuracy < 3) then best.fuse = maxf; end
	return best;
end

-- aim at, then throw a grenade at `target`. Returns true if a throw was
-- made (tier-1 always throws; higher tiers only if the solution lands
-- within `tolerance` blocks, default 4).
function bot_lob_grenade(pid, target, opts)
	opts = opts or {};
	local sol = bot_grenade_solution(pid, target, opts.accuracy);
	if (sol == nil) then return false; end
	if ((opts.accuracy or 3) > 1 and sol.err > (opts.tolerance or 4)) then
		return false; -- no good arc; don't waste the nade
	end

	on_orientation(pid, normalize(sol.vel));
	-- on_grenade registers it (server will detonate + blast) and shows
	-- it to everyone; team comes from the bot's own player slot
	on_grenade(pid, get_position(pid), sol.vel, sol.fuse);
	return true;
end

-- grenades the bot should fear: precomputed on throw (like AoS's
-- exp_position), pruned as they expire
local dangers = {}; -- list of {pos=, at=, team=}

function mod.after.on_grenade(pid, pos, vel, fuse)
	local land = sim_grenade(pos, vel, nil, fuse);
	dangers[#dangers+1] = {pos=land, at=get_time()+fuse, team=get_team(pid)};
end

-- nearest live enemy blast within `radius` (default 20) that threatens
-- pid, or nil. Pass ignore_chance (e.g. 0.1) to let bots be humanly
-- oblivious sometimes.
function bot_incoming_grenade(pid, opts)
	opts = opts or {};
	if (opts.ignore_chance and math.random() < opts.ignore_chance) then
		return nil;
	end

	local me = get_position(pid);
	local team = get_team(pid);
	local now = get_time();
	local radius = opts.radius or 20;
	local best, best_d2;

	for _, d in ipairs(dangers) do
		if (d.at > now and d.team ~= team) then
			local d2 = (me.x-d.pos.x)^2 + (me.y-d.pos.y)^2 + (me.z-d.pos.z)^2;
			if (d2 < radius*radius and (best == nil or d2 < best_d2)) then
				best, best_d2 = d.pos, d2;
			end
		end
	end

	return best;
end

function mod.get_spawn_position(pid)
	local b = bots[pid];
	if (b ~= nil and b.spawn_at ~= nil) then
		local pos = b.spawn_at(pid);
		if (pos ~= nil) then
			return pos;
		end
	end

	return mod.next.get_spawn_position(pid);
end

-- drop tracked grenades whose fuse (plus slack) has passed
local function prune_dangers()
	local now = get_time();
	for i=#dangers,1,-1 do
		if (now - dangers[i].at > bot_grenade_danger_ttl) then
			table.remove(dangers, i);
		end
	end
end

--========================== MASTERLIST ==========================--
-- Bots are scenery, not population: the public server list must only
-- ever advertise humans. Nothing in C computes that count -- upstream
-- masterlist.lua recomputes it from every is_joined() pid (bots
-- included) and masterlist_set_players() is the sole writer of
-- st->ms.players -- so overwriting it from here is the whole fix.
--
-- Same policy as masterlist.lua's calc_players(), which is a local we
-- can't reuse: a slot that isn't a joined human comes off the
-- advertised maximum instead, whether it holds a connecting peer or a
-- bot. So five bots on a 32-slot server read "0/27": nobody playing,
-- and 27 seats really are free. The recompute is absolute, not a
-- subtraction, so it can run as often as we like.
advertise_humans = function()
	if (not bot_hide_from_masterlist
			or (next(bots) == nil and next(nonhuman) == nil)) then
		return; -- nothing of ours to hide; masterlist.lua is right
	end

	local players = 0;
	local max = get_effective_max_players();

	for i in piditer(PID_BROADCAST) do
		if (bots[i] ~= nil or nonhuman[i] or not is_joined(i)) then
			max = max - 1;
		else
			players = players + 1;
		end
	end

	-- The advertised maximum cannot be less than the number of people
	-- already playing, and must not go below zero: st->ms.maxplayers is a
	-- uint8_t (masterlist.h:12), so a negative Lua number would wrap to
	-- something large and the server would advertise hundreds of free
	-- seats. Reachable without trying: player_limit_max of 32 with a
	-- hundred headless clients connected gives 32 - 100.
	if (max < players) then
		max = players;
	end

	masterlist_set_players(players);
	masterlist_set_max_players(max);
end

-- xearly is the outermost callchain, so these land after
-- masterlist.lua's own (std) after-hooks on the same events whatever
-- order the two modules were last (re)loaded in -- and still inside
-- the event, while masterlist_service() only ships changes between
-- main-loop iterations, so the padded count never reaches the wire.
mod.xearly.after.on_successful_connect = advertise_humans;
mod.xearly.after.on_join = advertise_humans;
mod.xearly.after.boot_players_to_limbo = advertise_humans;
mod.xearly.after.on_disconnect = function(pid)
	-- Clear first: pids are recycled, and a mark left behind would hide
	-- the next person to be given this one from the player count.
	nonhuman[pid] = nil;
	forget_person(pid);
	advertise_humans();
end;
mod.xearly.after.disconnect_now = advertise_humans;

local report_drops;    -- the send guard's, in THE BROADCASTER below
local next_advertise = 0;

function mod.after.tick()
	-- also once a second: it heals the count if anything else (a
	-- `lsdctl load masterlist`, say) recomputes it with bots in. Every
	-- event that changes it already recomputes it at once (above).
	local now = get_time();
	if (now >= next_advertise) then
		next_advertise = now + 1;
		advertise_humans();
	end
	report_drops(now);

	if (not ready) then
		return;
	end

	prune_dangers();

	for pid, b in pairs(bots) do
		if (not is_joined(pid)) then
			bot_join(pid, b); -- back from map-change limbo
		elseif (is_alive(pid)) then
			if (b.think ~= nil) then
				local status, err = pcall(b.think, pid);
				if (not status) then
					log("lib_bot: think for #%i crashed, disabling: %s",
						pid, tostring(err));
					b.think = nil;
				end
			end

			-- recoil recovers between shots; release the one-tick muzzle
			if (b.recoil ~= nil and b.recoil > 0) then
				b.recoil = b.recoil * 0.8;
				if (b.recoil < 1e-4) then b.recoil = 0; end
			end
			if (b.muzzle ~= nil and get_time() - b.muzzle >= 0.05) then
				b.muzzle = nil;
				send_mouse_input(PID_BROADCAST, 0, pid);
			end

			-- the jump key is one-shot: release it once it worked
			if (has_bit(b.want, KEY.jump) and is_airborne(pid)) then
				b.want = b.want - KEY.jump;
			end

			if (b.want ~= get_inputs(pid)) then
				on_move_input(pid, b.want);
			end
		end
	end
end

-- A bot has no ENet peer, so enet_peer_disconnect on it is a no-op and
-- the slot stays exactly where it was. Anything that kicks -- afkick, a
-- votekick, an admin -- would otherwise get silence back, and anything
-- with a timer behind the kick keeps firing because the player it wanted
-- rid of is still there. Do what the caller asked instead: take the bot
-- out. Whoever owns it can put a fresh one back, which is what bot
-- scripts do anyway.
function mod.disconnect(pid, reason)
	if (bots[pid] ~= nil) then
		bot_destroy(pid);
		return;
	end
	mod.next.disconnect(pid, reason);
end

function mod.disconnect_now(pid, reason)
	if (bots[pid] ~= nil) then
		bot_destroy(pid);
		return;
	end
	mod.next.disconnect_now(pid, reason);
end

function mod.after.on_disconnect(pid)
	bots[pid] = nil;
end

--============================ THE PEOPLE ============================--
-- THE ONE RULE for a fleet: nothing is sent, built, queued or walked for
-- a bot. A bot has no client; whatever a script does for a client's sake
-- -- a packet, a World Update, a queue, a timer, a check of what it
-- negotiated -- done for 230 bots is 230 times the work for nobody. So
-- every loop over the recipients of a send, or over the players for
-- something only a client can want, goes through people_in(set) (or
-- piditer where lib_bot is not loaded: no lib_bot, no bots), and this
-- file's own send guard below is the same test.
--
-- The people are kept as the events say, never walked for: a connect
-- that is not a bot's adds one (bot_create registers its bot before the
-- connect it fires), a disconnect removes one. A headless client
-- (bot_mark_nonhuman) has a peer and stays among them: it is sent what
-- any client is.
local function people_list()
	if (people == nil) then
		people = {};
		for i = 0, MAX_PLAYERS - 1 do
			if (person[i]) then people[#people + 1] = i; end
		end
	end
	return people;
end

-- xearly: before any other module hears of the connect, so a broadcast
-- sent from inside it already counts him (whether he is connected yet is
-- asked of the core at each send: in_set)
function mod.xearly.before.on_successful_connect(pid)
	if (bots[pid] == nil) then
		person[pid] = true;
		people = nil;
	end
end

-- main.c's pid_matches, for one id: is it among a broadcast's recipients?
-- A copy of the C, on purpose: no binding asks pid_matches of one id, and
-- piditer(set) walks every seat in C and yields each bot of a set back
-- into Lua -- per packet, the very walk this section exists to avoid.
-- Tested against the people only (a handful), live at each send, so a
-- team change or a connect in the middle of a tick is seen at once.
--
-- A team in a set is the core's own, 0 and 1 (the spectators' 255):
-- PID_BROADCAST_TEAM(t) takes the script's 1 and 2 and holds t - 1, and
-- get_team says t. So a player's team is get_team - 1 here, or a team's
-- people would be the other team's, and a team of one's the nobody of its
-- own.
local SET = 0x20000000;
local function team_of(i)
	return get_team(i) - 1;
end
local function in_set(set, i)
	local flags = math.floor(set / SET);
	local data = set % SET;
	if (flags == 1) then
		return is_connected(i);
	elseif (flags == 2) then
		return is_connected(i) and i ~= data;
	elseif (flags == 3) then
		return is_joined(i) and team_of(i) == data;
	elseif (flags == 4) then
		return i ~= math.floor(data / 256) and is_connected(i)
			and (not is_joined(i) or team_of(i) ~= data % 256);
	end
	return false;
end

-- piditer(set) without the bots. A pid of the server's own (the
-- console's 255, a fakepid) goes as piditer takes it.
local function none() end
function people_in(set)
	if (set < MAX_PLAYERS) then
		if (bots[set] ~= nil) then return none; end
		return piditer(set);
	end
	if (set < SET) then
		return piditer(set);
	end
	local list, k = people_list(), 0;
	return function()
		while (true) do
			k = k + 1;
			local i = list[k];
			if (i == nil or in_set(set, i)) then return i; end
		end
	end
end

--========================== THE BROADCASTER ==========================--
-- A packet is made for a bot never. A script that has a packet for a
-- group hands it to the core ONCE, addressed to the group: the core makes
-- it once and gives it to the peers that match, bots having none. What a
-- script must not do is walk the players and send one to each -- a bot is
-- a player, so that is a call, a packet made and a packet dropped for
-- each of them, 230 times a message.
--
--   broadcast(set, data [, unreliable])  one raw packet to a group (a
--        PID_BROADCAST... set), or to one person; one call into the core,
--        and none at all if nobody with a client is in it
--   broadcast_each(set, fn)              fn(pid) for each PERSON in the
--        group, for what differs from one recipient to the next (a
--        language, a team's colour, a viewer's own view); people_in is
--        the same walk as an iterator
--
-- Both go through the whole send chain from its top, as send_packet does.
-- The typed sends (send_chat, send_fog, send_block_action...) take a
-- group as they take a pid: send_fog(PID_BROADCAST, c) is already one.
--
-- The core itself sends a bot nothing: its loops walk the slots that have
-- a peer, and a send it makes to one slot with none ends in C before the
-- scripts' chain (patches/lsd 0002). A group goes to the core whole; the
-- core hands it to the peers in it, if any.
--
-- THE SEND GUARD is what is left for a script that walks the players
-- instead. A send it addresses to a bot is dropped at the top of the
-- chain, COUNTED (bot_guard_drops) and reported in the log once a minute
-- when there were any, with the first place each came from: it is a
-- script to fix, never a normal event.
local drops, drops_total = {}, 0;     -- since the last report: by name
local drops_ever = {};                -- since the load: by name
local drops_from = {};                -- name -> where the first came from
local REPORT_EVERY = 60;
local next_report;

-- Who sent it: the first frame outside this file, the core's chain and
-- the senders that only pass a pid on (lib_l10n's l10n_send_chat: the
-- script that called it is the one that chose the bot).
local PASS_ON = {"lib_bot", "core.lua", "lib_l10n"};
local function whence()
	for level = 3, 16 do
		local info = debug.getinfo(level, "Sl");
		if (info == nil) then break; end
		local src = info.short_src or "?";
		local ours = (src == "[C]");
		for _, name in ipairs(PASS_ON) do
			ours = ours or src:find(name, 1, true) ~= nil;
		end
		if (not ours) then
			return string.format("%s:%d", src, info.currentline or 0);
		end
	end
	return "the core";
end

local function drop(name)
	drops[name] = (drops[name] or 0) + 1;
	drops_ever[name] = (drops_ever[name] or 0) + 1;
	drops_total = drops_total + 1;
	if (drops_from[name] == nil) then
		drops_from[name] = whence();
	end
end

-- bot_guard_drops() -> n, by_name, first_from_by_name: the sends a script
-- made at a bot since the load, and where the first of each came from
function bot_guard_drops()
	local by, n = {}, 0;
	for name, k in pairs(drops_ever) do
		by[name] = k;
		n = n + k;
	end
	local from = {};
	for name, at in pairs(drops_from) do from[name] = at; end
	return n, by, from;
end

report_drops = function(now)
	if (next_report == nil) then
		next_report = now + REPORT_EVERY;
		return;
	end
	if (now < next_report) then return; end
	next_report = now + REPORT_EVERY;
	if (drops_total == 0) then return; end
	local parts = {};
	for name, k in pairs(drops) do
		parts[#parts + 1] = string.format("%s %d (first from %s)", name, k, drops_from[name]);
	end
	table.sort(parts);
	log("lib_bot: %d packets addressed to bots were dropped in the last minute: %s"
		.. " -- a script sends one to each player; it should use broadcast() or people_in()",
		drops_total, table.concat(parts, ", "));
	drops, drops_total = {}, 0;
end

function broadcast(set, data, unreliable)
	if (set >= SET and people_in(set)() == nil) then
		return 0;
	elseif (set < MAX_PLAYERS and bots[set] ~= nil) then
		return 0;
	end
	if (unreliable) then
		return send_packet_unreliable(set, data);
	end
	return send_packet(set, data);
end

function broadcast_each(set, fn)
	for i in people_in(set) do
		fn(i);
	end
end

-- The typed sends, guarded at the top of the chain: one made at a bot
-- (a pid, not a group) is dropped here before any other script's hook
-- has had its turn, and before the core makes a packet.
local TYPED = {"server_msg", "send_chat", "send_state", "send_state_ctf",
	"send_state_tc", "send_connected_players", "send_quirks", "send_quirks_off",
	"send_block_action", "send_block_line", "send_set_block_color",
	"send_set_tool", "send_orientation", "send_position", "send_reload",
	"send_intel_capture", "send_intel_pickup", "send_intel_drop",
	"send_restock", "send_disconnect", "send_move_object", "send_map_start",
	"send_fog", "send_existing_player", "send_move_input", "send_mouse_input",
	"send_kill", "send_grenade", "send_spawn_player", "send_map"};
for _, name in ipairs(TYPED) do
	mod.xearly[name] = function(pid, ...)
		if (pid < MAX_PLAYERS and bots[pid] ~= nil) then
			drop(name);
			return;
		end
		return mod.xearly.next[name](pid, ...);
	end
end

-- AND NO WORLD UPDATE IS BUILT FOR A BOT. The core builds one per
-- recipient (funcs_send.c send_player_update: every live player's
-- position, 24 bytes each) and only then sends it -- to a bot, nowhere.
-- command_ups calls this once for each person of the broadcast (its rate
-- per client, catalog/overrides); a split that walked the bots too would
-- reach the core under any hook at the top, so this guard is `late`, next
-- to the core, where every caller's split ends.
function mod.late.send_player_update(pid)
	if (pid < MAX_PLAYERS and bots[pid] ~= nil) then
		drop("send_player_update");
		return;
	end
	return mod.late.next.send_player_update(pid);
end

-- A raw packet a script addresses to a bot: the same guard.
function mod.send_packet(pid, data)
	if (pid < MAX_PLAYERS and bots[pid] ~= nil) then
		drop("send_packet");
		return 0;
	end
	return mod.next.send_packet(pid, data);
end

function mod.send_packet_unreliable(pid, data)
	if (pid < MAX_PLAYERS and bots[pid] ~= nil) then
		drop("send_packet_unreliable");
		return 0;
	end
	return mod.next.send_packet_unreliable(pid, data);
end

function mod.after.prepare_map_load()
	ready = false;
	worn, nworn = {}, 0;
end

function mod.after.finish_map_load()
	ready = true;
end

-- loaded (or reloaded) with people connected: they are the people; a
-- bot of the last load was destroyed with it
function mod.on_load()
	for i in piditer(PID_BROADCAST) do
		person[i] = true;
	end
	people = nil;
end

function mod.on_unload()
	for pid in pairs(bots) do
		bot_destroy(pid);
	end
	worn, nworn = {}, 0;
end

return mod;
