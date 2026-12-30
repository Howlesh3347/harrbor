"""Uses Immich's pages as a finger and a mouse do.

    python fake_immich.py web/build video.webm &
    python test_pages.py web/build
"""

import json
import os
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:2290"
ALBUM = BASE + "/albums/22222222-2222-4222-8222-222222222222"
SWITCHES = Path(sys.argv[1]) / "harrbor-features.json"
SHOTS = Path(os.environ.get("SHOTS", "/tmp"))


def picture(n):
    return f"00000000-0000-4000-8000-{n:012d}"


def off(*features):
    SWITCHES.write_text(json.dumps({"off": features}))


class Viewer:
    def __init__(self, browser, phone):
        size = dict(viewport={"width": 360, "height": 760}, has_touch=True, is_mobile=True) if phone else dict(viewport={"width": 1280, "height": 800})
        context = browser.new_context(**size)
        context.add_cookies([dict(name="immich_is_authenticated", value="true", url=BASE)])
        self.page, self.errors = context.new_page(), []
        self.page.on("pageerror", lambda e: self.errors.append(str(e)))
        self.cdp = context.new_cdp_session(self.page)

    def open(self, url):
        self.page.goto(url)
        self.page.wait_for_timeout(3500)

    def touch(self, kind, *points):
        self.cdp.send("Input.dispatchTouchEvent", {"type": kind, "touchPoints": [{"x": x, "y": y, "id": i} for i, (x, y) in enumerate(points)]})

    def pinch(self, larger):
        a, z = (40, 130) if larger else (150, 60)
        self.touch("touchStart", (180 - a, 400))
        self.touch("touchStart", (180 - a, 400), (180 + a, 400))
        for k in range(1, 11):
            now = a + (z - a) * k / 10
            self.touch("touchMove", (180 - now, 400), (180 + now, 400))
            self.page.wait_for_timeout(16)
        self.touch("touchEnd")
        self.page.wait_for_timeout(500)

    def drag(self, x0, x1, steps=12, wait=16, shot=None):
        self.touch("touchStart", (x0, 400))
        for k in range(1, steps + 1):
            self.touch("touchMove", (x0 + (x1 - x0) * k / steps, 400))
            self.page.wait_for_timeout(wait)
            if shot and k == 8:
                assert self.moved(), "it follows the finger"
                self.page.screenshot(path=SHOTS / shot)
        self.touch("touchEnd")
        self.page.wait_for_timeout(1200)

    def drag_mouse(self, x0, x1):
        self.page.mouse.move(x0, 400)
        self.page.mouse.down()
        for k in range(1, 13):
            self.page.mouse.move(x0 + (x1 - x0) * k / 12, 400)
            self.page.wait_for_timeout(16)
        self.page.mouse.up()
        self.page.wait_for_timeout(1200)

    def moved(self):
        return self.page.evaluate("[...document.querySelectorAll('[data-testid=viewer-content] *')].some(e => /translate3d/.test(e.style.transform))")

    def on(self, n):
        assert self.page.url.endswith(picture(n)), (n, self.page.url)

    def widest_row(self):
        return self.page.evaluate("""() => { const rows = {}; for (const e of document.querySelectorAll('#asset-grid [data-asset]')) {
            const { top } = e.getBoundingClientRect(); if (top >= 0 && top < innerHeight) rows[Math.round(top)] = (rows[Math.round(top)] ?? 0) + 1; }
            return Math.max(...Object.values(rows)); }""")

    def tap(self, n):
        self.page.locator(f'#asset-grid [data-asset="{picture(n)}"]').tap()
        self.page.wait_for_timeout(1500)

    def back(self):
        self.page.go_back(wait_until="commit")
        self.page.wait_for_timeout(1000)

    def top(self):
        self.page.evaluate("document.getElementById('asset-grid').scrollTo(0, 0)")
        self.page.wait_for_timeout(500)

    def circles(self):
        return self.page.locator("[data-testid=stack-count]").all_inner_texts()

    def arrows(self):
        return self.page.get_by_label("View next asset").is_visible()


