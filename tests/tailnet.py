"""Exercise the Serve boundary with synthetic proxy requests, never a real tailnet."""
import os
from pathlib import Path
import subprocess
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

from web import APP, port


def test(root):
    host = "machine.example.ts.net:8443"
    login = "owner@example.org"
    base = f"http://127.0.0.1:{port()}"
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env.update(HYPO_DB=str(root / "test.log"), HYPO_PORT=base.split(":")[-1],
               HYPO_TAILNET_HOST=host, HYPO_TAILNET_LOGIN=login)
    subprocess.check_call([APP, "note", "Reserved for owner"], env=env)
    headers = {"Host": host, "Tailscale-User-Login": login, "X-Forwarded-Proto": "https"}

    def check(path, status, extra=None, method="GET"):
        try:
            with urlopen(Request(base + path, headers=headers | (extra or {}), method=method), timeout=5) as r:
                assert r.status == status
                assert b"Reserved for owner" in r.read()
                cookie = r.headers["set-cookie"]
                assert cookie.startswith("__Host-") and "Secure" in cookie and "HttpOnly" in cookie
        except HTTPError as error:
            assert error.code == status, (path, error.code)

    with subprocess.Popen([APP, "web", "--tailnet"], env=env) as server:
        try:
            for _ in range(400):
                assert server.poll() is None
                try:
                    check("/", 200)
                    break
                except URLError:
                    time.sleep(.1)
            else:
                raise AssertionError("Server did not start")
            for extra in ({"Host": "another.example.ts.net:8443"}, {"X-Forwarded-Proto": "http"},
                          {"Tailscale-User-Login": "another@example.org"}, {"Tailscale-User-Login": ""},
                          {"Tailscale-Funnel-Request": "true"}, {"Origin": "https://another.example.org"}):
                for path in ("/", "/sse", "/book.js"):
                    check(path, 403, extra)
            check("/enter", 404)
            check("/act", 403, method="POST")
            check("/act", 403, {"Origin": "https://" + host}, "POST")  # No CSRF token
            print("PASS: owner-only Serve workspace, host, origin, cookie and CSRF")
        finally:
            server.terminate()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        test(Path(folder))
