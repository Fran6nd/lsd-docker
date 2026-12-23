-- ctf: take their intel home, keep ours
return {
	theme = {en = "Orders"},
	callouts = {
		{key = "enemy", label = {en = "Enemy here"},
			say = {en = "Enemy here!"}},
		{key = "cover", label = {en = "I have intel"}, here = true,
			say = {en = "I have their intel -- cover me!"}},
		{key = "stolen", label = {en = "Intel stolen"},
			say = {en = "They took our intel -- get it back!"}},
		{key = "defend", label = {en = "Defend base"},
			say = {en = "Defend our base!"}},
		{key = "sniper", label = {en = "Sniper"},
			say = {en = "Sniper there!"}},
		{key = "push", label = {en = "Push"},
			say = {en = "Push forward, go for their intel!"}},
	},
	-- the Mark pie, for players whose client shows Teamplay pings
	pings = {
		{key = "enemy", label = {en = "Enemy"}},
		{key = "intel", label = {en = "Intel here"}},
		{key = "attack", label = {en = "Attack"}},
		{key = "defend", label = {en = "Defend"}},
		{key = "suppress", label = {en = "Suppress"}},
		{key = "sniper", label = {en = "Sniper"}},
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
