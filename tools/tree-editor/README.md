# The tree editor

A desktop program to write the bots' behaviour trees and try them on
bots at once. It starts a server of its own in Docker, shows the bots
playing on it, checks the tree as you type, applies it to the bots while
they play, and gives you the address to watch them in ZeroSpades.

It is a front end over the server's own tools (`lsdctl bots ...`, see
[bot/TREES.md](https://github.com/Fran6nd/aos-bots/blob/main/TREES.md), section 16). It never reads or
writes a tree by itself: checking, formatting and the outline all come
from the engine in the image, so what the editor shows is what a bot
runs.

## Install and run

Docker must be installed and running. Then:

```sh
pipx install "git+https://github.com/Fran6nd/lsd-docker#subdirectory=tools/tree-editor"
lsd-tree-editor
```

From a checkout, without installing:

```sh
pipx run --spec tools/tree-editor lsd-tree-editor
```

or, in an environment that has PySide6: `cd tools/tree-editor && python -m lsd_tree_editor`.

`lsd-tree-editor mine.bt` opens a file; `--launch` starts the server at
once; `--image`, `--gamemode`, `--bots`, `--level`, `--map` fill the
server's fields.

The image must hold an engine whose schema (`lsdctl bots schema`) is
**version 3** or later: comparisons of values, `if` ... `else` blocks, and
the language's facts the editor reads from it. An older one is refused
when the image is first asked, with the reason ("too old"), as one with
no bots commands is.

## Using it

- **The trees and the server** (left, two tabs). *Trees*: every tree of
  the text, its size with its references opened, and how many places use
  it; click one to draw it; the right button has what the **Tree** menu
  has for it. *Server*: choose the image, the game, the map, the bots a
  team and their level (10 unless you say), then **Launch the server**.
  **Stop the server** removes it. **Join it**: the address, to copy or to
  open in ZeroSpades.
- **The diagram** (middle), drawn by itself from the tree's structure. In
  both views **order is downwards**: a select's priorities, a seq's
  steps, a pick's options are one under the other, first at the top, as
  in the text, numbered on the line that joins them.
  - **A, Outline** (the main view): each node above what it holds, one
    step in. Depth costs an indent, so a tree stays narrow beside the
    text.
  - **B, Left to right**: each node at the left of what it holds, level
    with the first; a parent's children share a width, so their bars
    compare. Shorter and wider: for a wide screen.

  A card is a node with what holds it stacked above (an option on what it
  does, a decorator on its child); its colour says its kind. An option
  shows its trait, its score (a word, or a comparison: `health < 40 hp`),
  its factor and a bar against its siblings; a pick its settings; a pick
  used as a priority list (trait `none`, factors far apart) is a numbered
  list with no bars. Under a pick that draws by lot (`roll=`), an
  option's number is its factor of the sum (`×0.5 of 2.05`) until **Who
  chooses what** has drawn a crowd: then it is the share that crowd drew
  (`31%`), and the pick says for which crowd. A comparison reads as it
  is written, with its unit: `if enemy_distance < 5 voxels`.

  **Decisions read as decisions.** An `if` (or `unless`) **block** is one
  card, its condition the head, marked *then*; what it does when the
  condition holds is under it, numbered; its other branch (`else`) is a
  label marked *else*, *otherwise*, with what it does under it. The
  else is not a step: it is not numbered, Delete does not remove it
  (**Edit > Remove the otherwise branch** does, with what is in it;
  **Add an otherwise branch** puts one back), nothing goes after it, and
  Alt+Down stops at the end of the then-branch -- drag a node onto the
  otherwise branch's line to put it there. The older pattern reads the
  same way without changing the text: a `seq` that begins with leaf
  `if`/`unless` shows them at its top, marked *when*; a `select` over
  such branches says *decide*, and its last unguarded branch is marked
  *otherwise*.
- **Trees inside trees.** `tree <name>` is a card with **▸ show**: it
  shows that tree in place, read-only, in a dashed frame; **▾ hide** hides
  it. A reference inside it shows the same way, to any depth; one that
  leads back to a tree it is inside says so and does not open. Right
  arrow shows, Left arrow hides; **Edit > Show it here** does the same;
  **Expand all** and **Collapse all** (the bar below, the View menu,
  Ctrl+Shift+Right and Left) do every one. What is shown stays shown
  while the tree is drawn, through edits elsewhere and undo. Click a
  frame's title (or Enter, or double-click the card) to edit that tree
  itself; **Back** returns. An edit there is made wherever it is used,
  and the head of the diagram says in how many places. **The tree beside
  it**: when a tree `<name>_also` exists it is drawn at the right, framed,
  read-only (it is ticked just before `<name>` at every decision); the
  bar's **Beside** button and **View > The tree beside it** hide it.
  `tree items` and `tree extras` are written by the server at run time:
  their card says so, and **▸ what is it** shows what fills them.
- **Moving about**: drag the canvas to pan, Ctrl+wheel or the bar under
  the diagram to zoom, **Fit** (F), the **Map**; the knob under a card
  hides or shows what is under it. Hovering a card shows its whole words
  and comments.
- **Editing in the diagram**: choose a node (click, or the arrows: Up and
  Down go through the rows in reading order, the same in both views),
  change it in **Properties**: every field its kind has, from the
  engine's schema -- the word, each argument with its type, its choices
  and its default (a place: the engine's, or `@name`, a place a server
  script sets), a pick's way of rolling and its settings (those it does
  not have with that roll are not shown), an option's trait and factor
  (with a slider), the comments; on a tree's root, what the tree is for.
  A condition (`if`, `unless`) and an option's score are **written as** a
  named word or **a comparison of a value**: the value (with its own
  arguments), the operator, the number -- in the value's unit and range,
  with a slider when the range is known at both ends. Switching keeps
  what can be kept: a word that is short for a comparison becomes it, and
  back. A named shorthand says what it is short for (`health_below 30`:
  `health < 30`) and **Write it as health < 30** (or Edit > Write it as
  the comparison it is short for) changes it in one step; the answer is
  the same, always.
  An argument left empty before one that is given is written with its
  default, or refused with the reason. **Alt+Up / Alt+Down** move a node
  earlier or later among its siblings (order is priority), or drag it
  onto a blue line, under the same parent or another. The right button
  and the **Edit** menu: insert before, after or as a child from a
  palette of what may go there, with a search over the words and what
  they do. A new node is complete before it is put in: a seq, a select,
  a decorator asks what it holds; a pick asks its first option, and the
  option what it does. The palette's search finds the values too
  (`if enemy_distance < ...`). **If ... then ... otherwise ...** (first in
  the palette) puts a block in one step: the condition (the comparisons
  first, then the named conditions), what to do if it holds, what to do
  otherwise -- `if enemy_distance < 5` / `do fight` / `else` / `do
  take_cover` is three choices and a number; the block is then chosen,
  its number in Properties. **If ... then ... otherwise it** (Ctrl+Alt+I)
  makes the node chosen the otherwise branch of a new block. **Make it a
  block** (Ctrl+Alt+B) gives a leaf condition what to do when it holds.
  Inserting a child into a block puts it at the end of its then-branch. A
  block's then-branch is never left empty: deleting the last thing in it
  is refused, saying so. On a node whose children are seqs that begin with
  a condition, **Make its guarded branches if blocks (the same
  behaviour)** turns each into that condition's block -- exactly the
  same: the block asks the condition when entered, fails at once when it
  does not hold, and does the rest in order as the seq did. On a `select`
  of two such, **Make it if ... else** is offered with its difference in
  its name: in `select (seq (if C, A), B)` a failing A falls through to
  B; in `if C: A, else: B` it does not. Wrap in a decorator and remove one;
  cut, copy, paste, delete; make a part a tree of its own; copy a
  referenced tree in place. **Undo** and **Redo**. Every change is made
  on the structure, written back as text **by the engine** and checked by
  it: one it refuses changes nothing, and the diagram says why.
