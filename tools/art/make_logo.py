#!/usr/bin/env python3
"""Draws the name of the game and its symbol, from nothing but numbers.

Every letter is an outline worked out here, not a font. Several designs are kept, so they can be compared:
    python3 tools/art/make_logo.py            writes logo.svg, logo_dark.svg, logo_small.svg, mark.svg
                                              and splash.png in assets/ui
    python3 tools/art/make_logo.py --sheet    writes docs/history/logo-options.png as well
Needs Pillow for the sheet.
"""
import math
import os
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
CREAM, INK, SUN, SUN_HI = (246, 243, 237), (6, 7, 9), (255, 139, 41), (255, 201, 107)

# Shapes are lists of outlines, each a list of (x, y) with y pointing down. Outlines that run the other way are holes.


def area(p):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1])) / 2


def solid(p):
    return p if area(p) > 0 else p[::-1]


def hole(p):
    return p if area(p) < 0 else p[::-1]


def box(x0, y0, x1, y1):
    return solid([(x0, y0), (x1, y0), (x1, y1), (x0, y1)])


def arc(cx, cy, rx, ry, a0, a1, n=28, square=2.0):
    """Part of an ellipse, in quarter turns; square above 2 makes it fuller in the corners."""
    out = []
    for i in range(n + 1):
        a = (a0 + (a1 - a0) * i / n) * math.pi / 2
        c, s = math.cos(a), math.sin(a)
        e = 2.0 / square
        out.append((cx + rx * math.copysign(abs(c) ** e, c), cy + ry * math.copysign(abs(s) ** e, s)))
    return out


def disc(cx, cy, r, n=96):
    return solid(arc(cx, cy, r, r, 0, 4, n))


def move(shape, dx=0.0, dy=0.0, k=1.0, lean=0.0):
    return [[(x * k + y * k * lean + dx, y * k + dy) for x, y in p] for p in shape]


def split(p, step=1.0):
    """The same outline with points at least every step, so it can be bent."""
    out = []
    for a, b in zip(p, p[1:] + p[:1]):
        n = max(1, int(math.dist(a, b) / step))
        out += [(a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n) for i in range(n)]
    return out


def keep_above(shape, line):
    """What lies above a line y = line(x). The rest is flattened onto it."""
    return tidy([[(x, min(y, line(x))) for x, y in split(p)] for p in shape])


def keep_below(shape, line):
    return tidy([[(x, max(y, line(x))) for x, y in split(p)] for p in shape])


def tidy(shape):
    out = []
    for p in shape:
        q = []
        for pt in p:
            while len(q) >= 2 and abs((q[-1][0] - q[-2][0]) * (pt[1] - q[-2][1]) - (q[-1][1] - q[-2][1]) * (pt[0] - q[-2][0])) < 1e-6 * (1 + math.dist(q[-2], pt)):
                q.pop()
            if not q or math.dist(q[-1], pt) > 1e-6:
                q.append(pt)
        if len(q) > 2 and abs(area(q)) > 0.05:
            out.append(q)
    return out


# ---------------------------------------------------------------- letters
# 100 tall. S is the thickness of uprights, B of level strokes.

