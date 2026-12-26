"""Exercise the real Fluxion client against a disposable notebook using ChromeDriver."""

import hashlib
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


APP = Path(__file__).resolve().parents[1] / "bin/hypo"


def port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def until(fn, seconds=6):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if result := fn():
            return result
        time.sleep(.1)
    raise AssertionError("Timed out waiting for browser state")


def driver_call(url, data=None, method=None):
    req = Request(url, None if data is None else json.dumps(data).encode(),
                  {"Content-Type": "application/json"}, method=method)
    with urlopen(req, timeout=20) as stream:
        return json.load(stream)["value"]


def check_browser(driver, link, cli, pinned):
    def ready():
        try:
            return driver_call(driver + "/status")["ready"]
        except URLError:
            return False

    until(ready)
    config = {"browserName": "chrome", "goog:chromeOptions": {"args": [
        "--headless=new", "--disable-background-networking", "--no-first-run", "--window-size=1320,960"]}}
    session = driver_call(driver + "/session", {"capabilities": {"alwaysMatch": config}})
    url = driver + "/session/" + session["sessionId"]

    def js(script):
        return driver_call(url + "/execute/sync", {
            "script": "const q=s=>document.querySelector(s);" + script, "args": []})

    def wait(condition):
        try:
            until(lambda: js("return Boolean(" + condition + ")"))
        except AssertionError:
            raise AssertionError((condition, js("return document.body.innerText.slice(-400)"))) from None

    def click(selector):
        js(f'q({json.dumps(selector)}).click()')

    def drag(source, destination):
        points = js('return ' + json.dumps([source, destination]) + '''.map(s=>{
          const box=q(s).getBoundingClientRect();
          return {x:Math.round(box.x+box.width/2),y:Math.round(box.y+box.height/2)};
        })''')
        driver_call(url + "/actions", {"actions": [{"type": "pointer", "id": "mouse",
            "parameters": {"pointerType": "mouse"}, "actions": [
                {"type": "pointerMove", **points[0]}, {"type": "pointerDown", "button": 0},
                {"type": "pointerMove", "duration": 150, **points[1]},
                {"type": "pointerUp", "button": 0}]}]})

    def check_theme(theme):
        wait(f'getComputedStyle(q("html")).colorScheme === "{theme}" && '
             f'[...document.querySelectorAll("[data-theme-choice={theme}]")].some('
             'button => button.offsetWidth && button.getAttribute("aria-pressed")==="true")')

    try:
        driver_call(url + "/url", {"url": link})
        wait('q(".writing h1")?.innerText==="Groceries" && !location.hash')
        check_theme("dark")
        wait('q(".note-heading img")?.naturalWidth > 0')
        click(".directory [data-theme-choice=light]")
        check_theme("light")
        driver_call(url + "/refresh", {})
        wait('q(".writing h1")?.innerText==="Groceries"')
        check_theme("light")
        assert not js("return document.body.scrollWidth>innerWidth")
        click(".item")
        wait('q(".checked")')
        assert "[X] Coffee" in cli("show", "1")
        js('q(".append input").value="Tea";q(".append").requestSubmit()')
        wait('document.querySelectorAll(".item").length===2')
        cli("append", "1", "From the terminal")
        wait('q(".writing").innerText.includes("From the terminal")')
        check_theme("light")
        click("[data-param-op=edit]")
        wait('q("textarea")')
        assert js('return q("textarea").value') == "\n- [X] Coffee\n- [ ] Tea\nFrom the terminal"
        js('q("textarea").value="Browser draft"')
        click(".editor [data-theme-choice=dark]")
        check_theme("dark")
        cli("append", "1", "Newer revision")
        time.sleep(1.4)
        assert js('return q("textarea").value') == "Browser draft"
        js('q(".editor").requestSubmit()')
        wait('q(".notice")?.innerText.includes("changed elsewhere")')
        assert "Newer revision" in cli("show", "1")
        assert js('return q("textarea").value') == "Browser draft"
        js('q(".editor").requestSubmit()')
        wait('q(".writing .line")?.innerText==="Browser draft"')
        assert "Groceries" in cli("search", "Browser draft")
        click("[data-param-op=edit]")
        wait('q("textarea")')
        js('q("textarea").value="* Sources\\n- [ ] Read paper";q("textarea").setSelectionRange(21,26)')
        click("[data-mark=link]")
        wait('q(".link-dialog[open]")')
        assert js('return q("[name=caption]").value') == "paper"
        js('q("[name=address]").value="https://example.org/p?a=1&b=2";'
           'q(".link-dialog form").requestSubmit()')
        wait('q("textarea").value.endsWith("[[https://example.org/p?a=1&b=2][paper]]")')
        example = ("\nSee https://example.org/end. [[file:/tmp/x][Local file]] <img>\n"
                   "| Host | Notes | Price | File |\n|---+---+---+---|\n"
                   f"| A | [[hypo:1][Groceries]] | 15 | [[file:{pinned}][Providers.org]] |\n"
                   "| B | | -3 | [[file:../lab.txt][Lab]] |\n| C | =code= |\n"
                   "#+begin_src\n| [[file:/tmp/literal]] |\nhttps://example.org/literal\n#+end_src")
        js('q("textarea").value+=' + json.dumps(example) + ';q(".editor").requestSubmit()')
        wait('q(".task-label a")?.innerText==="paper"')
        assert js('return document.querySelectorAll(".writing a").length') == 2
        assert js('return q(".task-label a").href') == "https://example.org/p?a=1&b=2"
        assert js('return q(".line a").href') == "https://example.org/end"
        assert js('return q(".line").innerText') == "See https://example.org/end. Local file <img>"
        assert js('return q(".org-table thead tr").cells.length') == 4
        assert js('return [...q(".org-table tbody").rows].map(r=>[...r.cells].map(c=>c.innerText))') == [
            ["A", "Groceries", "15", "Providers.org"], ["B", "", "-3", "Lab"], ["C", "code", "", ""]]
        assert js('return q(".org-table code").innerText === "code" && q(".note-link").dataset.paramArg==="1"')
        assert js('return q(".writing").innerText.includes("| [[file:/tmp/literal]] |")')
        assert js('return document.querySelectorAll(".org-table").length') == 1
        click(".line .file-link")
        wait('q(".file-dialog[open] .file-path")?.textContent==="/tmp/x"')
        assert js('return !q(".file-dialog a").hasAttribute("href")')
        click(".file-dialog .primary")
        wait('!q(".file-dialog")')
        click(".org-table .file-link")
        wait('q(".file-dialog pre")?.textContent==="Pinned <img> A & B"')
        assert not js('return !!q(".file-dialog img")')
        click(".file-dialog .primary")
        wait('!q(".file-dialog")')
        # The earlier conflict made a new note; attach evidence to that copy.
        current = js('return q("article").id.split("-")[1]')
        cli("attach", current, str(pinned.parent / "lab.txt"))
        wait('q(".org-table tbody tr:nth-child(2) .file-link")?.dataset.copy')
        click(".org-table tbody tr:nth-child(2) .file-link")
        wait('q(".file-dialog pre")?.textContent==="Archived evidence"')
        click(".file-dialog .primary")
        wait('!q(".file-dialog")')
        click("[data-param-op=edit]")
        wait('q("textarea")')
        assert js('return q("textarea").value').endswith(example)
        click("[data-param-op=cancel]")
        wait('q(".org-table")')
        print("PASS: semantic Org tables, wiki links, pinned files, saved copies and untouched editor source")
        assert js('return q(".line a").target==="_blank" && q(".line a").rel.includes("noreferrer")')
        js('q(".task-label a").addEventListener("click",e=>e.preventDefault());q(".task-label a").click()')
        assert js('return q(".task .item").getAttribute("aria-checked")==="false"')
        click(".task .item")
        wait('q(".task.checked a")?.innerText==="paper"')
        click("[data-param-arg=Agenda]")
        wait('q(".empty [data-param-op=event]")')
        click(".empty [data-param-op=event]")
        wait('q(".fields [name=title]")')
        js('q("[name=title]").value="Cancelled meeting";q("[name=date]").value=""')
        assert not js('return q(".editor").checkValidity()')
        click("[data-param-op=cancel]")
        wait('!q(".editor")')
        assert "Cancelled meeting" not in cli("search", "Cancelled meeting")
        click(".new-event")
        wait('q(".fields [name=title]")')
        js('q("[name=title]").value="Planning call";q("[name=date]").value="2030-01-20";'
           'q("[name=time]").value="00:15";q("[name=repeat]").value="weekly";q("[name=until]").value="2030-01-27"')
        click("[data-minutes='30']")
        wait('q(".alarm-preview").innerText.includes("2030-01-19 at 23:45")')
        js('q(".editor").requestSubmit()')
        wait('q(".schedule-link")?.innerText.includes("Reminder 30 min before")')
        row, = cli("agenda").splitlines()
        assert "2030-01-20 00:15 weekly until=2030-01-27 ~30  Planning call" in row
        assert "Planning call" not in cli("week", "2030-02-03")
        assert len(cli("history", row.split()[0][1:]).splitlines()) == 1
        assert js('return q(".directory-title h1").innerText') == "Agenda"
        click("[data-param-arg=Calendar]")
        wait('q(".month-grid")?.offsetWidth')
        js('const date=q(".jump-date input");date.value="2028-01-31";'
           'date.dispatchEvent(new Event("change",{bubbles:true}))')
        wait('q(".period h1").innerText==="January 2028"')
        click("[aria-label='Next month']")
        wait('q(".selected .day-number")?.dataset.paramArg==="2028-02-29"')
        assert js('return q(".jump-date input").value') == "2028-02-29"
        click(".day-agenda [data-param-op=event]")
        wait('q("[name=date]")?.value==="2028-02-29"')
        js('q("[name=title]").value="Leap day";q(".editor").requestSubmit()')
        wait('q(".day-agenda")?.innerText.includes("Leap day")')
        click(".appointment")
        wait('q("article h1")?.innerText==="Leap day"')
        click(".back")
        wait('q(".day-agenda")?.innerText.includes("Leap day")')
        click(".day-agenda [data-param-op=event]")
        wait('q("[name=duration]")')
        js('q("[name=title]").value="Studio";q("[name=time]").value="10:30";'
           'q("[name=duration]").value="90";q("[name=calendar]").value="Research";'
           'q("[name=colour]").value="lilac"')
        click("[data-minutes='15']")
        wait('q(".end-preview").innerText.includes("12:00")')
        js('q(".editor").requestSubmit()')
        wait('q(".day-agenda [data-colour=lilac].appointment")?.innerText.includes("10:30-12:00")')
        click(".calendar-filters [data-colour=lilac]")
        wait('!q(".day-agenda").innerText.includes("Leap day")')
        drag(".month-grid .cal-entry[data-colour=lilac]", ".day-number[data-param-arg='2028-02-23']")
        wait('q(".jump-date input").value==="2028-02-23" && q(".appointment")?.innerText.includes("10:30")')
        click("[data-param-arg=week]")
        wait('q(".week-grid .cal-entry[data-colour=lilac]")')
        assert js('return q(".slot .cal-entry").offsetHeight > q(".slot .cal-entry").parentElement.offsetHeight')
        drag(".slot .cal-entry", ".slot-add[data-param-arg='2028-02-24'][data-param-time='13:00']")
        wait('q(".appointment")?.innerText.includes("13:00-14:30")')
        assert "2028-02-24 13:00 ~15  Studio" in cli("agenda")
        assert "DTEND:20280224T143000" in cli("ics")
        # A terminal edit can arrive during a drag. Drop must use the original revision.
        studio = js('return q(".appointment").dataset.paramArg')
        old_revision = js('return q(".appointment").dataset.revision')
        js('q(".appointment").dispatchEvent(new DragEvent("dragstart",'
           '{bubbles:true,dataTransfer:new DataTransfer()}))')
        cli("append", studio, "Changed while dragging")
        wait(f'q(".appointment").dataset.revision !== "{old_revision}"')
        js('q(".slot-add[data-param-time=\\\"09:00\\\"]").dispatchEvent(new DragEvent("drop",'
           '{bubbles:true,cancelable:true,dataTransfer:new DataTransfer()}))')
        wait('q(".notice")?.innerText.includes("changed elsewhere")')
        assert "2028-02-24 13:00 ~15  Studio" in cli("agenda")
        assert "Changed while dragging" in cli("show", studio)
        click(".appointment")
        wait('q(".schedule-link")?.innerText.includes("Research")')
        click(".schedule-link")
        wait('q("[name=duration]")?.value==="90" && q("[name=colour]").value==="lilac"')
        js('q("[name=duration]").value="60";q(".editor").requestSubmit()')
        wait('q(".schedule-link")?.innerText.includes("13:00-14:00")')
        click(".back")
        wait('q(".calendar-filters")')
        click(".day-agenda [data-param-op=event]")
        wait('q("[name=calendar]")?.value==="Research"')
        js('q("[name=title]").value="Short call";q("[name=time]").value="13:30";'
           'q("[name=duration]").value="20";q(".editor").requestSubmit()')
        wait('document.querySelectorAll(".slot [data-colour=lilac]").length===2')
        assert js('''const [a,b]=[...document.querySelectorAll(".slot .cal-entry")]
                      .map(card=>card.getBoundingClientRect());
                     return a.right<=b.left && a.bottom>b.top && b.width>0''')
        click(".calendar-filters button")
        wait('q(".calendar-filters button").getAttribute("aria-pressed")==="true"')
        click("[data-param-arg=month]")
        wait('q(".month-grid")')
        js('const date=q(".jump-date input");date.value="2030-01-27";'
           'date.dispatchEvent(new Event("change",{bubbles:true}))')
        wait('q(".appointment")?.innerText.includes("Planning call")')
        click("[data-param-arg=week]")
        wait('q(".week-grid .repeats")?.innerText.includes("00:15")')
        assert not js('return q(".week-grid .repeats").draggable')
        series = row.split()[0][1:]
        cli("reschedule", series, "2030-01-27", "2030-01-25", "11:45")
        wait('q(".week-grid .repeats")?.innerText.includes("11:45")')
        cli("skip", series, "2030-01-27")
        wait('!q(".week-grid .repeats")')
        cli("reset-date", series, "2030-01-27")
        wait('q(".week-grid .repeats")?.innerText.includes("00:15")')
        click(".slot-add[data-param-arg='2030-01-24'][data-param-time='13:00']")
        wait('q("[name=date]")?.value==="2030-01-24" && q("[name=time]")?.value==="13:00"')
        click("[data-param-op=cancel]")
        wait('q(".week-grid .selected .day-number")?.dataset.paramArg==="2030-01-24"')
        cli("schedule", row.split()[0][1:], "2030-01-20", "00:15", "weekly", "!2030-01-24", "~30")
        wait('q(".day-agenda .due")?.innerText.includes("Deadline")')
        assert "Reminder" not in js('return q(".day-agenda .due").innerText')
        click(".slot-add[data-param-arg='2030-01-24'][data-param-time='']")
        wait('q("[name=date]")?.value==="2030-01-24" && q("[name=time]")?.value===""')
        click("[data-param-op=cancel]")
        wait('q(".week-grid .repeats")')
        click(".week-grid .repeats")
        wait('q("article h1")?.innerText==="Planning call"')
        driver_call(url + "/goog/cdp/execute", {"cmd": "Emulation.setDeviceMetricsOverride",
                    "params": {"width": 390, "height": 844, "mobile": True, "deviceScaleFactor": 1}})
        wait('q(".back")?.offsetWidth')
        check_theme("dark")
        click("article [data-theme-choice=light]")
        check_theme("light")
        click(".back")
        wait('q(".week-grid")?.offsetWidth && q(".appointment")?.innerText.includes("Planning call")')
        assert js('return q(".planner").scrollWidth<=innerWidth')
        click("[data-param-arg=month]")
        wait('q(".month-grid")?.offsetWidth')
        click(".day-number[data-param-arg='2030-01-21']")
        wait('q(".selected .day-number").dataset.paramArg==="2030-01-21"')
        assert js('return q(".planner").scrollWidth<=innerWidth')
        check_theme("light")
        assert js('return q(".new-event").offsetWidth && document.body.scrollWidth<=innerWidth')
        click(".new-event")
        wait('q(".fields [name=title]")')
        assert js('return q("[name=date]").value') == "2030-01-21"
        js('q("[name=title]").value="Library visit"')
        click("[data-minutes='0']")
        wait('q(".alarm-preview").innerText.includes("2030-01-21 at 09:00")')
        js('q(".editor").requestSubmit()')
        wait('q(".day-agenda")?.innerText.includes("Reminder at start")')
        assert "2030-01-21 ~0  Library visit" in cli("agenda")
        click("[data-param-arg=Agenda]")
        wait('q(".directory-title h1")?.innerText==="Agenda"')
        wait('q(".create").offsetWidth')
        click(".create")
        wait('q(".editor")')
        js('q(".title").value="Walk";q("textarea").value="* Saturday\\n- [ ] Pack lunch";'
           'q(".editor").requestSubmit()')
        wait('q(".writing h1")?.innerText==="Walk"')
        click("[data-param-op=schedule]")
        wait('q(".fields")')
        js('q("[name=date]").value="2030-01-20";q("[name=time]").value="14:30";'
           'q("[name=lead]").value="15";q(".editor").requestSubmit()')
        wait('q(".schedule-link")?.innerText.includes("Reminder 15 min before")')
        assert "2030-01-20 14:30 ~15" in cli("agenda")
        assert not js("return document.body.scrollWidth>innerWidth")
        js('q(".new-topic input").value="Fieldwork";q(".new-topic").requestSubmit()')
        wait('q(".writing h1")?.innerText==="Fieldwork"')
        click(".back")
        click('[data-param-arg="All notes"]')
        wait('q(".directory-title h1")?.innerText==="All notes"')
        js('[...document.querySelectorAll(".entry")].find(b=>b.innerText.includes("Walk")).click()')
        wait('q(".writing h1")?.innerText==="Walk"')
        click(".topic-links button")
        wait('q(".topic-links button")?.ariaPressed==="true"')
        click(".back")
        click('nav [data-param-arg^="topic/"]')
        wait('q(".directory-title h1")?.innerText==="Fieldwork"')
        click(".entry")
        wait('q(".topic-member")?.innerText.includes("Walk")')
        assert not js("return document.body.scrollWidth>innerWidth")
        parent = cli("opportunity", "Harbour", "Sam Lee", "Proposal", "Design", "EUR 600").split()[0]
        action = cli("follow-up", parent, "Call Sam", "2000-01-02", "10:00").split()[0]
        click(".back")
        click('nav [data-param-arg="Pipeline"]')
        wait('q(".entry")?.innerText.includes("Sam Lee")')
        click(".entry")
        wait('q(".writing")?.innerText.includes("EUR 600") && q(".writing")?.innerText.includes("Call Sam")')
        click(".back")
        click('nav [data-param-arg="Follow-ups"]')
        wait('q(".entry")?.innerText.includes("Overdue") && q(".entry")?.innerText.includes("Harbour")')
        cli("done", action, "2000-01-02")
        wait('q(".entries")?.innerText.includes("No matching notes")')
        assert "No open follow-up" in cli("pipeline")
        org = cli("organisation", "Harbour Works").split()[0]
        contact = cli("contact", "Sam", "sam@example.org", "0123", org).split()[0]
        cli("relate", parent, "person", contact)
        cli("rename", contact, "Sam Reed")
        assert "Sam Reed" in cli("pipeline") and "Harbour Works" in cli("contacts")
        click('nav [data-param-arg="Contacts"]')
        wait('q(".entries")?.innerText.includes("Sam Reed")')
        click(".entry")
        wait('q(".writing h1")?.innerText==="Harbour Works" && q(".crm-link")?.innerText.includes("Sam Reed")')
        click(".crm-link")
        wait('q(".writing")?.innerText.includes("sam@example.org")')
        click(f'.crm-link[data-param-arg="{parent.lstrip("#")}"]')
        wait('q(".writing h1")?.innerText==="Harbour" && q(".writing")?.innerText.includes("Sam Reed")')
        row = cli("record-new", "project", "Observatory", "status=Reading").split()[0]
        wait('q(".record-members button")?.textContent.includes("Observatory")')
        wait('document.querySelectorAll(`nav [data-param-arg="record/' + row[1:] + '"]`).length===2')
        click(".record-members summary")
        click(".record-members button")
        wait('q(".record-members button")?.getAttribute("aria-pressed")==="true"')
        assert "Harbour" in cli("record-notes", row)
        cli("dev-sextant", parent, "/work/notes.lisp", "32", "1")
        wait('q(".development")?.textContent.includes("notes.lisp:32:1")')
        click(f'nav [data-param-arg="record/{row[1:]}"]')
        wait('q(".record-summary")?.textContent.includes("Reading") && q(".entry")?.textContent.includes("Harbour")')
        cli("record-set", row, "status", "Finished")
        wait('q(".record-summary")?.textContent.includes("Finished")')
        wait('document.querySelectorAll(`nav [data-param-arg="record/' + row[1:] + '"]`).length===1')
        print("PASS: live record creation, membership, properties and development links")
        first = cli("work-add", row, "task", "Align telescope").split()[0]
        second = cli("work-add", row, "milestone", "First light", "2027-03-01").split()[0]
        cli("record-link", second, "depends-on", first)
        click('nav [data-param-arg="Projects"]')
        wait('q(".work-card[data-lane=blocked]")?.innerText.includes("Align telescope")')
        click('[data-param-op="work-scope"][data-param-arg="' + row[1:] + '"]')
        wait('q(`[data-param-op="work-scope"][aria-pressed=true]`)?.innerText.includes("Observatory")')
        click('[data-param-state="doing"]')
        wait('q(".work-card[data-lane=doing]")?.innerText.includes("Align telescope")')
        click('[data-param-state="done"]')
        wait('q(".work-card[data-lane=ready]")?.innerText.includes("First light")')
        click('[data-param-arg="schedule"]')
        wait('q(".work-groups.schedule .work-title")?.textContent.includes("First light")')
        click('[data-param-arg="forecast"]')
        wait('q(".forecast [data-critical=yes]")?.innerText.includes("Align telescope")')
        wait('q(".forecast")?.innerText.includes("After Align telescope")')
        assert js('return q(".forecast rect").getBoundingClientRect().width > 10')
        portfolio = cli("record-new", "portfolio", "Observing season").split()[0]
        cli("record-link", portfolio, "project", row)
        person = cli("record-new", "person", "Field team", "capacity=300").split()[0]
        cli("record-link", portfolio, "member", person)
        selector = f'[data-param-op="work-scope"][data-param-arg="{portfolio[1:]}"]'
        wait(f'q(`{selector}`)?.innerText.includes("Observing season")')
        click(selector)
        click('[data-param-op="work-mode"][data-param-arg="capacity"]')
        wait('q(".capacity summary")?.innerText.includes("Field team")')
        assert "0 of 6000 min booked" in js('return q(".capacity summary").innerText')
        click('[data-param-op="work-scope"][data-param-arg="' + row[1:] + '"]')
        click('[data-param-arg="list"]')
        wait('q(".work-groups.list .work-title")?.textContent.includes("Align telescope")')
        assert "state (text): done" in cli("record", first)
        print("PASS: live project board, scoped work, dependency release, schedule and list")
        site = cli("facility", "North quay", "", "", org).split()[0]
        cli("relate", parent, "facility", site)
        cli("crm-review", parent, "listing", "2027-03-04", "Bulletin", "Local work", "Check terms")
        wait('q(".project-directory button")?.textContent.includes("Check terms")')
        click(".project-directory summary")
        click(".project-directory button")
        wait('q(".writing")?.innerText.includes("Local work") && q(".writing")?.innerText.includes("North quay")')
        click(f'.crm-link[data-param-arg="{site.lstrip("#")}"]')
        wait('q(".writing h1")?.innerText==="North quay" && q(".writing")?.innerText.includes("Harbour Works")')
        print("PASS: project directory, evidence, next step and facility navigation")
        msg = "Review <b>field plans</b> [[hypo:1]]"
        request, rev = cli("request-new", row, "Sam", "New survey", stdin=msg).split()[:2]
        wait('q(`nav [data-param-arg="Requests"] small`)?.innerText==="1"')
        click('nav [data-param-arg="Requests"]')
        wait('q(".request-copy pre")?.innerText.includes("<b>field plans</b>")')
        assert not js('return !!q(".request-copy b, .request-copy a")')
        click('nav [data-param-arg="Reports"]')
        wait('q("[data-metric=pending] strong")?.innerText==="1"')
        cli("request-approve", request, rev)
        wait('q("[data-metric=pending] strong")?.innerText==="0" && q(".report")?.innerText.includes("New survey")')
        wait('q("[data-metric=done] strong")?.textContent.includes("1 / 3")')
        js(f'q("[name=compare]").value="{rev}"')
        click('#report-dates button[type=submit]')
        wait('q("[data-metric=pending] span")?.innerText==="-1"')
        js(f'q("[name=at]").value="{rev}";q("[name=compare]").value=""')
        click('#report-dates button[type=submit]')
        wait('q("[data-metric=pending] strong")?.innerText==="1"')
        assert not js('return !!q(".report button.work-title")')
        click('#report-dates button[type=button]')
        wait('q("[data-metric=pending] strong")?.innerText==="0"')
        print("PASS: inert message, reviewed approval and live scoped reports")
        click('nav [data-param-arg="Applications"]')
        wait('q(".applications")?.innerText.includes("Enable an application")')
        cli("module-enable", "research")
        wait('!!q("[data-app=research]")')
        click('[data-param-arg=research]')
        wait('!!q("#app-new")')
        js('q("#app-new input").value="Sediment layers"')
        click('#app-new button')
        wait('q("[data-app=research] .work-title")?.innerText==="Sediment layers"')
        click('[data-param-op=app-step]')
        wait('q("[data-app=research] small")?.textContent.includes("reading")')
        assert "Sediment layers" in cli("module-report", "research")
        publication = cli("records", "publication").split()[0]
        claim = cli("record-new", "claim", "Flow <b>test</b>").split()[0]
        cli("record-link", claim, "supports", publication)
        wait('q(".specialist")?.textContent.includes("Supports: Sediment layers")')
        click(".specialist summary")
        wait('q(".specialist")?.innerText.includes("Flow <b>test</b>")')
        assert not js('return !!q(".specialist b")')
        click(f'.specialist button[data-param-arg="record/{publication[1:]}"]')
        wait('q(".record-summary")?.innerText.includes("publication")')
        click('nav [data-param-arg="Applications"]')
        wait('!!q("[data-app=research]")')
        cli("module-disable", "research")
        wait('!q("[data-app=research]") && !q("#app-new")')
        cli("module-enable", "consultancy")
        cli("record-new", "proposal", "Jetty renewal", "fee=500 GBP", "probability=70")
        wait('!!q("[data-param-arg=consultancy]")')
        click('[data-param-arg=consultancy]')
        wait('q(".specialist strong")?.textContent.includes("weighted 350.00 GBP")')
        cli("module-disable", "consultancy")
        wait('!q("[data-app=consultancy]")')
        cli("module-enable", "development")
        repo = cli("record-new", "repository", "Chart <b>tools</b>").split()[0]
        wait('!!q("[data-param-arg=development]")')
        click('[data-param-arg=development]')
        wait('q(".dev-centre")?.innerText.includes("Chart <b>tools</b>")')
        assert not js('return !!q(".dev-centre b")')
        click(f'.dev-centre button[data-param-arg="record/{repo[1:]}"]')
        wait('q(".record-summary")?.innerText.includes("repository")')
        print("PASS: live application lifecycle, private Home, creation and workflow")
        print("PASS: private launch, themes, checklist, CLI updates, conflicts, mobile capture, calendars, pipeline, contacts and follow-ups")
    finally:
        driver_call(url, method="DELETE")


