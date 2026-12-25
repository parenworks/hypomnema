"""Exercise the same financial projections used by the desktop in an isolated book."""

import json
import os
from pathlib import Path
import subprocess
import tempfile


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    book = root / "book.log"
    env.update(HYPO_DB=str(book), XDG_DATA_HOME=str(root))

    def cli(*args, fail=False):
        proc = subprocess.run([APP, *map(str, args)], env=env, text=True, cwd=root,
                              capture_output=True, timeout=30)
        assert (proc.returncode != 0) == fail, (args, proc.stderr)
        return proc.stdout

    def new(*args):
        return cli("record-new", *args).split()[0]

    def link(source, role, target):
        cli("record-link", source, role, target)

    def report(*args):
        return json.loads(cli("finance-json", *args))

    def plan(*args):
        return report(*args)["scenarios"][0]["plan"]

    cli("finance", fail=True)
    assert "v3" in cli("module-enable", "finance")
    assert report()["scenarios"] == []
    savings = new("account", "Reserve", "opening=1000 GBP")
    person = new("person", "Alex", "holidays=2027-01-01", "capacity=420")
    task = new("work-item", "Product", "start=2027-01-04", "effort=420")
    link(task, "assignee", person)
    rent = new("budget", "Rent", "amount=1000 GBP")
    cover = new("budget", "Insurance", "amount=120 GBP", "cadence=annual", "scope=business", "due=2027-02-03")
    fee = new("budget", "Registration", "amount=50 GBP", "scope=business", "cadence=once")
    job = new("income-stream", "Part time", "amount=1000 GBP", "days=10")
    app = new("income-stream", "Subscriptions", "amount=200 GBP", "start=2027-02-01", "end=2027-02-28")
    case = new("cash-scenario", "Hybrid", "start=2027-01-01", "months=2", "business=100 GBP",
               "reserves=500 GBP", "monthly=500 GBP", "days=10", "rate=200 GBP", "lag=30",
               "provision=20", "day-minutes=420", "buffer=250 GBP", "setup=100 GBP")
    for role, target in [("savings", savings), ("person", person), ("income", job), ("income", app),
                         ("cost", rent), ("cost", cover), ("cost", fee)]:
        link(case, role, target)
    baseline = report(case)
    basis = "b" + str(baseline["basis"])
    p = plan(case)
    assert p["opening"] == "1500.00 GBP" and p["gross"] == "6200.00 GBP"
    assert p["reserved"] == "1240.00 GBP" and p["net"] == "4960.00 GBP"
    assert p["personal"] == "4500.00 GBP" and p["business"] == "570.00 GBP"
    assert p["closing"] == "1390.00 GBP" and p["horizon"] == "-210.00 GBP"
    assert p["minimum"] == "206.88 GBP" and p["funding"] == "460.00 GBP"
    assert p["gap"] == "2027-02" and p["runway"] == 0
    jan, feb, mar = p["ledger"]
    assert jan["available"] == 19 and feb["available"] == 20 and p["short"] == 1
    assert mar["receipts"] == "4000.00 GBP" and mar["available"] is None
    assert p["free"] == 0 and p["utilisation"] == 50
    original = book.read_bytes()
    assert plan(case, "now", 60, 0)["gross"] == "2200.00 GBP"
    assert plan(case, "now", 60, 1)["ledger"][-1]["month"] == "2027-05"
    assert plan(case, "now", 0, "all", 12)["billable"] == 120
    cli("finance", case, "now", -1, fail=True)
    cli("finance", case, "now", 0, "all", 121, fail=True)
    assert book.read_bytes() == original
    print("PASS: budgets, multiple incomes, delayed collections, reserves, utilisation and read-only stresses")

    spent = new("transaction", "January costs", "amount=-1050 GBP", "due=2027-01-17")
    link(case, "actual", spent)
    assert plan(case)["ledger"][0]["actual"] is None
    cli("record-set", spent, "state", "posted")
    cli("record-set", case, "monthly", "700 GBP")
    assert plan(case)["ledger"][0]["variance"] == "100.00 GBP"
    assert "actual net -1050.00 GBP / variance -100.00 GBP" in cli("finance-actuals", case, basis)
    assert baseline == report(case, basis)
    cli("record-set", app, "amount", "200 EUR")
    assert "plan" not in report(case)["scenarios"][0]
    cli("record-set", app, "amount", "200 GBP")
    cli("record-set", case, "provision", 100, fail=True)
    cli("record-set", rent, "cadence", "random", fail=True)
    cli("record-set", case, "day-minutes", 0, fail=True)
    salary = new("cash-scenario", "Employment", "start=2027-01-01", "months=3", "reserves=1000 GBP",
                 "monthly=750 GBP")
    link(salary, "income", job)
    assert plan(salary)["closing"] == "1750.00 GBP" and plan(salary)["minimum"] is None
    assert len(report()["scenarios"]) == 2
    print("PASS: historical forecasts against present actuals, currencies and employment-only plans")

    cli("module-enable", "consultancy")
    new("proposal", "Possible job", "fee=800 GBP", "probability=25")
    job = new("engagement", "Fixed work", "fee=1250 GBP", "billing=fixed")
    cli("record-set", job, "state", "active")
    invoice = new("invoice", "Unsettled", "amount=500 GBP", "due=2000-01-01")
    cli("record-set", invoice, "state", "issued")
    pay = new("payment", "Partial", "amount=125 GBP")
    link(pay, "invoice", invoice)
    position = report()["commercial"]["currencies"][0]
    assert position["pipeline"] == "800.00 GBP" and position["weighted"] == "200.00 GBP"
    assert position["fixed"] == "1250.00 GBP"
    assert position["outstanding"] == position["overdue"] == "375.00 GBP"
    assert plan(salary)["closing"] == "1750.00 GBP"
    cli("keygen", root / "key")
    env["HYPO_BACKUP_KEY_FILE"] = str(root / "key")
    cli("backup", root)
    cli("restore-copy", next(root.glob("hypomnema-*.kdb")), root / "copy")
    env.update(HYPO_KEY_FILE=env["HYPO_BACKUP_KEY_FILE"], HYPO_DB=str(root / "copy/book.log"))
    assert baseline == report(case, basis)
    assert report()["commercial"]["currencies"][0] == position
    print("PASS: isolated pipeline and receivables, encrypted financial history recovery")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        exercise(Path(folder))
