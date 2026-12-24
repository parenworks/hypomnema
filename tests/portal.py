"""Exercise the dedicated guest application on an encrypted, disposable book."""

import datetime
import json
import os
from pathlib import Path
import subprocess
import tempfile

from web import APP, driver_call, port, until


def run(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env.update(HYPO_DB=str(root / "book.log"), HYPO_PORTAL_PORT=str(port()))

    def cli(*args, fail=False, **settings):
        proc = subprocess.run([APP, *map(str, args)], env={**env, **settings}, capture_output=True,
                              text=True, timeout=35, cwd=root)
        assert bool(proc.returncode) == fail, (args, proc.stderr)
        return proc.stdout

    cli("keygen", root / "key")
    env["HYPO_KEY_FILE"] = str(root / "key")
    org = cli("organisation", "Estuary Works").split()[0]
    person = cli("contact", "Sam Lee", "private@example.org", "", org).split()[0]
    other = cli("organisation", "Other customer").split()[0]
    peer = cli("contact", "Robin", "", "", other).split()[0]
    through = str(datetime.date.today() + datetime.timedelta(days=7))
    reviewer = cli("portal-grant", person, org, "reviewer", through).split()[1]
    reader = cli("portal-grant", peer, other, "reader", through).split()[1]
    note, rev = cli("note", "Survey findings", "Field notes <b>literal</b> [[hypo:1]]").split()[:2]
    assert rev in cli("portal-preview", note)
    release = cli("portal-share", reviewer, note, rev, through).split()[1]
    _, latest = cli("append", note, "Unapproved text").split()[:2]
    cli("portal-share", reader, note, rev, through, fail=True)
    cli("portal-share", reader, note, latest, through)
    plan, basis = cli("note", "Site visit plan", "Confirm the safe route.").split()[:2]
    cli("portal-share", reviewer, plan, basis, through)
    address = f'http://127.0.0.1:{env["HYPO_PORTAL_PORT"]}/'
    driver = f"http://127.0.0.1:{port()}"
    with subprocess.Popen(["chromedriver", "--port=" + driver.split(":")[-1], "--log-level=WARNING"],
                          stdout=subprocess.DEVNULL) as chrome:
        try:
            def ready():
                try:
                    return driver_call(driver + "/status")["ready"]
                except OSError:
                    return False

            until(ready)
            for guest in (reviewer, reader):
                with subprocess.Popen([APP, "portal", guest], env=env, stdout=subprocess.PIPE, text=True) as server:
                    try:
                        link = next(line.strip() for line in server.stdout if line.startswith(address + "#"))
                        options = {"args": ["--headless=new", "--disable-background-networking",
                                            "--window-size=1120,800", "--no-first-run"]}
                        session = driver_call(driver + "/session", {"capabilities": {"alwaysMatch": {
                            "browserName": "chrome", "goog:chromeOptions": options}}})
                        url = driver + "/session/" + session["sessionId"]
                        try:
                            def js(script):
                                return driver_call(url + "/execute/sync", {
                                    "script": "const q=s=>document.querySelector(s);" + script, "args": []})

                            driver_call(url + "/url", {"url": link})
                            until(lambda: js('return !!q("article pre") && !location.hash'))
                            if guest == reviewer:
                                assert "Unapproved text" not in js("return document.body.innerText")
                                js('document.querySelectorAll("nav button")[1].click()')
                                assert js('return q("pre").textContent.includes("<b>literal</b>") && !q("pre a,pre b")')
                                assert "private@example.org" not in js("return document.body.innerText")
                                assert js('return q("form button").disabled')
                                js('q("#comment").value="Please mark the quay";'
                                   'q("#comment").dispatchEvent(new Event("input"));q("form button").click()')
                                until(lambda: js('return q("h3")?.innerText.includes("Changes requested")'))
                                assert "Please mark the quay" in cli("portal-list")
                                assert "Please mark the quay" not in cli("show", note)
                                cli("portal-withdraw", release)
                                js('q("#refresh").click()')
                                until(lambda: js('return document.querySelectorAll("nav button").length===1'))
                                assert js('return q("h2").textContent==="Site visit plan"')
                                js('q("form button.primary").click()')
                                until(lambda: js('return q("h3")?.innerText.includes("Accepted")'))
                                cli("portal-revoke", reviewer)
                                js('q("#refresh").click()')
                                until(lambda: js('return q("#room").hidden && !q("article").textContent'))
                            else:
                                assert js('return !q("form") && !q("#comment") && q("h1").innerText==="Other customer"')
                                assert "Please mark the quay" not in js("return document.body.innerText")
                                driver_call(url + "/window/rect", {"width": 480, "height": 740})
                                assert js('return document.body.scrollWidth <= innerWidth')
                                js('q("#close").click()')
                                assert js('return !q("article").textContent && q("#room").hidden')
                                driver_call(url + "/url", {"url": "about:blank"})
                                driver_call(url + "/url", {"url": link})
                                until(lambda: js('return q("#notice").textContent.includes("Access unavailable")'))
                                assert not js('return !!q("pre")')
                        finally:
                            driver_call(url, method="DELETE")
                    finally:
                        server.terminate()
                        server.wait(10)
        finally:
            chrome.terminate()
    events = [json.loads(line) for line in cli("portal-log", reviewer).splitlines()]
    assert [r["action"] for r in events] == ["grant", "share", "share", "review", "withdraw", "review", "revoke"]
    assert events[3]["actor"] == int(person[1:])
    assert b"Please mark the quay" not in (root / "book.log").read_bytes()
    archive = cli("backup", root).strip().removeprefix("Verified ")
    cli("restore-copy", archive, root / "restored")
    assert cli("portal-list", HYPO_DB=str(root / "restored/book.log")) == cli("portal-list")
    cli("copy-without", plan, root / "subset")
    assert not cli("portal-list", HYPO_DB=str(root / "subset/book.log"))
    print("PASS: guest isolation, reader and reviewer, pinned releases, withdrawal, revocation and encrypted recovery")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        run(Path(folder))
