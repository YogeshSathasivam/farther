#!/usr/bin/env python3
"""Draws the game's icon: a road running to a low sun. Writes icon.png (1024) and icon.ico."""
import math
import os
from PIL import Image, ImageDraw, ImageFilter

S = 1024
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def main():
    img = Image.new("RGB", (S, S))
    px = img.load()
    horizon = int(S * 0.56)
    top, mid, low = (22, 34, 78), (196, 96, 72), (252, 190, 104)
    for y in range(S):
        if y < horizon:
            t = y / horizon
            c = lerp(top, mid, t / 0.72) if t < 0.72 else lerp(mid, low, (t - 0.72) / 0.28)
        else:
            c = lerp((44, 52, 40), (18, 24, 20), (y - horizon) / (S - horizon))
        for x in range(S):
            px[x, y] = c
    d = ImageDraw.Draw(img, "RGBA")
    # Sun and its glow.
    cx, cy = S // 2, horizon - 26
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    for r, a in ((300, 26), (220, 40), (150, 70)):
        gd.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(255, 214, 140, a))
    glow = glow.filter(ImageFilter.GaussianBlur(40))
    img.paste(glow, (0, 0), glow)
    ground = img.crop((0, horizon, S, S))
    d = ImageDraw.Draw(img, "RGBA")
    d.ellipse((cx - 92, cy - 92, cx + 92, cy + 92), fill=(255, 238, 190, 255))
    img.paste(ground, (0, horizon))
    d = ImageDraw.Draw(img, "RGBA")
    # Far hills.
    pts = [(0, horizon)]
    for x in range(0, S + 1, 16):
        pts.append((x, horizon - 38 - 30 * math.sin(x * 0.006 + 1.0) - 16 * math.sin(x * 0.021)))
    pts += [(S, horizon), (S, horizon + 4), (0, horizon + 4)]
    d.polygon(pts, fill=(58, 50, 78, 255))
    d.rectangle((0, horizon, S, S), fill=None)
    # The road.
    d.polygon([(S * 0.5 - 7, horizon), (S * 0.5 + 7, horizon), (S * 0.93, S), (S * 0.07, S)], fill=(30, 31, 36, 255))
    for side in (-1, 1):
        d.polygon([(S * 0.5 + side * 6, horizon), (S * 0.5 + side * 7, horizon), (S * 0.5 + side * 0.405 * S, S), (S * 0.5 + side * 0.385 * S, S)], fill=(226, 224, 214, 255))
    # Centre dashes, growing towards the viewer.
    t = 0.035
    while t < 1.0:
        t2 = min(t * 1.42, 1.0)
        y0 = horizon + (S - horizon) * t
        y1 = horizon + (S - horizon) * t2
        w0, w1 = 1.5 + 13 * t, 1.5 + 13 * t2
        d.polygon([(S / 2 - w0, y0), (S / 2 + w0, y0), (S / 2 + w1, y1), (S / 2 - w1, y1)], fill=(244, 196, 84, 255))
        t = t2 * 1.45
    # Rounded corners with a margin, as desktop icons have.
    margin, radius = 84, 190
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((margin, margin, S - margin, S - margin), radius=radius, fill=255)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    out.save(os.path.join(ROOT, "icon.png"))
    out.save(os.path.join(ROOT, "icon.ico"), sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    print("wrote icon.png and icon.ico")


if __name__ == "__main__":
    main()
