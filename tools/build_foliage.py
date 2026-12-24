"""Builds branch textures for trees and bushes.

Poly Haven's tree models come with scans of single leaves and twigs. A game
tree cannot afford a polygon per leaf, so here the leaves are arranged into
whole branches, each drawn onto one flat card. The tree builder in the game
then makes trees out of those cards.
"""
import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

CARD = 1024


def load(src, asset, colour, alpha):
    def find(name):
        for ext in ("png", "jpg"):
            p = os.path.join(src, "%s__%s.%s" % (asset, name, ext))
            if os.path.exists(p):
                return Image.open(p)
        raise FileNotFoundError("%s %s: run tools/fetch_assets.py first" % (asset, name))
    rgb = find(colour).convert("RGB")
    a = find(alpha).convert("L").resize(rgb.size)
    return rgb, a


def components(mask):
    """Labels connected blobs in a boolean array. Returns a list of (x0, y0, x1, y1, area)."""
    h, w = mask.shape
    seen = np.zeros_like(mask, dtype=bool)
    out = []
    ys, xs = np.nonzero(mask)
    for sy, sx in zip(ys.tolist(), xs.tolist()):
        if seen[sy, sx]:
            continue
        stack = [(sy, sx)]
        seen[sy, sx] = True
        x0 = x1 = sx
        y0 = y1 = sy
        area = 0
        while stack:
            y, x = stack.pop()
            area += 1
            if x < x0: x0 = x
            if x > x1: x1 = x
            if y < y0: y0 = y
            if y > y1: y1 = y
            for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1), (y - 1, x - 1), (y + 1, x + 1), (y - 1, x + 1), (y + 1, x - 1)):
                if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not seen[ny, nx]:
                    seen[ny, nx] = True
                    stack.append((ny, nx))
        out.append((x0, y0, x1 + 1, y1 + 1, area, (sy, sx)))
    return out


def blob_mask(mask, seed):
    """The single connected blob containing a seed pixel."""
    h, w = mask.shape
    own = np.zeros_like(mask, dtype=bool)
    stack = [seed]
    own[seed] = True
    while stack:
        y, x = stack.pop()
        for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1), (y - 1, x - 1), (y + 1, x + 1), (y - 1, x + 1), (y + 1, x - 1)):
            if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not own[ny, nx]:
                own[ny, nx] = True
                stack.append((ny, nx))
    return own