- **The trees of the text** (the **Tree** menu, and the right button on
  the list): **New tree** (a name, then the node it begins with), **Rename**
  (every `tree <name>` follows, and its `_also`), **Duplicate**,
  **Delete** (refused while another tree uses it, saying which), **Add
  the tree beside it** (`_also`), and **Make it the tree the bots run**: a
  text given to bots runs its **first** tree (with its `_also`), and the
  diagram's head says which tree that is. **File > New from the game's
  tree** starts an untitled copy of a tree the server has (a game's, or
  one saved to it), to rename and change.
- **The text** (right, always shown): what is kept, and what a bot runs.
  New, Open, Open from the server, Save, Save as, Save to the server.
  The text is checked when you stop typing: every mistake is underlined
  and listed under **Problems**. While it does not compile the diagram
  shows the last tree that did, marked so, and cannot be edited.
  Choosing a node in the diagram, the text or the **Outline** chooses it
  in the other two.
- **Who chooses what** (beside Properties): the engine rolls a crowd of
  bots -- of every kind, or of one kind -- and ticks the tree drawn once
  for each, in a situation you set with a slider for each word the tree
  asks about (0 to 1 for a condition or a score; for a value the tree
  compares, the value's own range and unit, and **unknown** -- not given:
  no enemy in sight has no distance, and a comparison of it is false --
  which it is at first); it shows what they end up doing, in all and by
  kind of bot, and for a chosen pick how often each option was taken. It
  runs again after every change; **Reset** puts every word at 0 and
  every value back to unknown.