class Letters:
    def __init__(self, s=25.0, b=21.0, wide=1.0, gap=11.0, cut=0.0):
        self.s, self.b, self.w, self.gap, self.cut = s, b, wide, gap, cut

    def bar(self, x0, x1, y, end=1.0):
        """A level stroke whose far end is cut at a slant."""
        c = self.cut * self.b * end
        return solid([(x0, y), (x1, y), (x1 - c, y + self.b), (x0, y + self.b)])

    def F(self, top=None):
        w = 84 * self.w
        return [box(0, 0, self.s, 100), self.bar(0, top or w, 0), self.bar(0, w * 0.86, 43)], w

    def E(self):
        w = 84 * self.w
        c = self.cut * self.b
        return [box(0, 0, self.s, 100), self.bar(0, w, 0), self.bar(0, w * 0.86, 39.5),
                solid([(0, 100 - self.b), (w - c, 100 - self.b), (w, 100), (0, 100)])], w

    def T(self, left=0.0):
        w = 92 * self.w
        c = self.cut * self.b
        return [solid([(left, 0), (w, 0), (w - c, self.b), (left + (c if left == 0.0 else 0), self.b)]), box(w / 2 - self.s / 2, 0, w / 2 + self.s / 2, 100)], w

    def H(self):
        w = 94 * self.w
        return [box(0, 0, self.s, 100), box(w - self.s, 0, w, 100), box(0, 39.5, w, 39.5 + self.b)], w

    def R(self):
        w = 92 * self.w
        s, b = self.s, self.b
        h = 64.0  # foot of the bowl
        r = 26.0
        outer = [(0, 0), (w - r - 3, 0)] + arc(w - r - 3, r, r, r, 3, 4, square=2.3) + arc(w - r - 3, h - r, r, r, 0, 1, square=2.3) + [(0, h)]
        ri = max(r - s * 0.62, 6)
        inner = [(s, b), (w - s - 3 - ri, b)] + arc(w - s - 3 - ri, b + ri, ri, ri, 3, 4, square=2.3) + arc(w - s - 3 - ri, h - b - ri, ri, ri, 0, 1, square=2.3) + [(s, h - b)]
        leg = s * 1.24
        return [solid(outer), hole(inner), box(0, 0, s, 100), solid([(w * 0.42, h - 3), (w * 0.42 + leg, h - 3), (w, 100), (w - leg, 100)])], w

    def A(self, bar=True):
        w = 108 * self.w
        s = self.s * 1.18
        top = self.s * 1.18
        out = [solid([(0, 100), (w / 2 - top / 2, 0), (w / 2 + top / 2, 0), (s, 100)]), solid([(w, 100), (w / 2 + top / 2, 0), (w / 2 - top / 2, 0), (w - s, 100)])]
        if bar:
            out.append(box(w * 0.2, 66, w * 0.8, 66 + self.b * 0.86))
        return out, w


def tuck(a, b):
    """How much closer than usual two letters stand."""
    return {"FA": 21, "AR": 5, "RT": 5, "AT": 14}.get(a + b, 0)


def word(k, text="FARTHER", special=None):
    """The word as one shape per letter, with where each begins and ends."""
    x, out, prev = 0.0, [], ""
    for ch in text:
        shape, w = (special or {}).get(ch, getattr(k, ch))()
        if prev:
            x += k.gap - tuck(prev, ch) * (0.8 if k.w > 1.1 else 1.0)
        out.append((move(shape, x), x, x + w))
        x += w
        prev = ch
    return out, x


def road(cx, top, foot, width, sway, turns, phase=0.0, near=1.0, far=16.0, n=150, line=0.0, end=0.0):
    """A winding road seen from the driver's height, running to the horizon at top.
    line > 0 gives a strip of that share of the width instead, for the paint down the middle."""
    left, right = [], []
    for i in range(n + 1):
        t = i / n
        d = near * (far / near) ** t
        y = top + (foot - top) * near / d
        bend = sway * math.sin(turns * math.log(d / near) + phase) * (near / d) ** 0.55
        w = (width * near / d + end) * (line or 1.0)
        left.append((cx + bend - w / 2, y))
        right.append((cx + bend + w / 2, y))
    return solid(left + right[::-1])


# ---------------------------------------------------------------- designs: each gives (shapes with colours, width, height)

def one(letters):
    return [p for shape, _a, _b in letters for p in shape]


SLOPE = 0.40 # every slanted edge in the name leans as much as the side of the road does


