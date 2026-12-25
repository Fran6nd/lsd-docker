-- A grenade lobbed to land on the point aimed at, and to go off there.
return PlayerEffect {
	title = "Grenade launcher",
	summary = "Fires a grenade that lands and explodes on the point you aim at, or on whatever it hits first.",
	module = "grenade_launcher",
	-- blast_aim: the point under the crosshair
	requires = {"blast"},
	questions = {
		{key = "grenade_launcher_speed", type = "number", default = 2, min = 0.5, max = 5,
			ask = "Launch speed (a full-strength throw is about 1)"},
	},
}
