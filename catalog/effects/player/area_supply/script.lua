-- Restocks a player and the teammates near them: on its own every few
-- seconds, or when a gamemode sets it off.
return PlayerEffect {
	title = "Area supply",
	summary = "A player and the teammates near them get ammunition, blocks and grenades back.",
	module = "area_supply",
	requires = {"resupply"},
	questions = {
		{key = "area_supply_radius", type = "number", default = 8, min = 1, max = 64,
			ask = "Radius, in blocks"},
		{key = "area_supply_every", type = "number", default = 5, min = 0, max = 600,
			ask = "Seconds between resupplies on its own (0: only when a gamemode sets it off)"},
	},
}
