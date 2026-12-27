-- Upstream's babel, protected towers, and our camping marks on top.
return Gamemode {
	title = "Babel",
	summary = "Both teams build one tower to the intel in the sky; the enemy's tower area is off limits.",
	base = "babel",
	rider = "babel_plus",
	-- infinite_blocks: a tower is built, not rationed
	-- stairs: the kinds of stair the bots are given to build (lib_stairs)
	requires = {"babel_protect", "teamplay", "infinite_blocks", "stairs"},
	questions = {
		{key = "babel_stairs", type = "string", default = "random",
			ask = "Kinds of stair the bots build up to the platform: random (each stair straight or corridor, drawn), or preferred first: straight, corridor (walled on both sides), spiral (round a pillar), or several (\"corridor straight\"); where none has room, a spiral"},
	},
}
