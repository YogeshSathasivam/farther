#!/usr/bin/env python3
"""Draws the game's own typeface and writes it as TrueType files.

Every letter is described once, as strokes on a grid, and drawn at the width and
weight each cut asks for. Needs nothing but Python: python3 tools/art/make_fonts.py
"""
import math
import os
import struct

EM = 1000
CAP = 700
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "ui", "fonts")


class Cut:
    """One width and weight of the face."""

    def __init__(self, width, stem, bar, radius, gap):
        self.w, self.T, self.t, self.r, self.gap = width, stem, bar, radius, gap


class Glyph:
    def __init__(self, cut, width):
        self.c = cut
        self.w = width
        self.contours = []

    # Positions on the grid: 0..1 between the middles of the outer strokes.
    def x(self, u):
        return self.c.T / 2 + u * (self.w - self.c.T)

    def y(self, v):
        return self.c.t / 2 + v * (CAP - self.c.t)

    def _add(self, pts, hole=False):
        area = sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(pts, pts[1:] + pts[:1]))
        if (area > 0) != hole:  # outlines run clockwise, holes the other way
            pts = pts[::-1]
        self.contours.append(pts)

    def box(self, x0, y0, x1, y1):
        self._add([(x0, y0), (x1, y0), (x1, y1), (x0, y1)])

    def poly(self, pts):
        self._add(list(pts))

    def stem(self, u, v0=None, v1=None):
        cx = self.x(u)
        self.box(cx - self.c.T / 2, 0 if v0 is None else self.y(v0), cx + self.c.T / 2, CAP if v1 is None else self.y(v1))

    def bar(self, v, u0, u1, flush=True):
        cy = self.y(v)
        half = self.c.T / 2 if flush else 0
        self.box(self.x(u0) - half, cy - self.c.t / 2, self.x(u1) + half, cy + self.c.t / 2)

    def diag(self, x0, y0, x1, y1, w):
        """A slanting stroke with level ends, w wide measured along the level."""
        self._add([(x0 - w / 2, y0), (x0 + w / 2, y0), (x1 + w / 2, y1), (x1 - w / 2, y1)])

    def path(self, pts, closed=False):
        """A stroke through grid points joined by level and upright lines; a third value of 1 rounds the corner."""
        P = [(self.x(p[0]), self.y(p[1]), (self.c.r if len(p) > 2 and p[2] else 0)) for p in pts]
        a, b = [], []
        n = len(P)
        hx, hy = self.c.T / 2, self.c.t / 2

        def unit(p, q):
            d = math.hypot(q[0] - p[0], q[1] - p[1]) or 1
            return (q[0] - p[0]) / d, (q[1] - p[1]) / d

        for i in range(n):
            if not closed and i in (0, n - 1):
                d = unit(P[0], P[1]) if i == 0 else unit(P[n - 2], P[n - 1])
                nx, ny = -d[1], d[0]
                a.append((P[i][0] + nx * hx, P[i][1] + ny * hy))
                b.append((P[i][0] - nx * hx, P[i][1] - ny * hy))
                continue
            p, prev, nxt = P[i], P[i - 1], P[(i + 1) % n]
            d0, d1 = unit(prev, p), unit(p, nxt)
            n0, n1 = (-d0[1], d0[0]), (-d1[1], d1[0])
            r = min(p[2], math.dist(prev[:2], p[:2]) / 2, math.dist(nxt[:2], p[:2]) / 2) if p[2] else 0
            if r <= 0:
                sx, sy = n0[0] + n1[0], n0[1] + n1[1]
                a.append((p[0] + sx * hx, p[1] + sy * hy))
                b.append((p[0] - sx * hx, p[1] - sy * hy))
                continue
            steps = 14
            c = (p[0] - d0[0] * r + d1[0] * r, p[1] - d0[1] * r + d1[1] * r)
            for k in range(steps + 1):
                f = k / steps * math.pi / 2
                # From the end of the first line round to the start of the second; slightly squarer than a circle.
                e = 0.86
                s, q = math.sin(f) ** e, math.cos(f) ** e if k < steps else 0.0
                mx = c[0] - d1[0] * r * q + d0[0] * r * s
                my = c[1] - d1[1] * r * q + d0[1] * r * s
                nx = n0[0] * math.cos(f) + n1[0] * math.sin(f)
                ny = n0[1] * math.cos(f) + n1[1] * math.sin(f)
                a.append((mx + nx * hx, my + ny * hy))
                b.append((mx - nx * hx, my - ny * hy))
        if closed:
            aa = abs(sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(a, a[1:] + a[:1])))
            bb = abs(sum(p[0] * q[1] - q[0] * p[1] for p, q in zip(b, b[1:] + b[:1])))
            outer, inner = (a, b) if aa > bb else (b, a)
            self._add(outer)
            self._add(inner, hole=True)
        else:
            self._add(a + b[::-1])


