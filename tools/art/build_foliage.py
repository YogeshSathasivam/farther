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


TAU = math.pi * 2.0


def load(src, asset, colour, alpha):
    def find(name):
        for ext in ("png", "jpg"):
            p = os.path.join(src, "%s__%s.%s" % (asset, name, ext))
            if os.path.exists(p):
                return Image.open(p)
        raise FileNotFoundError("%s %s: run tools/art/fetch_assets.py first" % (asset, name))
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
    # Scraps of black background and dead brown leaves are not wanted.
    c = np.asarray(rgb).astype(np.int16)
    alpha = Image.fromarray(np.where(c.max(-1) > 26, np.asarray(alpha), 0).astype(np.uint8))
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


class Leaf:
    """One scanned leaf or twig, kept ready at many sizes and angles. Beside its
    colour it carries which way each part of it faces, folded along the middle
    the way a leaf is, so that a painted branch still catches the light leaf by leaf."""

    ANGLES = 48

    def __init__(self, piece, fold=0.45):
        self.piece = piece
        self.fold = fold
        self.cache = {}

    def at(self, length, angle_deg, flip):
        size = max(int(round(length / 4.0)) * 4, 6)
        turn = int(round(angle_deg / 360.0 * self.ANGLES)) % self.ANGLES
        key = (size, turn, flip)
        if key in self.cache:
            return self.cache[key]
        w = max(int(round(self.piece.size[0] * size / float(self.piece.size[1]))), 2)
        p = self.piece.resize((w, size), Image.LANCZOS)
        if flip:
            p = p.transpose(Image.FLIP_LEFT_RIGHT)
        # The direction picture, in the leaf's own frame: x to the right, y up.
        gx = np.linspace(-1.0, 1.0, w)[None, :].repeat(size, 0)
        gy = np.linspace(1.0, -1.0, size)[:, None].repeat(w, 1)
        face = np.stack([np.sign(gx) * self.fold * (0.4 + 0.6 * np.abs(gx)), gy * 0.3], -1)
        facei = Image.fromarray(np.clip(np.concatenate([face * 0.5 + 0.5, np.zeros(face.shape[:2] + (1,))], -1) * 255, 0, 255).astype(np.uint8))
        ang = 360.0 * turn / self.ANGLES
        reach = int(math.ceil(math.hypot(w / 2.0, size))) + 2
        big = Image.new("RGBA", (reach * 2, reach * 2), (0, 0, 0, 0))
        big.paste(p, (reach - w // 2, reach - size))
        bigf = Image.new("RGB", (reach * 2, reach * 2), (127, 127, 0))
        bigf.paste(facei, (reach - w // 2, reach - size))
        big = np.asarray(big.convert("RGBa").rotate(-ang, resample=Image.BICUBIC).convert("RGBA")).astype(np.float32) / 255.0
        f = np.asarray(bigf.rotate(-ang, resample=Image.BILINEAR, fillcolor=(127, 127, 0))).astype(np.float32)[..., :2] / 127.5 - 1.0
        c, sn = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        turned = np.stack([f[..., 0] * c + f[..., 1] * sn, -f[..., 0] * sn + f[..., 1] * c], -1)
        self.cache[key] = (big[..., :3], big[..., 3:4], turned, reach)
        return self.cache[key]


class Card:
    """A branch being painted: colour, cover, which way it faces, and how much light reaches it."""

    def __init__(self):
        self.rgb = np.zeros((CARD, CARD, 3), np.float32)
        self.a = np.zeros((CARD, CARD, 1), np.float32)
        self.face = np.zeros((CARD, CARD, 2), np.float32)
        self.light = np.ones((CARD, CARD, 1), np.float32)

    def stamp(self, leaf, base, angle, length, light, tint=(1.0, 1.0, 1.0), tilt=(0.0, 0.0), flip=False):
        rgb, a, face, r = leaf.at(length, angle, flip)
        x0, y0 = int(base[0]) - r, int(base[1]) - r
        sx, sy = max(-x0, 0), max(-y0, 0)
        ex, ey = min(CARD - x0, r * 2), min(CARD - y0, r * 2)
        if ex <= sx or ey <= sy:
            return
        src = (slice(sy, ey), slice(sx, ex))
        dst = (slice(y0 + sy, y0 + ey), slice(x0 + sx, x0 + ex))
        cover = a[src]
        # What lies underneath is shaded a little around the leaf on top.
        self.light[dst] *= 1.0 - 0.22 * cover
        self.rgb[dst] = self.rgb[dst] * (1.0 - cover) + rgb[src] * np.array(tint, np.float32) * cover
        self.face[dst] = self.face[dst] * (1.0 - cover) + (face[src] + np.array(tilt, np.float32)) * cover
        self.light[dst] = self.light[dst] * (1.0 - cover) + light * cover
        self.a[dst] = self.a[dst] + cover * (1.0 - self.a[dst])

    def wood(self, pts, width, colour, light=0.8):
        """A tapering twig, drawn at twice the size so its edges are smooth."""
        lay = Image.new("L", (CARD * 2, CARD * 2), 0)
        d = ImageDraw.Draw(lay)
        for i in range(len(pts) - 1):
            t = i / max(len(pts) - 1, 1)
            w = max(2, int(round(2.0 * width * (1.0 - 0.7 * t))))
            p, q = (pts[i][0] * 2, pts[i][1] * 2), (pts[i + 1][0] * 2, pts[i + 1][1] * 2)
            d.line([p, q], fill=255, width=w)
            d.ellipse([p[0] - w / 2, p[1] - w / 2, p[0] + w / 2, p[1] + w / 2], fill=255)
        cover = np.asarray(lay.resize((CARD, CARD), Image.BOX)).astype(np.float32)[..., None] / 255.0
        self.rgb = self.rgb * (1.0 - cover) + np.array(colour, np.float32) / 255.0 * cover
        self.face *= 1.0 - cover
        self.light = self.light * (1.0 - cover) + light * cover
        self.a = self.a + cover * (1.0 - self.a)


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


def tilt_of(rng, amount):
    return (rng.gauss(0.0, amount), rng.gauss(0.05, amount))


def leafy_branch(rng, leaves, wood=(84, 70, 54), leaf_len=(40, 62), density=1.0, spread=1.0, warm=0.12):
    """Main stem, side twigs, twigs off those, and leaves in pairs along them all."""
    card = Card()
    stems = []
    main, mdirs = curve((CARD / 2, CARD - 6), rng.uniform(-6, 6), CARD * 0.8, rng.uniform(-16, 16), 18)
    stems.append((main, mdirs, 8.0, 0.0))
    for i in range(3, len(main) - 1):
        t = i / float(len(main) - 1)
        for side in ((-1, 1) if rng.random() < 0.55 else (rng.choice((-1, 1)),)):
            reach = CARD * rng.uniform(0.2, 0.42) * (1.12 - t * 0.62) * spread
            twig, tdirs = curve(main[i], mdirs[i] + side * rng.uniform(34, 68), reach, side * rng.uniform(-30, 8), 9)
            stems.append((twig, tdirs, 4.0, 0.35))
            for j in range(3, len(twig) - 1, 2):
                if rng.random() < 0.7:
                    s2 = rng.choice((-1, 1))
                    sub, sdirs = curve(twig[j], tdirs[j] + s2 * rng.uniform(30, 60), reach * rng.uniform(0.25, 0.45), s2 * rng.uniform(-20, 10), 5)
                    stems.append((sub, sdirs, 2.0, 0.7))
    for pts, _, width, _ in stems:
        card.wood(pts, width, wood)
    spots = []
    for pts, dirs, _, level in stems:
        for j in range(1, len(pts)):
            along = j / float(len(pts) - 1)
            if level == 0.0 and along < 0.25:
                continue
            for _ in range(2):
                spots.append((pts[j], dirs[j], along))
        for _ in range(3):
            spots.append((pts[-1], dirs[-1], 1.0))
    rng.shuffle(spots)
    spots = spots[:int(len(spots) * density)] if density < 1.0 else spots + [rng.choice(spots) for _ in range(int(len(spots) * (density - 1.0)))]
    n = float(len(spots))
    for k, (p, d, along) in enumerate(spots):
        side = rng.choice((-1, 1))
        ang = d + side * rng.uniform(15, 80) * (1.0 - 0.55 * along)
        depth = k / n
        at = (p[0] + rng.uniform(-7, 7), p[1] + rng.uniform(-7, 7))
        glow = rng.uniform(-1.0, 1.0)
        bright = 0.86 + 0.24 * depth + rng.uniform(-0.09, 0.09)
        tint = (bright * (1.0 + warm * glow), bright * (1.0 + 0.04 * glow), bright * (1.0 - warm * 0.6 * glow))
        card.stamp(rng.choice(leaves), at, ang, rng.uniform(*leaf_len) * (1.05 - 0.2 * along), 0.5 + 0.5 * depth, tint, tilt_of(rng, 0.32), rng.random() < 0.5)
    return card


def conifer_bough(rng, twigs, wood=(74, 58, 44), hang=0.0):
    """A flat bough: side shoots shortening towards the tip, each carrying small sprays of needles."""
    card = Card()
    main, mdirs = curve((CARD / 2, CARD - 4), rng.uniform(-3, 3), CARD * 0.9, rng.uniform(-8, 8), 17)
    shoots = [(main, mdirs, 9.0)]
    for i in range(1, len(main) - 1):
        t = i / float(len(main) - 1)
        for side in (-1, 1):
            if rng.random() < 0.08:
                continue
            reach = CARD * (0.5 * (1.0 - t) ** 0.9 * min(1.0, 0.6 + t * 3.0) + 0.05) * rng.uniform(0.7, 1.08)
            pts, dirs = curve(main[i], mdirs[i] + side * (rng.uniform(56, 72) - 20 * t + hang), reach, -side * rng.uniform(4, 22), max(int(reach / 40), 3))
            shoots.append((pts, dirs, 3.0))
    for pts, _, width in shoots:
        card.wood(pts, width, wood)
    items = []
    for pts, dirs, _ in shoots:
        n = len(pts)
        for j in range(1, n):
            along = j / float(n - 1)
            for side in (-1, 1):
                items.append((pts[j], dirs[j] + side * rng.uniform(18, 34), along))
        items.append((pts[-1], dirs[-1], 1.0))
    rng.shuffle(items)
    for k, (p, ang, along) in enumerate(items):
        depth = k / float(len(items))
        bright = 0.84 + 0.2 * depth + 0.12 * along + rng.uniform(-0.06, 0.06)
        # New growth at the tips is lighter and yellower.
        tint = (bright * (0.96 + 0.16 * along), bright * (1.0 + 0.05 * along), bright * 0.96)
        card.stamp(rng.choice(twigs), p, ang, rng.uniform(62, 92) * (1.0 - 0.2 * along), 0.45 + 0.55 * depth, tint, tilt_of(rng, 0.25), rng.random() < 0.5)
    return card


def tuft_branch(rng, tufts, wood=(98, 76, 58)):
    """Forking twigs, each ending in a round tuft of long needles, as on a pine."""
    card = Card()
    main, mdirs = curve((CARD / 2, CARD - 4), rng.uniform(-8, 8), CARD * 0.7, rng.uniform(-18, 18), 14)
    stems = [(main, mdirs, 11.0)]
    ends = [(main[-1], mdirs[-1])]
    for i in range(3, len(main)):
        side = -1 if i % 2 else 1
        reach = CARD * rng.uniform(0.22, 0.42) * (1.1 - 0.5 * i / len(main))
        twig, tdirs = curve(main[i], mdirs[i] + side * rng.uniform(36, 66), reach, -side * rng.uniform(5, 40), 8)
        stems.append((twig, tdirs, 5.0))
        ends.append((twig[-1], tdirs[-1]))
        for j in (3, 5, 6):
            s2 = rng.choice((-1, 1))
            sub, sdirs = curve(twig[j], tdirs[j] + s2 * rng.uniform(25, 55), reach * rng.uniform(0.2, 0.36), 0.0, 4)
            stems.append((sub, sdirs, 3.0))
            ends.append((sub[-1], sdirs[-1]))
    for pts, _, width in stems:
        card.wood(pts, width, wood)
    rng.shuffle(ends)
    for k, (p, d) in enumerate(ends):
        depth = k / float(len(ends))
        lean = tilt_of(rng, 0.3)
        for m in range(9):
            ang = d + rng.uniform(-95, 95)
            out = math.radians(ang)
            bright = 0.82 + 0.2 * depth + 0.03 * m + rng.uniform(-0.06, 0.06)
            card.stamp(rng.choice(tufts), p, ang, rng.uniform(105, 150), 0.5 + 0.4 * depth + 0.012 * m, (bright * 0.88, bright * 1.04, bright * 0.78),
                (lean[0] + 0.35 * math.sin(out), lean[1] + 0.35 * math.cos(out)), rng.random() < 0.5)
    return card


def frond_fan(rng, fronds, wood=(112, 94, 70)):
    """Fine twigs carrying feathery fronds, for acacias."""
    card = Card()
    main, mdirs = curve((CARD / 2, CARD - 4), rng.uniform(-5, 5), CARD * 0.72, rng.uniform(-14, 14), 14)
    stems = [(main, mdirs, 8.0)]
    spots = [(main[-1], mdirs[-1])]
    for i in range(3, len(main)):
        for side in (-1, 1):
            if rng.random() < 0.25:
                continue
            twig, tdirs = curve(main[i], mdirs[i] + side * rng.uniform(40, 72), CARD * rng.uniform(0.2, 0.42) * (1.1 - 0.4 * i / len(main)), side * rng.uniform(-25, 10), 7)
            stems.append((twig, tdirs, 3.0))
            for j in range(2, len(twig)):
                spots += [(twig[j], tdirs[j])] * 2
    for pts, _, width in stems:
        card.wood(pts, width, wood)
    rng.shuffle(spots)
    for k, (p, d) in enumerate(spots):
        depth = k / float(len(spots))
        bright = 0.86 + 0.22 * depth + rng.uniform(-0.08, 0.08)
        card.stamp(rng.choice(fronds), p, d + rng.uniform(-75, 75), rng.uniform(120, 185), 0.5 + 0.5 * depth, (bright * rng.uniform(0.95, 1.1), bright, bright * 0.95), tilt_of(rng, 0.3), rng.random() < 0.5)
    return card


def atlas(cards):
    """Two sheets of four branches: colour with cover, and direction (red, green) with light (blue)."""
    colour = Image.new("RGBA", (CARD * 2, CARD * 2), (0, 0, 0, 0))
    detail = Image.new("RGB", (CARD * 2, CARD * 2), (128, 128, 255))
    for i, c in enumerate(cards[:4]):
        at = ((i % 2) * CARD, (i // 2) * CARD)
        colour.paste(Image.fromarray((np.clip(np.concatenate([c.rgb, c.a], -1), 0, 1) * 255).astype(np.uint8), "RGBA"), at)
        f = np.clip(c.face, -0.95, 0.95) * 0.5 + 0.5
        detail.paste(Image.fromarray((np.clip(np.concatenate([f, c.light], -1), 0, 1) * 255).astype(np.uint8), "RGB"), at)
    return colour, detail


def bleed(img, known, rounds=9):
    """Spreads colour into the empty surround, so edges do not go dark when blurred."""
    col = np.asarray(img.convert("RGB")).astype(np.float32) * known[..., None]
    w = known.astype(np.float32)
    full = col.copy()
    have = known.copy()
    step = 1
    for _ in range(rounds):
        acc, wa = np.zeros_like(col), np.zeros_like(w)
        for dy, dx in ((-step, 0), (step, 0), (0, -step), (0, step), (-step, -step), (step, step), (-step, step), (step, -step)):
            acc += np.roll(col, (dy, dx), (0, 1))
            wa += np.roll(w, (dy, dx), (0, 1))
        fresh = (~have) & (wa > 0)
        full[fresh] = acc[fresh] / wa[fresh][..., None]
        have |= fresh
        col, w = full * have[..., None], have.astype(np.float32)
        step = min(step * 2, 32)
    full[~have] = full[known].mean(axis=0)
    return Image.fromarray(np.clip(full, 0, 255).astype(np.uint8))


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
    # (tools/art/bake_impostors.gd).
    for kind in ("fir", "broadleaf", "pine", "acacia"):
        for out in ("albedo", "normal"):
            rel = "assets/foliage/impostor_%s_%s.png" % (kind, out)
            if os.path.exists(os.path.join(os.path.dirname(os.path.dirname(src)), "..", rel)) or True:
                write_import(rel, import_2d, normal=0, fix_alpha="true" if out == "albedo" else "false")


def build_grass(save, write_import, import_2d):
    """Four pictures of low growth side by side: fine meadow grass, tall grass with
    seed heads (also used for corn), broad-leaved weeds, and flowers.
    Red is how bright each spot is; green marks what is not green (heads, petals),
    and blue which colour that is. The game gives the grass its colour."""
    SIZE, SS = 512, 2
    rng = random.Random(77)
    sheet = Image.new("RGBA", (SIZE * 4, SIZE), (110, 0, 0, 0))

    def blade(d, x, h, lean, w, light):
        pts = []
        for i in range(9):
            t = i / 8.0
            pts.append((x + lean * t * t, S - h * (t - 0.12 * t * t * abs(lean) / S)))
        for i in range(8):
            t = i / 8.0
            hw0, hw1 = w * (1 - t) ** 0.7 * 0.5 + 0.6, w * (1 - (i + 1) / 8.0) ** 0.7 * 0.5 + 0.4
            (x0, y0), (x1, y1) = pts[i], pts[i + 1]
            lo = light * (0.62 + 0.42 * t)
            for side, k in ((-1, 0.86), (1, 1.08)):
                v = int(max(0, min(255, 150 * lo * k)))
                d.polygon([(x0, y0), (x0 + side * hw0, y0), (x1 + side * hw1, y1), (x1, y1)], fill=(v, 0, 0, 255))
        return pts

    S = SIZE * SS
    for cell in range(4):
        im = Image.new("RGBA", (S, S), (110, 0, 0, 0))
        d = ImageDraw.Draw(im)
        count = [70, 44, 26, 40][cell]
        for k in range(count):
            depth = k / float(count)
            x = S * (0.5 + 0.44 * max(-1.0, min(1.0, rng.gauss(0, 0.5))))
            h = S * rng.uniform(0.35, 0.95) * (1.0 - 0.45 * abs(x / S - 0.5) * 2) * (0.75 if cell >= 2 else 1.0)
            lean = rng.gauss(0, 0.11) * S + (x - S / 2) * 0.18
            blade(d, x, h, lean, rng.uniform(7, 14) * SS * (0.75 if cell == 1 else 1.0), 0.72 + 0.4 * depth + rng.uniform(-0.1, 0.1))
        if cell == 1:
            for k in range(17):
                x = S * rng.uniform(0.15, 0.85)
                h = S * rng.uniform(0.62, 0.93)
                pts = blade(d, x, h, rng.gauss(0, 0.08) * S, 3.4 * SS, 1.0)
                hx, hy = pts[-1]
                for g in range(13):
                    t = g / 12.0
                    w = 3.6 * SS * math.sin(math.pi * (0.18 + 0.78 * t))
                    for side in (-1, 1):
                        cx, cy = hx + side * w * 0.6, hy + (t - 0.35) * 46 * SS
                        d.ellipse([cx - w * 0.6, cy - 4 * SS, cx + w * 0.6, cy + 4 * SS], fill=(int(120 + 60 * rng.random()), 255, 60, 255))
        if cell == 2:
            for k in range(34):
                x, y = S * rng.uniform(0.12, 0.88), S * rng.uniform(0.45, 0.95)
                a, l, w = rng.gauss(0, 0.8), rng.uniform(40, 80) * SS, rng.uniform(13, 24) * SS
                dx, dy = math.sin(a), -math.cos(a)
                d.line([(S / 2 + (x - S / 2) * 0.6, S), (x, y)], fill=(95, 0, 0, 255), width=2 * SS)
                lo = rng.uniform(0.75, 1.2)
                for side, kk in ((-1, 0.88), (1, 1.08)):
                    poly = [(x, y)]
                    for i in range(1, 9):
                        t = i / 8.0
                        b = math.sin(math.pi * t ** 0.8) * w * 0.5 * side * (1.0 + 0.16 * (i % 2))
                        poly.append((x + dx * l * t - dy * b, y + dy * l * t + dx * b))
                    d.polygon(poly, fill=(int(min(255, 135 * lo * kk)), 0, 0, 255))
        if cell == 3:
            for k in range(13):
                x, h = S * rng.uniform(0.12, 0.88), S * rng.uniform(0.45, 0.9)
                pts = blade(d, x, h, rng.gauss(0, 0.05) * S, 3 * SS, 0.9)
                cx, cy = pts[-1]
                kind = rng.choice((10, 10, 120, 250))
                r = rng.uniform(13, 20) * SS
                for a in range(11):
                    aa = TAU * a / 11 + rng.random() * 0.2
                    ex, ey = cx + math.cos(aa) * r * 0.62, cy + math.sin(aa) * r * 0.4
                    d.ellipse([ex - r * 0.34, ey - r * 0.24, ex + r * 0.34, ey + r * 0.24], fill=(rng.randint(185, 245), 255, kind, 255))
                d.ellipse([cx - r * 0.26, cy - r * 0.2, cx + r * 0.26, cy + r * 0.2], fill=(200, 255, 120, 255))
        im = im.resize((SIZE, SIZE), Image.LANCZOS)
        a = np.asarray(im)
        flat = bleed(im, a[..., 3] > 90, 6).convert("RGBA")
        flat.putalpha(im.split()[3])
        sheet.paste(flat, (cell * SIZE, 0))
    rel = "assets/foliage/grass_cards.png"
    save(sheet, rel)
    write_import(rel, import_2d.replace("mipmaps/limit=-1", "mipmaps/limit=-1\nmipmaps/preserve_alpha_test_coverage=true\nmipmaps/alpha_test_threshold=0.4"), normal=0, fix_alpha="false")


def build(root, src, save, write_import, import_2d, debug_dir=None):
    build_bark(src, save, write_import, import_2d)
    build_grass(save, write_import, import_2d)
    # Leaves keep their share of the picture when it is drawn small, so distant crowns do not thin out.
    leaf_import = import_2d.replace("mipmaps/limit=-1", "mipmaps/limit=-1\nmipmaps/preserve_alpha_test_coverage=true\nmipmaps/alpha_test_threshold=0.4")
    for name, asset, colour, alpha, roi, lo, hi, kind in SPECIES:
        rgb, a = load(src, asset, colour, alpha)
        parts = sprites(rgb, a, roi, lo, hi, green_only=(name == "pine"), open_px=(4 if name in ("willow", "broadleaf") else 0))
        if kind.startswith("leafy"):
            def green(p):
                v = np.asarray(p).astype(np.float32)
                m = v[v[..., 3] > 128]
                return m[:, 1].mean() - m[:, 0].mean()
            parts = [p for p in parts if green(p) > -4.0] or parts
        if not parts:
            print("   no pieces found for", name)
            continue
        rng = random.Random(sum(ord(c) for c in name))
        leaves = [Leaf(p, 0.2 if kind in ("conifer", "tuft", "frond") else 0.45) for p in parts]
        cards = []
        for i in range(4):
            if kind == "conifer":
                cards.append(conifer_bough(rng, leaves, hang=3.0 * i))
            elif kind == "tuft":
                cards.append(tuft_branch(rng, leaves))
            elif kind == "frond":
                cards.append(frond_fan(rng, leaves))
            elif kind == "leafy_long":
                cards.append(leafy_branch(rng, leaves, leaf_len=(74, 108), density=0.9, spread=1.2, warm=0.06))
            elif kind == "leafy_small":
                cards.append(leafy_branch(rng, leaves, leaf_len=(36, 58), density=1.2, spread=1.3))
            else:
                cards.append(leafy_branch(rng, leaves, leaf_len=(40, 66), density=1.15, spread=1.3))
        sheet, detail = atlas(cards)
        known = np.asarray(sheet.split()[3]) > 90
        cover = sheet.split()[3]
        sheet = bleed(sheet, known).convert("RGBA")
        sheet.putalpha(cover)
        detail = bleed(detail, known)
        rel = "assets/foliage/%s_branches.png" % name
        save(sheet, rel)
        write_import(rel, leaf_import, normal=0, fix_alpha="false")
        rel2 = "assets/foliage/%s_detail.png" % name
        save(detail, rel2)
        write_import(rel2, import_2d.replace("high_quality=false", "high_quality=true"), normal=0, fix_alpha="false")
        print("   %s: %d pieces, %d%% covered -> %s" % (name, len(parts), int(known.mean() * 100), rel))
        if debug_dir:
            prev = Image.new("RGB", sheet.size, (150, 170, 200))
            prev.paste(sheet, (0, 0), sheet)
            both = Image.new("RGB", (1400, 700))
            both.paste(prev.resize((700, 700), Image.LANCZOS), (0, 0))
            both.paste(detail.resize((700, 700), Image.LANCZOS), (700, 0))
            both.save(os.path.join(debug_dir, "foliage_%s.jpg" % name), quality=85)
