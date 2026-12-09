-- kraken: one crew against the beast
return {
	theme = {en = "Orders"},
	callouts = {
		{key = "tentacle", label = {en = "Tentacle here"},
			say = {en = "A tentacle is coming this way!"}},
		{key = "down", label = {en = "I'm down"},
			say = {en = "I'm down, come and get me up!"}},
		{key = "eyes", label = {en = "Shoot the eye"},
			say = {en = "Shoot the eye while it is open!"}},
		{key = "heads", label = {en = "Watch yer heads"},
			say = {en = "Watch yer heads!"}},
		{key = "water", label = {en = "Out of the water"},
			say = {en = "Get out of the water!"}},
		{key = "reload", label = {en = "Reloading"},
			say = {en = "Reloading, cover me!"}},
	},
	-- the Mark pie, for players whose client shows Teamplay pings
	pings = {
		{key = "enemy", label = {en = "Tentacle"}},
		{key = "attack", label = {en = "Shoot here"}},
		{key = "help", label = {en = "Matey down"}},
		{key = "go", label = {en = "Go here"}},
	},
};
