"""Geometry kit for the vehicle builder: smooth curves, implicit surfaces, a mesher that sits
exactly on the surface, clean cuts along outlines, and panel gaps with rolled edges.

Axes: x to the car's right, y forward, z up, metres. A surface is a function f(x, y, z) that is
negative inside and close to a true distance near zero."""
import numpy as np

A = np.asarray
SMALL = .00022  # how far small parts may stray from their true shape when simplified


# ---------------------------------------------------------------- curves

def bspline(pts, n=60, closed=False):
    """Cubic B-spline through the control polygon's hull: never wiggles. Doubled points sharpen."""
    p = A(pts, float)
    if closed:
        p = np.vstack([p[-1:], p, p[:2]])
    else:
        p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    t = np.linspace(0, 1, n, endpoint=False)[:, None]
    b = [(1 - t) ** 3 / 6, (3 * t ** 3 - 6 * t ** 2 + 4) / 6, (-3 * t ** 3 + 3 * t ** 2 + 3 * t + 1) / 6, t ** 3 / 6]
    out = [b[0] * p[i] + b[1] * p[i + 1] + b[2] * p[i + 2] + b[3] * p[i + 3] for i in range(len(p) - 3)]
    out = np.vstack(out)
    return out if closed else np.vstack([out, A(pts, float)[-1:]])


class Curve:
    """v(u) with a continuous second derivative. Points are (u, v) in rising u."""
    STEP = 0.001

    def __init__(self, pts):
        s = bspline(pts, 80)
        u, i = np.unique(s[:, 0], return_index=True)
        self.u0, self.u1 = u[0], u[-1]
        self.u = np.arange(self.u0, self.u1 + self.STEP, self.STEP)
        self.v = np.interp(self.u, u, s[i, 1])
        # Beyond the ends carry on in a straight line.
        self.s0 = (self.v[3] - self.v[0]) / (3 * self.STEP)
        self.s1 = (self.v[-1] - self.v[-4]) / (3 * self.STEP)
        self.dv = np.gradient(self.v, self.STEP)

    def __call__(self, u):
        u = A(u, float)
        v = np.interp(u, self.u, self.v)
        return v + np.where(u < self.u0, (u - self.u0) * self.s0, 0) + np.where(u > self.u1, (u - self.u1) * self.s1, 0)

    def slope(self, u):
        return np.interp(u, self.u, self.dv)


def const(v):
    return Curve([(-9, v), (0, v), (9, v)])


# ---------------------------------------------------------------- blending

def smax(a, b, k):
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.maximum(a, b) + h * h * h * k / 6


def smin(a, b, k):
    return -smax(-a, -b, k)


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * t * (t * (t * 6 - 15) + 10)


def bump(x, w):
    """1 at zero, 0 beyond w, smooth."""
    t = np.clip(1 - (x / w) ** 2, 0, 1)
    return t * t * t


def ramp(x, w):
    """Zero below zero, x above it, rounded over a width w."""
    return 0.5 * (x + np.sqrt(x * x + w * w))


def box(x, y, z, c, h, r=0.0):
    """Rounded box at centre c with half sizes h and edge radius r."""
    qx, qy, qz = np.abs(x - c[0]) - h[0] + r, np.abs(y - c[1]) - h[1] + r, np.abs(z - c[2]) - h[2] + r
    return np.sqrt(np.maximum(qx, 0) ** 2 + np.maximum(qy, 0) ** 2 + np.maximum(qz, 0) ** 2) + np.minimum(np.maximum(qx, np.maximum(qy, qz)), 0) - r


def capsule(x, y, z, a, b, r, r2=None):
    a, b = A(a, float), A(b, float)
    d = b - a
    t = np.clip(((x - a[0]) * d[0] + (y - a[1]) * d[1] + (z - a[2]) * d[2]) / (d @ d), 0, 1)
    rr = r if r2 is None else r + (r2 - r) * t
    return np.sqrt((x - a[0] - t * d[0]) ** 2 + (y - a[1] - t * d[1]) ** 2 + (z - a[2] - t * d[2]) ** 2) - rr


def turn(y, z, cy, cz, deg):
    """Coordinates in a frame at (cy, cz) tilted by deg (positive leans the top backwards)."""
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    dy, dz = y - cy, z - cz
    return dy * c + dz * s, -dy * s + dz * c


# ---------------------------------------------------------------- flat outlines

def fillet(pts, r=0.02, n=7):
    """Closed outline with rounded corners. A point may carry its own radius: (u, v, r)."""
    out = []
    m = len(pts)
    for i in range(m):
        p = A(pts[i][:2], float)
        rad = pts[i][2] if len(pts[i]) > 2 else r
        a, b = A(pts[i - 1][:2], float) - p, A(pts[(i + 1) % m][:2], float) - p
        la, lb = np.linalg.norm(a), np.linalg.norm(b)
        a, b = a / la, b / lb
        cosang = np.clip(a @ b, -1, 1)
        half = np.arccos(cosang) / 2
        if rad <= 0 or half > 1.55:
            out.append(p)
            continue
        cut = min(rad / np.tan(half), la * 0.48, lb * 0.48)
        # A quadratic-ish blend with softened ends reads better in reflections than a plain arc.
        t = np.linspace(0, 1, n)[:, None]
        p0, p1 = p + a * cut, p + b * cut
        out.extend((1 - t) ** 2 * p0 + 2 * t * (1 - t) * p + t ** 2 * p1)
    return A(out)


