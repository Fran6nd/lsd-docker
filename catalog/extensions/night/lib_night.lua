-- lib_night.lua -- Night: the Daytime and Weather and Flashlight protocol
-- extensions, and how the bot engine behaves in the dark
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- THREE PARTS IN ONE FILE, because they are one subject: by night the
-- only light is a flashlight, and a bot has to know that as well.
--
--   DAYTIME     the sky packet: day or night (ext 0x33, packet 0x73)
--   FLASHLIGHT  the lights players carry     (ext 0x32, packet 0x72)
--   BOTS        what the bot engine is told about night and lamps
--
-- It used to be two modules, lib_daytime and lib_flashlight, and each
-- keeps its own reasoning below. Their globals, settings and packets are
-- unchanged. What they used to share by being separate files -- the hooks
-- (tick, finish_map_load, on_any_packet, on_load, on_unload) -- is merged
-- at the end of the file, where each hook does each half's job in turn.
--
-- Names that would have clashed carry the half's prefix: DAY_ and day_
-- for the first, FL_ and fl_ for the second.


--============================ DAYTIME ===============================--
-- (the sky packet; the code is below)
--
-- Speaks aosprotocol's Daytime and Weather extension (id 0x33, version
-- 1): the server says whether it is day or night, and the client draws
-- the dark.
--
-- ONE SUB-PACKET, Sky, Server to Client:
--   [0x73][0][Time u16][Reserved u16][Weather u8[2]]   -- eight bytes
--
--   Time      0 is night, anything else is day
--   Reserved  must be 0
--   Weather   two bytes, unimplemented in version 1, must be 0
--
-- IT IS A SWITCH, NOT A CLOCK. Version 1 has no time of day that
-- passes: Time is day or night and nothing in between. The Reserved
-- field is where a later version puts the speed, with Time becoming
-- minutes since midnight -- the spec leaves that out of v1 because
-- moving the sun, and the shadows with it, is still too costly for
-- clients to draw. So there is no hour here, no sun to place and no
-- curve to evaluate, and this module is smaller than it looks like it
-- ought to be.
--
-- WHAT NIGHT IS, which is the client's half: full darkness. The sun
-- casts no light and no shadow, nothing else lights the world, and the
-- fog and sky are black. Not dimmed -- black. By day the client draws
-- the world exactly as it does without this extension.
--
-- SO A FLASHLIGHT IS THE ONLY LIGHT THERE IS, and it burns as brightly
-- as by day. That is the whole reason these two extensions (both in this file) are worth
-- having together: at night the flashlight is not decoration, it is the
-- only way anybody sees anything at all.
--
-- Which also means the server has nothing to say about the night sky.
-- The client blacks it out on its own and never consults the Fog
-- Colour, so the global fog stays the map's own daylight colour -- the
-- correct thing by day, and ignored by night. The fallback below is for
-- the clients that cannot do any of this, and it paints them one at a
-- time rather than touching that global.
--
-- THE FIRST SKY IS NOT OPTIONAL. "A client that negotiated this
-- extension waits for the first Sky before drawing the world" -- so a
-- client we agree with and then never send to is a client staring at
-- nothing. It goes out from the ready callback, which is the earliest
-- moment there is, and that is the one packet this module must never
-- fail to send.
--
-- Nothing in LSd's core knows about any of this. PacketTypeExtensionInfo
-- is declared in protocol.h:804 and the ExtensionID enum lives at :916,
-- which names nothing near 0x33, while nothing in funcs_packetrecv.c,
-- funcs_send.c, main.c or lua.c ever touches packet 0x73. So the
-- negotiation is unclaimed, and lib_ext claims it for every extension
-- at once. This half owns packet 0x73 and nothing else; load lib_ext
-- before it.
--
-- API (globals):
--   daytime_supported(pid)  -> true once ext 0x33 is agreed
--   daytime_is_night()      -> is it night
--   daytime_daylight()      -> 1 by day, 0 by night. How much of the
--                              world's own lighting there is, for
--                              anything that wants to match the client
--   daytime_set_night(on)   switch it and tell everybody
--   daytime_announce()      re-send the Sky to everybody who has
--                              negotiated, after setting daytime_night
--                              directly


--============================ FLASHLIGHT ============================--
-- (the lights players carry; the code is below)
--
--
-- Speaks aosprotocol's Flashlight extension (id 0x32, version 1): a
-- light a player carries, switched by the server and drawn by every
-- client that can see them. The vanilla client has no flashlight at
-- all, and OpenSpades' is private to whoever switched it on -- this is
-- the same light made everybody's.
--
-- THREE SUB-PACKETS AND NOTHING ELSE: Light, Light State, Light Config,
-- all three inside packet 0x72. Light is the only one a client may
-- send, and it may only ask about itself.
--
-- Nothing in LSd's core knows about any of this. PacketTypeExtensionInfo
-- is declared in protocol.h:804 and the ExtensionID enum lives at :916 --
-- which names 0, 1 and the packetless ones, and nothing near 0x32 --
-- while nothing in funcs_packetrecv.c, funcs_send.c, main.c or lua.c
-- ever touches packet 0x72. So the negotiation is unclaimed, and lib_ext
-- claims it for every extension at once. This half owns packet 0x72
-- and nothing else; load lib_ext before it.
--
-- API (globals):
--   flashlight_supported(pid)      -> true once ext 0x32 is agreed
--   flashlight_get(pid)            -> is their light on
--   flashlight_set(pid, on)        switch it, and tell everyone
--   flashlight_get_config(pid)     -> the beam we hold for them, or nil
--   flashlight_config(pid, opts)   set their beam and tell everyone
--        opts.reach    blocks at which the light reaches zero (0-255)
--        opts.cone     full angle of the cone in degrees (0 to ~179.3)
--        opts.color    LSd's {b=,g=,r=}, linear, 255 being full
--        opts.flicker  0 steady; dark about flicker/512 of the time
--        any of them left out comes from the flashlight_* defaults
--   flashlight_get_default()       -> the default beam, or nil when off
--   flashlight_announce_default()  re-announce it after changing the
--        flashlight_reach/cone/red/green/blue/flicker globals
--   flashlight_private(pid, opts)  give them a beam only they see, opts
--        as flashlight_config's; every other client is told it is
--        dark, whatever flashlight_visibility says. nil ends it and
--        they are back to their own beam. Lasts until Player Left.
--        The nightvision player effect is what this is for.
--   flashlight_get_private(pid)    -> that beam, or nil
--   flashlight_view(pid, opts)     how pid sees the lights of the others
--        (never their own): opts.gain, how many times brighter, and
--        opts.color, the {r=,g=,b=} they are all drawn in. nil ends it.
--        Lasts until Player Left. See THE VIEW for what "brighter" can
--        be. Night vision's goggles are what this is for.
--   flashlight_get_view(pid)       -> {gain=, color=}, or nil
--   flashlight_listen_request(name, fn) / flashlight_unlisten_request
--        fn(pid, want) for every light a client asks for. Return false
--        to refuse it; the spec has a refused request simply not
--        relayed, so the asker is not told and nothing changes. A
--        listener that throws is dropped and refuses that request --
--        a veto that cannot answer is not read as consent.
--
-- OPTIONAL: flashlight_blast makes a grenade going off nearby shake
-- every beam in reach into a flicker that settles over a few seconds.
-- Off by default; see BLASTS.
--
-- THE LAMP GIVES THE CARRIER AWAY, and that is the client's work
-- entirely -- there is nothing extra on the wire for it. A client draws
-- a glare at the lamp of every lit player but its own, and derives the
-- whole thing from what this module already sends: the beam's colour,
-- and Reach and Cone out of the Light Config.
--
-- Which quietly turns those two into gameplay. Cone sets the angle the
-- glare is visible through (the spec's Beam term falls off over
-- Cone/2), and Reach sets how far (Distance is 1/(1+(d/Reach)^2)). So a
-- wider, longer beam does not merely light more -- it shows its carrier
-- to more people, from further away. A narrow beam is the stealthy one,
-- and a flickering one goes dark glare and all for Flicker/512 of the
-- time.
--
-- And the glare brightens as the world darkens: the spec scales it by a
-- dark adaptation of 1 in daylight up to 8 in total darkness. Switch
-- the daytime half to night and a lit player is not subtly visible, they are
-- a beacon. Which is the point on a map played in the dark -- see
-- hallwayatnight's guards, who carry theirs lit on purpose.
--
-- A LIGHT IS NOT ADDRESSED TO ANYBODY, which is what makes this
-- different from lib_teamplay. A mark is drawn for one viewer and is
-- that viewer's alone; a light belongs to the player carrying it and
-- every client draws every lit player, whichever team they are on. So
-- flashlight_set takes the carrier and not a viewer, the carrier need
-- not have negotiated anything -- a bot can carry a light nobody but
-- the humans can see -- and the relay goes to everyone who speaks the
-- extension.
--
-- WHOSE STATE IT IS. Every half is held here as well as on the client,
-- because the client's copy is not askable and a client that negotiates
-- late has to be told what it missed. They expire differently, and this
-- is the whole of it:
--
--   on/off   off on Create Player, Kill Action and Player Left for that
--            player, and every light off on Map Start
--   config   lasts until Player Left, surviving death, respawn and Map
--            Start
--   default  lasts for the connection, and belongs to no player at all
--            -- so nothing ends it but the client going away
--
-- The client applies those rules by itself and the spec has the server
-- apply the same ones and send nothing for them -- so the hooks below
-- that mirror a spawn, a kill and a map load touch the table and put
-- nothing on the wire. A light wanted back on after a respawn is the
-- server asking for it again, not this module remembering.
--
-- WHAT THIS DOES NOT DO: anything for clients that don't speak it. A
-- client that does not name ext 0x32 never gets a packet 0x72 and sees
-- an unlit world, which is exactly what it saw before.
local mod = init_mod();
local bit = require("bit");

