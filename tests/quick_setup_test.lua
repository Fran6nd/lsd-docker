-- quick_setup_test.lua -- lsdctl's quick setup, answered question by question
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
--   luajit tests/quick_setup_test.lua      (from the repository root)
--
-- The real lsdctl on a data directory of its own, its questions answered
-- on standard input (LSDCTL_ASK). The map asked for is of a source there
-- is none of, so nothing is fetched.

local failures, checks = 0, 0;
local function check(ok, what, detail)
	checks = checks + 1;
	if (ok) then print("  PASS " .. what) else
		failures = failures + 1;
		print("  FAIL " .. what .. (detail and ("  (" .. tostring(detail) .. ")") or ""));
	end
end

local function sh(cmd)
	local f = assert(io.popen(cmd .. " 2>&1"));
	local out = f:read("*a");
	f:close();
	return out;
end
local luajit = arg[-1] or "luajit";
local HOME = sh("pwd"):gsub("%s+$", "");
local DIR = sh("mktemp -d"):gsub("%s+$", "");
local CTL = string.format("LSD_HOME=%q LSD_DATA=%q ", HOME, DIR) .. luajit .. " image/ctl/lsdctl.lua ";
local function ctl(args) return (sh(CTL .. args):gsub("%s+$", "")); end
-- the answers, one a line; "" is Enter
local function quick(answers)
	return sh("printf '%s\\n' " .. "'quick' '" .. table.concat(answers, "' '") .. "' | LSDCTL_ASK=1 " .. CTL .. "setup");
end
local MAP = "nowhere:1";

print("\n1. a new server, for zombies");
local out = quick{"First", "n", "zombie_sanctuary", MAP, "33", "night", "n", "on"};
check(not out:find("Start over", 1, true), "nothing to start over from: not asked", out);
check(ctl("get gamemode") == "zombie_sanctuary" and ctl("get zombie_zombies") == "33", "the game, and how many zombies", out);
check(ctl("get zombie_night") == "true", "at night, as answered", ctl("get zombie_night"));
check(ctl("get zombie_dig") == "false", "the zombies break nothing, as answered", ctl("get zombie_dig"));
check(ctl("get engine_bots_count"):find("%d") == nil, "no engine bots beside them", ctl("get engine_bots_count"));
check(ctl("get masterlist_name") == "First" and ctl("get masterlist_enabled") == "false", "the name, unlisted");

check(ctl("get zombie_team_name") == "Zombie", "the horde's team is named Zombie", ctl("get zombie_team_name"));
ctl("set zombie_team_name Zoombie --no-restart");   -- as a release before wrote it
ctl("init");
check(ctl("get zombie_team_name") == "Zombie", "the name older setups wrote, Zoombie, is brought up to date", ctl("get zombie_team_name"));
ctl("set zombie_team_name Undead --no-restart");
ctl("init");
check(ctl("get zombie_team_name") == "Undead", "a name of one's own is kept");

print("\n2. again, keeping the rest");
ctl("set port 32899 --no-restart");
ctl("set auth_db \"'/shared/auth.db'\" --no-restart");
ctl("set zombie_sanctuary_minutes 3 --no-restart");
ctl("install infinite_blocks --yes --no-restart");
out = quick{"", "", "", "zombie_sanctuary", MAP, "40", "", "", "on"};
check(out:find("Start over", 1, true) ~= nil, "a server set up before is asked whether to start over", out);
check(ctl("get zombie_sanctuary_minutes") == "3" and ctl("get scripts"):find('"infinite_blocks"', 1, true) ~= nil,
	"Enter keeps what was set and installed", ctl("get scripts"));
check(ctl("get masterlist_name") == "First" and ctl("get zombie_zombies") == "40", "and the answers are the new ones");
local dug = ctl("get zombie_dig");
check(ctl("get zombie_night") == "true", "Enter at the sky keeps the night it had", ctl("get zombie_night"));
out = quick{"", "", "", "zombie_sanctuary", MAP, "40", "day", "y", "on"};
check(ctl("get zombie_night") == "false", "and day is day", ctl("get zombie_night"));
check(dug == "false" and ctl("get zombie_dig") == "true", "Enter keeps what they may break, y lets them", dug);

