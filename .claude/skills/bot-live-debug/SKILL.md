---
name: bot-live-debug
description: Diagnose bots misbehaving on a running server (standing still, not fighting, vanished after a map change, server lag). Use when the owner reports something seen in the demo, before changing any code.
---

# Looking at live bots

Measure first; the cause is rarely where it looks. Everything below is
read-only except where said.

## 1. Is the chain up?

```sh
docker logs <c> 2>&1 | grep -E 'botd:|lib_botlink|vote_map|attempt to|traceback' | tail -30
docker exec <c> sh -c 'ls -la /dev/shm/lsd-botlink /data/rw/botlink-map-*.vxl; ps | grep -c "[b]otd"'
```

Expect `lib_botlink: link up`, `botd: attached`, `botd: map loaded` after
every map, `botd: bots: 0 -> N`, and a `botd: health:` line a minute
(rounds/s should be 60; `drops` 0). `inert` in a lib_botlink line means
the library or header was not found. No `botd: waiting/attached` at all:
the image has no botd (built without `bot/core/engine.c`).

## 2. What are the bots THINKING? (the engine's view)

```sh
docker exec <c> lsdctl bots list                 # every bot: kind, level, health, its tree, what it is doing
docker exec <c> lsdctl bots watch <name|id> --once --plain    # one frame of its tree (no --once: live, in a terminal)
docker exec <c> lsdctl bots watch <id> --once --json          # the snapshot itself (bot/TREES.md section 16): also its facts and script places
```

The frame shows the RUNNING path through the tree the engine really
holds (items and extras included), each pick's timer, and for every
option `score x weight x factor x luck x sticky = worth` with the one
held -- so "why is it doing that" is read, not guessed. `--full` draws
every node. Watching costs the bot nothing it would notice and changes
nothing it decides; it stops by itself when the viewer goes. `bots
list` showing every bot `dead` or `idle` for long is section 1's
business (no map, no link).

To try a different tree on the bots that are playing, without a restart
(a text that does not compile is refused, nothing changes):

```sh
docker exec -i <c> lsdctl bots apply - --bot <name|id> < my.bt     # --team N, --archetype K, --each, --all (the world's)
docker exec <c> lsdctl bots revert --each
```

## 2b. What are the bots doing? (server's view)

`lsdctl exec 'exec <lua>'` runs Lua in the server; `log(...)` comes back.
Useful globals: `bot_is_bot(pid)`, `is_joined`, `is_alive`, `get_position`,
`get_orientation`, `get_velocity`, `get_inputs` (keys held: 1 forward,
2 back, 4 left, 8 right, 16 jump, 32 crouch), `is_wading`, `is_airborne`,
`get_team`, `get_tentloc()`, `botlink_stats()` (actions, ac_refused,
ac_dropped, ev_dropped, errors), `botlink_alive()`, `inventory_count`.

Sample twice, some seconds apart, and compare positions: "alive, keys
down, velocity 0, same place" is a stuck bot (it happened to a whole team
spawned in water on a map with tents in the sea). Record the map
(`docker cp <c>:/data/maps/<name>.vxl <scratchpad>/maps/`) so the case
can be replayed in the simulation.

## 3. Is it the map?

`lsdctl exec 'exec advance_map()'` and sample again. A fault that goes
with the map is navigation (water, banks, a spawn that cannot reach the
enemy); one that stays is the brain or the link.

## 4. Is it the server's clock?

Unsteady updates-per-second is the tick, not the bots: probe tick gaps
with a module on `mod.xearly.before/after.tick` and LuaJIT's
`jit.profile` (see `patches/lsd/0001-steady-tick.patch` for what was
found: sleeps wake late on Docker Desktop).

## 4b. Measure it live, repeatably (and as a person)