def loop(pts):
    """Closed smooth outline."""
    return bspline(pts, 10, True)


def outline_distance(poly, u, v, far=0.12):
    """Signed distance to a closed outline (negative inside); beyond `far` only the sign is right."""
    p = A(poly, float)
    q = np.roll(p, -1, 0)
    keep = np.linalg.norm(q - p, axis=1) > 1e-7
    p, q = p[keep], q[keep]
    lo, hi = p.min(0) - far, p.max(0) + far
    out = np.full(u.shape, far)
    near = (u > lo[0]) & (u < hi[0]) & (v > lo[1]) & (v < hi[1])
    if not near.any():
        return out
    x, y = u[near], v[near]
    best = np.full(x.shape, 1e9)
    inside = np.zeros(x.shape, bool)
    for (ax, ay), (bx, by) in zip(p, q):
        ex, ey = bx - ax, by - ay
        wx, wy = x - ax, y - ay
        t = np.clip((wx * ex + wy * ey) / (ex * ex + ey * ey), 0, 1)
        dx, dy = wx - ex * t, wy - ey * t
        np.minimum(best, dx * dx + dy * dy, out=best)
        if ay != by:
            inside ^= ((ay > y) != (by > y)) & (x < ex * (y - ay) / ey + ax)
    d = np.sqrt(best)
    out[near] = np.where(inside, -d, d)
    return out


# ---------------------------------------------------------------- mesher

def gradient(f, v, h=0.0012):
    g = np.empty_like(v)
    for k in range(3):
        a, b = v.copy(), v.copy()
        a[:, k] += h
        b[:, k] -= h
        g[:, k] = (f(*a.T) - f(*b.T)) / (2 * h)
    return g


def unit(a):
    return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-12)


def project(f, v, times=3, most=0.02, hold_x0=False):
    for _ in range(times):
        d = f(*v.T)
        g = gradient(f, v)
        s = -d / np.maximum((g * g).sum(1), 0.05)
        move = g * s[:, None]
        ln = np.linalg.norm(move, axis=1, keepdims=True)
        move *= np.minimum(1, most / np.maximum(ln, 1e-9))
        if hold_x0:
            move[np.abs(v[:, 0]) < 1e-7, 0] = 0
        v = v + move
    return v


def mesh(f, lo, hi, h, half=False, relax=2):
    """Meshes f = 0 inside a box. With half=True only x >= 0 is made, closed exactly on x = 0."""
    lo, hi = A(lo, float).copy(), A(hi, float)
    if half:
        lo[0] = -h / 2
    n = np.ceil((hi - lo) / h).astype(int) + 1
    B = 8
    nb = (n + B - 1) // B
    n = nb * B + 1
    axes = [lo[k] + np.arange(n[k]) * h for k in range(3)]
    # Coarse pass: which blocks can the surface pass through?
    c = [lo[k] + (np.arange(nb[k]) + 0.5) * B * h for k in range(3)]
    X, Y, Z = np.meshgrid(*c, indexing="ij")
    fc = f(X.ravel(), Y.ravel(), Z.ravel()).reshape(nb)
    vol = np.repeat(np.repeat(np.repeat(np.where(fc < 0, -1.0, 1.0), B, 0), B, 1), B, 2)
    vol = np.pad(vol, ((0, 1), (0, 1), (0, 1)), mode="edge").astype(np.float32)
    near = np.argwhere(np.abs(fc) < B * h * 0.5 * 1.7320508 * 1.45)
    o = np.arange(B + 1)
    ox, oy, oz = (a.ravel() for a in np.meshgrid(o, o, o, indexing="ij"))
    for s in range(0, len(near), 1500):
        b = near[s:s + 1500] * B
        ix, iy, iz = (b[:, 0:1] + ox).ravel(), (b[:, 1:2] + oy).ravel(), (b[:, 2:3] + oz).ravel()
        vol[ix, iy, iz] = f(axes[0][ix], axes[1][iy], axes[2][iz])
    neg = vol < 0
    # A cell is active when its corners disagree; its vertex starts at the mean edge crossing.
    m = neg[:-1, :-1, :-1]
    cnt = np.zeros(m.shape, np.int8)
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                cnt += neg[dx:n[0] - 1 + dx, dy:n[1] - 1 + dy, dz:n[2] - 1 + dz]
    cells = np.argwhere((cnt > 0) & (cnt < 8))
    ident = np.full(m.shape, -1, np.int64)
    ident[tuple(cells.T)] = np.arange(len(cells))
    acc, num = np.zeros((len(cells), 3)), np.zeros(len(cells))
    for ax in range(3):
        for d1 in (0, 1):
            for d2 in (0, 1):
                off = [0, 0, 0]
                off[(ax + 1) % 3], off[(ax + 2) % 3] = d1, d2
                a = cells + off
                b = a.copy()
                b[:, ax] += 1
                va, vb = vol[tuple(a.T)], vol[tuple(b.T)]
                hit = (va < 0) != (vb < 0)
                t = np.where(hit, va / np.where(hit, va - vb, 1), 0)
                p = np.array(off, float) + 0.0
                q = np.tile(p, (len(cells), 1))
                q[:, ax] += t
                acc += q * hit[:, None]
                num += hit
    v = lo + (cells + acc / num[:, None]) * h
    faces = []
    for ax in range(3):
        a1, a2 = (ax + 1) % 3, (ax + 2) % 3
        s0 = [slice(None)] * 3
        s1 = [slice(None)] * 3
        s0[ax], s1[ax] = slice(0, -1), slice(1, None)
        cross = neg[tuple(s0)] != neg[tuple(s1)]
        e = np.argwhere(cross)
        e = e[(e[:, a1] > 0) & (e[:, a2] > 0) & (e[:, a1] < n[a1] - 1) & (e[:, a2] < n[a2] - 1)]
        flip = neg[tuple(e.T)]
        quad = []
        for d1, d2 in ((1, 1), (0, 1), (0, 0), (1, 0)):
            q = e.copy()
            q[:, a1] -= d1
            q[:, a2] -= d2
            quad.append(ident[tuple(q.T)])
        quad = np.stack(quad, 1)
        quad[~flip] = quad[~flip][:, ::-1]
        faces.append(quad[(quad >= 0).all(1)])
    quads = np.vstack(faces)
    if half:
        v[np.abs(v[:, 0]) < h * 0.499, 0] *= 1
        v[cells[:, 0] == 0, 0] = 0.0
    v = project(f, v, 2, h, half)
    # Even out the spacing without leaving the surface.
    for _ in range(relax):
        s, k = np.zeros_like(v), np.zeros(len(v))
        for a, b in ((0, 1), (1, 2), (2, 3), (3, 0)):
            np.add.at(s, quads[:, a], v[quads[:, b]])
            np.add.at(s, quads[:, b], v[quads[:, a]])
            np.add.at(k, quads[:, a], 1)
            np.add.at(k, quads[:, b], 1)
        move = (s / np.maximum(k, 1)[:, None] - v) * 0.5
        g = unit(gradient(f, v))
        move -= g * (move * g).sum(1, keepdims=True)
        if half:
            move[v[:, 0] == 0, 0] = 0
        v = project(f, v + move, 1, h, half)
    v = project(f, v, 2, h, half)
    # Split each quad along its shorter diagonal.
    d02 = np.linalg.norm(v[quads[:, 0]] - v[quads[:, 2]], axis=1)
    d13 = np.linalg.norm(v[quads[:, 1]] - v[quads[:, 3]], axis=1)
    k = d02 <= d13
    q1, q2 = quads[k], quads[~k]
    tri = np.vstack([q1[:, [0, 1, 2]], q1[:, [0, 2, 3]], q2[:, [0, 1, 3]], q2[:, [1, 2, 3]]])
    return Skin(f, v, tri)


