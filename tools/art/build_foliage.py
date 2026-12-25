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


def drawn_leaf(rng, w, h, base, rib=None, power=1.0, waist=0.45):
    """A single long leaf or leaflet, painted: darker towards one edge, a pale rib down the middle."""
    y = np.linspace(1.0, 0.0, h)[:, None].repeat(w, 1)
    x = np.linspace(-1.0, 1.0, w)[None, :].repeat(h, 0)
    t = np.clip(np.where(y < waist, y / waist, (1.0 - y) / (1.0 - waist)), 0.0, 1.0)
    half = np.sin(t * math.pi * 0.5) ** power * 0.92 + 0.02
    a = np.clip((half - np.abs(x)) * w * 0.5, 0.0, 1.0)
    shade = 0.86 + 0.16 * np.sign(x) * np.clip(np.abs(x) * 3.0, 0.0, 1.0) + 0.1 * (y - 0.5)
    rgb = np.array(base, np.float32)[None, None, :] * shade[..., None]
    if rib is not None:
        r = np.clip(1.0 - np.abs(x) * w * 0.5 / max(w * 0.045, 1.0), 0.0, 1.0)[..., None]
        rgb = rgb * (1.0 - r) + np.array(rib, np.float32) * r
    return Image.fromarray(np.clip(np.concatenate([rgb, a[..., None] * 255.0], -1), 0, 255).astype(np.uint8), "RGBA")


def cypress_spray(rng, twigs, wood=(70, 54, 42)):
    """Tight upright plumes of scaly green, as on a cypress."""
    card = Card()
    items = []
    for i in range(9):
        x = CARD * (0.5 + 0.055 * (i - 4) + rng.uniform(-0.02, 0.02))
        tall = CARD * (0.9 - 0.055 * abs(i - 4) ** 1.3) * rng.uniform(0.86, 1.04)
        pts, dirs = curve((CARD / 2 + (x - CARD / 2) * 0.3, CARD - 4), (x - CARD / 2) / CARD * 75.0, tall, -(x - CARD / 2) / CARD * 60.0, 16)
        card.wood(pts, 4.0, wood)
        for j in range(1, len(pts)):
            along = j / float(len(pts) - 1)
            for side in (-1, 1):
                items.append((pts[j], dirs[j] + side * rng.uniform(8, 30), along))
    rng.shuffle(items)
    for k, (p, ang, along) in enumerate(items):
        depth = k / float(len(items))
        bright = 0.74 + 0.26 * depth + 0.08 * along + rng.uniform(-0.07, 0.07)
        card.stamp(rng.choice(twigs), p, ang, rng.uniform(58, 100) * (1.0 - 0.25 * along), 0.35 + 0.65 * depth, (bright * 0.92, bright, bright * 0.9), tilt_of(rng, 0.3), rng.random() < 0.5)
    return card


def palm_frond(rng, leaflets, wood=(150, 128, 78), feather=1.0):
    """One long frond: a stout rib with narrow leaflets hanging from both sides."""
    card = Card()
    pts, dirs = curve((CARD / 2, CARD - 3), rng.uniform(-3, 3), CARD * 0.95, rng.uniform(-9, 9), 60)
    items = []
    for i in range(6, len(pts)):
        t = i / float(len(pts) - 1)
        reach = CARD * 0.44 * math.sin(math.pi * min(0.12 + 0.86 * t, 1.0)) ** 0.7 * feather
        for side in (-1, 1):
            items.append((pts[i], dirs[i] + side * (62 - 40 * t + rng.uniform(-6, 6)), max(reach, 40) * rng.uniform(0.86, 1.06), t))
    rng.shuffle(items)
    for k, (p, ang, length, t) in enumerate(items):
        depth = k / float(len(items))
        bright = 0.82 + 0.22 * depth + rng.uniform(-0.08, 0.08)
        card.stamp(rng.choice(leaflets), p, ang, length, 0.55 + 0.45 * depth, (bright * (1.0 + 0.12 * t), bright, bright * 0.9), tilt_of(rng, 0.3), rng.random() < 0.5)
    card.wood(pts, 11.0, wood)
    return card


