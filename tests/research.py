"""Offline reference exchange, evidence and publication snapshots."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    db = root / "research.log"
    env.update(HYPO_DB=str(db), XDG_DATA_HOME=str(root))

    def cli(*args, fail=False):
        result = subprocess.run([APP, *map(str, args)], env=env, cwd=root, text=True,
                                capture_output=True, timeout=30)
        assert (result.returncode != 0) == fail, (args, result.stderr)
        return result.stdout

    def new(*args):
        return cli("record-new", *args).split()[0][1:]

    def link(row, role, target):
        cli("record-link", row, role, target)

    def review():
        return json.loads(cli("research-json"))

    def card(key):
        return next(item for item in review()["cards"] if item["id"] == int(key))

    cli("module-enable", "research")
    cli("module-enable", "writing")
    bib = root / "sources.bib"
    bib.write_text('''% A local bibliography
@article{first, title={Water levels}, author="Kim Lee and Pat Hale",
  journal={Survey notes}, year=2026, doi={https://doi.org/10.1234/A}}
@book{second, title={Field notebook}, author={Alex Lee}, year=2022,
  ISBN={978-0-00-000000-2}, publisher={Atlas Press}}
@article{again, title={Other title}, doi={10.1234/a}}
''')
    before = db.read_bytes()
    preview = cli("refs-import", "bib", bib)
    assert "2 to import" in preview and "Skip duplicate" in preview
    assert before == db.read_bytes()
    token = preview.split()[-1]
    bib.write_text(bib.read_text() + "\n")
    cli("refs-import", "bib", bib, token, fail=True)
    token = cli("refs-import", "bib", bib).split()[-1]
    new("question", "Tide timing")
    cli("refs-import", "bib", bib, token, fail=True)
    token = cli("refs-import", "bib", bib).split()[-1]
    assert "2 imported" in cli("refs-import", "bib", bib, token)
    assert "0 to import" in cli("refs-import", "bib", bib)
    entries = json.loads(cli("refs-export", "csl"))
    assert len(entries) == 2 and entries[0]["author"][1]["literal"] == "Pat Hale"
    paper, book = [entry["id"][3:] for entry in entries]
    assert card(paper)["revision"] == card(book)["revision"]
    assert "@book{ref" in cli("refs-export", "bib")
    csl = root / "more.json"
    csl.write_text(json.dumps([{"type": "report", "title": "Survey",
                                "author": [{"given": "Kai", "family": "Lim"}],
                                "issued": {"date-parts": [[2024, 4]]}, "DOI": "10.1234/b"},
                               {"type": "book", "title": "Duplicate", "ISBN": "9780000000002"}]))
    assert "1 imported" in cli("refs-import", "csl", csl, cli("refs-import", "csl", csl).split()[-1])
    assert "Kai Lim" in cli("refs-export", "bib")
    for invalid in ['@article{x, title={missing}', '@string{a="macro"}', '@book{x,title=macro}']:
        bib.write_text(invalid)
        cli("refs-import", "bib", bib, fail=True)
    assert len(json.loads(cli("refs-export", "csl"))) == 3
    duplicate = new("publication", "Alternate title", "doi=DOI:10.1234/a")
    assert "Possible duplicate" in card(duplicate)["issues"][0]
    print("PASS: reviewed atomic CSL and BibTeX import, stale tokens, duplicate IDs and portable export")

    claim = new("claim", "Water is rising", "confidence=medium")
    link(claim, "supports", paper)
    link(claim, "contrary-book", book)
    quote = new("quotation", "Gauge", "excerpt=Private quotation text", "page=27")
    link(quote, "claim", claim)
    link(quote, "book", book)
    assert card(claim)["attention"]
    cli("record-set", paper, "state", "reading")
    cli("record-set", book, "state", "reading")
    assert "conflicting" in card(claim)["issues"][0]
    assert "Support 1 / Contrary 1" in cli("module-report", "research")
    cli("record-set", claim, "conclusion", "Internal judgement")
    assert not card(claim)["attention"]
    work = new("manuscript", "Estuary study", "target=3000")
    second = new("chapter", "Findings", "position=2")
    first = new("chapter", "Methods", "position=1")
    for chapter in [second, first]:
        link(chapter, "manuscript", work)
    cli("manuscript", work, fail=True)
    body = cli("note", "Methods", f'First [quote:{quote}]. #panic("no")').split()[0]
    link(first, "document", body)
    conclusion = cli("note", "Findings", f'Next [cite:@ref{paper}] [claim:{claim}] [cite:@ref{book}]').split()[0]
    link(second, "document", conclusion)
    private = cli("note", "Private", "Unrelated text").split()[0]
    link(paper, "document", private)
    cli("attach", private, csl)
    assert card(paper)["documents"][0]["files"] == ["more.json"]
    submission = new("submission", "Review", "publisher=Journal")
    link(submission, "manuscript", work)
    basis = "b" + str(review()["basis"])
    before = db.read_bytes()
    org = cli("manuscript", work)
    assert org.index("* Methods") < org.index("* Findings") < org.index("* References")
    assert "First [1, p. 27]" in org and "Next [2]" in org and org.count("Field notebook") == 1
    assert all(s not in org for s in ["Unrelated text", "Private quotation text", "Internal judgement", "[claim:"])
    assert [entry["title"] for entry in json.loads(cli("refs-export", "csl", work))] == ["Field notebook", "Water levels"]
    assert db.read_bytes() == before
    cli("record-set", submission, "state", "submitted")
    assert card(submission)["editionBasis"] == int(basis[1:])
    saved = cli("manuscript-draft", work).split()[0]
    assert "First [1, p. 27]" in cli("show", saved)
    cli("append", body, "[cite:@ref999999]")
    assert card(work)["attention"]
    cli("manuscript", work, fail=True)
    assert cli("manuscript", work, basis) == org
    if shutil.which("typst"):
        pdf = root / "proof.pdf"
        cli("manuscript-pdf", work, pdf, basis)
        assert pdf.read_bytes().startswith(b"%PDF")
        cli("manuscript-pdf", work, pdf, basis, fail=True)
        if shutil.which("pdftotext"):
            text = subprocess.check_output(["pdftotext", pdf, "-"], text=True)
            assert "DRAFT" in text and "Water levels" in text and "Private quotation" not in text
    cli("keygen", root / "key")
    env["HYPO_BACKUP_KEY_FILE"] = str(root / "key")
    cli("backup", root)
    cli("restore-copy", next(root.glob("hypomnema-*.kdb")), root / "copy")
    env.update(HYPO_KEY_FILE=env["HYPO_BACKUP_KEY_FILE"], HYPO_DB=str(root / "copy/book.log"))
    assert cli("manuscript", work, basis) == org
    print("PASS: contrary evidence, ordered chapters, citation audit, private notes, proofs and encrypted recovery")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(directory))