--======================= DAYTIME: THE CODE ==========================--


local DAY_EXT_ID = 0x33;
local DAY_EXT_VERSION = 1;

-- Daytime and Weather. The packet id is 64 + the extension id, so 0x73.
local DAY_PKT = 64 + DAY_EXT_ID;
local DAY_SUB_SKY = 0;

-- The two values of Time. 0 is night and "anything else" is day, so the
-- day value is a choice -- and it is noon, 720 minutes after midnight:
-- day to a v1 client (ZeroSpades reads `time == 0 ? Night : Day`,
-- DaytimeWeather.cpp) and day to the later version, which reads this
-- field as minutes since midnight and would take a 1 as 00:01.
local TIME_NIGHT = 0;
local TIME_DAY = 720;

-- Reserved, and Weather, both of which must be zero in version 1.
-- Spelled out rather than left as a run of "\0" because version 2 is
-- where Reserved becomes the speed, and this is the line that changes.
local RESERVED_ZERO = "\0\0";
local WEATHER_NONE = "\0\0";

-- Night is black, and that is a spec constant rather than a knob: the
-- client draws its own darkness and the server cannot talk it out of
-- it, so a setting here could only make the two disagree about how dark
-- it is. The fallback paints this same black for the clients that
-- cannot.
local NIGHT_FOG = {r = 0, g = 0, b = 0};
-- How much of the world's own lighting survives the night. None of it.
local NIGHT_LIGHT = 0;

-- Night, or day. The whole configuration of this extension in v1.
getcfg("daytime_night", false,
	"Night instead of day. By night nothing lights the world and "
		.."the sky is black; only flashlights light it.");
-- Seconds between unprompted re-sends of the Sky. There is no clock to
-- drift in v1, so this is not the correction it was when Time was an
-- hour -- it is belt and braces: eight bytes a client every five
-- minutes against the chance that one somehow missed the Sky it is
-- waiting for and is sitting there not drawing the world. 0 turns it
-- off.
getcfg("daytime_resync", 300,
	"Seconds between unprompted re-sends of the Sky. 0 turns it "
		.."off.");
-- Paint the fog for clients that have NOT negotiated the extension, so
-- that night at least looks like night to them -- a black sky, which is
-- the half of it the base protocol can express. Off leaves them the
-- map's own sky. See the fallback below for what it cannot do.
getcfg("daytime_fog_fallback", true,
	"Paint a black sky for clients that cannot draw the night "
		.."themselves.");
getcfg("daytime_debug", false,
	"Log every Sky sent and every client that negotiated.");

local function day_negotiated(pid)
	return ext_supported ~= nil and ext_supported(pid, DAY_EXT_ID) ~= nil;
end

-- pid -> the fog we last painted for them, so a client is sent a fog
-- packet only when its own sky actually changed. Cleared on disconnect,
-- since the next occupant of that id has been painted nothing.
local painted = pid_connected_table();

--============================== BYTES ===============================--

-- Little-endian u16, out of arithmetic rather than the FFI: LuaJIT is
-- 5.1 so there is no string.pack, and the modulo says little-endian on
-- every host where a cast would only say it on x86.
local function put_u16(n)
	n = math.floor(tonumber(n) or 0) % 65536;
	return string.char(n % 256, math.floor(n / 256));
end

--=============================== API ================================--

function daytime_supported(pid)
	return day_negotiated(pid);
end

function daytime_is_night()
	return daytime_night and true or false;
end

function daytime_daylight()
	return daytime_is_night() and NIGHT_LIGHT or 1;
end

local function send_sky(pid)
	send_packet(pid, string.char(DAY_PKT, DAY_SUB_SKY)
		.. put_u16(daytime_is_night() and TIME_NIGHT or TIME_DAY)
		.. RESERVED_ZERO
		.. WEATHER_NONE);
end

-- Re-send the Sky to everybody who has negotiated. The server may send
-- one whenever it likes and it applies on arrival, so this is how a
-- change to daytime_night reaches clients already connected -- without
-- it, only the ones that negotiate afterwards see the new sky.
function daytime_announce()
	for i in (people_in or piditer)(PID_BROADCAST) do
		if (day_negotiated(i)) then
			send_sky(i);
		end
	end

	if (daytime_debug) then
		log("lib_night: announced %s",
			daytime_is_night() and "night" or "day");
	end
end

function daytime_set_night(on)
	daytime_night = on and true or false;
	daytime_announce();
end

--============================= FALLBACK =============================--

-- The sky for a client that never heard of this extension, which is the
-- most the base 0.75 protocol can say: the same black the extension's
-- clients draw for themselves.
--
-- WHAT IT CANNOT DO is the lighting. Nothing in base 0.75 scales how
-- bright the blocks are, so one of these clients gets a night sky over
-- a fully lit world. It reads as dusk rather than as night, and it is
-- the better deal in a firefight -- which is an argument for requiring
-- the extension (ext_policy) on a server that plays at night, not an
-- argument for telling these clients nothing at all.
--
-- Per client, and never through set_fog. set_fog writes the global and
-- broadcasts it to everybody (main.c:279-285) -- one sky for the whole
-- server. The global has to stay the map's own colour: it is what a
-- joining client reads out of its State Data, what map_meta put there,
-- and what every client falls back to by day. send_fog takes a pid
-- (send:2), so the black goes only to the clients that need to be told
-- about it.
local function want_fog()
	local fog = get_fog();

	if (fog == nil) then
		return nil;
	end

	if (not daytime_is_night()) then
		return fog; -- by day, the map's own sky, unchanged
	end

	return NIGHT_FOG;
end

local function paint()
	local want = want_fog();

	if (want == nil) then
		return;
	end

	-- every tick: the people only (lib_bot's people_in; a bot has no
	-- client to paint)
	for pid in (people_in or piditer)(PID_BROADCAST) do
		-- served by the extension itself, so not ours to paint
		if (not day_negotiated(pid)) then
			local had = painted[pid];

			if (had == nil or had.r ~= want.r or had.g ~= want.g
			    or had.b ~= want.b) then
				painted[pid] = want;
				send_fog(pid, want);
			end
		end
	end
end

--============================== READY ===============================--

-- The ready callback, and the one packet that must not be missed: a
-- client that has negotiated this draws nothing until the first Sky
-- arrives.
--
-- It also stops being the fallback's business, so whatever was painted
-- for it is forgotten -- it scales the map's own fog for itself from
-- here, and the global it reads is already the right input.
--
-- Forgotten AND undone. A client can sit through a tick or two of the
-- fallback before its reply arrives, and if that was at night it was
-- painted black -- which it would then keep by day, when the spec has it
-- draw the world "as it does without this extension", under the map's
-- own fog. So a painted client is handed that fog back first.
local function day_on_ready(pid)
	local had = painted[pid];
	local fog = get_fog();

	painted[pid] = nil;
	if (had ~= nil and fog ~= nil and (had.r ~= fog.r or had.g ~= fog.g
	    or had.b ~= fog.b)) then
		send_fog(pid, fog);
	end

	send_sky(pid);

	if (daytime_debug) then
		log("lib_night: #%d negotiated, sky is %s", pid,
			daytime_is_night() and "night" or "day");
	end
