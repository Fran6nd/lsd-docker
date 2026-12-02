-- lib_team_lock.lua -- A team that is bots only
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- A gamemode whose one team is its bots' (the range's targets, the
-- zombies) says so once:
--
--   team_lock(team, msg)    nobody who is a person is ever on `team`;
--                           he is on the other one and told `msg`
--                           ("%(team)" is the locked team's name,
--                           "%(own)" the one he is put on)
--
-- Every way onto a team comes to the core through on_join or on_switch:
-- the client's join (Existing Player), its team change (Change Team,
-- Short Player Data), and every script that moves a player -- /switch,
-- team_balance, a team held and released by lib_ext_policy or
-- edit_mode. So the rule is these two hooks, in the LATE chain, the last
-- word before the core: whatever a script above made of the request, the
-- core is handed the other team, and the person is told why. A bot keeps
-- the team it was made on (lib_bot registers it before its join), a
-- spectator stays one.
--
-- Late, too, because a plain mod.on_join in a gamemode would not survive
-- the welcome's mod.after.on_join: core.lua's process_before_after puts
-- the after form in its place, and a person joining on the locked team
-- got there.
local mod = init_mod();

local locked = {};  -- team -> the message told to a person turned away

function team_lock(team, msg)
	locked[team] = msg;
end

local function team_for(pid, team)
	local msg = locked[team];
	if (msg == nil or (bot_is_bot ~= nil and bot_is_bot(pid))) then
		return team;
	end
	local own = 3 - team;
	l10n_send_chat(pid, msg, {team = get_team_name(team), own = get_team_name(own)});
	return own;
end

function mod.late.on_join(pid, team, gun, name)
	return mod.late.next.on_join(pid, team_for(pid, team), gun, name);
end

function mod.late.on_switch(pid, team, gun)
	local use = team_for(pid, team);
	-- already where the rule puts him, with the gun he has: nothing to do
	-- (chained, it would be a gun change's death for nothing)
	if (use ~= team and get_team(pid) == use and gun == get_gun(pid)) then
		return;
	end
	return mod.late.next.on_switch(pid, use, gun);
end

return mod;
