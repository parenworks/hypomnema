"""Exercise reviewed imports of disposable vaults and extracted Notion exports."""

import json
import os
from pathlib import Path
import subprocess
import tempfile


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def check(root, kind):
    db = root / "import.log"
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env["HYPO_DB"] = str(db)

    def run(*args, fail=False):
        result = subprocess.run([APP, *args], capture_output=True, text=True, env=env, timeout=25)
        assert (result.returncode != 0) == fail, (result.stderr, result.stdout)
        return result.stdout

    folder = root / "papers"
    sub = folder / "Projects"
    sub.mkdir(parents=True)
    filename = "Café" + (" " + "a" * 32 if kind == "notion" else "") + ".md"
    link = ("[Paper](Projects/" + filename.replace(" ", "%20") + ")" if kind == "notion"
            else "[[Café|Paper]]")
    original = ("# Reading\r\n" + link + "\r\n- [ ] Study [[Missing]]\r\n"
                "![Photo](photo.png)\r\n```lisp\r\n[[Missing code]]\r\n```\r\n").encode()
    (folder / "Index.md").write_bytes(original)
    (sub / filename).write_text("Read [manual](https://example.org/docs)")
    (folder / "photo.png").write_bytes(b"\x89PNG\x00")
    (folder / "Table.csv").write_text("a,b\n1,2\n")
    (folder / "outside").symlink_to(root)
    (folder / ".obsidian").mkdir()
    args = ("migrate", kind, folder)
    preview = run(*args)
    assert "Missing" in preview and "Missing code" not in preview and "outside" in preview
    assert "Preview only" in preview and not db.exists()
    code = preview.split()[-1]
    (folder / "photo.png").write_bytes(b"changed")
    run(*args, code, fail=True)
    assert not db.exists()
    (folder / "photo.png").write_bytes(b"\x89PNG\x00")
    assert "Imported 4" in run(*args, code)
    run(*args, code, fail=True)
    export = root / "review"
    run("export-all", export)
    notes = {n["title"]: n for n in json.loads((export / "index.json").read_text())}
    assert set(notes) == {"Index", "Café", "Table.csv", "photo.png"}, notes
    text = run("show", str(notes["Index"]["id"]))
    assert "* Reading" in text and "[[hypo:%s][Paper]]" % notes["Café"]["id"] in text, text
    assert "Index" in run("backlinks", str(notes["photo.png"]["id"]))
    run("extract", str(notes["Index"]["id"]), "Index.md", root / "original")
    assert (root / "original").read_bytes() == original
    assert "manual" in run("links", str(notes["Café"]["id"]))
    assert "Index" in run("list")
    print("PASS:", kind, "review, links, original bytes, attachments, stale review, safe destination")


if __name__ == "__main__":
    for source in ("obsidian", "notion"):
        with tempfile.TemporaryDirectory() as tmp:
            check(Path(tmp), source)