print("\n3. starting over");
out = quick{"y", "Second", "", "tdm", MAP, "5", "on"};
check(ctl("get scripts"):find('"infinite_blocks"', 1, true) == nil, "the scripts are a new server's", ctl("get scripts"));
check(ctl("get zombie_sanctuary_minutes"):find("^3$") == nil, "the settings too", ctl("get zombie_sanctuary_minutes"));
check(ctl("get gamemode") == "tdm" and ctl("get engine_bots_count") == "5" and ctl("get masterlist_name") == "Second",
	"with the answers given");
check(ctl("get port") == "32899" and ctl("get auth_db") == "/shared/auth.db",
	"but the port it is reached on and where its accounts are", ctl("get port") .. " " .. ctl("get auth_db"));
check(ctl("get masterlist_enabled") == "false", "and Enter does not list a server that was not listed");
local f = io.open(DIR .. "/settings.before");
local before = f and f:read("*a") or "";
if (f) then f:close(); end
check(before:find("zombie_sanctuary_minutes", 1, true) ~= nil, "the settings it had are in settings.before");

print("\n4. kraken: the maps it was made for");
-- No network here: a curl of the test's own stands first in PATH. It
-- writes a map-sized file for a .vxl of hosting.dgd.cx and notes the
-- address, fails for anything else (a .txt, a listing), and for
-- everything while the file `offline` is there.
local BIN = DIR .. "/bin";
sh("mkdir -p '" .. BIN .. "'");
local fc = assert(io.open(BIN .. "/curl", "w"));
fc:write([[#!/bin/sh
out=; hdr=; url=
while [ $# -gt 0 ]; do
	case "$1" in
		-o) out=$2; shift;;
		-D) hdr=$2; shift;;
		--proto|--max-time|-X|-H|--data) shift;;
		-*) ;;
		*) url=$1;;
	esac
	shift
done
[ -n "$hdr" ] && : > "$hdr"
[ -f "$FAKE_CURL_DIR/offline" ] && exit 6
case "$url" in
	https://hosting.dgd.cx/all_maps/allmaps/*.vxl)
		echo "$url" >> "$FAKE_CURL_DIR/log"
		head -c 2097152 /dev/zero > "$out";;
	*) exit 22;;
esac
]]);
fc:close();
sh("chmod +x '" .. BIN .. "/curl'");
local NET = string.format("FAKE_CURL_DIR=%q PATH=%q:\"$PATH\" ", DIR, BIN);
local function quick_net(answers)
	return sh("printf '%s\\n' " .. "'quick' '" .. table.concat(answers, "' '") .. "' | LSDCTL_ASK=1 " .. NET .. CTL .. "setup");
end
local function fetched()
	local f = io.open(DIR .. "/log");
	local text = f and f:read("*a") or "";
	if (f) then f:close(); end
	os.remove(DIR .. "/log");
	return text;
end
local function has_all(text, sep)
	for _, id in ipairs({"skullisland", "Abordage", "yarr", "heirkraken"}) do
		if (not text:find(sep .. id, 1, true)) then return false; end
	end
	return true;