class RoadLetters(Letters):
    """The letters of the name: one weight, square corners, and ends cut at the angle of the road."""

    def __init__(self, s=22.0, b=19.0, wide=1.0):
        super().__init__(s, b, wide, 0.0, SLOPE)

    def F(self):
        w = 78 * self.w
        return [box(0, 0, self.s, 100), self.bar(0, w, 0), self.bar(0, w * 0.86, 41)], w

    def E(self):
        w = 80 * self.w
        c = self.cut * self.b
        return [box(0, 0, self.s, 100), self.bar(0, w, 0), self.bar(0, w * 0.88, 39.5), solid([(0, 100 - self.b), (w - c, 100 - self.b), (w, 100), (0, 100)])], w

    def T(self):
        w = 88 * self.w
        c = self.cut * self.b
        return [solid([(0, 0), (w, 0), (w - c, self.b), (c, self.b)]), box(w / 2 - self.s / 2, 0, w / 2 + self.s / 2, 100)], w

    def H(self):
        w = 88 * self.w
        return [box(0, 0, self.s, 100), box(w - self.s, 0, w, 100), box(0, 39.5, w, 39.5 + self.b)], w

    def R(self):
        shape, w = super().R()
        leg, foot = self.s * 1.16, 60.0
        x = w - leg - SLOPE * (100 - foot) - 1
        return shape[:3] + [solid([(x, foot), (x + leg, foot), (w - 1, 100), (w - 1 - leg, 100)])], w - 1

    def A(self, marks=3, share=0.44, small=False):
        """The whole letter is a road going away, and the light through it is the paint down its middle.
        Sides and paint all point at one place above the letter, as they do on a real road."""
        w = 104.0 * self.w
        top = w - 200 * SLOPE
        side = lambda y: top / 2 + SLOPE * y  # half the width of the road at a height
        shape = [solid([(w / 2 - top / 2, 0), (w / 2 + top / 2, 0), (w, 100), (0, 100)])]
        cuts = ((29, 50), (68, 100)) if marks == 2 else ((15, 23), (33, 50), (69, 100))
        if small:  # nothing finer than the eye can catch
            cuts, share = ((27, 49), (68, 100)), share + 0.04
        for a, b in cuts:
            shape.append(hole([(w / 2 - side(a) * share, a), (w / 2 + side(a) * share, a), (w / 2 + side(b) * share, b), (w / 2 - side(b) * share, b)]))
        return shape, w


def edges(shape, right, n=50):
    """How far a letter reaches to one side at each height."""
    out = []
    for i in range(n):
        y = (i + 0.5) * 100 / n
        xs = []
        for p in shape:
            for a, b in zip(p, p[1:] + p[:1]):
                if (a[1] <= y) != (b[1] <= y):
                    xs.append(a[0] + (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]))
        out.append(max(xs) if right else min(xs))
    return out


def spaced(letters, air=12.5, deep=21.0, near=11.0):
    """Sets letters so that the same amount of light stands between every two of them.
    letters: (shape, width). Light further in than deep does not count, as the eye does not count it,
    and no two letters come nearer than near, measured any way, so no pair looks tied together."""
    out, x, before = [], 0.0, None
    for shape, w in letters:
        if before is not None:
            r, l = edges(before[0], True), edges(shape, False)
            n, step = len(r), 100.0 / len(r)
            reach = int(near / step)
            least = max(near_at(near, (j - i) * step) - (before[1] - r[i]) - l[j] for i in range(n) for j in range(max(0, i - reach), min(n, i + reach + 1)))
            light = lambda gap: sum(min(max(gap + (before[1] - p) + q, 0.0), deep) for p, q in zip(r, l)) / n
            lo, hi = -60.0, 40.0
            for _ in range(40):
                mid = (lo + hi) / 2
                if light(mid) < air:
                    lo = mid
                else:
                    hi = mid
            x += before[1] + max(hi, least)
        out.append((move(shape, x), x, x + w))
        before = (shape, w)
    return out, x + before[1]


def near_at(near, up):
    """How far apart two points must be sideways when one is this much higher, to be near apart."""
    return math.sqrt(max(near * near - up * up, 0.0))


def road_a(small=False, sun=False, marks=3, share=0.44, **weight):
    k = RoadLetters(**weight)
    letters, w = spaced([k.A(marks, share, small) if ch == "A" else getattr(k, ch)() for ch in "FARTHER"])
    parts = [(one(letters), CREAM)]
    if sun:  # tried, and left out: it takes the A away from its neighbours
        a = letters[1]
        parts.insert(0, ([disc((a[1] + a[2]) / 2, 14, 27)], SUN))
        return lift((parts, w, 100), 13.0)
    return parts, w, 100


def word_road_a(small=False):
    """The A is a road to the horizon."""
    return road_a(small=small)


def lift(design, room):
    """Moves a design down, for what stands above the letters."""
    parts, w, h = design
    return [(move(shape, 0, room), c) for shape, c in parts], w, h + room


