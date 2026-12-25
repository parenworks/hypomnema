"""Local ASDF dependency and run provenance across three disposable checkouts."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith(("HYPO_", "GIT_"))}
    env.update(HYPO_DB=str(root / "book.log"), GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1")

    def cli(*args, code=0):
        proc = subprocess.run([APP, *args], env=env, text=True, cwd=root, capture_output=True, timeout=30)
        assert proc.returncode == code, (args, proc.returncode, proc.stderr)
        return proc.stdout

    def git(path, *args):
        return subprocess.check_output(["git", "-c", "user.name=Test", "-c", "user.email=test@example.org",
                                        *args], env=env, cwd=path, text=True).strip()

    def new(kind, name):
        return cli("record-new", kind, name).split()[0]

    def rev(key):
        return cli("record", key).split()[1]

    def commit(path, source):
        (path / "private-name.asd").write_text(source)
        git(path, "add", ".")
        git(path, "commit", "-m", "Fixture")
        return git(path, "rev-parse", "HEAD")

    def checkout(name, source):
        path = root / ("local " + name)
        path.mkdir()
        git(path, "init", "-b", "main")
        commit(path, source)
        return new("repository", name), path

    def scan(*pairs, code=0):
        args = [v for key, path in pairs for v in (key, rev(key), path)]
        return cli("dev-scan", *args, code=code)

    cli("keygen", root / "test.key")
    env["HYPO_KEY_FILE"] = str(root / "test.key")
    cli("module-enable", "development")
    app, path = checkout("Atlas", """
        ; (defsystem "fake")
        (asdf:defsystem "atlas" :depends-on ("layers/core")
          :description "secret text (defsystem \\"also-fake\\")"
          :components ((:file "render" :depends-on ("file-only"))))
        (defsystem "atlas/tests" :depends-on ("atlas" "fiveam"))
        (defsystem "atlas/standalone" :depends-on ("alexandria"))""")
    middle, lib = checkout("Layers", """
        #| (defsystem "hidden") #| nested |# |#
        (defsystem #:layers/core :depends-on ((:version #:geo "1.0")))""")
    base, core = checkout("Geometry", '(asdf:defsystem #:geo)')
    (core / "outside.asd").symlink_to(root / "not-an-asd")
    git(core, "add", "outside.asd")
    git(core, "commit", "-m", "Ignore links")
    old_head = git(core, "rev-parse", "HEAD")
    scan((app, path), (middle, lib), (base, core))
    assert rev(app) == rev(base) == rev(middle)
    before = rev(app)
    scan((base, core))
    assert rev(base) == before
    impact = cli("dev-impact", base)
    assert impact.index("Geometry " + base + " /") < impact.index("Layers " + middle + " /") < impact.index(
        "Atlas " + app + " /")
    assert "atlas/tests needs atlas, fiveam" in impact and "layers/core needs geo" in impact
    assert "Geometry " + base + " /" not in cli("dev-impact", app)
    systems = cli("dev-system", "GEO")
    assert "atlas/tests" in systems and "atlas/standalone" not in systems
    assert "fiveam" not in cli("dev-system", "atlas", before)
    for word in ("file-only", "fake", "hidden", "secret text", "private-name", str(root)):
        assert word not in impact and word not in cli("module-json", "development")
    release = new("release", "Autumn")
    cli("record-link", release, "repository", app)
    assert "3 repositories" in cli("module-review", "development")
    session = new("session", "Render")
    cli("record-link", session, "repository", app)
    cli("dev-pause", session, rev(session), "Check contours")

    def run(kind, *argv, code=0):
        return cli("dev-run", app, rev(app), path, kind, base, core, middle, lib, "--", *argv, code=code)

    cli("dev-run", app, rev(app), path, "test", "--", "true", code=1)
    cli("dev-run", app, rev(app), path, "test", base, lib, middle, core, "--", "true", code=1)
    assert rev(app) == before
    run("build", sys.executable, "-c", "import os; assert 'HYPO_DB' not in os.environ; print('private log')")
    run("test", sys.executable, "-c", "raise SystemExit(7)", code=7)
    failed = rev(app)
    assert "Failing tests" in cli("dev-resume", app)
    run("test", sys.executable, "-c",
        "from pathlib import Path; assert Path('private-name.asd').exists()", "private argument")
    good = rev(app)
    cards = json.loads(cli("module-json", "development"))["apps"][0]["review"]["cards"]
    card = next(c for c in cards if c["title"] == "Atlas")
    assert card["test"]["exit"] == 0 and len(card["test"]["inputs"]) == 3
    assert card["requires"] == [int(middle[1:])]
    assert card["resume"] == 1 and card["rebuild"] == card["retest"] == 0
    assert "Retest" not in cli("dev-resume", app)
    assert "Test fail" in cli("dev-plan", failed)
    assert "test: pass" in cli("dev-changes", failed, good)
    assert "Inspect failed tests" in cli("dev-centre", failed).splitlines()[1]
    assert "Tests: Pass" in cli("dev-centre", good)
    assert "pass" not in cli("dev-runs", app, failed).splitlines()[0]
    assert ["test pass", "test fail", "build pass"] == [
        " ".join(line.split()[2:4]) for line in cli("dev-runs", app, good).splitlines()]
    source = '(asdf:defsystem "geo" :version "1.1")'
    new_head = commit(core, source)
    run("test", "true", code=1)
    assert rev(app) == good
    cli("module-git", base, rev(base), core)
    assert "Rescan ASDF" in cli("dev-resume", app)
    scan((base, core))
    handover = cli("dev-resume", app)
    for word in ("Check contours", "Since Render", "stale inputs", "Rebuild", "Retest", old_head, new_head):
        assert word in handover, handover
    delta = cli("dev-changes", good)
    for name in ("Layers", "Atlas", "Geometry"):
        assert name in delta
    assert "stale inputs" not in cli("dev-plan", good)
    report = cli("module-review", "development")
    assert "stale inputs" in report
    assert "Tests: Stale" in cli("dev-centre")
    cards = json.loads(cli("module-json", "development"))["apps"][0]["review"]["cards"]
    card = next(c for c in cards if c["title"] == "Atlas")
    assert card["rebuild"] == card["retest"] == 1
    for word in ("private log", "private argument", str(root)):
        assert word not in report

    # The child can write the same book. A changed input invalidates the
    # result rather than rerunning the command or overwriting the new record.
    run("test", sys.executable, "-c", """
import os, subprocess, sys
app, book, key, repo = sys.argv[1:]
env = dict(os.environ, HYPO_DB=book, HYPO_KEY_FILE=key)
subprocess.run([app, "record-set", repo, "next", "Changed by child"], env=env, check=True)
""", APP, env["HYPO_DB"], env["HYPO_KEY_FILE"], middle, code=1)
    assert rev(app) == good and "Changed by child" in cli("record", middle)
    run("test", sys.executable, "-c", "open('changed', 'w').close()", code=1)
    assert rev(app) == good
    other, bad = checkout("Invalid", '#.(error "never read this")')
    snapshot = cli("module-json", "development")
    scan((app, path), (other, bad), code=1)
    assert cli("module-json", "development") == snapshot
    commit(bad, '(defsystem "geo")')
    scan((other, bad))
    assert "Ambiguous dependency: geo" in cli("dev-resume", app)
    commit(bad, '(defsystem "different")')
    scan((other, bad))
    cli("record-link", base, "depends", app)
    assert "Dependency cycle" in cli("dev-impact", base)
    assert "Dependency cycle" in cli("module-review", "development")
    # Compare the executable of an isolated child, not a system service.
    target, folder = checkout("Standalone", '(defsystem "standalone")')
    scan((target, folder))
    exe = root / "private output"
    build = ("dev-run", target, rev(target), folder, "build", "--artifact", exe, "--", "cp", "/usr/bin/sleep", exe)
    cli(*build)
    built = rev(target)
    with subprocess.Popen([exe, "20"]) as child:
        try:
            assert "Match" in cli("dev-check", target, built, "running", str(child.pid))
        finally:
            child.terminate()
    cli("dev-check", target, built, "installed", exe, code=1)
    assert "Match" in cli("dev-check", target, rev(target), "installed", exe)
    assert "Different" in cli("dev-check", target, rev(target), "deployed", "/usr/bin/true")
    assert "Compare artifacts" in cli("dev-centre")
    assert "Compare artifacts" not in cli("dev-centre", built)
    assert str(exe) not in cli("module-json", "development")
    assert "SHA256" in cli("dev-runs", target)
    cli("dev-check", target, rev(target), "running", "invalid", code=1)
    cli("dev-check", target, rev(target), "installed", folder, code=1)
    cli(*build[:2], rev(target), *build[3:])
    assert "Installed: Recheck" in cli("dev-resume", target)
    cli("backup", root)
    cli("restore-copy", next(root.glob("hypomnema-*.kdb")), root / "restored")
    env["HYPO_DB"] = str(root / "restored/book.log")
    assert "Test fail" in cli("dev-plan", failed)
    assert "Dependency cycle" in cli("dev-plan")
    print("PASS: ASDF impact, run provenance, checkout and writer races, handover, ambiguity, cycles and recovery")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        exercise(Path(directory))
