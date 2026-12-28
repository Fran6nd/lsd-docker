-- One of lib_horde's games. Rides on ctf: its tents, spawns and restock.
return Gamemode {
	title = "Zombie basic",
	summary = "People against bots armed with spades only, who come in waves, each bigger than the one before: kill them all, and never be all dead at once. Or, with no waves, a horde until the time is up and the best score wins.",
	base = "ctf",
	rider = "zombie_basic",
	requires = {"horde"},
	questions = {
		{key = "zombie_basic_waves", type = "number", default = 10, min = 0, max = 100,
			ask = "Waves of zombies to kill (0: no waves, a horde until the time is up)"},
		{key = "zombie_basic_wave_size", type = "number", default = 15, min = 1, max = 1000,
			ask = "With waves: zombies to kill in the first one"},
		{key = "zombie_basic_wave_growth", type = "number", default = 10, min = 0, max = 1000,
			ask = "With waves: how many more in each than in the one before"},
		{key = "zombie_basic_minutes", type = "number", default = 10, min = 1, max = 120,
			ask = "Without waves: minutes a round lasts"},
	},
}
