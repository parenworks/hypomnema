"""Offline application tests with two notebooks and a local tracking branch."""

import json
import os
from pathlib import Path
import subprocess
import tempfile


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith(("HYPO_", "GIT_"))}
    env.update(HYPO_DB=str(root / "book.log"), GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")

    def cli(*args, fail=False, **settings):
        result = subprocess.run([APP, *args], env={**env, **settings}, text=True,
                                capture_output=True, cwd=root, timeout=30)
        assert fail == (result.returncode != 0), (args, result.stderr)
        return result.stdout

    def git(*args):
        subprocess.run(["git", "-c", "user.email=test@example.org", "-c", "user.name=Test", *args],
                       cwd=root / "checkout", env=env, check=True, capture_output=True)

    cli("keygen", root / "key")
    env["HYPO_KEY_FILE"] = str(root / "key")
    trusted = APP.parents[1] / "examples/fieldwork/load.lisp"
    cli("module-enable", "fieldwork", HYPO_EXTENSIONS=str(trusted))
    site = cli("record-new", "site", "North quay").split()[0]
    station = cli("record-new", "station", "Marker").split()[0]
    cli("record-link", station, "site", site)
    reading = cli("record-new", "reading", "Sounding", "depth=8.2 m").split()[0]
    cli("record-link", reading, "station", station)
    cli("record-set", reading, "state", "checked", fail=True)
    cli("record-set", station, "state", "installed")
    cli("record-set", reading, "state", "checked")
    cli("record-set", reading, "state", "filed", fail=True)
    assert f"Sounding at {station}: 8.2 m" in cli("home")
    cli("module-enable", "development")
    row, revision = cli("record-new", "repository", "Sample").split()[:2]
    repo = root / "checkout"
    repo.mkdir()
    git("init", "-b", "main")
    git("commit", "--allow-empty", "-m", "Start")
    git("branch", "baseline")
    git("branch", "--set-upstream-to=baseline")
    git("commit", "--allow-empty", "-m", "Local work")
    saved = cli("module-git", row, revision, repo)
    assert "ahead (integer): 1" in saved
    fields = json.loads(cli("module-json", "development"))["apps"][0]["items"][0]["fields"]
    observation = {name: value for name, _, value in fields}
    assert observation["branch"] == "main" and observation["upstream"] == "baseline"
    assert observation["commit"] == subprocess.check_output(
        ["git", "rev-parse", "HEAD"], cwd=repo, env=env, text=True).strip()
    assert "Publish" in cli("home")
    cli("record-set", row, "tests", "pass")
    git("commit", "--allow-empty", "-m", "New revision")
    saved = cli("module-git", row, cli("record", row).split()[1], repo)
    assert "tests (text): pass" not in saved
    (repo / "private.txt").write_text("Do not store this")
    cli("module-git", row, revision, repo, fail=True)
    cli("module-git", row, saved.split()[1], repo)
    assert "Review edits" in cli("home")
    assert "Publish" in cli("module-report", "development", saved.split()[1])
    for private in ("private.txt", str(repo), "Do not store this"):
        assert private not in cli("module-json")
    cli("module-enable", "research")
    pub = cli("record-new", "publication", "Estuary", "year=2026", "authors=Lee").split()[0]
    claim = cli("record-new", "claim", "Salinity").split()[0]
    cli("record-link", claim, "contradicts", pub)
    assert json.loads(cli("module-csl"))[0]["issued"]["date-parts"] == [[2026]]
    assert "Contrary 1" in cli("module-report", "research")
    cli("module-hide", "research")
    assert "Salinity" not in cli("home")
    local = root / "lab.json"
    spec = {"id": "water", "label": "Water", "version": 1, "requires": "research",
            "entities": [{"kind": "sample-site", "states": "draft checked",
                          "fields": "!claim:@claim depth:quantity", "template": "{title} at {depth}"}]}
    local.write_text(json.dumps(spec))
    cli("module-preview", local)
    cli("module-info", "water", fail=True)
    cli("module-install", local)
    cli("module-disable", "research", fail=True)
    point = cli("record-new", "sample-site", "Station", "depth=0.35 m").split()[0]
    cli("record-set", point, "state", "checked", fail=True)
    cli("record-link", point, "claim", claim)
    cli("record-set", point, "state", "checked")
    draft = cli("module-draft", "water").split()[0]
    assert "Station at 0.35 m" in cli("show", draft)
    cli("module-disable", "water")
    cli("record-set", point, "depth", "1 m", fail=True)
    cli("record-new", "sample-site", "Wrong book", HYPO_DB=str(root / "other.log"), fail=True)
    cli("export-all", root / "export")
    assert "0.35 m" in (root / "export/records.json").read_text()
    assert "water" in (root / "export/applications.json").read_text()
    cli("copy-without", draft, root / "subset")
    cli("module-enable", "water", HYPO_DB=str(root / "subset/book.log"))
    assert "Station at 0.35 m" in cli("home", HYPO_DB=str(root / "subset/book.log"))
    archive = cli("backup", root).strip().removeprefix("Verified ")
    cli("restore-copy", archive, root / "recovered")
    assert cli("module-history") == cli("module-history", HYPO_DB=str(root / "recovered/book.log"))
    cli("module-enable", "water", HYPO_DB=str(root / "recovered/book.log"))
    assert "Station at 0.35 m" in cli("home", HYPO_DB=str(root / "recovered/book.log"))
    print("PASS: local Git observations, evidence, designer definitions, export, subset and encrypted recovery")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(directory))
