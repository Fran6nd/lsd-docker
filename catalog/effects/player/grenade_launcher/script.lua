-- A burst of grenades, each lobbed to land on the point aimed at, and to go off there.
return PlayerEffect {
	title = "Grenade launcher",
	summary = "Fires a burst of six grenades, each landing and exploding on the point you aim at, or on whatever it hits first.",
	module = "grenade_launcher",
	-- blast_aim: the point under the crosshair
	requires = {"blast"},
	questions = {
		{key = "grenade_launcher_speed", type = "number", default = 2, min = 0.5, max = 5,
			ask = "Launch speed (a full-strength throw is about 1)"},
		{key = "grenade_launcher_rounds", type = "number", default = 6, min = 1, max = 30,
			ask = "Grenades in a burst"},
		{key = "grenade_launcher_gap", type = "number", default = 0.4, min = 0.05, max = 5,
			ask = "Seconds between two grenades of a burst (a rifle shoots every 0.5)"},
	},
}
