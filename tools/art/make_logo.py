#!/usr/bin/env python3
"""Draws the name of the game and its symbol, from nothing but numbers.

The idea: the F is a road. It comes up from the near edge, turns, and its arm runs over the whole word to the
horizon, thinner and thinner, to where the sun stands. The rest of the name is the ground it runs over.
Every letter is an outline worked out here, not a font.

    python3 tools/art/make_logo.py            writes these files in assets/ui:
        logo.svg         light, for dark ground and photographs
        logo_dark.svg    dark, for light ground
        logo_small.svg   for under 48 pixels high: no paint on the road, nothing thin
        logo_one.svg     all in white, sun and all, to be tinted
        mark.svg         the F alone, with the sun
        logo_when.png    when each spot of logo.svg appears, for game/ui/logo_draw.gdshader
        splash.png       what the window shows while the game starts
Needs Pillow and numpy.
"""
import math
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
CREAM, INK, SUN = (246, 243, 237), (6, 7, 9), (255, 139, 41)
WHITE = (255, 255, 255)
QUARTER = math.pi / 2

# A shape is a list of outlines, each a list of (x, y) with y pointing down. Outlines that run the other way are holes.


def area(p):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1])) / 2


def solid(p):
    return p if area(p) > 0 else p[::-1]


def hole(p):
    return p if area(p) < 0 else p[::-1]


def box(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


def turn(cx, cy, r, a0, a1, n=32):
    """Part of a circle, in quarter turns: 0 is right, 1 is down."""
    return [(cx + r * math.cos(a * QUARTER), cy + r * math.sin(a * QUARTER)) for a in (a0 + (a1 - a0) * i / n for i in range(n + 1))]


def move(shape, dx=0.0, dy=0.0):
    return [[(x + dx, y + dy) for x, y in p] for p in shape]


def lean(shape, k):
    return [[(x - y * k, y) for x, y in p] for p in shape]


def along(path, half, share=1.0, side=0.0):
    """The outline of a strip along a path, given half the width of the road at every point."""
    left, right = [], []
    for i, (x, y) in enumerate(path):
        a, b = path[max(i - 1, 0)], path[min(i + 1, len(path) - 1)]
        d = math.dist(a, b) or 1.0
        nx, ny = (b[1] - a[1]) / d, -(b[0] - a[0]) / d
        o, h = side * half[i], share * half[i]
        left.append((x + nx * (o + h), y + ny * (o + h)))
        right.append((x + nx * (o - h), y + ny * (o - h)))
    return left + right[::-1]


def runs(path, half):
    """How far along the road each point is, counted in widths of the road, as the driver's eye counts."""
    out = [0.0]
    for i in range(1, len(path)):
        out.append(out[-1] + math.dist(path[i - 1], path[i]) / (half[i] + half[i - 1]))
    return out


def paint_marks(path, half, every, length, first, wide, least):
    """The dashes down the middle, as outlines. They stop where the road gets narrower than least."""
    u, out, k = runs(path, half), [], 0
    while first + k * every < u[-1]:
        a, b = first + k * every, first + k * every + length
        some = [i for i, v in enumerate(u) if a <= v <= b]
        if len(some) > 2 and 2 * half[some[-1]] > least:
            out.append(along([path[i] for i in some], [half[i] for i in some], wide))
        k += 1
    return out


# ---------------------------------------------------------------- the letters after the F
# S is the thickness of uprights, B of level strokes, H their height.

class Letters:
    def __init__(self, s=17.0, b=14.5, h=68.0):
        self.s, self.b, self.h = s, b, h
        self.bar = h * 0.545  # the middle of the level strokes of F, H and E: one more horizon

    def A(self):
        w, s, h = 77.0, self.s, self.h
        foot, top = s * 1.13, s * 1.06
        return [[(0, h), (w / 2 - top / 2, 0), (w / 2 + top / 2, 0), (foot, h)],
                [(w - foot, h), (w / 2 - top / 2, 0), (w / 2 + top / 2, 0), (w, h)],
                box(w * 0.18, h * 0.635, w * 0.82, h * 0.635 + self.b * 0.84)], w

    def R(self):
        w, s, b, h = 58.0, self.s, self.b, self.h
        foot = h * 0.645
        r = foot / 2
        cx, inner = w - 1 - r, r - b
        wide = r - s * 0.98  # the light inside is a little narrower than high
        bowl = [(0, 0), (cx, 0)] + turn(cx, r, r, 3, 5, 48) + [(0, foot), (0, foot - b), (cx, foot - b)]
        bowl += [(cx + wide * math.cos(a), r + inner * math.sin(a)) for a in (QUARTER * (1 - 2 * i / 48) for i in range(49))] + [(0, b)]
        leg = s * 1.17
        return [box(0, 0, s, h), bowl, [(w * 0.34, foot - 2), (w * 0.34 + leg, foot - 2), (w + 2, h), (w + 2 - leg * 1.04, h)]], w + 2

    def T(self):
        w = 58.0
        return [box(0, 0, w, self.b), box((w - self.s) / 2, 0, (w + self.s) / 2, self.h)], w

    def H(self):
        w, k = 60.0, self.b * 0.44
        return [box(0, 0, self.s, self.h), box(w - self.s, 0, w, self.h), box(self.s / 2, self.bar - k, w - self.s / 2, self.bar + k)], w

    def E(self):
        """Its corners turn as the road does."""
        w, s, b, h, k = 53.0, self.s, self.b, self.h, self.b * 0.44
        r, i = 23.0, 8.0
        half = [(0, h / 2), (0, r)] + turn(r, r, r, 2, 3) + [(w, 0), (w, b), (s + i, b)] + turn(s + i, b + i, i, 3, 2) + [(s, h / 2)]
        return [half, [(x, h - y) for x, y in half], box(s / 2, self.bar - k, w - 5, self.bar + k)], w


def edges(shape, right, h, n=48):
    """How far a letter reaches to one side at each height."""
    out = []
    for i in range(n):
        y, xs = (i + 0.5) * h / n, []
        for p in shape:
            for a, b in zip(p, p[1:] + p[:1]):
                if (a[1] <= y) != (b[1] <= y):
                    xs.append(a[0] + (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]))
        out.append(max(xs) if right else min(xs))
    return out


