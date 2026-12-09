"""Draw the card face and its edge as white-on-transparent TGAs in FlightDeck/Media.

A card's face is a texture rather than a frame backdrop so that it can turn: the addon rotates every
part of a scoring card (face, edge, ranks, pips) about the card's centre for a little wobble, and a
backdrop cannot rotate. The face is a filled rounded rectangle tinted cream (grey when grounded);
the edge is the ring round it, tinted grey or gold when the card is picked.

Drawn at the card's own proportions (64 x 92) and stored at 64 x 128, a power of two the client
accepts; stretched back over the card they come out undistorted. Drawn at 8x and downsampled for
clean edges. Run with the GitHub-root venv's Python, which has Pillow:

    ../.venv/bin/python3 tools/make_cards.py
"""

from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parent.parent / "FlightDeck" / "Media"
WHITE = (255, 255, 255, 255)
K = 8                      # supersampling
CW, CH = 64, 92            # the card, in UI units
STORE = (64, 128)          # stored texture size
RADIUS = 5                 # corner radius, in UI units
EDGE = 2.5                 # edge width, in UI units


def card():
    img = Image.new("RGBA", (CW * K, CH * K), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def face():
    img, d = card()
    d.rounded_rectangle((K, K, (CW - 1) * K, (CH - 1) * K), radius=RADIUS * K, fill=WHITE)
    return img


def edge():
    img, d = card()
    d.rounded_rectangle((K, K, (CW - 1) * K, (CH - 1) * K), radius=RADIUS * K, outline=WHITE,
                        width=round(EDGE * K))
    return img


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for name, draw in {"card_face": face, "card_edge": edge}.items():
        path = OUT / f"{name}.tga"
        draw().resize(STORE, Image.LANCZOS).save(path)
        print(path)


if __name__ == "__main__":
    main()
