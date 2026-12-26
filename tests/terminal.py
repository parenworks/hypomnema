"""Drive the actual application on a disposable notebook and pseudo-terminal."""

import datetime
import fcntl
import os
from pathlib import Path
import pty
import select
import struct
import subprocess
import tempfile
import termios
import time


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def exercise(env):
    master, slave = pty.openpty()
    initial = termios.tcgetattr(slave)
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 22, 95, 0, 0))
    proc = subprocess.Popen([APP], env=env, stdin=slave, stdout=slave, stderr=slave)

    def step(keys, expected):
        if keys:
            os.write(master, keys)
        data = b""
        deadline = time.monotonic() + 12
        while expected not in data:
            assert time.monotonic() < deadline and proc.poll() is None, (expected, data[-700:])
            if select.select([master], [], [], 0.2)[0]:
                data += os.read(master, 8192)
        return data

    try:
        step(b"", b"No notes here yet")
        step(b"n", b"Title: ")
        step(b"Weekend\r", b"Add checklist item")
        step(b"c", b"Item: ")
        step(b"Coffee\r", b"0 of 1 checked")
        step(b"x", b"1 of 1 checked")
        step(b"h", b"HISTORY / READ ONLY")
        step(b"j", b"0 of 1 checked")
        step(b"\rx", b"History is read only")
        step(b"h", b"1 of 1 checked")
        step(b"a\x1b[200~* Errands\n- [ ] Tea\x1b[201~\r", b"1 of 2 checked")
        step(b"o", b"Outline")
        step(b"\r", b"> * Errands")
        step(b"e\x15* Saturday\r", b"> * Saturday")
        tomorrow = (datetime.date.today() + datetime.timedelta(days=1)).isoformat().encode()
        step(b"s" + tomorrow + b"\r", tomorrow)
        step(b"a" + b"z" * 90 + b" end-of-line\r", b" ->")
        step(b"]]", b"end-of-line")
        step(b"e\x1b[H\x1b[3~A\x1b[CB\x1b[F\x1b[D!\r", b"> AzB")
        step(b"?", b"Keyboard guide")
        step(b"?", b"> AzB")
        step(b"2", b"SELECTED")
        step(b"3", b"Nothing scheduled for today")
        step(b"g", b"AGENDA")
        step(b"/coffee\r", b"FIND / coffee")
        step(b"E", b"EDITING")
        step(b"\x1b[F\rDraft", b"Modified")
        step(b"\x1a", b"Draf\x1b[K")
        step(b"\x19", b"Draft")
        step(b"\x1b", b"keep draft")
        step(b"k\r", b"READER")
        step(b"E", b"Recover saved draft")
        step(b"y\r", b"Draft")
        step(b"\x13", b"Saved")
        step(b"\x1b", b"READER")
        step(b"\x10", b"COMMANDS")
        step(b"set tags\r", b"tags: ")
        step(b"food/home\r", b"food/home")
        step(b"\x10new record\r", b"RECORD TYPE")
        step(b"project\r", b"Record name: ")
        step(b"Weekend plan\r", b"Created record #")
        step(b"\x10browse records\r", b"RECORDS")
        step(b"weekend\r", b"Link: Weekend")
        step(b"\r", b"Document linked")
        project = subprocess.check_output([APP, "records", "project"], env=env, text=True).split()[0]
        subprocess.check_output([APP, "work-add", project, "task", "Pack boots"], env=env)
        step(b"\x10project work\r", b"PROJECTS")
        step(b"weekend\r", b"VIEW")
        step(b"board\r", b"Pack boots")
        step(b"\r", b"Set state: done")
        step(b"done\r", b"Pack boots: done")
        assert b"1 of 1 done" in subprocess.check_output([APP, "work"], env=env)
        step(b"\x10project work\r", b"PROJECTS")
        step(b"weekend\r", b"VIEW")
        step(b"forecast\r", b"Critical")
        step(b"boots\r", b"Pack boots")
        step(b"\x10project work\r", b"PROJECTS")
        step(b"weekend\r", b"VIEW")
        step(b"capacity\r", b"min free")
        step(b"\r", b"Weekend plan")
        step(b"\x10reports\r", b"REPORT SCOPE")
        step(b"weekend\r", b"As of (date")
        step(b"\r", b"Compare with")
        step(b"\r", b"Work 1/1 done")
        step(b"boots\r", b"Pack boots")
        subprocess.check_output([APP, "module-enable", "research"], env=env)
        step(b"\x10new record\r", b"RECORD TYPE")
        step(b"claim\r", b"Record name: ")
        step(b"River depth\r", b"Created record #")
        step(b"\x10application home\r", b"Research")
        step(b"research\r", b"Support 0 / Contrary 0")
        step(b"river depth\r", b"River depth / proposed")
        subprocess.check_output([APP, "module-enable", "development"], env=env)
        subprocess.check_output([APP, "record-new", "repository", "Charts", "next=Check contours"], env=env)
        step(b"\x10development command centre\r", b"Charts #")
        step(b"charts\r", b"HANDOVER")
        step(b"contours\r", b"Check contours")
        site = subprocess.check_output([APP, "facility", "Riverside"], env=env, text=True).split()[0]
        subprocess.check_output([APP, "record-link", project, "document", site], env=env)
        step(b"\x10project directory\r", b"PROJECT, PROGRAMME OR PORTFOLIO")
        step(b"weekend\r", b"Riverside")
        step(b"\r", b"Riverside   /   0 lines")
        step(b"J", b"Journal /")
        step(b"E[[Week\t", b"LINK NOTE")
        step(b"\r", b"[[hypo:1][Weekend]]")
        step(b"\x13", b"Saved")
        step(b"\x1b", b"READER")
        step(b"L", b"NOTE   /   Weekend")
        step(b"5", b"MONTH")
        step(b"w", b"WEEK")
        step(b"\x1b", b"NOTE   /   Weekend")
        step(b"5d2028-01-31\r", b"Monday 31 January")
        step(b"nCancelled\r\r", b"Reminder (min)")
        step(b"\x1b", b"Monday 31 January")
        step(b"nDentist\r", b"Time (HH:MM)")
        step(b"25:00\r", b"Use HH:MM")
        step(b"14:30\r", b"Reminder (min)")
        step(b"10081\r", b"Use 0 to 10080")
        step(b"15\r", b"Saved   Reminder 15 min before")
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 21, 58, 0, 0))
        step(b"", b"n New   r Reminder")
        step(b"nShopping\r\r\r", b"Saved   No reminder")
        step(b"j", b"2/2")
        step(b"r\x1530\r", b"Saved   Reminder 30 min before")
        step(b"\r", b"NOTE   /   Dentist")
        step(b"W", b"Web address: ")
        step(b"https://example.org/review\r", b"Label (optional): ")
        step(b"Paper\r", b"> Paper")
        step(b"L", b"FOLLOW LINK")
        step(b"\r", b"NOTE   /   Dentist")
        document = Path(env["HYPO_TEST_OPEN"]).parent / "Site #1.org"
        document.write_text("Local document")
        alias = document.with_name("Alias.org")
        alias.symlink_to(document)
        table = (f"| Site | Evidence |\n|---+---|\n| Coast | [[file:{document}][Survey]] |\n"
                 f"| Hill | [[file:{alias}][Alias]] |\n| Park | [[hypo:1][Field work]] |")
        step(b"a\x1b[200~" + table.encode() + b"\x1b[201~\r", b"Field work")
        step(b"k", b"Alias")
        step(b"Lalias\r", b"LOCAL FILE")
        step(b"o", b"Cannot open this local document")
        step(b"k", b"Survey")
        step(b"L", b"FOLLOW LINK")
        step(b"survey\r", b"LOCAL FILE")
        step(b"o", b"READER")
        step(b"e", b"Survey]] |")
        step(b"\x1b", b"READER")
        step(b"Lfield work\r", b"NOTE   /   Weekend")
        os.write(master, b"q")
        assert proc.wait(timeout=8) == 0
        assert termios.tcgetattr(slave) == initial
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        os.close(master)
        os.close(slave)