`dev/live-bots.sh <gamemode> <map.vxl>` is the live end-to-end check: a
server of its own (container and volume `lsd-live-<pid>`, the first free
port from 32890; built from the working tree, or `IMAGE=lsd-docker:demo`
for what the demo runs), the gamemode (babel, ctf, tdm...) on that map,
`BOTS` (20) a team at `LEVEL` (10), for `MINUTES` (10). It loads
`dev/live/probe.lua` into the server (it counts blocks placed and
captures per team, and walks the map: a column's ground, whether a body
can climb from the ground to a voxel) and samples every bot's running
leaf (`lsdctl bots list`) and place. A SCRIPTED PERSON (`dev/person/`: a
real 0.75 client over ENet, claiming Teamplay and Player Limit) joins
team 1 and, case after case (`CASES`: `<name> <stand x y> <spot x y z>
[structure]`), stands where a case says and sends `/pingmark <spot> Build
<structure> here`, as the pie menu does. It prints the share of each
leaf, idle bot-samples (holding, or not moved over two samples while not
fighting), the longest idle runs, blocks a minute per team, how many of
the blocks the bots built went into a STRUCTURE (a blueprint: a stair,
an order) and how many were LOOSE (a route's own way, a cover) -- the
engine's `edits a minute` log lines --, each case's order as the engine
logged it, and checks: idle <= `IDLE_MAX`, blocks >= `BLOCKS_MIN`, each
order built whole within `CASE_SECS` (a stair also climbable from the
ground to its top and joined to what was pinged), no Lua error or engine
trouble in the log. Everything it saw stays in `OUT` (samples.txt,
server.log, person-<case>.log, climb.txt, structures.txt). Run it before
and after a change to bots, for babel, ctf and tdm, and give the numbers.

Its default CASES are for the map `babel_arena`, in babel and in other
modes (in the demo's map
folder; copy it out with a read-only mount of the volume, never through
the demo's container). The map check is that the rotation holds one map:
the server writes its own copy, never byte for byte the file. For a
before/after, build master into an image of its own (`git archive
<commit> | tar -x -C <dir>`, copy `lsd/` in, the engine of that commit
with `mkdir -p <dir>/bot && git -C bot archive $(git rev-parse <commit>:bot) | tar -x -C <dir>/bot`,
`docker build -t
lsd-docker:<yours>`) and pass `IMAGE=`.

Other cases (another map, another mode): try them first with
`dev/ping-check.sh <gamemode> <map.vxl> "<cases>"` -- a server of its own,
the person at each stand, and what the server answered (teamplay's
ping debug: "refused, wall in the way" / "nothing there" / accepted) and
the order the engine took. A ping at a face the eye cannot see (a top
face from below it) is refused, as is a point at exactly x.50 y.50.

Looking at a map: `bot/tools/vxlcols <map.vxl> tops x0 y0 x1 y1 [step]`
(the first solid z of each column, a grid: where to stand, what to
ping) and `... cols x0 y0 x1 y1` (each column as 64 characters, z 0
first), `... ray ex ey ez px py pz` (the first solid voxel on the line from
an eye to a point). On the running server the probe's `live_cols(x0, y0, x1, y1)`
prints the live map the same way (`COL x y ...`): what was built or dug
since, e.g. why a stair said "built whole" does not climb.

Before a live run, the engine as the image builds it: `dev/alpine-bot.sh`
(Alpine's gcc, `make all tools test` in a throwaway container; targets as
arguments) -- the Mac's clang lets warnings through that stop the image's
build.

The person alone, on any running server (its options in
`dev/person/person.c`'s header):

```sh
dev/person/run.sh <container> --name Tester --team 0 --at 200 243 29 \
    --look 207.78 242.63 2.00 --say "/pingmark 207.78 242.63 2.00 Build stairs here" --stay 60
```

`--team` is the wire's (0 is Lua's team 1); `--at` names the voxel the
feet stand on. A ping lands ON A FACE (x, y or z a whole number): a sim
test that pings a voxel's middle does not test what a client sends.
`map_rotation` is a string (`lsdctl set map_rotation <name>`): a list
there is ignored and the map folder's name order plays instead.

WHAT A CLIENT IS SHOWN. `--watch X1 Y1 Z1 X2 Y2 Z2` has the person keep
its map as a client does -- every BlockAction and BlockLine applied, and
after each destroy the client's own collapse (a mass that no longer
reaches z 62 falls, as OpenSpades and ZeroSpades drop it) -- and print
`DROP n=N ... after type=T at X,Y,Z from=P` for any packet that cost the
box voxels, `WATCH had=N now=M` at the end. `--fire N` draws the gun and
pulls the trigger N times once there, so an effect a shot sets off runs
as a real client sets it off (on a server where the effect is handed
out, give it to the person: `lsdctl exec 'exec PlayerEffect.get("railgun"):give(0)'`).
Babel's platform is `--watch 206 240 1 305 271 1`; a client that loses it
while the server keeps it is a block shown to clients only next to it
(2026-12-09: the railgun's tracer; lib_player_effect's show_fits is the
rule, tests/client_map_test.lua holds it).

### 4c. Performance gates (the owner: such a bug must fail testing)

Three gates, each failing the run:

1. **Sim, every push** (`make -C bot test`, ci.yml's `engine` job):
   `bot/tests/perf_test.c` plays babel as babel_plus lays it (platform,
   zones, each team's stair as a blueprint, routes that dig) with 20
   bots a team for 60 s, and bounds the planner's cost an expansion
   (time in its jobs / expansions) and the round (think time: mean, p99
   and worst against 16.7 ms). Bounds are in units of a CALIBRATION measured
   in the same run (a dependent walk over 8 MB), so a slow runner moves
   the unit, not the verdict. On generated hills by default (no map is in
   the repository); `BC_TEST_MAPS=<dir>` with `babel_arena.vxl`: that map
   too. A zone check made 60 times dearer fails all three bounds.
2. **Live** (`dev/live-bots.sh`): botd's health lines (one a minute):
   every minute >= `ROUNDS_MIN` (55) rounds a second, its p99 <=
   `P99_MAX` (16.7 ms) and its worst round <= `WORST_MAX` (16.7 ms); and the person's client (dev/person counts World
   Updates: `ups=` on each STATE line, a `UPS ... maxgap=` line at the
   end): its lowest mean >= 90% of `UPS` (30) and no wait between two
   updates over `GAP_MAX` (0.5 s). The UPS a client sees is part of every
   live check.
3. **CI**: ci.yml's `engine` job builds the engine and runs every scenario
   (Ubuntu's gcc) on every push.

While measuring live, run ONE thing at a time: a live server, a Docker
build, the Alpine build and the Mac's `make test` all share the machine
with the owner's demo (its botd says "woke 50 ms late" when starved, and
the planner's cost an expansion, measured in wall time, climbs with it).

### 4d. Stale bots (the owner: "0 percent stale bots")

A bot alive that for 10 s neither moved 2 voxels, nor fired, nor edited,
nor kept at a stationary job that works (hold/guard/camp/watch with an
enemy in sight or 12 voxels of open ground before its eyes; in cover
while hit) is STALE (`bot/core/engine.c`, `stale_tick`). The engine logs
`stale: bot #N S s: <what it ran, its route>` when a stretch ends, and
each minute `stale a minute: X% of the living bots' time ..., the
longest N s: #id why`. `dev/live-bots.sh` prints `== stale bots ==`
(the share, the longest, the reasons, commonest first, in `stale.txt`)
and fails over `STALE_MAX` (1%) or a stretch over `STALE_LONGEST`
(30 s); on babel it also fails when neither team picks the intel up
within `PICKUP_SECS` (300 s; the probe's LIVE line: `pickups`, `first`).
The measure itself is held by `bot/tests/stale_test.c`.

## 5. Reproduce before fixing

Every live bug becomes a scenario that fails first: navigation in
`bot/tests/nav_test.c` (and the soak, `BC_SOAK_MAP=...`), behaviour in
`bot/tests/engine_test.c` / `skills_test.c` on the simulated server
(`bot/sim/brain_sim.h`). The open items and the reproduction commands
live in `bot/NAV-STATUS.md` and `bot/BRAIN-STATUS.md`: read them before
assuming a bug is new.

BABEL IN THE SIM IS HELD TO THE REAL MODE. `bot/sim/babel_world.h`
rewrites in C what `babel_plus`, `lib_stairs` and upstream's `babel` and
`babel_protect` tell the bots and refuse. Change any of those and
`tests/babel_world_test.lua` (dev/test.sh) says which key or refusal
differs; follow it in `babel_world.h`, then `make -C bot fixture` (without
it `babel_parity_test` fails).

WHAT BABEL'S BOTS DO IS SAID FROM MANY GAMES, NEVER ONE.
`bot/tools/babelgames.c` (`make -C bot tools`; run it from `bot/`) plays
them on the simulated server and prints a table: how many teams had a
whole stair and when, captures, kills, stale time, raiders' lives, and
what the bots ran while their stair was not whole, by the tree it is
written in. Three lines are about stairs broken and men falling:
`cuts` (who cut each stair and by what: a raider -- a bot running
`dig_weakest` -- with the spade or a grenade, anybody else's grenade, a
route's dig; or its own team), `falls` (the floor was still there, or who
took it and by what; with the floor still there, what he ran as he left
it and how -- a route's step by its kind, the skill's own walk, standing,
jumping) and `up high` (man-minutes 12 voxels or more over
the ground). Set falls against the last: a change that puts more men up
there has more of them fall, and that is no new defect. `rounds` counts
the blocks bots' rounds broke (they wear blocks as a client's do, never
their own team's: lib_bot's bot_round_on_block, brain_sim.h's copy), by who
built them, and where nobody's were (the platform, the hills, a laid
stair); a cut made by rounds is `a round` in `cuts`. `shoot_out` is babel's
gunner (an SMG shooting out their stair): man-seconds running the word, the
blocks its rounds broke, the voxels that fell with them, the men who died
running it. `assault` is babel's `babel_assault` (our stair down, theirs
whole and in use: three in five of the team, the same men -- `share` --,
take theirs down with `destroy`): the team-games and team-seconds of its
situation as the tool reads it (a team's stair not whole, theirs whole,
and the other team, by the engine's count, scored in the last 180 s or
held the intel 40 s of the last 120 -- the tree's trigger, its share
aside; it is printed with the old tree too, so a table before the
behaviour says how often it would have fired); the men running the tree:
man-seconds, how many at once in the situation, spells begun (each time a
man comes back to it), distinct men a team-game (the share: 12 of 20),
blocks of theirs taken, their stairs cut, their climb down while one was
on it, deaths on it; both teams' captures and kills from the situation's
first moment to the game's end; and what its men ran in the situation when
alive and not on it. On 32 mixed games each (2026-12-23), before -> after:
straight, the team in it captured 9 -> 15 from then on, the other 197 ->
173 (all captures 251 -> 242, noise); corridor 0 -> 4 and 69 -> 53; 3.2
of the 12 on it at once (corridor 5.2) -- the rest a leader's stair
order, which stands above it, then fights and cover. Falls with the floor
still there get three more lines: whether his route was dropped in the air
(as stale: a map change under the steps ahead), what killed him (the water,
the fall alone at full health, wounded first), and whether the floor he
left was gone by his death; and a line on a route's jumps (made, missed --
landed 3 or more below the step's end --, dead of it, the drop of the
missed who lived; how many high up; the engine's plans and replans): more
falls from more jumps, or from jumps missed more. Under it, what the
missed ran as they took off and how, and whether high up: whether more
misses are one skill's (a change that sends builders up the structure)
or spread over all of them.
`BG_FALLS=1` prints each such fall on stderr,
with the step he was on and whether its end held a floor in the truth and in
the engine's map -- to tell a missed jump from a floor taken.
Under them, every fall by where he stood as he left his floor: a stair's
step (his team's or theirs; its top, under it, or over a gap; the walls
beside it at his feet), a corridor wall's top, the band between a team's
two stairs, the platform, the ground, a block on no stair (a route's, a
pillar); a man beside him or not; off the side (across the stairs' rows) or
along; the floor gone or not. A change in the order a structure goes up
shows here first: the climb's edge taken alone left a corridor's walls
behind (item 46, corridor, 32 rifle games: falls 39 -> 130; off a wall's
top 3 -> 38, off a step with no wall beside it 0 -> 17, off blocks on no
stair 17 -> 53).

`stairs` counts a stair whole by its steps (the way up is there); the line
under it, whole to its every voxel -- a corridor climbed with its walls
unfinished is in the first, not the second. `builders` (while a stair is
not whole: parts free, men on build_part) says under it what those men are
at -- a part claimed and at hand, on the way to one, one named and no
route, none -- and what the stair's own builders (babel_stair_up) run when
they hold no part: their guard at the stair's top is a man with no part
he could take. `-k corridor` / `-k straight` force the stair kind (the
server's babel_stairs is random: half the games each).

Under `builders`, the climb's edge: the stair's next step (the first part
left that a body stands on, as build_part has it), a second at a time --
claimed by a man within 5 of it or farther, named only, free, or held back
(no face, a body in it, a part under it to come) -- and its claims: where
the man was as he took it and how each ended. A stair whose steps are one
line (a corridor: its walls wait on its floors) goes as fast as its edge is
climbed; time it spends free or claimed from afar is time the whole stair
waits. Item 46 found there a man on the ground outside a corridor's walls
holding its next step from below (a name that kept another part's claim),
29% of the time, while the man on the top step had nothing to take.

`by team` sets the two teams against each other in the games where one
had a whole stair and the other not: builders at once, blocks laid on its
stairs and lost from them, its stairs cut, its men dead, its best stair a
minute at a time (with `-v`, each game's two teams). The tests' hills are
not mirrored (bw_hills: team 1's stair is 38 steps, team 2's 33), so a
side that wins more often may be the ground, not the bots.

`back and forth` is what the owner sees and calls that: the share of the
time lived spent walking back over one's own ground of the last 30 s,
having been 5 voxels or more from it, on the stair, on the platform and on
the ground (carriers left out; `bot/tools/backforth.h` says exactly what
it is and what it misses, and any tool with living bots can use it). Under
it, what they ran as they walked back, what they ran at all on the way out
or back, and the pairs. Those say where to look; what turned a man round
is read in his story (`-w`).

    build/bin/babelgames -n 32                        # from nothing, 300 s each, some 12 minutes
    BC_TREES=/tmp/trees build/bin/babelgames -n 32    # the same games with other trees
    build/bin/babelgames -n 16 -t 180 -u              # each first stair up at the start
    build/bin/babelgames -n 32 -k corridor            # every stair a corridor (babel_stairs; -k straight: none; -k spiral)
    build/bin/babelgames -n 32 -R -k spiral           # a roof over every straight run: ground where only a spiral fits (-k straight: how it stuck)
    build/bin/babelgames -n 32 -C                     # a sheer cliff on each side, five men a team spawn on it: the line `cliff`
    build/bin/babelgames -n 8 -m some.vxl -v          # a real map, a line a game
    build/bin/babelgames -n 1 -w "do fight" | grep ^back:   # each turn back with a fight in it: what he ran, from where to where

BOTS STUCK UNDER THEIR STAIR ON A MAP: what the gamemode itself lays there,
and whether a team left alone builds it. `dev/babel-stairs.lua` runs
babel_plus on .vxl files and prints, for each kind of babel_stairs, its own
log ("no place is clear, the least in its way", "first stair is spiral");
it says each team's tent and the floors it spawns on too, and each stair
its foot. `--say <kinds> <map.vxl>` writes the blueprints the bots are
told, the tents and 200 spawn places a team, which babelgames plays with
`-S` (without them it puts the men on ground of its own, not where the
server does); `-A 1` holds the other team far off:

    luajit dev/babel-stairs.lua maps/*.vxl
    luajit dev/babel-stairs.lua --say straight maps/x.vxl > /tmp/x.stairs
    (cd bot && build/bin/babelgames -m ../maps/x.vxl -S /tmp/x.stairs -n 1 -t 150 -A 1 -v)

A MAP OF CLIFFS, men left on a top: babelgames' `levels` lines give the
men off their stair by level -- with its foot, over it or under it by more
than a harmless drop, with a walk to it or cut off --, apart while a stair
of theirs is whole and while none is, and what those over it or cut off ran, with
why a man has no route (`planning`, `at its goal`, `no way`; `-v`: each
game's); `first part of a stair laid` is when the building began.

Compare over the SAME seeds, and give the difference with its standard
error. Over 32 games that error is about half a capture a game, so a
difference under one capture a game says nothing; nor do five whole
stairs more or less of 64.

THE OTHER MODES, THE SAME WAY: `bot/tools/modegames.c` plays ctf, tdm or any
tree (`-g`) on a town of walls on low hills, 10 a side by default, a gun of
each kind in turn, and prints captures and kills by team, rounds fired and
hit, stale time, and the same back and forth (one ground, the field). Some
3 s a game, so 48 games take minutes. A change to a word every mode uses
(`fight`, `pick`) is judged here too, over the same seeds.

    build/bin/modegames -g tdm -n 48                  # tdm, 48 games of 300 s
    build/bin/modegames -g ctf -n 48 -v               # ctf, a line a game
    build/bin/modegames -g ctf -n 1 -w "guard" | grep ^back:   # each turn back with a guard in it

What it said on master (2026-12-09, 48 games each): back and forth 6.4% of
the time in ctf (guards and fetchers, little of it fights), 1.4% in tdm,
1.6% in default.

WHO CAMPS, BY GUN: both tools print `camp, <gun>:` lines
(`bot/tools/campgun.h`, any tool with living bots can use it) -- the
man-seconds alive and on `do camp`, and the kills and deaths of men camping
and not, with kills a minute of each. Is a gun camping where it should
not, and is a camp worth anything to it. The town of modegames has no
perch (nothing 3 over its round), so nobody camps there: 0 for every gun
(2026-12-17, 32 games each); in babelgames' hills (mix, 32 games) rifles
camp 2.3% of their time, SMGs and shotguns 0.1% -- those two only when
stranded (`*_stranded` in the trees), where a shotgun now never camps --,
and the camps of all three killed one man in 32 games.

WHO HOLDS HIS FIRE, AND WHY: babelgames' `held fire:` lines
(`bot/tools/holdfire.h`, any tool with living bots can use it). Ten times a
second, each living bot with a living enemy in its sight (the truth's, by
the engine's own rule: a clear line to his head, chest or legs) and within
its gun's reach; from the third second without a round on, the time is held:
by why the trigger was up (past the range it opens fire at, the aim not on
him, reloading, a team-mate in the line, an errand that holds its fire, the
route has the head...), by what of him showed, by gun, distance and what the
bot ran; and the same for two men facing each other. Under it the other
half: rounds fired with the aim on a point of a man that a block hides, by
what of him showed. "They see each other and do not shoot" is read there
first.

STRANDED, BY GUN: babelgames' `stranded:` line gives the man-seconds each
gun spent stranded (shut in, stranded, or on `get_out`'s way down) and the
blocks each gun put off every team's blueprint (no stair of either team),
with those put on a way out (`get_out`: a stranded shotgun's route, which
may build whatever `edit` says, and digs only as `edit` lets it). Babel sends `edit dig` because routes that built laid
pillars and bridges everywhere: a change to who may build on a route is
judged on that line. On 32 mixed games (2026-12-17) the shotgun's way out
put 47 blocks off the stairs, 271 by shotguns in all against 242 before;
SMGs' and rifles' figures moved by 10-20% with nothing of theirs changed,
which is the noise of the line.
Under it, spell by spell: where each began, what they ran and where, what
they ran as it began, how long and how it ended, the seconds a game;
`BG_STRANDED=40` before the command prints each of 40 s or more on stderr
(where, after what, how far it got). Men held on open ground there are a
fault of the verdict, not of the tree: `stranded` is only for one who
cannot walk away (bc_on_the_land, 2026-12-26).

JOINED: babelgames' `joined:` line counts the walkways a team laid from its
stairs (`join`: the blueprint `<stair>.join`): in how many team-games one
was whole and when, their blocks, how long one stood or lay unfinished, and
the men on them. `BS_VERBOSE=1` before the command and `grep "\.join"` says
each: from where to where, and which part nobody could put. Read it with
`-C`: on the bare hills there is little to join a stair to.

CALLS: `-c secs` in modegames and babelgames puts in a person of team 1
(`bot/tools/caller.h`) who stands at his base and pings every that many
seconds, as the pie's wedges send it: "Suppress" where he last saw, within
3 s, a man of theirs whom none of his bots sees now (behind a window, round
a wall's edge, gone to cover; modegames only, babel has no such wedge),
"Destroy this" on a block of theirs open to the air, nearest his bots.
`-c 0` puts the same man there calling nothing: he is one more of team 1,
so a calling table is read against a silent one on the same seeds, never
against one without him. The `calls:` line gives by kind the calls made
and those without a target, those some bot took and the takers a call,
the man-seconds they ran the word (`do suppress`, `do destroy`) with their
rounds, hits and deaths (a death counts only if he was running the word:
one fighting meanwhile is the fight's), the man called on hit by the team,
for destroy the blocks of the structures taken on (face-joined, at most
256 a call) and those down when the call ended; under it, what the takers
left for the call, and destroy's calls apart by who took them -- men who
could take a block of it out from where they stood when it was made
(`bc_theirs_from_here`), or the one man sent when nobody could --, each
with the takers' man-seconds walking to a cut, at one (rounds at a block,
a grenade, the spade) and on something else, the cuts begun, the blocks
down and the deaths on the call's own steps. On 32 games each, a call every 20 s against silent
(2026-12-22): play does not move (tdm kills 7047 silent, 7013 calling;
ctf 5694 and 5685, 3 captures both -- the man alone took ctf from 6170
kills and 9 captures). Suppress: in tdm 70 calls made (154 with nobody
lost from sight), 20 taken, and the takers ran `do suppress` 15
man-seconds in all, 21 rounds -- 17 of the 20 left a fight for it and
went back to one; in ctf 52 made, 12 taken, 23 man-seconds. Since the
trees answer a taken call ahead of a man in sight farther off than the
taker would close to (`ping_ahead suppress`, the same day): in tdm 20
taken, 82 man-seconds on it, 176 rounds, 14 men of theirs hit, the man
called on hit in 13 calls (9 before); in ctf 11 taken, 72 man-seconds, 54
rounds; the team's kills and deaths as before (tdm 3500 / 3533 against
3468 / 3545, ctf 2868 / 2802 against 2878 / 2807). Destroy: in
tdm 14 calls (the town has little built), 12 of 43 blocks down; in ctf 38
calls, 338 man-seconds, 27 of 114 blocks down, the takers mostly men on
`fetch` (29) and `follow` (15). In babel (mix, the earlier caller, read
against no man) all 283 destroy calls were taken, 2.0 takers, 5039
man-seconds on it, 540 of 28360 blocks down at a call's end. Measured
then: the takers took it 83 off on average, 429 of 453 walked to their
first cut (91 off), and of the 463 who died while they held it 422 were
running something else. Since a destroy call goes first to who can take a
block of it from where he stands, else to one man, the nearest
(2026-12-23, 32 mixed games, master against the change): 100 calls taken
in reach (30 before), 459 man-seconds at a cut there (134), 199 cuts
begun (56); the one man in 228 calls walked 2088 man-seconds and was at a
cut 80; walking in all 2265 man-seconds against 4423, deaths on the
call's steps 26 against 41, blocks down at a call's end 442 against 540;
team 1's captures 140 against 131, team 2's 89 against 112, team 1's
kills 2448 against 2383. tdm and ctf do not move.

WHERE A SHOTGUN MAY WAIT BY THE ENEMY'S SPAWN is `bot/tools/ambushscan.c`
(`make -C bot tools`; run it from `bot/`, seconds): on each ground -- the
tests' open field, walled yard and alley, modegames' town and the same town
with a walled yard about each spawn (`bot/sim/town_world.h`), babel's
hills with platform and stairs (`-n` seeds, 8 by default) -- every floor
within the shotgun's reach of each spawn, by how many of its 32 bearings
meet a wall (a face 3 high over the ground followed out: skill_ambush.c's
bar is 6/8), the same with 16 and 64 bearings, and the engine's own scan
there (floors, close quarters, seen from beyond reach, spots kept, and the
dearest think with two bots doing nothing else: what the scan costs a think
on that ground). Whether a ground has close quarters at all is the MAP's,
never the mode's: on 2026-12-17 the hills had none (no ambush in babel),
the town its most walled corners, the yard all of it. A new ground for the
ambush is a scene there.

    build/bin/ambushscan            # some 6 s
    build/bin/ambushscan -n 32      # babel's hills, 32 seeds

WHAT AN AMBUSH IS WORTH is modegames' `ambush:` line (`bot/tools/ambushmen.h`):
the men who waited in ambush (`do take_ambush`) a second or more, their
man-seconds on it, their kills and deaths on it and in their whole games.
`-y` plays the town with a walled yard about each spawn (where the role
has spots to wait in). To set them against THE SAME MEN without the role,
name them on one build and read them on the other, over the same seeds
(same seed, same pid: same gun, same character):

    build/bin/modegames -g tdm -n 32 -y -A /tmp/amb.txt     # the patch: who waited
    (master) build/bin/modegames -g tdm -n 32 -y -P /tmp/amb.txt   # what those men did there

What it said when the role came in (2026-12-22, 32 games a mode, the
town with yards): in ambush the men killed more than they died (tdm 17 to
12, ctf 31 to 12, default 38 to 20; on the town without yards tdm 12 to
13), but at 0.2 to 0.4 kills a minute in ambush against some 2 a minute
in the rest of their games -- an ambush is a long wait for a kill or two;
over their whole games the same men did as well with the role as without
it, within the noise.

HOW LONG A MAN OUT OF REACH LASTS AGAINST ZOMBIES is `bot/tools/hordegames.c`
(same use): 20 zombies, the man on each of the scenes of
`bot/sim/zombie_scene.h` (pillars, towers, a house, a wall, a deck he is
not seen on from below, plateaus), when he was down or hit and when dead,
over many seeds. A new place players are safe on is a new scene there:
`zombie_tower_test` plays it too.

    build/bin/hordegames -n 8                  # all scenes, some 2 minutes
    build/bin/hordegames -n 1 -v "tower 3x3"   # every 2 s, what the horde runs
    build/bin/hordegames -o                    # zombie_dig off: he must be safe
    build/bin/hordegames -m                    # zombie_sanctuary's run: survivor bots fetch the crate home
    build/bin/hordegames -m -d 64,24 -r men    # the same, the crate at 64 and 24 more a wave, zombies up round the people

A MAN CAMPING FAR OFF, SHOOTING A TEAM DOWN (the owner, babel, 2026-12-09:
"when I camp 90 meters away ... they never fire back") is
`bot/tools/campergames.c` (same use): on the tests' hills, babel, tdm or
ctf (`-k`), 10 riflemen of team 1, team 2's own 10 (in babel with `-f`
only), and a camper on a tower `-d` (90) south of team 1's stair. A line a
scene, `-v` a line a game too: when he died, his rounds, hits and kills;
the rounds at him a minute he lived, and of them by the men on the
`far_shooter` duty; the hits on him (a killing one too); whether he was
pinged; how many of team 1 came within 30; the duty men he shot, how far
from him they died, the nearest any came; and the seconds the team's
memory of a far shooter named him. The camper (`-c`):
- `aimbot` (default): a head shot every half second at any range under
  128, never reloading. Nobody beats him: he measures only who is sent
  after him, how they go and where they die (about 70 from him, 2026-12-16).
- `bot`: the engine's best rifleman, tree `camp`, in a hole so only his
  head shows. Team 1 kills him in 9 to 27 s on master and on the commit
  before the camper's fixes alike: no guard, only that a bot is no match.
Neither is a man who opens first at full reach; the rules themselves are
held by `tests/camper_test.c`.

    build/bin/campergames -n 4                 # the three scenes, the aimbot, 4 games each
    build/bin/campergames -k babel -f -c bot -v   # babel with foes, the bot camper, a line a game

Things that surprised us, so check them early:
- LSd's `raycast(a, b, last)`: `last = true` is the AIR voxel before the
  hit, `false` the solid one (the apidoc says the opposite); a ray that
  starts inside a solid or above the map (z < 0) finds nothing useful.
- One script erroring in its tick ends the tick for every script after
  it (a map's odd metadata once froze all bots and projectiles).
- A test stub more forgiving than the real function hides the bug: use
  the real `lib_l10n` (`tests/support/l10n_env.lua`), the server's real
  values (PID_BROADCAST, SPECTATOR = 256).