def word_cut(lean=0.0):
    """A road runs through all the letters, wide where it starts and a hair where it ends."""
    k = Letters(29, 24, 1.08, 9, 0.0)
    letters, w = word(k)
    mid = lambda x: 61 - 24 * (x / w) ** 0.8 + 9.5 * math.sin(x / w * math.pi * 2.0) * (1 - 0.6 * x / w)
    half = lambda x: 7.6 * (1 - x / w) ** 1.25 + 0.9
    s = one(letters)
    out = keep_above(s, lambda x: mid(x) - half(x)) + keep_below(s, lambda x: mid(x) + half(x))
    return [(move(out, 0, 0, 1.0, -lean), CREAM)], w, 100


def word_horizon():
    """Everything under the horizon is a little lower and darker: a level cut with the sun on it."""
    k = Letters(27, 22, 1.04, 10, 0.0)
    letters, w = word(k)
    s = one(letters)
    y = 60.0
    return [(keep_above(s, lambda x: y - 2.2), CREAM), (keep_below(s, lambda x: y + 2.2), SUN)], w, 100


def word_recede():
    """Today's: the letters go off into the distance."""
    k = Letters(25, 21, 1.0, 11, 0.0)
    letters, w = word(k)
    eye = 46.0

    def far(p):
        z = 1 + 1.05 * p[0] / w
        return (p[0] * 1.5 / z, eye + (p[1] - eye) / z)
    return [([[far(p) for p in split(q, 2.0)] for q in one(letters)], CREAM)], w * 1.5 / 2.05, 100


def word_slant():
    """Forward-leaning and cut at one angle throughout; the A has no bar, and the F and E reach forward."""
    k = Letters(27, 21, 1.1, 10, 0.55)
    letters, w = word(k, special={"A": lambda: k.A(False)})
    lean = 0.17
    return [(move(one(letters), 100 * lean, 0, 1.0, -lean), CREAM)], w + 100 * lean, 100


def mark_f():
    """The F of the name: its arm is the horizon and the sun is on it."""
    cut = 7.0
    f = [box(6, 41, 30, 100), box(6, 41, 100, 60), box(6, 71, 68, 87)]
    return [(f, CREAM), ([solid(arc(63, 41 - cut, 27, 27, 2, 4, 96))], SUN)], 100, 100


def mark_sun_road():
    """The sun with a winding road running into it."""
    r = road(50, 37, 104, 66, 25, 2.7, 1.9, far=22.0, end=0.7)
    return [([disc(50, 50, 50, 160)], SUN), ([r], None)], 100, 100


def mark_horizon():
    """Half a sun on the horizon, and the road below it, straight at you."""
    up = solid(arc(50, 49, 33, 33, 2, 4, 60))
    out = [solid([(44.5, 57), (55.5, 57), (92, 100), (8, 100)])]
    dash = []
    for a, b in ((60, 66), (72, 83), (91, 100.5)):
        f = lambda y: (y - 57) * 0.085 + 0.9
        dash.append(solid([(50 - f(a), a), (50 + f(a), a), (50 + f(b), b), (50 - f(b), b)]))
    return [([up], SUN), (out + [hole(d) for d in dash], CREAM), ([box(0, 49, 100, 53)], CREAM)], 100, 100


def mark_a_road(small=False):
    """The A of the name, with the sun coming up behind it. Small, it has fewer marks and a bigger sun."""
    k = RoadLetters()
    shape, w = k.A(share=0.40 if small else 0.33, small=small)
    size = 0.90
    sun = disc(50, 36, 36 if not small else 38)
    return [([sun], SUN), (move(shape, 50 - w * size / 2, 100 - 100 * size, size), CREAM)], 100, 100


WORDS = [("B  the road A (chosen)", word_road_a), ("C  the road through", word_cut), ("D  the horizon", word_horizon), ("E  the slant", word_slant), ("F  into the distance (1.0)", word_recede)]
MARKS = [("1  F and sun", mark_f), ("2  sun road", mark_sun_road), ("3  horizon", mark_horizon), ("4  A road (chosen)", mark_a_road)]


# ---------------------------------------------------------------- pictures

