-- area_supply.lua -- Restock a player and the teammates near them
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- area_heal's twin, for what a man carries: when triggered for a
-- player, they and every living teammate within the radius get their
-- ammunition, blocks and grenades back -- and not their health, which is
-- area_heal's to give.
--
-- IT IS THE SERVER'S RESTOCK, the only way there is to hand a client
-- ammunition or blocks: a client counts its own, and the Restock packet
-- is the one thing that sets them, to the full stock, all at once. So
-- there is no "a few rounds each time": each time is a full stock. The
-- restock fills health too, which is put back to what it was straight
-- after.
--
-- A gamemode sets it off when it decides:
--
--   PlayerEffect.get("area_supply"):trigger(pid, {radius = 10})
--        -> how many were restocked, the player counted
--
-- On its own it fires every area_supply_every seconds for each live
-- player who has it -- everybody, unless area_supply_everyone = False.

local supply; -- below, once fx is there to ask who is hostile

local fx = PlayerEffect {
	name = "area_supply",
	warning = {en = "warning: here teammates near each other resupply one another."},
	tip = {en = "Stick together: teammates near you keep your ammunition and blocks full."},
	every = 5,
	trigger = function(pid, opts)
		return supply(pid, opts);
	end,
};
local mod = fx.mod;

getcfg("area_supply_radius", 8);   -- blocks around the supplier

local FULL = 100;

function supply(pid, opts)
	local radius = tonumber(opts.radius) or area_supply_radius;
	local n = 0;

	for i in piditer(PID_BROADCAST) do
		if (is_alive(i) and (i == pid or (not fx:hostile(pid, i)
		    and PlayerEffect.distance(pid, i) <= radius))) then
			local hp = get_hp(i);
			restock(i);
			if (hp < FULL) then
				set_hp(i, hp);
			end
			n = n + 1;
		end
	end

	return n;
end

return mod;