- **The bots** (below): who plays, on which team, what each runs and
  does now. **Apply to all bots** gives the text to every bot that has
  no tree of its own; **Apply to selected** to the bots chosen in the
  table, **Apply to them** to a team or a kind of bot, each as its own
  tree; **Revert selected** and **Revert all** give the game's tree
  back. A text that does not compile changes nothing, and the program
  shows what the server answered.

Nothing of the language is written into the program: the kinds of node,
their children and branches, their words, values, operators and
arguments, the trees the engine writes, the companion's suffix, how a
script's place is written, which settings a roll leaves out, how a kind
tries its children -- all come from the engine's schema (`lsdctl bots
schema`), read in one place (`model.py`). A kind or a word the engine
gains is offered, drawn and edited as it comes.

### The keys

| key | does | | key | does |
|---|---|---|---|---|
| Up, Down | the row before, after (reading order) | | Ctrl+I, Ins | insert after it |
| Right, Left | show / hide what is under it; to its first child / parent | | Ctrl+Shift+I, Shift+Ins | add a child |
| Alt+Up, Alt+Down | move it earlier, later | | Ctrl+Alt+I | if ... then ... otherwise it |
| Enter | edit the tree a reference names | | Ctrl+Alt+B | make it a block |
| F2 | its words, in Properties | | Ctrl+Alt+O | add an otherwise branch |
| F | fit the tree | | Ctrl+Alt+W, Ctrl+Alt+U | wrap it, remove around its child |
| Ctrl+1, Ctrl+2 | outline, left to right | | Ctrl+Alt+E, Ctrl+Alt+L | make it a tree, copy that tree here |
| Ctrl+Shift+Right, Left | expand all, collapse all | | Ctrl+X, C, V, Ctrl+Shift+V | cut, copy, paste after, paste as child |
| Ctrl+Z, Ctrl+Shift+Z | undo, redo | | Delete, Backspace | delete it |
| Ctrl+K, Ctrl+Shift+F | check, format | | Ctrl+Alt+N, D, R | new tree, duplicate, rename |
| Ctrl+Return | apply to all bots | | Ctrl+Alt+M | make it the tree the bots run |
| Ctrl+Shift+N | new from the game's tree | | Ctrl+Alt+A | add the tree beside it |

Menu only, on purpose: **Delete this tree** (a whole tree at once),
**Remove the otherwise branch** (a branch and all in it), the two
conversions to blocks, **Write it as the comparison it is short for**,
**Insert before it**, **Revert**, **Save to the server**. (On macOS, Ctrl
is Cmd.)

A tree applied this way lasts until the server stops. To keep it, save
it (Save as, for a file of yours; Save to the server, for the server's
`/data/trees`).

## The safety rules

The owner's words: *"the app never touch a docker it did not create.
when exit, it kills the dev docker instance. can create only one."*

**It never touches a Docker container it did not create.**

- One module (`lsd_tree_editor/docker.py`) runs the docker command, and
  nothing else does.
- What the program makes is named `lsd-tree-editor-<random>` and
  labelled `org.lsd-docker.tree-editor=1`, with the run's session id and
  the program's process id.
- Every command that acts on a container or a volume (exec, logs,
  inspect, rm, volume rm) goes through one function. It refuses unless
  the target is the one this run created **and** Docker says it carries
  this run's session label. No field, argument or file gives the program
  a container's name.
- The docker verbs it can run are a fixed list. There is no stop of
  another container, no prune, no image removal. An image is downloaded
  only after you said yes.
- It uses a free port from 32888, not 32887, so a server you run
  yourself keeps its port.

**When it exits, it removes its server.** Closing the window, Quit,
Ctrl-C, `kill`, a closed terminal: the window says "Stopping the
server..." and stays until the container and its volume are removed
(`docker rm -f`, `docker volume rm`), or tells you what could not be
removed and the command to do it by hand.

If the program is killed outright (`kill -9`, a crash, a power cut),
two things clean up:

- A watcher inside the container stops the server when the program has
  not been heard from for about half a minute (the program touches a
  file in the container every 3 seconds). The container was started
  with `--rm`, so Docker removes it as it stops.
- The next time the program starts, it removes what carries its label
  and belongs to a run that is no longer alive: the volume the killed
  run left, and the container if it is still there.

**Only one.** A second Launch is refused while a server exists. A second
copy of the program is refused when it starts: the first holds a lock
file (`~/Library/Application Support/lsd-tree-editor/lock` on macOS,
`~/.local/state/lsd-tree-editor/lock` on Linux). A lock left by a
program that is gone is taken over.

`tests/` proves each rule against a stand-in for the docker command that
records every call: `python -m pytest` in this directory (needs
`PySide6` and `pytest`; no Docker). The tests of the edits build the
engine's `bttree` for this computer from `bot/` (a C compiler is
needed; without one they are skipped) and check every edit made text by
it against the texts kept in `tests/fixtures/edits`; the shipped trees
(`bot/trees/*.bt`) are drawn and their layout checked. `LSD_BOT_DIR`
names another `bot/` to build from and read the shipped trees of (a copy
that does not change while the tests run); `LSD_BTTREE`, a `bttree`
built already.

**Looking at it without a screen** (`dev/`, kept for debugging the
editor's look; not installed with it):

- `python dev/render.py OUTDIR [TREE ...]` draws the window as it opens
  at 1440 x 900, and each whole diagram, for every shipped tree and
  `dev/duel.bt` (an `if`/`else` block, a comparison as a score), in both
  views, light and dark, as PNG files -- on the tests' stand-in for
  docker, with the engine's own `bttree` (`LSD_BTTREE`, else built from
  `LSD_BOT_DIR` or this repository's `bot/`). `EDITOR_DIR` draws with
  another checkout of the editor, for a "before" to compare with.
- `python dev/e2e.py IMAGE OUTDIR` is one real run on Docker: the
  editor's own server from IMAGE, the decision of `dev/duel.bt` made in
  one step through the image's engine, applied to all bots and a team,
  reverted, the program closed, and a check that nothing of that run is
  left. It says too whether the published image is recent enough.

## What comes next

- **Phase 1:** the server, the text editor with checking, formatting
  and the outline, apply to all bots and revert.
- **Phase 2 (this):** the diagram (outline and left to right), editing
  the tree as a structure through the engine, trees inside trees shown in
  place, decisions, applying to some bots, who chooses what.
- Watching one bot think, live, on the diagram: not now (the owner's
  choice); `lsdctl bots watch` does it in a terminal.

## Troubleshooting

- **"Docker is not running."** Start Docker Desktop (or the docker
  service). The text cannot be checked until then: the checker is in the
  image.
- **"The image ... is too old."** The image has no `lsdctl bots`
  commands, or its engine's schema is older than version 3. Choose a newer one in the Image field. An image built from
  this repository (`docker build -t lsd-docker:demo .`, or
  `dev/demo-new.sh`) has them, and `lsd-docker:demo` is offered in the
  list when it is on your computer.
- **The port.** The program takes the first free UDP port from 32888 and
  shows it. If friends on your network cannot join, your firewall may be
  closing that port.
- **"Nothing on this computer opens aos:// links."** ZeroSpades does not
  register the `aos://` scheme everywhere. Use **Choose client...** to
  point at the ZeroSpades program (the `.app` on macOS): the editor then
  starts it with the address. Or copy the address and paste it into
  ZeroSpades.
- **"The tree editor is already running."** Only one may run. If none
  is, the lock file is stale and the next start takes it over by itself.
- **Something was left behind.** `docker ps -a --filter
  label=org.lsd-docker.tree-editor=1` and `docker volume ls --filter
  label=org.lsd-docker.tree-editor=1` list everything the program ever
  made that is still there. Starting the program again removes it.

GPL-3.0-or-later. Copyright (C) 2026 Fran6nd.
