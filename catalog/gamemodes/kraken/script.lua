-- Rides on ctf for the one team the protocol can show and a tent to
-- restock at; the intels are parked out of play. The kraken is no
-- player and no bot: it is blocks the server builds (kraken.lua).
-- A port of kraken_v2 (hompy; thepolm3, lecom, JohnRambozo, Monstarules; Night-Stalkers 2020, GPLv3)
return Gamemode {
	title = "Kraken",
	summary = "One crew of pirates against a kraken the server builds out of blocks: tentacles that rise from the water, grab and drown, then a head whose eyes must be shot out; break its blocks to hurt it.",
	base = "ctf",
	rider = "kraken",
	-- teams_and_scores: the scoreboard lists the pirates only and shows
	-- the fight, the kraken's health as the score to reach (not required
	-- of a client: one without it plays as before)
	requires = {"team_lock", "teams_and_scores"},
	questions = {
		{key = "kraken_hardcore", type = "boolean", default = false,
			ask = "The harder kraken: tougher and faster tentacles, eyes that take more hits"},
		{key = "kraken_start_delay", type = "number", default = 20, min = 0, max = 600,
			ask = "Seconds from the first pirate's arrival on a map to the kraken's"},
		{key = "kraken_trapped_secs", type = "number", default = 40, min = 1, max = 600,
			ask = "Seconds a pirate the kraken ate is out before it spits him out"},
		{key = "kraken_respawn", type = "number", default = 15, min = 1, max = 300,
			ask = "Seconds before a pirate who is down stands up by himself (a matey walking onto him does it at once)"},
		{key = "kraken_water_damage", type = "number", default = 25, min = 0, max = 100,
			ask = "Damage a second in the water while the kraken's head is up"},
		{key = "kraken_regen", type = "boolean", default = true,
			ask = "Pirates slowly get health and rounds back"},
		{key = "kraken_team_name", type = "string", default = "Kraken",
			ask = "Name of the kraken's team (9 bytes at most)"},
		{key = "kraken_pirates_name", type = "string", default = "Pirates",
			ask = "Name of the people's team (9 bytes at most)"},
	},
}
