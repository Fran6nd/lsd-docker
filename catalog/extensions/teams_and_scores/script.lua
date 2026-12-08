-- The Teams and Scores protocol extension (id 0x37). Applied: on a map
-- of one or two teams a client without it plays on the base
-- protocol's own scoreboard. On a map with more than two teams, or with
-- none (SOLO), it is outdated whatever this says (lib_teams_and_scores;
-- required there), and what an outdated client is sent is
-- lib_player_limit's to cut.
return Extension {
	title = "Teams and Scores",
	summary = "How many teams the scoreboard lists, their colours and names, and every score as the server holds it.",
	module = "lib_teams_and_scores",
	ext_id = 0x37,
	policy = "applied",
	requires = {"player_limit"},
}
