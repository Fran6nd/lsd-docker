-- lib_rewards.lua -- Rewards for kills and captures, in the inventory
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- Under any gamemode: every rewards_kills kills a player makes (counted
-- across lives, from the map's start), every intel capture
-- (rewards_capture) and every enemy carrier killed -- their intel freed,
-- on its way back (rewards_return) -- earns REWARDS (a capture is its
-- maker's unless the gamemode answers rewards_capture_for: see WHOSE A
-- CAPTURE IS): one of rewards_menu at random --
-- the costlier, the rarer -- put in the player's inventory (lib_inventory),
-- used from there like any item:
--
--   /inv                the inventory: "1) Rocket x2  2) Airstrike x1"
--   /inv <number|name>  use one -- or its wedge in the Inventory pie,
--                       labelled with how many
--   /reward rocket      the same, by the reward's name
--
-- A player holds as many as they earn. rewards_max, when not 0, is the
-- most they can hold: at that cap the kill count waits, so the next one
-- is a kill away once one is used.
--
-- Each reward is an inventory item whose command is /reward <name>: run
-- from the inventory it gives the effect; typed, it uses an item of the
-- player's, if they hold one -- never a free one. A reward that cannot
-- be used right now (a medkit at full health, night vision by day) is
-- not used up.
--
-- THE MENU is a setting, a list of
--
--   {effect = "railgun", cost = 1, label = {en = "Railgun"},
--    secs = 30, death = true}          -- given for 30 s, or until death
--   {effect = "medkit", cost = 1, trigger = true, opts = {free = true}}
--                                     -- set off at once, not kept
--   {effect = "airstrike", cost = 2, trigger = true, aim = true}
--                                     -- aim: takes the point aimed at
--   {effect = "nightvision", cost = 1, night = true, secs = 60}
--                                     -- night: usable only at night,
--                                     -- and given only then: never
--                                     -- drawn, nor held free, by day
--
-- A REWARD ABOUT ONE GUN (its effect's `gun`: the railgun is the rifle's)
-- is drawn only for a player who carries that gun, held free only by
-- him, and one earned before a change of weapon is kept, not used up,
-- until he carries that gun again.
--
-- BOTS earn and hold rewards like anybody. When one should USE what it
-- holds is the reward's own to say: `bot` is the conditions, then the
-- use, in the bot engine's words (bot/core/vocab.h) -- every `if` must
-- hold for the `do` to happen -- handed to the inventory with the item
-- (lib_inventory, BOTS); `guide` is the seconds a bot keeps aiming at its
-- target afterwards (the missile's flight):
--
--   {effect = "medkit", ..., bot = {"if health_below 50", "do use medkit self"}}
--
-- (A string is taken as a whole fragment of behaviour tree, for more
-- than a list of conditions: bot/core/bt.h.)
--
-- `cost` is how rare it is: a reward of cost 2 comes up half as often as
-- one of cost 1. An effect that is not loaded is not handed out: effects
-- stay separately installable, so this offers whatever is there.
--
-- THREE WAYS TO RUN IT, which the setup asks: on (earned, the default),
-- off (rewards_enabled = False: nothing is earned, no item exists, and
-- the effects of the menu stay nobody's), infinite (rewards_free: every
-- reward, unlimited -- x∞ in the inventory -- for everybody).
--
-- A GAMEMODE WITH NOTHING TO EARN says so, whatever the setting:
-- gamemode_rewards = false, set by the mode while it is loaded (the
-- range: what is shot there is not a kill). Rewards are then off, as
-- above; the setting is the operator's and is left as it is.
--
-- WHO ELSE HAS IT. A player effect is everybody's while its
-- <id>_everyone is true, which is its default: install the railgun and
-- every rifle is one. A reward the railgun is not worth that, so while
-- rewards_exclusive (the default) the effects of the menu are taken
-- away from everybody and are held only by those who earned them,
-- whatever <id>_everyone says. Put rewards_exclusive = false to leave
-- an effect that is on for everybody as it is (the rewards then add
-- nothing to it, but a trigger -- medkit, airstrike -- still works).
local mod = init_mod();

-- An entry's `bot` as the engine's tree text: a list of lines is a
-- sequence (all in order), a string is the text already.
local function bot_tree(b)
	if (type(b) == "table" and #b > 0) then
		return "seq\n\t" .. table.concat(b, "\n\t");
	end
	return type(b) == "string" and b or nil;
end

getcfg("rewards_kills", 5, "Kills (across lives, per map) for one reward.");
getcfg("rewards_capture", 3, "Rewards for an intel capture.");
getcfg("rewards_return", 2, "Rewards for killing the player who carries your team's intel.");
getcfg("rewards_max", 0, "Most rewards a player can hold; 0: no limit.");
getcfg("rewards_exclusive", true,
	"Effects offered as rewards are held only by those who earned them, "
	.. "even if their <id>_everyone setting is true.");
getcfg("rewards_menu", {
	{effect = "railgun", cost = 1, secs = 30, death = true,
		label = {en = "Railgun"},
		bot = {"if enemy_visible", "if enemy_beyond 20", "do use railgun self"}},
	-- fired at once, like the airstrike, at the point aimed at
	{effect = "rocket", cost = 1, trigger = true, aim = true,
		label = {en = "Rocket"},
		bot = {"if enemy_visible", "if enemy_beyond 8", "if enemy_within 60", "do use rocket enemy"}},
	-- steered by the buyer's aim for as long as it flies
	{effect = "missile", cost = 2, trigger = true, aim = true,
		label = {en = "Missile"}, guide = 6,
		bot = {"if enemy_visible", "if sky_clear", "if enemy_beyond 15", "do use missile enemy"}},
	{effect = "grenade_launcher", cost = 1, trigger = true, aim = true,
		label = {en = "Grenade launcher"}, guide = 2,
		bot = {"if enemy_visible", "if enemy_beyond 8", "if enemy_within 60", "do use grenade_launcher enemy"}},
	{effect = "airstrike", cost = 2, trigger = true, aim = true,
		label = {en = "Airstrike"},
		bot = {"if enemies_grouped 2 8", "if enemy_beyond 20", "do use airstrike group"}},
	{effect = "medkit", cost = 1, trigger = true, opts = {free = true},
		label = {en = "Medkit"},
		bot = {"if health_below 50", "do use medkit self"}},
	{effect = "ammo_box", cost = 1, trigger = true,
		label = {en = "Ammo box"},
		bot = {"if ammo_below 0.25", "do use ammo_box self"}},
	{effect = "area_heal", cost = 1, secs = 20,
		label = {en = "Area heal"},
		bot = {"if allies_hurt_near 8", "do use area_heal self"}},
	{effect = "area_supply", cost = 1, secs = 20,
		label = {en = "Area supply"},
		bot = {"if ammo_below 0.25", "do use area_supply self"}},
	{effect = "nightvision", cost = 1, secs = 60, night = true, death = true,
		label = {en = "Night vision"},
		bot = {"if is_night", "do use nightvision self"}},
}, "What a reward may be: a list of {effect, cost (how rare), label, secs | charges | trigger, death, night}.");

getcfg("rewards_enabled", true,
	"Rewards are earned and used. Off: none are, and the effects they "
	.. "would hand out stay nobody's.");
getcfg("rewards_free", false,
	"Every reward free and unlimited, for trying them out (demos).");

local INFINITE = math.huge;

-- on, by the setting and by the gamemode
local function enabled()
	return rewards_enabled ~= false and gamemode_rewards ~= false;
end
local kills = pid_connected_table(0);

local earned_you = {en = "You earned: %(what). Use it with /inv, or the pie menu."};
local earned_all = {en = "%(name) earned a reward"};
local dead_msg = {en = "Rewards are for the living."};
local night_msg = {en = "%(what) is only for the night."};
local gun_msg = {en = "%(what) does not work with the weapon you carry."};
local unknown_msg = {en = "No such reward. Your rewards are in your inventory: /inv."};
local failed_msg = {en = "%(what) could not be used right now; you keep it."};
local none_msg = {en = "You have no %(what): rewards come every %(kills) kills, and with every capture."};

--============================== THE MENU ============================--

-- the menu's entries that make sense, keyed by name
local function menu()
	local out = {};
	if (type(rewards_menu) ~= "table") then
		return out;
	end
	for _, e in ipairs(rewards_menu) do
		if (type(e) == "table" and type(e.effect) == "string"
		    and tonumber(e.cost) ~= nil and type(e.label) == "table") then
			e.key = string.lower(tostring(e.name or e.effect));
			out[#out+1] = e;
		end
	end
	return out;
end

local function by_key(key)
	key = string.lower(key);
	for _, e in ipairs(menu()) do
		if (e.key == key) then
			return e;
		end
	end
end

local function is_night()
	return daytime_is_night ~= nil and daytime_is_night() == true;
end

-- is the reward there to be had at all: its effect loaded
local function offered(e)
	return PlayerEffect.get(e.effect) ~= nil;
end

-- does the reward work with the weapon the player carries: an effect
-- that is about one gun (its PlayerEffect's `gun`: the railgun is the
-- rifle's) does nothing in another's hands (the owner: "a shotgun class
-- must not receive rifle reward like railgun and vice versa")
local function fits(pid, e)
	local fx = PlayerEffect.get(e.effect);
	return fx == nil or fx.gun == nil or get_gun(pid) == fx.gun;
end

-- is it to be given to this player now: offered, a night one only at
-- night (night vision earned by day was an item nobody could use until
-- dark), and one that is about a gun only to who carries that gun
local function given_now(e, pid)
	return offered(e) and not (e.night and not is_night()) and fits(pid, e);
end

local function say_what(pid, e)
	return l10n_str(pid, e.label);
end

-- how far from the point aimed at the effect takes blocks out (its
-- PlayerEffect's blast; 0: nothing, or not said) -- for a bot that uses
-- it on a structure, to keep its team-mates' floors whole
local function blast_of(name)
	local fx = PlayerEffect ~= nil and PlayerEffect.get(name) or nil;
	return fx ~= nil and fx.blast ~= nil and tonumber(fx.blast()) or 0;
end

-- each offered reward an inventory item, its command /reward <name>
local defined = {};
local function define_items()
	if (inventory_define == nil) then
		return;
	end
	for i, e in ipairs(menu()) do
		local on = enabled() and offered(e);
		if (on and not defined[e.key]) then
			defined[e.key] = true;
			inventory_define(e.key, {label = e.label, command = "reward " .. e.key,
				aim = e.aim == true, order = i,
				bot = bot_tree(e.bot) and {tree = bot_tree(e.bot), guide = tonumber(e.guide) or 0, blast = blast_of(e.effect)} or nil});
		elseif (not on and defined[e.key]) then
			defined[e.key] = nil;
			inventory_undefine(e.key);
		end
	end
end

--============================== EARNING =============================--

local function held(pid)
	local n = 0;
	for _, e in ipairs(menu()) do
		local c = inventory_count(pid, e.key);
		if (c ~= INFINITE) then n = n + c; end
	end
	return n;
end

-- one reward at random for this player, the costlier the rarer; nil
-- with none to give
local function draw(pid)
	local pool, total = {}, 0;
	for _, e in ipairs(menu()) do
		if (given_now(e, pid)) then
			local w = 1 / math.max(1, tonumber(e.cost));
			pool[#pool+1] = {e = e, w = w};
			total = total + w;
		end
	end
	local r = math.random() * total;
	for _, p in ipairs(pool) do
		r = r - p.w;
		if (r <= 0) then return p.e; end
	end
	return pool[#pool] and pool[#pool].e;
end

-- WHO MAY HOLD REWARDS: everybody, unless a mode says otherwise for a
-- player (lib_horde: the zombies). Asked before any is given, earned or free.
function mod.impl.rewards_for(pid)
	return true;
end

local function award(pid, n)
	if (not enabled() or rewards_free or not rewards_for(pid)) then
		return false; -- off, everybody holds everything already, or not his to hold
	end
	local given = 0;
	for _ = 1, n do
		if (rewards_max > 0 and held(pid) >= rewards_max) then
			break;
		end
		local e = draw(pid);
		if (e == nil) then
			break;
		end
		define_items();
		inventory_give(pid, e.key, 1);
		given = given + 1;
		-- told to a person; a bot earns too and reads nothing (lib_bot's people_in)
		for i in (people_in or piditer)(pid) do
			l10n_send_chat(i, earned_you, {what = e.label});
		end
	end
	if (given > 0) then
		l10n_send_chat(PID_BROADCAST, earned_all, {name = get_name(pid)});
	end
	return given > 0;
end

local function counts(pid, ktype, killer)
	if (killer == nil or killer == pid or not is_connected(killer)
	    or (ktype ~= nil and ktype >= 4)) then
		return false;
	end
	-- a free-for-all puts everybody on one team
	return get_team(killer) ~= get_team(pid) or tostring(gamemode) == "ffa";
end

-- who carried an intel when they died: asked before the kill, which drops it
local carrying = {};
function mod.before.kill(pid, ktype, killer)
	carrying[pid] = has_intel ~= nil and has_intel(pid) or nil;
end

function mod.after.kill(pid, ktype, killer)
	local carrier = carrying[pid];
	carrying[pid] = nil;
	if (not counts(pid, ktype, killer)) then
		return;
	end
	-- the man who carried our intel: it is free again
	if (carrier and rewards_return > 0) then
		award(killer, rewards_return);
	end
	kills[killer] = kills[killer] + 1;
	-- at the cap the count waits, so the next reward is one kill away
	-- once one is used, and not ten
	if (kills[killer] >= rewards_kills and award(killer, 1)) then
		kills[killer] = 0;
	end
end

-- WHOSE A CAPTURE IS: the player who made it, unless the gamemode says
-- otherwise by answering rewards_capture_for(pid) in front of this one
-- (hostage: its hostage scores a rescue for the man who walked it home,
-- and an execution for nobody). nil: the capture earns nobody anything.
function mod.impl.rewards_capture_for(pid)
	-- tdm ends its game with a capture that is not one
	if (tostring(gamemode) == "tdm") then
		return nil;
	end
	return pid;
end

-- asked before the capture: what the gamemode knows of it (a hostage's
-- hero) may be forgotten by the time the capture's after-hooks run
local credit = nil;
function mod.before.capture_intel(pid)
	credit = rewards_capture_for(pid);
end

function mod.after.capture_intel(pid)
	local who = credit;
	credit = nil;
	if (who ~= nil and rewards_capture > 0) then
		award(who, rewards_capture);
	end
end

function mod.after.load_map()
	for pid in pairs(kills) do
		if (type(pid) == "number") then kills[pid] = 0; end
	end
end

--============================== USING ===============================--

local function give(pid, e, fx, pos)
	if (e.trigger) then
		local opts = {};
		for k, v in pairs(e.opts or {}) do opts[k] = v; end
		if (e.aim and pos ~= nil) then
			opts.pos = pos;
		end
		return fx:trigger(pid, opts) ~= nil;
	end

	local base = {stack = true, death = e.death, secs = tonumber(e.secs),
		minutes = tonumber(e.minutes), map = e.map};
	for _ = 1, tonumber(e.charges) or 1 do
		fx:give(pid, base);
	end
	return true;
end

-- the reward's effect, run as an inventory item: anything that stops it
-- keeps the item
local function apply(pid, e, pos)
	local fx = PlayerEffect.get(e.effect);
	local what = say_what(pid, e);
	local why;
	if (fx == nil) then
		why = {unknown_msg};
	elseif (not is_alive(pid)) then
		why = {dead_msg};
	elseif (e.night and not is_night()) then
		why = {night_msg, {what = what}};
	elseif (not fits(pid, e)) then
		why = {gun_msg, {what = what}};        -- earned with another weapon: kept
	elseif (not give(pid, e, fx, pos)) then
		why = {failed_msg, {what = what}};
	end
	if (why ~= nil) then
		inventory_keep();
		l10n_send_chat(pid, why[1], why[2]);
	end
end

local cmd = {name = "reward", usage = "<reward> [x y z]",
	-- those the player holds; lib_inventory says when they change
	params = {{name = "reward", type = "choice", choices = function(pid) return inventory_held(pid, by_key); end},
		{name = "target", type = "point", optional = true}},
	desc = "Use one of your rewards (they are in your inventory: /inv)."};
function cmd.func(pid, argv)
	local e = argv[1] and by_key(argv[1]);
	if (e == nil) then
		l10n_send_chat(pid, unknown_msg);
		return;
	end
	local x, y, z = tonumber(argv[2]), tonumber(argv[3]), tonumber(argv[4]);
	local pos = x and y and z and {x = x, y = y, z = z} or nil;
	if (inventory_using(pid) == e.key) then
		apply(pid, e, pos);
	elseif (inventory_count(pid, e.key) > 0) then
		-- typed by hand: one of theirs, through the inventory
		inventory_use(pid, e.key, pos);
	else
		l10n_send_chat(pid, none_msg, {what = e.label, kills = rewards_kills});
	end
end
register_command(cmd, mod);

--============================== FREE ================================--

-- rewards_free: everybody holds every reward, unlimited -- whoever
-- joins too, within the second -- taken back when it is turned off; a
-- night one held from nightfall, taken back at daybreak; one that is
-- about a gun held while that gun is carried
local was_free = false;
local function free_for(pid)
	if (not rewards_for(pid)) then
		return;
	end
	for _, e in ipairs(menu()) do
		local held = inventory_count(pid, e.key);
		if (given_now(e, pid) and held ~= INFINITE) then
			inventory_give(pid, e.key, INFINITE);
		elseif (offered(e) and not given_now(e, pid) and held == INFINITE) then
			inventory_set(pid, e.key, 0);
		end
	end
end

local function sync_free()
	if (rewards_free and enabled()) then
		for pid in piditer(PID_BROADCAST) do free_for(pid); end
	elseif (was_free) then
		for pid in piditer(PID_BROADCAST) do
			for _, e in ipairs(menu()) do
				if (inventory_count(pid, e.key) == INFINITE) then
					inventory_set(pid, e.key, 0);
				end
			end
		end
	end
	was_free = rewards_free == true and enabled();
end

-- the effects offered are not everybody's: see WHO ELSE HAS IT
local taken = {};
local function claim()
	if (not rewards_exclusive) then
		return;
	end
	for _, e in ipairs(menu()) do
		local fx = PlayerEffect.get(e.effect);
		if (fx ~= nil and fx.everyone) then
			fx.everyone = false;
			taken[e.effect] = true;
		end
	end
end

local next_check = 0;

function mod.after.tick()
	local now = get_time();
	if (now >= next_check) then
		next_check = now + 1;
		claim();
		define_items();
		sync_free();
	end
end

function mod.on_load()
	claim();
	define_items();
end

function mod.on_unload()
	for key in pairs(defined) do
		if (inventory_undefine ~= nil) then inventory_undefine(key); end
	end
	defined = {};
	for name in pairs(taken) do
		local fx = PlayerEffect.get(name);
		if (fx ~= nil) then
			fx.everyone = _G[name .. "_everyone"] ~= false;
		end
	end
	taken = {};
end

return mod;
