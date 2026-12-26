"""Decode one bounded RFC 5322 message for the Lisp importer. No file or network access."""
import base64
from email import policy
from email.parser import BytesParser
from hashlib import sha256
from html.parser import HTMLParser
import json
import re
import sys
import unicodedata


class PlainHTML(HTMLParser):
    def __init__(self):
        super().__init__()
        self.hidden = 0
        self.text = []

    def handle_starttag(self, tag, attrs):
        if tag in ("script", "style", "head"):
            self.hidden += 1
        elif tag in ("br", "div", "p", "li", "tr"):
            self.text.append("\n")

    def handle_endtag(self, tag):
        if tag in ("script", "style", "head") and self.hidden:
            self.hidden -= 1

    def handle_data(self, text):
        if not self.hidden:
            self.text.append(text)


def clean(text):
    return "".join(c if c == "\n" or unicodedata.category(c) not in
                   ("Cc", "Cf", "Cs", "Zl", "Zp") else " " for c in text)


def decode(raw):
    msg = BytesParser(policy=policy.default).parsebytes(raw)
    if msg.get_unixfrom() or len(msg.get_all("From", [])) != 1 or msg.defects:
        raise ValueError("Expected one message, not an mbox or malformed headers")

    def header(key):
        return " ".join(clean(str(h)).replace("\n", " ") for h in msg.get_all(key, [])).strip()

    subject = header("Subject") or "(no subject)"
    if not header("From") or len(subject) > 998 or len(msg.get_all("Message-ID", [])) > 1:
        raise ValueError("Invalid headers")
    body = msg.get_body(preferencelist=("plain", "html"))
    text = ""
    if body:
        try:
            text = body.get_content()
        except LookupError:
            text = body.get_payload(decode=True).decode("utf-8", errors="replace")
        if body.get_content_type() == "text/html":
            parser = PlainHTML()
            parser.feed(text)
            parser.close()
            text = "".join(parser.text)
    text = clean(text.replace("\r\n", "\n").replace("\r", "\n")).strip()
    if len(text) > 100000 or text.count("\n") > 5000:
        raise ValueError("Message text too long")
    files = []

    def visit(part):
        if part is body:
            return
        if part.is_multipart() and not part.is_attachment() and part.get_content_maintype() == "multipart":
            for child in part.iter_parts():
                visit(child)
        elif part.is_attachment() or part.get_filename() or part.get_content_maintype() != "text":
            # A nested email stays inside the original, never becomes the outer body.
            data = None if part.is_multipart() else part.get_payload(decode=True)
            name = clean(part.get_filename() or part.get_content_type()).replace("\n", " ")
            files.append(dict(name=name[:255], type=part.get_content_type(),
                              size=len(data or b""), sha256=sha256(data).hexdigest() if data is not None else ""))

    visit(msg)
    if len(files) > 128:
        raise ValueError("Too many parts")
    date = msg["Date"].datetime if msg["Date"] else None
    return {"subject": subject, "date": header("Date"), "timestamp": date.isoformat() if date else "",
            "from": header("From"),
            "sender": clean(msg["From"].addresses[0].addr_spec), "to": header("To"), "cc": header("Cc"),
            "messageId": header("Message-ID"), "inReplyTo": header("In-Reply-To"),
            "references": header("References"), "body": text, "files": files,
            "parents": re.findall(r"<[^<>\s]+>", header("References") + " " + header("In-Reply-To"))}


if __name__ == "__main__":
    try:
        raw = base64.b64decode(sys.stdin.buffer.read(), validate=True)
        print(json.dumps(decode(raw), ensure_ascii=False))
    except (ValueError, IndexError, TypeError, RecursionError, UnicodeError):
        sys.exit(1)
