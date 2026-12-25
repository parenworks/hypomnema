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
    second, v2 = cli("record-new", "repository", "Shared toolkit").split()[:2]
    v1 = cli("record-link", row, "depends", second).split()[1]
    git("commit", "--allow-empty", "-m", "Next build")
    before = cli("module-json", "development")
    cli("module-git", row, v1, repo, second, v2, root / "missing", fail=True)
    cli("module-git", row, v1, repo, second, revision, repo, fail=True)
    assert before == cli("module-json", "development")
    cli("module-git", row, v1, repo, second, v2, repo)
    assert cli("record", row).split()[1] == cli("record", second).split()[1]
    session = cli("record-new", "session", "Plotting", "next=Check scale").split()[0]
    cli("record-link", session, "repository", row)
    assert "Resume Plotting / Check scale" in cli("module-review", "development")
    release = cli("record-new", "release", "Winter", "version=1.0", "tests=pass").split()[0]
    cli("record-link", release, "repository", row)
    defect = cli("record-new", "defect", "Bad units").split()[0]
    point = cli("record-link", defect, "repository", second).split()[1]
    review = cli("module-review", "development")
    assert "2 repositories / 1 unverified defect" in review and "Verify defect: Bad units" in review
    for stage in ("reproduced", "fixed", "verified"):
        cli("record-set", defect, "state", stage)
    assert "Verify defect" not in cli("module-review", "development")
    assert "Verify defect" in cli("module-review", "development", point)
    cli("record-set", row, "tests", "pass")
    cli("record-set", row, "commit", "manual")
    assert "tests (text)" not in cli("record", row)
    cli("module-enable", "research")
    pub = cli("record-new", "publication", "Estuary", "year=2026", "authors=Lee").split()[0]
    claim = cli("record-new", "claim", "Salinity").split()[0]
    cli("record-link", claim, "contradicts", pub)
    assert json.loads(cli("module-csl"))[0]["issued"]["date-parts"] == [[2026]]
    assert "Contrary 1" in cli("module-report", "research")
    book = cli("record-new", "book", "Water atlas", "isbn=123").split()[0]
    author = cli("record-new", "author", "Sam Lee").split()[0]
    cli("record-link", book, "author", author)
    bib = cli("record-new", "bibliography", "Survey sources").split()[0]
    assert json.loads(cli("module-csl", bib)) == []
    first_list = cli("record-link", bib, "book", book).split()[1]
    cli("record-link", bib, "includes", pub)
    cli("module-csl", claim, fail=True)
    assert {c["type"] for c in json.loads(cli("module-csl", bib))} == {"article-journal", "book"}
    earlier = json.loads(cli("module-csl", bib, first_list))
    assert len(earlier) == 1 and earlier[0]["author"] == [{"literal": "Sam Lee"}]
    quote = cli("record-new", "quotation", "Core sample", "excerpt=Salt crystals", "page=17").split()[0]
    cli("record-link", quote, "claim", claim)
    assert "Unattributed quotation" in cli("module-review", "research")
    cli("record-link", quote, "source", pub)
    assert "p. 17: Salt crystals" in cli("module-review", "research")
    cli("record-link", claim, "supports", pub)
    assert "Check source roles" in cli("module-review", "research")
    cli("module-enable", "inspections")
    inspection = cli("record-new", "inspection", "Bay", "due=2099-01-01").split()[0]
    person = cli("record-new", "person", "Inspector").split()[0]
    cert = cli("record-new", "qualification", "Marine", "due=2098-12-31").split()[0]
    cli("record-link", cert, "holder", person)
    for stage in ("assessed", "authorised"):
        cli("record-set", cert, "state", stage)
    cli("record-link", inspection, "inspector", person)
    cli("record-link", inspection, "qualification", cert)
    assert "no linked authorisation" in cli("module-review", "inspections")
    cli("record-set", cert, "due", "2099-01-01")
    assert "no linked authorisation" not in cli("module-review", "inspections")
    issue = cli("record-new", "finding", "Loose rail", "severity=high", "due=2001-05-05").split()[0]
    cli("record-link", issue, "inspection", inspection)
    check = cli("module-review", "inspections")
    assert "1 of 1 findings open" in check and "Loose rail" in check and "(overdue)" in check
    cli("record-set", issue, "responsible", "Operator")
    cli("record-set", issue, "action", "Repair")
    cli("record-set", issue, "evidence", "Visit note")
    for stage in ("assigned", "corrected", "verified"):
        cli("record-set", issue, "state", stage)
    assert "0 of 1 findings open" in cli("module-review", "inspections")
    cli("module-enable", "consultancy")
    invoice = cli("record-new", "invoice", "Visit", "amount=100.00 GBP", "due=2001-01-01").split()[0]
    cli("record-set", invoice, "state", "issued")
    time = cli("record-new", "time-entry", "Survey", "minutes=90", "rate=12.25 GBP").split()[0]
    cli("record-link", invoice, "time", time)
    paid = cli("record-new", "payment", "Deposit", "amount=30.20 GBP").split()[0]
    original = cli("record-link", paid, "invoice", invoice).split()[1]
    check = cli("module-review", "consultancy")
    assert "Overdue" in check and "balance 69.80 GBP" in check and "Included lines 18.38 GBP" in check
    cli("record-set", invoice, "state", "paid")
    assert "Paid status mismatch" in cli("module-review", "consultancy")
    cli("record-set", paid, "amount", "100.00 EUR")
    assert "Currency mismatch" in cli("module-review", "consultancy")
    cli("record-set", paid, "amount", "100.00 GBP")
    assert "Settled" in cli("module-review", "consultancy")
    second_invoice = cli("record-new", "invoice", "Other", "amount=12.00 GBP").split()[0]
    cli("record-link", paid, "invoice", second_invoice)
    check = cli("module-review", "consultancy")
    assert check.count("Shared payment excluded") == 2 and "received 100.00 GBP" not in check
    assert "balance 69.80 GBP" in cli("module-review", "consultancy", original)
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
    assert cli("module-review", "consultancy", original, HYPO_DB=str(root / "recovered/book.log")) == cli(
        "module-review", "consultancy", original)
    assert cli("module-history") == cli("module-history", HYPO_DB=str(root / "recovered/book.log"))
    cli("module-enable", "water", HYPO_DB=str(root / "recovered/book.log"))
    assert "Station at 0.35 m" in cli("home", HYPO_DB=str(root / "recovered/book.log"))
    print("PASS: batch Git, releases, evidence, bibliography, inspections, invoices, designer, export and recovery")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(directory))
