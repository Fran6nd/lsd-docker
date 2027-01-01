# The catalog

| category | class | what | examples |
|---|---|---|---|
| gamemodes | `Gamemode` | exactly one runs; every one runs the map's layout (map_layout) | tdm, parkour, range, ctf, bots, bots_rewards, onectf, arena, babel, ffa, hostage, zombie_basic, zombie_sanctuary, kraken, editor |
| extensions | `Extension` | protocol extensions; the setup also asks what a client lacking one costs | every extension in the [AoS protocol registry](https://github.com/zerospades/aosprotocol): player_properties, damage_markers, teamplay, pie_menu, command_completion, night (daytime and flashlight), edit_mode, teams_and_scores, player_limit, message_types, kick_reason (UTF-8 chat is built into LSd); plus silent_player |
| effects/player | `PlayerEffect` | change what a player's own actions do, or what happens around them when triggered; meant to be required by gamemodes, or forced on in setup | railgun, grenade_shotgun, pinning_smg, area_heal, area_hurt, medkit, nightvision, rocket, missile, grenade_launcher, airstrike, ammo_box, area_supply |
| effects/world | `WorldEffect` | change the map or the match for everybody; same | the_fall |
| bots | `Bot` | server-side players | guards, battle_bots |
| tools | `Tool` | everything else | votekick, vote_map, vote_peace, map_bans, tips, rewards, inventory, esp_demo, headless, time_limit, ... |
| demos | `Demo` | set a server up to show something off, not to run for good | demo_reward (every reward free and unlimited) |
| libs | `Library` | what the others need; installed with them, not listed | ext, ext_policy, bot, shot_detect, player_effect, map_layout, block_filter, stairs, walk, sanctuary, callouts, blast, babel_protect, ask_player, vote, team_lock, horde, resupply |

A player effect forced on in setup is everybody's (`<id>_everyone = true`).
A gamemode can hand one out instead, per player, for a time, until death
or until the map changes, replacing or stacking:

```lua
local rail = PlayerEffect.get("railgun")
rail.everyone = false
rail:give(pid, {secs = 30})                    -- replaces what they had
rail:give(pid, {minutes = 2, stack = true})    -- on top of it
rail:give(pid, {death = true})                 -- until they die
rail:give(pid, {map = true})                   -- until the map changes
rail:take(pid)
```

Some effects are set off rather than worn: `area_heal` heals a
player and the teammates around them, `area_supply` restocks them, `area_hurt` damages the enemies around them
(the kill is theirs), `medkit` gives a player health back. A gamemode
triggers them when it decides, with its own radius and amount or the
settings':

```lua
PlayerEffect.get("area_heal"):trigger(pid, {radius = 10, amount = 30})
PlayerEffect.get("area_hurt"):trigger(pid, {radius = 6, amount = 40})
PlayerEffect.get("medkit"):trigger(pid, {free = true})
```

Heals are dealt as negative damage from the healer, so a player with the
Damage Markers extension sees them float over each one healed, as damage
floats over each one hit. On its own -- forced on, no gamemode -- such
an effect fires by itself every `<id>_every` seconds for each player who
has it: `area_heal_every = 2` and `area_hurt_every = 2` by default;
`medkit` stays on `/m` (`medkit_every = 0`). A gamemode driving them
itself sets `<id>_every = 0`.

`nightvision` lets a player who has it light a wide green beam with the F
key that only their own client draws: every other client is told the
beam is dark, so neither the light nor its glare gives them away. The
flashlight (part of `night`) draws it, so install that too. Players without
night vision keep the ordinary flashlight, unless `nightvision_only`. While
it is on, the flashlights of the others are drawn for its wearer in green
and `nightvision_gain` (10) times brighter -- as far as the Flashlight
extension can say it: it has no brightness, so the gain goes to the beam's
reach, up to 255 blocks, and brings a dim colour up to full. A
gamemode can switch it for them with
`PlayerEffect.get("nightvision"):trigger(pid, {on = true})`.

## Extensions: what a client without one costs

Each extension has a policy (`ext_policy` in the settings, asked by its
setup): **applied** -- used by clients that have it, nobody else is
told; **recommended** -- a client without it is told what it misses;
**required** -- a client without it is outdated: it watches from
spectator and is told, in chat every 15 seconds, that its client is
outdated, what it lacks and to install ZeroSpades. A new server turns
nobody away but a client that cannot hold more than 32 players (or,
on a map a script gave more than two teams, one that knows two):

| extension | without it | default |
|---|---|---|
| player_properties, damage_markers, pie_menu, command_completion, night's Flashlight, kick_reason, message_types, silent_player, edit_mode, teamplay | something cosmetic, or a plain fallback | applied |
| night's Daytime and Weather | at night, a black fog instead of real darkness | applied by day, recommended at night |
| player_limit | see below | required above 32 seats (the default is 255), applied at 32 or fewer |
| teams_and_scores | the base protocol's two-team scoreboard, with the scores its own packets carry; see [below](#teams-and-scores) | applied; required, whatever the setting, while the map has more than two teams or none (SOLO) |

**255 players** (`player_limit_max`, 255 by default: ids 0 to 254,
people and bots together). Bots never keep a person out: a person who
connects when every seat is taken gets a bot's seat (one of the bot
engine's first), and the bot comes back when a seat is free again;
`engine_bots` asked for more than fits makes what fits and says so in
the log. A client with Player Limit (ZeroSpades) plays whatever its id.
A client without it holds 32 players, so above 32 seats it is outdated,
whatever `ext_policy` says: it watches from spectator, is told to
update, and is sent nothing that names another player -- no world
update, no other player's chat, kill or block -- only the map, itself
(as player 1 when its own id is 32 or more), and system chat. It sees
an empty map and the notice; it cannot be crashed by an id it cannot
hold. A client too old to answer the handshake waits up to 10 seconds
(`ext_policy_grace`, counted from when the server sends the map, so
the download is in it) before it is shown anything.

Lower `player_limit_max` to 32 or fewer and every client plays: set
Player Limit's policy back to applied as well (`lsdctl setup`, or
192: "applied" in `ext_policy`). Withholding the extension (192:
"disabled") also seats 32. Servers set up when 32 (or 254) was the
default move to 255 by themselves, with Player Limit required; a number
you chose is kept.

