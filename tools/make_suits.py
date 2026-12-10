"""Draw the four suit icons as white-on-transparent 64x64 TGAs in FlightDeck/Media.

The addon tints them with SetVertexColor, so one white shape serves every colour. Drawn at 4x and
downsampled for clean edges. Run with the GitHub-root venv's Python, which has Pillow:

    ../.venv/bin/python3 tools/make_suits.py
"""

from pathlib import Path

from PIL import Image, ImageDraw

SIZE = 64
SCALE = 4
S = SIZE * SCALE
OUT = Path(__file__).resolve().parent.parent / "FlightDeck" / "Media"
WHITE = (255, 255, 255, 255)


def canvas():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def circle(d, cx, cy, r):
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=WHITE)


def heart():
    img, d = canvas()
    r = S * 0.22
    circle(d, S * 0.30, S * 0.36, r)
    circle(d, S * 0.70, S * 0.36, r)
    d.polygon([(S * 0.095, S * 0.43), (S * 0.905, S * 0.43), (S * 0.5, S * 0.90)], fill=WHITE)
    return img


def spade():
    img, d = canvas()
    r = S * 0.20
    circle(d, S * 0.31, S * 0.55, r)
    circle(d, S * 0.69, S * 0.55, r)
    d.polygon([(S * 0.12, S * 0.50), (S * 0.88, S * 0.50), (S * 0.5, S * 0.06)], fill=WHITE)
    d.polygon([(S * 0.5, S * 0.58), (S * 0.66, S * 0.94), (S * 0.34, S * 0.94)], fill=WHITE)
    return img


def club():
    img, d = canvas()
    r = S * 0.18
    circle(d, S * 0.5, S * 0.27, r)
    circle(d, S * 0.29, S * 0.56, r)
    circle(d, S * 0.71, S * 0.56, r)
    circle(d, S * 0.5, S * 0.50, r * 0.6)
    d.polygon([(S * 0.5, S * 0.50), (S * 0.66, S * 0.94), (S * 0.34, S * 0.94)], fill=WHITE)
    return img


def diamond():
    img, d = canvas()
    d.polygon([(S * 0.5, S * 0.05), (S * 0.86, S * 0.5), (S * 0.5, S * 0.95), (S * 0.14, S * 0.5)], fill=WHITE)
    return img


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, draw in (("spade", spade), ("heart", heart), ("club", club), ("diamond", diamond)):
        img = draw().resize((SIZE, SIZE), Image.LANCZOS)
        path = OUT / f"{name}.tga"
        img.save(path)
        print(path)
        # Upside down, for a card's bottom corner: the client loses a texture's rotation whenever
        # its file is set again, so the turn is baked in.
        low = OUT / f"{name}_low.tga"
        img.rotate(180).save(low)
        print(low)


if __name__ == "__main__":
    main()
