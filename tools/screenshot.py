"""Screenshots of the Flight Deck window without launching the game.

Loads the addon into the test suite's WoW API stub (tests/wow_stub.lua), puts the window into a
scenario from web/scenarios.lua, dumps the frame tree as JSON (tools/screenshot/dump.lua, which uses
web/frames.lua), lays it out and draws it in headless Chromium with the web demo's renderer
(web/render.js), and saves a PNG per scenario in screenshots/.

    ../.venv/bin/python3 tools/screenshot.py                 # every scenario
    ../.venv/bin/python3 tools/screenshot.py shop shop-busy  # just these
    ../.venv/bin/python3 tools/screenshot.py --list

Needs LuaJIT, Pillow (to read the addon's TGAs) and Playwright with its Chromium. Item icons are
fetched once from Wowhead's icon CDN by their file name and kept in tools/screenshot/.cache/.
Blizzard's widgets and the Friz Quadrata font are approximated; pass --font with a TTF to use the
real one.
"""

import argparse
import base64
import json
import os
import re
import shutil
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
HERE = ROOT / "tools" / "screenshot"
CACHE = HERE / ".cache"
ICON_URL = "https://wow.zamimg.com/images/wow/icons/large/{}.jpg"
FONT_STACK = "'Friz Quadrata TT', 'Friz Quadrata', Optima, 'Palatino Linotype', Palatino, serif"


def luajit():
    found = shutil.which("luajit") or next(
        (p for p in ("/opt/homebrew/bin/luajit", "/usr/local/bin/luajit") if Path(p).exists()), None)
    if not found:
        sys.exit("LuaJIT not found (brew install luajit)")
    return found


def scenario_names():
    text = (ROOT / "web" / "scenarios.lua").read_text(encoding="utf-8")
    return re.findall(r'^add\("([^"]+)"', text, re.M)


def dump(lua, name):
    out = subprocess.run([lua, "tools/screenshot/dump.lua", name], cwd=ROOT,
                         capture_output=True, text=True)
    if out.returncode != 0:
        sys.exit(f"dump of {name} failed:\n{out.stderr or out.stdout}")
    return json.loads(out.stdout)


def media_png(path):
    """A texture in the addon's Media folder, converted to PNG for the browser."""
    from PIL import Image
    src = ROOT / "FlightDeck" / "Media" / (path + ".tga")
    if not src.exists():
        return None
    dst = CACHE / "media" / (path + ".png")
    if not dst.exists() or dst.stat().st_mtime < src.stat().st_mtime:
        dst.parent.mkdir(parents=True, exist_ok=True)
        Image.open(src).convert("RGBA").save(dst)
    return dst


def icon_file(name):
    """An Interface\\Icons texture, fetched once by file name."""
    dst = CACHE / "icons" / (name.lower() + ".jpg")
    if dst.exists():
        return dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    req = urllib.request.Request(ICON_URL.format(name.lower()), headers={"User-Agent": "flight-deck-screenshot"})
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            dst.write_bytes(resp.read())
    except OSError as err:
        print(f"  icon {name}: {err}", file=sys.stderr)
        return None
    return dst


def assets_for(data):
    assets = {}
    for region in data["regions"]:
        tex = region.get("texture")
        if not tex or tex in assets:
            continue
        parts = tex.replace("/", "\\").split("\\")
        if len(parts) >= 4 and parts[0].lower() == "interface" and parts[1].lower() == "addons":
            # The addon's own textures are white shapes the renderer fills through a CSS mask, and a
            # mask will not load from file://, so these go in as data URIs.
            found = media_png(parts[-1])
            if found:
                b64 = base64.b64encode(found.read_bytes()).decode("ascii")
                assets[tex] = {"src": "data:image/png;base64," + b64, "mask": True}
        elif len(parts) >= 3 and parts[0].lower() == "interface" and parts[1].lower() == "icons":
            found = icon_file(parts[-1])
            if found:
                assets[tex] = {"src": found.as_uri(), "mask": False}
    return assets


def build_page(data, assets, font):
    html = (HERE / "render.html").read_text(encoding="utf-8")
    face = ""
    stack = FONT_STACK
    if font:
        face = f"@font-face {{ font-family: 'Render Font'; src: url('{Path(font).resolve().as_uri()}'); }}"
        stack = "'Render Font', " + FONT_STACK
    html = html.replace("/*FONT_FACE*/", face)
    html = html.replace("/*FONT_STACK*/serif", stack)
    html = html.replace("/*RENDER_JS*/", (ROOT / "web" / "render.js").read_text(encoding="utf-8"))
    html = html.replace("/*DATA*/null", json.dumps(data))
    html = html.replace("/*ASSETS*/{}", json.dumps(assets))
    page = CACHE / (data["scenario"] + ".html")
    page.parent.mkdir(parents=True, exist_ok=True)
    page.write_text(html, encoding="utf-8")
    return page


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("scenarios", nargs="*", help="scenarios to draw (default: all)")
    ap.add_argument("--list", action="store_true", help="list the scenarios and stop")
    ap.add_argument("--out", default=str(ROOT / "screenshots"), help="folder for the PNGs")
    ap.add_argument("--scale", type=float, default=2, help="pixels per UI unit (default 2)")
    ap.add_argument("--font", help="a TTF or OTF to draw the text with, such as FRIZQT__.TTF")
    ap.add_argument("--open", action="store_true", help="open the PNGs when done (macOS)")
    args = ap.parse_args()

    names = scenario_names()
    if args.list:
        print("\n".join(names))
        return
    wanted = args.scenarios or names
    unknown = [n for n in wanted if n not in names]
    if unknown:
        sys.exit(f"unknown scenario(s): {', '.join(unknown)}. Known: {', '.join(names)}")

    from playwright.sync_api import sync_playwright

    lua = luajit()
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    written = []
    with sync_playwright() as pw:
        browser = pw.chromium.launch()
        for name in wanted:
            data = dump(lua, name)
            page_file = build_page(data, assets_for(data), args.font)
            page = browser.new_page(viewport={"width": 900, "height": 600}, device_scale_factor=args.scale)
            page.goto(page_file.as_uri())
            page.wait_for_function("window.RENDER !== undefined", timeout=15000)
            result = page.evaluate("window.RENDER")
            if result.get("error"):
                sys.exit(f"{name}: render failed\n{result['error']}")
            page.set_viewport_size({"width": int(result["width"]), "height": int(result["height"])})
            png = out_dir / f"{name}.png"
            page.screenshot(path=str(png))
            page.close()
            for w in sorted(set(result["warnings"])):
                print(f"  {name}: {w}", file=sys.stderr)
            print(png)
            written.append(png)
        browser.close()
    if args.open and sys.platform == "darwin":
        subprocess.run(["open", *map(str, written)])


if __name__ == "__main__":
    main()
