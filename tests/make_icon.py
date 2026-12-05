"""Draws src/icon.png, the mod's 512 x 512 icon (original artwork, no game art).

    python -B -X utf8 tests/make_icon.py   (no -I: Pillow is in the user site-packages)

A masquerade mask (the name hidden) on a dark purple tile, with a red "live" dot (streaming).
Drawn at 4x and scaled down for smooth edges. Needs Pillow.
"""
import os

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "src", "icon.png"))
SIZE, K = 512, 4
W = SIZE * K


def s(v):
    return int(round(v * K))


def main():
    # tile: vertical gradient, rounded corners
    tile = Image.new("RGBA", (W, W))
    top, bottom = (74, 42, 128), (28, 16, 56)
    px = ImageDraw.Draw(tile)
    for y in range(W):
        t = y / (W - 1)
        c = tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,)
        px.line([(0, y), (W, y)], fill=c)
    shape = Image.new("L", (W, W), 0)
    ImageDraw.Draw(shape).rounded_rectangle([0, 0, W - 1, W - 1], radius=s(96), fill=255)
    icon = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    icon.paste(tile, (0, 0), shape)

    # mask: two lobes joined over the nose, eye holes cut out
    m = Image.new("L", (W, W), 0)
    d = ImageDraw.Draw(m)
    d.ellipse([s(70), s(190), s(270), s(350)], fill=255)
    d.ellipse([s(242), s(190), s(442), s(350)], fill=255)
    d.rectangle([s(170), s(200), s(342), s(300)], fill=255)
    d.polygon([(s(218), s(360)), (s(256), s(286)), (s(294), s(360))], fill=0)   # nose notch, from the bottom edge
    d.ellipse([s(112), s(238), s(224), s(296)], fill=0)                        # left eye
    d.ellipse([s(288), s(238), s(400), s(296)], fill=0)                        # right eye
    white = Image.new("RGBA", (W, W), (245, 240, 255, 255))
    icon.paste(white, (0, 0), m)

    # mask ribbon tails
    r = ImageDraw.Draw(icon)
    r.line([(s(78), s(262)), (s(40), s(330)), (s(58), s(392))], fill=(196, 170, 255, 255), width=s(14), joint="curve")
    r.line([(s(434), s(262)), (s(472), s(330)), (s(454), s(392))], fill=(196, 170, 255, 255), width=s(14), joint="curve")

    # live dot, top right
    r.ellipse([s(378), s(62), s(450), s(134)], fill=(255, 255, 255, 255))
    r.ellipse([s(388), s(72), s(440), s(124)], fill=(232, 48, 64, 255))

    icon.resize((SIZE, SIZE), Image.LANCZOS).save(OUT, optimize=True)
    print(f"{OUT} ({SIZE} x {SIZE})")


if __name__ == "__main__":
    main()
