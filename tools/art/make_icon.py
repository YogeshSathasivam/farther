#!/usr/bin/env python3
"""Paints the game's icon: the road of the logo, an F, that rises over evening hills and runs off to the horizon.

The two roads are given below as knots. Once they have turned, their edges run dead straight to one point, as the
edges of a straight road do, and the last bit is lost in the light. Then they get a body: asphalt that
the sky shines in, kerbs that are warm where they face the sun, a side that shows their thickness, and shadows.
There is no 3D program behind it: for every pixel the script works out where on the road it is (across, along and
how wide the road is there) and lights it from that.

Every size is painted by itself. Small ones have a bigger F, thicker kerbs and less in the picture (see detail()).

    python3 tools/art/make_icon.py            writes icon.png (1024), icon.ico (Windows) and, on a Mac, icon.icns
    python3 tools/art/make_icon.py FOLDER     writes every size as a picture into FOLDER instead, to look at
Needs Pillow and numpy.
"""
import math
import os
import shutil
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import make_logo as logo

ROOT = logo.ROOT
MAC_SIZES = [16, 32, 64, 128, 256, 512, 1024]
WINDOWS_SIZES = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]
MAC_MARGIN = 100 / 1024  # Apple's grid: a plate of 824 in a picture of 1024
SUN = (73.0, 73.5, 17.5)  # across, down, radius, in hundredths of the plate

SKY = [(0, "#d93a4a"), (14, "#f4553f"), (34, "#ff8a3d"), (56, "#ffbb55"), (76, "#ffe8a6")]
# Lines of hills, far to near: height, size of the waves, how close they are, where they begin, colours from the edge down.
HILLS = [(74.5, 3.0, 0.100, 0.3, "#f3795a", "#f7a56a"), (80.0, 3.6, 0.083, 2.4, "#c4437c", "#de667c"),
         (87.0, 4.2, 0.068, 4.6, "#5a2a86", "#93408f"), (95.0, 3.4, 0.060, 0.9, "#1f1552", "#402677")]

# The two roads. near: where a road begins (across, down) and its width there; then the point where it begins to turn,
# which way it goes there and its width; then the point where it is straight again, its width there, and the point
# where its edges would meet. soft: how long it keeps its old way and how early it takes the new one.
MAIN = dict(near=(23.3, 128, 34.8), turn=(29.4, 60, 25.0), way=(0.13, -1.0), arm=(55.5, 26.0, 15.4), far=(100.5, 30.2), soft=(27.0, 19.0))
SIDE = dict(near=(26.0, 90, 17.0), turn=(30.2, 74, 17.0), way=(0.36, -1.0), arm=(51.5, 55.8, 12.0), far=(92.0, 54.6), soft=(10.0, 13.0))