def gap(before, after, h, air, near, deep=20.0):
    """How far apart two letters stand, so that the same amount of light is between every two of them.
    Light further in than deep does not count, as the eye does not count it, and nothing comes nearer than near."""
    r, l = edges(before[0], True, h), edges(after[0], False, h)
    r = [before[1] - x for x in r]
    g = -40.0
    while g < 40.0:
        light = sum(min(g + a + b, deep) for a, b in zip(r, l)) / len(r)
        if light >= air and min(g + a + b for a, b in zip(r, l)) >= near:
            break
        g += 0.1
    return g


# ---------------------------------------------------------------- the name

class Name:
    """The whole name. small: for small sizes."""
    LEAN = 0.2
    HIGH = 101.0      # of the letters with the road above them
    ROAD = 23.0       # width of the road where it is near
    STEM = 24.0

    def __init__(self, small=False):
        k = Letters(17.5, 15.0, 67.0) if small else Letters()
        tip = 2.6 if small else 1.5
        self.sun_r = 17.0 if small else 15.5
        top, h = self.HIGH - k.h, k.h
        bar = top + k.bar
        # The letters, one after the other. The lower arm of the F ends beside the slope of the A.
        x, before, self.letters = 0.0, None, []
        for ch in "ARTHER":
            now = getattr(k, ch)()
            if before is None:
                x = self.STEM + 16.0
            else:
                x += before[1] + gap(before, now, h, 14.0, 9.0)
            self.letters.append((move(now[0], x, top), x, x + now[1]))
            before = now
        end = self.letters[-1][2] + 54.0
        # The road: the middle of it, and half its width there.
        outer, inner = 40.0, 17.0
        w = self.ROAD
        wide = lambda px: w - (w - tip) * max(0.0, px - outer) / (end - outer)
        r = (outer + inner) / 2 + 0.6
        path = [(self.STEM / 2, y * 1.0) for y in range(int(self.HIGH), int(w / 2 + r), -1)]
        path += turn(self.STEM / 2 + r, w / 2 + r, r, 2, 3, 40)
        px = path[-1][0] + 1.0
        while px < end:
            path.append((px, w - wide(px) / 2))
            px += 1.0
        self.path, self.half = path, [(wide(px) if px > outer else self.STEM) / 2 for px, _y in path]
        # Its underside is level: that is the horizon.
        road = [(0, self.HIGH), (0, outer)] + turn(outer, outer, outer, 2, 3) + [(end, w - tip), (end, w)]
        road += turn(self.STEM + inner, w + inner, inner, 3, 2) + [(self.STEM, self.HIGH)]
        slope = (77.0 - k.s * 1.06) / 2 / h  # of the side of the A
        a_side = lambda y: self.letters[0][1] + (top + h - y) * slope
        t = w * 0.37
        away = 7.5 if small else 8.0
        arm = [(self.STEM - 3, bar - t), (a_side(bar - t + 2) - away, bar - t + 2), (a_side(bar + t - 2) - away, bar + t - 2), (self.STEM - 3, bar + t)]
        self.road = [solid(road), solid(arm)]
        self.marks = [] if small else [hole(p) for p in paint_marks(path, self.half, 1.05, 0.60, 0.18, 0.15, 5.2)]
        # The sun, half up. It leans the other way, so that it is round when the name leans.
        self.sun_x = end - self.sun_r * 1.95
        self.sun_y = w - wide(self.sun_x) - (2.6 if small else 2.0)
        dip = math.atan((w - tip) / (end - outer)) / QUARTER  # it stands on the road, which goes down to the horizon
        self.sun = [solid([(sx + (sy - self.sun_y) * self.LEAN, sy) for sx, sy in turn(self.sun_x, self.sun_y, self.sun_r, 2 + dip, 4 + dip, 64)])]
        self.end, self.h, self.slope, self.bar = end, h, slope, k.bar

    def parts(self):
        """(shape, colour), standing in a box that begins at 0, 0; and the size of the box."""
        word = self.road + self.marks + [solid(p) for shape, _a, _b in self.letters for p in shape]
        return settle([(lean(word, self.LEAN), CREAM), (lean(self.sun, self.LEAN), SUN)])


