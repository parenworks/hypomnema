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

    def run(*args, fail=False, stdin=None, **settings):
        proc = subprocess.run([APP, *args], env={**env, **settings}, capture_output=True,
                              text=True, input=stdin, timeout=25, cwd=root)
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
    sandbox = {"HYPO_DB": str(root / "library-test.log")}
    run("note", "Tides", "Unpublished observations", **sandbox)
    run("tags", "1", "water/sea", **sandbox)
    rev = run("attach", "1", data, **sandbox).split()[1]
    run("duplicate", "1", "b1", "Outdated", fail=True, **sandbox)
    copy, version = run("duplicate", "1", rev, "Second survey", **sandbox).split()[:2]
    hits = json.loads(run("search-json", stdin="#water\n", **sandbox))
    assert len(hits) == 2 and all(set(row) == {"id", "title", "revision"} for row in hits)
    run("detach", copy, version, "sample.bin", **sandbox)
    assert "sample.bin" not in run("attachments", copy, **sandbox)
    assert "sample.bin" in run("attachments", "1", **sandbox)
    print("PASS: duplicate, scoped search and independent attachment revisions")
    desk = {"HYPO_DB": str(root / "desk.log"), "HYPO_KEY_FILE": str(key)}
    assert not json.loads(run("dashboard-json", **desk))["items"]
    run("opportunity", "Survey", "Private contact", **desk)
    before = json.loads(run("dashboard-json", **desk))
    assert before["counts"]["attention"] == 1 and before["items"][0]["reason"] == "no-action"
    run("follow-up", "1", "Phone call", datetime.date.today().isoformat(), "09:30", **desk)
    report = json.loads(run("dashboard-json", **desk))
    assert report["counts"] == {"all": 2, "today": 1, "soon": 0, "overdue": 0, "attention": 0}
    assert report["basis"] > before["basis"] and "Private contact" not in json.dumps(report)
    assert "Phone call" in run("dashboard", **desk)
    assert report == json.loads(run("dashboard-json", **desk))
    print("PASS: encrypted dashboard, follow-up state and read-only snapshot")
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
    rev = run("show", "1").split()[1]
    trash_rev = run("trash", "1", rev).split()[1]
    assert "Project notes" not in run("list") and "Project notes" not in run("agenda")
    assert "Project notes" in run("trash") and "Alpha text" in run("show", "1", rev)
    run("untrash", "1", rev, fail=True)
    trash_archive = run("backup").strip().removeprefix("Verified ")
    run("restore-copy", trash_archive, root / "trash-recovery")
    recovered_db = str(root / "trash-recovery" / "book.log")
    assert "Project notes" in run("trash", HYPO_DB=recovered_db)
    run("untrash", "1", trash_rev, HYPO_DB=recovered_db)
    run("extract", "1", "sample.bin", root / "recovered-from-trash", HYPO_DB=recovered_db)
    assert (root / "recovered-from-trash").read_bytes() == data.read_bytes()
    run("untrash", "1", trash_rev)
    assert "Project notes" in run("agenda") and "Project notes" not in run("trash")
    print("PASS: Trash, stale restore, attachment and schedule recovery from encrypted backup")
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
    catalog = json.dumps([["Atlas", "/private/Atlas", 41, [["ADR 0004", 50]]], ["Other", "/other", 12, []]])
    assert "/private" not in run("dev-catalog", stdin=catalog)
    run("dev-link", "1", "12", "50", stdin=catalog, fail=True)
    run("dev-link", "1", "41", "50", stdin=catalog)
    run("dev-sextant", "1", "/example/main.lisp", "10", "6")
    run("dev-sextant", "1", "relative", "10", "6", fail=True)
    excerpt = "IRC Demo #test | 2026-12-20T18:30:00.000Z | <alex> [[hypo:123][Inert]]"
    review = run("dev-caline", "1", stdin=excerpt).split()[-1]
    assert "Inert" not in run("dev-links", "1")
    run("dev-caline", "1", review, stdin=excerpt + " edited", fail=True)
    run("dev-caline", "1", review, stdin=excerpt + "\nextra", fail=True)
    run("dev-caline", "1", review, stdin=excerpt)
    links = run("dev-links", "1")
    assert excerpt in links and "ADR 0004" in links and "/example/main.lisp:10:6" in links
    assert "Project notes" in run("search", ":dev/decision/41")
    assert "/private" not in links and "Inert" not in run("show", "1")
    run("dev-unlink", "1", links.split()[0])
    assert "ADR" not in run("dev-links", "1")
    ext.write_text('''(in-package #:hypomnema.extensions)
(define-record-type volume "Book" (pages :integer) (author :relation person))
(extend-record-type person (birth-year :integer))
(define-record-view long-books "Long books" (rows)
  (remove-if-not (lambda (r) (> (or (record-value r "pages") 0) 300)) rows))''')
    env.update(HYPO_EXTENSIONS=str(ext))
    author = run("record-new", "person", "Alex", "birth-year=1987").split()[0]
    volume = run("record-new", "volume", "Collected papers", "pages=352").split()[0]
    run("record-new", "volume", "Short story", "pages=30")
    run("record-link", volume, "author", author)
    run("record-link", volume, "document", "1")
    run("record-link", volume, "document", other)
    assert "Collected papers" in run("note-records", other)
    assert "Project notes" in run("record-notes", volume)
    selected = run("record-view", "long-books")
    assert volume in selected and "Short story" not in selected and "Alex" not in selected
    state = json.loads(run("desktop-stdio", stdin='{"op":"refresh"}\n'))
    assert state["recordViews"][0]["ids"] == [int(volume[1:])]
    assert {r["key"] for r in state["recordTypes"]} == {
        "subject", "project", "person", "work-item", "programme", "portfolio", "volume"}
    assert b"Collected papers" not in encrypted.read_bytes()
    run("backup", root)
    record_archive, = root.glob("hypomnema-*.kdb")
    run("restore-copy", record_archive, root / "with-records")
    assert volume in run("record-view", "long-books", HYPO_DB=str(root / "with-records/book.log"))
    env.pop("HYPO_EXTENSIONS")
    assert "birth-year" not in run("record-types")
    assert "birth-year (integer): 1987" in run("record", author)
    assert "pages (integer): 352" in run("record", volume)
    run("record-set", volume, "pages", "30", fail=True)
    run("copy-without", "1", root / "subset")
    env.update(HYPO_DB=str(root / "subset/book.log"))
    run("export-all", root / "subset-export")
    data = json.loads((root / "subset-export/records.json").read_text())
    row, = [r for r in data if r["title"] == "Collected papers"]
    assert sorted(row["links"]) == [["author", int(author[1:])], ["document", int(other[1:])]]
    assert "Second" in run("record-notes", volume)
    print("PASS: reviewed references, typed records, extension views, archive and subset export")
    programme = run("record-new", "programme", "River basin").split()[0]
    project = run("record-new", "project", "River atlas").split()[0]
    run("record-link", project, "programme", programme)
    survey = run("work-add", project, "milestone", "Field survey", "2027-02-01").split()[0]
    chart = run("work-add", project, "deliverable", "Print charts").split()[0]
    run("record-link", chart, "depends-on", survey)
    run("record-link", chart, "assignee", author)
    run("record-set", chart, "state", "done", fail=True)
    assert "blocked  deliverable" in run("work", "board", programme)
    assert "Alex" in run("work", "list", project)
    dates = run("work", "schedule")
    assert dates.index("Field survey") < dates.index("Print charts")
    run("record-set", survey, "state", "done")
    assert "ready  deliverable" in run("work", "board", project)
    print("PASS: programme, project, blockers, assignments and schedule")
    org = run("organisation", "Coast Works").split()[0]
    site = run("facility", "Quay", "", "", org).split()[0]
    notice = run("resource", "Job board", "", "", org).split()[0]
    lead = run("opportunity", "Survey lead", "", "Research").split()[0]
    run("relate", lead, "facility", notice, fail=True)
    run("relate", lead, "facility", site)
    run("record-link", project, "document", lead)
    run("record-link", programme, "document", lead)
    run("crm-review", lead, "listing", "2027-01-01", "Job board", "Local field work", "Check terms")
    run("log-contact", lead, "Enquiry recorded")
    run("follow-up", lead, "Confirm dates", "2027-01-02")
    assert "Survey lead" in run("search", "Local field work")
    assert "Quay" in run("crm", lead) and "Enquiry recorded" in run("show", lead)
    directory = run("crm-project", programme)
    assert directory.count("Survey lead") == 1 and "Confirm dates" in directory
    archive = run("backup", root).strip().removeprefix("Verified ")
    run("restore-copy", archive, root / "crm-copy")
    assert run("crm-project", programme, HYPO_DB=str(root / "crm-copy/book.log"),
               HYPO_KEY_FILE=str(key)) == directory
    print("PASS: reviewed listings, facility links, project directory and encrypted recovery")
    mail = ("Received: gateway\r\nReceived: relay\r\nFrom: Sam <sam@example.org>\r\n"
            "Subject: Map review\r\n\r\n[[hypo:1]]\r\n- [ ] Private text")
    run("request-mail", project, stdin="Content-Type: multipart/mixed\n" + mail, fail=True)
    run("request-mail", project, stdin="From: Pat\n" + mail, fail=True)
    key_id, rev = run("request-mail", project, "deliverable", "2027-02-02", "Triage,Cost", org,
                      stdin=mail).split()[:2]
    assert "Map review" in run("requests") and "Private text" in run("request", key_id)
    run("copy-without", org, root / "without-contact")
    subset = str(root / "without-contact/book.log")
    assert "Contact #" not in run("request", key_id, HYPO_DB=subset)
    checked = run("request-approve", key_id, rev).split()[1]
    run("request-approve", key_id, rev, fail=True)
    assert "Map review" not in run("work")
    approved = run("request-approve", key_id, checked)
    assert "approved" in approved and "Map review" in run("work")
    run("request-approve", key_id, checked, fail=True)
    assert "Cost" in run("request", key_id, checked) and not run("requests").strip()
    report = json.loads(run("report-json", programme, "now", checked))
    assert report["before"]["pending"] == 1 and report["pending"] == 0
    assert report["before"]["total"] + 1 == report["total"]
    assert "Private text" not in json.dumps(report) and "Private text" not in run("show", key_id)
    archive = run("backup", root).strip().removeprefix("Verified ")
    run("restore-copy", archive, root / "report-copy")
    copied = str(root / "report-copy/book.log")
    assert json.loads(run("report-json", programme, "now", checked, HYPO_DB=copied)) == report
    assert "Private text" in run("request", key_id, HYPO_DB=copied)
    assert b"Private text" not in Path(copied).with_suffix(".ckpt").read_bytes()
    print("PASS: correspondence review, atomic approval, historical comparisons and encrypted recovery")
    print("PASS: library, reminders, CalDAV fixture, NAS fallback, archive integrity, encrypted recovery, export")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        exercise(Path(tmp))
