-- What a player holds, used by command or from the pie menu.
return Tool {
	title = "Inventory",
	summary = "Items a player holds, each a command: /inv, or the Inventory pie, its wedges counted (Rocket x3).",
	module = "lib_inventory",
	-- the pie it is used from, installed with it: a server that left the
	-- Pie Menu out (a mode's setup, an unticked extension) had items only
	-- /inv could use, and a ring nobody's client ever got
	with = {"pie_menu"},
}
