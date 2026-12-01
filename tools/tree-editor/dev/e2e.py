#!/usr/bin/env python3
# e2e.py -- one real run of the editor on Docker, driven from a script, no screen
# Copyright (C) 2026 Fran6nd. GPL-3.0-or-later; see LICENSE.
"""Launch the editor's own server from IMAGE (2 bots a team, a generated
map), make the owner's example in one step through the image's engine
("if enemy_distance < 5: do fight, else: do take_cover"), apply it to all
bots and to a team, revert, quit -- then check that nothing the editor
made is left. Prints what it did and how long the engine took; saves the
window to OUTDIR/e2e-window.png.

    python dev/e2e.py IMAGE OUTDIR

IMAGE must have an engine of schema version 3 or later (`docker run --rm
IMAGE bots schema --json`); the run also prints whether the published
image passes that check. It obeys the editor's safety rules (it touches
only the container it makes, and removes it). Never give it an image or a
container someone plays on. Its lock and state go in OUTDIR, so it runs
beside an editor that is open."""

import os
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        sys.exit(__doc__)
    image, out = argv[0], Path(argv[1]).resolve()
    out.mkdir(parents=True, exist_ok=True)
    os.environ.update(QT_QPA_PLATFORM="offscreen", LSD_TREE_EDITOR_STATE=str(out / "state"))
    sys.path.insert(0, str(HERE.parent))
    from PySide6.QtCore import QSettings
    from PySide6.QtWidgets import QApplication
    from lsd_tree_editor import server
    from lsd_tree_editor.docker import LABEL_SESSION
    from lsd_tree_editor.ui import IF_THEN_OTHERWISE, MainWindow
    app = QApplication([])

    def until(cond, t=180.0):
        end = time.monotonic() + t
        while time.monotonic() < end:
            app.processEvents()
            if cond():
                return True
            time.sleep(0.02)
        return False

    s = server.Session()
    s.start()
    try:
        s.probe_image(server.DEFAULT_IMAGE)
        print(f"{server.DEFAULT_IMAGE}: accepted")
    except server.ServerError as e:
        print(f"{server.DEFAULT_IMAGE}: {e}")
    s.image = s.schema = None
    st = QSettings(str(out / "settings.ini"), QSettings.Format.IniFormat)
    st.setValue("image", image)
    w = MainWindow(s, st)
    w.ask_save_changes = lambda: "discard"
    w.show()
    w.size_for(1440, 900)
    ok = False
    try:
        assert until(lambda: s.schema is not None and w._busy == 0), w.statusBar().currentMessage()
        print(f"{image}: schema {s.schema['version']}, {len(s.schema['kinds'])} kinds")
        w.team1.setValue(2)
        w.team2.setValue(2)
        w.map.setCurrentIndex(w.map.findData("generated"))
        t0 = time.monotonic()
        w.launch()
        assert until(lambda: s.instance is not None and s.instance.state == "running" and w._busy == 0, 240), \
            w.last_report
        assert until(lambda: w.roster.rowCount() >= 4, 120), "no bots in the roster"
        print(f"running in {time.monotonic() - t0:.0f} s: {w.roster.rowCount()} bots, container {s.instance.name}")
        w.act_new.trigger()
        assert until(lambda: w.doc is not None and w._busy == 0 and w.diagram.root == "mine")
        answers = [IF_THEN_OTHERWISE[:2], ("if", ("value", "enemy_distance")), ("do", "fight"), ("do", "take_cover")]
        w.pick_from_palette = lambda entries, title: answers.pop(0)
        w.diagram.select(("mine", (0,)), emit=True)
        t0 = time.monotonic()
        w.insert_node("after")
        assert until(lambda: w._busy == 0 and not answers)
        w.panel.changed.emit(("mine", (1,)), {"op": "<", "number": 5})
        assert until(lambda: w._busy == 0)
        assert "if enemy_distance < 5" in w.text() and "else" in w.text(), w.last_report
        print(f"the block, made by the image's engine in {time.monotonic() - t0:.2f} s:\n{w.text()}")
        w.grab().save(str(out / "e2e-window.png"))
        w.apply_all()
        assert until(lambda: w.result_label.text().startswith("Applied") and w._busy == 0, 60), w.last_report
        print(w.result_label.text())
        w.scope.setCurrentIndex(0)
        w.apply_to("scope")
        assert until(lambda: w._busy == 0, 60)
        print(w.result_label.text())
        w.revert_all()
        assert until(lambda: w.result_label.text().startswith("Reverted") and w._busy == 0, 60), w.last_report
        print(w.result_label.text())
        ok = True
    finally:
        w.close()
        until(lambda: not w.isVisible(), 120)
        s.shutdown()
    mine = f"label={LABEL_SESSION}={s.id}"              # this run's, not another editor's
    left = subprocess.run(["docker", "ps", "-aq", "--filter", mine], capture_output=True, text=True).stdout.split()
    left += subprocess.run(["docker", "volume", "ls", "-q", "--filter", mine],
                           capture_output=True, text=True).stdout.split()
    print("left behind:", left or "nothing")
    return 0 if ok and not left else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