def phone(browser):
    v = Viewer(browser, True)
    v.open(BASE + "/photos")
    assert v.circles() == ["2", "3"]
    before = v.widest_row()
    v.pinch(True)
    v.pinch(True)
    assert v.widest_row() == 1 < before
    assert v.page.locator("[data-selected]").count() == 0, "a pinch selects nothing"
    for _ in range(4):
        v.pinch(False)
    small = v.widest_row()
    assert small > before
    v.open(BASE + "/photos")
    assert v.widest_row() == small, "remembered"
    for _ in range(2):
        v.pinch(True)

    v.open(ALBUM)
    assert v.circles() == ["2", "3"], "one picture for a stack in an album"
    v.pinch(False)
    v.pinch(False)
    v.top()
    v.tap(8)
    assert not v.arrows()
    v.drag(300, 60, shot="drag.png")
    v.on(9)
    v.drag(60, 300)
    v.on(8)
    v.drag(200, 150, steps=10, wait=40)
    v.on(8)
    assert not v.moved(), "a little is not enough"
    # On to a video, past it, and back.
    v.drag(300, 60)
    v.drag(300, 60)
    v.on(10)
    assert v.page.locator("video").count() == 1 and not v.arrows()
    v.drag(300, 60, shot="drag-video.png")
    v.on(11)
    v.drag(60, 300)
    v.on(10)
    v.drag(60, 300)
    v.on(9)
    assert v.page.locator("[data-testid^=drag-]").count() == 0 and not v.moved(), "nothing is left over"

    panel = v.page.locator("[data-testid=detail-panel]")
    v.page.get_by_label("Info").tap()
    v.page.wait_for_timeout(700)
    assert panel.bounding_box()["width"] == 360
    v.back()
    assert panel.count() == 0
    v.on(9)
    v.page.get_by_label("Info").tap()
    v.page.wait_for_timeout(500)
    panel.get_by_label("Close").tap()
    v.page.wait_for_timeout(700)
    assert panel.count() == 0
    v.on(9)
    v.back()
    assert v.page.url == ALBUM and v.page.locator(f'#asset-grid [data-asset="{picture(9)}"]').is_visible()

    # A stack: Back returns to the picture, then to the album.
    v.top()
    v.tap(3)
    strip = v.page.locator("[data-testid=stack-slideshow] [data-asset]")
    assert strip.count() == 3 and v.page.locator("#harrbor-compare").count() == 1
    strip.nth(1).tap()
    v.page.wait_for_timeout(700)
    v.page.get_by_label("Info").tap()
    v.page.wait_for_timeout(500)
    v.back()
    v.on(3)
    v.page.get_by_label("Go back").tap()
    v.page.wait_for_timeout(1000)
    assert v.page.url == ALBUM
    assert v.errors == []


def computer(browser):
    v = Viewer(browser, False)
    v.open(BASE + "/photos")
    before = v.widest_row()
    v.page.mouse.move(600, 400)
    v.page.keyboard.down("Control")
    for _ in range(4):
        v.page.mouse.wheel(0, -120)
        v.page.wait_for_timeout(250)
    v.page.keyboard.up("Control")
    v.page.wait_for_timeout(500)
    assert v.widest_row() < before
    v.open(f"{BASE}/photos/{picture(8)}")
    assert not v.arrows()
    v.drag_mouse(900, 300)
    v.on(9)
    v.drag_mouse(300, 900)
    v.on(8)
    v.page.keyboard.press("ArrowRight")
    v.page.wait_for_timeout(1000)
    v.on(9)
    for switch in ("no_arrows", "smooth_swipe"):
        off(switch)
        v.open(v.page.url)
        assert v.arrows(), f"without {switch} there are arrows"
    assert v.errors == []


def switched_off(browser):
    off("grid_zoom", "stack_count", "album_stacks", "phone_viewer", "smooth_swipe", "no_arrows", "compare")
    v = Viewer(browser, True)
    v.open(BASE + "/photos")
    assert v.circles() == []
    before = v.widest_row()
    v.pinch(True)
    assert v.widest_row() == before
    v.open(ALBUM)
    assert v.page.locator(f'#asset-grid [data-asset="{picture(2)}"]').count() == 1, "as Immich comes"
    v.open(f"{BASE}/photos/{picture(3)}")
    assert v.arrows() and v.page.locator("#harrbor-compare").count() == 0
    assert v.errors == []


with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.environ.get("BROWSER") or None)
    for test in (phone, computer, switched_off):
        off()
        test(browser)
        print("ok", test.__name__, flush=True)
    off()
