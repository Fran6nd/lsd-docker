-- tips.lua -- a tip to the players now and then
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- Every tips_every seconds, give or take a quarter, one of `tips` drawn at
-- random is told to the people on the server, each in their language, as a
-- line from the server. Not to bots, and the clock does not run while
-- nobody is there: the first tip comes that long after somebody is.
--
-- `tips` is a list whose lines are each a string or a language map,
-- {en: "...", fr: "..."} (see lib_l10n), as motd's are; the ones it comes
-- with are translated in locales/. An owner's list replaces them; an empty
-- one, or tips_every 0, says nothing.
local mod = init_mod();

getcfg("tips", {
	{en = "Want to host a server like this one? See https://github.com/Fran6nd/lsd-docker"},
	{en = "/help lists the commands you can use here."},
	{en = "/lang changes the language this server speaks to you."},
}, "The tips: a list of lines, each a text or a language map {en: ..., fr: ...}. "
	.. "One is drawn at random each time.");
getcfg("tips_every", 600,
	"Seconds between two tips, give or take a quarter (0: none).");

local next_at = nil;      -- when the next tip is due; nil with nobody to read it

local function people()
	return (people_in or piditer)(PID_BROADCAST);
end

local function tell()
	if (type(tips) ~= "table" or #tips == 0) then return; end
	-- once, to everybody: the core gives it to each person in his language
	-- (lib_bot's broadcaster: nothing is made for a bot)
	server_msg(PID_BROADCAST, l10n_text(tips[math.random(#tips)]));
end

function mod.after.tick()
	if (not (tonumber(tips_every) and tips_every > 0) or people()() == nil) then
		next_at = nil;
		return;
	end
	local now = get_time();
	if (next_at == nil) then
		next_at = now + tips_every * (0.75 + math.random() * 0.5);
	elseif (now >= next_at) then
		next_at = now + tips_every * (0.75 + math.random() * 0.5);
		tell();
	end
end

return mod;
