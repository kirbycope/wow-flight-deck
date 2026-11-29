"""Draw the fire particles as white-on-transparent TGAs in FlightDeck/Media.

flame.tga (32x64) is a soft teardrop tongue, round at the root and pointed at the tip. glow.tga (64x64)
is a soft round falloff, used for the embers and the glow under the fire. The addon tints both with
SetVertexColor and draws them with additive blending, so only the alpha shape matters here.

    ../.venv/bin/python3 tools/make_fire.py
"""

import math
from pathlib import Path

from PIL import Image

OUT = Path(__file__).resolve().parent.parent / "FlightDeck" / "Media"


def flame(w=32, h=64):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    for j in range(h):
        v = 1 - (j + 0.5) / h  # 0 at the bottom, 1 at the top
        # Half width along the height: widest a third of the way up, closing to a point.
        r = math.sin(math.pi * (0.3 + 0.7 * v ** 0.55)) * (1 - v) ** 0.3 * 0.95
        # A soft, rounded root rather than a second point.
        root = min(1.0, v / 0.12)
        for i in range(w):
            u = abs((i + 0.5) / w * 2 - 1)
            if r <= 0:
                a = 0.0
            else:
                a = max(0.0, 1 - u / r) ** 1.4
            # Brighter at the root, softer towards the tip.
            a *= (0.55 + 0.45 * (1 - v)) * math.sin(root * math.pi / 2) ** 0.7
            px[i, j] = (255, 255, 255, int(round(255 * min(1.0, a))))
    return img


def glow(size=64):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    c = (size - 1) / 2
    for j in range(size):
        for i in range(size):
            d = math.hypot(i - c, j - c) / c
            a = math.exp(-(d * d) * 4.0) if d < 1 else 0.0
            px[i, j] = (255, 255, 255, int(round(255 * a)))
    return img


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, img in (("flame", flame()), ("glow", glow())):
        path = OUT / f"{name}.tga"
        img.save(path)
        print(path)


if __name__ == "__main__":
    main()