def draw(cut):
    """Every glyph for one cut: {character: (glyph, advance)}."""
    W, T, t = cut.w, cut.T, cut.t
    g = {}
    slant = T * 1.12  # level width of a slanting stroke

    def new(ch, scale=1.0, width=None):
        gl = Glyph(cut, width if width is not None else W * scale)
        g[ch] = gl
        return gl

    M = 0.5  # where middle bars sit
    TOP = 1 + t / 2 / (CAP - t)  # the height at which an upright is level with the tops of the letters
    k = new("A", 1.08)
    top = T * 0.62
    k.diag(slant / 2, 0, k.w / 2 - top / 2, CAP, slant)
    k.diag(k.w - slant / 2, 0, k.w / 2 + top / 2, CAP, slant)
    k.box(k.w * 0.24, CAP * 0.17, k.w * 0.76, CAP * 0.17 + t)
    k = new("B", 1.0)
    k.stem(0)
    k.path([(0, 1), (0.95, 1, 1), (0.95, 0.52, 1), (0, 0.52)])
    k.path([(0, 0.52), (1, 0.52, 1), (1, 0, 1), (0, 0)])
    k = new("C", 1.0)
    k.path([(1, 0.68), (1, 1, 1), (0, 1, 1), (0, 0, 1), (1, 0, 1), (1, 0.32)])
    k = new("D", 1.03)
    k.stem(0)
    k.path([(0, 1), (1, 1, 1), (1, 0, 1), (0, 0)])
    k = new("E", 0.9)
    k.stem(0)
    for v, u in ((0, 1), (M, 0.88), (1, 1)):
        k.box(0, k.y(v) - t / 2, k.w * u, k.y(v) + t / 2)
    k = new("F", 0.88)
    k.stem(0)
    for v, u in ((0.46, 0.88), (1, 1)):
        k.box(0, k.y(v) - t / 2, k.w * u, k.y(v) + t / 2)
    k = new("G", 1.03)
    k.path([(1, 0.7), (1, 1, 1), (0, 1, 1), (0, 0, 1), (1, 0, 1), (1, 0.46), (0.52, 0.46)])
    k = new("H", 1.02)
    k.stem(0)
    k.stem(1)
    k.bar(M, 0, 1)
    k = new("I", width=T)
    k.box(0, 0, T, CAP)
    k = new("J", 0.86)
    k.path([(1, TOP), (1, 0, 1), (0, 0, 1), (0, 0.3)])
    k = new("K", 1.02)
    k.stem(0)
    k.diag(T * 1.0, CAP * 0.40, k.w - slant * 0.56, CAP, slant * 1.12)
    k.diag(k.w - slant * 0.54, 0, k.w * 0.40, CAP * 0.60, slant * 1.1)
    k = new("L", 0.84)
    k.stem(0)
    k.bar(0, 0, 1)
    k = new("M", 1.26)
    k.stem(0)
    k.stem(1)
    k.diag(k.w / 2 - T * 0.12, CAP * 0.2, T * 0.62, CAP, slant * 1.05)
    k.diag(k.w / 2 + T * 0.12, CAP * 0.2, k.w - T * 0.62, CAP, slant * 1.05)
    k = new("N", 1.06)
    k.stem(0)
    k.stem(1)
    k.diag(k.w - T * 0.66, 0, T * 0.66, CAP, slant * 1.12)
    k = new("O", 1.06)
    k.path([(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)], True)
    k = new("P", 0.98)
    k.stem(0)
    k.path([(0, 1), (1, 1, 1), (1, 0.42, 1), (0, 0.42)])
    k = new("Q", 1.06)
    k.path([(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)], True)
    k.diag(k.w * 0.97, -CAP * 0.09, k.w * 0.66, CAP * 0.3, slant)
    k = new("R", 1.0)
    k.stem(0)
    k.path([(0, 1), (1, 1, 1), (1, 0.42, 1), (0, 0.42)])
    k.diag(k.w - slant * 0.44, 0, k.w * 0.55, CAP * 0.42, slant * 1.05)
    k = new("S", 1.0)
    k.path([(1, 0.72), (1, 1, 1), (0, 1, 1), (0, M, 1), (1, M, 1), (1, 0, 1), (0, 0, 1), (0, 0.28)])
    k = new("T", 0.98)
    k.stem(0.5)
    k.bar(1, 0, 1)
    k = new("U", 1.03)
    k.path([(0, TOP), (0, 0, 1), (1, 0, 1), (1, TOP)])
    k = new("V", 1.06)
    k.diag(k.w / 2 - top / 2, 0, slant / 2, CAP, slant)
    k.diag(k.w / 2 + top / 2, 0, k.w - slant / 2, CAP, slant)
    k = new("W", 1.5)
    q = k.w / 4
    k.diag(q + T * 0.06, 0, slant / 2, CAP, slant)
    k.diag(q + T * 0.2, 0, k.w / 2 - T * 0.1, CAP * 0.94, slant * 0.96)
    k.diag(k.w - q - T * 0.2, 0, k.w / 2 + T * 0.1, CAP * 0.94, slant * 0.96)
    k.diag(k.w - q - T * 0.06, 0, k.w - slant / 2, CAP, slant)
    k = new("X", 1.04)
    k.diag(slant * 0.56, 0, k.w - slant * 0.56, CAP, slant * 1.12)
    k.diag(k.w - slant * 0.56, 0, slant * 0.56, CAP, slant * 1.12)
    k = new("Y", 1.04)
    k.stem(0.5, None, 0.42)
    k.diag(k.w / 2, CAP * 0.34, slant * 0.54, CAP, slant * 1.08)
    k.diag(k.w / 2, CAP * 0.34, k.w - slant * 0.54, CAP, slant * 1.08)
    k = new("Z", 0.96)
    k.bar(1, 0, 1)
    k.bar(0, 0, 1)
    k.diag(slant * 0.62, t * 0.6, k.w - slant * 0.62, CAP - t * 0.6, slant * 1.24)

    # Figures all take the same room, so a changing number does not jump about.
    F = W * 0.98
    k = new("0", width=F)
    k.path([(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)], True)
    k = new("1", width=F)
    cx = F * 0.56
    k.box(cx - T / 2, 0, cx + T / 2, CAP)
    k.poly([(cx - T / 2 + 2, CAP), (cx - T / 2 + 2, CAP - t * 1.25), (cx - T * 1.75, CAP - t * 1.95), (cx - T * 1.75, CAP - t * 0.75)])
    k = new("2", width=F)
    k.path([(0, 0.7), (0, 1, 1), (1, 1, 1), (1, M, 1), (0, M, 1), (0, 0), (1, 0)])
    k.box(F - T, 0, F, t)
    k = new("3", width=F)
    k.path([(0, 0.74), (0, 1, 1), (1, 1, 1), (1, 0, 1), (0, 0, 1), (0, 0.26)])
    k.box(F * 0.3, k.y(M) - t / 2, F - T / 2, k.y(M) + t / 2)
    k = new("4", width=F)
    k.path([(0.0, TOP), (0.0, 0.3), (1, 0.3)])
    k.box(F * 0.62, 0, F * 0.62 + T, CAP * 0.66)
    k.box(F - T, k.y(0.3) - t / 2, F, k.y(0.3) + t / 2)
    k = new("5", width=F)
    k.path([(1, 1), (0, 1), (0, 0.56), (1, 0.56, 1), (1, 0, 1), (0, 0, 1), (0, 0.26)])
    k.box(F - T, CAP - t, F - T * 0.15, CAP)
    k = new("6", width=F)
    k.path([(0, 0, 1), (1, 0, 1), (1, 0.56, 1), (0, 0.56, 1)], True)
    k.path([(1, 0.76), (1, 1, 1), (0, 1, 1), (0, 0.24)])
    k = new("7", width=F)
    k.bar(1, 0, 1)
    k.diag(F * 0.34, 0, F - slant * 0.6, CAP - t * 0.5, slant * 1.15)
    k = new("8", width=F)
    k.path([(0, 0, 1), (1, 0, 1), (1, 0.52, 1), (0, 0.52, 1)], True)
    k.path([(0.04, 0.52, 1), (0.96, 0.52, 1), (0.96, 1, 1), (0.04, 1, 1)], True)
    k = new("9", width=F)
    k.path([(0, 0.44, 1), (1, 0.44, 1), (1, 1, 1), (0, 1, 1)], True)
    k.path([(0, 0.24), (0, 0, 1), (1, 0, 1), (1, 0.76)])

    # Marks.
    d = T * 1.04
    new(".", width=d).box(0, 0, d, d)
    k = new(",", width=d)
    k.poly([(0, d), (d, d), (d, 0), (d * 0.45, -d * 0.75), (0, -d * 0.75), (d * 0.3, 0), (0, 0)])
    k = new(":", width=d)
    k.box(0, CAP * 0.12, d, CAP * 0.12 + d)
    k.box(0, CAP * 0.6, d, CAP * 0.6 + d)
    k = new(";", width=d)
    k.box(0, CAP * 0.6, d, CAP * 0.6 + d)
    k.poly([(0, d), (d, d), (d, 0), (d * 0.45, -d * 0.75), (0, -d * 0.75), (d * 0.3, 0), (0, 0)])
    new("\u00b7", width=d).box(0, CAP * 0.5 - d / 2, d, CAP * 0.5 + d / 2)
    k = new("!", width=T)
    k.box(0, 0, T, d)
    k.box(0, CAP * 0.3, T, CAP)
    k = new("?", 0.92)
    k.path([(0, 0.72), (0, 1, 1), (1, 1, 1), (1, 0.52, 1), (0.5, 0.52), (0.5, 0.3)])
    k.box(k.x(0.5) - T / 2, 0, k.x(0.5) + T / 2, d)
    for ch, w in (("-", 0.5), ("\u2010", 0.5), ("\u2013", 0.72), ("\u2014", 1.1), ("\u2212", 0.72)):
        k = new(ch, w)
        k.box(0, CAP * 0.46 - t / 2, k.w, CAP * 0.46 + t / 2)
    k = new("+", 0.76)
    k.box(0, CAP * 0.46 - t / 2, k.w, CAP * 0.46 + t / 2)
    k.box(k.w / 2 - T * 0.46, CAP * 0.46 - k.w / 2, k.w / 2 + T * 0.46, CAP * 0.46 + k.w / 2)
    k = new("=", 0.72)
    k.box(0, CAP * 0.32 - t / 2, k.w, CAP * 0.32 + t / 2)
    k.box(0, CAP * 0.62 - t / 2, k.w, CAP * 0.62 + t / 2)
    k = new("/", 0.66)
    k.diag(slant * 0.4, -CAP * 0.05, k.w - slant * 0.4, CAP * 1.05, slant * 0.8)
    k = new("\\", 0.66)
    k.diag(k.w - slant * 0.4, -CAP * 0.05, slant * 0.4, CAP * 1.05, slant * 0.8)
    new("|", width=T * 0.6).box(0, -CAP * 0.1, T * 0.6, CAP * 1.1)
    new("'", width=T * 0.8).box(0, CAP * 0.66, T * 0.8, CAP)
    g["\u2019"] = g["'"]
    k = new('"', width=T * 2.1)
    k.box(0, CAP * 0.66, T * 0.8, CAP)
    k.box(T * 1.3, CAP * 0.66, T * 2.1, CAP)
    k = new("(", 0.46)
    k.path([(1.2, 1.08), (0, 1.08, 1), (0, -0.08, 1), (1.2, -0.08)])
    k = new(")", 0.46)
    k.path([(-0.2, 1.08), (1, 1.08, 1), (1, -0.08, 1), (-0.2, -0.08)])
    k = new("&", 1.12)
    k.path([(0.72, 1, 1), (0.1, 1, 1), (0.1, 0.54, 1), (0.72, 0.54, 1)], True)
    k.path([(1.0, 0.54), (0, 0.54, 1), (0, 0, 1), (0.86, 0, 1), (0.86, 0.54)])
    small = Cut(W * 0.5, T * 0.62, t * 0.62, cut.r * 0.5, cut.gap)

    def ring(target, ox, oy, w, h):
        rr = min(cut.r * 0.8, w / 2, h / 2)
        s = Glyph(small, w)
        pts = []
        for cx2, cy2, a0 in ((w - rr, rr, -90), (w - rr, h - rr, 0), (rr, h - rr, 90), (rr, rr, 180)):
            for i in range(11):
                a = math.radians(a0 + 9 * i)
                pts.append((ox + cx2 + rr * math.cos(a), oy + cy2 + rr * math.sin(a)))
        target._add(pts)
        m = T * 0.62
        rr2 = max(rr - m, 4)
        pts = []
        for cx2, cy2, a0 in ((w - m - rr2, m + rr2, -90), (w - m - rr2, h - m - rr2, 0), (m + rr2, h - m - rr2, 90), (m + rr2, m + rr2, 180)):
            for i in range(11):
                a = math.radians(a0 + 9 * i)
                pts.append((ox + cx2 + rr2 * math.cos(a), oy + cy2 + rr2 * math.sin(a)))
        target._add(pts, hole=True)

    k = new("%", 1.45)
    rw, rh = W * 0.56, CAP * 0.5
    ring(k, 0, CAP - rh, rw, rh)
    ring(k, k.w - rw, 0, rw, rh)
    k.diag(k.w * 0.32, 0, k.w * 0.68, CAP, slant * 0.72)
    k = new("\u00b0", 0.5)
    ring(k, 0, CAP - k.w, k.w, k.w)
    k = new("#", 1.05)
    for u in (0.36, 0.68):
        k.diag(k.w * (u - 0.08), 0, k.w * (u + 0.04), CAP, slant * 0.62)
    for v in (0.3, 0.64):
        k.box(0, CAP * v - t * 0.36, k.w, CAP * v + t * 0.36)
    for ch, flip in (("<", False), (">", True), ("\u2039", False), ("\u203a", True)):
        k = new(ch, 0.56)
        a, b = (k.w - slant * 0.5, slant * 0.5) if not flip else (slant * 0.5, k.w - slant * 0.5)
        k.diag(a, CAP * 0.1, b, CAP * 0.5, slant)
        k.diag(b, CAP * 0.5, a, CAP * 0.9, slant)
    k = new("\u2026", width=d * 4.2)
    for i in range(3):
        k.box(i * d * 1.6, 0, i * d * 1.6 + d, d)
    k = new("\u00d7", 0.7)
    s = k.w
    k.diag(slant * 0.5, CAP * 0.46 - s * 0.45, s - slant * 0.5, CAP * 0.46 + s * 0.45, slant)
    k.diag(s - slant * 0.5, CAP * 0.46 - s * 0.45, slant * 0.5, CAP * 0.46 + s * 0.45, slant)
    return g