def road(r):
    """The knots of a road: across, down, width, and how much it banks into the turn. Up to the turn and after it the
    edges are straight; in the turn the middle and the width go over from one to the other without a corner."""
    unit = lambda v: (v[0] / math.hypot(*v), v[1] / math.hypot(*v))
    (x0, y0, w0), (x1, y1, w1), (x2, y2, w2), far = r["near"], r["turn"], r["arm"], r["far"]
    out = [(x0 + (x1 - x0) * i / 4, y0 + (y1 - y0) * i / 4, w0 + (w1 - w0) * i / 4, 0.2 * (i / 4) ** 2) for i in range(4)]
    u, v = unit(r["way"]), unit((far[0] - x2, far[1] - y2))
    a, b = r["soft"]
    c = [(x1, y1), (x1 + u[0] * a, y1 + u[1] * a), (x2 - v[0] * b, y2 - v[1] * b), (x2, y2)]
    size = 1.15 * math.dist((x1, y1), (x2, y2))  # of the turn, for the slope of the width
    into, away = (w1 - w0) / math.dist((x0, y0), (x1, y1)) * size, -w2 / math.dist((x2, y2), far) * size
    for i in range(16):
        t = i / 16
        k = ((1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t * t, t ** 3)
        w = (2 * t ** 3 - 3 * t * t + 1) * w1 + (t ** 3 - 2 * t * t + t) * into + (3 * t * t - 2 * t ** 3) * w2 + (t ** 3 - t * t) * away
        out.append((sum(m * p[0] for m, p in zip(k, c)), sum(m * p[1] for m, p in zip(k, c)), w, 0.2 + 0.75 * math.sin(t * math.pi * 0.62)))
    for i in range(10):
        t = 0.985 * i / 9
        out.append((x2 + (far[0] - x2) * t, y2 + (far[1] - y2) * t, w2 * (1 - t), 0.90 * (1 - t) ** 1.5))
    return out


def rgb(text):
    return np.array([int(text[i:i + 2], 16) for i in (1, 3, 5)], float) / 255


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def fade(stops, at):
    places, colours = [p for p, _c in stops], np.array([rgb(c) for _p, c in stops])
    return np.stack([np.interp(at, places, colours[:, i]) for i in range(3)], -1)


def detail(size):
    """What a picture of this many pixels shows: how much wider the roads are, from which width on they fade out, the share of the road inside the kerbs,
    the size of the dashes, which hills there are, whether there is a car, and how thick the road is."""
    if size <= 20:
        return dict(fat=1.18, lost=3.0, kerb=1.0, dash=0.0, hills=(2,), car=False, deep=0.0, bigger=1.10)
    if size <= 32:
        return dict(fat=1.12, lost=3.0, kerb=0.80, dash=0.0, hills=(1, 3), car=False, deep=0.0, bigger=1.06)
    if size <= 48:
        return dict(fat=1.06, lost=3.0, kerb=0.80, dash=1.7, hills=(1, 3), car=False, deep=0.10, bigger=1.03)
    if size <= 64:
        return dict(fat=1.03, lost=3.0, kerb=0.83, dash=1.35, hills=(0, 1, 2, 3), car=False, deep=0.14, bigger=1.0)
    if size <= 128:
        return dict(fat=1.0, lost=5.4, kerb=0.855, dash=1.15, hills=(0, 1, 2, 3), car=True, deep=0.17, bigger=1.0)
    return dict(fat=1.0, lost=5.4, kerb=0.875, dash=1.0, hills=(0, 1, 2, 3), car=True, deep=0.17, bigger=1.0)


class Picture:
    """A square picture, 0 to 100 both ways, painted from the back to the front."""

    def __init__(self, n):
        self.n, self.k, self.px = n, n / 100.0, 100.0 / n
        self.x, self.y = np.meshgrid((np.arange(n) + 0.5) / self.k, (np.arange(n) + 0.5) / self.k)
        self.at = np.zeros((n, n, 3))

    def put(self, mask, colour):
        self.at = self.at * (1 - mask[..., None]) + colour * mask[..., None]

    def shade(self, mask, blur, down, dark, tint):
        """The shadow of a mask, soft by blur, thrown down and to the left."""
        m = Image.fromarray((np.clip(mask, 0, 1) * 255).astype("uint8")).filter(ImageFilter.GaussianBlur(blur * self.k))
        m, dx, dy = np.asarray(m, float) / 255, int(down * 0.3 * self.k), int(down * self.k)
        out = np.zeros_like(m)
        out[dy:, :self.n - dx] = m[:self.n - dy, dx:]
        self.at *= 1 - (out * dark)[..., None] * (1 - rgb(tint))

    def polygons(self, shape):
        m = Image.new("L", (self.n * 2, self.n * 2), 0)
        d = ImageDraw.Draw(m)
        for p in shape:
            d.polygon([(x * self.k * 2, y * self.k * 2) for x, y in p], fill=255)
        return np.asarray(m.resize((self.n, self.n), Image.BOX), float) / 255


def locate(pic, knots):
    """For every pixel its place on the road: a (across, -1 left kerb to 1 right kerb), run (along, in widths of the
    road), half (half the width), tx and ty (the way the road goes), bank, inside (is it beside it)."""
    k = np.array(logo.smooth(knots, 14))
    p, w = k[:, :2], k[:, 2]
    t = np.gradient(p, axis=0)
    t /= np.linalg.norm(t, axis=1)[:, None]
    long = np.linalg.norm(np.diff(p, axis=0), axis=1)
    run = np.concatenate([[0], np.cumsum(long / ((w[1:] + w[:-1]) / 2))])
    q = np.stack([pic.x.ravel(), pic.y.ravel()], 1)
    best = np.concatenate([np.argmin(((q[i:i + 40000, None] - p[None]) ** 2).sum(2), 1) for i in range(0, len(q), 40000)])
    b = np.clip(best, 1, len(p) - 2)
    off = q - p[b]
    ahead, beside = (off * t[b]).sum(1), off[:, 1] * t[b][:, 0] - off[:, 0] * t[b][:, 1]
    size = np.where(ahead > 0, long[b], long[b - 1])
    f = np.clip(ahead / size, -1, 1)
    j, g = np.where(f > 0, b + 1, b - 1), np.abs(f)
    mix = lambda v: (v[b] * (1 - g) + v[j] * g).reshape(pic.x.shape)
    past = ((b == 1) & (f <= -1)) | ((b == len(p) - 2) & (f >= 1))
    half = mix(w) / 2
    beside = beside.reshape(pic.x.shape)
    return dict(a=beside / half, off=np.abs(beside), run=mix(run), half=half, tx=mix(t[:, 0]), ty=mix(t[:, 1]), 
                bank=mix(k[:, 3]) if k.shape[1] > 3 else 0.0 * half, inside=~past.reshape(pic.x.shape), path=p, wide=w)


def paint_back(pic, d):
    x, y, px = pic.x, pic.y, pic.px
    sx, sy, r = SUN[0], SUN[1], SUN[2] * d["bigger"]
    pic.at = fade(SKY, y + (x - 50) * 0.05)
    away = np.hypot(x - sx, y - sy)
    pic.put(np.exp(-(np.maximum(away - r, 0) / 15) ** 1.2) * 0.6, rgb("#ffd978"))
    pic.put(step(r + px * 0.7, r - px * 0.7, away), fade([(sy - r, "#fffef6"), (sy + r * 0.6, "#ffe9a0")], y))
    if pic.n > 200:  # thin clouds, lit from below
        for cx, cy, long, thin, much in ((10, 43, 26, 1.5, 0.42), (22, 48.5, 20, 1.1, 0.34), (92, 15, 26, 1.5, 0.28), (70, 10, 22, 1.0, 0.20), (97, 47, 16, 1.0, 0.45), (4, 22, 20, 1.2, 0.22)):
            wave = cy + 0.7 * np.sin(x * 0.21 + cx) + 0.35 * np.sin(x * 0.55 + cy)
            pic.put(np.exp(-((x - cx) / long) ** 4) * np.exp(-(np.where(y > wave, y - wave, (wave - y) * 0.45) / thin) ** 2) * much, rgb("#ffe0a6"))
    for i in d["hills"]:
        high, waves, close, begin, top, foot = HILLS[i]
        edge = high + waves * (np.sin(x * close + begin) + 0.35 * np.sin(x * close * 2.7 + begin * 2))
        t = np.clip((y - edge) / 15, 0, 1)[..., None]
        lit = np.exp(-np.maximum(y - edge, 0) / 0.8) * np.exp(-((x - sx) / 42) ** 2)  # the sun along the ridge
        pic.put(step(-px * 0.7, px * 0.7, y - edge), rgb(top) * (1 - t) + rgb(foot) * t + (lit * 0.35)[..., None] * rgb("#ffb070"))


def paint_road(pic, knots, d, dark, first):
    """One road with its shadow. dark: of the shadow. first: where the first dash is."""
    x, y, px = pic.x, pic.y, pic.px
    knots = [(k[0], k[1], k[2] * d["fat"]) + tuple(k[3:]) for k in knots]
    f = locate(pic, knots)
    a, half, off = f["a"], f["half"], f["off"]
    across = np.abs(a)
    top = step(px * 0.7, -px * 0.7, off - half) * f["inside"]
    body = top.copy()
    side = np.zeros_like(top)
    for i in range(1, 15):  # the side: the same road again and again, lower and lower
        if d["deep"] == 0.0:
            break
        s = d["deep"] * i / 14
        path = [(p[0] + w * s * 0.28, p[1] + w * s) for p, w in zip(f["path"], f["wide"])]
        half_way = [w * 0.4925 for w in f["wide"]]
        side = np.maximum(side, pic.polygons([logo.along(path[j:j + 2], half_way[j:j + 2]) for j in range(0, len(path) - 1)]))
    lost = d["lost"]
    gone = step(lost * 0.35, lost, f["half"] * 2)  # the far end melts into the light
    side *= gone
    body = np.maximum(top, side) * gone
    if pic.n > 200:
        pic.shade(body, 0.8, 1.0, 0.30, "#6a1a50")
    pic.shade(body, 3.4, 4.0, dark, "#a03a50")
    sx, sy = SUN[0], SUN[1]
    pic.put(side, fade([(0, "#ff9a5a"), (45, "#a8406c"), (100, "#2a1550")], np.hypot(x - sx, y - sy)))
    # Asphalt, with the evening in it where the road turns and towards the sun.
    colour = fade([(18, "#4c4680"), (45, "#33326a"), (75, "#21225a"), (100, "#171746")], y)
    turn = step(0.35, 0.95, f["bank"]) * step(-1.1, 0.9, -a)
    colour = colour + (turn * (0.40 if pic.n > 600 else 0.25))[..., None] * rgb("#a58ee0")
    glow = step(15.0, 3.0, f["half"] * 2) * 0.42 * step(-1.0, 1.0, a) * (f["tx"] > 0.7)
    colour = colour * (1 - glow[..., None]) + rgb("#ff8f58") * glow[..., None]
    if pic.n > 600:  # the grain of the stones
        grain = np.random.default_rng(4).normal(0, 1, (pic.n, pic.n))
        colour = colour * (1 + 0.045 * grain * step(0.2, 6.0, half))[..., None]
    k = d["kerb"]
    colour = colour * (1 - 0.26 * step(0.55, k, across))[..., None]
    # Kerbs: warm where they face the sun, cool where they face the sky.
    s, dx, dy = np.sign(a), sx - x, sy - y
    face = (-f["ty"] * s * dx + f["tx"] * s * dy) / (np.hypot(dx, dy) + 1)
    warm = step(-0.5, 0.7, face)[..., None]
    kerb = rgb("#ece2f6") * (1 - warm) + rgb("#fff4dc") * warm
    soft = px / np.maximum(half, 0.5)
    m = step(k - 0.7 * soft, k + 0.7 * soft, across)[..., None] if k < 1.0 else 0.0
    colour = colour * (1 - m) + kerb * m
    if d["dash"]:
        soft = px / np.maximum(half * 2, 0.01)
        at = (f["run"] + first) % 1.04
        dash = step(-0.7 * soft, 0.7 * soft, at) * step(0.58 + 0.7 * soft, 0.58 - 0.7 * soft, at)
        dash *= step(px * 0.7, -px * 0.7, off - half * 0.088 * d["dash"]) * step(0.5, 0.9, half)
        colour = colour * (1 - dash[..., None]) + rgb("#ffc23c") * dash[..., None]
    far = (step(7.0, 2.0, f["half"] * 2) * 0.75)[..., None]
    if pic.n > 200:  # the light at the far end, on the sky behind the road
        x1, y1 = [np.interp(-lost * 0.62, -f["wide"][-120:], f["path"][-120:, i]) for i in (0, 1)]
        pic.put(np.exp(-(((x - x1) / 7.5) ** 2 + ((y - y1) / 3.6) ** 2)) * 0.62, rgb("#ffe9b0"))
    pic.put(top * gone, np.clip(colour * (1 - far) + rgb("#ffe7a8") * far, 0, 1))
    return f


def paint_car(pic, f, down):
    """A small red car in the right-hand lane, seen from above and behind, with its lamps on the road ahead."""
    i = int(np.argmin(np.abs(f["path"][:, 1] - down)))
    p, w = f["path"][i], f["wide"][i]
    t = f["path"][i + 1] - f["path"][i - 1]
    t = t / np.linalg.norm(t)
    side = np.array([-t[1], t[0]])
    c = p + side * w * 0.245
    k = w * 0.30 * (1.2 if pic.n < 400 else 1.0)  # its width
    small = 0.055  # how much narrower the front is, being farther away
    place = lambda shape: [tuple(c + side * a * (1 - small * b) * k + t * b * k) for a, b in shape]

    def pill(x0, y0, x1, y1, *r):
        """A box with round corners: front right, front left, back left, back right."""
        r, out = (r * 4)[:4], []
        for cx, cy, q, e in ((x1, y1, 0, r[0]), (x0, y1, 1, r[1]), (x0, y0, 2, r[2]), (x1, y0, 3, r[3])):
            cx, cy = cx + (-e if q in (0, 3) else e), cy + (-e if q in (0, 1) else e)
            out += [(cx + e * math.cos((q + s / 8) * math.pi / 2), cy + e * math.sin((q + s / 8) * math.pi / 2)) for s in range(9)]
        return out
    both = lambda x0, y0, x1, y1, r: [place(pill(x0, y0, x1, y1, r)), place(pill(-x1, y0, -x0, y1, r))]
    q = np.stack([pic.x - c[0], pic.y - c[1]], -1)
    ahead, beside = (q @ t) / k, (q @ side) / k
    for x in (-0.3, 0.3):  # two lamps
        far = np.maximum(ahead - 0.95, 0)
        beam = np.exp(-((beside - x) / (0.20 + 0.20 * far)) ** 2) * step(0.90, 1.15, ahead) * np.exp(-far / 1.6)
        pic.put(np.clip(beam * step(0.97, 0.88, np.abs(f["a"])) * f["inside"] * (0.60 if pic.n > 600 else 0.34), 0, 1), rgb("#ffe6a6"))
    body = pic.polygons([place(pill(-0.5, -1.02, 0.5, 1.02, 0.34, 0.34, 0.20, 0.20))])
    pic.shade(body, 0.55, 0.8, 0.75, "#0c0c30")
    glow = np.exp(-((np.abs(beside) - 0.32) / 0.20) ** 2) * np.exp(-((ahead + 1.12) / 0.20) ** 2)
    pic.put(np.clip(glow * 0.75, 0, 1), rgb("#ff3a2a"))
    pic.put(pic.polygons(both(0.44, 0.40, 0.60, 0.52, 0.05)), rgb("#c3202f"))  # mirrors
    pic.put(body, fade([(-0.5, "#ff7a52"), (-0.36, "#fb4a3c"), (0.25, "#ea2b38"), (0.5, "#a3163a")], beside))
    line = np.exp(-((np.abs(beside) - 0.27) / 0.035) ** 2) * step(0.52, 0.62, ahead) * step(0.98, 0.80, ahead)
    pic.put(line * 0.30, rgb("#7d0f2c"))  # the bonnet
    glass = fade([(-0.8, "#4a2a5e"), (0.0, "#241136"), (0.6, "#6a5a98")], ahead)
    pic.put(pic.polygons([place([(-0.41, 0.52), (-0.36, 0.60), (0.36, 0.60), (0.41, 0.52), (0.36, -0.66), (0.31, -0.72), (-0.31, -0.72), (-0.36, -0.66)])]), glass)
    roof = pic.polygons([place(pill(-0.325, -0.50, 0.325, 0.24, 0.10))])
    pic.put(roof, fade([(-0.4, "#ff9468"), (0.0, "#f8463f"), (0.4, "#d02238")], beside + ahead * 0.25))
    if pic.n > 600:  # the dark strip between and round the rear lamps
        pic.put(pic.polygons([place(pill(-0.47, -1.01, 0.47, -0.86, 0.07))]), rgb("#4d0a24"))
    pic.put(pic.polygons(both(0.15, -1.00, 0.46, -0.87, 0.05)), rgb("#ff2222"))
    if pic.n > 600:
        pic.put(pic.polygons(both(0.22, -0.95, 0.39, -0.915, 0.015)), rgb("#ff8076"))


def plate(n, margin, corner):
    """The shape of the icon: straight sides that go over into the corners without a seam, as on the Mac. A mask of n pixels."""
    s, inset = n * 4, margin * n * 4
    side = s - 2 * inset
    r = corner * side
    # One corner, as given by the measures of Apple's own shape.
    run = [(1.52866, 0.0)]
    for a, b, c in (((1.08849, 0.0), (0.86841, 0.0), (0.66993, 0.06550)), ((0.65, 0.07), (0.64, 0.072), (0.63149, 0.07491)),
                    ((0.37282, 0.16906), (0.16906, 0.37282), (0.07491, 0.63149)), ((0.0, 0.86841), (0.0, 1.08849), (0.0, 1.52866))):
        o = run[-1]
        for i in range(1, 21):
            t = i / 20
            run.append(tuple((1 - t) ** 3 * o[j] + 3 * (1 - t) ** 2 * t * a[j] + 3 * (1 - t) * t * t * b[j] + t ** 3 * c[j] for j in (0, 1)))
    one = [(x * r, y * r) for x, y in run]
    points = [(side - x, y) for x, y in one] + [(side - x, side - y) for x, y in one[::-1]] + [(x, side - y) for x, y in one] + [(x, y) for x, y in one[::-1]]
    m = Image.new("L", (s, s), 0)
    ImageDraw.Draw(m).polygon([(x + inset, y + inset) for x, y in points], fill=255)
    return m.resize((n, n), Image.LANCZOS)


def draw(size, mac):
    """One size. On the Mac the plate has a margin and a shadow; on Windows it fills the picture."""
    d = detail(size)
    margin = 0.0 if not mac else (MAC_MARGIN if size > 32 else 1.0 / size)
    over = 8 if size <= 48 else (4 if size <= 128 else 2)
    n = size * over
    inner = round(n * (1 - 2 * margin))
    pic = Picture(inner)
    paint_back(pic, d)
    big = d["bigger"] * 1.03
    grow = lambda knots: [(50 + (k[0] - 50) * big, 53.5 + (k[1] - 56) * big, k[2] * big) + tuple(k[3:]) for k in knots]
    main, side = dict(MAIN), dict(SIDE)
    if size <= 48:  # arms that are thicker and get thin later, or there would be nothing left of them
        main.update(arm=(55.5, 26.4, 17.0), far=(103.0, 29.8))
        side.update(turn=(30.2, 76, 19.0), arm=(51.5, 55.0, 14.5), far=(91.0, 53.4))
    paint_road(pic, grow(road(side)), d, 0.22, 0.38)
    f = paint_road(pic, grow(road(main)), d, 0.40, 0.30)
    if d["car"]:
        paint_car(pic, f, 64.5)
    img = Image.fromarray((np.clip(pic.at, 0, 1) * 255 + 0.5).astype("uint8"))
    corner = 0.225 if mac else 0.135
    shape = plate(n, (n - inner) / 2 / n, corner)
    if size >= 64:  # light along the upper edge
        a = np.asarray(shape, float) / 255
        shift = max(1, round(inner * 0.0045))
        rim = np.clip(a - np.roll(a, shift, 0), 0, 1)
    else:
        rim = None
    face = Image.new("RGB", (n, n))
    if inner < n:  # a little more than the plate, so that its edge is never bare
        face.paste(img.resize((inner + 4, inner + 4), Image.BICUBIC), ((n - inner) // 2 - 2, (n - inner) // 2 - 2))
    face.paste(img, ((n - inner) // 2, (n - inner) // 2))
    if rim is not None:
        c = np.asarray(face, float) / 255
        c = c + (1 - c) * (rim * 0.36)[..., None]
        face = Image.fromarray((np.clip(c, 0, 1) * 255 + 0.5).astype("uint8"))
    out = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    if mac and size > 32:  # the shadow of Apple's grid: 28 wide, 12 down, of 1024
        s = Image.new("L", (n, n), 0)
        s.paste(shape, (0, round(n * 12 / 1024)))
        s = s.filter(ImageFilter.GaussianBlur(n * 14 / 1024)).point(lambda v: int(v * 0.40))
        out.putalpha(s)
    face = face.convert("RGBA")
    face.putalpha(shape)
    out.alpha_composite(face)
    return out.convert("RGBa").resize((size, size), Image.LANCZOS).convert("RGBA") if over > 1 else out


def main():
    if len(sys.argv) > 1:
        for mac, sizes in ((True, MAC_SIZES), (False, WINDOWS_SIZES)):
            for s in sizes:
                draw(s, mac).save(os.path.join(sys.argv[1], "%s_%d.png" % ("mac" if mac else "win", s)))
        return
    mac = {s: draw(s, True) for s in MAC_SIZES}
    mac[1024].save(os.path.join(ROOT, "icon.png"), optimize=True)
    pictures = [draw(s, False) for s in WINDOWS_SIZES]
    pictures[-1].save(os.path.join(ROOT, "icon.ico"), sizes=[(s, s) for s in WINDOWS_SIZES], append_images=pictures[:-1])
    print("wrote icon.png and icon.ico")
    if shutil.which("iconutil"):
        with tempfile.TemporaryDirectory() as t:
            folder = os.path.join(t, "icon.iconset")
            os.mkdir(folder)
            for s in (16, 32, 128, 256, 512):
                mac[s].save(os.path.join(folder, "icon_%dx%d.png" % (s, s)))
                mac[s * 2].save(os.path.join(folder, "icon_%dx%d@2x.png" % (s, s)))
            subprocess.run(["iconutil", "-c", "icns", folder, "-o", os.path.join(ROOT, "icon.icns")], check=True)
        print("wrote icon.icns")


if __name__ == "__main__":
    main()
