"""Draw the card back layers as white-on-transparent TGAs in FlightDeck/Media.

A card back is built in the addon from these, each tinted with SetVertexColor: a field in the leg's
colour, a faint pattern, a gilt frame, and a medallion (star, disc and ring) holding a flight-mount
icon. One white shape serves every colour, so the leg can recolour any design.

The card-shaped layers are drawn at the card's own proportions (58 x 86, the face inside the card's
border) and stored at 64 x 128, a power of two the client accepts; stretched back over the face they
come out undistorted. Drawn at 8x and downsampled for clean edges. Run with the GitHub-root venv's
Python, which has Pillow:

    ../.venv/bin/python3 tools/make_backs.py
"""

import math
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parent.parent / "FlightDeck" / "Media"
WHITE = (255, 255, 255, 255)
K = 8                      # supersampling
CW, CH = 58, 86            # the face, in UI units
STORE = (64, 128)          # stored texture size


def card():
    img = Image.new("RGBA", (CW * K, CH * K), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def u(v):
    return v * K


def w(v):
    """A line width, which Pillow wants as a whole number of pixels."""
    return max(1, round(v * K))


def frame():
    """A double gilt border with corner flourishes and a diamond at the top and bottom centre."""
    img, d = card()
    d.rounded_rectangle((u(1), u(1), u(CW - 1), u(CH - 1)), radius=u(4), outline=WHITE, width=w(2.2))
    d.rounded_rectangle((u(5), u(5), u(CW - 5), u(CH - 5)), radius=u(2), outline=WHITE, width=w(0.8))
    for cx, cy, sx, sy in ((5, 5, 1, 1), (CW - 5, 5, -1, 1), (5, CH - 5, 1, -1), (CW - 5, CH - 5, -1, -1)):
        # A quarter-circle curl and a leaf in each corner.
        r = 7
        box = (u(cx - r), u(cy - r), u(cx + r), u(cy + r))
        start = {(1, 1): 0, (-1, 1): 90, (-1, -1): 180, (1, -1): 270}[(sx, sy)]
        d.arc(box, start, start + 90, fill=WHITE, width=w(1.2))
        lx, ly = cx + sx * 4.5, cy + sy * 4.5
        d.polygon([(u(lx - 1.6), u(ly)), (u(lx), u(ly - 1.6)), (u(lx + 1.6), u(ly)), (u(lx), u(ly + 1.6))], fill=WHITE)
    for cy in (5, CH - 5):
        cx = CW / 2
        d.polygon([(u(cx - 4), u(cy)), (u(cx), u(cy - 3)), (u(cx + 4), u(cy)), (u(cx), u(cy + 3))], fill=WHITE)
    return img


def lattice():
    img, d = card()
    step = 8
    for k in range(-CH, CW + CH, step):
        d.line((u(k), u(0), u(k + CH), u(CH)), fill=WHITE, width=w(0.7))
        d.line((u(k), u(CH), u(k + CH), u(0)), fill=WHITE, width=w(0.7))
    return img


def scales():
    img, d = card()
    r, row = 5, 0
    y = -r
    while y < CH + r:
        off = 0 if row % 2 == 0 else r
        x = -r + off
        while x < CW + r:
            d.arc((u(x - r), u(y - r), u(x + r), u(y + r)), 0, 180, fill=WHITE, width=w(0.8))
            x += 2 * r
        y += r * 0.9
        row += 1
    return img


def rays():
    img, d = card()
    cx, cy, n = CW / 2, CH / 2, 24
    reach = CW + CH
    for k in range(n):
        if k % 2:
            continue
        a0 = 2 * math.pi * k / n
        a1 = 2 * math.pi * (k + 1) / n
        d.polygon([(u(cx), u(cy)), (u(cx + reach * math.cos(a0)), u(cy + reach * math.sin(a0))),
                   (u(cx + reach * math.cos(a1)), u(cy + reach * math.sin(a1)))], fill=WHITE)
    return img


def stars():
    img, d = card()
    # A fixed scatter, so the texture never changes between runs of this tool.
    pts = [(9, 12, 2.4), (24, 8, 1.6), (44, 14, 2.8), (51, 30, 1.6), (8, 33, 1.8), (16, 52, 2.6), (47, 50, 2.2),
           (34, 66, 1.6), (10, 72, 2.0), (27, 79, 2.6), (50, 76, 1.8), (38, 24, 1.4), (20, 26, 1.2), (40, 40, 1.2),
           (5, 58, 1.3), (54, 62, 1.4), (30, 4, 1.0), (56, 6, 1.2)]
    for x, y, r in pts:
        d.polygon([(u(x), u(y - r * 2)), (u(x + r * 0.45), u(y - r * 0.45)), (u(x + r * 2), u(y)),
                   (u(x + r * 0.45), u(y + r * 0.45)), (u(x), u(y + r * 2)), (u(x - r * 0.45), u(y + r * 0.45)),
                   (u(x - r * 2), u(y)), (u(x - r * 0.45), u(y - r * 0.45))], fill=WHITE)
    # A crescent moon high on the left.
    d.ellipse((u(6), u(3), u(18), u(15)), fill=WHITE)
    d.ellipse((u(9), u(1), u(21), u(13)), fill=(0, 0, 0, 0))
    return img


def flames():
    img, d = card()
    for k in range(7):
        x0 = -4 + k * 10
        top = 30 + (k % 3) * 9
        pts = []
        for i in range(0, 21):
            t = i / 20
            y = CH - t * (CH - top)
            hw = 5 * (1 - t) ** 0.8
            sway = 2.2 * math.sin(t * math.pi * 1.6 + k)
            pts.append((x0 + sway - hw, y))
        for i in range(20, -1, -1):
            t = i / 20
            y = CH - t * (CH - top)
            hw = 5 * (1 - t) ** 0.8
            sway = 2.2 * math.sin(t * math.pi * 1.6 + k)
            pts.append((x0 + sway + hw, y))
        d.polygon([(u(x), u(y)) for x, y in pts], outline=WHITE, width=w(0.8))
    return img


def square(n=64):
    S = n * K
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img), S


def star():
    """An eight-point star behind the medallion."""
    img, d, S = square()
    c = S / 2
    pts = []
    for k in range(16):
        a = math.pi * k / 8 - math.pi / 2
        r = S * (0.49 if k % 2 == 0 else 0.27)
        pts.append((c + r * math.cos(a), c + r * math.sin(a)))
    d.polygon(pts, fill=WHITE)
    return img


def disc():
    img, d, S = square()
    d.ellipse((S * 0.02, S * 0.02, S * 0.98, S * 0.98), fill=WHITE)
    return img


def ring():
    img, d, S = square()
    d.ellipse((S * 0.02, S * 0.02, S * 0.98, S * 0.98), outline=WHITE, width=int(S * 0.09))
    return img


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    layers = {"back_frame": frame, "back_lattice": lattice, "back_scales": scales, "back_rays": rays,
              "back_stars": stars, "back_flames": flames}
    for name, draw in layers.items():
        path = OUT / f"{name}.tga"
        draw().resize(STORE, Image.LANCZOS).save(path)
        print(path)
    for name, draw in {"back_star": star, "back_disc": disc, "back_ring": ring}.items():
        path = OUT / f"{name}.tga"
        draw().resize((64, 64), Image.LANCZOS).save(path)
        print(path)


if __name__ == "__main__":
    main()
