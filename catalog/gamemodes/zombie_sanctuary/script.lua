-- One of lib_horde's games. Rides on ctf: its tents, an intel for the crate.
return Gamemode {
	title = "Zombie sanctuary",
	summary = "People against bots armed with spades only: each wave, a crate to fetch and bring back to the one sanctuary where nothing hurts them, in time and before they are all dead; the last one home wins, three waves lost lose.",
	base = "ctf",
	rider = "zombie_sanctuary",
	requires = {"horde", "sanctuary"},
	questions = {
		{key = "zombie_sanctuary_waves", type = "number", default = 10, min = 1, max = 100,
			ask = "Waves of zombies, each with a crate to bring back to the sanctuary"},
		{key = "zombie_sanctuary_wave_secs", type = "number", default = 240, min = 30, max = 3600,
			ask = "Seconds to bring each one's crate home"},
		{key = "zombie_sanctuary_lives", type = "number", default = 3, min = 1, max = 100,
			ask = "How many lost waves lose the game"},
		{key = "zombie_sanctuary_size", type = "number", default = 16, min = 6, max = 64,
			ask = "Blocks across of the sanctuary, the safe ground cleared round the survivors' tent"},
	},
}