def paint(design, height, ink=None, ground=None, over=6):
    """A design as a picture. ink replaces the light colour; ground is what a cut shows (None: clear)."""
    from PIL import Image, ImageChops, ImageDraw
    parts, w, h = design
    k = height * over / h
    size = (int(w * k) + 2 * over, int(h * k) + 2 * over)
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    for shape, colour in parts:
        mask = Image.new("L", size, 0)
        d = ImageDraw.Draw(mask)
        for p in shape:
            if area(p) > 0:
                d.polygon([(x * k + over, y * k + over) for x, y in p], fill=255)
        for p in shape:
            if area(p) < 0:
                d.polygon([(x * k + over, y * k + over) for x, y in p], fill=0)
        # Strokes drawn after a hole may cross it: letters are given so that only the first outline is pierced.
        if colour is None:
            out.putalpha(ImageChops.subtract(out.getchannel("A"), mask))
            continue
        c = ink if ink and colour == CREAM else colour
        out.paste(Image.new("RGBA", size, c + (255,)), (0, 0), mask)
    return out.resize((size[0] // over, size[1] // over), Image.LANCZOS)


def sheet(path):
    from PIL import Image, ImageDraw, ImageFont
    W, row = 1760, 150
    H = 70 + row * len(WORDS) + 330
    img = Image.new("RGB", (W, H), INK)
    d = ImageDraw.Draw(img)
    d.rectangle((W // 2, 0, W, H), fill=(238, 235, 228))
    try:
        font = ImageFont.truetype(os.path.join(ROOT, "assets/ui/fonts/farther_bold.ttf"), 17)
    except OSError:
        font = ImageFont.load_default()
    for side, ink in ((0, CREAM), (W // 2, INK)):
        soft = (140, 142, 146)
        for i, (name, make) in enumerate(WORDS):
            y = 40 + i * row
            d.text((side + 40, y - 22), name.upper(), font=font, fill=soft)
            big = paint(make(), 74, ink)
            img.paste(big, (side + 40, y + 6), big)
            for h, x in ((22, 640), (11, 640)):
                s = paint(make(small=True) if make == word_road_a else make(), h, ink)
                img.paste(s, (side + x, y + 6 + (0 if h == 22 else 46)), s)
        y = 60 + row * len(WORDS)
        for i, (name, make) in enumerate(MARKS):
            x = side + 40 + i * 205
            d.text((x, y - 24), name.upper(), font=font, fill=soft)
            m = paint(make(), 130, ink)
            img.paste(m, (x, y + 4), m)
            for h, dx in ((64, 0), (32, 80), (16, 126)):
                s = paint(make(small=h < 40) if make == mark_a_road else make(), h, ink)
                img.paste(s, (x + dx, y + 160), s)
    img.save(path, optimize=True)
    print("wrote", path)


def svg(design, path, scale, ink=None):
    """The design as a file the game can load at any size. Straight lines only: the curves have many points."""
    parts, w, h = design
    text = ["<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 %.1f %.1f'>" % (round(w * scale), round(h * scale), w, h)]
    for shape, colour in parts:
        c = ink if ink and colour == CREAM else colour
        d = "".join("M" + "L".join("%.2f %.2f" % pt for pt in p) + "Z" for p in shape)
        text.append("<path fill='#%02x%02x%02x' fill-rule='nonzero' d='%s'/>" % (c + (d,)))
    text.append("</svg>")
    with open(path, "w") as f:
        f.write("".join(text) + "\n")
    print("wrote", path)


def splash(path):
    """What the window shows while the game starts: the same picture the game itself begins with
    (game/ui/warm_up.gd), so nothing jumps when one takes over from the other."""
    from PIL import Image
    img = Image.new("RGB", (3200, 1800), INK)
    logo = paint(word_road_a(), 200, over=3)
    logo = logo.crop(logo.getbbox())
    img.paste(logo, ((3200 - logo.width) // 2, 900 - 60 - logo.height // 2), logo)
    img.save(path, optimize=True)
    print("wrote", path)


if __name__ == "__main__":
    if "--sheet" in sys.argv:
        sheet(os.environ.get("LOGO_OUT", os.path.join(ROOT, "docs", "history", "logo-options.png")))
    ui = os.path.join(ROOT, "assets", "ui")
    svg(word_road_a(), os.path.join(ui, "logo.svg"), 4.0)
    svg(word_road_a(), os.path.join(ui, "logo_dark.svg"), 4.0, INK)
    svg(word_road_a(small=True), os.path.join(ui, "logo_small.svg"), 1.0)  # for under 40 pixels high
    svg(mark_a_road(), os.path.join(ui, "mark.svg"), 5.12)
    splash(os.path.join(ui, "splash.png"))
