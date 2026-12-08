"""Builds the web demo into _site/ (git-ignored), the folder GitHub Pages publishes.

    ../.venv/bin/python3 tools/build_web.py            # build
    ../.venv/bin/python3 tools/build_web.py --serve    # build, then serve it at http://localhost:8000

The page is web/index.html with web/render.js and web/play.js. The Lua it runs goes under lua/ with
the same paths it has in the repository: the addon's TOC and Lua files, the test suite's WoW API stub
(tests/wow_stub.lua) and web/frames.lua, web/scenarios.lua and web/bridge.lua. The addon's TGA
textures are converted to PNG under media/, since browsers cannot show TGA. Needs Pillow.
.github/workflows/pages.yml runs this and deploys the result.
"""

import argparse
import functools
import http.server
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PAGE_FILES = ["index.html", "render.js", "play.js"]
LUA_FILES = ["tests/wow_stub.lua", "web/frames.lua", "web/scenarios.lua", "web/bridge.lua"]


def toc_files():
    toc = ROOT / "FlightDeck" / "FlightDeck.toc"
    files = ["FlightDeck/FlightDeck.toc"]
    for line in toc.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line.endswith(".lua"):
            files.append("FlightDeck/" + line)
    return files


def build(out):
    from PIL import Image

    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    for name in PAGE_FILES:
        shutil.copy2(ROOT / "web" / name, out / name)
    for rel in LUA_FILES + toc_files():
        dst = out / "lua" / rel
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / rel, dst)
    media = out / "media"
    media.mkdir()
    for tga in sorted((ROOT / "FlightDeck" / "Media").glob("*.tga")):
        Image.open(tga).convert("RGBA").save(media / (tga.stem + ".png"), optimize=True)
    (out / ".nojekyll").write_text("")
    count = sum(1 for p in out.rglob("*") if p.is_file())
    print(f"built {count} files into {out}")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=str(ROOT / "_site"), help="output folder (default _site/)")
    ap.add_argument("--serve", action="store_true", help="serve the built site after building")
    ap.add_argument("--port", type=int, default=8000)
    args = ap.parse_args()
    out = Path(args.out).resolve()
    build(out)
    if args.serve:
        handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(out))
        with http.server.ThreadingHTTPServer(("127.0.0.1", args.port), handler) as httpd:
            print(f"serving http://localhost:{args.port}/  (Ctrl+C to stop)")
            httpd.serve_forever()


if __name__ == "__main__":
    main()
