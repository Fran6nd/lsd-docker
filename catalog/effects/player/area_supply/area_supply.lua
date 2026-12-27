-- area_supply.lua -- Restock a player and the teammates near them
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- area_heal's twin, for what a man carries: when triggered for a
-- player, they and every living teammate within the radius get their
-- ammunition, blocks and grenades back -- and not their health, which is
-- area_heal's to give.
--
-- IT IS THE SERVER'S RESTOCK, health left as it was (lib_resupply, which
-- says why there is no other way): so there is no "a few rounds each
-- time", each time is a full stock.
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

function supply(pid, opts)
	local radius = tonumber(opts.radius) or area_supply_radius;
	local n = 0;

	for i in piditer(PID_BROADCAST) do
		if (is_alive(i) and (i == pid or (not fx:hostile(pid, i)
		    and PlayerEffect.distance(pid, i) <= radius))) then
			resupply(i);
			n = n + 1;
		end
	end

	return n;
end

return mod;
