#!/usr/bin/env python3
"""Draws the game's icon from the symbol in make_logo.py: the A of the name, which is a road, with the sun
coming up behind it. Every size is drawn by itself, with less detail and thicker shapes when small.
Writes icon.png (1024), icon.ico (Windows) and, on a Mac, icon.icns."""
import os
import shutil
import subprocess
import tempfile

from PIL import Image, ImageChops, ImageDraw, ImageFilter

import make_logo as logo

ROOT = logo.ROOT


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def draw(size, margin):
    """One size. margin is the clear border as a share of the size: Mac icons have one, Windows icons do not."""
    k = 8 if size <= 64 else (4 if size <= 256 else 2)
    S = size * k
    inset = margin * S
    B = S - 2 * inset  # the plate
    small = size <= 48
    # The symbol's place on the plate: the road runs in from the bottom edge.
    m = B * (0.86 if small else 0.80)
    ox, oy = inset + (B - m) / 2, S - inset - m
    at = lambda x, y: (ox + x * m / 100, oy + y * m / 100)
    parts, _w, _h = logo.mark_a_road(small)
    disc, road = parts[0][0], parts[1][0]
    horizon = at(0, 62)[1]
    # Sky from night down to a warm line; the ground dark and still.
    column = Image.new("RGB", (1, S))
    for y in range(S):
        if y < horizon:
            t = max(0.0, (y - inset) / (horizon - inset))
            c = mix((14, 22, 50), (52, 42, 84), t / 0.6) if t < 0.6 else mix((52, 42, 84), (170, 66, 50), (t - 0.6) / 0.4)
        else:
            c = mix((22, 24, 36), (9, 11, 17), (y - horizon) / (S - inset - horizon))
        column.putpixel((0, y), c)
    img = column.resize((S, S)).convert("RGBA")
    ground = img.crop((0, int(horizon), S, S))
    sun, r = at(50, 36), m * 0.36
    if not small:  # light round the sun
        glow = Image.new("RGBA", (S, S), (255, 130, 50, 0))
        a = Image.new("L", (S, S), 0)
        g = ImageDraw.Draw(a)
        for k2, v in ((1.55, 45), (1.25, 90), (1.05, 130)):
            g.ellipse((sun[0] - r * k2, sun[1] - r * k2, sun[0] + r * k2, sun[1] + r * k2), fill=v)
        glow.putalpha(a.filter(ImageFilter.GaussianBlur(m * 0.08)))
        img.alpha_composite(glow)
    # The sun is lighter at its top.
    face = Image.new("RGB", (1, S))
    for y in range(S):
        face.putpixel((0, y), mix(logo.SUN_HI, logo.SUN, (y - sun[1] + r) / (r * 1.5)))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon([at(*p) for p in disc[0]], fill=255)
    img.paste(face.resize((S, S)), (0, 0), mask)
    img.paste(ground, (0, int(horizon)))  # it is still coming up
    before = img.copy()
    d = ImageDraw.Draw(img)
    d.polygon([at(*q) for q in road[0]], fill=logo.CREAM + (255,))
    mask = Image.new("L", (S, S), 0)
    for cut in road[1:]:
        ImageDraw.Draw(mask).polygon([at(*q) for q in cut], fill=255)
    img.paste(before, (0, 0), mask)
    plate = Image.new("L", (S, S), 0)
    ImageDraw.Draw(plate).rounded_rectangle((inset, inset, S - inset - 1, S - inset - 1), radius=B * (0.225 if margin > 0 else 0.17), fill=255)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(img, (0, 0), plate)
    return out.resize((size, size), Image.LANCZOS)


def main():
    mac = 100 / 1024
    draw(1024, mac).save(os.path.join(ROOT, "icon.png"), optimize=True)
    sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
    pictures = [draw(s, 0.0 if s <= 48 else 0.03) for s in sizes]
    pictures[-1].save(os.path.join(ROOT, "icon.ico"), sizes=[(s, s) for s in sizes], append_images=pictures[:-1])
    print("wrote icon.png and icon.ico")
    if shutil.which("iconutil"):
        with tempfile.TemporaryDirectory() as t:
            folder = os.path.join(t, "icon.iconset")
            os.mkdir(folder)
            for s in (16, 32, 128, 256, 512):
                draw(s, 0.05 if s <= 32 else mac).save(os.path.join(folder, "icon_%dx%d.png" % (s, s)))
                draw(s * 2, 0.05 if s * 2 <= 32 else mac).save(os.path.join(folder, "icon_%dx%d@2x.png" % (s, s)))
            subprocess.run(["iconutil", "-c", "icns", folder, "-o", os.path.join(ROOT, "icon.icns")], check=True)
        print("wrote icon.icns")


if __name__ == "__main__":
    main()
