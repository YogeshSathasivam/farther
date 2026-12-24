#!/usr/bin/env python3
"""Draws the game's icon from the symbol in make_logo.py: the F whose arm is the horizon, with the sun on it,
over the last light of an evening. Every size is drawn by itself, with less detail and thicker shapes when small.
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
    # The symbol's place on the plate.
    m = B * (0.72 if small else 0.62)
    ox, oy = inset + (B - m) / 2 - m * 0.015, inset + (B - m) / 2 - m * (0.055 if not small else 0.05)
    at = lambda x, y: (ox + x * m / 100, oy + y * m / 100)
    horizon = at(0, 41)[1]
    # Sky from night down to a warm line; the ground dark and still.
    column = Image.new("RGB", (1, S))
    for y in range(S):
        if y < horizon:
            t = max(0.0, (y - inset) / (horizon - inset))
            c = mix((13, 20, 44), (46, 38, 74), t / 0.6) if t < 0.6 else mix((46, 38, 74), (158, 62, 48), (t - 0.6) / 0.4)
        else:
            c = mix((20, 22, 32), (9, 11, 17), (y - horizon) / (S - inset - horizon))
        column.putpixel((0, y), c)
    img = column.resize((S, S)).convert("RGBA")
    # Light round the sun.
    sun = at(63, 34)
    if not small:
        glow = Image.new("RGBA", (S, S), (255, 130, 50, 0))
        a = Image.new("L", (S, S), 0)
        g = ImageDraw.Draw(a)
        for r, v in ((0.62, 40), (0.46, 70), (0.36, 120)):
            g.ellipse((sun[0] - r * m, sun[1] - r * m, sun[0] + r * m, sun[1] + r * m), fill=v)
        a = a.filter(ImageFilter.GaussianBlur(m * 0.09))
        sky = Image.new("L", (S, S), 0)
        ImageDraw.Draw(sky).rectangle((0, 0, S, horizon), fill=255)
        glow.putalpha(ImageChops.multiply(a, sky))
        img.alpha_composite(glow)
    d = ImageDraw.Draw(img)
    parts, _w, _h = logo.mark_f()
    letter, disc = parts[0][0], parts[1][0]
    # The sun is lighter at its top.
    face = Image.new("RGB", (1, S))
    for y in range(S):
        face.putpixel((0, y), mix(logo.SUN_HI, logo.SUN, (y - at(0, 7)[1]) / (m * 0.27)))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).polygon([at(*p) for p in disc[0]], fill=255)
    img.paste(face.resize((S, S)), (0, 0), mask)
    for p in letter:
        d.polygon([at(*q) for q in p], fill=logo.CREAM + (255,))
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