EDGE = 1.0  # clear space round every design, so that its outermost edges are drawn soft too


def settle(parts):
    points = [q for shape, _c in parts for p in shape for q in p]
    x0, y0 = min(q[0] for q in points), min(q[1] for q in points)
    x1, y1 = max(q[0] for q in points), max(q[1] for q in points)
    return [(move(shape, EDGE - x0, EDGE - y0), c) for shape, c in parts], x1 - x0 + 2 * EDGE, y1 - y0 + 2 * EDGE


# ---------------------------------------------------------------- the symbol
# The same road seen from the driver's side: wide where it is near. Page 100 x 100: x, y, width, and how much
# it banks into the turn (for the light in make_icon.py).

MAIN = [(23.5, 128, 34.5, 0), (25, 100, 30.5, 0), (27, 78, 27, 0.05), (30, 57, 24.5, 0.25), (35.5, 39.5, 21.5, 0.6), (45.5, 28.3, 17.8, 0.95),
        (58, 24.6, 13.2, 0.8), (71, 24.4, 9, 0.5), (84, 25.6, 5.2, 0.25), (95, 27.0, 2.2, 0.1)]
SIDE = [(26.5, 86, 15, 0), (31, 72, 17, 0.2), (39.5, 61.5, 15.6, 0.8), (51, 55.4, 11.8, 0.8), (62, 52.6, 8, 0.5), (72.5, 51.4, 4.8, 0.3), (81, 51.0, 2.4, 0.1)]