def fern_frond(rng, pinnae, wood=(110, 116, 58)):
    """A single fern leaf: feathery side leaves shortening to a point."""
    card = Card()
    pts, dirs = curve((CARD / 2, CARD - 3), rng.uniform(-4, 4), CARD * 0.94, rng.uniform(-14, 14), 34)
    for i in range(5, len(pts)):
        t = i / float(len(pts) - 1)
        reach = CARD * 0.42 * min(1.0, (t - 0.08) * 5.0) * (1.03 - t) ** 0.8 + 16
        for side in (-1, 1):
            bright = 0.84 + 0.22 * t + rng.uniform(-0.07, 0.07)
            card.stamp(rng.choice(pinnae), pts[i], dirs[i] + side * (74 - 26 * t + rng.uniform(-4, 4)), reach * rng.uniform(0.9, 1.05), 0.6 + 0.4 * t, (bright * 1.02, bright * 1.05, bright * 0.8), tilt_of(rng, 0.2), rng.random() < 0.5)
    card.wood(pts, 6.0, wood)
    return card


def heath_sprigs(rng, needles, flowers, wood=(86, 62, 46), share=0.6, thick=(18, 30)):
    """A low dense bush of upright sprigs with small flowers along their tops: heather, or gorse."""
    card = Card()
    items = []
    for i in range(34):
        x = CARD * (0.5 + 0.44 * max(-1.0, min(1.0, rng.gauss(0, 0.55))))
        tall = CARD * rng.uniform(0.5, 0.95) * (1.0 - 0.5 * (abs(x / CARD - 0.5) * 2) ** 2)
        pts, dirs = curve((CARD / 2 + (x - CARD / 2) * 0.55, CARD - 3), (x - CARD / 2) / CARD * 60.0 + rng.uniform(-8, 8), tall, rng.uniform(-14, 14), 20)
        card.wood(pts, 3.4, wood)
        bloom = rng.random() < share
        for j in range(2, len(pts)):
            along = j / float(len(pts) - 1)
            for _ in range(3):
                items.append((pts[j], dirs[j] + rng.choice((-1, 1)) * rng.uniform(15, 65), along, bloom and along > rng.uniform(0.45, 0.65)))
    rng.shuffle(items)
    for k, (p, ang, along, flower) in enumerate(items):
        depth = k / float(len(items))
        bright = 0.7 + 0.3 * depth + 0.12 * along + rng.uniform(-0.1, 0.1)
        card.stamp(rng.choice(flowers if flower else needles), p, ang, rng.uniform(*thick) * (1.25 if flower else 1.5), 0.35 + 0.65 * max(depth, along), (bright, bright, bright), tilt_of(rng, 0.35))
    return card


def reed_bed(rng, blades, heads):
    """Tall reeds with brown plumes or bulrush heads."""
    card = Card()
    for k in range(46):
        depth = k / 46.0
        x = CARD * (0.5 + 0.46 * max(-1.0, min(1.0, rng.gauss(0, 0.6))))
        lean = rng.gauss(0, 7) + (x - CARD / 2) / CARD * 14
        bright = 0.72 + 0.34 * depth + rng.uniform(-0.08, 0.08)
        card.stamp(rng.choice(blades), (x, CARD - 2), lean, CARD * rng.uniform(0.5, 0.93), 0.45 + 0.55 * depth, (bright, bright, bright * 0.9), tilt_of(rng, 0.2), rng.random() < 0.5)
        if k % 5 == 2:
            pts, dirs = curve((x, CARD - 2), lean, CARD * rng.uniform(0.72, 0.86), rng.uniform(-5, 5), 12)
            card.wood(pts, 4.0, (120, 116, 62))
            card.stamp(rng.choice(heads), pts[-1], dirs[-1], CARD * rng.uniform(0.09, 0.13), 0.9, (1.0, 1.0, 1.0))
    return card


def bare_branch(rng, wood=(104, 94, 84)):
    """A leafless branch: broad trees in winter, dead trees and fallen boughs. The twigs are drawn
    stouter than life, or they would vanish a few metres away."""
    card = Card()
    stems = [(curve((CARD / 2, CARD - 6), rng.uniform(-6, 6), CARD * 0.86, rng.uniform(-22, 22), 18), 15.0, 0)]
    for (pts, dirs), width, level in stems:
        card.wood(pts, width, wood, 0.75)
        if level >= 3:
            continue
        for j in range(3, len(pts) - 1, 1 if level == 0 else 2):
            if rng.random() < 0.8:
                side = rng.choice((-1, 1))
                reach = CARD * rng.uniform(0.2, 0.42) * 0.55 ** level * (1.1 - 0.5 * j / len(pts))
                stems.append((curve(pts[j], dirs[j] + side * rng.uniform(28, 62), reach, side * rng.uniform(-32, 14), 8), max(width * 0.56, 3.4), level + 1))
    return card


