-- zombie_sanctuary: the people against the horde
return {
	theme = {en = "Orders"},
	callouts = {
		{key = "horde", label = {en = "Horde here"},
			say = {en = "The horde is coming this way!"}},
		{key = "cover", label = {en = "Cover me"}, here = true,
			say = {en = "Cover me!"}},
		{key = "hold", label = {en = "Hold here"},
			say = {en = "Hold this spot!"}},
		{key = "back", label = {en = "Fall back"},
			say = {en = "Fall back!"}},
		{key = "reload", label = {en = "Reloading"},
			say = {en = "Reloading, cover me!"}},
		{key = "clear", label = {en = "Clear"},
			say = {en = "All clear!"}},
	},
	-- the Mark pie, for players whose client shows Teamplay pings
	pings = {
		{key = "enemy", label = {en = "Zombies"}},
		{key = "defend", label = {en = "Defend"}},
		{key = "go", label = {en = "Go here"}},
		{key = "sniper", label = {en = "High ground"}},
	},
};
