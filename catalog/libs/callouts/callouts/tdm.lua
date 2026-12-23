-- tdm: every kill counts
return {
	theme = {en = "Orders"},
	callouts = {
		{key = "enemy", label = {en = "Enemy here"},
			say = {en = "Enemy here!"}},
		{key = "push", label = {en = "Push"},
			say = {en = "Push, all together!"}},
		{key = "hold", label = {en = "Hold here"},
			say = {en = "Hold this spot!"}},
		{key = "flank", label = {en = "Flank"},
			say = {en = "Flank them this way!"}},
		{key = "backup", label = {en = "Need backup"}, here = true,
			say = {en = "I need backup!"}},
		{key = "back", label = {en = "Fall back"},
			say = {en = "Fall back!"}},
	},
	-- the Mark pie, for players whose client shows Teamplay pings
	pings = {
		{key = "enemy", label = {en = "Enemy"}},
		{key = "attack", label = {en = "Attack"}},
		{key = "defend", label = {en = "Defend"}},
		{key = "sniper", label = {en = "Sniper"}},
		{key = "go", label = {en = "Go here"}},
		{key = "suppress", label = {en = "Suppress"}},
	},
	-- the Build pie: default.lua's structures, and a structure of theirs
	-- for the team to take down
	builds = {
		{key = "mirador", label = {en = "Build mirador here"},
			tooltip = {en = "Your squad of bots builds a watchtower here"}},
		{key = "bunker", label = {en = "Build bunker here"},
			tooltip = {en = "Your squad of bots builds a bunker here"}},
		{key = "stairs", label = {en = "Build stairs here"},
			tooltip = {en = "Your squad of bots builds a stair up to here"}},
		{key = "destroy", label = {en = "Destroy this"},
			tooltip = {en = "Your team's bots take down the enemy's structure here"}},
	},
};