class Skin:
    """A triangle mesh lying on f = 0 whose faces carry a label. Cutting keeps every edge clean."""

    def __init__(self, f, v, tri):
        self.f, self.v, self.t = f, v, tri
        self.lab = np.zeros(len(tri), np.int32)
        self.names = ["body"]
        self.locked = np.zeros(len(v), bool)
        self._tidy()

    def _tidy(self):
        t = self.t
        ok = (t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])
        self.t, self.lab = t[ok], self.lab[ok]

    def id(self, name):
        if name not in self.names:
            self.names.append(name)
        return self.names.index(name)

    def edges(self):
        t = self.t
        e = np.vstack([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]])
        lo, hi = e.min(1), e.max(1)
        key = lo.astype(np.int64) * len(self.v) + hi
        uniq, inv = np.unique(key, return_inverse=True)
        return np.stack([uniq // len(self.v), uniq % len(self.v)], 1), inv.reshape(3, -1).T

    def _split(self, marked, pos, e, fe):
        """Splits marked edges at pos and re-triangulates the faces that own them."""
        new = np.full(len(e), -1, np.int64)
        idx = np.flatnonzero(marked)
        new[idx] = len(self.v) + np.arange(len(idx))
        self.v = np.vstack([self.v, pos])
        t, lab = self.t, self.lab
        m = new[fe]  # new vertex on edge 01, 12, 20 of each face
        cnt = (m >= 0).sum(1)
        out, ol = [t[cnt == 0]], [lab[cnt == 0]]
        src = [np.flatnonzero(cnt == 0)]
        for want in (1, 2, 3):
            rows = np.flatnonzero(cnt == want)
            if len(rows) == 0:
                continue
            tt, mm = t[rows].copy(), m[rows].copy()
            if want < 3:
                # Turn each face so the odd edge out comes first.
                odd = (mm >= 0) if want == 1 else (mm < 0)
                r = odd.argmax(1)
                ix = (np.arange(3)[None] + r[:, None]) % 3
                tt, mm = np.take_along_axis(tt, ix, 1), np.take_along_axis(mm, ix, 1)
            a, b, c = tt.T
            ab, bc, ca = mm.T
            if want == 1:
                parts = [(a, ab, c), (ab, b, c)]
            elif want == 2:  # edge ab whole
                d1 = np.linalg.norm(self.v[a] - self.v[bc], axis=1)
                d2 = np.linalg.norm(self.v[b] - self.v[ca], axis=1)
                k = d1 < d2
                parts = [(bc, c, ca), (a, np.where(k, b, b), np.where(k, bc, ca)), (np.where(k, a, b), bc, ca)]
            else:
                parts = [(a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca)]
            for p in parts:
                out.append(np.stack(p, 1))
                ol.append(lab[rows])
                src.append(rows)
        self.t, self.lab = np.vstack(out), np.concatenate(ol)
        return new

    def refine(self, near, length):
        """Halves edges longer than `length` where near(v) says so."""
        for _ in range(4):
            e, fe = self.edges()
            a, b = self.v[e[:, 0]], self.v[e[:, 1]]
            ln = np.linalg.norm(a - b, axis=1)
            k = near(self.v)
            mark = (ln > length * 1.45) & (np.minimum(k[e[:, 0]], k[e[:, 1]]) < ln * 1.1)
            if not mark.any():
                return
            mid = (a[mark] + b[mark]) / 2
            on0 = (a[mark][:, 0] == 0) & (b[mark][:, 0] == 0)
            both = self.locked[e[mark, 0]] & self.locked[e[mark, 1]]
            mid = project(self.f, mid, 2, 0.01, False)
            mid[on0, 0] = 0
            self._split(mark, mid, e, fe)
            self.locked = np.concatenate([self.locked, both])

    def cut(self, s_fn, name=None, only=None, length=0.008, reline=None):
        """Cuts along s = 0 and gives the inside (s < 0) a label. `only` limits which labels change.
        `reline(old_name)` may work out the new label from the old one instead."""
        self.refine(lambda v: np.abs(s_fn(v)), length)
        s = s_fn(self.v)
        e, fe = self.edges()
        ln = np.linalg.norm(self.v[e[:, 0]] - self.v[e[:, 1]], axis=1)
        cross = (s[e[:, 0]] < 0) != (s[e[:, 1]] < 0)
        # Slide vertices that nearly touch the line onto it, so no slivers are made.
        short = np.full(len(self.v), 1e9)
        for k in (0, 1):
            np.minimum.at(short, e[cross, k], ln[cross])
        cand = np.flatnonzero((np.abs(s) < 0.28 * short) & (short < 1e8) & ~self.locked)
        if len(cand):
            p = self.v[cand].copy()
            on0 = p[:, 0] == 0
            for _ in range(3):
                g = gradient(lambda x, y, z: s_fn(np.stack([x, y, z], 1)), p, 0.0006)
                n = unit(gradient(self.f, p))
                g -= n * (g * n).sum(1, keepdims=True)
                gg = np.maximum((g * g).sum(1), 0.04)
                mv = -g * (s_fn(p) / gg)[:, None]
                l2 = np.linalg.norm(mv, axis=1, keepdims=True)
                mv *= np.minimum(1, 0.004 / np.maximum(l2, 1e-9))
                mv[on0, 0] = 0
                p = p + mv
            p = project(self.f, p, 1, 0.003, True)
            good = np.abs(s_fn(p)) < 0.0004
            self.v[cand[good]] = p[good]
            s = s_fn(self.v)
            s[cand[good]] = 0.0
            self.locked[cand[good]] = True
        near0 = np.abs(s) < 0.00025
        s[near0] = 0
        self.locked |= near0 & (short < 1e8)
        sa, sb = s[e[:, 0]], s[e[:, 1]]
        mark = ((sa < 0) & (sb > 0)) | ((sa > 0) & (sb < 0))
        a, b = self.v[e[mark, 0]], self.v[e[mark, 1]]
        lo, hi = np.zeros(mark.sum()), np.ones(mark.sum())
        neg = sa[mark] < 0
        t = np.clip(sa[mark] / (sa[mark] - sb[mark]), 0.02, 0.98)
        for _ in range(4):  # follow the true line, not just the straight-line guess
            sm = s_fn(a + (b - a) * t[:, None])
            same = (sm < 0) == neg
            lo, hi = np.where(same, t, lo), np.where(same, hi, t)
            t = np.where(np.abs(sm) < 1e-5, t, (lo + hi) / 2)
        p = a + (b - a) * t[:, None]
        on0 = (a[:, 0] == 0) & (b[:, 0] == 0)
        p = project(self.f, p, 1, 0.003, False)
        p[on0, 0] = 0
        self._split(mark, p, e, fe)
        self.locked = np.concatenate([self.locked, np.ones(mark.sum(), bool)])
        s = np.concatenate([s, np.zeros(mark.sum())])
        m = s[self.t].sum(1) < 0
        if only is not None:
            ids = [self.id(o) for o in ([only] if isinstance(only, str) else only)]
            m &= np.isin(self.lab, ids)
        if reline is not None:
            for i in np.unique(self.lab[m]):
                nn = reline(self.names[i])
                if nn is not None:
                    self.lab[m & (self.lab == i)] = self.id(nn)
        elif name is not None:
            self.lab[m] = self.id(name)
        self._tidy()
        return self

    def relabel(self, test, name, only=None):
        """Names whole faces by their middle: test(centre) -> mask."""
        c = self.v[self.t].mean(1)
        m = test(c)
        if only is not None:
            m &= np.isin(self.lab, [self.id(o) for o in ([only] if isinstance(only, str) else only)])
        self.lab[m] = self.id(name)

    def simplify(self, field=None, tol=.00030, longest=.075, bend=11.0, dark=.07, times=26, loose=None):
        """Removes the points a smooth surface can do without. Outlines keep their shape, normals stay
        exact, and nothing moves more than about `tol` from where it was. `loose` lets labels stray further:
        label number -> (how many times `tol`, bend)."""
        if len(self.t) == 0:
            return self
        n = unit(gradient(self.f, self.v))
        shadow = shade(field or self.f, self.v, n) if dark < 1 else np.zeros(len(self.v))
        rng = np.random.default_rng(5)
        cosb = np.cos(np.radians(bend))
        still = 0
        wide = np.ones(max(len(self.names), int(self.lab.max()) + 1))
        bent = np.full(len(wide), cosb)
        for k, (more, deg) in (loose or {}).items():
            wide[k], bent[k] = more, np.cos(np.radians(deg))
        for turn_ in range(times):
            v, t, nv = self.v, self.t, len(self.v)
            limit = longest * min(1.0, .30 + .10 * turn_)
            e, fe = self.edges()
            m = len(e)
            # The two faces beside every edge and the points across from it.
            cnt = np.bincount(fe.ravel(), minlength=m)
            order = np.argsort(fe.T.ravel(), kind="stable")
            face = np.tile(np.arange(len(t)), 3)[order]
            across = t[:, [2, 0, 1]].T.ravel()[order]
            first = np.concatenate([[0], np.cumsum(cnt)[:-1]])
            last = first + cnt - 1
            f0, f1 = face[first], face[last]
            o0, o1 = across[first], across[last]
            line = (cnt != 2) | (self.lab[f0] != self.lab[f1])
            lines = np.bincount(e[line].ravel(), minlength=nv)
            # A point obeys the strictest of the faces around it.
            slack, cosv = np.full(nv, np.inf), np.full(nv, -1.0)
            for j in range(3):
                np.minimum.at(slack, t[:, j], wide[self.lab])
                np.maximum.at(cosv, t[:, j], bent[self.lab])
            slack = np.where(np.isinf(slack), 1.0, slack) * tol
            cosw = np.cos(1.3 * np.arccos(np.clip(cosv, -1, 1)))
            # Every edge may fold either way.
            u = np.concatenate([e[:, 0], e[:, 1]])
            w = np.concatenate([e[:, 1], e[:, 0]])
            i = np.tile(np.arange(m), 2)
            d = v[w] - v[u]
            ln = np.linalg.norm(d, axis=1)
            sag = np.abs((d * (n[w] - n[u])).sum(1)) / 8
            ok = (lines[u] == 0) | ((lines[u] == 2) & line[i])
            ok &= (cnt[i] <= 2) & (ln < limit) & (sag < slack[u]) & ((n[u] * n[w]).sum(1) > cosv[u]) & (np.abs(shadow[u] - shadow[w]) < dark)
            ok &= (v[u][:, 0] != 0) | (v[w][:, 0] == 0)
            # Along an outline the line itself has to stay put.
            k = np.flatnonzero(ok & (lines[u] == 2))
            if len(k):
                nb = np.zeros((nv, 2), np.int64)
                le = e[line]
                a = np.concatenate([le[:, 0], le[:, 1]])
                b = np.concatenate([le[:, 1], le[:, 0]])
                q = np.argsort(a, kind="stable")
                st = np.concatenate([[0], np.cumsum(np.bincount(a, minlength=nv))[:-1]])
                two = np.flatnonzero(lines == 2)
                nb[two, 0], nb[two, 1] = b[q][st[two]], b[q][st[two] + 1]
                other = np.where(nb[u[k], 0] == w[k], nb[u[k], 1], nb[u[k], 0])
                span = v[w[k]] - v[other]
                h = np.clip(((v[u[k]] - v[other]) * span).sum(1) / np.maximum((span * span).sum(1), 1e-12), 0, 1)
                off = np.linalg.norm(v[u[k]] - v[other] - span * h[:, None], axis=1)
                ok[k[off > slack[u[k]] * .8]] = False
            c = np.flatnonzero(ok)
            if len(c) == 0:
                break
            cost = ln[c] * rng.uniform(.6, 1.4, len(c)) + sag[c] * 40
            q = np.lexsort((cost, u[c]))
            c, cost = c[q], cost[q]
            keep = np.concatenate([[True], u[c][1:] != u[c][:-1]])
            c, cost = c[keep], cost[keep]
            to = np.full(nv, -1, np.int64)
            by = np.zeros(nv, np.int64)
            pri = np.full(nv, np.inf)
            to[u[c]], by[u[c]], pri[u[c]] = w[c], i[c], cost
            # Only neighbours that do not disturb each other move together.
            def settle():
                best = pri[t].min(1)
                lose = np.zeros(nv, bool)
                for j in range(3):
                    lose[t[pri[t[:, j]] > best, j]] = True
                return lose
            # Try the fold on every face it touches.
            keys = np.sort(e[:, 0] * nv + e[:, 1])
            for attempt in range(2):
                if attempt:
                    lose = settle()
                    pri[lose], to[lose] = np.inf, -1
                bad = np.zeros(nv, bool)
                for j in range(3):
                    r = np.flatnonzero(to[t[:, j]] >= 0)
                    if len(r) == 0:
                        continue
                    a, x, y = t[r, j], t[r, (j + 1) % 3], t[r, (j + 2) % 3]
                    z = to[a]
                    stay = (x != z) & (y != z)
                    a, x, y, z = a[stay], x[stay], y[stay], z[stay]
                    for g in (x, y):
                        key = np.minimum(g, z) * nv + np.maximum(g, z)
                        hit = keys[np.minimum(np.searchsorted(keys, key), len(keys) - 1)] == key
                        hit &= (g != o0[by[a]]) & (g != o1[by[a]])
                        bad[a[hit]] = True
                        gl = v[g] - v[z]
                        l2 = np.linalg.norm(gl, axis=1)
                        far = (l2 > limit * 1.5) | (np.abs((gl * (n[g] - n[z])).sum(1)) / 8 > slack[z]) | (np.abs(shadow[g] - shadow[z]) > dark * 1.6)
                        bad[a[far]] = True
                    nn = np.cross(v[x] - v[z], v[y] - v[z])
                    area = np.linalg.norm(nn, axis=1)
                    nn /= np.maximum(area, 1e-12)[:, None]
                    big = np.maximum(np.maximum(((v[x] - v[z]) ** 2).sum(1), ((v[y] - v[z]) ** 2).sum(1)), ((v[x] - v[y]) ** 2).sum(1))
                    was = unit(np.cross(v[x] - v[a], v[y] - v[a]))
                    turned = np.minimum(np.minimum((nn * n[x]).sum(1), (nn * n[y]).sum(1)), (nn * n[z]).sum(1)) < np.minimum(cosw[a], np.minimum(np.minimum((was * n[x]).sum(1), (was * n[y]).sum(1)), (was * n[a]).sum(1)))
                    bad[a[turned | (area < .13 * big) | ((nn * was).sum(1) < .7)]] = True
                pri[bad], to[bad] = np.inf, -1
            move = to >= 0
            done = int(move.sum())
            if done:
                self.t = np.where(move[t], to[t], t)
                self._tidy()
                used = np.unique(self.t)
                back = np.full(nv, -1, np.int64)
                back[used] = np.arange(len(used))
                self.v, self.t, self.locked = v[used], back[self.t], self.locked[used]
                n, shadow = n[used], shadow[used]
            still = still + 1 if done < nv * .004 else 0
            if still > 2 and limit >= longest:
                break
        return self

    def take(self, names):
        ids = [self.names.index(n) for n in names if n in self.names]
        t = self.t[np.isin(self.lab, ids)]
        return self.v, t


# ---------------------------------------------------------------- finished pieces

class Piece:
    """A named mesh made of parts with materials: positions, normals, flat coordinates and shade."""

    def __init__(self, name):
        self.name = name
        self.parts = {}
        self.origin = np.zeros(3)
        self.turn = None

    def add(self, mat, v, n, t, uv=None, ao=None):
        if len(t) == 0:
            return
        used, inv = np.unique(t, return_inverse=True)
        v, n = v[used], n[used]
        uv = box_uv(v, n) if uv is None else uv[used]
        ao = np.ones(len(used)) if ao is None else ao[used]
        t = inv.reshape(-1, 3)
        fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
        back = (fn * (n[t[:, 0]] + n[t[:, 1]] + n[t[:, 2]])).sum(1) < 0
        t[back] = t[back][:, ::-1]  # every face looks the way its normals point
        self.parts.setdefault(mat, []).append((v, n, uv, ao, t))

    def merged(self):
        for mat, items in self.parts.items():
            base, vs, ns, us, as_, ts = 0, [], [], [], [], []
            for v, n, uv, ao, t in items:
                vs.append(v); ns.append(n); us.append(uv); as_.append(ao); ts.append(t + base)
                base += len(v)
            yield mat, np.vstack(vs), np.vstack(ns), np.vstack(us), np.concatenate(as_), np.vstack(ts)

    def join(self, same):
        """Gives parts whose materials look the same one material: every material is a draw call of its own."""
        for mat, other in same.items():
            if mat in self.parts:
                self.parts.setdefault(other, []).extend(self.parts.pop(mat))

    def triangles(self):
        return sum(len(t) for items in self.parts.values() for *_, t in items)


def box_uv(v, n):
    """Flat coordinates in metres, from whichever side the surface faces."""
    a = np.abs(n)
    k = a.argmax(1)
    uv = np.empty((len(v), 2))
    for i, (p, q) in enumerate(((1, 2), (0, 2), (0, 1))):
        m = k == i
        uv[m, 0], uv[m, 1] = v[m, p], v[m, q]
    return uv


def rim(v, t, n):
    """Open edges of a patch, each with the direction (in the surface) that points into it."""
    e = np.vstack([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]])
    key = np.minimum(e[:, 0], e[:, 1]).astype(np.int64) * (len(v) + 1) + np.maximum(e[:, 0], e[:, 1])
    _, inv, cnt = np.unique(key, return_inverse=True, return_counts=True)
    b = e[cnt[inv] == 1]
    d = unit(v[b[:, 1]] - v[b[:, 0]])
    into = np.zeros_like(v)
    for k in (0, 1):
        np.add.at(into, b[:, k], np.cross(n[b[:, k]], d))
    k = np.unique(b)
    w = np.zeros_like(v)
    w[k] = unit(into[k])
    # Widen at corners so the gap keeps its width.
    c = np.zeros(len(v))
    q = np.zeros(len(v))
    for j in (0, 1):
        np.add.at(c, b[:, j], (w[b[:, j]] * unit(np.cross(n[b[:, j]], d))).sum(1))
        np.add.at(q, b[:, j], 1)
    w[k] /= np.clip(c[k] / np.maximum(q[k], 1), 0.6, 1)[:, None]
    return b, w


def strip(piece, mat, b, rows, ao=None, uv=None):
    """Joins rows of (positions, normals), all indexed like the mesh, along the edges b."""
    k, inv = np.unique(b, return_inverse=True)
    inv = inv.reshape(-1, 2)
    m = len(k)
    v = np.vstack([r[0][k] for r in rows])
    n = np.vstack([r[1][k] for r in rows])
    shade = np.repeat(np.ones(len(rows)) if ao is None else A(ao, float), m)
    t = []
    for i in range(len(rows) - 1):
        a, c = inv[:, 0] + i * m, inv[:, 1] + i * m
        a2, c2 = a + m, c + m
        t += [np.stack([a, a2, c], 1), np.stack([c, a2, c2], 1)]
    t = np.vstack(t)
    # Point every face the way its normals say.
    fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
    flip = (fn * n[t].sum(1)).sum(1) < 0
    t[flip] = t[flip][:, ::-1]
    piece.add(mat, v, n, t, uv, shade)


def mirror(piece):
    """Adds the left-hand half. Right-hand indicators become left-hand ones."""
    for mat in list(piece.parts):
        if mat == "ind_r":
            piece.parts["ind_l"] = [(v * A([-1.0, 1, 1]), n * A([-1.0, 1, 1]), uv, ao, t[:, ::-1]) for v, n, uv, ao, t in piece.parts[mat]]
            continue
        extra = []
        for v, n, uv, ao, t in piece.parts[mat]:
            s = A([-1.0, 1, 1])
            extra.append((v * s, n * s, uv * A([-1.0, 1]) , ao, t[:, ::-1]))
        piece.parts[mat] += extra
    return piece


def sided(piece, side=None):
    """Mirrors a right-hand half, or keeps it to one side ("r"), or turns it into a left-hand one ("l")."""
    if side is None:
        return mirror(piece)
    if side == "l":
        s = A([-1.0, 1, 1])
        for mat in list(piece.parts):
            piece.parts[mat] = [(v * s, n * s, uv * A([-1.0, 1]), ao, t[:, ::-1]) for v, n, uv, ao, t in piece.parts[mat]]
        if "ind_r" in piece.parts:
            piece.parts["ind_l"] = piece.parts.pop("ind_r")
    return piece


def shade(f, v, n, reach=(0.01, 0.03, 0.08, 0.18), floor=0.25):
    """How open to the sky a point is, from the surface function itself."""
    a = np.zeros(len(v))
    w = 0
    for i, r in enumerate(reach):
        p = v + n * r
        k = 0.6 ** i
        a += k * np.clip(f(*p.T) / r, 0, 1)
        w += k
    return floor + (1 - floor) * a / w


# ---------------------------------------------------------------- simple solids

def lathe(profile, n=64, axis="x"):
    """Turns (radius, along) pairs about an axis. Normals follow the profile; doubled points crease."""
    p = A(profile, float)
    seg = unit(np.diff(p, axis=0))
    nrm = np.stack([-seg[:, 1], seg[:, 0]], 1) * -1
    pts, ns = [], []
    for i in range(len(p)):
        a = nrm[i - 1] if i else nrm[0]
        b = nrm[i] if i < len(nrm) else nrm[-1]
        if a @ b > 0.82:
            pts.append(p[i]); ns.append(unit((a + b)[None])[0])
        else:
            pts += [p[i], p[i]]; ns += [a, b]
    pts, ns = A(pts), A(ns)
    ang = np.linspace(0, 2 * np.pi, n + 1)
    c, s = np.cos(ang), np.sin(ang)
    m = len(pts)
    v = np.stack([np.repeat(pts[:, 1], n + 1), np.outer(pts[:, 0], c).ravel(), np.outer(pts[:, 0], s).ravel()], 1)
    nn = np.stack([np.repeat(ns[:, 1], n + 1), np.outer(ns[:, 0], c).ravel(), np.outer(ns[:, 0], s).ravel()], 1)
    uv = np.stack([np.tile(ang / (2 * np.pi), m), np.repeat(np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]), n + 1)], 1)
    i, j = np.meshgrid(np.arange(m - 1), np.arange(n), indexing="ij")
    a = (i * (n + 1) + j).ravel()
    t = np.vstack([np.stack([a, a + 1, a + n + 1], 1), np.stack([a + 1, a + n + 2, a + n + 1], 1)])
    area = np.linalg.norm(np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]), axis=1)
    t = t[area > 1e-12]
    fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
    flip = (fn * nn[t].sum(1)).sum(1) < 0
    t[flip] = t[flip][:, ::-1]
    if axis == "y":
        v, nn = v[:, [1, 0, 2]], nn[:, [1, 0, 2]]
        t = t[:, ::-1]
    elif axis == "z":
        v, nn = v[:, [2, 1, 0]], nn[:, [2, 1, 0]]
        t = t[:, ::-1]
    return v, nn, t, uv


