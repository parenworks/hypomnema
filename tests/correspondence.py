"""Run the real file, stdin and desktop capture paths in a disposable notebook."""
import base64
from email.message import EmailMessage
from email.policy import SMTP
import json
import os
from pathlib import Path
import subprocess
import tempfile


app = Path(__file__).resolve().parents[1] / "bin/hypo"


def run(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env.update(HYPO_DB=str(root / "test.log"), HYPO_MAIL_ADDRESS="me@example.org")

    def cli(*args, data=None, fail=False):
        reply = subprocess.run([app, *args], env=env, input=data, capture_output=True, timeout=30)
        assert (reply.returncode != 0) == fail, reply.stderr
        return reply.stdout.decode()

    project = cli("record-new", "project", "Test").split()[0][1:]
    contact = cli("contact", "A", "a@example.org").split()[0][1:]
    message = EmailMessage(policy=SMTP)
    message["Subject"] = "A proposal"
    message["From"], message["To"] = "me@example.org", "a@example.org"
    message["Message-ID"] = "<one@example.org>"
    message.set_content("Searchable words\n#+end_example\n- [ ] Never a task\n[[hypo:1]]")
    message.add_alternative("<p>Ignored HTML</p>", subtype="html")
    message.add_attachment(bytes(range(256)), maintype="application", subtype="octet-stream", filename="../example")
    raw = message.as_bytes()
    path = root / "first.eml"
    path.write_bytes(raw)
    capture = ("correspondence", "import")
    review = json.loads(cli(*capture, "-", data=raw))
    assert review["direction"] == "outgoing" and len(review["files"]) == 1 and not review["duplicate"]
    assert not cli("correspondence", "list")
    cli(*capture, "-", "--confirm", review["token"], data=raw + b"extra", fail=True)
    cli(*capture, "-", data=b"From sender@example.org date\n" + raw, fail=True)
    cli(*capture, "-", data=b"x" * 4194305, fail=True)
    cli(*capture, path, "--confirm", review["token"], "--project", contact, fail=True)
    assert not cli("correspondence", "list")
    saved = cli(*capture, path, "--confirm", review["token"], "--project", project, "--contact", contact,
                "--follow-up", "2030-12-15").split()[0][1:]
    assert "#" + saved in cli("record-notes", project)
    assert "#" + saved in cli("search", "Searchable words")
    assert "#" + saved in cli("correspondence", "list", project)
    assert "Ignored HTML" not in cli("show", saved)
    assert "Follow up" in cli("follow-ups")
    cli("extract", saved, "message.eml", root / "out.eml")
    assert (root / "out.eml").read_bytes() == raw
    again = json.loads(cli(*capture, "-", data=raw + b"\r\n"))
    assert again["duplicate"] == int(saved)
    cli(*capture, "-", "--confirm", again["token"], data=raw + b"\r\n", fail=True)
    reply = b"From: a@example.org\r\nSubject: Re: proposal\r\nIn-Reply-To: <one@example.org>\r\n" \
            b"Content-Type: text/html\r\n\r\n<p>Reply</p><script>Ignored</script>"
    source = {"message": base64.b64encode(reply).decode(), "project": int(project), "kind": "task"}
    with subprocess.Popen([app, "desktop-stdio"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env,
                          text=True) as worker:
        def call(op, **fields):
            worker.stdin.write(json.dumps(dict(fields, op=op)) + "\n")
            worker.stdin.flush()
            return json.loads(worker.stdout.readline())

        call("browse")
        result = call("mail-preview", **source)["panel"]["mail"]
        assert result["parent"] == int(saved) and result["body"] == "Reply"
        data = call("mail-import", **source, token=result["token"])
        assert data["requests"][0]["state"] == "pending"
        assert not any(row["kind"] == "work-item" for row in data["records"])
        worker.stdin.close()
        worker.wait(timeout=15)
    print("PASS: review, original bytes, deduplication, links, reminder, threading and pending request")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        run(Path(directory))