# What is painted from which scan. The order is the place on the sheet, and Flora refers to it by number.
SPECIES = [
    # name, asset, colour map, alpha map, area to read (x0, y0, x1, y1), smallest and largest piece
    ("fir", "fir_tree_01", "twig_diff", "twig_alpha", (0.16, 0.0, 1.0, 0.84), 0.003, 0.2),
    ("pine", "pine_tree_01", "twig_diff", "twig_alpha", (0.0, 0.0, 0.235, 0.46), 0.003, 0.2),
    ("broadleaf", "island_tree_02", "leaves_diff", "leaves_alpha", (0.0, 0.0, 1.0, 1.0), 0.004, 0.2),
    ("acacia", "jacaranda_tree", "leaves_diff", "leaves_alpha", (0.0, 0.0, 1.0, 1.0), 0.01, 0.5),
    ("willow", "shrub_02", "Diffuse", "Alpha", (0.22, 0.0, 1.0, 1.0), 0.002, 0.2),
    ("bush", "searsia_lucida", "Diffuse", "Alpha", (0.0, 0.0, 0.62, 0.52), 0.002, 0.2),
    ("birch", "island_tree_02", "leaves_diff", "leaves_alpha", (0.0, 0.0, 1.0, 1.0), 0.004, 0.2),
    ("olive", None, "", "", None, 0, 0),
    ("cypress", "fir_tree_01", "twig_diff", "twig_alpha", (0.16, 0.0, 1.0, 0.84), 0.003, 0.2),
    ("palm", None, "", "", None, 0, 0),
    ("fern", "jacaranda_tree", "leaves_diff", "leaves_alpha", (0.0, 0.0, 1.0, 1.0), 0.01, 0.5),
    ("heather", None, "", "", None, 0, 0),
    ("reed", None, "", "", None, 0, 0),
    ("bare", None, "", "", None, 0, 0),
    ("gorse", None, "", "", None, 0, 0),
]
CELL = 1024 # each kind's share of the sheet: four branches of 512
GRID = 4


def pieces(src, name, asset, colour, alpha, roi, lo, hi):
    rgb, a = load(src, asset, colour, alpha)
    parts = sprites(rgb, a, roi, lo, hi, green_only=(name == "pine"), open_px=(4 if name in ("willow", "broadleaf", "birch") else 0))
    if name in ("broadleaf", "willow", "bush", "birch"):
        def green(p):
            v = np.asarray(p).astype(np.float32)
            m = v[v[..., 3] > 128]
            return m[:, 1].mean() - m[:, 0].mean()
        parts = [p for p in parts if green(p) > -4.0] or parts
    return [Leaf(p, 0.2 if name in ("fir", "pine", "acacia", "cypress", "fern") else 0.45) for p in parts]


def paint(name, leaves, rng):
    """Four branches of one kind."""
    out = []
    for i in range(4):
        if name == "fir":
            out.append(conifer_bough(rng, leaves, hang=3.0 * i))
        elif name == "pine":
            out.append(tuft_branch(rng, leaves))
        elif name == "acacia":
            out.append(frond_fan(rng, leaves))
        elif name == "willow":
            out.append(leafy_branch(rng, leaves, leaf_len=(74, 108), density=0.9, spread=1.2, warm=0.06))
        elif name == "bush":
            out.append(leafy_branch(rng, leaves, leaf_len=(36, 58), density=1.2, spread=1.3))
        elif name == "broadleaf":
            out.append(leafy_branch(rng, leaves, leaf_len=(40, 66), density=1.15, spread=1.3))
        elif name == "birch":
            out.append(leafy_branch(rng, leaves, wood=(96, 74, 62), leaf_len=(30, 46), density=0.95, spread=1.05, warm=0.08))
        elif name == "olive":
            narrow = [Leaf(drawn_leaf(rng, 22, 120, c, (150, 158, 128)), 0.35) for c in ((104, 114, 78), (122, 130, 98), (88, 100, 62), (140, 146, 120))]
            out.append(leafy_branch(rng, narrow, wood=(120, 112, 98), leaf_len=(46, 74), density=1.0, spread=1.1, warm=0.05))
        elif name == "cypress":
            out.append(cypress_spray(rng, leaves))
        elif name == "palm":
            long = [Leaf(drawn_leaf(rng, 15, 260, c, (160, 164, 96), 0.8, 0.3), 0.3) for c in ((92, 116, 48), (78, 104, 42), (112, 128, 58))]
            out.append(palm_frond(rng, long, feather=0.9 + 0.05 * i))
        elif name == "fern":
            out.append(fern_frond(rng, leaves))
        elif name in ("heather", "gorse"):
            dark = ((58, 66, 38), (72, 78, 44), (48, 58, 34)) if name == "heather" else ((56, 78, 36), (70, 92, 42), (46, 66, 32))
            petals = ((150, 84, 138), (172, 104, 158), (130, 70, 118)) if name == "heather" else ((226, 178, 30), (240, 198, 50), (206, 152, 24))
            out.append(heath_sprigs(rng, [Leaf(drawn_leaf(rng, 9, 36, c), 0.3) for c in dark], [Leaf(drawn_leaf(rng, 20, 28, c), 0.3) for c in petals],
                share=(0.75 if name == "heather" else 0.5), thick=((16, 26) if name == "heather" else (22, 36))))
        elif name == "reed":
            blades = [Leaf(drawn_leaf(rng, 14, 420, c, None, 0.6, 0.25), 0.25) for c in ((112, 124, 58), (136, 138, 72), (92, 110, 50), (150, 140, 86))]
            heads = [Leaf(drawn_leaf(rng, 26, 130, c, None, 0.35, 0.5), 0.3) for c in ((92, 62, 38), (120, 92, 66))]
            out.append(reed_bed(rng, blades, heads))
        else:
            out.append(bare_branch(rng))
    return out