KERN = {"AV": -70, "VA": -70, "AT": -70, "TA": -70, "AY": -80, "YA": -80, "AW": -45, "WA": -45, "FA": -60, "PA": -65, "LT": -80, "LV": -80, "LY": -90, "RT": -20,
        "RV": -25, "RY": -30, "KO": -25, "TO": -10, "OA": -20, "AO": -20, "LO": -15, "F.": -90, "P.": -90, "T.": -80, "V.": -80, "Y.": -90, "7.": -60, "RA": 0, "DA": -20, "AC": -20, "AG": -20}


def u16(v): return struct.pack(">H", v & 0xFFFF)
def i16(v): return struct.pack(">h", int(v))
def u32(v): return struct.pack(">I", v & 0xFFFFFFFF)


def outline(contours):
    """The binary form of one glyph."""
    if not contours:
        return b"", (0, 0, 0, 0)
    cs = []
    for c in contours:
        pts = []
        for p in c:
            q = (round(p[0]), round(p[1]))
            if not pts or q != pts[-1]:
                pts.append(q)
        if len(pts) > 1 and pts[0] == pts[-1]:
            pts.pop()
        cs.append(pts)
    xs = [p[0] for c in cs for p in c]
    ys = [p[1] for c in cs for p in c]
    box = (min(xs), min(ys), max(xs), max(ys))
    out = i16(len(cs)) + b"".join(i16(v) for v in box)
    end = -1
    for c in cs:
        end += len(c)
        out += u16(end)
    out += u16(0)
    flags, bx, by = b"", b"", b""
    px = py = 0
    first = True
    for c in cs:
        for x, y in c:
            flags += bytes([0x01 | (0x40 if first else 0)])  # on the curve; the first says strokes overlap
            first = False
            bx += i16(x - px)
            by += i16(y - py)
            px, py = x, y
    out += flags + bx + by
    return out + b"\0" * (-len(out) % 4), box