end

--============================== DRIVE ===============================--

local last_resync = 0;

local function day_tick()
	if (daytime_fog_fallback) then
		paint();
	end

	local every = tonumber(daytime_resync) or 0;
	if (every <= 0) then
		return;
	end

	local now = get_time();

	-- Seeded from the first tick rather than from zero, so a server does
	-- not open by broadcasting a Sky to nobody: get_time() counts from
	-- boot (main.c:130-136), so now - 0 is already enormous.
	if (last_resync == 0) then
		last_resync = now;
		return;
	end

	if (now - last_resync < every) then
		return;
	end
	last_resync = now;

	daytime_announce();
end

--====================== FLASHLIGHT: THE CODE ========================--

local FL_EXT_ID = 0x32;
local FL_EXT_VERSION = 1;

-- Flashlight. The packet id is 64 + the extension id, so 0x72.
local FL_PKT = 64 + FL_EXT_ID;
local SUB_LIGHT = 0;  -- S<->C [FL_PKT][0][pid][state]
local SUB_STATE = 1;  -- S->C  [FL_PKT][1][bitmap ...]
local SUB_CONFIG = 2; -- S->C  [FL_PKT][2][pid][reach][cone][r][g][b][flicker]

-- Direction is part of the specification, not a detail of it. Light is
-- the only sub-packet a client may send, and even that one it may only
-- send about itself. Light State and Light Config are Server to Client,
-- one way: a client sending a Config would be choosing how its own
-- light looks to everybody else, and a client sending a State would be
-- claiming every light on the server at once. Nothing outside this
-- table is read at all, let alone acted on.
local CLIENT_MAY_SEND = {[SUB_LIGHT] = true};

-- Light is a fixed four bytes and Config a fixed nine. Light is the
-- only one that arrives, so it is the only size checked on the way in;
-- the others are built a field at a time and never measured.
local LIGHT_SIZE = 4;

-- The Player ID a Light Config carries to mean "every player who has no
-- Light Config of their own, including the ones who join later". It is
-- the one id that is never a player: the Player Limit extension
-- reserves 255 for the server, and LSd agrees on its own account --
-- MAX_PLAYERS is 255 (protocol.h:20), so a player id stops at 254 and
-- 255 is the first handle new_fakepid hands out (commands.lua:116-120).
--
-- Which is what makes one packet do the work of a roster. The default
-- is not held against any player, so nothing has to be sent when
-- somebody joins, and it "lasts for the connection" -- it outlives
-- death, respawn and Map Start, since none of those end a connection,
-- and there is nothing to clear until the client goes away with it.
local DEFAULT_ID = 255;

-- The Cone field is not degrees: it is the full angle in units of
-- pi/256, so 128 is 90 degrees and 255, the widest a byte holds, is
-- about 179.3 -- the unit is chosen so the cone can never open out into
-- a half space, which would not be a spotlight any more. Degrees stay
-- the unit of the API and of flashlight_cone, because that is how
-- anybody writing a setting thinks of a beam; this is the one place
-- they turn into the field and back.
--
-- Converted on the way out and stored as sent, for the same reason
-- every other field is -- a cone of 200 degrees and one of 179.3 are
-- the same light, and the one that goes in a packet log and comes back
-- out of flashlight_get_config should be the one that gets drawn.
--
-- Nothing is capped at the bottom. A Cone or Reach of 0 "gives no
-- light", which is a sayable thing to want and not a degenerate value
-- -- a flashlight that is on and illuminating nothing is how a server
-- spells a dead battery.
local CONE_UNITS_PER_DEGREE = 256/180;

-- The legacy OpenSpades flashlight, which is what a player who has ever
-- pressed F already expects a flashlight to look like. Every number
-- here is read off that light rather than invented
-- (ClientPlayer.cpp:681-684 in yvt/openspades):
--
--   light.radius   = 60.f                  -> flashlight_reach
--   light.spotAngle = 90.f * M_PI / 180.f  -> flashlight_cone
--   light.color    = (1.0, 0.7, 0.5) * brightness
--
-- The colour needs the one conversion. OpenSpades multiplies it by a
-- brightness that settles at 1.5, or 3.0 with HDR on, so its channels
-- run past 1.0 and cannot go in a byte where 255 is 1.0. Dividing
-- through by the largest of them keeps the hue and spends the whole
-- range on it: (1.0, 0.7, 0.5) becomes (255, 178.5, 127.5), and the
-- rounding is what the spec's own example says -- 255, 179, 128.
getcfg("flashlight_reach", 60,
	"Blocks at which the beam reaches zero. OpenSpades' own light uses "
		.."60. Also how far off the carrier's lamp glare is visible.");
getcfg("flashlight_cone", 90,
	"Full angle of the beam in degrees, 0 to 179.3. Also the angle the "
		.."carrier's lamp glare is visible through, so a narrow beam "
		.."is the stealthy one.");
getcfg("flashlight_red", 255,
	"Beam colour, red channel. 255/179/128 is OpenSpades' warm "
		.."white.");
getcfg("flashlight_green", 179,
	"Beam colour, green channel.");
getcfg("flashlight_blue", 128,
	"Beam colour, blue channel.");
-- A failing bulb: the light drops out in short irregular bursts, dark
-- about flashlight_flicker/512 of the time, so 255 is out roughly half
-- of it. The glare drops out with the beam, which makes a flickering
-- carrier harder to track as well as harder to see by. The pattern is
-- the client's; only the duty is on the wire.
getcfg("flashlight_flicker", 0,
	"0 is a steady beam. Otherwise the beam drops out in bursts, dark "
		.."about flicker/512 of the time (255 is roughly half).");
-- A grenade going off near a player shakes their bulb: their beam
-- flickers, hardest at the blast and fading with distance, then settles
-- back over flashlight_blast_seconds. Optional, because it is an effect
-- on a map's mood and not part of the extension; see BLASTS below.
getcfg("flashlight_blast", false,
	"A grenade going off nearby makes a player's beam flicker for a "
		.."while.");
-- The grenade's own reach: detonate_grenade only hurts a player within
-- 16 blocks of it on every axis (main.c:690-693), so the bulb is shaken
-- by exactly the blasts that could have shaken its carrier.
getcfg("flashlight_blast_radius", 16,
	"Blocks from a grenade within which a beam is shaken.");
getcfg("flashlight_blast_flicker", 200,
	"Flicker given at the blast itself, 1 to 255; it falls off to 0 at "
		.."the radius.");
getcfg("flashlight_blast_seconds", 4,
	"Seconds for a shaken beam to settle back to steady.");
-- Announce the beam above as the default config, so that every client
-- draws the same light rather than falling back on whatever it would
-- have used -- the spec does not say what an unconfigured light looks
-- like, and this is how a server has an opinion. One packet to the
-- reserved id covers every player at once, now and later; see
-- DEFAULT_ID. Off means an unconfigured player's beam is the client's
-- business until flashlight_config says otherwise.
getcfg("flashlight_send_default", true,
	"Announce the beam above as every player's default, so all "
		.."clients draw the same light.");
-- Relay a client's own request to switch its light. This is the F key
-- working: OpenSpades toggles its flashlight locally, and under this
-- extension a client asks instead and draws nothing until the server
-- agrees. Off makes every light the server's to switch.
getcfg("flashlight_allow_requests", true,
	"Let a client switch its own light. This is the F key working.");
-- Seconds between accepted requests from one player. A toggle is a
-- keypress and a quarter second is far longer than anybody can press a
-- key usefully, while still being short enough that an honest toggle
-- never feels refused. Only a request that would actually change
-- something is rated: asking for the state you are already in costs
-- nothing and is not held against the next one.
getcfg("flashlight_request_interval", 0.25,
	"Seconds between accepted requests from one player.");
-- Log every light switched and every request refused. Noisy; off
-- unless you are asking why a client's light is not coming on.
getcfg("flashlight_debug", false,
	"Log every light switched and every request refused.");