def run(root):
    db = root / "private notebook" / "book.log"
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env.update(HYPO_DB=str(db), NO_COLOR="1", HYPO_INTERNAL_CLIPBOARD="1")

    def cli(*args, text=None):
        return subprocess.check_output([APP, *args], input=text, text=True, env=env)

    opener = root / "xdg-open"
    opener.write_text('#!/bin/sh\nprintf "%s\\n" "$@" >> "$HYPO_TEST_OPEN"\n')
    opener.chmod(0o700)
    opened = root / "opened"
    env.update(PATH=str(root) + os.pathsep + env["PATH"], HYPO_TEST_OPEN=str(opened))
    exercise(env)
    assert opened.read_text().splitlines() == ["https://example.org/review", str(root / "Site #1.org")]
    assert db.stat().st_mode & 0o077 == 0
    assert db.parent.stat().st_mode & 0o077 == 0
    assert "Weekend" in cli("agenda")
    agenda = cli("agenda")
    assert "2028-01-31 14:30 ~30  Dentist" in agenda and "Cancelled" not in agenda
    assert "2028-01-31  Shopping" in agenda
    assert "* Saturday" in cli("outline", "1")
    assert "- [ ] Coffee" in cli("show", "1", "b2")
    assert "- [X] Coffee" in cli("show", "1")
    assert "Draft" in cli("show", "1")
    assert "Weekend" in cli("search", "#food")
    assert "Journal /" in cli("backlinks", "1")
    assert "AzB" + "z" * 88 + " end-of-lin!e" in cli("show", "1")
    source = "* Shopping\n\n- [ ] Lemons\n\n[[hypo:1][Related]]\n"
    ref = cli("note", "Groceries", "-", text=source).split()[0]
    assert cli("export", ref).split("\n", 2)[2] == source
    assert "Groceries" in cli("backlinks", "1")
    assert "Groceries" in cli("search", "lemons")
    url = "https://example.org/read?id=4&part=2"
    cli("link", ref, url, "A paper")
    assert cli("links", ref).strip() == f"1  {url}  A paper"
    assert f"[[{url}][A paper]]" in cli("show", ref)
    assert "\x1b" not in cli("show", ref)
    master, slave = pty.openpty()
    try:
        color_env = env.copy()
        color_env.pop("NO_COLOR", None)
        subprocess.run([APP, "show", ref], env=color_env, stdout=slave, check=True)
        assert f"\x1b]8;;{url}\x1b\\".encode() in os.read(master, 8192)
    finally:
        os.close(master)
        os.close(slave)
    cli("open-link", ref, "1")
    assert opened.read_text().splitlines()[-1] == url
    print("PASS: capture, paste, outline, editing, checklist, agenda, reopen, history and Org export")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        run(Path(temp))