def write(path, family, style, cut):
    glyphs = draw(cut)
    order = [None, " "] + sorted(glyphs)
    index = {ch: i for i, ch in enumerate(order) if ch}
    glyf, loca, hmtx, boxes = b"", [0], b"", []
    side = cut.gap
    for ch in order:
        if ch is None:
            data, box, adv = outline([[(60, 0), (440, 0), (440, 700), (60, 700)]]) + (500,)
            lsb = 60
        elif ch == " ":
            data, box, adv, lsb = b"", (0, 0, 0, 0), int(cut.w * 0.5), 0
        else:
            gl = glyphs[ch]
            s = side * (0.45 if ch in "AVWXYT" else (0.7 if ch in "FJLPKRE.,:" else 1.0))
            moved = [[(x + s, y) for x, y in c] for c in gl.contours]
            data, box = outline(moved)
            adv = int(round(gl.w + s * 2))
            lsb = box[0]
        glyf += data
        loca.append(len(glyf))
        hmtx += u16(adv) + i16(lsb)
        boxes.append((box, adv))
    chars = {ord(ch): i for ch, i in index.items()}
    for ch, i in list(index.items()):
        if "A" <= ch <= "Z":
            chars[ord(ch.lower())] = i
    chars[0xA0] = index[" "]
    # cmap, format 4.
    codes = sorted(chars)
    segs = []
    for c in codes:
        if segs and c == segs[-1][1] + 1 and chars[c] - c == segs[-1][2]:
            segs[-1][1] = c
        else:
            segs.append([c, c, chars[c] - c])
    segs.append([0xFFFF, 0xFFFF, 1])
    n = len(segs)
    sr = 2 * 2 ** int(math.log2(n))
    sub = u16(n * 2) + u16(sr) + u16(int(math.log2(sr / 2))) + u16(n * 2 - sr)
    sub += b"".join(u16(s[1]) for s in segs) + u16(0) + b"".join(u16(s[0]) for s in segs) + b"".join(u16(s[2]) for s in segs) + u16(0) * n
    cmap = u16(0) + u16(1) + u16(3) + u16(1) + u32(12) + u16(4) + u16(len(sub) + 6) + u16(0) + sub
    xs0 = min(b[0][0] for b in boxes)
    ys0 = min(b[0][1] for b in boxes)
    xs1 = max(b[0][2] for b in boxes)
    ys1 = max(b[0][3] for b in boxes)
    head = u32(0x00010000) * 2 + u32(0) + u32(0x5F0F3CF5) + u16(0x000B) + u16(EM) + struct.pack(">qq", 3849984000, 3849984000)
    head += i16(xs0) + i16(ys0) + i16(xs1) + i16(ys1) + u16(1 if "Bold" in style else 0) + u16(8) + i16(2) + i16(1) + i16(0)
    asc, desc = 900, -220
    widest = max(b[1] for b in boxes)
    hhea = u32(0x00010000) + i16(asc) + i16(desc) + i16(0) + u16(widest) + i16(0) + i16(0) + i16(xs1) + i16(1) + i16(0) * 6 + i16(0) + u16(len(order))
    most_pts = max(sum(len(c) for c in glyphs[ch].contours) for ch in glyphs)
    maxp = u32(0x00010000) + u16(len(order)) + u16(most_pts) + u16(max(len(glyphs[ch].contours) for ch in glyphs)) + u16(0) * 2 + u16(2) + u16(0) * 8
    names = {0: "Made for the game Farther. CC0.", 1: family, 2: "Regular", 3: family + " " + style, 4: family + " " + style, 5: "Version 1.000", 6: (family + "-" + style).replace(" ", ""), 13: "CC0 1.0", 16: family, 17: style}
    recs, text = b"", b""
    for i in sorted(names):
        raw = names[i].encode("utf-16-be")
        recs += u16(3) + u16(1) + u16(0x409) + u16(i) + u16(len(raw)) + u16(len(text))
        text += raw
    name = u16(0) + u16(len(names)) + u16(6 + 12 * len(names)) + recs + text
    avg = int(sum(b[1] for b in boxes) / len(boxes))
    os2 = u16(4) + i16(avg) + u16(700 if "Bold" in style else 500) + u16(5) + u16(0) + i16(650) * 2 + i16(0) + i16(75) + i16(650) * 2 + i16(0) + i16(480) + i16(50) + i16(300) + i16(0)
    os2 += b"\0" * 10 + u32(3) + u32(0) * 3 + b"FRTH" + u16(0x0040) + u16(32) + u16(0x203A) + i16(asc) + i16(desc) + i16(0) + u16(asc) + u16(-desc) + u32(1) + u32(0) + i16(CAP) + i16(CAP) + u16(0) + u16(32) + u16(2)
    post = u32(0x00030000) + u32(0) + i16(-100) + i16(50) + u32(0) * 5
    scale = cut.w / 640.0
    pairs = sorted(((index[p[0]], index[p[1]], int(v * scale)) for p, v in KERN.items() if p[0] in index and p[1] in index and v))
    np_ = len(pairs)
    srk = 6 * 2 ** int(math.log2(np_))
    kern = u16(0) + u16(1) + u16(0) + u16(14 + 6 * np_) + u16(1) + u16(np_) + u16(srk) + u16(int(math.log2(srk / 6))) + u16(np_ * 6 - srk) + b"".join(u16(a) + u16(b) + i16(v) for a, b, v in pairs)
    tables = {b"OS/2": os2, b"cmap": cmap, b"glyf": glyf, b"head": head, b"hhea": hhea, b"hmtx": hmtx, b"kern": kern, b"loca": b"".join(u32(v) for v in loca), b"maxp": maxp, b"name": name, b"post": post}

    def total(data):
        data += b"\0" * (-len(data) % 4)
        return sum(struct.unpack(">%dI" % (len(data) // 4), data)) & 0xFFFFFFFF

    nt = len(tables)
    p2 = 2 ** int(math.log2(nt))
    out = u32(0x00010000) + u16(nt) + u16(p2 * 16) + u16(int(math.log2(p2))) + u16(nt * 16 - p2 * 16)
    offset = 12 + nt * 16
    body = b""
    for tag in sorted(tables):
        data = tables[tag]
        out += tag + u32(total(data)) + u32(offset + len(body)) + u32(len(data))
        body += data + b"\0" * (-len(data) % 4)
    font = out + body
    adjust = (0xB1B0AFBA - total(font)) & 0xFFFFFFFF
    at = font.index(u32(0x5F0F3CF5)) - 4
    font = font[:at] + u32(adjust) + font[at + 4:]
    with open(path, "wb") as f:
        f.write(font)
    print("%s: %d glyphs, %d kB" % (os.path.basename(path), len(order), len(font) // 1024))


def write_logo(path, cut, word, recede, horizon):
    """The name of the game running away to a point on the horizon, as an SVG picture."""
    glyphs = draw(cut)
    x, shapes = 0.0, []
    for i, ch in enumerate(word):
        gl = glyphs[ch]
        if i:
            x += cut.gap * 1.5 + KERN.get(word[i - 1] + ch, 0) * 0.9
        shapes += [[(px + x, py) for px, py in c] for c in gl.contours]
        x += gl.w
    k = recede / x

    def far(px, py):
        d = 1.0 / (1.0 + k * px)
        return px * d, (horizon * CAP - py) * d

    out = []
    for c in shapes:
        pts = []
        # Long edges are cut up, because a straight line stays straight but its middle moves.
        for a, b in zip(c, c[1:] + c[:1]):
            pts.append(far(*a))
        out.append("M" + "L".join("%.1f %.1f" % p for p in pts) + "Z")
    x1 = far(x, 0)[0]
    top, bottom = far(0, CAP)[1], far(0, 0)[1]
    pad = 6
    w, h = x1 + pad * 2, bottom - top + pad * 2
    svg = "<svg xmlns='http://www.w3.org/2000/svg' width='%.0f' height='%.0f' viewBox='%.1f %.1f %.1f %.1f'><path fill='#fff' fill-rule='nonzero' d='%s'/></svg>\n" % (w, h, -pad, top - pad, w, h, "".join(out))
    with open(path, "w") as f:
        f.write(svg)
    print("%s: %d by %d, horizon %.3f of the way down" % (os.path.basename(path), w, h, (pad - top) / h))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    write(os.path.join(OUT, "farther_wide.ttf"), "Farther Wide", "Bold", Cut(700, 152, 128, 150, 52))
    write(os.path.join(OUT, "farther_bold.ttf"), "Farther", "Bold", Cut(520, 118, 104, 122, 46))
    write(os.path.join(OUT, "farther_medium.ttf"), "Farther", "Medium", Cut(500, 82, 76, 122, 52))
    write_logo(os.path.join(OUT, "..", "logo.svg"), Cut(700, 158, 132, 150, 50), "FARTHER", 1.05, 0.46)