-- Whose lights a player sees. Every client is still told every light,
-- as the spec requires of Light and Light State; what changes is the
-- beam it is told to draw them with. A light a viewer may not see is
-- configured for that viewer with Reach and Cone 0, which the spec
-- defines as giving no light -- and with them its lamp glare, whose
-- Beam and Distance terms both fall to nothing. 'self' is a beam that
-- lights your own way and gives nothing away: the night vision preset.
getcfg("flashlight_visibility", "all",
	"Whose lights a player sees: 'all', 'team' (their team's and their "
		.."own) or 'self' (only their own, so nobody spots a light).");
-- Every player in a colour of their own: the disco preset. Sent as a
-- per-player Light Config, which is what the extension has for exactly
-- this; see COLOURS.
getcfg("flashlight_colors", "fixed",
	"'fixed' is the beam colour above for everybody; 'random' gives each "
		.."player a random colour of their own.");
getcfg("flashlight_disco_interval", 0,
	"With random colours, seconds between new colours. 0 picks one "
		.."colour per life.");
-- (Which clients are new enough to be told about extensions at all is
-- lib_ext's ext_min_major/minor/patch, since it is one announcement for
-- every extension and cannot be per-module.)

-- Whether this client and this server have both named ext 0x32 at
-- version 1. lib_ext holds the agreement -- one table for every
-- extension, keyed by the pid it belongs to and dropped when that pid
-- does -- so there is nothing to keep here beyond asking it.
local function fl_negotiated(pid)
	return ext_supported ~= nil and ext_supported(pid, FL_EXT_ID) ~= nil;
end

-- Whether viewer sees target's light; see flashlight_visibility. Your
-- own light is always yours to see.
local function visible(viewer, target)
	if (viewer == target or flashlight_visibility == "all"
	    or flashlight_visibility == nil) then
		return true;
	end

	if (flashlight_visibility == "team") then
		return get_team(viewer) == get_team(target);
	end

	return false;
end

-- These are pid_connected_tables, which is Player Left exactly:
-- they are cleared on disconnect (pid_tables.lua:87-94), which is the
-- one event that ends a config and the last of the four that ends a
-- light. Ids are recycled, and an inherited light would be a new player
-- arriving already lit.
local lit = pid_connected_table(false);
local cfg = pid_connected_table();
-- pid -> a beam drawn by their own client alone (flashlight_private).
-- Over cfg rather than in it, so ending it gives cfg back untouched.
local private = pid_connected_table();
-- pid -> how they see the others' lights (flashlight_view), or nil.
local view = pid_connected_table();
local asked_at = pid_connected_table(0);

-- The blast effect's own state, beside cfg rather than in it: cfg is
-- the beam the server chose, a shake is a passing disturbance on top of
-- it. See BLASTS.
local shaken = pid_connected_table();
local pinned = pid_connected_table(false);

local listeners = {};

--============================== BYTES ===============================--

-- A byte, clamped rather than wrapped: every field in this extension is
-- a quantity, so the honest thing to say about a reach of 400 is the
-- largest reach the field can hold, not the 144 that 400 becomes if the
-- top bits are simply dropped.
local function to_byte(v, default)
	v = math.floor((tonumber(v) or default) + 0.5);
	return math.max(0, math.min(255, v));
end

-- A beam as it goes on the wire, from one in the API's units: every
-- field a byte, and the cone turned from degrees into pi/256ths. See
-- CONE_UNITS_PER_DEGREE.
local function to_wire(b)
	return {
		reach = to_byte(b.reach, flashlight_reach),
		cone = to_byte((tonumber(b.cone) or flashlight_cone)
			* CONE_UNITS_PER_DEGREE, 0),
		r = to_byte(b.r, flashlight_red),
		g = to_byte(b.g, flashlight_green),
		b = to_byte(b.b, flashlight_blue),
		flicker = to_byte(b.flicker, flashlight_flicker),
	};
end

-- And back, for answering what a beam is: the cone in the degrees the
-- clients will actually draw, which is the asked-for angle rounded to
-- the nearest pi/256.
local function from_wire(w)
	return {reach = w.reach, cone = w.cone / CONE_UNITS_PER_DEGREE,
		r = w.r, g = w.g, b = w.b, flicker = w.flicker};
end