def run(root):
    env = {k: v for k, v in os.environ.items() if not k.startswith("HYPO_")}
    env.update(HYPO_DB=str(root / "book.log"), HYPO_PORT=str(port()))
    tools = root / "views.lisp"
    tools.write_text('''(in-package #:hypomnema.extensions)
(define-record-view reading "Reading projects" (rows)
  (remove-if-not (lambda (row) (equal "Reading" (record-value row "status"))) rows))''')
    env.update(HYPO_EXTENSIONS=str(tools))
    pinned = root / "VPS providers #1.org"
    pinned.write_text("Pinned <img> A & B")
    manifest = root / "web-documents.sha256"
    manifest.write_text(f"{hashlib.sha256(pinned.read_bytes()).hexdigest()}  {pinned}\n")
    env.update(HYPO_WEB_DOCUMENTS=str(manifest))

    def cli(*args, stdin=None):
        return subprocess.check_output([APP, *args], env=env, text=True, input=stdin, timeout=30)

    cli("note", "Groceries", "\n- [ ] Coffee")
    saved = root / "lab.txt"
    saved.write_text("Archived evidence")
    base = "http://127.0.0.1:" + env["HYPO_PORT"]
    log = root / "web.log"
    with log.open("w") as output, subprocess.Popen([APP, "web"], env=env, stdout=output) as server:
        try:
            def startup():
                assert server.poll() is None, "Web server exited during startup"
                return next((line for line in log.read_text().splitlines() if line.startswith(base + "/enter#")), None)

            link = until(startup, 40)
            for path in ("/", "/sse", "/attachment/1/2/3", "/document/" + hashlib.sha256(pinned.read_bytes()).hexdigest()):
                try:
                    urlopen(base + path, timeout=3)
                except HTTPError as error:
                    assert error.code == 403
                else:
                    raise AssertionError("Anonymous access should be denied")
            number = port()
            with subprocess.Popen(["chromedriver", f"--port={number}", "--log-level=WARNING"],
                                  stdout=subprocess.DEVNULL) as driver:
                try:
                    check_browser(f"http://127.0.0.1:{number}", link, cli, pinned)
                finally:
                    driver.terminate()
        finally:
            server.terminate()
            try:
                server.wait(8)
            except subprocess.TimeoutExpired:
                server.kill()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        run(Path(folder))