def smooth(knots, n=24):
    """A soft curve through the knots (centripetal Catmull-Rom), for every number a knot has."""
    k = [tuple(map(float, p)) for p in knots]
    k = [tuple(2 * a - b for a, b in zip(k[0], k[1]))] + k + [tuple(2 * a - b for a, b in zip(k[-1], k[-2]))]
    out = []
    for i in range(1, len(k) - 2):
        p = k[i - 1:i + 3]
        t = [0.0]
        for a, b in zip(p, p[1:]):
            t.append(t[-1] + math.dist(a[:2], b[:2]) ** 0.5)
        for j in range(n):
            u = t[1] + (t[2] - t[1]) * j / n
            mix = lambda a, b, ta, tb: tuple(((tb - u) * v + (u - ta) * w) / (tb - ta) for v, w in zip(a, b))
            a, b, c = mix(p[0], p[1], t[0], t[1]), mix(p[1], p[2], t[1], t[2]), mix(p[2], p[3], t[2], t[3])
            out.append(mix(mix(a, b, t[0], t[2]), mix(b, c, t[1], t[3]), t[1], t[2]))
    return out + [k[-2]]


# ---------------------------------------------------------------- files

def paint(parts, w, h, height, ink=None, over=6):
    """The design as a picture this many pixels high."""
    from PIL import Image, ImageDraw
    k = height * over / h
    size = (math.ceil(w * k / over) * over, height * over)
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    for shape, colour in parts:
        mask = Image.new("L", size, 0)
        d = ImageDraw.Draw(mask)
        for sign in (1, -1):
            for p in shape:
                if area(p) * sign > 0:
                    d.polygon([(x * k, y * k) for x, y in p], fill=255 if sign > 0 else 0)
        c = ink if ink and colour == CREAM else colour
        out.paste(Image.new("RGBA", size, c + (255,)), (0, 0), mask)
    return out.convert("RGBa").resize((size[0] // over, size[1] // over), Image.BOX).convert("RGBA")


def svg(design, name, scale, ink=None, sun=None):
    """The design as a file the game can load at any size."""
    parts, w, h = design
    text = ["<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %.2f %.2f'>" % (round(w * scale), round(h * scale), w, h)]
    for shape, colour in parts:
        c = (ink or CREAM) if colour == CREAM else (sun or colour)
        d = "".join("M" + "L".join("%.2f %.2f" % pt for pt in p) + "Z" for p in shape)
        text.append("<path fill='#%02x%02x%02x' fill-rule='nonzero' d='%s'/>" % (c + (d,)))
    path = os.path.join(ROOT, "assets", "ui", name)
    with open(path, "w") as f:
        f.write("".join(text) + "</svg>\n")
    print("wrote", name, "%d x %d" % (round(w * scale), round(h * scale)))


def mark():
    """The F alone, seen from the near end of the road, and the sun going down behind the horizon beside it."""
    cut = lambda path: [q for q in path if q[1] <= 100.0]
    shape = []
    for knots, first in ((SIDE, 0.30), (MAIN, 0.30)):
        path = smooth(knots)
        middle, half = [q[:2] for q in path], [q[2] / 2 for q in path]
        shape.append(solid([(x, min(y, 100.0)) for x, y in along(middle, half)]))
        for p in paint_marks(middle, half, 1.04, 0.58, first, 0.088, 2.6):
            if max(y for _x, y in p) < 100.0 and not (knots is SIDE and p[0][0] < 47.0):
                shape.append(hole(p))
    sun = [solid(turn(74, 87, 18, 2, 4, 64)), box(47.5, 91.0, 97, 95.0)]
    return settle([(shape, CREAM), (sun, SUN)])


LETTERS_AFTER = 0.03  # how long after the road has passed above it a letter comes
SUN_FROM = 0.70       # when the sun begins to come up: the same number is in logo_draw.gdshader


def when(name, path):
    """When each spot of the logo appears, for the moving version. Red: the time, 0 to 0.7. Green: here is the sun,
    which does not appear but comes up. The road is drawn from its near end, each letter comes down from it as it passes."""
    import numpy as np
    from PIL import Image
    _parts, w, h = name.parts()
    n, k = (int(round(w * 2)), int(round(h * 2))), 2.0
    left = min(x - y * name.LEAN for p in name.road for x, y in p)
    px, y = np.meshgrid((np.arange(n[0]) + 0.5) / k - EDGE, (np.arange(n[1]) + 0.5) / k - EDGE)
    x = px + left + y * name.LEAN  # upright again
    p = np.array(name.path)
    far = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    clock = 0.02 + (far / far[-1]) * (SUN_FROM - 0.04)
    q = np.stack([x.ravel(), y.ravel()], 1)
    best = np.concatenate([np.argmin(((q[i:i + 20000, None] - p[None]) ** 2).sum(2), 1) for i in range(0, len(q), 20000)]).reshape(x.shape)
    t = clock[best]
    above = lambda at: float(np.interp(at, p[80:, 0], clock[80:]))
    top = name.HIGH - name.h
    a_left = name.letters[0][1] - 4.0 + (name.HIGH - y) * name.slope
    arm = (x > name.STEM) & (y > top + 4) & (x < a_left)
    bar = float(clock[int(name.HIGH - top - name.bar)])
    t = np.where(arm, bar + 0.02 + (x - name.STEM) / 500.0, t)
    for i, (_shape, a, b) in enumerate(name.letters):
        here = (y > top - 5.0) & (x < b + 5.0) & ((x > a - 5.0) if i else (x >= a_left))
        t = np.where(here, above((a + b) / 2) + LETTERS_AFTER + (y - top) / h * 0.11, t)
    out = np.zeros(x.shape + (3,), "uint8")
    grain = np.random.default_rng(1).random(t.shape)  # so that 256 steps of time do not show as bands
    out[..., 0] = np.clip(np.clip(t, 0, SUN_FROM) * 255 + grain, 0, 255)
    slope = (name.ROAD - 1.5) / (name.end - 40.0)
    sun = (np.abs(x - name.sun_x) < name.sun_r + 8.0) & (y < name.sun_y + (x - name.sun_x) * slope + 1.0)
    out[..., 1] = sun * 255
    Image.fromarray(out).save(path, optimize=True)
    print("wrote logo_when.png", n)


# Where the logo stands on a dark screen of 1600 x 900: in the middle across, its own middle at 400, as big as fits
# into 720 x 200. The opening screen (game/ui/warm_up.gd, logo_box) uses the same numbers, so that nothing jumps.
SPLASH_MIDDLE, SPLASH_BOX = 400.0, (720.0, 200.0)


def splash(path):
    from PIL import Image
    parts, w, h = Name().parts()
    img = Image.new("RGB", (3200, 1800), INK)
    k = min(SPLASH_BOX[0] / w, SPLASH_BOX[1] / h) * 2
    dx, dy = (3200 / k - w) / 2, SPLASH_MIDDLE * 2 / k - h / 2  # to a part of a pixel, as the game places it
    picture = paint([(move(shape, dx, dy), c) for shape, c in parts], 3200 / k, 1800 / k, 1800, over=4).crop((0, 0, 3200, 1800))
    img.paste(picture, (0, 0), picture)
    img.save(path, optimize=True)
    print("wrote splash.png")


if __name__ == "__main__":
    ui = os.path.join(ROOT, "assets", "ui")
    svg(Name().parts(), "logo.svg", 4.0)
    svg(Name().parts(), "logo_dark.svg", 4.0, INK)
    svg(Name().parts(), "logo_one.svg", 4.0, WHITE, WHITE)
    svg(Name(True).parts(), "logo_small.svg", 1.0)
    svg(mark(), "mark.svg", 5.12)
    when(Name(), os.path.join(ui, "logo_when.png"))
    splash(os.path.join(ui, "splash.png"))