-- One bit per player id, bit n of byte n/8, low bit first. Only the
-- bytes up to the highest lit id are sent: "an id past the end of the
-- array is off", so the tail is implied and a server with nobody lit
-- sends the shortest packet the extension has -- one zero byte, since
-- the size is given as "2+" and a bitmap of no bytes is not a bitmap.
local function build_state()
	local bytes, top = {}, 0;

	for i in piditer(PID_BROADCAST) do
		if (lit[i]) then
			local idx = math.floor(i/8) + 1;

			bytes[idx] = bit.bor(bytes[idx] or 0, bit.lshift(1, i % 8));
			if (idx > top) then
				top = idx;
			end
		end
	end

	local out = {string.char(FL_PKT, SUB_STATE)};
	for i = 1, math.max(top, 1) do
		out[#out+1] = string.char(bytes[i] or 0);
	end

	return table.concat(out);
end

-- Real players only: 0 to MAX_PLAYERS-1, which is what the valid pid
-- range is (macros:9) and what piditer walks (lua_misc:2).
--
-- Narrower than the field, deliberately. The Player ID is a byte, so
-- 255 would go on the wire perfectly well -- and 255 is exactly the
-- first fake pid new_fakepid hands out (commands.lua:116-120 returns
-- #takenfakepid+1 over a table seeded with 0..MAX_PLAYERS-1, so 255,
-- then 256, then upwards and straight out of the byte). Admitting them
-- would be the worst of both: a fake pid is a book-keeping handle with
-- no body, no eye and no orientation, so there is nothing for a
-- spotlight to hang off, and a light set on one would be broadcast and
-- then never appear in build_state nor be cleared by a map load, since
-- neither walks past MAX_PLAYERS-1. So the line is drawn where the
-- players are.
local function sane_pid(pid)
	pid = tonumber(pid);
	return pid ~= nil and pid == pid and pid >= 0 and pid < MAX_PLAYERS
		and pid % 1 == 0;
end

--=========================== THE DEFAULTS ===========================--

-- The configured beam, as a stored (wire) config. Read out of the
-- globals every time rather than captured once, so changing
-- flashlight_reach and re-announcing works the way the other modules'
-- knobs do.
local function default_config()
	return to_wire({});
end

-- Red, Green, Blue -- in that order, which is NOT the order the rest of
-- this server writes a colour in. The base protocol puts Set Colour and
-- State Data on the wire as Blue Green Red, and LSd's own colour tables
-- are stored to match (lua.c:219-232), so get_team_color hands back
-- {b=,g=,r=} and lib_teamplay writes it straight out. This sub-packet
-- reverses it. The field names in the spec are the authority and the
-- table is read by name here for exactly that reason.
local function send_config(viewer, target, w)
	send_packet(viewer, string.char(FL_PKT, SUB_CONFIG, target,
		w.reach, w.cone, w.r, w.g, w.b, w.flicker));
end

local function describe(w)
	return string.format("reach %d, cone %d (%.1f deg), rgb %d/%d/%d,"
		.. " flicker %d", w.reach, w.cone, w.cone / CONE_UNITS_PER_DEGREE,
		w.r, w.g, w.b, w.flicker);
end

-- How hard pid's bulb is still shaking, 0 once it has settled. Linear
-- from the strength the blast gave down to nothing.
local function shake_flicker(pid, now)
	local s = shaken[pid];

	if (s == nil) then
		return 0;
	end

	local left = 1 - (now - s.at) / math.max(flashlight_blast_seconds, 0.01);
	if (left <= 0) then
		return 0;
	end

	return math.floor(s.strength * left + 0.5);
end

-- The beam pid is drawn in right now: their own config or the default,
-- with the shake on top where it is the stronger flicker. Never the
-- weaker: a bulb the server has set flickering does not steady itself
-- because a grenade went off.
local function effective(pid, now)
	local w = private[pid] or cfg[pid] or default_config();
	local f = shake_flicker(pid, now or get_time());

	if (f > w.flicker) then
		w = {reach = w.reach, cone = w.cone, r = w.r, g = w.g, b = w.b,
			flicker = f};
	end

	return w;
end

-- Whether pid has a Light Config of their own on the clients, which is
-- every player the server configured and every one a blast has shaken.
local function has_own_beam(pid)
	return cfg[pid] ~= nil or pinned[pid];
end

-- The beam that gives no light, for a viewer who may not see a light:
-- "A Reach or Cone of 0 gives no light". See flashlight_visibility.
local DARK = {reach = 0, cone = 0, r = 0, g = 0, b = 0, flicker = 0};

local function hiding()
	return flashlight_visibility == "self" or flashlight_visibility == "team";
end

-- THE VIEW. A beam as a viewer with a view (flashlight_view) is to
-- draw it: in the view's colour, and `gain` times brighter.
--
-- "Brighter" has one field to go in. A Light Config says how far a
-- light reaches and what colour it is, a colour stops at 255, and a
-- client draws every beam at one strength: there is no intensity to
-- send. So the gain goes to the Reach -- a light that reaches further
-- is brighter at every distance short of it, and its lamp's glare
-- carries further -- up to the 255 blocks the byte holds; and a dim
-- colour is brought up by it, to the view's colour at full and no
-- further. A beam that gives no light stays one: a view shows no light
-- its viewer may not see.
local function seen(v, w)
	if (w.reach == 0 or w.cone == 0) then
		return w;
	end
	local lum = math.min(1, math.max(w.r, w.g, w.b) / 255 * v.gain);
	return {
		reach = to_byte(w.reach * v.gain, 0), cone = w.cone,
		r = to_byte(v.r * lum, 0), g = to_byte(v.g * lum, 0),
		b = to_byte(v.b * lum, 0), flicker = w.flicker,
	};
end

-- target's beam as viewer is to draw it.
local function beam_for(viewer, target, now)
	local w = DARK;
	if (private[target] ~= nil) then
		if (viewer == target) then
			w = effective(target, now);
		end
	elseif (visible(viewer, target)) then
		w = effective(target, now);
	end
	if (viewer ~= target and view[viewer] ~= nil) then
		return seen(view[viewer], w);
	end
	return w;
end

-- pid's beam, as it stands, to everybody who has negotiated -- each told
-- the beam they may see.
local function broadcast_beam(pid, now)
	local w = effective(pid, now);

	for i in (people_in or piditer)(PID_BROADCAST) do
		if (fl_negotiated(i)) then
			send_config(i, pid, beam_for(i, pid, now));
		end
	end

	return w;
end

-- Every beam one viewer is owed: the default under the exceptions, since
-- a per-player config overrides the default and arriving second is the
-- simplest way to be the one that wins.
--
-- Hiding lights, the viewer's default is DARK -- so a player who joins
-- later is hidden without a packet -- and every player is then named
-- with the beam this viewer may see, their own included. A config
-- lasts until Player Left, so one sent while a player was a teammate
-- would otherwise outlive the team change.
--
-- A viewer with a view (flashlight_view) is told the same way, everybody
-- by name under a default seen through it; and so is one whose view has
-- just ended (`named`), whose client holds those names still.
local function send_view(viewer, now, named)
	now = now or get_time();

	local v = view[viewer];
	if (hiding() or v ~= nil or named) then
		local d = hiding() and DARK or default_config();
		send_config(viewer, DEFAULT_ID, v ~= nil and seen(v, d) or d);
		for i in piditer(PID_BROADCAST) do
			send_config(viewer, i, beam_for(viewer, i, now));
		end
		return;
	end

	if (flashlight_send_default) then
		send_config(viewer, DEFAULT_ID, default_config());
	end
	for i in piditer(PID_BROADCAST) do
		if (has_own_beam(i) or private[i] ~= nil) then
			send_config(viewer, i, beam_for(viewer, i, now));
		end
	end
end

-- The default beam, re-announced to one viewer or to everybody who has
-- negotiated: one packet to the reserved id covers every player without
-- a config of their own, joiners included. Anybody with one of their
-- own -- configured, or pinned by a blast -- is told theirs by name in
-- the same pass, so a changed default never leaves them behind.
local function announce_default(pid)
	local now = get_time();

	if (pid ~= nil) then
		send_view(pid, now);
		return;
	end

	for i in (people_in or piditer)(PID_BROADCAST) do
		if (fl_negotiated(i)) then
			send_view(i, now);
		end
	end

	if (flashlight_debug) then
		log("lib_night: default beam is %s", describe(default_config()));
	end
end

local function send_light(viewer, target, on)
	send_packet(viewer,
		string.char(FL_PKT, SUB_LIGHT, target, on and 1 or 0));
end

--=========================== NEGOTIATION ============================--

-- Handled by lib_ext, and deliberately not here. The server announces
-- everything it supports in ONE ExtensionInfo -- [60][count][(id,
-- version) x count] -- so a module that sent its own would be claiming
-- to be the whole list. This module says "id 0x32, version 1" to
-- lib_ext and lib_ext does the talking.
--
-- Called for every client that turns out to speak it. Everything this
-- extension holds is owed to a client that has only just negotiated,
-- and it goes out widest first: the default beam, then the players who
-- have one of their own, then who is lit.
--
-- That order is the whole of it. The default under the exceptions,
-- because a per-player config overrides it and arriving second is the
-- simplest way to be the one that wins. Light State last, so no light
-- is ever drawn in a beam its carrier has already been given a
-- different one for -- and it is also the packet the spec has arriving
-- "after State Data", which this is well after, since negotiation
-- finishes long after a join.
local function fl_on_ready(pid)
	send_view(pid);
	send_packet(pid, build_state());

	if (flashlight_debug) then
		log("lib_night: #%d negotiated, sent the beams and the state",
			pid);
	end
end

--============================ THE RULES =============================--
-- The four events that end a light, mirrored here and sent nowhere. The
-- client does all four by itself and the spec has the server apply the
-- same rules and send nothing for them, so these only keep our copy
-- honest -- which matters because our copy is what a late client is
-- told and what build_state is built from.

-- Create Player. The client drops that player's light; so do we.
--============================== COLOURS =============================--

-- Who has a colour this module picked, rather than a beam somebody
-- asked for by name with flashlight_config. Only those are re-rolled.
local rolled = pid_connected_table(false);
local next_roll = 0;

-- A saturated colour at a random hue: random channels would mostly be
-- greys and browns, which is not a disco.
local function random_colour()
	local h = math.random() * 6;
	local x = math.floor(255 * (1 - math.abs(h % 2 - 1)) + 0.5);
	local i = math.floor(h);
	local rgb = ({{255, x, 0}, {x, 255, 0}, {0, 255, x}, {0, x, 255},
		{x, 0, 255}, {255, 0, x}})[i + 1] or {255, 0, 0};

	return {r = rgb[1], g = rgb[2], b = rgb[3]};
end

local function recolour(pid)
	if (cfg[pid] ~= nil and not rolled[pid]) then
		return;   -- a beam somebody chose; not ours to change
	end

	rolled[pid] = true;
	flashlight_config(pid, {color = random_colour()});
end

local function recolour_all()
	for i in piditer(PID_BROADCAST) do
		recolour(i);
	end
end

function mod.after.spawn_player(pid)
	lit[pid] = false;

	if (flashlight_colors == "random") then
		recolour(pid);
	end

	-- A spawn is where a team changes, and with it who may see whom:
	-- everybody is told pid's beam afresh, and pid everybody's.
	if (flashlight_visibility == "team") then
		broadcast_beam(pid);
		if (fl_negotiated(pid)) then
			send_view(pid);
		end
	end
end

-- Kill Action. Every kill, including the bookkeeping ones behind a team
-- or gun switch -- the client turns the light off on any of them, so
-- drawing the line somewhere else here is how the two copies drift.
function mod.after.kill(pid)
	lit[pid] = false;
end

-- Map Start: every light off, every config kept. The asymmetry is the
-- spec's and it is the sensible half of it -- a new world is a reason
-- to stop carrying a light, not a reason to forget what the light looks
-- like, so nothing has to be re-sent after a map change.
local function fl_finish_map_load()
	for i in piditer(PID_BROADCAST) do
		lit[i] = false;
	end
end

-- Player Left is the one this module does not hook: every table here is
-- a pid_connected_table and is cleared for it already.

-- And a join is not hooked either, which is worth saying because it
-- looks like it ought to be. A player arriving needs a beam, and the
-- obvious way to give them one is to send them a config on on_join --
-- which is how this module did it before the default id existed, and it
-- was wrong twice over. Once because on_join is not only a join: a map
-- rotation boots everybody to limbo and clears their joined flag
-- (main.c:1181-1190), their clients re-send the same packet, and with
-- joined clear it arrives as another on_join rather than an on_switch
-- (funcs_packetrecv.c:549-553) -- so it fires for every player on every
-- rotation and would reset a beam a server had chosen for them, which
-- the spec has surviving Map Start untouched. And once because it was a
-- packet per player per client to say the same thing every time.
--
-- The default config says it once, to the id that is nobody, and the
-- client applies it to whoever has nothing of their own -- including
-- players who have not arrived yet. So there is nothing to do on a join
-- at all.

--============================== BLASTS ==============================--
-- flashlight_blast: a grenade going off near a player shakes their
-- bulb. Nothing on the wire is new for it -- it is the Flicker field of
-- an ordinary Light Config, raised at the blast and walked back down
-- over flashlight_blast_seconds, which the spec has the server send
-- "whenever it likes ... when it starts or stops flickering".
--
-- Every player in reach is shaken, lit or not and whichever team threw
-- it: a config holds whether the light is on or off, so a player who
-- switches on mid-shake finds the bulb still unsteady, and the blast
-- does not care whose it was. Walls do not shield a bulb either -- the
-- shake is felt, not seen.
--
-- The cost is a pin. Shaking a player who has no config of their own
-- means sending them one, and there is no packet to take it back, so
-- from then on the default (DEFAULT_ID) no longer reaches them on any
-- client. `pinned` remembers who that happened to, and announce_default
-- tells them the default by name instead -- so flashlight_announce_
-- default still moves everybody it is meant to. With
-- flashlight_send_default off the pinned beam is the flashlight_*
-- globals, since a shake has to be a shake of some beam.

-- How often a settling beam is re-sent at most. A config per tick per
-- shaken player would be one packet every few milliseconds to every
-- client for a change nobody can see that finely; five steps a second
-- is a bulb steadying, not stepping.
local SETTLE_INTERVAL = 0.2;

local function dist3(a, b)
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z;
	return math.sqrt(dx*dx + dy*dy + dz*dz);
end

local function shake(pid, strength, now)
	-- Nobody is holding that torch. A headless client has no person
	-- behind it and does not speak this extension, so shaking its beam
	-- costs a broadcast to every viewer now, another on every settle
	-- step for the next few seconds, and buys a flicker in a bulb that
	-- does not exist. One grenade among a fleet of them used to enter
	-- every one of them into `shaken`.
	--
	-- Scripted bots are deliberately NOT excluded: a guard bot's lit
	-- flashlight is the point of hallwayatnight, and every client has to
	-- be told when it flickers.
	if (bot_is_headless ~= nil and bot_is_headless(pid)) then
		return;
	end

	-- A weaker blast does not cut a stronger shake short.
	if (strength <= shake_flicker(pid, now)) then
		return;
	end

	shaken[pid] = {at = now, strength = strength};
	if (cfg[pid] == nil) then
		pinned[pid] = true;
	end

	local w = broadcast_beam(pid, now);
	shaken[pid].sent = w.flicker;
	shaken[pid].sent_at = now;

	if (flashlight_debug) then
		log("lib_night: #%d's bulb shaken, flicker %d", pid, w.flicker);
	end
end

-- Before, because detonate_grenade removes the grenade first thing
-- (main.c:684) and its position goes with it. Every detonation passes
-- here, the ones a script sets off by calling detonate_grenade included,
-- since that is the same hooked chain.
function mod.before.detonate_grenade(index)
	if (not flashlight_blast) then
		return;
	end

	local at = get_grenade_position(index);
	local radius = tonumber(flashlight_blast_radius) or 0;
	local max = math.max(0, math.min(255, tonumber(flashlight_blast_flicker) or 0));
	local now = get_time();

	if (radius <= 0 or max <= 0) then
		return;
	end

	for i in piditer(PID_BROADCAST) do
		if (is_alive(i)) then
			local d = dist3(at, get_position(i));

			if (d < radius) then
				shake(i, math.floor(max * (1 - d/radius) + 0.5), now);
			end
		end
	end
end

-- The settling. Each shaken beam is re-sent as its flicker comes down,
-- at most every SETTLE_INTERVAL, and once more when it reaches the
-- beam's own -- which is the one that must not be skipped, or the bulb
-- stays as unsteady as the last step left it.
local function fl_tick()
	local now;

	for pid, s in pairs(shaken) do
		if (type(pid) == "number") then
			now = now or get_time();

			local f = shake_flicker(pid, now);

			if (f == 0) then
				shaken[pid] = nil;
				broadcast_beam(pid, now);
			elseif (f ~= s.sent and now - s.sent_at >= SETTLE_INTERVAL) then
				s.sent = broadcast_beam(pid, now).flicker;
				s.sent_at = now;
			end
		end
	end

	if (flashlight_colors == "random"
	    and (tonumber(flashlight_disco_interval) or 0) > 0) then
		now = now or get_time();

		if (now >= next_roll) then
			next_roll = now + flashlight_disco_interval;
			recolour_all();
		end
	end
end

--========================== CLIENT REQUESTS =========================--

-- "A client sends it to ask for its own light; the server ignores
-- Player ID and uses the sender's." So the third byte is read past, not
-- read: it is the sender's to fill and ours to ignore, exactly like the
-- originating id on a teamplay ping. A client that puts somebody else
-- in it is asking about itself in a confused way, not asking about them.
local function on_light_request(pid, data)
	if (flashlight_debug) then
		log("lib_night: request from #%d, %d bytes, state %s",
			pid, #data, tostring(string.byte(data, 4)));
	end

	-- a fixed four bytes; anything else is not this sub-packet
	if (#data ~= LIGHT_SIZE) then
		return;
	end

	-- Asking is for clients that agreed to the extension. One that
	-- never named ext 0x32 is sending bytes on a packet id it has not
	-- claimed to understand, and acting on them would relay a light to
	-- everybody on the word of a client we cannot read back -- it draws
	-- nothing itself either, since drawing is the half it did not sign
	-- up for. So the negotiation is a precondition for being heard, not
	-- only for being told.
	if (not fl_negotiated(pid)) then
		if (flashlight_debug) then
			log("lib_night: request #%d ignored: never negotiated"
				.. " ext 0x%x", pid, FL_EXT_ID);
		end
		return;
	end

	if (not flashlight_allow_requests) then
		if (flashlight_debug) then
			log("lib_night: request #%d refused: asking is not"
				.. " permitted", pid);
		end
		return;
	end

	-- A dead man carries no light and neither does a spectator, which
	-- is_alive settles at once (SPECTATORs are not alive,
	-- lua_playerget:8). OpenSpades refuses its own toggle on exactly
	-- these two (Client_Input.cpp:567-569), so this is the same answer
	-- the player is used to -- and the client has the light off anyway,
	-- having turned it off itself on the Kill Action.
	if (not is_alive(pid)) then
		if (flashlight_debug) then
			log("lib_night: request #%d refused: not alive", pid);
		end
		return;
	end

	-- "0 off, 1 on. Any other value is on."
	local want = string.byte(data, 4) ~= 0;

	-- Asking for the state you are already in is not a request to
	-- refuse, it is nothing to do: no packet, and no mark against the
	-- interval below. A client that strobes its key generates no
	-- traffic at all once the first toggle is in.
	if (want == lit[pid]) then
		return;
	end

	local now = get_time();
	if (now - asked_at[pid] < flashlight_request_interval) then
		if (flashlight_debug) then
			log("lib_night: request #%d refused, too soon: %.2fs"
				.. " since the last (need %.2fs)", pid,
				now - asked_at[pid], flashlight_request_interval);
		end
		return;
	end

	-- Stamped here, before anybody is asked, so that the interval
	-- governs requests considered rather than requests granted. A
	-- refused request is still a request: stamping only on success
	-- would leave a client whose every ask is vetoed unthrottled
	-- forever, running the whole listener loop once per inbound packet
	-- -- which is other people's code, called as fast as a client cares
	-- to send.
	asked_at[pid] = now;

	-- The server decides whether to relay, and this is where a server
	-- decides. One listener saying no is a no: a refusal is the
	-- conservative answer and a module that cares enough to veto is not
	-- outvoted by the ones with no opinion.
	--
	-- A listener that throws refuses too, and that is the whole reason
	-- the refusal is spelled out rather than fallen through to. A veto
	-- hook exists to say no; one that crashes has failed to answer, and
	-- reading "no answer" as "yes" means the first crash grants the
	-- request and dropping the listener grants every one after it. So a
	-- crash costs its author the hook and costs the asker this one
	-- request.
	for name,fn in pairs(listeners) do
		local ok, allow = pcall(fn, pid, want);

		if (not ok) then
			listeners[name] = nil;
			log("lib_night: %s crashed on a request, dropped, and the"
				.. " request refused: %s", name, tostring(allow));
			return;
		end

		if (allow == false) then
			if (flashlight_debug) then
				log("lib_night: request #%d refused by %s", pid, name);
			end
			return;
		end
	end

	flashlight_set(pid, want);
end

--=============================== API ================================--

function flashlight_supported(pid)
	return fl_negotiated(pid);
end

function flashlight_get(pid)
	return sane_pid(pid) and lit[pid] == true;
end

function flashlight_get_config(pid)
	local c = sane_pid(pid) and cfg[pid] or nil;

	if (c == nil) then
		return nil;
	end

	-- a copy, because the caller editing the table in place would
	-- change what every later Light Config says without sending one
	return from_wire(c);
end

-- Switch pid's light and tell everyone who can see it. `on` is the
-- state wanted, not a toggle.
--
-- The carrier does not have to speak the extension and does not have to
-- be alive: a bot carries a light the humans see, and a server that
-- wants a corpse still holding one is entitled to it -- the spec has
-- the client clear a light on the Kill Action, so turning it back on
-- afterwards is a thing the server is allowed to say and this module
-- does not second-guess. What is mirrored automatically is only what
-- the client does on its own.
function flashlight_set(pid, on)
	if (not sane_pid(pid)) then
		return false;
	end

	on = on and true or false;

	-- Nothing to say. Not an optimisation that risks a client missing
	-- it either: whoever negotiates later is sent the whole bitmap, so
	-- the only clients that could have missed this packet are the ones
	-- that get the state a different way.
	if (lit[pid] == on) then
		return true;
	end

	lit[pid] = on;

	for i in (people_in or piditer)(PID_BROADCAST) do
		if (fl_negotiated(i)) then
			send_light(i, pid, on);
		end
	end

	if (flashlight_debug) then
		log("lib_night: #%d's light is %s", pid, on and "on" or "off");
	end

	return true;
end

-- Set pid's beam and tell everyone who can see it. Anything left out of
-- `opts` comes from the flashlight_* defaults, so flashlight_config(pid)
-- with nothing else is "give them the standard beam".
--
-- There is no way to un-configure a player: the extension has no packet
-- for it, and a client holds a config until Player Left. A server that
-- wants a different light sends a different config, which is this
-- again.
function flashlight_config(pid, opts)
	if (not sane_pid(pid)) then
		return false;
	end

	opts = opts or {};
	local color = opts.color or {};

	-- stored as it goes out, clamped and rounded once, so that
	-- flashlight_get_config answers with the beam the clients have
	-- rather than the one that was asked for
	local c = to_wire({reach = opts.reach, cone = opts.cone,
		r = color.r, g = color.g, b = color.b, flicker = opts.flicker});

	cfg[pid] = c;

	-- with any shake still on top, so that a beam reconfigured mid-blast
	-- does not steady for the rest of it
	broadcast_beam(pid);

	if (flashlight_debug) then
		log("lib_night: #%d's beam is %s", pid, describe(c));
	end

	return true;
end

-- A beam pid's own client draws and nobody else's: every other viewer
-- is sent DARK for them, so their light and its glare are seen by them
-- alone. Light State still tells everyone the light is on, as the spec
-- requires; with no reach it lights nothing. nil ends it, and every
-- viewer gets pid's ordinary beam back -- as a config of their own,
-- pinned like a shaken one, since the clients now hold one.
function flashlight_private(pid, opts)
	if (not sane_pid(pid)) then
		return false;
	end

	if (opts == nil) then
		if (private[pid] == nil) then
			return true;
		end
		private[pid] = nil;
		if (cfg[pid] == nil) then
			pinned[pid] = true;
		end
	else
		local color = opts.color or {};
		private[pid] = to_wire({reach = opts.reach, cone = opts.cone,
			r = color.r, g = color.g, b = color.b, flicker = opts.flicker});
	end

	broadcast_beam(pid);

	if (flashlight_debug) then
		log("lib_night: #%d's beam is %s", pid, private[pid] ~= nil
			and ("private, " .. describe(private[pid])) or "public again");
	end

	return true;
end

function flashlight_get_private(pid)
	local p = sane_pid(pid) and private[pid] or nil;
	return p ~= nil and from_wire(p) or nil;
end

-- How pid sees the lights of the others; see THE VIEW. Every beam is
-- sent to them again, as they are now to draw it.
function flashlight_view(pid, opts)
	if (not sane_pid(pid)) then
		return false;
	end

	if (opts == nil) then
		if (view[pid] == nil) then
			return true;
		end
		view[pid] = nil;
	else
		local color = opts.color or {};
		view[pid] = {
			gain = math.max(0, tonumber(opts.gain) or 1),
			r = to_byte(color.r, 255), g = to_byte(color.g, 255),
			b = to_byte(color.b, 255),
		};
	end

	if (fl_negotiated(pid)) then
		send_view(pid, nil, true);
	end

	if (flashlight_debug) then
		log("lib_night: #%d sees the others' lights %s", pid, view[pid] ~= nil
			and string.format("x%g, rgb %d/%d/%d", view[pid].gain,
				view[pid].r, view[pid].g, view[pid].b) or "as they are");
	end

	return true;
end

function flashlight_get_view(pid)
	local v = sane_pid(pid) and view[pid] or nil;
	return v ~= nil and {gain = v.gain, color = {r = v.r, g = v.g, b = v.b}} or nil;
end

-- The beam every player without one of their own is drawn in, as it
-- stands in the flashlight_* globals. A copy, like flashlight_get_config.
function flashlight_get_default()
	if (not flashlight_send_default) then
		return nil;
	end

	return from_wire(default_config());
end

-- Re-announce the default beam to everybody who has negotiated. The
-- server may send a Light Config whenever it likes and the client
-- applies each one in full, which is how a policy change lands
-- mid-session. Set flashlight_reach, flashlight_cone, the colour or
-- flashlight_flicker and
-- then call this; without the call the new values only reach clients
-- that negotiate afterwards.
--
-- Which is why the beam lives in globals rather than being passed here:
-- whatever is in them is what every Light Config says, including the
-- one fl_on_ready sends. Exactly teamplay_send_config's bargain.
--
-- It does not touch a player who has a config of their own -- the
-- client only applies the default where there is nothing more specific,
-- and so does flashlight_get_config. Re-beaming those is
-- flashlight_config, one at a time, because that is what asking for
-- them by name meant in the first place.
function flashlight_announce_default()
	announce_default();
end

function flashlight_listen_request(name, fn)
	if (type(name) ~= "string" or type(fn) ~= "function") then
		error("flashlight_listen_request: name and fn required", 2);
	end
	listeners[name] = fn;
end

function flashlight_unlisten_request(name)
	listeners[name] = nil;
end

--============================== BOTS ================================--

-- WHAT THE BOT ENGINE IS TOLD. The engine (bot/, its own process) knows
-- only day, and no flashlight, unless a server says otherwise: with no
-- night script its bots see as they do by day and never reach for a lamp.
-- This is that script. botlink (catalog/libs/botlink) is the way there:
-- botlink_set(key, value) stores a setting and sends it, and sends it
-- again to an engine that attaches late.
--
--   night.sight  "1": turn the engine's night sight rules on
--   night.cone   the flashlight's cone in degrees   (flashlight_cone)
--   night.reach  and its reach in blocks            (flashlight_reach)
--   night.far    how far a bot with night vision sees a lit lamp:
--                night_far, 1.5 x the day's sight range of 128 by default
--   extra.night.tree  how a bot works its lamp, a fragment of the
--                engine's behaviour tree (BOT_TREE below)
--
-- What the engine is NOT told here: whether it is night (it has the
-- world's flag), and whose lamp is lit (it has each player's).
--
-- botlink is optional and may load before or after this, or be reloaded:
-- it is looked at on every tick, and everything is sent again whenever
-- the function answering botlink_set is not the one last sent to -- the
-- way lib_botlink itself notices a library reloaded under it. Between
-- those, only a value that changed is sent, which is how a new
-- flashlight_cone reaches the engine.
getcfg("night_far", 192,
	"How far, in blocks, a bot with night vision sees a lit lamp: one "
		.."and a half times the day's sight range of 128.");

-- THE LAMP BEHAVIOUR, in one place so it can be adjusted: a fragment of
-- the engine's behaviour tree, as its own text (bot/core/bt.h; the words
-- are bot/core/vocab.h's; children indented by one TAB). A weighed
-- choice: the option worth most to the bot is done. By day every score
-- here is 0, so none of it does anything.
local BOT_TREE = [[
pick noise=0
	option none person_on_team x20  # a bot on a person's side lights the way, whatever it is (the owner: "at night bots of the player's team should always turn on their flashlight")
		seq
			if is_night
			do lamp on
	option none night_vision x10    # it sees in the dark: stay dark
		do lamp off
	option none hit_in_dark x10     # shot at while blind: light up
		do lamp on
	option none quiet 25 x5         # nobody seen for 25 s: light up, or the stealthy stay blind for good
		do lamp on
	option none enemy_visible 5 x10 # it shows him a man: kept lit while he is in sight and 5 s after, then out again (the stealthy put out the lamp the quiet lit as soon as it showed them somebody, and fought blind)
		do lamp on
	option stealth night            # the stealthy stay dark and listen
		do lamp off
	option none night x1.2          # anybody else, at night: light up
		do lamp on
]];
-- the comments are for whoever reads this file, not for the link
BOT_TREE = string.gsub(BOT_TREE, "[ \t]*#[^\n]*", "");

local function bot_keys()
	return {
		["night.sight"] = "1",
		["night.cone"] = string.format("%g", tonumber(flashlight_cone) or 90),
		["night.reach"] = string.format("%g", tonumber(flashlight_reach) or 60),
		["night.far"] = string.format("%g", tonumber(night_far) or 192),
		["extra.night.tree"] = BOT_TREE,
	};
end

-- the botlink_set last sent to, and what it was sent
local bots_with, bots_sent = nil, {};

local function bots_sync()
	if (botlink_set == nil) then
		bots_with = nil;
		return;
	end

	local again = bots_with ~= botlink_set;
	if (again) then bots_sent = {}; end

	for k, v in pairs(bot_keys()) do
		if (bots_sent[k] ~= v) then
			bots_sent[k] = v;
			botlink_set(k, v);
		end
	end
	bots_with = botlink_set;
end

-- Taken back: the engine goes back to day bots with no lamp.
local function bots_withdraw()
	if (botlink_set ~= nil) then
		botlink_set("extra.night.tree", "");
		botlink_set("night.sight", "0");
	end
	bots_with, bots_sent = nil, {};
end

--============================= INTAKE ===============================--
-- Server to client only, for both packets: the core would otherwise log
-- every one as "Unknown packet ID" crap (funcs_packetrecv.c:484).
-- Returning 0 hands it to on_sane_packet, whose switch has no default
-- case, so it is dropped there having been dealt with here.
--
-- 0x73 (daytime): there is no form of it a client may send, so anything
-- arriving is swallowed.
--
-- 0x72 (flashlight): Light is the only sub-packet a client may send, see
-- CLIENT_MAY_SEND.
function mod.on_any_packet(pid, data)
	local id = string.byte(data, 1);

	if (id == DAY_PKT) then
		return 0;
	end

	if (id == FL_PKT) then
		local sub = string.byte(data, 2);

		-- one way only, see CLIENT_MAY_SEND
		if (sub == nil or not CLIENT_MAY_SEND[sub]) then
			return 0;
		end

		if (sub == SUB_LIGHT) then
			on_light_request(pid, data);
		end
		return 0;
	end

	return mod.next.on_any_packet(pid, data);
end

--============================= THE HOOKS ============================--
-- Each hook is both halves' job, in turn; nothing in one depends on the
-- order, so it is the order the halves are written in.

-- Daytime: a map change needs no Sky -- "the Time survives Map Start" --
-- but it does repaint the global fog, from the map's own metadata or the
-- `fog` config (map_meta.lua:41-45). That resets the clients the fallback
-- painted, so they are forgotten here and painted again on the next
-- tick, out of the new map's colour.
local function day_finish_map_load()
	for pid in piditer(PID_BROADCAST) do
		painted[pid] = nil;
	end
end

function mod.after.tick()
	day_tick();
	fl_tick();
	bots_sync();
end

-- Flashlight's half: every light off, every config kept.
function mod.after.finish_map_load()
	day_finish_map_load();
	fl_finish_map_load();
end

--============================ LIFECYCLE =============================--

-- Daytime: registering does not re-announce -- negotiation happens once
-- per connection -- but on a reload lib_ext runs the ready callback again
-- for every client that agreed with the last copy, which is what gets a
-- Sky to them from this one.
--
-- Flashlight: negotiation happens once per connection, so a hot load
-- does not re-run it: lib_ext keeps the agreements, and runs the ready
-- callback again for every client that had agreed to the extension once
-- it re-registers.
--
-- Which also repairs the state across a hot load, in the one direction
-- that can be repaired: the new copy's tables are empty, so every light
-- is off here and the bitmap it sends says so, and every client is put
-- back in step with it. A light that was on before the reload goes out,
-- which is the right way round -- the alternative is a light nothing on
-- the server knows how to switch off.
function mod.on_load()
	if (ext_register == nil) then
		error("lib_night needs lib_ext loaded first "
			.."(installing the night script pulls it in: "
			.."lsdctl install night)", 0);
	end

	ext_register("lib_night", DAY_EXT_ID, DAY_EXT_VERSION, day_on_ready,
		"Daytime and Weather");

	-- And nothing to hand out for the flashlight. Everybody already in
	-- the game is covered by the default config the ready callback
	-- sends them, and giving them a config of their own instead -- which
	-- this did before the default id existed -- would be worse than
	-- redundant: a per-player config overrides the default, so it would
	-- pin every player present at load time to the beam of that moment
	-- and leave later flashlight_announce_default calls unable to move
	-- them.
	ext_register("lib_night", FL_EXT_ID, FL_EXT_VERSION, fl_on_ready,
		"Flashlight");

	bots_sync();
end

-- Everything this module put in the global table, taken back out again.
--
-- Unloading a module does not undo its globals -- the functions keep
-- working, closed over the state of a module nothing is calling any
-- more -- and consumers test these names ("is flashlight_set nil?") to
-- find out whether the thing is available at all. Left behind, they
-- answer yes forever and every such guard becomes dead code.
--
-- The list is exhaustive on purpose: a name added to an API above and
-- forgotten here outlives its own module, and goes on answering for it.
local EXPORTS = {
	-- daytime
	"daytime_supported", "daytime_is_night", "daytime_daylight",
	"daytime_set_night", "daytime_announce",
	-- flashlight
	"flashlight_supported",
	"flashlight_get", "flashlight_set",
	"flashlight_get_config", "flashlight_config",
	"flashlight_get_default", "flashlight_announce_default",
	"flashlight_private", "flashlight_get_private",
	"flashlight_view", "flashlight_get_view",
	"flashlight_listen_request", "flashlight_unlisten_request",
};

-- Flashlight: every light out on the way down, while there is still
-- something that knows how to say so. Lights are the one piece of the
-- extension a client cannot be talked out of on its own: a config is
-- only ever replaced and a bitmap is only ever re-sent, but a light
-- stays lit until a Light says otherwise, and after this returns there
-- is nothing left to send one. So the first thing this does is turn them
-- off.
--
-- Daytime: the clients the fallback painted are put back to the server's
-- own sky, which it can do exactly because it never touched the global:
-- get_fog still holds whatever map_meta last set, so there is a right
-- answer to return them to rather than a guess.
--
-- Bots: the engine is told to forget the night.
function mod.on_unload()
	for i in piditer(PID_BROADCAST) do
		if (lit[i]) then
			flashlight_set(i, false);
		end
	end

	local fog = get_fog();

	if (fog ~= nil) then
		for pid in (people_in or piditer)(PID_BROADCAST) do
			if (painted[pid] ~= nil) then
				send_fog(pid, fog);
			end
		end
	end

	if (ext_unregister ~= nil) then
		ext_unregister(DAY_EXT_ID);
		ext_unregister(FL_EXT_ID);
	end

	listeners = {};
	bots_withdraw();

	for _,name in ipairs(EXPORTS) do
		_G[name] = nil;
	end
end

return mod;