def solid(piece, mat, f, lo, hi, h, half=False, field=None, matrix=None, relax=2):
    """Meshes a small solid and adds it whole."""
    m = mesh(f, lo, hi, h, half, relax)
    m.simplify(field, SMALL * max(1.0, h / .009), h * 8, 15.0, .10, 14)
    n = unit(gradient(f, m.v))
    v = m.v
    ao = shade(field or f, v, n)
    piece.add(mat, v, n, m.t, None, ao)
    if half:
        s = A([-1.0, 1, 1])
        piece.add(mat, v * s, n * s, m.t[:, ::-1], None, ao)
    return m


def brick(piece, mat, lo, hi, c=.004, ao=1.0):
    """A box from lo to hi with its edges taken off by c and shaded round. 44 triangles."""
    lo, hi = np.minimum(A(lo, float), A(hi, float)), np.maximum(A(lo, float), A(hi, float))
    mid, h = (lo + hi) / 2, (hi - lo) / 2
    c = min(c, h.min() * .9)
    at, v, n = {}, [], []
    signs = [(i, j, k) for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)]
    for g in signs:
        for ax in range(3):
            q = (h - c) * g
            q[ax] = h[ax] * g[ax]
            e = np.zeros(3)
            e[ax] = g[ax]
            at[g, ax] = len(v)
            v.append(q)
            n.append(e)
    t = [[at[g, 0], at[g, 1], at[g, 2]] for g in signs]
    def four(q):
        t.extend([[q[0], q[1], q[2]], [q[0], q[2], q[3]]])
    def put(ax, val, *rest):
        g = [0, 0, 0]
        g[ax] = val
        for a_, s_ in rest:
            g[a_] = s_
        return tuple(g)
    for ax in range(3):
        p, r = (ax + 1) % 3, (ax + 2) % 3
        for s_ in (-1, 1):
            four([at[put(ax, s_, (p, i), (r, j)), ax] for i, j in ((-1, -1), (1, -1), (1, 1), (-1, 1))])
        for i in (-1, 1): # the edges that run along this axis
            for j in (-1, 1):
                a_, b_ = put(ax, -1, (p, i), (r, j)), put(ax, 1, (p, i), (r, j))
                four([at[a_, p], at[b_, p], at[b_, r], at[a_, r]])
    v, n, t = A(v, float), A(n, float), A(t)
    f = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
    wrong = (f * v[t].mean(1)).sum(1) < 0
    t[wrong] = t[wrong][:, ::-1]
    piece.add(mat, v + mid, n, t, None, np.full(len(v), ao))


