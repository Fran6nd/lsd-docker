# Developing

```sh
git clone --recurse-submodules git@github.com:Fran6nd/lsd-docker.git
git config core.hooksPath githooks
git -C bot config core.hooksPath githooks
dev/test.sh                 # Lua tests
dev/test.sh --image         # and build + smoke-test the image (docker)
dev/bump-lsd.sh             # move the lsd submodule to upstream master
dev/release.sh              # version, tag and push; CI publishes the image
dev/demo-new.sh             # a demo server of the working tree to play on (parkour with the engine's bots; LSD_DEMO_GAME=tdm for tdm on random maps)
dev/demo-refresh.sh         # the demo rebuilt from the working tree, its volume kept
dev/demo-clean.sh           # the demo gone: container, volume, image
```

| path | |
|---|---|
| `lsd/` | upstream LSd, a pristine submodule |
| `bot/` | the bot engine, the submodule [aos-bots](https://github.com/Fran6nd/aos-bots) (optional: not checked out, the image has no engine and the Lua bots still play) |
| `catalog/core/` | `catalog.lua` (the classes, load order), `settings_format.lua` (the one parser), `lib_server`, `command_sets.lua` (the sets of values commands share) |
| `catalog/<category>/` | the scripts |
| `catalog/overrides/` | patched upstream modules (`sel.lua`, pending upstream) |
| `image/` | `config.lua`, the entrypoint/supervisor, `lsdctl`, `update` |
| `tests/` | run on the host with luajit, no server needed |
| `dev/` | test, smoke, bump and release scripts |

An engine change is committed in `bot/` and pushed to aos-bots, then
taken here by committing the pointer (`git add bot`), with the catalog's
side of the same change when it has one.

Versions are the release date plus a counter (`2026.11.17.1`), in
`VERSION`. `dev/release.sh` sets it, tags `v<version>` and pushes;
the tag makes CI build, smoke-test and publish
`ghcr.io/fran6nd/lsd-docker:<version>` and `:latest`. Every push and
pull request runs the tests, shellcheck and the smoke test.

Images are published for linux/amd64 and linux/arm64, each built and
smoke-tested on its own architecture. Upstream's seccomp filter knows
x86_64, i386 and 32-bit arm but not arm64, so the arm64 image runs
without seccomp (no_new_privs and the container's isolation remain);
`lsdctl status` shows which sandbox a server has.

## What a command takes

A command's arguments are described once, for `/help` and for clients
with the Command Completion extension. Most need nothing but the `usage`
text they already have:

| in `usage` | is |
|---|---|
| `word` | one argument, called that; `player`, `moveplayer` and `toplayer` are players, `password` and `otp` are secret |
| `[...]` | optional |
| `on\|off` | a choice of those literals |
| `<word>`, `<a\|b>` | a placeholder: text, not a literal |
| `word...` | the rest of the line, last |

What it cannot say -- that `x y z` is a block, that a word has a fixed set
of values -- the command declares in `params`, which then replaces the
reading of `usage` (`/help` still prints `usage`):

```lua
local sets = require "command_sets";
local cmd = {name = "chunk", usage = "box|sphere <map> <text> [x y z]", desc = "...",
	params = {
		{name = "shape", type = "choice", choices = {"box", "sphere"}},
		{name = "map", type = "choice", choices = sets.maps},
		{name = "comment"},                             -- text
		{name = "corner", type = "block", optional = true},
	}};
register_command(cmd, mod);
```

| field | |
|---|---|
| `name` | what a prompt calls it: what to type, in plain English words (`reward`, `player`, `duration`); `dev/l10n.lua` puts it in the script's template, in the `param` context |
| `type` | `text` (the default), `player`, `choice`, `block` (`x y z`, a block), `point` (`x y z`, a point in the world), `ray` (`x y z dx dy dz`) |
| `choices` | for a `choice`: its values, never translated; or a function given the player's id and returning them, for a set known only on the running server (`/lang`: the languages installed) or that is the player's own (`/reward`: those he holds) |
| `caps` | the capability this argument needs when its command does not (`/kill` is everybody's, `/kill <player>` an admin's): it is told, with those after it, only to who has it |
| `optional` | the command runs without it, and without those after it |
| `secret` | masked as it is typed; every argument of a `sensitive` command is |

Text gives a player nothing but its name, so where the server knows what
it will accept, that is a choice. A `choices` function answers:

- a list: the values, in the order they are offered. One a client cannot be
  sent (a `"` or `\` in it) is left out;
- `nil`: they cannot be told, so the argument is text. More than 200
  (`MAX_CHOICES`) is text too;
- `{}`: there is nothing to give, so the argument is not told, nor are
  those after it (`/reward` with no reward held).

It is asked each time the player's list is worked out, never per tick, so
it must be cheap. The script that owns the set says when it has changed,
and only then: `command_completion_refresh(pid)`, or with no `pid` for
everybody, where that function is there. What reaches a client is the
commands whose description differs. A set read from a folder (maps,
images) has nobody to say so: it is read again with the next change, for
the maps at the latest when the map changes.

The sets several commands take are in `catalog/core/command_sets.lua`
(`on_off`, `maps`, `commands`, `modules`, `installed_modules`, `accounts`,
`caps`, `badcaps`, and `files(dir, suffix)` to make one); a set of one
command is written with it. LSd's own commands declare theirs in
`patches/lsd/0006-command-params.patch`, or in their override.

The description only guides the player: the command still gets what was
typed and checks it. A command that refuses some players in a way of its
own answers `can_see_command(pid, cmd)` too (`lib_teamplay` does for
`/pingmark`), and calls `command_completion_refresh(pid)`, where it is
there, when that answer changes other than by a capability.
`tests/command_completion_test.lua` holds every usage text of the tree and
how it is read: a new one is added there.

## Bots

The bots are made of three pieces, described in `bot/README.md`:

- **The server's side**, `catalog/libs/botlink` (`lib_botlink`): makes the
  link file when a script asks for the first bot, writes the world into
  it, takes the engine's intents and actions out. It loads
  `libbotlink.so` and reads `botlink.h` through LuaJIT's ffi. A server
  with no bots makes no file.
- **The link**, `bot/link/`: the file's layout (`botlink.h`) and the
  library both ends use.
- **`botd`**, `bot/botd/`: the host process. It waits for the file, maps
  it, runs the core (`bot/core/`) at 60 rounds a second and writes the
  bots' intents back. The server cannot start a process (its sandbox), so
  the entrypoint starts botd beside it (`bot_helper`), as `lsd`, restarts
  it if it exits while the server is up, and, when the server stops, stops
  botd and removes the file and the map dumps.

In the image: `/usr/local/bin/botd`, `/lsd/exec/libbotlink.so` and
`/lsd/exec/botlink.h` (where `lib_botlink` looks first), and the behaviour
trees (`bot/trees/*.bt`, and the kinds of bot, `archetypes.txt`) in
`/opt/botd/trees` and the structures a leader may order built
(`bot/structures/*.kv6`) in `/opt/botd/structures` -- the operator's own
in the data volume's `trees/` and `structures/`, read after them -- with
`bttree` to look at
and check them (how a tree is written, compiled and run, and how to give
bots your own: [bot/trees/README.md](https://github.com/Fran6nd/aos-bots/blob/main/trees/README.md) step by
step, [bot/TREES.md](https://github.com/Fran6nd/aos-bots/blob/main/TREES.md) for reference; the other bot
documents are indexed in [bot/README.md](https://github.com/Fran6nd/aos-bots/blob/main/README.md)). The link file is
`/dev/shm/lsd-botlink` (setting `botlink_file`, read when botd starts), the
map dumps `$LSD_DATA/rw/botlink-map-N.vxl`. botd is built only once
`bot/core/engine.c` exists.

To run botd by hand against a server (a local one, or in the container
with `docker exec -u lsd`): `botd --file /dev/shm/lsd-botlink --trees
bot/trees`; `--once` exits at once if there is no file, `--hz` and
`--budget` set the rate and the planner's work per round (at least),
`--plan-rate` each bot's share of the planner a second (a round spends
the larger), `--plan-ms` the most of a round it may take, `--threads`
the threads sight and the planner run on (the entrypoint passes the
setting `botlink_threads`), `--bots` how many bots it is sized for
(255, every seat). `botd --help` says them all.

```sh
make -C bot          # libbotcore.a, libbotlink.so, build/bin/botd
make -C bot test     # every bot/tests/*_test.c; botd_test runs botd
                     # against a fake engine and a fake server
```

## Moving from the multi-instance layout

Pick the instance to keep, then on the host that ran it, from the old
checkout (its `instances/<name>.map/` holds the maps; the `.vxl` files
were never in git):

```sh
docker volume create lsd-data
# its bans and accounts
docker run --rm -v lsd-rw:/from -v lsd-data:/to alpine cp -a /from/. /to/rw/
# its maps
docker run --rm -v "$PWD/instances/hostage.map:/from" -v lsd-data:/to alpine \
    sh -c 'mkdir -p /to/maps && cp -a /from/. /to/maps/'
# its settings (gone from the tree, still in history): load_order
# becomes the scripts list
git show 35f9bfb:instances/hostage.settings > /tmp/hostage.settings
docker run --rm -v /tmp/hostage.settings:/old.settings:ro -v lsd-data:/data \
    ghcr.io/fran6nd/lsd-docker import /old.settings
```

Then start the server as in [Install](../README.md#install).
