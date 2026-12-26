-- Rides on ctf: its tents (spawns, restock), the intel parked out of
-- play. The zombies are engine bots of their own tree (zombie.bt).
return Gamemode {
	title = "Zombie",
	summary = "People against a horde of bots on a team of their own, armed with spades only: the survivors shoot them down, the horde runs at them; the best score when the time is up wins.",
	base = "ctf",
	rider = "zombie",
	-- teams_and_scores: the scoreboard lists the survivors only, the horde
	-- is an unlisted team (zombie.lua)
	requires = {"bot", "botlink", "team_lock", "night", "teams_and_scores"},
	questions = {
		{key = "zombie_zombies", type = "number", default = 20, min = 1, max = 200,
			ask = "Zombies (bots, spade only)"},
		{key = "zombie_night", type = "boolean", default = false,
			ask = "At night: the people have their flashlights, the zombies need no light"},
		{key = "zombie_night_stealth", type = "boolean", default = true,
			ask = "By night, zombies know only the survivors who show themselves (a flashlight lit, a gun firing)"},
		{key = "zombie_survivor_bots", type = "number", default = 0, min = 0, max = 100,
			ask = "Bots on the survivors' side, beside the people"},
		{key = "zombie_minutes", type = "number", default = 10, min = 1, max = 120,
			ask = "Minutes a round lasts"},
		{key = "zombie_respawn", type = "number", default = 10, min = 0, max = 300,
			ask = "Seconds before a dead survivor respawns"},
		{key = "zombie_zombie_points", type = "number", default = 1, min = 0, max = 100,
			ask = "Points the survivors score for a zombie killed"},
		{key = "zombie_survivor_points", type = "number", default = 5, min = 0, max = 100,
			ask = "Points the zombies score for a survivor killed"},
		{key = "zombie_dig", type = "boolean", default = true,
			ask = "May the zombies break blocks, to get through and to bring you down (no: high up, you are safe)"},
		{key = "zombie_level", type = "number", default = 10, min = 1, max = 10,
			ask = "Bots' skill level (1 to 10)"},
		{key = "zombie_team_name", type = "string", default = "Zombie",
			ask = "Name of the zombie team (9 bytes at most)"},
		{key = "zombie_survivors_name", type = "string", default = "Survivors",
			ask = "Name of the people's team (9 bytes at most)"},
	},
}