# ---------------------------------------------------------------- file writer

def write_glb(path, pieces):
    """Writes pieces to a .glb in the game's axes (y up, -z forward)."""
    import json
    import struct
    nodes, meshes, mats, acc, views = [], [], [], [], []
    blob = bytearray()

    def put(arr, target, ctype, kind, limits=False):
        while len(blob) % 4:
            blob.append(0)
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": arr.nbytes, "target": target})
        blob.extend(arr.tobytes())
        a = {"bufferView": len(views) - 1, "componentType": ctype, "count": len(arr) if kind != "SCALAR" else arr.size, "type": kind}
        if limits:
            a["min"], a["max"] = arr.min(0).tolist(), arr.max(0).tolist()
        acc.append(a)
        return len(acc) - 1

    def game(a):
        return np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1).astype(np.float32)

    for p in pieces:
        prims = []
        for mat, v, n, uv, ao, t in p.merged():
            # Weld identical corners to keep the file small.
            key = np.round(np.hstack([v / 1e-5, n / 0.004, uv / 1e-4]), 0).astype(np.int64)
            _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
            t = inv.reshape(-1)[t]
            ok = (t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])
            t = t[ok]
            v, n, uv, ao = v[first], unit(n[first]), uv[first], ao[first]
            if mat not in mats:
                mats.append(mat)
            col = np.clip(np.stack([ao, ao, ao, np.ones(len(ao))], 1) * 255, 0, 255).astype(np.uint8)
            c = put(col, 34962, 5121, "VEC4")
            acc[c]["normalized"] = True
            prims.append({"attributes": {"POSITION": put(game(v - p.origin), 34962, 5126, "VEC3", True), "NORMAL": put(game(n), 34962, 5126, "VEC3"),
                          "TEXCOORD_0": put((uv * [1, -1]).astype(np.float32), 34962, 5126, "VEC2"), "COLOR_0": c},
                          "indices": put(t.astype(np.uint32).ravel(), 34963, 5125, "SCALAR"), "material": mats.index(mat)})
        if not prims:
            continue
        meshes.append({"name": p.name, "primitives": prims})
        node = {"name": p.name, "mesh": len(meshes) - 1, "translation": game(A(p.origin, float)[None])[0].tolist()}
        if p.turn is not None:
            node["rotation"] = [float(q) for q in p.turn]
        nodes.append(node)
    doc = {"asset": {"version": "2.0", "generator": "Farther vehicle builder"}, "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}],
           "nodes": nodes, "meshes": meshes, "materials": [{"name": m, "pbrMetallicRoughness": {}} for m in mats],
           "accessors": acc, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}
    j = json.dumps(doc, separators=(",", ":")).encode()
    j += b" " * (-len(j) % 4)
    while len(blob) % 4:
        blob.append(0)
    with open(path, "wb") as fh:
        fh.write(struct.pack("<III", 0x46546C67, 2, 12 + 8 + len(j) + 8 + len(blob)))
        fh.write(struct.pack("<II", len(j), 0x4E4F534A) + j)
        fh.write(struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))
