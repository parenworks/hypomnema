"""Offline cross-process tests. No real desktop alerts, NAS or CalDAV traffic."""

import datetime
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(root):
    key = root / "private.key"
    db = root / "source.log"
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env.update(HYPO_DB=str(db), PATH=str(root) + os.pathsep + env["PATH"])

    def run(*args, fail=False, **settings):
        proc = subprocess.run([APP, *args], env={**env, **settings}, capture_output=True,
                              text=True, timeout=25, cwd=root)
        assert (proc.returncode != 0) == fail, (args, proc.returncode, proc.stderr)
        return proc.stdout

    def stub(name, code):
        path = root / name
        path.write_text("#!/bin/sh\nset -eu\n" + code)
        path.chmod(0o700)

    stub("notify-send", 'echo "$*" >> delivered\n')
    stub("zenity", 'echo "$*" >> dialogs\nexit "${DIALOG_STATUS:-5}"\n')
    stub("curl", "cat reply.xml\n")
    run("keygen", key)
    assert key.stat().st_mode & 0o077 == 0
    run("keygen", key, fail=True)
    run("keygen", root / "other.key")
    env["HYPO_BACKUP_KEY_FILE"] = str(key)
    run("note", "Project notes", "Alpha text")
    with db.with_suffix(".kairos-lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        with subprocess.Popen([APP, "desktop-stdio"], env=env, text=True, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, cwd=root) as desktop:
            desktop.stdin.write('{"op":"refresh"}\n')
            desktop.stdin.flush()
            time.sleep(0.12)
            fcntl.flock(lock, fcntl.LOCK_UN)
            response, _ = desktop.communicate(timeout=25)
            assert json.loads(response)["note"]["title"] == "Project notes"
    run("tags", "1", "work/lisp")
    run("collection", "1", "Writing/Ideas")
    run("pin", "1")
    run("favorite", "1")
    run("save-search", "work", "#work")
    assert "Project notes" in run("saved", "work")
    assert "Project notes" in run("search", "@Writing")
    assert "Project notes" in run("search", ":favorites")
    other = run("note", "Second", "[[hypo:1#2][Alpha]]").split()[0]
    assert "Second" in run("backlinks", "1")
    assert "Project notes" not in run("orphans")
    run("schedule", "1", datetime.date.today().isoformat(), "00:00", "daily", "~0")
    assert "Project notes" in run("reminders")
    run("reminders", "notify")
    run("reminders", "notify")
    assert (root / "delivered").read_text().count("Project notes") == 1
    assert not (root / "dialogs").exists()
    stub("notify-send", "exit 1\n")
    run("schedule", other, datetime.date.today().isoformat(), "00:00", "~0")
    run("reminders", "notify", DIALOG_STATUS="1", fail=True)
    assert "Second" in run("reminders")
    run("reminders", "notify")
    assert "Second" not in run("reminders")
    assert (root / "dialogs").read_text().count("Second") == 2
    (root / "reply.xml").write_text(
        '<d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
        '<c:calendar-data>BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:example@cal\n'
        'DTSTART:20300123T100000\nSUMMARY:Remote entry\n'
        'RRULE:FREQ=WEEKLY;UNTIL=20300206T100000\nEXDATE:20300130T100000\nEND:VEVENT\nEND:VCALENDAR'
        '</c:calendar-data></d:multistatus>')
    assert "Remote entry" in run("caldav", "https://example.invalid/")
    assert "Remote entry" not in run("list")
    run("caldav", "https://example.invalid/", "apply")
    assert "Remote entry" in run("list")
    assert "Remote entry" not in run("week", "2030-01-30")
    assert "Remote entry" in run("week", "2030-02-06")
    assert "Remote entry" not in run("week", "2030-02-13")
    assert not run("caldav", "https://example.invalid/").strip()
    data = root / "sample.bin"
    data.write_bytes(bytes(range(256)) * 3)
    run("attach", "1", data)
    run("attach", "1", data, fail=True)
    run("backup", HYPO_NAS=str(root / "not-mounted"), fail=True)
    directory = Path(str(db) + ".backups")
    archive, = directory.glob("*.kdb")
    run("backup")
    assert list(directory.glob("*.kdb")) == [archive]
    assert b"Alpha text" not in archive.read_bytes()
    assert "Verified" in run("verify", archive)
    run("verify", archive, HYPO_BACKUP_KEY_FILE=str(root / "other.key"), fail=True)
    damaged = root / "bad.kdb"
    damaged.write_bytes(archive.read_bytes()[:-12])
    run("verify", damaged, fail=True)
    run("restore-copy", archive, root / "restored")
    run("restore-copy", archive, root / "restored", fail=True)
    encrypted = root / "restored" / "book.log"
    run("list", HYPO_DB=str(encrypted), fail=True)
    env.update(HYPO_DB=str(encrypted), HYPO_KEY_FILE=str(key))
    assert "Alpha text" in run("show", "1")
    run("extract", "1", "sample.bin", root / "recovered")
    assert (root / "recovered").read_bytes() == data.read_bytes()
    run("append", "1", "Encrypted marker")
    assert b"Encrypted marker" not in encrypted.read_bytes()
    run("restore", "1", "1")
    assert "Encrypted marker" not in run("show", "1")
    assert "sample.bin" not in run("attachments", "1")
    run("copy-without", "1", root / "reduced")
    reduced = str(root / "reduced" / "book.log")
    assert "Project notes" not in run("list", HYPO_DB=reduced)
    assert "Second" in run("show", other, HYPO_DB=reduced)
    run("export-all", root / "export")
    assert len(json.loads((root / "export" / "index.json").read_text())) == 3
    assert "Project notes" in run("list")
    ext = root / "tools.lisp"
    ext.write_text('''(in-package #:hypomnema.extensions)
(define-command related "Related" (book note)
  (create-note book "Related" :text (reference note)))
(define-sidebar-view papers "Papers" (notes) (library-filter notes "#work"))''')
    assert "Related" not in run("commands")
    assert "related" in run("commands", HYPO_EXTENSIONS=str(ext))
    assert "papers" in run("views", HYPO_EXTENSIONS=str(ext))
    assert not run("views").strip()
    run("views", HYPO_EXTENSIONS="tools.lisp", fail=True)
    run("run", "related", "1", HYPO_EXTENSIONS=str(ext))
    assert "Related" in run("backlinks", "1")
    ext.write_text('''(in-package #:hypomnema.extensions)
(defclass linked (sidebar-view) ())
(defmethod select-documents ((v linked) notes)
  (remove-if-not (lambda (n) (links n)) notes))
(register-extension (make-instance 'linked :identifier "linked" :label "Links"))''')
    assert "Related" in run("view", "linked", HYPO_EXTENSIONS=str(ext))
    ext.write_text('''(in-package #:hypomnema.extensions)
(define-sidebar-view invalid "Invalid" (notes) (declare (ignore notes)) (list 7))''')
    run("view", "invalid", HYPO_EXTENSIONS=str(ext), fail=True)
    print("PASS: library, reminders, CalDAV fixture, NAS fallback, archive integrity, encrypted recovery, export")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        exercise(Path(tmp))
