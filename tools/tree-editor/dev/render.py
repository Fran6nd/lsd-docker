#!/usr/bin/env python3
# render.py -- the editor's window and diagrams, drawn to PNG files, no screen
# Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
"""Draw the window as it opens on a 1440 x 900 laptop, for each tree given,
in both views (A outline, B left to right), light and dark: the whole window
(`<tree>-<view>-<theme>-window.png`) and the whole diagram at 100 %
(`<tree>-<view>-<theme>-scene.png`). For `duel` (dev/duel.bt) also the
window with its block chosen, Properties showing the comparison.

    python dev/render.py OUTDIR [TREE ...]

A TREE is a shipped tree's name (read from BOT/trees/<name>.bt) or a path
to a .bt file; none: default tdm ctf babel and dev/duel.bt. It runs on the
tests' stand-in for docker (no Docker, no server), with the engine's own
`bttree` behind it, so what is drawn is what the engine reads:

    LSD_BTTREE   a bttree built already (`make -C bot tools B=...`); else
                 it is built from BOT into a temporary directory
    LSD_BOT_DIR  the bot/ to build from and read the shipped trees of
                 (default: this repository's)
    EDITOR_DIR   another checkout of tools/tree-editor to draw with (to
                 draw "before" with the code of a commit: `git archive`)

Needs PySide6 (and a C compiler when LSD_BTTREE is not given). Look at
the files: order, overlap, clipped words, lines crossing cards."""

import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
EDITOR = Path(os.environ.get("EDITOR_DIR") or HERE.parent).resolve()
BOT = Path(os.environ.get("LSD_BOT_DIR") or HERE.parent.parent.parent / "bot").resolve()


def bttree(work: Path) -> str:
    if os.environ.get("LSD_BTTREE"):
        return os.environ["LSD_BTTREE"]
    r = subprocess.run(["make", "-C", str(BOT), "tools", f"B={work / 'build'}"], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit("render: bttree could not be built from " + str(BOT) + ":\n" + r.stderr[-2000:])
    return str(work / "build" / "bin" / "bttree")


def stand_in(work: Path, engine: str) -> None:
    """The tests' fake docker on the PATH, answering with the real engine."""
    (work / "fake").mkdir()
    (work / "bin").mkdir()
    exe = work / "bin" / "docker"
    exe.write_text(f'#!/bin/sh\nexec "{sys.executable}" "{EDITOR / "tests" / "fake_docker.py"}" "$@"\n')
    exe.chmod(0o755)
    os.environ.update(PATH=f"{work / 'bin'}{os.pathsep}{os.environ['PATH']}", FAKE_DOCKER_DIR=str(work / "fake"),
                      FAKE_DOCKER_BTTREE=engine, LSD_TREE_EDITOR_STATE=str(work / "state"),
                      QT_QPA_PLATFORM="offscreen")


def main(argv: list[str]) -> None:
    if not argv or argv[0] in ("-h", "--help"):
        sys.exit(__doc__)
    out = Path(argv[0])
    out.mkdir(parents=True, exist_ok=True)
    trees = argv[1:] or ["default", "tdm", "ctf", "babel", str(HERE / "duel.bt")]
    with tempfile.TemporaryDirectory(prefix="lsd-render-") as tmp:
        work = Path(tmp)
        stand_in(work, bttree(work))
        sys.path.insert(0, str(EDITOR))
        from PySide6.QtCore import QRectF, QSettings
        from PySide6.QtGui import QImage, QPainter
        from PySide6.QtWidgets import QApplication
        from lsd_tree_editor import model as M
        from lsd_tree_editor import server
        from lsd_tree_editor.ui import MainWindow
        app = QApplication([])

        def until(cond, t=30.0):
            end = time.monotonic() + t
            while time.monotonic() < end:
                app.processEvents()
                if cond():
                    return True
                time.sleep(0.01)
            return False

        session = server.Session()
        session.start()
        settings = QSettings(str(work / "s.ini"), QSettings.Format.IniFormat)
        settings.setValue("image", "lsd-tree-editor-test:dev")       # the stand-in's image
        w = MainWindow(session, settings)
        w.ask_save_changes = lambda: "discard"
        w.show()
        w.size_for(1440, 900)
        try:
            if not until(lambda: session.schema is not None and w._busy == 0):
                sys.exit("render: the editor did not get the engine's schema: " + w.statusBar().currentMessage())
            for t in trees:
                src = Path(t) if t.endswith(".bt") else BOT / "trees" / f"{t}.bt"
                name = src.stem
                cur = w.editor.textCursor()
                cur.select(cur.SelectionType.Document)
                cur.insertText(src.read_text())
                w.check()
                if not until(lambda: w.outline_fresh and w._busy == 0 and w.doc is not None
                             and name in M.tree_names(w.doc)):
                    sys.exit(f"render: {src} did not compile: {w.statusBar().currentMessage()}")
                for dark in (False, True):
                    w.set_theme(dark)
                    for view in ("A", "B"):
                        w.set_view(view)
                        w.diagram._fitted_for = None                 # the first view, as it opens
                        w.diagram.set_root(name) if w.diagram.root != name else w.diagram.relayout()
                        app.processEvents()
                        tag = f"{name}-{view}-{'dark' if dark else 'light'}"
                        w.grab().save(str(out / f"{tag}-window.png"))
                        b = w.diagram.drawing.bounds
                        img = QImage(int(b.width()), int(b.height()), QImage.Format.Format_ARGB32)
                        img.fill(w.diagram.theme["canvas"])
                        p = QPainter(img)
                        w.diagram._scene.render(p, QRectF(0, 0, b.width(), b.height()), b)
                        p.end()
                        img.save(str(out / f"{tag}-scene.png"))
                        print(f"{tag}: diagram {b.width():.0f} x {b.height():.0f}, zoom {w.diagram.zoom():.2f}")
                if name == "duel":
                    w.set_theme(False)
                    w.set_view("A")
                    w.diagram.select(("duel", (0, 0)), emit=True)
                    app.processEvents()
                    w.grab().save(str(out / "duel-properties-window.png"))
        finally:
            session.shutdown()
            w._may_close = True
            w.close()


if __name__ == "__main__":
    main(sys.argv[1:])
