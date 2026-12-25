"""Commercial lifecycle on a disposable book, without a live mail account."""

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from email import policy
from email.parser import BytesParser
from pathlib import Path


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env.update(HYPO_DB=str(root / "book.log"), XDG_DATA_HOME=str(root))
    profile = root / "hypomnema"
    profile.mkdir()
    (profile / "business.json").write_text(json.dumps({"from": "survey@example.org", "invoice": "H-0042"}))
    (profile / "signature").write_text("Harbour practice\n")

    def cli(*args, data=None, fail=False):
        result = subprocess.run([APP, *map(str, args)], env=env, cwd=root, capture_output=True,
                                text=True, input=json.dumps(data) if data else "", timeout=30)
        assert bool(result.returncode) == fail, (args, result.stdout, result.stderr)
        return result.stdout

    def new(*args):
        return int(cli("record-new", *args).split()[0][1:])

    def rev(key):
        return int(cli("record", key).split()[1][1:])

    def edition(key, action, **kwargs):
        return cli("consult-edition", key, rev(key), action, **kwargs)

    cli("module-enable", "consultancy")
    quote = new("proposal", "Bridge", "client=Trust", "scope=Inspect masonry")
    old = rev(quote)
    assert "B-Q-009" in cli("consult-number", quote, old, "B-Q-009")
    cli("consult-number", quote, old, fail=True)
    cli("record-restore", quote, old, fail=True)
    cli("record-new", "invoice", "Conflict", "reference=b-q-009", fail=True)
    fixed = {"items": [{"quantity": "2.5", "price": "10.50 GBP", "description": "Stonework"}],
             "discount": "10", "tax": "20"}
    cli("consult-items", quote, rev(quote), "-", data=fixed)
    # Round each adjustment to the currency precision, ties to even.
    breakdown = cli("consult-document", quote)
    assert "Discount (10%): 2.62 GBP" in breakdown and "Fee: 28.36 GBP" in breakdown, breakdown
    cli("record-set", quote, "fee", "1 GBP", fail=True)
    cli("consult-items", quote, rev(quote), "-", data=dict(fixed, tax="101"), fail=True)
    job = new("engagement", "Repairs", "scope=Measure deck", "client=Trust", "billing=daily",
              "rate=600 GBP", "day-minutes=450")
    time = new("time-entry", "Internal review", "minutes=75", "rate=33 GBP", "date=2026-01-01")
    expense = new("expense", "Internal receipt", "amount=10 GBP")
    invoice = new("invoice", "Survey")
    cli("record-link", invoice, "engagement", job)
    for key, role in [(time, "time"), (expense, "expense")]:
        cli("record-link", job, role, key)
        cli("record-set", key, "state", "submitted")
    before = rev(invoice)
    assert "H-0042" in cli("consult-number", invoice, before)
    another = new("invoice", "Second")
    assert "H-0043" in cli("consult-number", another, rev(another))
    cli("record-link", another, "engagement", job)
    cli("record-set", invoice, "reference", "H-0099", fail=True)
    cli("record-set", invoice, "state", "issued", fail=True)
    entries = [{"source": time, "revision": rev(time), "description": "Inspection"},
               {"source": expense, "revision": rev(expense), "description": "Travel"}]
    spec = {"items": entries, "discount": "10", "tax": "20"}
    version = rev(invoice)
    for extra in [entries[0], {"quantity": "1", "price": "5 EUR", "description": "Mixed"},
                  dict(entries[0], revision=1)]:
        cli("consult-items", invoice, version, "-", data={"items": entries + [extra]}, fail=True)
    assert rev(invoice) == version
    cli("consult-items", invoice, version, "-", data=spec)
    cli("consult-items", another, rev(another), "-", data=spec, fail=True)
    cli("record-link", another, "time", time, fail=True)
    cli("record-unlink", invoice, "expense", expense, fail=True)
    org = cli("consult-document", invoice)
    for token in ["75 min", "600 GBP / 450 min", "Subtotal: 110.00 GBP", "Discount (10%): 11.00 GBP",
                  "Tax (20%): 19.80 GBP", "Invoice total: 118.80 GBP"]:
        assert token in org, org
    assert "Internal" not in org and "33 GBP" not in org
    print("PASS: numbered documents, rounding, captured billable time and exclusive expenses")
    if not shutil.which("typst"):
        return
    edition(invoice, "issue", fail=True)
    edition(invoice, "review")
    edition(invoice, "issue", fail=True)
    cli("record-set", invoice, "terms", "Changed", fail=True)
    cli("record-set", job, "client", "Updated client")
    edition(invoice, "approve", fail=True)
    edition(invoice, "withdraw")
    cli("record-set", time, "minutes", "150")
    edition(invoice, "review", fail=True)
    cli("record-set", time, "minutes", "75")
    entries[0]["revision"] = rev(time)
    cli("consult-items", invoice, rev(invoice), "-", data=spec)
    edition(invoice, "review")
    proof = rev(invoice)
    cli("consult-copy", invoice, "review.pdf")
    cli("consult-mail", invoice, proof, "client@example.org", "early.eml", fail=True)
    edition(invoice, "approve")
    (profile / "letterhead.typ").write_text('#panic("must not re-render")')
    edition(invoice, "issue")
    cli("consult-copy", invoice, "issued.pdf")
    cli("consult-copy", invoice, "issued.pdf", fail=True)
    original = (root / "review.pdf").read_bytes()
    assert original.startswith(b"%PDF-") and original == (root / "issued.pdf").read_bytes()
    if shutil.which("pdftotext"):
        text = subprocess.check_output(["pdftotext", root / "issued.pdf", "-"], text=True)
        assert "Inspection" in text and "118.80 GBP" in text and "DRAFT" not in text and "33 GBP" not in text
    cli("record-set", invoice, "amount", "1 GBP", fail=True)
    cli("record-set", invoice, "state", "draft", fail=True)
    cli("consult-mail", invoice, rev(invoice), "bad@example.org\nBcc: another@example.org", "bad.eml", fail=True)
    cli("consult-mail", invoice, rev(invoice), "client@example.org", "review.eml")
    mail = BytesParser(policy=policy.default).parsebytes((root / "review.eml").read_bytes())
    assert mail["To"] == "client@example.org" and mail["From"] == "survey@example.org" and mail["X-Unsent"] == "1"
    assert "Harbour practice" in mail.get_body().get_content()
    assert next(mail.iter_attachments()).get_payload(decode=True) == original
    history = json.loads(cli("consult-history", invoice))
    assert [e["status"] for e in history] == ["issued", "approved", "review", "withdrawn", "review"]
    assert history[0]["sha256"] == hashlib.sha256(original).hexdigest()
    cli("record-set", invoice, "state", "paid")
    assert json.loads(cli("consult-history", invoice)) == history
    cli("export-all", "export")
    exported = json.loads((root / "export/records.json").read_text())
    entry = next(row for row in exported if row["id"] == invoice)
    assert entry["charges"]["total"] == "118.80 GBP"
    assert (root / "export" / entry["edition"]["file"]).read_bytes() == original
    (profile / "letterhead.typ").write_text('#let letterhead(body) = body\n#let masthead() = []')
    for action in ("review", "approve", "issue", "supersede"):
        edition(quote, action)
    cli("consult-mail", quote, rev(quote), "client@example.org", "old.eml", fail=True)
    cli("record-set", quote, "scope", "Replace parapet")
    edition(quote, "review")
    cli("consult-copy", quote, "replacement.pdf")
    cli("consult-copy", quote, "prior.pdf", json.loads(cli("consult-history", quote))[2]["revision"])
    assert (root / "prior.pdf").read_bytes() != (root / "replacement.pdf").read_bytes()
    cli("keygen", "test.key")
    env["HYPO_BACKUP_KEY_FILE"] = str(root / "test.key")
    cli("backup", root)
    cli("restore-copy", next(root.glob("hypomnema-*.kdb")), root / "copy")
    env.update(HYPO_KEY_FILE=env["HYPO_BACKUP_KEY_FILE"], HYPO_DB=str(root / "copy/book.log"))
    cli("consult-copy", invoice, "historical.pdf", proof)
    assert (root / "historical.pdf").read_bytes() == original
    print("PASS: review, stale client, exact issued PDF, unsent MIME draft and encrypted recovery")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(directory))
