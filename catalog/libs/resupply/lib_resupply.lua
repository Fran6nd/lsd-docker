-- lib_resupply.lua -- A restock that leaves a player's health as it was
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- The server's restock is the only way there is to hand a client
-- ammunition or blocks: a client counts its own, and the Restock packet is
-- the one thing that sets them, to the full stock, all at once. It fills
-- the health too, so whoever means to give no health has to put it back --
-- and a health going down is what a hit looks like. Said once, here:
--
--   resupply(pid [, how])   restocks pid, his health unchanged. `how` is
--                           the restock to call, `restock` unless said: a
--                           hook on restock that wants its players' health
--                           kept gives its mod.next.restock
--   resupplying()           the pid whose health is being put back now, or
--                           nil: what a script that takes a set_hp going
--                           down for a hit asks first (lib_botlink)
local mod = init_mod();

local current = nil;

function mod.impl.resupplying()
	return current;
end

function mod.impl.resupply(pid, how)
	local hp = get_hp(pid);
	(how or restock)(pid);
	if (get_hp(pid) == hp) then
		return;
	end
	local outer = current;
	current = pid;
	-- `current` is undone whether set_hp's hooks return or raise
	local ok, err = pcall(set_hp, pid, hp);
	current = outer;
	if (not ok) then
		error(err, 0);
	end
end

return mod;