That path is one, for every extension a client cannot be shown the game
without: an extension says so with a *floor* of "required"
(`ext_register`'s last argument), `lib_ext_policy` holds such a client
in spectator and tells it, and `lib_player_limit` sends it nothing that
names another player. Player Limit has such a floor above 32 seats,
Teams and Scores on a map of more than two teams, or of none (SOLO).

## Teams and Scores

`teams_and_scores` (extension 0x37, `lib_teams_and_scores`) tells a
client that speaks it how many teams the scoreboard lists, the teams'
colours and names, every player's and team's score as the server holds
it, and the score that wins. Out of the box it changes nothing about
the game: the base two teams, both listed, the server's own scores
(`get_score`, `get_team_score`, `get_max_score`), read once a tick and
sent when they change. A gamemode says the rest. Teams count as in
LSd's Lua: 1 and 2 are the base two.

```lua
teams_scoreboard(1)      -- the scoreboard lists team 1 only; team 2 is unlisted:
                         -- drawn, in the kill feed, off the scoreboard, no join or leave message
teams_solo()             -- no teams: one list, everybody for themselves (put everybody on team 1)
teams_scoreboard(nil)    -- the default again
teams_define(1, nil, "The Survivors of the North")   -- a name past State Data's 9 bytes, or a colour
teams_define(3, {r = 255, g = 0, b = 0}, "Red")      -- a team past the base two (see below)
scores_set_team(1, 12)   -- a script's own score for a team, a player (scores_set_player(pid, n)),
scores_set_target(0)     -- and the score that wins (0: none); nil gives it back to the server
teams_of_map()           -- listed, unlisted, total: the map in play
teams_may_join(2)        -- may a person ask for this team (see below)
teams_place(pid, 2)      -- a script putting somebody on a team, whatever the scoreboard lists
teams_define_shown(3, {r = 128, g = 128, b = 128}, "Shot")   -- a team only clients with the extension are shown (colour 1 or 2: that team's)
teams_show(pid, 3)       -- present a player on it to them (nil: his own team again); teams_shown(pid)
```

**Teams are fixed for a map.** What `teams_scoreboard` and
`teams_define` ask for is the next map's: a gamemode asks from its
`on_load` (before the first map) or its `finish_map_load` hook, and the
map in play keeps the teams it started with. A script's scores are
dropped at a map load, as the client drops them; the target stays.
Player Properties carries the same player score, so the two never
disagree.

**More than two teams.** LSd's core has two teams and seats nobody on
another: `teams_define(3, ...)` puts a third team in what clients are
told, with a colour, a name and a score a script sets, but no player or
bot can be put on it. It also makes the map one of more than two teams,
on which a client without the extension is outdated, whatever
`ext_policy` says: spectator, told to update, sent nothing about
another player -- the same one path as above. SOLO (`teams_solo()`) is
the same: a client without the extension would draw everybody as one
team of friends. With one listed team and an unlisted one, or the base
two, every client plays, and the extension stays at its policy,
applied. Above 32 seats `lib_player_limit` splits a broadcast only for
the clients some floor asks something of right now: on a map of two
teams a client that lacks this extension costs nothing.

**Who joins which team.** A person joins a listed team (in SOLO, team
1), or the spectators: one who asks for another -- at the join or by a
team change, with the extension or without -- is put on team 1 instead,
with the gun asked for, and nothing is said (a mode that has a reason
says it: `team_lock(2, message)`, as the horde and the range do). The
unlisted team is the server's to fill: a bot joins the team it was made
on, and a script that puts a person there says so with
`teams_place(pid, team [, gun])`. With the extension withheld
(`ext_policy` disabled) there is no such rule.

**A team only shown.** `teams_define_shown(3, color, name)` is a third
team that exists on the wire alone, for the clients with the extension:
the others are shown the map as the two teams it is played with, so it
asks nothing of them (no floor). `teams_show(pid, 3)` presents a player
on it: the Existing Player and Create Player the core sends of him say
team 3 to a client with the extension and his real team to the others.
The server itself still has him on his own team (hits, team chat, the
team's score). A client that already has him on another team -- it
agreed to the extension after it was told of him, or `teams_show` was
called while he stood there -- is given him on the new one as part of
his next teleport (`set_position`, `bot_teleport`): a Create Player at
the place he is teleported to, then his tool and keys, with no kill, no
kill feed line and no message; until then it keeps what it had. There
is no respawn of this module's making.

**Reloaded, or offered again, in the middle of a map.** The map keeps
its teams (they are fixed for it), and a client that agreed before is
sent the Teams packet and every score there is, the zeros too: it may
hold scores from before that this copy never sent.

The horde, the kraken and the shooting range use it: see
[The horde](#the-horde), [Kraken](#kraken) and [Range](#range).

## Babel

Upstream's tower game, made fair. You cannot build in the enemy's
tower area or remove blocks from your own (upstream's `babel_protect`),
and dashed lines in each team's colour are painted on the ground
around each area. Every player spawns holding their team's colour. For
Teamplay clients, an enemy who stands in your tower area or your spawn
and hardly moves (less than `babel_camp_move` blocks) for
`babel_camp_secs` (20 s) or `babel_spawn_secs` (15 s) is outlined for
your team -- "Camping by your tower", "In your spawn" -- until they
move, leave, die or disconnect. `babel_camp_marks = False` turns the
marks off.

At most one engine bot in five carries a shotgun here (the mode says
`gamemode_shotguns = 20`; the setting `engine_bots_shotguns` is over it).

Bots build stairs up to the platform. `babel_stairs` says which:
`random` (the default: each one straight or a corridor walled on both
sides), or the kinds preferred, first to last, of `straight`,
`corridor` and `spiral`. A stair starts where the team can walk to from
its tent. Where a roof, a tree or a rock is in the way of every straight
run, the bots build a spiral: a ring of steps round a pillar, 3 by 3,
right under the platform's edge.

## Parkour

One team, nobody to shoot: a course of gaps, steps, beams and stepping
stones over water that kills, from a start platform to the tent at the
end. The clock starts when a runner leaves the start platform and stops
at the tent; the time is told, each runner's best is kept, the record
is announced, and the runner is put back at the start. `/best` lists the
best times (kept by name while the server runs, through every map
restart; not through a restart of the server). There is no score and no
end. Whoever dies is back at once at the last checkpoint reached (the
yellow platforms), the clock still running; nobody builds or digs.

The course is generated (`catalog/core/parkour_map.lua`, from a seed)
when the mode is chosen, and is the only map in rotation: `lsdctl
gamemode parkour`, or `lsdctl play parkour random 10` for a casual game
with ten bots. `lsdctl map course [seed]` generates another, and
`lsdctl bots <n>` sets how many bots run it. Every obstacle is within
what the bot engine's bots can do (`bot/trees/parkour.bt`: "go to our
base"), so they run it too. A map of your own can be a course: its
`.txt` names the places, as the generated one does (`'parkour_start'`,
`'parkour_tent'`, `'parkour_checkpoints'`, and `'water_damage'` for the
water to kill).

## Range

A shooting range: one team against targets, every target down
as fast as you can. One block is one metre. The map is generated
(`catalog/core/range_map.lua`, from a seed) when the mode is chosen and
is the only one in rotation: `lsdctl gamemode range`, or `lsdctl play
range`; `lsdctl map course [seed]` generates another.

- **The static range**: five lanes side by side, each between walls 3
  high, a white line across every 5 m and an orange one every 10 (the
  walls' tops too), the lane's number on the backstop. Each lane has the
  same eight targets: at 5, 10, 15, 25, 35 and 50 m, standing or
  crouched, some on red plinths; one on a rail at 20 m, going back and
  forth across the lane at 2.5 m a second; one that blinks between 30, 40
  and 45 m every 1.5 s. Step into a lane's firing position (the bay at the
  line): the lane is yours, the clock starts 3 s later and stops when all
  eight are hit. Stepping out of the bay before the end voids the run;
  out and back in is another. Several lanes at once, one person a lane.
- **The IPSC course**, one shooter at a time: a hall and three rooms
  behind walls 5 high, each wall with a door and a port (a window at eye
  height), yellow shooting positions, ten targets (one on a rail) and
  four no-shoots: men of your own colour standing among the targets,
  behind one or beside one, by the doors. `/ipsc` joins the queue (and
  leaves it), as does stepping onto the orange waiting area by the door;
  the first in the queue is put in the green start box, behind the start
  wall, when the course is free. The wall comes down -- the server takes
  its supports away and the rest falls, as every client sees -- once the
  course is ready (every target standing in its place, nobody else
  inside, 3 s given to the shooter), and the clock starts then. A target
  hit goes down (it flips, below) and stays down; the clock stops in the blue end box once
  every target is down (in the end box with targets standing you are
  told how many, and the clock runs on). Each hit on a no-shoot costs 10
  s (`range_noshoot_penalty`), told at once ("No-shoot hit: +10 s") and
  in the final time ("12.50 s + 10 s penalty = 22.50 s"); a no-shoot
  never goes down. Dying, leaving the course, leaving the server or 120 s
  from the wall's fall abandons the run. However a run ends, the course
  is made ready at once -- every target flipped back where it was, the
  wall built again -- and the next one goes in. Anybody else who gets in
  is sent to the waiting area, and so joins the queue.

A hit is a bullet (body or head; not a spade or a grenade), counted once
a run, for the run the target is part of. Times are told, each person's
best is kept on two boards (static, IPSC; penalties included) and a
record announced; `/best` lists them (kept by name through map restarts,
not a restart of the server; another range starts them over). Health and
ammunition are made full at the start and end of every run; the tent on
the plaza restocks too. Nobody builds or digs, and nothing breaks the
start wall (an edit refused is put back on the client; grenades make no
craters). The range gives no rewards: the mode tells lib_rewards so
(`gamemode_rewards = false`) while it is loaded; `rewards_enabled` is
left as you set it.

The targets are lib_bot bots (54 of them: 8 a lane, 10 on the course on
the other team, 4 no-shoots on yours), not the bot engine's: no tree, no
`lsdctl bots`, nothing asked of botd -- and `engine_bots`, where it is
installed, adds none (`gamemode_bots = false`, as for the rewards). They never move of themselves.
**Nothing on the range is ever killed.** What a hit does is each target's
kind, in the map's data, and it is a *flip*: the target is moved into the
map's **holding cell** and a **stand-in**, a bot of the shooter's own team
(team 1), stands in its exact place, pose (standing or crouched) and
facing, following its motion if it is on a rail or blinks. The shooter
sees the target change colour, nothing more; flipping back is the same
swap the other way. On a client with
[Teams and Scores](#teams-and-scores) the colour is **grey**: every
stand-in is presented there on a third team, "Shot", that only such a
client is told of (`teams_define_shown`, `teams_show`), so a shot target
turns grey and has its own colour again when it flips back; a no-shoot
is presented on a fourth, "No-shoot", of the shooters' colour and off
the scoreboard, so that such a client has no bot on its own team; and the
scoreboard lists the shooters only (`teams_scoreboard(1)`), the targets'
team and the grey one unlisted, with no score to reach. A client without
it sees the stand-in in the shooters' colour and both teams on its
scoreboard, as ever, and is kept from nothing: `teams_and_scores` comes
with the mode (on a server set up before, by the next start after an
update, `lsdctl init`) and stays applied, never required. A lane's plate flips for `range_flip_secs` seconds
(5) on every bullet: the first counts for the run (once), and a plate
shot again after it has flipped back flips again, as feedback, without
counting again (a plate that is flipped has the stand-in in its place:
shots at it count for nothing, so a run is complete when every plate
has been hit once, whether or not the first have flipped back by then).
A course target (popper) flips when the run's shooter hits it and stays
flipped until the course is made ready for the next run; hit by anyone
else, or with no run, it does nothing. A no-shoot never flips: its hit
costs the penalty. A stand-in is not a target and not a no-shoot: a hit
on it counts for nothing, costs nothing, does nothing, and it never
shoots (no think, a spade). Every hit stops in the mode's damage hook,
and the shooter is shown what it was worth through Damage Markers
(installed with the mode), as for a man. Silent Player clients leave all
of them out of the score, the roster and the kill feed.

The seats: 54 targets and **one stand-in for each of the 50 that can flip**
(40 plates, 10 poppers): 104 of the 255. A shared pool could not be
smaller in the worst case, which is all of them flipped at once (eight
plates a lane can be hit within 5 s at a rifle's pace, five lanes at
once, and a whole course down), and it would need a rule for running
dry; with one each there is none. On a server with fewer seats a person
still always gets in (a target gives way and comes back when a seat is
free); a target whose stand-in is missing does not flip: the hit counts
and shows its marker, and the log says "no stand-in for ..." -- nothing
more.

The holding cell is part of the map, in the data (`'range_cell'`, a box
like the others): a closed room 3 x 3 and 3 high cut into the solid
mass west of the lanes, with no door and no port, walls and roof of
solid voxels; the map test floods it from inside (sealed) and checks
that no lane, firing position or the spawn has a line of sight into it.

A map of your own can be a range: its `.txt` names the spawn, the lanes'
bays, the course's area, boxes and start wall, the holding cell, and the
targets (`'range_version'`, `'range_spawn'`, `'range_lanes'`,
`'range_ipsc'`, `'range_ipsc_start'`, `'range_ipsc_end'`,
`'range_ipsc_wait'`, `'range_ipsc_wall'`, `'range_cell'`,
`'range_targets'`; the format is in `range_map.lua`). A range generated
before the holding cell (version 3) is refused, the log says so:
`lsdctl map course` generates a new one.

## Zombie basic

People against waves of bots with spades, and nothing else to it: no
sanctuary, no crate, no safe place. `lsdctl gamemode zombie_basic`,
`zombie_basic` in the quick setup, or `lsdctl play zombie_basic random 30
night`. What the zombies are and do, the clock of the waves, the night, the
teams and the points are [the horde](#the-horde)'s.

The survivors spawn at their tent and restock there, as in ctf. **A wave** is
so many zombies and no more: `zombie_basic_wave_size` (15) in the first and
`zombie_basic_wave_growth` (10) more in each, a tenth more for each survivor
beyond the first, twice as many at most. It has no clock; how many are left is
told every minute, and to who joins. **Won**, when they are all dead: the dead
survivors are back, and after the break the next one comes. **The end**: the
last of `zombie_basic_waves` (10) won, the survivors win; all of them dead at
once in a wave, the zombies do. The points decide nothing.

A zombie stuck in a hole or on an island nobody goes to does not keep a wave
open: when none has died or come within reach of a survivor for 45 s (120 s
with four left or more), those there are appear somewhere else.

`zombie_basic_waves = 0` is the classic game: `zombie_zombies` zombies kept
alive for `zombie_basic_minutes` (10); the score is told every minute, and the
higher one wins at the end, the survivors on a tie. A dead survivor is back
after `zombie_respawn` seconds, and the zombies come back by the core's timing.
Either is taken up as a map begins.

The survivors' bots fight as in tdm. With nobody to go for, the zombies go
looking about the survivors' base.

## Zombie sanctuary

People against a horde: `lsdctl gamemode zombie_sanctuary`, `zombie_sanctuary` in the
quick setup, or `lsdctl play zombie_sanctuary random 30 night` for a casual game
against up to 30 at once in the dark. What the zombies are and do, the
night, the teams and the points are [the horde](#the-horde)'s.

The survivors spawn in one **sanctuary** (the library of that name, [below](#the-sanctuary)). Each **wave** puts a crate out on
the map, and they fetch it through the zombies and bring it home.

- **The sanctuary** is a disc `zombie_sanctuary_size` (16) blocks across,
  where their tent was, at the foot of the map: level 62, just over the
  water and the lowest a player can stand on dry, which nobody digs. As the
  map loads, before anybody is sent it, everything over the disc and
  `zombie_sanctuary_margin` (8) blocks round it is taken away, up to the
  sky, and a way out is cut on each of its four sides, a slope of a block up
  each block out until it meets the land. Where the land is high that is a
  pit, with cliffs between the ways. That ring is **water**, the map's own
  level, all round the sanctuary, and a dry shore two blocks wide at its
  edge. Four **bridges** carry the ways on over it, five blocks wide, with a
  block of air between them and the water: one walks up on them and down
  again, a block, without a jump, and nobody builds or digs on them. They are
  closed: only their ends are there, on the land. A survivor who steps on an
  end opens it, block after block ahead of him, half a second for the whole;
  five seconds after the last survivor has left it, it closes as it came, but
  for what somebody, or a crate, is still on. A zombie opens none, and crosses one
  that is open. One may as well wade, slower than on land, and jumps to get out; so do the
  zombies. A ring of 2 or less is all shore, with no bridge. Nothing hurts a survivor in the disc,
  at whatever height: no zombie, no blast, no fall into it, no water that
  hurts. Every survivor, person or bot, begins every life in it. No zombie
  goes in, or goes for anybody who is in it; one that is in it all the same
  burns, 25 health a second. Nobody but the survivors builds or digs in the
  disc, and nobody at all where the tent stands (so that there is always
  room to spawn) nor in the ring round it. It
  gives nothing by itself: no rounds, no blocks, no health, not at the tent
  either.
- **The water is acid**, all of the map's: green, and
  `zombie_sanctuary_acid` (20) health a second to whoever wades in it, a
  zombie as well. Across the ring is some 75 health, for who jumps out at
  once; five seconds in it is death. A map with a `water_damage` of its own keeps its own figure; 0 is
  plain water. No crate asks for a way through it, and one dropped far out
  in it washes up on the nearest dry land. A map whose dry land ends within
  64 blocks of the sanctuary, and goes on across the water, has harmless
  water, so that its crates can be far; the log says so.
- **The build phase**: `zombie_build_secs` (90) with no zombie at all,
  from the coming of the first person; told as it begins, at 30 s and at
  10 s.
- **The crate** is an intel: shown on the map, picked up by walking over it,
  dropped where its carrier dies (or by `/drop`), and there it stays. Each
  wave puts it on dry land that can be walked to from the sanctuary and
  back, out of every survivor's sight, `zombie_sanctuary_run` blocks (160) from the
  sanctuary and up to 32 more, and `zombie_sanctuary_run_growth` (16) farther each
  wave, as far as the land goes: past what a client draws (128 blocks). Its
  square of the map is told to all.
- **The zombies** of a wave are of two kinds as long as the crate lies. Half
  of them (one more, of an odd number) are its **guards**: they appear
  within 32 blocks of it and keep by it, whoever they know of, until a
  survivor is within 48 blocks of one of them; that one goes for him, and
  back once he is farther. The **others** appear round the survivors and go
  for whoever is out of the sanctuary; with nobody out they wait before one
  of its four ways out after another, on dry land, and do not wade to it. A
  zombie killed is sent again as what it was. Once somebody carries the
  crate they are all after the survivors, and appear round them; where he
  drops it, it is guarded anew. Out of sight and 32 blocks from any survivor
  either way.
- **A wave** lasts until the crate is home, or lost.
- **Won**: the crate is carried into the sanctuary. Everybody is restocked
  and healed, the dead are back.
- **Lost**: `zombie_sanctuary_wave_secs` (240) are up, or no survivor is alive.
  One of `zombie_sanctuary_lives` (3) goes, everybody spawns anew in the
  sanctuary, and the same wave is fought again, its crate somewhere else.
- **Who joins** in a wave is told its number, where the crate is, the seconds
  and the lives left.
- **The end**: the last of `zombie_sanctuary_waves` (10) won, the survivors win;
  no life left, the zombies do. The points decide nothing.

The survivors' bots fetch the crate and go with whoever carries it
(`bot/trees/survivor.bt`). A survivor in the sanctuary is out of the zombies'
reach and nobody to them, until he comes out; by night the crate in his hands
shows him as a flashlight does.

A game begins with a map; on a server the mode is loaded onto while it runs
there is none until the next.

## The sanctuary

The safe place of [Zombie sanctuary](#zombie-sanctuary) is a library,
`sanctuary` (`lib_sanctuary`), for any gamemode that wants one: it knows of no
zombie, wave or crate. A mode says whose it is and who is kept out as it lays
it, from its own `mod.late.before.finish_map_load`:

```lua
local place = sanctuary.lay{safe = 1, shut = 2, size = 16, margin = 8, acid = 20};
```

and takes it back with `sanctuary.lift()` in its `on_unload`. The clearing,
the water, the bridges and the ways out, who spawns, builds and is hurt there, and what the
bots are told of it then follow, and so does the opening of the bridges, to
the team that is safe. Who opens one is said in one place, `opens`, and for how
long in one constant, `KEEP_OPEN`. `sanctuary.holds(pos)` and
`sanctuary.clears(pos)` say whether a position is in it or in the clearing;
`sanctuary.burn()`, called once a second, hurts who was kept out and is in it.
`place` has its middle, its radii, whether the water hurts, and the land one
walks to from it. The settings are the mode's, under its own names, and so is
what players are told; the top of `lib_sanctuary.lua` has the whole of it.

## The horde

What every zombie gamemode is made of, once: the library `horde`
(`lib_horde`), which comes with the mode. Its settings are the ones the
modes share, in a section of their own (`lsdctl configure horde` asks them
again); they stay when a server goes from one zombie mode to another. A mode
over it is a table of its own rules (`horde.play(rules)`, described at the
top of `lib_horde.lua`).

**The waves.** `zombie_build_secs` (90) without a zombie from the first
person's coming, then a wave. Ten zombies are alive
at once in the first and three more in each, up to `zombie_zombies`
(20); a dead one is sent again after 3 s. The last wave's are of level
`zombie_level` (10), and each wave before it one less, 1 at least. A
survivor who dies in one is out until its end. After it the zombies drop
dead, and the next wave comes in `zombie_wave_break` seconds (25). Who dies
outside a wave is back after `zombie_respawn` seconds (10). Who joins is
told where the game is: before a wave, when it comes. When the last person
leaves the game is over, and the next one begins with the next to come.

Each setup asks whether it is night (`zombie_night`, off): the
people then have their flashlights, and the zombies need no light. By
night a survivor can hide (`zombie_night_stealth`, on): the zombies know
only who shows himself -- a flashlight lit, a gun firing, or an intel in his hands, and for three
seconds after -- and go and look where he was last known. Night vision is
a light nobody else sees, so it shows nobody, until they shoot. It
asks as well whether the zombies may break blocks (`zombie_dig`, below).
Two teams on ctf's
tents. The people's team (`zombie_survivors_name`, "Survivors") is
people, and `zombie_survivor_bots` bots beside them (0).
The other team is named `zombie_team_name`, "Zombie", and is **bots
only**: a person who asks for it -- the join, a team change, `/switch`,
team_balance, a team held and released -- stays a survivor and is told
why (`lib_team_lock`, the same one rule as the range's targets' team:
`team_lock(team, message)`). Those bots are engine bots of the tree
`bot/trees/zombie.bt`, at the level
`zombie_level` (10); they need the engine (no bot engine, no zombies).

The scoreboard lists the survivors only, on a client with
[Teams and Scores](#teams-and-scores) (ZeroSpades): the horde is an
unlisted team -- drawn, in the kill feed, off the scoreboard, its
zombies coming and going with no join or leave message -- and each
team's points are its score, with no score that wins. There is no setting for it: the library asks
(`teams_scoreboard(1)`), and `teams_and_scores` is installed with it --
on a server set up before, by the next start after an update
(`lsdctl init`). It stays applied, never required: a client without it
plays as ever, both teams on its scoreboard.

A zombie never holds a reward, earned or free (the library answers lib_rewards' `rewards_for`). A zombie holds the spade and nothing else: the server gives it no round
at every spawn, forces the spade whatever tool is asked for, stops its
grenades, and refuses every block it would put. Its tree runs at the
nearest man, seen or not, and hits him: `fight`
with no round in the gun is a chase to arm's length and the spade, so
the engine needs no word of its own for melee.

`zombie_dig` (on by default) lets the zombies dig. It is the owner's
rule that a man out of their reach is not safe: a zombie chases and hits
him as directly as it can (`fight`); a man still out of arm's reach after
6 s, or whom it does not see, is gone to by any way there is, walked or
dug (a stair cut into a cliff: `go_to`); and where there is none, or it
takes long, the horde cuts through what he stands on (`fell`): at the
height where the fewest blocks hold it up, each zombie a block of its
own, until it falls with him on it -- a pillar, a thick tower, a house, a
wall, a deck on legs -- and with whatever zombie is on it. With 20 zombies
he is down within 20 s or so of their setting out
(`bot/tools/hordegames.c` has the table). Off, a tower is safe and the
zombies stand at its foot. Whichever, every edit still goes through
`may_edit_block`: what the map or the mode protects stays protected, and a
zombie builds nothing. What they cannot do: cut through more than 160
blocks at one height (a solid castle: they dig a stair up it), or reach a
man on what is protected.

A zombie does not come from a tent: each time it appears somewhere else
round a living survivor, 32 to 160 blocks from him, on land, where no
survivor sees it whichever way he looks (blocks between them, or past the
fog); in the sanctuary's game half of them round the crate, while it lies. A zombie knows
where every living survivor is (the engine's setting `knows`): it needs no
sight of him to come, walls and the dark do not hide him.

A kill of a
zombie is `zombie_zombie_points` (1) for the survivors' team, a kill of
a survivor `zombie_survivor_points` (5) for the zombies'; a team kill
or a suicide is nothing. Every win goes through
the core's winning capture, then the next map. Peace
(`/votepeace`) stops it as everywhere; destruction goes through the
block filter; `/pingmark` has a pie of its own (zombies, defend, go,
high ground). team_balance is told (`team_balance_max_diff`) that a
horde is not an imbalance, and `engine_bots` (`gamemode_bots = false`)
that the horde is all the bots there are.

## Kraken

One crew of pirates against a kraken the server builds out of blocks:
`lsdctl gamemode kraken`, `kraken` in the quick setup, or `lsdctl play
kraken` for a casual game. A port of kraken_v2 (hompy; thepolm3, lecom,
JohnRambozo, Monstarules; Night-Stalkers 2020, GPLv3). Every person is
on one team (`kraken_pirates_name`, "Pirates"); the other
(`kraken_team_name`, "Kraken") is nobody's, locked by the team lock, and
the mode has no use for bots (`gamemode_bots = false`): the kraken is no
player, and it goes for people only. ctf is underneath for the team and
its tent; the intels are parked in corners and cannot be picked up.

`kraken_start_delay` seconds (20) after the first person is in, the
kraken rises, and the game goes through the original's phases:

- **Tentacles** grow out of the water toward a pirate, a section at a
  time, blasting what land is in their way. A tip that touches a pirate
  grabs him (40 damage) and carries him back down, to be killed at the
  water. A tentacle is hurt by breaking its blocks -- a gun, a spade's
  single dig, a grenade -- and what counts is blocks broken **close
  together**: each is weighed against those broken before it (1 within
  a block, 1/distance further), and past the tentacle's toughness (3 to
  10 with the number of pirates) it breaks there and dies. The block
  broken before comes back green: the blood. A spade's three-block dig
  on one is refused. Breaking a tentacle scores 1.
- **The head and its eyes.** The head cannot be broken. An eye is 3 x 3
  blocks; a block of it broken while it is open is a hit, with an
  explosion: it shuts (black, unbreakable) for a while, then opens
  again, and shifts sideways now and then. After its hits it is dead,
  and with every eye dead the kraken dies. Killing it scores 10.
- **Blocks fall from the sky** on the pirates in some phases ("Watch
  yer heads"): 100 damage where one lands, and the ground under it goes.

Normal: 2 tentacles; 4; 3 fast ones; a head with one eye (5 hits) and 3
tentacles round the arena, then 8 that come back; falling blocks; 4
fast tentacles; the large head with two eyes (4 hits each) and 5
tentacles that come back. `kraken_hardcore` has its own table: tougher
(5 to 13) and faster tentacles, falling blocks from the start, eyes of
8 and 6 hits. Between rounds the crew is mended.

A pirate killed **in the water while the head is up** has been eaten: he
is out for `kraken_trapped_secs` (40), then back at the camp. Killed
otherwise he is **down** where he fell: a living matey who walks onto
him has him up on the spot, or `kraken_respawn` seconds (15) do. Every
pirate eaten at once is the game lost. Nobody dies of his own grenade
(it leaves him 1 HP). The water costs `kraken_water_damage` (25) a
second while the head is up, though not for 10 s after a spawn; a map
with a `water_damage` of its own keeps its own. With `kraken_regen`
(on), a pirate above the water slowly gets health back, and rounds for
his gun now and then. Won or lost, the next map comes `kraken_end_delay`
seconds (5) later; a win is the core's winning capture for whoever
killed the kraken.

**The scoreboard**, for a client with [Teams and
Scores](#teams-and-scores) (which comes with the mode; no client is
turned away for lacking it): the pirates are listed alone, their team
score is the damage dealt to the kraken and the score to reach is its
whole health (52; 72 in hardcore). The original showed that with a
territory moved in front of each player, which is not ported. A
pirate's own points (1 a tentacle, 10 the kraken) are shown where the
extension is; another client sees the 10 of the winning capture only.

**The maps.** The mode was made for four maps, which are not shipped
but linked ([hosting.dgd.cx](https://hosting.dgd.cx/map-search), in
`kraken_maps.lua` beside the mode). The quick setup and `lsdctl play
kraken` offer them at the map question (the default, `own`: all four
as the rotation, or one of them for `play`); `lsdctl gamemode kraken`
names them, and `lsdctl map own` fetches them and makes them the
rotation. If none can be downloaded, a random map is played instead,
and said.

| map | link | where the kraken rises |
|---|---|---|
| skullisland | [`hosting.dgd.cx:skullisland`](https://hosting.dgd.cx/map-search?map=skullisland) | (256, 128), as its script had it; the crew appears in its spawn, and the island is the arena |
| Abordage | [`hosting.dgd.cx:Abordage`](https://hosting.dgd.cx/map-search?map=Abordage) | (274, 140); the crew appears at its two spawn points |
| yarr | [`hosting.dgd.cx:yarr`](https://hosting.dgd.cx/map-search?map=yarr) | (320, 64); it named no spawn, so the camp is pitched on land in front of the kraken |
| heirkraken | [`hosting.dgd.cx:heirkraken`](https://hosting.dgd.cx/map-search?map=heirkraken) | (300, 110); the crew appears on its two spawn strips |

Each of those maps told a story of its own in the original (a chest to
open, an orb, a crown, a ruby, a second kraken elsewhere): none of that
is ported, only where the first kraken rises and where the crew
appears. The second, harder kraken is `kraken_hardcore`.

**Any other map** works too: the mode finds the place. It looks round
the pirates' tent, 48 to 128 blocks away, for the spot with the most
open water around it, and puts the kraken there, looking at the tent.
A map with no water at all still has its kraken, 64 blocks from the
tent toward the middle of the map: the tentacles come up through the
ground. `kraken_x` and `kraken_y` say where the head rises instead.
`kraken_arena` (32) is how far round the camp the "arena" tentacles
rise on a map that names none.

Everything the kraken builds or takes goes through one queue,
`kraken_block_budget` blocks a tick (12): eight tentacles and a head
are a steady stream of packets, never one long tick. `kraken_fast` cuts
the pauses between phases to a second (the original's FAST_RUN, for
trying things out). Not ported: the original's admin commands, its
day cycle, the fake player "a tentacle" (a tentacle's kill has no kill
feed line) and its changed weapons (the shotgun as a cannon): the stock
guns break blocks, which is all a tentacle or an eye needs. `/pingmark`
has a pie of its own (tentacle, shoot here, matey down, go).

## Bots: day and night

`bots` is team deathmatch against and alongside guard bots (6 a side
by default), through a day that turns to night and back:
`bots_day_secs` (240) of day, `bots_night_secs` (180) of night. At
nightfall everyone is told to light their flashlight, and the guards
light theirs; at dawn they put them out. Scoring is tdm's
(`tdm_kills`). `lsdctl play bots` plays it in one line.

`bots_rewards` is the same game with every reward free and unlimited
(`demo_reward`): rockets, missiles, airstrikes, as often as you like.
`lsdctl play bots_rewards`, or `bots_rewards` in the quick setup.

## Rewards

On by default, in every gamemode. Every `rewards_kills` kills (5) earn a
reward, an intel capture `rewards_capture` (3), and killing the enemy who
carries your intel `rewards_return` (2): each one of the list below at
random, the costlier the rarer, put in the player's
[inventory](#inventory) -- as many as are earned (`rewards_max`, when not 0, is the most held). It is used from there: `/inv`, the
Inventory pie, or `/reward <name>`. One that cannot be used right now (a
medkit at full health, night vision by day) is kept.

A capture is the rewards of whoever made it, unless the gamemode says
otherwise: in hostage a rescue is the man's who walked the hostage home
(the hostage scores it) and an execution is nobody's; tdm's winning
capture is nobody's.

| reward | cost (rarity) | |
|---|---|---|
| Railgun | 1 | 30 s, or until death |
| Rocket | 1 | fired at once where you aim: a streak of blocks that blows a crater; one-shots a direct hit and anyone within 2 blocks |
| Missile | 2 | a top-attack missile, like a Javelin: it pops up, cruises above, and dives onto what your crosshair is on, following your aim live |
| Grenade launcher | 1 | a burst of six real grenades, one every 0.4 s, each lobbed to land and explode on the point you are aiming at when it leaves (out to 128 blocks), or on whatever it hits first |
| Airstrike | 2 | where you aim: everyone is warned (across the screen near the target), then five bombs fall in a line, each one-shotting within 5 blocks |
| Medkit | 1 | |
| Ammo box | 1 | a full resupply on the spot |
| Area heal | 1 | 20 s: you and the teammates within 8 blocks get 5 health back every 2 s |
| Area supply | 1 | 20 s: you and the teammates within 8 blocks get ammunition, blocks and grenades back every 5 s |
| Night vision | 1 | at night only; given only at night, earned or free |

The list is the `rewards_menu` setting, and only installed effects are
offered (rewards installs the nine with it). With `rewards_exclusive`
(the default) an effect on the menu is held only by whoever earned it,
even if it is otherwise on for everybody.

Three ways to run it, which `play` and the quick setup ask: **on**
(earned), **off** (`rewards_enabled = False`: nothing is earned and the
effects stay nobody's) and **infinite** (`rewards_free = True`: every
reward, unlimited, for everybody).

Bots earn and hold rewards like anybody, and each reward says when a bot
should use it: its `bot` entry in `rewards_menu` is a fragment of
behaviour tree in the bot engine's words (a medkit when hurt, an ammo
box when low, a missile at an enemy in sight under open sky...). Any
inventory item can carry one (`inventory_define`'s `bot`), and a
gamemode's tree uses them all with `tree items` (the language of those
trees, and how to write your own for a mode or for one bot:
[bot/TREES.md](https://github.com/Fran6nd/aos-bots/blob/main/TREES.md), section 13: everything a script can
give the bots -- a tree, a fragment, an item's rule, settings, orders,
and facts, places and words of its own naming). Every impact -- rocket, missile, bomb -- also plays a grenade explosion,
the sound and the flash, for every client. Rocket and airstrike are
ordinary effects too, built on the `blast` library: installed alone,
they are everybody's.

## Inventory

What a player holds. An item is a command: a script defines a kind
(`inventory_define(key, {label, command, aim})`) and hands items out
(`inventory_give(pid, key, n)`); using one runs its command as the
player and uses it up, unless the command kept it (`inventory_keep()`).
Players use theirs with `/inv` -- "1) Rocket x3  2) Medkit x1", then
`/inv <number|name>` -- or from the Inventory pie, each wedge labelled
with how many (`x∞` for an unlimited one), an aimed item sent the point
under the crosshair. The rewards are its first items. The Pie Menu
extension comes with it, so the ring is there wherever items are.

## Voting the map on (/va)

On by default. `/va` starts a vote to move on to the next map, and
`/va` again agrees; a majority of the people playing carries it
(`vote_map_ratio`), one player alone at once. On a server whose maps
were picked at random (`play ... random`, the quick setup's random
rotation: `map_web_random`) the next map is a new random one from the
web, from what the map sources list for the game; elsewhere, the
rotation's next. In random mode every map change is one from the web,
the end of a round and the time limit too; the map being played goes
on until the new one is here (only the first map, at start, comes from
the rotation). The server may not run programs (its sandbox), so it
asks the container's entrypoint with a file and loads what comes back,
playing on meanwhile; with nothing in `vote_map_fetch_secs` (60), the
rotation's next.

The vote itself -- the tally, the majority, the timeout -- is the
library `vote` (`lib_vote`), which `/va` and `/votepeace` share
(`/votekick` has a target of its own and is not one of them).

## Voting a peace (/votepeace)

On by default, in every gamemode; a server made before it was given it
once, at its next start (`lsdctl init`), and one whose owner removes it
keeps it removed. `/votepeace` starts a vote as `/va` does
(`vote_peace_ratio`, `vote_peace_timeout`), and a vote that carries
TOGGLES the peace: with none, it begins; at peace, it ends. Everyone is
told; `/peace` says which it is; a player joining at peace is told so,
in their language.

At peace no damage is done by a player or by anything a player did --
bullets, the spade, grenades, rockets, airstrikes, missiles, rail guns,
areas that hurt, a bot's shot -- decided in one place, the last of the
damage chain before the core (a script that answers a hit itself, as the
range's targets do, is not touched). What still counts is the map's own
rule, the fall-type damage: a fall, water that kills, the map's boundary
(so a parkour course stays what it is). Healing works as ever. Without
peace nothing changes. The peace ends with the map.

The bots know: while engine bots play, the server tells the engine
`fact.peace` and the setting `fire=hold`; the shipped trees (tdm, ctf,
default, babel) start no fight and throw no grenade at peace and go on
with the game, and no bot fires a shot (bot/TREES.md).

## Banned maps (map_bans)

On by default, as `/votepeace` is (an older server is given it once, at
its next start). Some maps cannot be played on a server: a water map
whose metadata says the water hurts (`water_damage`) has every spawn in
the water, and everybody dies where they stand until the map changes.

Such a map is found by what happens on it. A spawn is KILLED BY THE MAP
when it is hurt by the environment (water, a fall) within 3 s of
spawning and dead of it within `map_bans_secs` (10). A team with
`map_bans_deaths` (6) such spawns since the map loaded, and nobody who
lived `map_bans_secs` past a spawn, cannot play it: the map is banned,
everybody is told, and the next one is loaded. One survivor clears the
team for that map -- water one can walk out of, a cliff by the spawn, a
parkour fall are not the map killing everyone. Bots count as anybody,
so a server of bots finds it out before a person joins.

A banned map is never loaded again: the rotation, `/va`'s map from the
web and an admin's `/loadmap` all take the rotation's next instead,
and no script hears of the refused one. The list is kept on the data
volume, in `rw/banned_maps` (a line a map: its name, a tab, why). When
every map tried is banned -- a rotation of one, a game on its one
generated map -- the map is loaded all the same, and the log says so.

| Command | |
|---|---|
| `/bannedmaps` | the banned maps, each with why |
| `/banmap [map]` | ban one; with no name the map playing, and move on |
| `/unbanmap <map>` | take one back |

They need the `map_queue` cap, as `/advance` does; from the host,
`lsdctl exec bannedmaps`.

## Tips (tips)

On by default (an older server is given it once, at its next start).
Every `tips_every` seconds (600), give or take a quarter, one line of
`tips` drawn at random is told to everybody, each in their language.
The clock does not run while nobody is on the server.

`tips` comes with three lines: how to host a server like this one
(this project's address), `/help` and `/lang`. An owner's list replaces
them; each line is a text or a language map, as `motd`'s are:

```sh
lsdctl set tips '["Discord: example.org/discord", {"en": "Be kind", "fr": "Soyez gentils"}]'
lsdctl set tips_every 900        # 0: no tips
lsdctl remove tips               # or none at all
```

## Asking a player (ask_player)

A library for scripts, not used by any yet:
`ask_player(pid, question, choices, callback, opts)` with 2 to 6
`{key, label}` choices. The player reads the question and numbered
choices in chat, in their language, and answers with
`/answer <number|key>`; while it is open their pie menu shows only the
question's pie (`pie_menu_override`). One question at a time per
player, later ones queue; the callback gets nil on timeout
(`ask_player_secs`, 30), `ask_player_cancel` or disconnect.

## Callouts

Every gamemode has its own pie of team callouts, ahead of the usual
pies: in babel "Digger!", "Help build", "Rush intel"; in ctf "Intel
stolen", "I have intel"; and so on. Each says its line to the team as
the player's chat, in each teammate's language -- words only, never a
ping. They live in
`catalog/libs/callouts/callouts/<gamemode>.lua`, one small file each.

The same files hold each gamemode's **pings**: the pie menu's Mark pie
(aiming at a block or an enemy) -- in ctf "Intel here", "Build here",
"Sniper"; in babel "Digger here", "Defend the tower". Each wedge sends
Teamplay's own command, `/pingmark %h <reason>`, the reason in the
language of whoever pings, so it is offered only to players whose
client speaks Teamplay and follows its rules (alive, in sight, not too
often). A gamemode with
no pings of its own gets Enemy, Attack, Defend, Need help, Danger and
Go here; ffa has none, having no team.

The **Build pie** (aiming at a block) is pings too, through the same
`/pingmark`: "Build mirador here", "Build bunker here". From a leader --
every person on a team is one -- the bot engine takes it as an order to
the bots of his squad to build that structure there (its English label
is what the engine is told, whatever the pinger's language). A gamemode
that says none of its own gets those two; babel has its own (no
prefabs there); the range and parkour, where nobody builds, have none.

`night` is both the Daytime and Weather and the Flashlight extensions
(one file, `lib_night`), and tells the bot engine how bots see and use a
lamp at night. An entry takes one preset, so night's say both whether it
is day or night and how the beam looks:

| preset | |
|---|---|
| `day` | ordinary daylight, OpenSpades' warm white beam seen by everybody |
| `night` | full darkness, only flashlights light the world, the same beam |
| `night_vision` | night, a green beam only its carrier sees: nobody spots your light |
| `disco` | night, every player's beam a random colour, changing as they play |

Each of the two extensions has its own policy (the setup asks about
both; `--policy` sets both). By night the bots are told how far their
lamp lights (`flashlight_cone`, `flashlight_reach`) and how far night
vision sees a lit lamp (`night_far`, 192 blocks).

The pie menu's slices come from the settings file, or a built-in menu
of pings, quick chat and player commands when it names none:

```
pie_menu = [
	{theme: 'Orders', when: 'block enemy', slices: [
		{text: '/pingmark %h Attack', label: 'Attack'},
		{text: '/pingmark %h Defend', label: {en: 'Defend', fr: 'Défendre'}},
	]},
]
```

The Command Completion extension (`command_completion`, 0x38) tells a
client the `/commands` its player may run now, with their help and what
each takes, so it can complete them as they are typed. Every new server
has it, it has no settings, and it follows by itself: a login adds the
commands it gives and a logout takes them away, a module loaded or
unloaded changes its own, and `/lang` re-sends the help. Where the server
knows what an argument may be, the client is given the list to offer, and
it is the player's own: `/reward` and `/inv` list what he holds, `/answer`
the answers to the question put to him, `/callout` the gamemode's, `/help`
the commands he has, and an admin's `/loadmap`, `/unbanmap`, `/load`,
`/switch` or `/userdel` the maps, banned maps, modules, teams and accounts
there are (up to 200; more, and it is typed). What a player is
told of is what `/help` shows them. How a script says what its command
takes is in [Developing](developing.md#what-a-command-takes).

The Edit Mode extension puts a player in edit mode with
`/editmode [player] [on|off]` (the `editmode` cap). The editor gamemode
does not use it: building there works the same for every client.

## Protected blocks

A gamemode protects blocks in one place: it answers `may_edit_block`, the
one question every edit of the map is asked. Whatever edits blocks -- a
player's spade, build or line; a grenade's crater; a bot's dig; a rocket,
missile, airstrike, grenade launcher, railgun or the Fall; a script's
`/selrm` or bulk destroy -- ends in the engine's `block_action_rm`,
`block_action` or `block_line`, and the Block filter library
(`lib_block_filter`, loaded with every gamemode) asks the question there,
for each block the action would take or build:

```lua
function mod.may_edit_block(who, pos, type)
	if (<pos is mine to guard>) then return false; end
	local below = mod.next.may_edit_block;
	return below == nil or below(who, pos, type);
end
```

`who` is the player the edit is for (a player's own action; a bot's; an
effect's owner) or `nil` for the world's own effects and for scripts;
`pos` is one block; `type` is 0 to build it, 1 to take it. A grenade's 27
blocks and a spade's 3 are asked one by one, and when some are refused the
rest are still taken: a rocket beside babel's platform takes the ground and
leaves the platform. Air is never asked about.

Who an edit is for, when the server makes it under the anonymous player:
`edit_as(who, fn, ...)` (effects do it through `PlayerEffect.break_blocks`,
bots through `bot_dig_block`); without it the edit is a script's. And the
server rebuilding its own structure -- map_layout drawing a door, the range
raising and bringing down its wall -- says so with `server_edit(fn, ...)`,
and is not asked. `tests/catalog_test.lua` refuses an effect or a bot that
breaks blocks any other way.

Who answers today: babel (the platform, never broken; each team's tower
area, not broken by that team nor by the world, and nobody builds in the
other's), map_layout (the cells of a door, an elevator, a reserved volume),
the range (everything, so its start wall stands) and parkour (everything).

A player's client has already done what it asks for (the hole its spade
dug, the block it built) before the server answers, and the filter puts
nothing back. So a gamemode that refuses a player's own edit also answers
it in the `late` chain of `on_block_action` / `on_block_line`, as the range,
parkour and map_layout do: `map_layout.revert_action(pid, pos, type)` and
`map_layout.revert_line(pid, start, stop)` undo it on that client, and the
player is told why. (Upstream babel and babel_protect refuse a player's
spade on the platform and the towers themselves, and put nothing back.)

The cull is not an edit and is not asked: blocks that float after
something under them is taken fall, on every client's own flood too. So a
protected structure held up by blocks that are not protected falls with
them -- babel's platform, held up by the towers, is rebuilt at once by
babel itself, as the server's own work.

## Writing a catalog entry

An entry is a directory, `catalog/<category>/<id>/`:

```
catalog/extensions/night/
├── script.lua           the manifest
└── lib_night.lua        the LSd module(s) it ships
```

The manifest is one call to its category's class, which extends the
abstract `Script` (`catalog/core/catalog.lua`):

```lua
return Extension {
	title = "Flashlight",
	summary = "Server-controlled flashlights.",
	module = "lib_flashlight",       -- or modules = {...}
	ext_id = 0x32,                   -- policy = "applied" or a function of its settings
	requires = {},                   -- other catalog ids (load before it)
	presets = {
		{name = "default", summary = "...", values = {flashlight_red = 255}},
	},
	questions = {                    -- asked by its setup
		{key = "flashlight_blast", type = "boolean", default = false,
			ask = "Grenade blasts shake beams?"},
	},
}
```

An entry that speaks several protocol extensions lists them instead of
`ext_id`/`policy`, each with its own policy and its own question in the
setup (`night` does):

```lua
	exts = {
		{id = 0x33, title = "Daytime and Weather", policy = function(v) ... end},
		{id = 0x32, title = "Flashlight", policy = "applied"},
	},
```

The category decides where the modules load (`phase`), what every entry
of the kind depends on, and what installing means. An entry for an
upstream LSd module sets `upstream = true` and ships no files.

## Sending packets: never loop over the players

A bot is a player in every way a script can ask about, and it has no
client: whatever is sent to it is made, handed through every script's
send hook, and thrown away. A script that walks the players and sends to
each does that for every bot, for every message (a fleet of 230 is 230
times the work for nobody). So, in a catalog script:

- **a message for a group is one send to the group**: `send_chat(PID_BROADCAST, ...)`,
  `send_fog(PID_BROADCAST_TEAM(t), ...)`, `server_msg(...)`,
  `l10n_send_chat(...)`. The core makes the packet once and hands it to
  the peers; lib_l10n (an `xearly` hook) makes a send for each reader's
  language, among the people only.
- **a raw packet for a group** is `broadcast(set, data [, unreliable])`
  (lib_bot): one call into the core, none if no person is in the group.
- **what differs from one recipient to the next** (a view of your own,
  a team colour, a language you work out yourself) is
  `broadcast_each(set, function(pid) ... end)`, or `for pid in
  people_in(set) do ... end`: `piditer(set)` without the bots.
- `piditer(PID_BROADCAST)` is for looking at the players (who is near,
  who is alive), never for sending to them. Where lib_bot may not be
  loaded, `(people_in or piditer)(set)`.
- A hook on a send (`mod.send_chat`, `mod.send_packet`, ...) that has to
  treat each recipient differently walks `people_in(pid)` and passes the
  group on whole when nobody in it needs a different packet (see
  `catalog/overrides/purgatory.lua`).

The core itself sends a bot nothing (patches/lsd 0002): its loops walk
the players that have a client, and what it would send to one bot (its
HP on a hit, a restock, its map) never reaches a script's hook. A send a
script addresses to a bot is dropped by lib_bot's send guard and
counted: `bot_guard_drops()`, and a line in the log once a minute
("N packets addressed to bots were dropped ... first from file:line")
when there were any. It should never fire in normal play: a line there
is a script to fix. `tests/bot_sends_test.lua` runs a minute of a game
with 100 bots and one person through the real hook chain and the
catalog's senders, and fails if any send is made at a bot.

## Your own scripts

A server runs scripts of your own -- new ones, or your version of one
of the image's -- without building an image, from its data volume:

| Where | What | Updates |
|---|---|---|
| `/data/catalog/<category>/<id>/` | a catalog entry of your own: `script.lua` and its module(s), installed with `lsdctl install` like any other | kept |
| `/data/scripts/` | loose Lua modules, copied over everything else at start: a patched copy of any module, by file name | kept |

`lsd update` replaces the image and leaves `/data` alone, so both
survive every update. An entry of yours with the id of one of the
image's replaces it -- updates included -- until you remove yours.

**Seeing them**: `lsd local` lists your entries and loose modules, and
for each whether it is installed, whether the running server has it
loaded, and which of the image's scripts it replaces:

```
Your entries (/data/catalog), kept across updates:
  * hello              Tools            running
  * votekick           Tools            running; replaces the image's votekick
    draft              Tools            not installed

Loose modules (/data/scripts), kept across updates:
    motd.lua                           running; replaces the image's motd.lua
```

**Adding one.** Write the entry on your machine, as described above:

```
hello/
├── script.lua        return Tool {title = "Hello", summary = "Says hello.", module = "hello"}
├── hello.lua         the module
└── locales/fr.po     optional: its translations (see [translations](translations.md))
```

```lua
-- hello.lua
local mod = init_mod();
local cmd = {name = "hello", desc = "Say hello."};
function cmd.func(pid)
	l10n_send_chat(pid, {en = "Hello, %(name)!"}, {name = get_name(pid)});
end
register_command(cmd, mod);
return mod;
```

Copy it into the server's volume, and install it:

```sh
docker exec lsd mkdir -p /data/catalog/tools
docker cp hello lsd:/data/catalog/tools/hello
lsd available tools        # hello  Says hello.  (yours)
lsd install hello          # restarts the server with it
lsd info hello             # source: /data/catalog/tools/hello (yours: updates keep it)
```

Player and world effects go one level deeper, in
`/data/catalog/effects/player/<id>/` and `/data/catalog/effects/world/<id>/`.

**Changing it**: `docker cp` the new version over the old one, then
`lsd restart`. **Removing it**: `lsd remove hello`, then delete the
directory (`docker exec lsd rm -r /data/catalog/tools/hello`).

**Working on scripts often?** Mount a directory of your machine as the
catalog instead of copying, when creating the container:

```sh
docker run -d --name lsd --restart unless-stopped -p 32887:32887/udp \
    -v lsd-data:/data -v "$PWD/my-scripts:/data/catalog" ghcr.io/fran6nd/lsd-docker
```

`my-scripts/` then holds `tools/hello/` and the like, edited in place;
`lsd update` recreates the container with the same mounts.

**Loose modules** in `/data/scripts/` need no manifest: `hello.lua`
there replaces any `hello.lua` the image ships, for every script that
loads it. They load only when something loads them, so they are for
patching, not adding; a new script belongs in `/data/catalog`.
