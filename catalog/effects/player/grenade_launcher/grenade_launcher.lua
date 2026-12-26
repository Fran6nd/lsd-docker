-- grenade_launcher.lua -- A grenade that explodes on impact
-- Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
--
-- trigger(pid, opts) fires a BURST: grenade_launcher_rounds (6) real
-- grenades, one every grenade_launcher_gap (0.4) seconds -- a little
-- faster than a rifle shoots -- each aimed afresh, where the player is
-- looking when it leaves. Dying ends the burst; triggering again while
-- one runs adds its rounds to it.
--
-- Each grenade leaves the player's eye and
-- explodes ON the point under their crosshair (a block, or a player in
-- front of it), out to grenade_launcher_range (128) blocks -- or
-- sooner, the moment it hits something on the way. With nothing under
-- the crosshair in range it flies along the aim and goes off on the
-- first thing it hits. opts.pos (a pie wedge's %h, a bot's point) is
-- the point the FIRST one is aimed at when no player is under the
-- crosshair; the rest follow the aim.
--
-- THE ARC IS SOLVED. A grenade falls: fired straight along the aim at
-- speed 2 it passes six blocks under a point 40 blocks away. So it is
-- not fired along the aim but along the one arc that, at
-- grenade_launcher_speed (a full-strength throw is about 1), comes
-- down on the point: the further the point, the higher it is lobbed.
--
-- THE FUSE IS THE FLIGHT. The client flies a grenade with the very
-- physics the server has (simulate_grenade_physics is pyspades' own,
-- as apoc.lua's get_impact_time uses it), so the flight is run here,
-- ahead of time, tick by tick: the grenade is fused for its first
-- bounce (the block aimed at, or whatever stands in the arc's way), or
-- for the moment it is on a player aimed at. Every client sees it go
-- off there, and the server detonates it there at the same moment.
--
-- It is the engine's grenade, so it is the engine's explosion: the
-- blast, the sound, the damage (the owner's team spared, as for any
-- grenade), and its blocks broken through block_action as the owner --
-- the path every protection already guards (babel's towers included).
--
-- The shooter's own copy of the packet names the anonymous pid: a
-- client takes a grenade from its own stock when it is sent one naming
-- itself, and a launcher shot is not one of theirs (the grenade
-- shotgun does the same).

local launch, burst; -- below

local fx = PlayerEffect {
	name = "grenade_launcher",
	warning = {en = "warning: here grenades are fired from a launcher and explode on impact."},
	tip = {en = "Spicy: a launched grenade goes off the moment it hits -- no bounce, no waiting."},
	-- a grenade's own 3x3x3, where it goes off
	blast = function() return 1; end,
	trigger = function(pid, opts)
		return burst(pid, opts);
	end,
};
local mod = fx.mod;

getcfg("grenade_launcher_speed", 2, "Launch speed; a full-strength throw is about 1.");
getcfg("grenade_launcher_range", 128, "Blocks out to which a launched grenade lands on the point aimed at.");
getcfg("grenade_launcher_rounds", 6, "Grenades in a burst.");
getcfg("grenade_launcher_gap", 0.4, "Seconds between two grenades of a burst; a rifle shoots every 0.5.");
getcfg("grenade_launcher_max_fuse", 5, "Seconds a grenade flies at most before it explodes anyway.");

local STEP = 1/60; -- the client's grenade physics step, as apoc.lua's

local function dist(a, b)
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z;
	return math.sqrt(dx*dx + dy*dy + dz*dz);
end

local function point(t)
	return t ~= nil and tonumber(t.x) ~= nil and tonumber(t.y) ~= nil and tonumber(t.z) ~= nil;
end

-- The velocity that puts a grenade leaving `pos` on `target`, by the
-- physics' own steps: each one adds STEP to the fall, then moves 32
-- blocks a second, so after n of them it has gone
-- 32 STEP (n v + STEP n (n + 1) / 2 down). n is the flight at `speed`
-- in a straight line; solved for v.
local function arc(pos, target, speed)
	local n = math.max(1, math.floor(dist(pos, target) / (32 * speed * STEP) + 0.5));
	local k = 1 / (32 * STEP * n);
	return {
		x = (target.x - pos.x) * k,
		y = (target.y - pos.y) * k,
		z = (target.z - pos.z) * k - STEP * (n + 1) / 2,
	};
end

-- The fuse, by the client's own physics: the first bounce -- or, sooner,
-- the moment the flight is nearest a `target` it can reach without one
-- (a player). Nothing hit: the cap.
local function fuse_for(pos, vel, target)
	local limit = tonumber(grenade_launcher_max_fuse) or 5;
	local t, best_t, best_d = 0, nil, math.huge;
	while (t < limit) do
		local hit;
		pos, vel, hit = simulate_grenade_physics(pos, vel, STEP);
		if (hit) then
			return t;
		end
		t = t + STEP;
		if (target ~= nil) then
			local d = dist(pos, target);
			if (d < best_d) then
				best_d, best_t = d, t;
			elseif (d > best_d + 1) then
				return best_t; -- past it, and going away
			end
		end
	end
	return math.min(t, limit);
end

function launch(pid, opts)
	local eye = get_position(pid);
	local d = get_orientation(pid);
	local speed = tonumber(opts.speed) or grenade_launcher_speed;
	local range = tonumber(grenade_launcher_range) or 128;
	-- a player under the crosshair first: the pie's %h is the client's
	-- point, which only ever lands on a block (as the rocket's)
	local a = blast_aim ~= nil and blast_aim(pid, range) or nil;
	local target = (a ~= nil and a.pid ~= nil) and a or (point(opts.pos) and opts.pos) or a;
	if (target ~= nil and dist(eye, target) > range) then
		target = nil;
	end
	-- a block out from the eye, so it does not start inside the head;
	-- less, aimed at something nearer than that
	local out = (target ~= nil) and math.max(0, math.min(1, dist(eye, target) - 1)) or 1;
	local pos = {x = eye.x + d.x * out, y = eye.y + d.y * out, z = eye.z + d.z * out};
	local vel;
	if (target ~= nil and dist(pos, target) > 0.01) then
		vel = arc(pos, target, speed);
	else
		vel = {x = d.x * speed, y = d.y * speed, z = d.z * speed};
	end
	local fuse = fuse_for({x = pos.x, y = pos.y, z = pos.z}, {x = vel.x, y = vel.y, z = vel.z}, target);

	register_grenade(pid, get_team(pid), pos, vel, fuse);
	send_grenade(PID_BROADCAST_EXCEPT(pid), pos, vel, fuse, pid);
	send_grenade(pid, pos, vel, fuse, get_anon_pid());
	return fuse;
end

-- THE BURST: the first grenade now, the rest from the tick. pid -> the
-- rounds still to go, when the next leaves, and the speed asked for.
local bursts = pid_connected_table();

function burst(pid, opts)
	local rounds = math.max(1, math.floor(tonumber(opts.rounds) or grenade_launcher_rounds));
	local b = bursts[pid];
	if (b ~= nil) then
		b.left = b.left + rounds; -- one already running: it goes on longer
		return 0;
	end
	local fuse = launch(pid, opts);
	if (rounds > 1) then
		bursts[pid] = {left = rounds - 1, speed = opts.speed,
			at = get_time() + grenade_launcher_gap};
	end
	return fuse;
end

function mod.after.tick()
	local now;
	for pid, b in pairs(bursts) do
		if (type(pid) == "number") then
			if (not is_connected(pid) or not is_alive(pid)) then
				bursts[pid] = nil;
			else
				now = now or get_time();
				if (now >= b.at) then
					launch(pid, {speed = b.speed});
					b.left = b.left - 1;
					b.at = b.at + grenade_launcher_gap;
					if (b.left <= 0) then
						bursts[pid] = nil;
					end
				end
			end
		end
	end
end

function mod.after.load_map()
	for pid in pairs(bursts) do
		if (type(pid) == "number") then
			bursts[pid] = nil;
		end
	end
end

return mod;
