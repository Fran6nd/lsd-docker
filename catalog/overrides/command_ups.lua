-- command_ups.lua -- Configure your WorldUpdate receive rate
-- upstream: lsd/scripts/command_ups.lua fnv1a32 e6bd7c20 (tests/overrides_test.lua)
-- TODO: autoconfigure based on RTT?

-- Must be 60, 30, 20, 15, 12 or 10
-- (lsd-docker, PATCHED) 30 by default, not 60: half the bytes, and with
-- many players a World Update is several KB -- at 60 a second a link
-- with any jitter falls behind. A player still changes theirs with /ups.
getcfg("ups_default_rate", 30);

local mod = init_mod();
local rate = pid_connected_table(60 / ups_default_rate);
local ctr = 0;

local freq_msg = {
	en="%(arg) should be one of {%(freqs)} (Hz)"
};

local current_freq_msg = {
	en="Current update rate: %(freq) Hz"
};

local valid_freqs = {[60]=true, [30]=true, [20]=true, [15]=true, [12]=true, [10]=true};
-- TODO: how to l10n format a list of ints?
-- (lsd-docker, PATCHED) params: the rates it takes, for Command Completion
local cmd = {name="ups", usage="[freq]",
             params={{name="updates per second", type="choice", choices={"60", "30", "20", "15", "12", "10"}, optional=true}},
             desc="Get/set the rate your client receives player position/orientation."};
function cmd.func(pid, argv)
	-- The _opt arg-get function is used to allow for a more useful usage message
	cmd_assert(pid, cmd, #argv <= 1);
	local freq = get_arg_num_finite_opt("freq", pid, cmd, argv[1]);

	if (freq == nil) then
		l10n_send_chat(pid, current_freq_msg, {freq=60/rate[pid]});
		return;
	end

	if (not valid_freqs[freq]) then
		send_usage(pid, cmd);
		l10n_send_chat(pid, freq_msg, {arg="freq", freqs="60, 30, 20, 15, 12, 10"});
		return;
	end

	rate[pid] = 60 / freq;
end
register_command(cmd, mod);

-- TODO: this assumes the server ticks at 60 Hz and that nobody else calls send_player_update. . .
function mod.send_player_update(pid)
	-- (lsd-docker, PATCHED) the people of the group only: upstream walked
	-- every id, a bot's too, 60 times a second (lib_bot's people_in)
	for i in (people_in or piditer)(pid) do
		if (ctr % rate[i] == 0) then
			mod.next.send_player_update(i);
		end
	end

	-- Modulo prevents double precision from doing its thing.
	-- (Though realistically get_time() would fail far before that)
	-- 2*2*3*5 works out with all the rates I bothered
	-- supporting.
	ctr = (ctr + 1) % 60;
end

return mod;