def build(root, src, save, write_import, import_2d, import_array, debug_dir=None):
    build_bark(src, save, write_import, import_array)
    build_grass(save, write_import, import_2d)
    # Leaves keep their share of the picture when it is drawn small, so distant crowns do not thin out.
    leaf_import = import_2d.replace("mipmaps/limit=-1", "mipmaps/limit=-1\nmipmaps/preserve_alpha_test_coverage=true\nmipmaps/alpha_test_threshold=0.4")
    whole = Image.new("RGBA", (CELL * GRID, CELL * GRID), (60, 70, 40, 0))
    whole_detail = Image.new("RGB", (CELL * GRID, CELL * GRID), (128, 128, 255))
    for place, (name, asset, colour, alpha, roi, lo, hi) in enumerate(SPECIES):
        leaves = pieces(src, name, asset, colour, alpha, roi, lo, hi) if asset else []
        sheet, detail = atlas(paint(name, leaves, random.Random(sum(ord(c) for c in name))))
        known = np.asarray(sheet.split()[3]) > 90
        cover = sheet.split()[3]
        sheet = bleed(sheet, known).convert("RGBA").resize((CELL, CELL), Image.LANCZOS)
        cover = cover.resize((CELL, CELL), Image.LANCZOS)
        sheet.putalpha(cover)
        at = ((place % GRID) * CELL, (place // GRID) * CELL)
        whole.paste(sheet, at)
        whole_detail.paste(bleed(detail, known).resize((CELL, CELL), Image.LANCZOS), at)
        print("   %s: %d%% covered" % (name, int(known.mean() * 100)))
    # WebP: a tenth of the size of PNG, and the cover stays exact.
    for img, rel, template in ((whole, "assets/foliage/leaves.webp", leaf_import), (whole_detail, "assets/foliage/leaves_detail.webp", import_2d.replace("high_quality=false", "high_quality=true"))):
        img.save(os.path.join(root, rel), quality=92, method=6, alpha_quality=100)
        write_import(rel, template, normal=0, fix_alpha="false")
    # The far-away tree pictures, which the game bakes itself (tools/art/bake_impostors.gd).
    write_import("assets/foliage/far_albedo.webp", leaf_import, normal=0, fix_alpha="true")
    write_import("assets/foliage/far_normal.webp", import_2d, normal=0, fix_alpha="false")
    if debug_dir:
        prev = Image.new("RGB", whole.size, (150, 170, 200))
        prev.paste(whole, (0, 0), whole)
        prev.resize((2048, 2048), Image.LANCZOS).save(os.path.join(debug_dir, "leaves.jpg"), quality=88)


# Order matters: Flora refers to these by number.
BARK = ["pine_bark", "bark_brown_02", "bark_willow"]


def build_bark(src, save, write_import, import_array):
    """The kinds of bark, side by side for one layered texture."""
    sheet = Image.new("RGB", (1024 * len(BARK), 1024))
    for i, asset in enumerate(BARK):
        img = Image.open(os.path.join(src, "%s__Diffuse.jpg" % asset)).convert("RGB")
        sheet.paste(img.resize((1024, 1024), Image.LANCZOS), (i * 1024, 0))
    rel = "assets/foliage/bark.jpg"
    save(sheet, rel)
    write_import(rel, import_array, cols=len(BARK), rows=1, pack=0)


def build_grass(save, write_import, import_2d):
    """Five pictures of low growth side by side: fine meadow grass, tall grass with
    seed heads (also used for corn), broad-leaved weeds, flowers, and maize.
    Red is how bright each spot is; green marks what is not green (heads, petals),
    and blue which colour that is. The game gives the grass its colour."""
    SIZE, SS = 512, 2
    rng = random.Random(77)
    sheet = Image.new("RGBA", (SIZE * 5, SIZE), (110, 0, 0, 0))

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

    def maize(d):
        """A few stout stalks with long arching leaves, a cob in its husk half way up and a tassel on top."""
        own = random.Random(78)
        for k, at in enumerate((0.27, 0.74, 0.5)):
            x, h, light = S * at, S * own.uniform(0.86, 0.95), 0.8 + 0.12 * k
            d.polygon([(x - 7 * SS, S), (x - 3 * SS, S - h), (x + 3 * SS, S - h), (x + 7 * SS, S)], fill=(int(120 * light), 0, 0, 255))
            for n in range(9):
                t = 0.1 + 0.095 * n
                y, side = S - h * t, 1 if (n + k) % 2 else -1
                reach, rise = S * own.uniform(0.2, 0.27) * (1.0 - 0.35 * abs(t - 0.5) * 2), S * own.uniform(0.09, 0.14)
                fall, wide = S * own.uniform(0.12, 0.2), own.uniform(24, 32) * SS
                last = None
                for i in range(13):
                    u = i / 12.0
                    px, py = x + side * reach * u, y - rise * math.sin(math.pi * min(u * 0.95, 1.0)) * 1.1 + fall * u ** 3
                    w = wide * 0.5 * min(1.0, 0.45 + 2.2 * u) * (1.0 - u) ** 0.55
                    if last:
                        lx, ly, lw = last
                        lo = light * (0.8 + 0.45 * math.sin(math.pi * u))
                        d.polygon([(lx, ly - lw), (px, py - w), (px, py), (lx, ly)], fill=(int(min(255, 150 * lo)), 0, 0, 255))
                        d.polygon([(lx, ly + lw), (px, py + w), (px, py), (lx, ly)], fill=(int(min(255, 118 * lo)), 0, 0, 255))
                    last = (px, py, w)
            side, y = own.choice((-1, 1)), S - h * own.uniform(0.44, 0.52)
            for i in range(15): # the cob, wrapped in its husk but for the silk at the tip
                u = i / 14.0
                cx, cy, w = x + side * (7 + 20 * u) * SS, y - 62 * SS * u, 10 * SS * math.sin(math.pi * (0.2 + 0.72 * u)) + 1
                d.ellipse([cx - w, cy - 5 * SS, cx + w, cy + 5 * SS], fill=(int(150 + 25 * (i % 2)), 150 if u < 0.8 else 255, 60, 255))
            for i in range(9):
                a = -0.75 + 1.5 * i / 8.0
                d.line([(x, S - h + 14 * SS), (x + math.sin(a) * 40 * SS, S - h - math.cos(a) * 24 * SS + 8 * SS)], fill=(150, 255, 60, 255), width=3 * SS)

    S = SIZE * SS
    for cell in range(5):
        im = Image.new("RGBA", (S, S), (110, 0, 0, 0))
        d = ImageDraw.Draw(im)
        count = [70, 44, 26, 40, 0][cell]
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
        if cell == 4:
            maize(d)
        im = im.resize((SIZE, SIZE), Image.LANCZOS)
        a = np.asarray(im)
        flat = bleed(im, a[..., 3] > 90, 6).convert("RGBA")
        flat.putalpha(im.split()[3])
        sheet.paste(flat, (cell * SIZE, 0))
    rel = "assets/foliage/grass_cards.png"
    save(sheet, rel)
    write_import(rel, import_2d.replace("mipmaps/limit=-1", "mipmaps/limit=-1\nmipmaps/preserve_alpha_test_coverage=true\nmipmaps/alpha_test_threshold=0.4"), normal=0, fix_alpha="false")