end
local own = dofile("catalog/gamemodes/kraken/kraken_maps.lua");
local links = {};
for _, m in ipairs(own) do links[#links + 1] = m.name .. "=" .. m.source; end
check(table.concat(links, " ") == "skullisland=hosting.dgd.cx:skullisland Abordage=hosting.dgd.cx:Abordage "
	.. "yarr=hosting.dgd.cx:yarr heirkraken=hosting.dgd.cx:heirkraken",
	"the mode lists its four maps, each a link to a map source", table.concat(links, " "));
-- start over, name, listed, the game, the map (Enter: its own), rewards
out = quick_net{"y", "Third", "", "kraken", "", "on"};
check(out:find("own (the maps it was made for: skullisland, Abordage, yarr, heirkraken)", 1, true) ~= nil,
	"the map question offers the game's own maps, by name", out);
check(out:find("Bots", 1, true) == nil and out:find("Day or night", 1, true) == nil,
	"no bots and no sky are asked for it", out);
check(ctl("get gamemode") == "kraken", "the game is kraken", ctl("get gamemode"));
local got = fetched();
check(has_all(got, "https://hosting.dgd.cx/all_maps/allmaps/"), "Enter fetches the four, from hosting.dgd.cx", got);
local rot = " " .. ctl("get map_rotation") .. " ";
check(has_all(rot:gsub(" ", "  "), " ") and ctl("get map_web_random") == "false",
	"and they are the rotation, with no random map from the web after them", rot);
check(ctl("get scripts"):find('"teams_and_scores"', 1, true) ~= nil and ctl("get scripts"):find('"team_lock"', 1, true) ~= nil,
	"what the mode needs is installed with it", ctl("get scripts"));
check(ctl("get engine_bots_count"):find("%d") == nil, "and no engine bots", ctl("get engine_bots_count"));
out = quick_net{"", "", "", "kraken", "", "on"};
check(fetched() == "" and out:find("is here already", 1, true) ~= nil, "again: what is here already is not fetched again", out);
-- any other map is taken as for the other games (and the kraken finds its own place on it)
out = quick_net{"", "", "", "kraken", MAP, "on"};
check(fetched() == "" and out:find("no map source called nowhere", 1, true) ~= nil and ctl("get gamemode") == "kraken",
	"a link or source:id instead is taken as for any game", out);
out = quick_net{"", "", "", "kraken", "random", "on"};
check(fetched() == "" and ctl("get map_web_random") == "true", "and so is random", out);
-- offline: said, a random map tried instead, and a server that starts
sh("rm -f '" .. DIR .. "'/maps/*.vxl; touch '" .. DIR .. "/offline'");
out = quick_net{"", "", "", "kraken", "own", "on"};
check(out:find("could not get hosting.dgd.cx:yarr", 1, true) ~= nil
	and out:find("none of kraken's own maps could be had: a random map instead", 1, true) ~= nil,
	"offline: each map that cannot be had is said, and a random one is tried instead", out);
check(ctl("get gamemode") == "kraken" and sh("ls '" .. DIR .. "/maps'"):find("flat.vxl", 1, true) ~= nil,
	"with none to be had either, the generated map plays: never a server without a map", sh("ls '" .. DIR .. "/maps'"));
os.remove(DIR .. "/offline");
-- lsdctl gamemode says where the maps are; lsdctl map own fetches them
out = sh(NET .. CTL .. "gamemode tdm --yes --no-restart; " .. NET .. CTL .. "gamemode kraken --yes --no-restart");
check(out:find("hosting.dgd.cx:skullisland", 1, true) ~= nil and out:find("lsdctl map own", 1, true) ~= nil and fetched() == "",
	"lsdctl gamemode kraken fetches nothing, and says where its maps are", out);
out = sh(NET .. CTL .. "map own");
rot = " " .. ctl("get map_rotation") .. " ";
check(has_all(fetched(), "allmaps/") and has_all(rot:gsub(" ", "  "), " "), "lsdctl map own fetches them and makes them the rotation", out);
out = sh(NET .. CTL .. "play kraken own");
check(#fetched() == 0 and select(2, ctl("get map_rotation"):gsub("%S+", "")) == 1 and ctl("get play_mode") == "true",
	"lsdctl play kraken own: one of them, for one game", ctl("get map_rotation"));
out = sh(NET .. CTL .. "play tdm own");
check(out:find("tdm has no maps of its own", 1, true) ~= nil, "own is refused for a game that has none", out);

print("\n5. the range gives no rewards: its setup asks none");
ctl("set rewards_free false --no-restart"); ctl("set rewards_enabled true --no-restart");
out = sh("printf '%s\\n' '' '' '' '' | LSDCTL_ASK=1 " .. CTL .. "play range");
check(ctl("get gamemode") == "range" and out:find("Rewards", 1, true) == nil, "play range: no Rewards question", out);
out = sh(CTL .. "play range random infinite");
check(ctl("get rewards_free") == "false" and out:find("rewards: infinite", 1, true) == nil,
	"a word of rewards given for it is ignored: the settings as they were", ctl("get rewards_free"));
out = sh("printf '%s\\n' '' | LSDCTL_ASK=1 " .. CTL .. "play tdm " .. MAP .. " 0 infinite");
check(ctl("get rewards_free") == "true" and out:find("rewards: infinite", 1, true) ~= nil,
	"another game still takes it", out);

sh("rm -rf '" .. DIR .. "'");
print(string.format("\n%d checks, %d failed", checks, failures));
os.exit(failures == 0 and 0 or 1);
