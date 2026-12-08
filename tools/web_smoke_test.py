"""Plays the web demo in headless Chromium with real mouse and keyboard input, and checks it works.

    ../.venv/bin/python3 tools/build_web.py --serve &              # or test the live site:
    ../.venv/bin/python3 tools/web_smoke_test.py --url http://localhost:8000/
    ../.venv/bin/python3 tools/web_smoke_test.py --url https://kirbycope.github.io/wow-flight-deck/

It waits for the deck to open on takeoff, hovers a card for its tooltip, picks two cards and plays
them, jumps to the shop scenario and buys a trinket, hovers the trinket for its tooltip, and closes
the window with Escape. Each step is checked against the frame tree the page draws, a screenshot of
each lands in screenshots/web-*.png, and any error the page logs fails the run. Needs Playwright.
"""

import argparse
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--url", default="http://localhost:8000/")
    ap.add_argument("--out", default=str(ROOT / "screenshots"))
    ap.add_argument("--headed", action="store_true", help="show the browser")
    args = ap.parse_args()

    from playwright.sync_api import sync_playwright

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    errors = []
    failures = []

    def check(ok, what):
        print(("ok    " if ok else "FAIL  ") + what)
        if not ok:
            failures.append(what)

    with sync_playwright() as pw:
        browser = pw.chromium.launch(headless=not args.headed)
        page = browser.new_page(viewport={"width": 1280, "height": 900}, device_scale_factor=1)
        page.on("console", lambda m: m.type == "error" and errors.append(m.text))
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.goto(args.url)

        def data():
            return page.evaluate("window.flightDeck && window.flightDeck.data")

        def settle(timeout=15000):
            page.wait_for_function(
                "window.flightDeck && !window.flightDeck.busy && window.flightDeck.data.regions.length > 0",
                timeout=timeout)
            page.wait_for_timeout(150)

        def regions(pred):
            return [r for r in data()["regions"] if r.get("visible") and pred(r)]

        def text_of(pred):
            found = regions(pred)
            return found[0].get("text") if found else None

        def click(region_id, shift=False):
            el = page.locator(f'[data-id="{region_id}"]').first
            if shift:
                page.keyboard.down("Shift")
            el.click()
            if shift:
                page.keyboard.up("Shift")

        def hover(region_id):
            page.locator(f'[data-id="{region_id}"]').first.hover()

        def button(label):
            found = regions(lambda r: r.get("template") == "UIPanelButtonTemplate" and str(r.get("text", "")).startswith(label))
            return found[0] if found else None

        def shot(name):
            page.screenshot(path=str(out / f"web-{name}.png"))

        # The deck opens on takeoff.
        page.wait_for_function("window.flightDeck && window.flightDeck.data.regions.length > 0", timeout=30000)
        settle()
        cards = sorted(regions(lambda r: r.get("frame") and r.get("w") == 64 and r.get("h") == 92 and r.get("click")),
                       key=lambda r: r["id"])
        check(len(cards) == 8, f"eight cards dealt ({len(cards)})")
        shot("1-table")

        hover(cards[0]["id"])
        page.wait_for_timeout(300)
        tip = page.locator(".fd-tip")
        check(tip.is_visible() and "Chips when scored" in tip.inner_text(), "hovering a card shows its tooltip")
        shot("2-card-tooltip")

        click(cards[0]["id"])
        settle()
        click(cards[1]["id"])
        settle()
        preview = text_of(lambda r: r.get("kind") == "FontString" and "lvl" in str(r.get("text", "")))
        check(bool(preview), f"picking two cards names the hand ({preview})")
        play = button("Play Hand")
        check(play and play.get("enabled"), "Play Hand is enabled")
        shot("3-picked")
        click(play["id"])
        page.wait_for_timeout(700)
        shot("4-scoring")
        settle(30000)
        hands = text_of(lambda r: str(r.get("text", "")).startswith("Hands"))
        check(hands is not None and hands.endswith("3|r"), f"a hand was used ({hands})")
        shot("5-played")

        # The shop.
        page.select_option("#scenario", "shop")
        settle()
        check(text_of(lambda r: str(r.get("text", "")).startswith("Layover. Next")) is not None, "the shop scenario opens the shop")
        buy = button("Buy  (3 silver)")
        check(buy is not None, "a trinket costs 3 silver")
        shot("6-shop")
        click(buy["id"])
        settle()
        silver = text_of(lambda r: str(r.get("text", "")).startswith("Silver"))
        check(silver is not None and silver.endswith("6|r"), f"buying spends silver ({silver})")
        slot = [r for r in regions(lambda r: r.get("frame") and r.get("w") == 44 and r.get("h") == 44)]
        filled = [r for r in data()["regions"] if r.get("visible") and str(r.get("texture", "")).endswith("INV_Misc_Coin_05")
                  and r.get("parent") in {s["id"] for s in slot}]
        check(len(filled) == 1, "the trinket lands in the first slot")
        hover(slot[0]["id"])
        page.wait_for_timeout(300)
        check(tip.is_visible() and "Shift-click to sell" in tip.inner_text(), "hovering a trinket shows its tooltip")
        shot("7-bought")

        page.mouse.move(5, 5)
        page.keyboard.press("Escape")
        page.wait_for_timeout(300)
        check(page.locator("#closed").is_visible(), "Escape closes the window")

        check(not errors, "no errors logged" + ("" if not errors else ": " + " | ".join(errors[:5])))
        browser.close()

    if failures:
        print(f"{len(failures)} check(s) failed")
        sys.exit(1)
    print("all checks passed")


if __name__ == "__main__":
    main()
