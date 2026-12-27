-- The Command Completion protocol extension (0x38): a client is told the
-- commands its player may run now, and what each one takes.
return Extension {
	title = "Command Completion",
	summary = "Tells clients the commands a player may run, their help and arguments, to complete them as they are typed.",
	module = "lib_command_completion",
	ext_id = 0x38,
	-- a client without it types commands as it always has
	policy = "applied",
}
