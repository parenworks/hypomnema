"""Report selection, historical reconstruction and controlled issue in disposable notebooks."""

import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from datetime import date, timedelta
from email import policy
from email.parser import BytesParser
from pathlib import Path


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env["XDG_DATA_HOME"] = str(root)
    data = root / "hypomnema"
    other = data / "Field"
    other.mkdir(parents=True)
    (data / "business.json").write_text('{"from":"office@example.org"}')

    def cli(*args, spec=None, fail=False):
        result = subprocess.run([APP, *map(str, args)], cwd=root, env=env, text=True, capture_output=True,
                                input=json.dumps(spec) if spec is not None else "", timeout=30)
        assert bool(result.returncode) == fail, (args, result.stdout, result.stderr)
        return result.stdout

    def preview(spec, *books):
        return json.loads(cli("report-preview", "-", *books, spec=spec))

    def day(offset):
        return str(date.today() + timedelta(days=offset))

    cli("keygen", other / "notebook.key")
    cli("opportunity", "Harbour", "Private phone", "Interview")
    spec = {"title": "Review", "sections": ["career", "projects", "requests", "agenda"]}
    initial = preview(spec)
    point = "b" + str(initial["sources"][0]["basis"])
    assert initial["sources"][0]["sections"][0]["attention"] == 1
    cli("follow-up", 1, "Reply", day(1))
    project = cli("record-new", "project", "Survey").split()[0]
    work = cli("work-add", project, "task", "Collect readings", day(20)).split()[0]
    other_project = cli("record-new", "project", "Outside scope").split()[0]
    cli("work-add", other_project, "task", "Private work", day(-1))
    cli("schedule", cli("note", "Fieldwork").split()[0], day(20))
    scoped = dict(spec, scope=int(project[1:]))
    text = cli("report-org", "-", spec=scoped)
    assert "Collect readings" in text and "Private work" not in text and "Harbour" not in text
    note = cli("note", "Technical brief", "* Findings\nTest result\n#+include: other.org").split()[0]
    brief = dict(scoped, briefing=int(note[1:]), layout="brief")
    cli("report-preview", "-", spec=brief, fail=True)
    cli("record-link", project, "document", note)
    assert "Test result" not in cli("report-org", "-", spec=scoped)
    text = cli("report-org", "-", spec=brief)
    assert "** Findings\n: Test result\n: #+include: other.org" in text and "Private work" not in text
    cli("report-preview", "-", spec=dict(brief, scope=int(other_project[1:])), fail=True)
    cli("report-preview", "-", spec=dict(brief, audience="summary"), fail=True)
    cli("report-preview", "-", spec=dict(brief, scope=0), fail=True)
    frozen = preview(brief)
    standalone = dict(brief, sections=[], at="b" + str(frozen["sources"][0]["basis"]), layout="letterhead")
    cli("report-preview", "-", spec=dict(standalone, compare=point), fail=True)
    cli("record-unlink", project, "document", note)
    cli("report-preview", "-", spec=brief, fail=True)
    assert preview(dict(brief, at="b" + str(frozen["sources"][0]["basis"])))["sources"] == frozen["sources"]
    report = preview(dict(spec, compare=point))
    career = report["sources"][0]["sections"][0]
    assert career["count"] == 2 and career["before-count"] == 1
    assert any("Changed from" in row["change"] for row in career["rows"])
    assert "Private phone" not in json.dumps(report)
    assert preview(dict(spec, at=point))["sources"] == initial["sources"]
    ranged = preview(dict(spec, period="range", **{"from": day(20), "through": day(20)}))
    assert [s["count"] for s in ranged["sources"][0]["sections"]] == [0, 1, 0, 1]
    before = "b" + str(report["sources"][0]["basis"])
    cli("record-set", work, "state", "done")
    changed = preview(dict(spec, compare=before))
    assert changed["sources"][0]["sections"][1]["removed"][0]["title"] == "Collect readings"
    summary = preview(dict(spec, audience="summary", compare=before))
    assert not any(s in json.dumps(summary) for s in ("Harbour", "Private work", "Collect readings", "Reply"))
    for invalid in (dict(spec, sections=[]), dict(spec, sections=["agenda", "agenda"]),
                    dict(spec, audience="external"), dict(spec, at=point, compare=before),
                    dict(spec, notebooks=["Field"]), dict(scoped, sections=["finance"])):
        cli("report-preview", "-", spec=invalid, fail=True)
    saved = json.loads(cli("report-save", "-", spec=spec))
    assert json.loads(cli("report-preview", "saved:" + str(saved["revision"])))["definition"] == saved["definition"]
    print("PASS: saved definitions, scopes, due windows, comparison, removal and totals-only redaction")

    private = dict(HYPO_DB=str(other / "book.log"), HYPO_KEY_FILE=str(other / "notebook.key"))
    env.update(private)
    cli("opportunity", "Marine engineer", "Private client", "Applied")
    for module in ("research", "development", "consultancy", "finance"):
        cli("module-enable", module)
    cli("record-new", "publication", "Water levels", "abstract=Not published")
    cli("record-new", "repository", "Charts", "next=Not published")
    cli("record-new", "proposal", "Quay survey", "client=Not published")
    cli("record-new", "cash-scenario", "Winter", "start=2027-01-01", "months=2",
        "reserves=500 GBP", "monthly=100 GBP", "days=1", "rate=125 GBP")
    managed = json.loads(cli("report-preview", "management", "Personal"))
    assert all(s in json.dumps(managed) for s in ("Water levels", "Charts", "Quay survey", "550.00 GBP"))
    assert "Not published" not in json.dumps(managed)
    assert [next(row["title"] for row in s["sections"][3]["rows"] if row["id"] == 1)
            for s in managed["sources"]] == ["Marine engineer", "Harbour"]
    for arg in ("Field", "../Field", "Unknown"):
        cli("report-preview", "management", arg, fail=True)
    cli("report-preview", "-", "Personal", spec=scoped, fail=True)
    cli("report-preview", "-", "Personal", spec=dict(spec, at=point), fail=True)
    for k in private:
        del env[k]
    combined = preview(spec, "Field")
    assert "Marine engineer" in json.dumps(combined)
    assert "Marine engineer" not in json.dumps(preview(spec))
    cli("report-review", "-", combined["token"], "Field", spec=spec, fail=True)
    cli("opportunity", "New today")
    env.update(private)
    cli("report-export", "management", managed["token"], "stale.org", "Personal", fail=True)
    assert not (root / "stale.org").exists()
    print("PASS: encrypted sources, overlapping IDs, explicit scope, stale refusal and specialist projections")
    if not shutil.which("typst"):
        print("SKIP: retained editions require Typst")
        return
    (data / "letterhead.typ").write_text(
        '#let letterhead(body) = { set page(footer: [Office footer]); body }\n'
        '#let masthead() = [Survey Office]\n')
    for k in private:
        del env[k]
    single = preview(standalone)
    assert not single["sources"][0]["sections"]
    cli("report-export", "-", single["token"], "note.pdf", spec=standalone)
    if shutil.which("pdftotext"):
        text = subprocess.check_output(["pdftotext", "note.pdf", "-"], cwd=root, text=True)
        assert all(s in text for s in ("Survey Office", "Office footer", "TECHNICAL BRIEF", "Test result")), text
        assert not any(s in text for s in ("Collect readings", "Personal", "Open review", "Scope "))
    env.update(private)
    layout = dict(spec, layout="letterhead", title='Winter "proof" #not-code', compare=day(-1))
    previewed = preview(layout, "Personal")
    token = previewed["token"]
    cli("report-export", "-", token, "draft.pdf", "Personal", spec=layout)
    cli("report-export", "-", token, "draft.pdf", "Personal", spec=layout, fail=True)
    cli("report-export", "-", token, "wrong.org", "Personal", spec=dict(layout, audience="summary"), fail=True)
    cli("report-review", "-", "invalid", "Personal", spec=layout, fail=True)
    assert json.loads(cli("report-history")) == []
    record = json.loads(cli("report-review", "-", token, "Personal", spec=layout))
    key, revision = record["edition"], record["revision"]
    cli("report-copy", key, revision, "review.pdf")
    pdf = (root / "review.pdf").read_bytes()
    assert hashlib.sha256(pdf).hexdigest() == record["sha256"]
    if shutil.which("pdftotext"):
        text = subprocess.check_output(["pdftotext", "review.pdf", "-"], cwd=root, text=True)
        assert "Survey Office" in text and "Marine engineer" in text and "#not-code" in text
    cli("report-mail", key, revision, "person@example.org", "early.eml", fail=True)
    cli("report-edition", key, revision, "issue", fail=True)
    cli("report-edition", key, revision, "distribute", "Person", fail=True)
    cli("opportunity", "Later addition")
    approved = json.loads(cli("report-edition", key, revision, "approve"))
    cli("report-edition", key, revision, "issue", fail=True)
    issued = json.loads(cli("report-edition", key, approved["revision"], "issue"))
    rev = issued["revision"]
    cli("report-copy", key, rev, "issued.org")
    cli("report-copy", key, rev, "source.json")
    assert "Later addition" not in (root / "issued.org").read_text()
    assert json.loads((root / "source.json").read_text()) == previewed
    cli("report-mail", key, rev, "person@example.org\nBcc:someone@example.org", "bad.eml", fail=True)
    cli("report-mail", key, rev, "person@example.org", "review.eml")
    message = BytesParser(policy=policy.default).parsebytes((root / "review.eml").read_bytes())
    assert message["X-Unsent"] == "1" and next(message.iter_attachments()).get_payload(decode=True) == pdf
    assert len(json.loads(cli("report-history", key))) == 3
    logged = json.loads(cli("report-edition", key, rev, "distribute", "Records office"))
    last = json.loads(cli("report-edition", key, logged["revision"], "supersede"))
    cli("report-mail", key, last["revision"], "person@example.org", "old.eml", fail=True)
    events = json.loads(cli("report-history", key))
    assert [e["action"] for e in events] == ["supersede", "distribute", "issue", "approve", "review"]
    assert events[1]["recipient"] == "Records office" and "recipient" not in events[0]
    assert b"Records office" not in (other / "book.log").read_bytes()
    cli("backup")
    archive = next((other / "book.log.backups").glob("*.kdb"))
    cli("restore-copy", archive, root / "recovered")
    env["HYPO_DB"] = str(root / "recovered/book.log")
    cli("report-copy", key, last["revision"], "restored.pdf")
    assert (root / "restored.pdf").read_bytes() == pdf
    assert json.loads(cli("report-history", key)) == events
    print("PASS: letterhead, exact snapshot, revision gates, unsent MIME, distribution register and encrypted restore")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(directory))