def sprites(rgb, alpha, roi=(0.0, 0.0, 1.0, 1.0), min_area=0.002, max_area=0.5, upright=True, green_only=False, open_px=0):
    """Cuts single leaves or twigs out of a scan. Each comes back upright, base at the bottom."""
    w, h = rgb.size
    small = 512
    if green_only:
        # Drop grey pieces of bark that share the scan with the needles.
        c = np.asarray(rgb).astype(np.int16)
        keep = (np.maximum(c[..., 0], c[..., 1]) - c[..., 2]) > 24
        alpha = Image.fromarray(np.where(keep, np.asarray(alpha), 0).astype(np.uint8))
    if open_px > 0:
        # Remove hair-thin scraps.
        size = open_px * 2 + 1
        opened = alpha.filter(ImageFilter.MinFilter(size)).filter(ImageFilter.MaxFilter(size + 2))
        alpha = Image.fromarray(np.minimum(np.asarray(alpha), np.asarray(opened)))
    m = np.asarray(alpha.resize((small, small), Image.BILINEAR)) > 100
    box = np.zeros_like(m)
    box[int(roi[1] * small):int(roi[3] * small), int(roi[0] * small):int(roi[2] * small)] = True
    m &= box
    found = []
    for x0, y0, x1, y1, area, seed in components(m):
        frac = area / float(small * small)
        if frac < min_area or frac > max_area:
            continue
        s = w / float(small)
        pad = 3
        crop = (max(int((x0 - pad) * s), 0), max(int((y0 - pad) * s), 0), min(int((x1 + pad) * s), w), min(int((y1 + pad) * s), h))
        piece = rgb.crop(crop).convert("RGBA")
        # Keep only this piece: neighbours on the scan would otherwise leak in at the edges.
        own = Image.fromarray((blob_mask(m, seed) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(5)).resize((w, h), Image.BILINEAR)
        a_own = np.minimum(np.asarray(alpha.crop(crop)), np.asarray(own.crop(crop)))
        piece.putalpha(Image.fromarray(a_own))
        if upright:
            piece = make_upright(piece)
        found.append(piece)
    found.sort(key=lambda p: -p.size[0] * p.size[1])
    return found


def make_upright(piece):
    """Turns a sprite so its long axis is vertical and its thin end (the stem) is at the bottom."""
    a = np.asarray(piece.split()[3]).astype(np.float32) / 255.0
    ys, xs = np.nonzero(a > 0.4)
    if len(xs) < 20:
        return piece
    pts = np.stack([xs - xs.mean(), ys - ys.mean()])
    cov = pts @ pts.T / len(xs)
    vals, vecs = np.linalg.eigh(cov)
    axis = vecs[:, 1]
    angle = math.degrees(math.atan2(axis[0], -axis[1]))  # angle from "up"
    piece = piece.rotate(angle, resample=Image.BICUBIC, expand=True)
    bbox = piece.split()[3].point(lambda v: 255 if v > 40 else 0).getbbox()
    if bbox:
        piece = piece.crop(bbox)
    a = np.asarray(piece.split()[3]).astype(np.float32) / 255.0
    n = max(a.shape[0] // 8, 1)
    if a[:n].sum() < a[-n:].sum():
        piece = piece.rotate(180)
    return piece


def shade(piece, k, tint=(1.0, 1.0, 1.0)):
    r, g, b, a = piece.split()
    r = r.point(lambda v: min(255, int(v * k * tint[0])))
    g = g.point(lambda v: min(255, int(v * k * tint[1])))
    b = b.point(lambda v: min(255, int(v * k * tint[2])))
    return Image.merge("RGBA", (r, g, b, a))


def place(card, piece, base, angle_deg, length, k=1.0, tint=(1.0, 1.0, 1.0), flip=False):
    """Pastes a sprite with its base at a point, pointing at an angle from "up" (clockwise)."""
    scale = length / float(piece.size[1])
    w = max(int(piece.size[0] * scale), 2)
    h = max(int(piece.size[1] * scale), 2)
    p = piece.resize((w, h), Image.LANCZOS)
    if flip:
        p = p.transpose(Image.FLIP_LEFT_RIGHT)
    if k != 1.0 or tint != (1.0, 1.0, 1.0):
        p = shade(p, k, tint)
    # Put the base at the centre of a larger canvas, so it stays put when turned.
    big = Image.new("RGBA", (w * 2 + 2 * h, 2 * h + 2), (0, 0, 0, 0))
    cx, cy = big.size[0] // 2, big.size[1] // 2
    big.paste(p, (cx - w // 2, cy - h))
    big = big.rotate(-angle_deg, resample=Image.BICUBIC, center=(cx, cy))
    card.alpha_composite(big, (int(base[0] - cx), int(base[1] - cy)), (0, 0)) if 0 <= base[0] - cx and 0 <= base[1] - cy else _composite_clipped(card, big, int(base[0] - cx), int(base[1] - cy))


def _composite_clipped(card, img, x, y):
    sx = max(-x, 0)
    sy = max(-y, 0)
    if sx >= img.size[0] or sy >= img.size[1]:
        return
    card.alpha_composite(img.crop((sx, sy, img.size[0], img.size[1])), (max(x, 0), max(y, 0)))


def stroke(card, pts, width, colour):
    d = ImageDraw.Draw(card)
    for i in range(len(pts) - 1):
        t = i / max(len(pts) - 2, 1)
        w = max(1, int(width * (1.0 - 0.75 * t)))
        d.line([pts[i], pts[i + 1]], fill=colour, width=w)
        d.ellipse([pts[i][0] - w / 2, pts[i][1] - w / 2, pts[i][0] + w / 2, pts[i][1] + w / 2], fill=colour)


def curve(start, angle_deg, length, bend_deg, steps=14):
    """A gently bending line. Returns points and the direction at each."""
    pts = [start]
    dirs = []
    x, y = start
    for i in range(steps):
        a = math.radians(angle_deg + bend_deg * i / steps)
        dirs.append(math.degrees(a))
        x += math.sin(a) * length / steps
        y -= math.cos(a) * length / steps
        pts.append((x, y))
    dirs.append(dirs[-1])
    return pts, dirs


def leafy_branch(rng, leaves, wood=(74, 58, 40, 255), leaf_len=(135, 195), count=95, tint_range=0.1):
    card = Image.new("RGBA", (CARD, CARD), (0, 0, 0, 0))
    main, mdirs = curve((CARD / 2, CARD - 6), rng.uniform(-6, 6), CARD * 0.74, rng.uniform(-14, 14))
    stroke(card, main, 11, wood)
    spots = []  # (point, direction, how far along)
    for i in range(3, len(main) - 1):
        t = i / float(len(main) - 1)
        if rng.random() < 0.8:
            side = -1 if i % 2 else 1
            twig, tdirs = curve(main[i], mdirs[i] + side * rng.uniform(38, 66), CARD * rng.uniform(0.18, 0.36) * (1.15 - t * 0.7), side * rng.uniform(-22, 10), 7)
            stroke(card, twig, 5, wood)
            for j in range(1, len(twig)):
                spots.append((twig[j], tdirs[j], t, j / float(len(twig) - 1)))
        spots.append((main[i], mdirs[i], t, 0.3))
    spots.append((main[-1], mdirs[-1], 1.0, 1.0))
    # Back leaves first, darker; front leaves last, brighter.
    order = sorted(range(count), key=lambda _: rng.random())
    for n, _ in enumerate(order):
        p, d, t, along = rng.choice(spots)
        side = rng.choice((-1, 1))
        ang = d + side * rng.uniform(25, 75) * (1.0 - 0.6 * along)
        depth = n / float(count)
        k = 0.62 + 0.42 * depth + rng.uniform(-0.05, 0.05)
        tint = (1.0 + rng.uniform(-tint_range, tint_range), 1.0, 1.0 + rng.uniform(-tint_range, tint_range) * 0.5)
        place(card, rng.choice(leaves), p, ang, rng.uniform(*leaf_len) * (1.0 - 0.25 * t), k, tint, rng.random() < 0.5)
    # A few at the very tip.
    for _ in range(4):
        place(card, rng.choice(leaves), main[-1], mdirs[-1] + rng.uniform(-50, 50), rng.uniform(*leaf_len) * 0.8, rng.uniform(0.9, 1.08))
    return card


def conifer_bough(rng, twigs, wood=(60, 46, 34, 255), droop=0.0):
    card = Image.new("RGBA", (CARD, CARD), (0, 0, 0, 0))
    main, mdirs = curve((CARD / 2, CARD - 4), rng.uniform(-3, 3), CARD * 0.8, rng.uniform(-8, 8), 22)
    stroke(card, main, 10, wood)
    n = len(main)
    items = []
    for i in range(1, n):
        t = i / float(n - 1)
        for side in (-1, 1):
            if rng.random() < 0.12:
                continue
            length = CARD * (0.4 * (1.0 - t) ** 0.8 + 0.1) * rng.uniform(0.8, 1.1)
            ang = mdirs[i] + side * (rng.uniform(52, 68) - 16 * t + droop)
            items.append((rng.random() * 0.35 + (1.0 - t) * 0.0, main[i], ang, length, side))
    rng.shuffle(items)
    for n_i, (_, p, ang, length, side) in enumerate(items):
        k = 0.68 + 0.36 * n_i / float(len(items))
        place(card, rng.choice(twigs), p, ang, length, k, (1.0, 1.0, 1.0), side < 0)
    place(card, rng.choice(twigs), main[-1], mdirs[-1], CARD * 0.16, 1.0)
    return card


def tuft_branch(rng, tufts, wood=(70, 54, 40, 255)):
    """Bare twigs ending in tufts of needles, as on a pine."""
    card = Image.new("RGBA", (CARD, CARD), (0, 0, 0, 0))
    main, mdirs = curve((CARD / 2, CARD - 4), rng.uniform(-8, 8), CARD * 0.52, rng.uniform(-18, 18), 10)
    stroke(card, main, 14, wood)
    ends = [(main[-1], mdirs[-1])]
    for i in range(3, len(main)):
        side = -1 if i % 2 else 1
        twig, tdirs = curve(main[i], mdirs[i] + side * rng.uniform(30, 60), CARD * rng.uniform(0.2, 0.34), -side * rng.uniform(5, 30), 6)
        stroke(card, twig, 7, wood)
        ends.append((twig[-1], tdirs[-1]))
        if rng.random() < 0.6:
            ends.append((twig[len(twig) // 2], tdirs[len(twig) // 2] + side * 30))
    rng.shuffle(ends)
    for n_i, (p, d) in enumerate(ends):
        for _ in range(3):
            k = 0.7 + 0.35 * n_i / float(len(ends)) + rng.uniform(-0.05, 0.05)
            place(card, rng.choice(tufts), p, d + rng.uniform(-55, 55), CARD * rng.uniform(0.2, 0.3), k, (1.0, 1.0, 1.0), rng.random() < 0.5)
    return card


def frond_fan(rng, fronds, wood=(84, 70, 48, 255), count=5):
    card = Image.new("RGBA", (CARD, CARD), (0, 0, 0, 0))
    main, mdirs = curve((CARD / 2, CARD - 4), rng.uniform(-5, 5), CARD * 0.45, rng.uniform(-10, 10), 8)
    stroke(card, main, 9, wood)
    angles = [(-70 + 140 * (i + rng.uniform(-0.3, 0.3)) / (count - 1)) for i in range(count)]
    rng.shuffle(angles)
    for n_i, ang in enumerate(angles):
        p = main[rng.randint(len(main) // 2, len(main) - 1)]
        k = 0.7 + 0.35 * n_i / float(count)
        place(card, rng.choice(fronds), p, ang, CARD * rng.uniform(0.44, 0.56), k, (1.0, 1.0, 1.0), rng.random() < 0.5)
    return card


def atlas(cards):
    sheet = Image.new("RGBA", (CARD * 2, CARD * 2), (0, 0, 0, 0))
    for i, c in enumerate(cards[:4]):
        sheet.paste(c, ((i % 2) * CARD, (i // 2) * CARD))
    return sheet


def bleed(img, rounds=6):
    """Spreads leaf colour into the see-through surround, so edges do not go dark when blurred."""
    rgb = np.asarray(img.convert("RGB")).astype(np.float32)
    a = np.asarray(img.split()[3]).astype(np.float32) / 255.0
    known = a > 0.3
    col = rgb * known[..., None]
    wsum = known.astype(np.float32)
    for _ in range(rounds):
        ci = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(6))
        wi = Image.fromarray((wsum * 255).astype(np.uint8)).filter(ImageFilter.BoxBlur(6))
        c2 = np.asarray(ci).astype(np.float32)
        w2 = np.asarray(wi).astype(np.float32) / 255.0
        fill = c2 / np.maximum(w2[..., None], 1e-3)
        newly = (~known) & (w2 > 0.01)
        col[newly] = fill[newly]
        wsum = np.maximum(wsum, (w2 > 0.01).astype(np.float32))
        known = known | newly
    mean = rgb[a > 0.5].mean(axis=0) if (a > 0.5).any() else np.array([60, 80, 40])
    col[~known] = mean
    out = Image.fromarray(np.clip(col, 0, 255).astype(np.uint8)).convert("RGBA")
    out.putalpha(img.split()[3])
    return out


SPECIES = [
    # name, asset, colour map, alpha map, area to read (x0, y0, x1, y1), smallest and largest piece, how to build
    ("fir", "fir_tree_01", "twig_diff", "twig_alpha", (0.16, 0.0, 1.0, 0.84), 0.003, 0.2, "conifer"),
    ("pine", "pine_tree_01", "twig_diff", "twig_alpha", (0.0, 0.0, 0.235, 0.46), 0.003, 0.2, "tuft"),
    ("broadleaf", "island_tree_02", "leaves_diff", "leaves_alpha", (0.0, 0.0, 1.0, 1.0), 0.004, 0.2, "leafy"),
    ("acacia", "jacaranda_tree", "leaves_diff", "leaves_alpha", (0.0, 0.0, 1.0, 1.0), 0.01, 0.5, "frond"),
    ("willow", "shrub_02", "Diffuse", "Alpha", (0.22, 0.0, 1.0, 1.0), 0.002, 0.2, "leafy_long"),
    ("bush", "searsia_lucida", "Diffuse", "Alpha", (0.0, 0.0, 0.62, 0.52), 0.002, 0.2, "leafy_small"),
]


BARK = [("pine_bark", "bark_conifer"), ("bark_brown_02", "bark_broadleaf"), ("bark_willow", "bark_dry")]


def build_bark(src, save, write_import, import_2d):
    for asset, name in BARK:
        for kind, out in (("Diffuse", "albedo"), ("nor_gl", "normal")):
            img = Image.open(os.path.join(src, "%s__%s.jpg" % (asset, kind))).convert("RGB")
            rel = "assets/foliage/%s_%s.jpg" % (name, out)
            save(img, rel)
            write_import(rel, import_2d, normal=1 if out == "normal" else 0)
    # Import settings for the far-away tree pictures, which the game bakes itself
    # (tools/bake_impostors.gd).
    for kind in ("fir", "broadleaf", "pine", "acacia"):
        for out in ("albedo", "normal"):
            rel = "assets/foliage/impostor_%s_%s.png" % (kind, out)
            if os.path.exists(os.path.join(os.path.dirname(os.path.dirname(src)), "..", rel)) or True:
                write_import(rel, import_2d, normal=0, fix_alpha="true" if out == "albedo" else "false")


def build(root, src, save, write_import, import_2d, debug_dir=None):
    build_bark(src, save, write_import, import_2d)
    for name, asset, colour, alpha, roi, lo, hi, kind in SPECIES:
        rgb, a = load(src, asset, colour, alpha)
        parts = sprites(rgb, a, roi, lo, hi, green_only=(name == "pine"), open_px=(4 if name == "willow" else 0))
        if not parts:
            print("   no pieces found for", name)
            continue
        rng = random.Random(hash(name) & 0xffff if False else sum(ord(c) for c in name))
        cards = []
        for i in range(4):
            if kind == "conifer":
                cards.append(conifer_bough(rng, parts, droop=4.0 * i))
            elif kind == "tuft":
                cards.append(tuft_branch(rng, parts))
            elif kind == "frond":
                cards.append(frond_fan(rng, parts, count=4 + i))
            elif kind == "leafy_long":
                cards.append(leafy_branch(rng, parts, leaf_len=(190, 270), count=70))
            elif kind == "leafy_small":
                cards.append(leafy_branch(rng, parts, leaf_len=(85, 125), count=150))
            else:
                cards.append(leafy_branch(rng, parts))
        sheet = bleed(atlas(cards))
        rel = "assets/foliage/%s_branches.png" % name
        save(sheet, rel)
        write_import(rel, import_2d, normal=0, fix_alpha="false")
        print("   %s: %d pieces -> %s" % (name, len(parts), rel))
        if debug_dir:
            prev = Image.new("RGB", sheet.size, (150, 40, 150))
            prev.paste(sheet, (0, 0), sheet)
            prev.resize((700, 700)).save(os.path.join(debug_dir, "foliage_%s.jpg" % name), quality=85)
