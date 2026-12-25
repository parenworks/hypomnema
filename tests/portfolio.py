"""Exercise contract previews and the single-move approval gate on a private book."""

import datetime
import json
import os
from pathlib import Path
import subprocess
import tempfile


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    book = root / "portfolio.log"
    env.update(HYPO_DB=str(book), XDG_DATA_HOME=str(root))

    def cli(*args, fail=False):
        proc = subprocess.run([APP, *map(str, args)], env=env, cwd=root, text=True,
                              capture_output=True, timeout=30)
        assert (proc.returncode != 0) == fail, (args, proc.stderr)
        return proc.stdout

    def new(*args):
        return int(cli("record-new", *args).split()[0][1:])

    def link(row, role, target):
        cli("record-link", row, role, target)

    def review():
        return json.loads(cli("portfolio-json", *proposal))

    today = datetime.date.today()
    monday = today + datetime.timedelta(days=7 - today.weekday())
    tuesday = monday + datetime.timedelta(days=1)
    wednesday = tuesday + datetime.timedelta(days=1)
    friday = monday + datetime.timedelta(days=4)
    scope = new("portfolio", "Studio")
    project = new("project", "Survey", "commercial=5", "strategic=3", "risk=4", f"due={friday}")
    other = new("project", "Outside")
    admin = new("project", "Admin")
    link(scope, "project", project)
    link(scope, "project", admin)
    alex = new("person", "Alex", "capacity=420")
    bo = new("person", "Bo", "capacity=360")
    link(project, "member", bo)
    work = new("work-item", "Survey visit", f"start={monday}", "effort=360")
    link(work, "project", project)
    link(work, "assignee", alex)
    ext = new("work-item", "External", f"start={monday}", "effort=90")
    link(ext, "project", other)
    link(ext, "assignee", alex)
    proposal = [scope, monday, 7, alex, "12", 420, "600.50 GBP"]
    original = book.read_bytes()
    report = review()
    load = report["load"]
    assert (load["before"], load["extra"], load["after"]) == (30, 420, 450)
    assert load["days"] == 2 and load["clashes"] == 1 and load["fee"] == "1201.00 GBP"
    assert len(load["conflicts"]) == 1 and len(load["conflicts"][0]["work"]) == 2
    assert [p["id"] for p in report["projects"]] == [project, admin]
    assert report["projects"][0]["score"] == 30 + 15 + 12 + report["projects"][0]["urgency"] * 4 + 10
    assert report["projects"][1]["unknown"] == 0 and report["projects"][1]["risk"] == -1
    assert [(m["id"], m["target"]) for m in report["moves"]] == [(work, str(wednesday)), (work, f"person:{bo}")]
    assert "1201.00 GBP" in cli("portfolio", *proposal)
    for value in ("0 GBP", "600.123 GBP"):
        cli("portfolio", *proposal[:-1], value, fail=True)
    cli("portfolio", *proposal[:4], "11", 420, "600 GBP", fail=True)
    cli("portfolio", scope, monday, 367, fail=True)
    cli("record-set", project, "risk", 6, fail=True)
    cli("level-apply", report["basis"], work, tuesday, *proposal, fail=True)
    assert book.read_bytes() == original
    print("PASS: read-only offers, independent choices, outside bookings and project scores")

    cli("record-set", bo, "holidays", monday)
    cli("level-apply", report["basis"], work, f"person:{bo}", *proposal, fail=True)
    assert len(review()["moves"]) == 1
    successor = new("work-item", "Outside milestone", "category=milestone", f"start={tuesday}")
    link(successor, "project", other)
    link(successor, "depends-on", work)
    assert not review()["moves"]
    cli("record-unlink", successor, "depends-on", work)
    cli("record-set", work, "due", tuesday)
    assert not review()["moves"]
    cli("record-clear", work, "due")
    cli("level-apply", review()["basis"], work, wednesday, *proposal)
    assert f"start (date): {wednesday}" in cli("record", work)
    assert not review()["moves"]
    cli("record-set", work, "start", monday)
    cli("record-clear", bo, "holidays")
    cli("level-apply", review()["basis"], work, f"person:{bo}", *proposal)
    row = cli("record", work)
    assert f"assignee -> #{bo}" in row and f"assignee -> #{alex}\n" not in row
    assert f"start (date): {monday}" in row
    assert json.loads(cli("capacity-json", "all", monday, 7))["excess"] == 0
    print("PASS: stale review, leave, external successor, deadlines and atomic single-move approval")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        exercise(Path(folder))
