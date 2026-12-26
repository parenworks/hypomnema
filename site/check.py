"""Exercise the public field notebook with synthetic observations."""
import shutil
import sys

from playwright.sync_api import expect, sync_playwright


def add_task(page, text, day):
    page.locator("#add").click()
    row = page.locator(".item").last
    row.get_by_label("Checklist item").fill(text)
    row.get_by_label("Schedule task").fill(day)


def check_width(page):
    assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
    assert page.locator(".pages").evaluate("el => el.scrollWidth <= el.clientWidth")
    assert page.locator("nav a:visible").evaluate_all(
        "links => links.every(a => a.offsetHeight <= parseFloat(getComputedStyle(a).lineHeight) + 1)"
    )


def check_history(page):
    page.get_by_role("link", name="History", exact=True).click()
    snapshot = page.locator("#snapshot")
    expect(snapshot.locator("h3")).to_have_text("Release blocked")
    thursday = snapshot.inner_text()
    friday = page.get_by_role("radio", name="Friday")
    friday.check()
    expect(snapshot.locator("h3")).to_have_text("Release approved")
    expect(snapshot.locator(".complete")).to_have_count(6)
    expect(snapshot.locator(".decision")).to_contain_text("Approve the chart")
    friday.press("ArrowLeft")
    expect(snapshot.locator("h3")).to_have_text("Release blocked")
    assert snapshot.inner_text() == thursday
    expect(snapshot.locator(".pending")).to_have_count(3)
    expect(snapshot.locator(".pending").first).to_contain_text("Convert gauge readings")
    expect(snapshot).not_to_contain_text("seven test days")

    for day, status, count in (("Wednesday", "In development", 3),
                               ("Monday", "Research", 1),
                               ("Tuesday", "Requirements agreed", 2)):
        page.get_by_role("radio", name=day).check()
        expect(snapshot.locator("h3")).to_have_text(status)
        expect(snapshot.locator(".complete")).to_have_count(count)
        expect(snapshot).not_to_contain_text("Convert gauge readings")
        expect(snapshot).not_to_contain_text("UTC")
        check_width(page)

    page.context.set_offline(True)
    friday.click()
    expect(page.locator("#history-error")).to_contain_text("Still showing Tuesday")
    expect(page.get_by_role("radio", name="Tuesday")).to_be_checked()
    page.context.set_offline(False)
    friday.check()
    expect(snapshot.locator("h3")).to_have_text("Release approved")
    expect(page.locator("#history-error")).to_be_empty()


url = sys.argv[1].rstrip("/")
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=shutil.which("chromium"))
    for width in (1440, 1024, 820, 480, 390, 320):
        errors = []
        ctx = browser.new_context(viewport={"width": width, "height": 900})
        page = ctx.new_page()
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.on("response", lambda res: errors.append(res.url) if res.status >= 400 else None)
        page.goto(url)
        page.evaluate("document.fonts.ready")
        page.evaluate("Promise.all([...document.images].map(i => {i.loading = 'eager'; return i.decode()}))")
        check_width(page)
        page.get_by_role("link", name="Try the notebook").click()
        page.locator("#title").fill("Ferns & moss <west bank>")
        page.locator("#body").fill("Compare both sides of the bridge.")
        page.locator("#save").click()
        expect(page.locator("#result h3")).to_have_text("Ferns & moss <west bank>")
        page.locator("#project").select_option("Riverbank survey")
        add_task(page, "Compare photographs", "2028-03-01")
        add_task(page, "Return to the bridge", "2028-02-29")
        page.locator("#save").click()
        expect(page.locator("#result .label")).to_have_text("Riverbank survey")
        expect(page.locator(".appointment time")).to_have_text(["2028-02-29", "2028-03-01"])
        expect(page.locator("#result li")).to_have_text(["Compare photographs", "Return to the bridge"])
        check_width(page)
        check_history(page)
        expect(page.locator("#project")).to_have_value("Riverbank survey")
        expect(page.locator(".appointment")).to_have_count(2)
        if width == 1440:
            for link in page.locator(".plates a").all():
                image = ctx.request.get(url + link.get_attribute("href"))
                assert image.ok and image.headers["content-type"].startswith("image/png")

        other = ctx.new_page()
        other.goto(url)
        other.locator("#save").click()
        expect(other.locator("#result h3")).to_have_text("Ferns along the west bank")
        expect(other.locator(".appointment")).to_have_count(0)
        assert not ctx.cookies()
        other.close()

        page.get_by_label("Mark complete").last.check()
        page.locator("#save").click()
        expect(page.locator(".appointment time")).to_have_text(["2028-03-01"])
        expect(page.locator(".done")).to_have_text("Return to the bridge")
        page.get_by_label("Remove item").first.click()
        ctx.set_offline(True)
        page.locator("#save").click()
        expect(page.locator("#status")).to_contain_text("Your draft is still here")
        ctx.set_offline(False)
        page.locator("#save").click()
        expect(page.locator("#result li")).to_have_text(["Return to the bridge"])
        expect(page.locator(".appointment")).to_have_count(0)
        page.locator(".reset").click()
        expect(page.locator("#planning")).to_be_hidden()
        expect(page.locator("#title")).to_have_value("Ferns along the west bank")
        expect(page.locator("#result h3")).to_have_text("Your first page")
        assert not errors, errors
        ctx.close()
        print("PASS", width)
    browser.close()
