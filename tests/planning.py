"""General project scheduling and shared development and client commitments."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env["HYPO_DB"] = str(root / "book.log")
    env["XDG_DATA_HOME"] = str(root / "data")

    def cli(*args, text=None, fail=False):
        result = subprocess.run([APP, *map(str, args)], env=env, cwd=root, text=True, input=text,
                                capture_output=True, timeout=30)
        assert (result.returncode != 0) == fail, (args, result.stderr)
        return result.stdout

    def new(*args):
        return int(cli("record-new", *args).split()[0][1:])

    def link(row, role, target, **options):
        return cli("record-link", row, role, target, **options)

    def work(project, name, *fields):
        row = new("work-item", name, *fields)
        link(row, "project", project)
        return row

    def view(*args):
        return json.loads(cli("forecast-json", *args))

    assert view()["items"] == []
    group = new("programme", "Harbour renewal")
    pier = new("project", "Repair pier", "start=2027-01-08", "holidays=2027-01-11",
               "due=2027-01-12", "budget=500.00 GBP")
    app = new("project", "Chart release", "start=2027-01-08")
    for project in (pier, app):
        link(project, "programme", group)
    lead = new("person", "Sam", "capacity=420")
    prep = work(pier, "Cut timber", "duration=2", "effort=720", "estimate=110 GBP", "remaining=100 GBP",
                "actual=65 GBP", "percent=50")
    order = work(pier, "Buy bolts", "estimate=20 EUR")
    fit = work(pier, "Fit boards", "duration=2", "due=2027-01-13")
    handover = work(pier, "Sign off", "category=milestone")
    build = work(app, "Build packages", "effort=120")
    link(prep, "assignee", lead)
    link(build, "assignee", lead)
    link(fit, "depends-on", prep)
    link(fit, "depends-on", order)
    link(handover, "depends-on", fit)
    link(order, "parent", prep)
    link(prep, "parent", order, fail=True)
    link(order, "parent", fit, fail=True)
    link(handover, "project", app)
    for field, bad in (("duration", "0"), ("percent", "101"), ("weekdays", "00"), ("holidays", "2027-02-30")):
        cli("record-set", fit, field, bad, fail=True)
    plan = view(pier)
    cards = {c["id"]: c for c in plan["items"]}
    assert plan["finish"] == "2027-01-14" and plan["late"] == 1
    assert cards[prep]["finish"] == "2027-01-12" and cards[fit]["start"] == "2027-01-13"
    assert cards[fit]["late"] == 1 and cards[handover]["duration"] == 0
    assert cards[order]["depth"] == 1 and cards[order]["float"] == 1 and plan["critical"] == 3
    assert len(plan["conflicts"]) == 1 and "480 of 420" in plan["conflicts"][0]
    assert "Build packages" in plan["conflicts"][0] and build not in cards
    assert len(plan["costs"]) == 2 and any("EV 55.00 GBP / CV -10.00 GBP" in s for s in plan["costs"])
    assert any("EAC 165.00 GBP" in s for s in plan["costs"])
    assert len(view(group)["items"]) == 5 and view(app)["finish"] == plan["finish"]
    portfolio = new("portfolio", "Advisory")
    second = new("portfolio", "Engineering")
    link(portfolio, "project", pier)
    link(second, "project", pier)
    link(second, "programme", group)
    link(second, "programme", pier, fail=True)
    idle = new("person", "Rae", "capacity=300", "weekdays=15")
    link(portfolio, "member", idle)
    link(pier, "member", idle)
    assert len(view(second)["items"]) == 5 and len(view(second)["projects"]) == 2
    assert len(view(portfolio)["items"]) == 4
    assert json.loads(cli("report-json", second))["total"] == 5
    assert "Build packages" not in cli("work", "list", portfolio)
    assert "Build packages" in cli("work", "list", second)

    def capacity(*args):
        return json.loads(cli("capacity-json", *args))

    window = ("2027-01-08", 7)
    load = capacity(portfolio, *window)
    rae, sam = load["people"]
    assert rae["id"] == idle and rae["free"] == rae["capacity"] == 600
    assert sam["id"] == lead and sam["inside"] == 720 and sam["outside"] == 120
    assert sam["capacity"] == 2100 and sam["booked"] == 840
    assert sam["free"] == 1320 and sam["excess"] == 60 and load["conflicts"] == 1
    assert sam["days"][0]["excess"] == 60 and sam["days"][1]["capacity"] == 0
    assert {r["id"] for r in load["unassigned"]} == {fit, order}
    assert "Build packages" in cli("capacity", portfolio, *window)
    combined = capacity(second, *window)["people"][1]
    assert combined["outside"] == 0 and combined["inside"] == sam["booked"]
    for field, value in (("weekdays", "112"), ("holidays", "2027-02-29"), ("capacity", "1500")):
        cli("record-set", lead, field, value, fail=True)
    cli("capacity", portfolio, "2027-01-08", "367", fail=True)
    cli("capacity", lead, fail=True)
    cli("record-set", lead, "holidays", "2027-01-12")
    assert capacity(portfolio, *window)["excess"] == 420
    assert len(view(portfolio)["conflicts"]) == 2
    cli("record-unlink", portfolio, "project", pier)
    assert capacity(portfolio, *window)["people"] == [rae]
    assert capacity(portfolio, *window, "b" + str(load["basis"])) == load
    cli("record-clear", lead, "holidays")
    print("PASS: overlapping portfolios, outside work, idle members, leave and historical capacity")
    plan = view(pier)
    basis = "b" + str(plan["basis"])
    saved = cli("forecast-save", pier, "Agreed start")
    assert basis in saved and "Cut timber" in cli("show", saved.split()[0])
    cli("record-set", fit, "duration", 3)
    comparison = view(pier, "now", basis)
    assert comparison["finish"] == "2027-01-15" and comparison["previousFinish"] == "2027-01-14"
    assert len(comparison["changes"]) == 2 and view(pier, basis)["items"] == plan["items"]
    cli("record-set", build, "state", "done")
    assert view(pier)["conflicts"] == []
    cli("record-set", fit, "weekdays", "67")
    assert view(pier)["finish"] == "2027-01-25"
    assert len(view(group)["projects"]) == 2
    print("PASS: work breakdown, working calendars, critical path, shared load, earned value and baselines")

    cli("module-enable", "development")
    repo = new("repository", "Charts")
    session = new("session", "Package formats", "next=Test the installer")
    link(repo, "project", app)
    link(session, "repository", repo)
    link(session, "work", build)
    note = cli("note", "Design", "Private body").split()[0]
    link(session, "document", note)
    register = json.dumps([["Charts", "/private/checkout/", 70, [["ADR 12", 91]]]])
    cli("dev-link", note, 70, 91, text=register)
    cli("dev-sextant", note, "/example/chart.lisp", 17, 3)
    brief = cli("dev-resume", repo, "register", text=register)
    for part in ("Resume Package formats", "Build packages", "ADR 12", "Register #70", "chart.lisp:17:3"):
        assert part in brief
    assert "/private/checkout" not in brief and "Private body" not in brief
    assert "Missing from register" in cli("dev-resume", repo, "register", text="[]")
    assert "Missing from register" not in cli("dev-resume", repo)
    cli("module-enable", "consultancy")
    new("proposal", "Survey tender", "fee=2000 GBP", "probability=35")
    cli("record-new", "proposal", "Invalid", "probability=101", fail=True)
    engagement = new("engagement", "Repair oversight", "billing=daily", "rate=500 GBP")
    deliverable = new("deliverable", "Signed report")
    link(engagement, "project", pier)
    link(deliverable, "engagement", engagement)
    link(deliverable, "work", handover)
    hours = new("time-entry", "Field team", "minutes=720", "rate=30 GBP")
    link(engagement, "time", hours)
    link(engagement, "expense", new("expense", "Travel", "amount=40 GBP"))
    report = cli("module-review", "consultancy")
    for part in ("weighted 700.00 GBP", "750.00 GBP fees", "350.00 GBP margin", "Sign off", "Fit boards"):
        assert part in report, report
    link(new("engagement", "Other", "fee=400 GBP"), "time", hours)
    report = cli("module-review", "consultancy")
    assert "350.00 GBP margin" not in report and "Check allocations" in report
    card = new("rate-card", "Site days", "client=Trust", "billing=daily", "rate=500 GBP",
               "day-minutes=450", "terms=Thirty days")
    def rev(key):
        return cli("record", key).split()[1]

    def quote(client, revision, fail=False):
        return cli("consult-quote", card, revision, client, 16, "Pier oversight", fail=fail)

    draft = rev(card)
    quote("Trust", draft, fail=True)
    cli("record-set", card, "state", "active")
    quote("Trust", draft, fail=True)
    quote("College", rev(card), fail=True)
    offer = quote("Trust", rev(card)).split()[0]
    cli("record-set", card, "rate", "640 GBP")
    cli("record-set", card, "due", "2000-01-01")
    quote("Trust", rev(card), fail=True)
    cli("record-set", offer, "scope", "Check timber")
    cli("record-set", offer, "exclusions", "No dredging")
    cli("record-set", offer, "next", "Private minimum rate")
    cli("record-set", offer, "probability", "60")
    new("proposal", "Museum", "fee=125 EUR", "probability=50")
    new("proposal", "Declined", "fee=150 GBP", "probability=70", "withdrawn=true")
    pending = cli("module-review", "consultancy")
    assert "Priced pipeline 10000.00 GBP / weighted 5500.00 GBP" in pending
    assert "Priced pipeline 125.00 EUR / weighted 62.50 EUR" in pending
    original = rev(offer)
    doc = cli("consult-document", offer)
    assert "8000.00 GBP" in doc and "500 GBP" in doc and "Private" not in doc and "60%" not in doc
    cli("consult-start", offer, original, fail=True)
    for stage in ("drafted", "sent", "accepted"):
        cli("record-set", offer, "state", stage)
    cli("consult-start", offer, original, fail=True)
    cli("consult-start", offer, rev(offer), hours, fail=True)
    job = cli("consult-start", offer, rev(offer), pier).split()[0]
    cli("consult-start", offer, rev(offer), fail=True)
    cli("record-set", offer, "scope", "Later edit")
    assert cli("consult-document", offer, original) == doc
    link(new("deliverable", "Timber report", "criteria=Signed copy"), "engagement", job)
    statement = cli("consult-document", job)
    assert all(s in statement for s in ("Timber report", "Signed copy", "Check timber", "No dredging",
                                         "Thirty days", "Units: 16", "Minutes per day: 450"))
    assert "Later edit" not in statement and "project -> #" in cli("record", job)
    invoice = new("invoice", "Mobilisation", "reference=S-01", "amount=500 GBP")
    cli("consult-document", invoice, fail=True)
    link(invoice, "engagement", job)
    saved = cli("consult-draft", invoice).split()[0]
    assert "Invoice total: 500 GBP" in cli("show", saved)
    assert "state (text): draft" in cli("record", invoice)
    if shutil.which("typst") and shutil.which("pdftotext"):
        def pdf_text(key, name, *point):
            path = root / name
            cli("consult-pdf", key, path, *point)
            assert path.stat().st_mode & 0o777 == 0o600
            return subprocess.check_output(["pdftotext", path, "-"], text=True)

        past = pdf_text(offer, "Old offer.pdf", original)
        assert "DRAFT" in past and "Check timber" in past and "8000.00 GBP" in past
        assert "Later edit" not in past and "Private minimum" not in past and "60%" not in past
        cli("consult-pdf", invoice, root / "Old offer.pdf", fail=True)
        assert "Check timber" in subprocess.check_output(["pdftotext", root / "Old offer.pdf", "-"], text=True)
        letterhead = root / "data/hypomnema/letterhead.typ"
        letterhead.parent.mkdir(parents=True, exist_ok=True)
        letterhead.write_text('#let letterhead(body) = body\n#let masthead() = [Harbour lab]\n')
        statement_pdf = pdf_text(job, "Work.pdf")
        assert "Harbour lab" in statement_pdf and "Signed copy" in statement_pdf
        cli("record-set", invoice, "description", 'Tide #panic("literal") [test] \\ sample')
        invoice_pdf = pdf_text(invoice, "Bill.pdf")
        assert "S-01" in invoice_pdf and "500 GBP" in invoice_pdf and "#panic" in invoice_pdf
        letterhead.write_text('#panic("broken letterhead")')
        cli("consult-pdf", job, root / "broken.pdf", fail=True)
        assert not (root / "broken.pdf").exists()
        assert "state (text): draft" in cli("record", invoice)
        print("PASS: historical PDF, private branding, literal fields, no overwrite or partial file")
    report = cli("module-review", "consultancy")
    assert "Priced pipeline 2000.00 GBP / weighted 700.00 GBP" in report
    print("PASS: rate validity, client scope, pipeline, captured terms, engagement and private drafts")
    cli("module-enable", "finance")
    scenario = new("cash-scenario", "Six months", "start=2027-01-01", "months=6", "days=16",
                   "reserves=4500 GBP", "monthly=3000 GBP", "rate=500 GBP", "lag=30")
    cash = cli("module-review", "finance")
    assert "Funding gap" in cash and "low -1500.00 GBP" in cash
    assert "2027-03 / receipts 16000.00 GBP" in cash and "closing 31500.00 GBP" in cash
    cli("record-set", scenario, "months", "-1", fail=True)
    cli("record-set", scenario, "rate", "120 EUR")
    assert "Complete scenario" in cli("module-review", "finance")
    cli("keygen", root / "test.key")
    env["HYPO_BACKUP_KEY_FILE"] = str(root / "test.key")
    cli("backup", root)
    cli("restore-copy", next(root.glob("hypomnema-*.kdb")), root / "copy")
    env.update(HYPO_KEY_FILE=env["HYPO_BACKUP_KEY_FILE"], HYPO_DB=str(root / "copy/book.log"))
    assert view(pier, basis) == plan
    assert capacity(portfolio, *window, "b" + str(load["basis"])) == load
    assert cli("dev-resume", repo, "register", text=register) == brief
    assert cli("consult-document", job) == statement
    assert cli("module-review", "consultancy").splitlines()[2:] == report.splitlines()[2:]
    print("PASS: private Mnemosyne and Sextant handover, client work, margin and delayed receipts")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(directory))
