-- A safe place for one team, kept from another: for gamemodes.
return Library {
	title = "Sanctuary",
	summary = "A safe place for one team, cleared round its tent, that another team is kept out of (lib_sanctuary).",
	module = "lib_sanctuary",
	-- over a gamemode's spawns, as what it tells the bots (botlink)
	phase = "bots",
	requires = {"botlink", "block_filter", "walk"},
}
