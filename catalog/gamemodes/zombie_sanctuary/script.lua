-- One of lib_horde's games. Rides on ctf: its tents, an intel for the crate.
return Gamemode {
	title = "Zombie sanctuary",
	summary = "People against bots armed with spades only: each wave, a crate to fetch and bring back to the one sanctuary where nothing hurts them, in time and before they are all dead; the last one home wins, three waves lost lose.",
	base = "ctf",
	rider = "zombie_sanctuary",
	requires = {"horde", "walk"},
	questions = {
		{key = "zombie_sanctuary_waves", type = "number", default = 10, min = 0, max = 100,
			ask = "Waves of zombies, each with a crate to bring back to the sanctuary (0: no waves, a horde until the time is up)"},
		{key = "zombie_sanctuary_wave_secs", type = "number", default = 240, min = 30, max = 3600,
			ask = "With waves: seconds to bring each one's crate home"},
		{key = "zombie_sanctuary_lives", type = "number", default = 3, min = 1, max = 100,
			ask = "With waves: how many lost waves lose the game"},
		{key = "zombie_sanctuary_size", type = "number", default = 16, min = 6, max = 64,
			ask = "With waves: blocks across of the sanctuary, the safe ground cleared round the survivors' tent"},
		{key = "zombie_sanctuary_minutes", type = "number", default = 10, min = 1, max = 120,
			ask = "Without waves: minutes a round lasts"},
	},
}
