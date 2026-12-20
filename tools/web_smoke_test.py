"""Plays the web demo in headless Chromium with real mouse and keyboard input, and checks it works.

    ../.venv/bin/python3 tools/build_web.py --serve &              # or test the live site:
    ../.venv/bin/python3 tools/web_smoke_test.py --url http://localhost:8000/
    ../.venv/bin/python3 tools/web_smoke_test.py --url https://timothycope.com/wow-flight-deck/

It waits for the deck to open on takeoff, hovers a card for its tooltip, picks two cards and plays
them, jumps to the shop scenario and buys a trinket, hovers the trinket for its tooltip, checks the
Scrying Mirror names what it copies, and closes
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

        def counter(label):
            # A counter is a plate holding a label and a number; read the number beside the label.
            tags = regions(lambda r: r.get("kind") == "FontString" and r.get("text") == label)
            if not tags:
                return None
            nums = regions(lambda r: r.get("kind") == "FontString" and r.get("parent") == tags[0].get("parent")
                           and r["id"] != tags[0]["id"])
            return str(nums[0].get("text")) if nums else None

        def shot(name):
            page.screenshot(path=str(out / f"web-{name}.png"))

        # The deck opens on takeoff.
        page.wait_for_function("window.flightDeck && window.flightDeck.data.regions.length > 0", timeout=30000)
        settle()
        def deck_ids():
            # The deck is the card-sized button showing a card back; hand cards are face up.
            return {r.get("parent") for r in regions(lambda r: str(r.get("texture", "")).endswith("back_frame"))}

        decks = deck_ids()
        cards = sorted(regions(lambda r: r.get("frame") and r.get("w") == 64 and r.get("h") == 92 and r.get("click")
                               and r["id"] not in decks), key=lambda r: r["id"])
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
        hands = counter("Hands")
        check(hands == "3", f"a hand was used ({hands})")
        shot("5-played")

        # Dragging a card puts it somewhere else in the hand; the rest slide over.
        def hand_boxes():
            decks_now = deck_ids()
            found = regions(lambda r: r.get("frame") and r.get("w") == 64 and r.get("h") == 92 and r.get("drag")
                            and r["id"] not in decks_now)
            boxes = [(r["id"], page.locator(f'[data-id="{r["id"]}"]').first.bounding_box()) for r in found]
            return sorted([b for b in boxes if b[1]], key=lambda b: b[1]["x"])

        row = hand_boxes()
        check(len(row) == 8, f"eight cards to drag ({len(row)})")
        first_id, a = row[0]
        z = row[-1][1]
        x0, y0 = a["x"] + a["width"] / 2, a["y"] + a["height"] / 2
        x1 = z["x"] + z["width"] / 2 + 10
        page.mouse.move(x0, y0)
        page.mouse.down()
        for k in range(1, 21):
            page.mouse.move(x0 + (x1 - x0) * k / 20, y0 - 30)
            page.wait_for_timeout(16)
        shot("5c-dragging")
        page.mouse.up()
        page.mouse.move(5, 5)
        settle()
        row = hand_boxes()
        check(row and row[-1][0] == first_id, "dragging the first card past the last puts it last")
        check(button("Play Hand") and not button("Play Hand").get("enabled"), "the drag picked no card")

        # The deck opens the Card Backs board.
        deck = [r for r in regions(lambda r: r.get("click") and r["id"] in deck_ids() and r.get("w") == 64)]
        check(len(deck) == 1, f"the deck shows a card back ({len(deck)})")
        click(deck[0]["id"])
        settle()
        check(text_of(lambda r: r.get("text") == "Card Backs") is not None, "clicking the deck opens the Card Backs board")
        shot("5b-card-backs")
        click(button("Done")["id"])
        settle()
        check(text_of(lambda r: r.get("text") == "Card Backs") is None, "Done closes it")

        # Clearing a leg counts the silver on a Cash Out board before the shop opens.
        page.select_option("#scenario", "cash-out")
        settle()
        label = regions(lambda r: r.get("kind") == "FontString" and str(r.get("text", "")).startswith("Cash out"))
        cash = label and next((r for r in regions(lambda r: r.get("click")) if r["id"] == label[0].get("parent")), None)
        check(cash is not None and "silver" in str(label[0].get("text")),
              f"a cleared leg shows the Cash Out board ({label and label[0].get('text')})")
        check(text_of(lambda r: r.get("text") == "SHOP") is None, "the shop waits behind the cash-out")
        shot("5c-cash-out")
        click(cash["id"])
        settle()
        check(text_of(lambda r: r.get("text") == "SHOP") is not None, "cashing out opens the shop")
        options = button("Options")
        check(options is not None and options.get("enabled"), "Options is offered in the shop")
        click(options["id"])
        settle()
        click(button("Card Backs")["id"])
        settle()
        check(text_of(lambda r: r.get("text") == "Card Backs" and r.get("kind") == "FontString") is not None,
              "Options opens the Card Backs board from the shop")
        click(button("Done")["id"])
        settle()

        # The shop.
        page.select_option("#scenario", "shop")
        settle()
        check(text_of(lambda r: str(r.get("text", "")) == "SHOP") is not None, "the shop scenario hangs the SHOP sign")
        check(text_of(lambda r: str(r.get("text", "")).endswith("3 silver|r")) is not None, "a trinket's tab prices it at 3 silver")
        buy = button("Buy")
        check(buy is not None, "the first item can be bought")
        shot("6-shop")
        click(buy["id"])
        settle()
        silver = counter("Silver")
        check(silver == "6", f"buying spends silver ({silver})")
        slot = [r for r in regions(lambda r: r.get("frame") and r.get("w") == 44 and r.get("h") == 44)]
        filled = [r for r in data()["regions"] if r.get("visible") and str(r.get("texture", "")).endswith("INV_Misc_Coin_05")
                  and r.get("parent") in {s["id"] for s in slot}]
        check(len(filled) == 1, "the trinket lands in the first slot")
        hover(slot[0]["id"])
        page.wait_for_timeout(300)
        check(tip.is_visible() and "Click to sell" in tip.inner_text(), "hovering a trinket shows its tooltip")
        shot("7-bought")

        click(filled[0]["parent"])
        settle()
        sell = button("Sell")
        check(sell is not None and "silver" in str(sell.get("text")), f"clicking the trinket offers to sell it ({sell and sell.get('text')})")
        shot("7b-sell")
        click(sell["id"])
        settle()
        silver = counter("Silver")
        gone = [r for r in data()["regions"] if r.get("visible") and str(r.get("texture", "")).endswith("INV_Misc_Coin_05")
                and r.get("parent") in {s["id"] for s in slot}]
        check(not gone and silver == "7", f"Sell sells it ({silver} silver)")

        page.select_option("#scenario", "shop-legacy")
        settle()
        click(button("Buy")["id"])
        settle()
        slot = [r for r in regions(lambda r: r.get("frame") and r.get("w") == 44 and r.get("h") == 44)]
        glass = [r for r in data()["regions"] if r.get("visible") and str(r.get("texture", "")).endswith("INV_Misc_Spyglass_02")
                 and r.get("parent") in {s["id"] for s in slot}]
        check(len(glass) == 1, "the Legacy trinket can be bought")
        if glass:
            hover(glass[0]["parent"])
            page.wait_for_timeout(300)
            check(tip.is_visible() and "Explore Kalimdor" in tip.inner_text(), "its tooltip names the Legacy unlock")
        shot("8-legacy")

        page.select_option("#scenario", "shop-mirror")
        settle()
        slot = [r for r in regions(lambda r: r.get("frame") and r.get("w") == 44 and r.get("h") == 44)]
        mirror = [r for r in data()["regions"] if r.get("visible") and str(r.get("texture", "")).endswith("INV_Misc_Orb_01")
                  and r.get("parent") in {s["id"] for s in slot}]
        check(len(mirror) == 1, "the Scrying Mirror sits in the bag")
        if mirror:
            hover(mirror[0]["parent"])
            page.wait_for_timeout(300)
            check(tip.is_visible() and "copying Gryphon Feather" in tip.inner_text(),
                  "the Scrying Mirror's tooltip names the trinket it copies")
        shot("8b-mirror")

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
