#!/usr/bin/env python3
"""Draws Juggle's icons: the trefoil of the panel's mark (`JuggleMark`) on the panel's dark tile.

Writes Resources/AppIcon.icns (the app, as Finder and System Settings show it) and
chrome-extension/icons/icon-<size>.png (the Chrome extension). The files are kept in the repository;
run this only to draw them again (needs Pillow: pip install pillow).
"""
import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
VIOLET, CLAUDE = (0x7C, 0x5C, 0xFF), (0xD9, 0x77, 0x57)
PANEL, VIOLET_TEXT = (0x17, 0x14, 0x1F), (0xB9, 0xA8, 0xFF)
SUPER = 4  # drawn this many times larger, then shrunk, for smooth edges


def mix(a, b, t):
    return tuple(round(x * (1 - t) + y * t) for x, y in zip(a, b))


def icon(size, margin, radius):
    """One square icon `size` pixels wide: the tile inset by `margin`, its corners `radius` (both fractions)."""
    s = size * SUPER
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    inset, side = s * margin, s * (1 - 2 * margin)
    box = [inset, inset, inset + side, inset + side]

    # The tile: the panel's colour under a veil of violet that thins downwards, as in the panel.
    fill = Image.new("RGBA", (s, s))
    top, bottom = mix(PANEL, VIOLET_TEXT, 0.16), mix(PANEL, VIOLET_TEXT, 0.06)
    for y in range(s):
        t = min(max((y - inset) / side, 0), 1)
        ImageDraw.Draw(fill).line([(0, y), (s, y)], fill=mix(top, bottom, t) + (255,))
    mask = Image.new("L", (s, s), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=side * radius, fill=255)
    img.paste(fill, (0, 0), mask)
    # Its rim: light from above.
    rim = max(side / 32, SUPER)
    ImageDraw.Draw(img).rounded_rectangle(box, radius=side * radius, outline=(255, 255, 255, 46), width=round(rim))

    # The mark, at the size it has on its 32-point tile (a 30-point frame), with the panel's line width
    # and never thinner than 1.3 pixels.
    frame = side * 30 / 32
    reach, k = frame * 0.37, frame * 0.37 / 3
    width = max(frame * 0.05, 1.3 * SUPER)
    cx, cy = s / 2, s / 2
    points = []
    for i in range(721):
        u = i / 720 * 2 * math.pi
        points.append((cx + k * (math.sin(u) + 2 * math.sin(2 * u)),
                       cy + k * (math.cos(u) - 2 * math.cos(2 * u) + 0.47)))
    draw = ImageDraw.Draw(img)
    left, right = cx - frame / 2, cx + frame / 2
    for a, b in zip(points, points[1:]):
        colour = mix(VIOLET, CLAUDE, min(max((a[0] - left) / (right - left), 0), 1)) + (255,)
        draw.line([a, b], fill=colour, width=round(width))
        r = width / 2
        draw.ellipse([a[0] - r, a[1] - r, a[0] + r, a[1] + r], fill=colour)
    return img.resize((size, size), Image.LANCZOS)


def main():
    # The app: Apple's grid for Mac icons (an 824 tile on a 1024 canvas, rounded by about 22%).
    sizes = [16, 32, 64, 128, 256, 512, 1024]
    images = [icon(n, 100 / 1024, 0.225) for n in sizes]
    resources = ROOT / "Resources"
    resources.mkdir(exist_ok=True)
    images[-1].save(resources / "AppIcon.icns", append_images=images[:-1])
    # Chrome: the tile nearly fills the icon (Chrome draws no frame of its own), with the panel's rounding.
    out = ROOT / "chrome-extension" / "icons"
    out.mkdir(exist_ok=True)
    for n in (16, 32, 48, 128):
        icon(n, 1 / 32 if n < 48 else 8 / 128, 10 / 32).save(out / f"icon-{n}.png")
    print("Icons written.")


if __name__ == "__main__":
    main()
