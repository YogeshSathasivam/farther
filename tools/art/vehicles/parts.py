"""Things fixed to the outside: lamp innards, mirrors, handles, wipers, plates, exhausts, wings."""
from surf import *


def on_front(b, x, z, front=True):
    """The y of the body surface seen from straight ahead (or behind) at x, z."""
    x, z = np.atleast_1d(A(x, float)), np.atleast_1d(A(z, float))
    y = np.full(x.shape, b.y0 + .05 if front else b.y1 - .05)
    s = -1 if front else 1
    for _ in range(160):
        d = b.outer(x, y, z)
        y = y + s * np.clip(d, 0, .02) * .8
    return y


def on_side(b, y, z):
    y, z = np.atleast_1d(A(y, float)), np.atleast_1d(A(z, float))
    x = np.full(y.shape, b.W / 2 + .12)
    for _ in range(120):
        x = x - np.clip(b.outer(x, y, z), 0, .02) * .8
    return x


def on_top(b, x, y):
    x, y = np.atleast_1d(A(x, float)), np.atleast_1d(A(y, float))
    z = np.full(x.shape, b.H + .05)
    for _ in range(200):
        z = z - np.clip(b.outer(x, y, z), 0, .02) * .8
    return z


def tube(piece, mat, path, r, sides=8, flat=1.0, ao=1.0):
    """A rod along a path; `flat` squashes it vertically."""
    p = A(path, float)
    d = unit(np.gradient(p, axis=0))
    up = np.tile([0, 0, 1.0] if np.abs(d[:, 2]).min() < .95 else [0, 1.0, 0], (len(p), 1))
    a = unit(np.cross(d, up))
    c = np.cross(a, d)
    th = np.linspace(0, 2 * np.pi, sides + 1)
    v = (p[:, None] + (a[:, None] * np.cos(th)[None, :, None] + c[:, None] * (np.sin(th) * flat)[None, :, None]) * r).reshape(-1, 3)
    n = unit((a[:, None] * np.cos(th)[None, :, None] * flat + c[:, None] * np.sin(th)[None, :, None]).reshape(-1, 3))
    m = sides + 1
    i, j = np.meshgrid(np.arange(len(p) - 1), np.arange(sides), indexing="ij")
    q = (i * m + j).ravel()
    t = np.vstack([np.stack([q, q + m, q + 1], 1), np.stack([q + 1, q + m, q + m + 1], 1)])
    fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
    fl = (fn * n[t].sum(1)).sum(1) < 0
    t[fl] = t[fl][:, ::-1]
    piece.add(mat, v, n, t, None, np.full(len(v), ao))


def quad(piece, mat, c, right, up, uv=True):
    """A flat sheet with coordinates from 0 to 1, facing right x up."""
    c, r, u = A(c, float), A(right, float), A(up, float)
    v = np.stack([c - r - u, c + r - u, c + r + u, c - r + u])
    n = np.tile(unit(np.cross(r, u)[None]), (4, 1))
    piece.add(mat, v, n, A([[0, 1, 2], [0, 2, 3]]), A([[0, 0], [1, 0], [1, 1], [0, 1.0]]))


def lamps(b, piece):
    """Fills the lamp boxes. Entries: ("ball", x, z, r) or ("bar", material, [(x, z)...], r) and so on."""
    half = Piece("half")
    for front, items in ((True, b.D.get("head_in", [])), (False, b.D.get("tail_in", []))):
        s = -1.0 if front else 1.0
        for it in items:
            if it[0] == "ball":
                _, x, z, r = it[:4]
                deep = it[4] if len(it) > 4 else .035
                y = on_front(b, x, z, front)[0] + s * deep
                prof = [(r * 1.28, .008), (r * 1.22, .012), (r * 1.10, .004), (r * 1.04, -.012)]
                v, n, t, uv = lathe(prof, 32, "y")
                if front and (n[:, 1]).sum() < 0 or not front and n[:, 1].sum() > 0:
                    n, t = -n, t[:, ::-1]
                if deep >= 0:
                    half.add("chrome_dark", v * [1, -s, 1] + [x, y, z], n * [1, -s, 1], t[:, ::-1] if s > 0 else t, uv)
                k = np.linspace(0, np.pi / 2, 9)
                v, n, t, uv = lathe([(r * np.sin(q), r * .62 * np.cos(q) - .012) for q in k], 28, "y")
                n = unit(v * [1, 2.2, 1] + [0, .03, 0])
                fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
                if (fn * n[t[:, 0]]).sum() < 0:
                    t = t[:, ::-1]
                if s > 0:
                    v, n, t = v * [1, -1, 1], n * [1, -1, 1], t[:, ::-1]
                half.add(it[5] if len(it) > 5 else ("headlight" if front else "taillight"), v + [x, y, z], n, t, uv)
            elif it[0] == "bar":
                _, mat, pts, r = it[:4]
                deep = it[4] if len(it) > 4 else .022
                p = bspline(pts, 6) if len(pts) > 2 else np.linspace(pts[0], pts[1], 12)
                y = on_front(b, p[:, 0], p[:, 1], front) + s * deep
                tube(half, mat, np.stack([p[:, 0], y, p[:, 1]], 1), r, 8, it[5] if len(it) > 5 else 1.0)
            elif it[0] == "cells":  # a grid of small square lights
                _, mat, x0, x1, z0, z1, nx, nz = it[:8]
                deep = it[8] if len(it) > 8 else .03
                for i in range(nx):
                    for j in range(nz):
                        x, z = x0 + (x1 - x0) * (i + .5) / nx, z0 + (z1 - z0) * (j + .5) / nz
                        y = on_front(b, x, z, front)[0] + s * deep
                        hx, hz = (x1 - x0) / nx * .40, (z1 - z0) / nz * .40
                        f = lambda X, Y, Z: box(X, Y, Z, (x, y, z), (hx, .008, hz), .005)
                        solid(half, mat, f, (x - hx - .01, y - .02, z - hz - .01), (x + hx + .01, y + .02, z + hz + .01), min(hx, hz) / 2.2, relax=0)
    mirror(half)
    for m, i in half.parts.items():
        piece.parts.setdefault(m, []).extend(i)


def mirrors(b, piece, light=False):
    o = b.D.get("mirror", {})
    if o is None:  # a vehicle that hangs its own
        return
    d = o.get("at", 1.85)
    y = b.y0 - d
    z = b.belt(A(y)) + o.get("rise", .085)
    root = on_side(b, y - .02, z - .10)[0]
    big = o.get("size", 1.0)
    cx = root + .115 * big + o.get("out", .02)
    hx, hy, hz = .105 * big, .062 * big, o.get("tall", .066) * big
    def f(X, Yy, Z):
        # Fuller in front, cut flat behind for the glass.
        q = np.clip((Yy - y) / hy, -1, 1)
        k = np.sqrt(np.maximum(1 - np.maximum(q, 0) ** 2 * .75, .05))
        lean = (X - cx) * .10
        e = box(X, Yy, Z, (cx, y, z), (hx * 1.0, hy, hz), .038 * big)
        e = np.maximum(e, (np.sqrt((np.abs(X - cx) / hx) ** 3.0 + (np.abs(Z - z - lean) / hz) ** 3.0 + 1e-9) - k) * hz * .7)
        arm = capsule(X, Yy, Z, (root - .008, y - .005, z - .105), (cx - hx * .45, y + .005, z - hz * .55), .017, .013)
        return smin(e, arm, .03)
    s = mesh(f, (root - .06, y - hy - .03, z - .16), (cx + hx + .03, y + hy + .03, z + hz + .03), .009)
    glass = loop([(cx - hx * .82, z - hz * .62), (cx - hx * .3, z - hz * .78), (cx + hx * .5, z - hz * .74), (cx + hx * .84, z - hz * .2), (cx + hx * .82, z + hz * .6), (cx + hx * .2, z + hz * .80), (cx - hx * .5, z + hz * .72), (cx - hx * .84, z + hz * .2)])
    s.cut(lambda v: np.where(v[:, 1] < y - hy * .4, outline_distance(glass, v[:, 0], v[:, 2]), .12), "mirror", length=.008)
    s.cut(lambda v: v[:, 2] - (z - hz * o.get("black_below", .35)), "gloss_black", only="body", length=.01)
    ind = lambda v: np.maximum(np.abs(v[:, 2] - (z - hz * .10)) - .0045, np.maximum(y - hy * .5 - v[:, 1], cx + hx * .1 - v[:, 0]))
    s.cut(ind, "ind_r", only="body", length=.006)
    if light:
        s.simplify(None, .004, .20, 45.0, .60, times=40)
    else:
        s.simplify(None, SMALL, .05, 14.0, .10)
    n = unit(gradient(f, s.v))
    ao = shade(lambda X, Y, Z: np.minimum(f(X, Y, Z), b.outer(X, Y, Z)), s.v, n)
    half = Piece("m")
    for i, nm in enumerate(s.names):
        t = s.t[s.lab == i]
        if nm == "mirror":
            sunk(half, "mirror", s.v, np.tile([0, -1.0, 0], (len(s.v), 1)), t, None, None, np.tile([0, .006, 0], (len(s.v), 1)), "gap")
        else:
            half.add(nm if nm != "body" else o.get("mat", "paint"), s.v, n, t, None, ao)
    mirror(half)
    for m, i in half.parts.items():
        piece.parts.setdefault(m, []).extend(i)
    return cx, y, z


from body import sunk  # noqa: E402  (after the helpers it needs)


def handles(b, piece, light=False):
    half = Piece("h")
    for h in b.D.get("handles", []):
        d, z = h[0], h[1]
        ln = h[2] if len(h) > 2 else .10
        y = b.y0 - d
        mat = b.D.get("handle_mat", "paint")
        def f(X, Y, Z):
            s = b.outer(X, Y, Z)
            q = np.sqrt((np.maximum(np.abs(Y - y) - ln + .013, 0)) ** 2 + (Z - z) ** 2) - .014
            return smax(np.abs(s - .010) - .0075, q, .008)
        x = on_side(b, y, z)[0]
        if light:
            brick(half, mat, (x - .01, y - ln, z - .011), (x + .016, y + ln, z + .011), .006)
            continue
        solid(half, mat, f, (x - .04, y - ln - .02, z - .035), (x + .05, y + ln + .02, z + .035), .0055)
        # The hollow your fingers go in.
        def g(X, Y, Z):
            return smax(np.abs(b.outer(X, Y, Z)) - .0012, np.sqrt((np.maximum(np.abs(Y - y) - ln * .45, 0)) ** 2 + (Z - z) ** 2) - .026, .002)
        solid(half, "gap", g, (x - .04, y - ln - .02, z - .035), (x + .04, y + ln + .02, z + .035), .006, relax=0)
    mirror(half)
    for m, i in half.parts.items():
        piece.parts.setdefault(m, []).extend(i)


def wipers(b, pieces):
    """Each wiper is its own piece turning about its z axis, which points out of the glass."""
    o = b.D.get("wipers", {})
    for name, x, ln, park in o.get("arms", (("wiper_l", -.52, .56, 82), ("wiper_r", .02, .52, 82))):
        # Fit a plane to the glass the blade sweeps over.
        y_at = lambda X, Z: _screen(b, X, Z)
        zb = o.get("z", b.belt(A(b.y0 - 1.5)) + .03)
        px, pz = x, zb
        c = [(px + np.sign(park) * ln * r * np.sin(a), pz + ln * r * np.cos(a) * .55) for a in np.radians([5, 30, 55, 78]) for r in (.55, .8, 1)]
        pts = A([(cx, y_at(cx, cz), cz) for cx, cz in c])
        q = np.hstack([pts[:, [0, 2]], np.ones((len(pts), 1))])
        co, *_ = np.linalg.lstsq(q, pts[:, 1], rcond=None)
        nrm = unit(A([[-co[0], 1, -co[1]]]))[0]
        if nrm[1] < 0:
            nrm = -nrm
        pivot = A([px, co[0] * px + co[1] * pz + co[2], pz]) + nrm * .012
        # The wiper's own frame in the game: x towards the car's left, y up the glass, z out of it.
        # Parked it points to the right; turning by a negative angle about z sweeps it up.
        left = unit(-A([[1.0, 0, 0]]) + nrm * nrm[0])[0]
        up = np.cross(nrm, left)
        p = Piece(name)
        a = np.radians(90 - park)
        dirv = A([-np.cos(a), np.sin(a), 0])
        tube(p, "wiper", [A([0, 0, .004]), dirv * ln * .15 + [0, 0, .016], dirv * ln * .5 + [0, 0, .018], dirv * ln * .62 + [0, 0, .010]], .007, 6, .7)
        bl = [dirv * ln * t + [0, 0, .004] for t in np.linspace(.14, 1.08, 8)]
        tube(p, "wiper", bl, .006, 6, 1.2)
        tube(p, "wiper", [q - A([0, 0, .007]) for q in bl], .0022, 4, 2.0)
        v, n, t, uv = lathe([(0, .016), (.012, .015), (.015, .008), (.015, -.03)][::-1], 14, "z")
        p.add("wiper", v, n, t, uv)
        p.origin = pivot
        own = lambda q: np.stack([q[:, 0], -q[:, 2], q[:, 1]], 1)  # so that it arrives in the frame above
        for mat in p.parts:
            p.parts[mat] = [(own(v) + pivot, own(n), uv, ao, t) for v, n, uv, ao, t in p.parts[mat]]
        game = lambda q: A([q[0], q[2], -q[1]])
        p.turn = quat(np.stack([game(left), game(up), game(nrm)], 1))
        pieces.append(p)


def _screen(b, x, z):
    y = b.y0 + .12
    for _ in range(900):
        d = b.house(A([x]), A([y]), A([z]))[0]
        if d < .0004:
            break
        y -= max(d, .0003)
    return y


def quat(m):
    w = np.sqrt(max(0, 1 + m[0, 0] + m[1, 1] + m[2, 2])) / 2
    x = np.sqrt(max(0, 1 + m[0, 0] - m[1, 1] - m[2, 2])) / 2
    y = np.sqrt(max(0, 1 - m[0, 0] + m[1, 1] - m[2, 2])) / 2
    z = np.sqrt(max(0, 1 - m[0, 0] - m[1, 1] + m[2, 2])) / 2
    return [np.copysign(x, m[2, 1] - m[1, 2]), np.copysign(y, m[0, 2] - m[2, 0]), np.copysign(z, m[1, 0] - m[0, 1]), w]


def exhausts(b, piece):
    for e in b.D.get("exhausts", []):
        x, z, r = e[:3]
        if b.kick is not None and z < .5:  # a swept up tail takes its pipes with it: they show by more than half below it
            z = max(z, float(b.kick[0](np.array([b.y1 + .08]))[0]) - .03 * (abs(x) < b.kick[1]) - r * .5)
        wide = e[3] if len(e) > 3 else 1.0
        y = on_front(b, x, z, False)[0] + (e[4] if len(e) > 4 else .0)
        prof = [(r - .004, .16), (r - .004, .004), (r - .002, .0), (r + .002, .0), (r + .004, .004), (r + .004, .12)]
        v, n, t, uv = lathe(prof, 32, "y")
        c = A([[0, 1, 0]])
        rad = v * [1, 0, 1]
        out = np.where(np.linalg.norm(rad, axis=1) > r, 1, -1)[:, None]
        n = unit(rad * out * (np.abs(v[:, 1:2]) > .002) + A([0, -1.0, 0]) * (np.abs(v[:, 1:2]) <= .002))
        fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
        fl = (fn * n[t].sum(1)).sum(1) < 0
        t[fl] = t[fl][:, ::-1]
        for s in ((1, -1) if x > 0 else (1,)):
            m = A([wide * s, 1, 1])
            piece.add("exhaust", v * m + [x * s, y - .02, z], n * [s, 1, 1], t if s > 0 else t[:, ::-1], uv, np.where(out[:, 0] < 0, .4, 1))
            v2, n2, t2, uv2 = lathe([(0, .10), (r, .10)], 20, "y")
            piece.add("gap", v2 * m + [x * s, y - .02, z], np.tile([0, -1.0, 0], (len(v2), 1)), np.vstack([t2, t2[:, ::-1]]))


def plates(b, piece, light=False):
    for key, front in (("plate_front", True), ("plate_rear", False)):
        o = b.D.get(key)
        if not o:
            continue
        z, tilt = o[0], np.radians(o[1] if len(o) > 1 else 0)
        s = 1 if front else -1
        y = max(on_front(b, [0, .24, 0, .24], [z - .05, z - .05, z + .05, z + .05], front) * s) * s + s * (.006 + (o[2] if len(o) > 2 else 0))
        up = A([0, -np.sin(tilt) * s, np.cos(tilt)]) * .056
        quad(piece, "plate", (0, y + s * .004, z), A([-.26 * s, 0, 0]), up)
        if light:
            continue
        f = lambda X, Y, Z: box(X, *turn(Y, Z, y - s * .004, z, np.degrees(tilt) * s), (0, 0, 0), (.268, .006, .064), .004)
        solid(piece, "trim", f, (-.29, y - .05, z - .08), (.29, y + .05, z + .08), .012, relax=0)


def wings(b, pieces):
    """Rear wing options, hidden or shown by the game."""
    o = b.D.get("spoiler", {})
    d = o.get("at", b.L - .12)
    y = b.y0 - d
    hw = o.get("half", b.W / 2 - .16)
    z = on_top(b, 0, y)[0]
    lip = Piece("spoiler_lip")
    def f(X, Y, Z):
        ax = np.abs(X)
        zz = b.outer(X, Y, Z)
        q = (Y - y) + .10 * (ax / hw) ** 3 * -1
        h = .030 * step(-.055, .05, -q) * (1 - step(hw - .10, hw, ax))
        return smax(smax(zz - h - .002, np.abs(q) - .055, .012), ax - hw, .02)
    solid(lip, o.get("lip_mat", "carbon"), f, (-hw - .02, y - .2, z - .16), (hw + .02, y + .13, z + .09), .010, relax=1)
    pieces.append(lip)
    w = Piece("spoiler_wing")
    hz = z + o.get("rise", .24)
    ww = o.get("wing_half", b.W / 2 - .06)
    yw = y - .02
    def g(X, Y, Z):
        ax = np.abs(X)
        yy, zz = turn(Y, Z, yw, hz, -9)
        c = np.clip((yy + .13) / .26, 0, 1)
        thick = .018 * np.sqrt(np.maximum(1 - c, .0) + .02) * (.35 + c * 1.6) * .9
        camber = -.022 * (1 - (2 * c - 1) ** 2)
        d = smax(np.abs(zz - camber) - thick, np.abs(yy) - .13, .010)
        return smax(d, ax - ww, .008)
    solid(w, "carbon", g, (-ww - .02, yw - .17, hz - .08), (ww + .02, yw + .17, hz + .08), .011, relax=1)
    for s in (1, -1):
        e = lambda X, Y, Z: smax(np.abs(X - s * ww) - .005, smax(np.abs(Y - yw) - .15, np.abs(Z - hz + .02) - .06, .05), .004)
        solid(w, "carbon", e, (s * ww - .02, yw - .18, hz - .11), (s * ww + .02, yw + .18, hz + .07), .009, relax=0)
        xs = hw * .55
        zt = on_top(b, xs, yw + .02)[0]
        q = lambda X, Y, Z: smax(np.abs(X - s * xs) - .007, smax(np.abs(Y - yw - .02 - (Z - zt) * -.12) - .045, np.maximum(Z - hz + .012, zt - .03 - Z), .01), .004)
        solid(w, "gloss_black", q, (s * xs - .02, yw - .16, zt - .05), (s * xs + .02, yw + .18, hz + .02), .009, relax=0)
    pieces.append(w)


def fin(b, piece):
    """Radio aerial on the roof."""
    d = b.D.get("fin")
    if not d:
        return
    y = b.y0 - d
    z = on_top(b, 0, y)[0]
    f = lambda X, Y, Z: smax(np.sqrt((X / .022) ** 2 + (np.maximum(Z - z, 0) / .045) ** 2 + ((Y - y + (Z - z) * .5) / .075) ** 2 + 1e-9) * .022 - .022, z - .02 - Z, .002)
    solid(piece, b.D.get("fin_mat", "paint"), f, (-.04, y - .12, z - .03), (.04, y + .1, z + .07), .006)


def rails(b, piece, light=False):
    """Roof bars."""
    for d0, d1, x in b.D.get("rails", []):
        y = np.linspace(b.y0 - d0, b.y0 - d1, 14)
        lift = np.minimum(1, np.minimum(np.arange(14), np.arange(14)[::-1]) / 1.5) * .042 - .004
        for s in (1, -1):
            z = on_top(b, np.full(14, x), y) + lift
            tube(piece, b.D.get("rail_mat", "chrome_dark"), np.stack([np.full(14, x * s), y, z], 1), .014, 4 if light else 10, .75)


def towing(b, piece):
    """Bars, hooks and steps for the vehicles that work for a living."""
    for x0, y0, z0, x1, y1, z1, r, mat in b.D.get("tubes", []):
        for s in (1, -1):
            tube(piece, mat, np.linspace([x0 * s, b.y0 - y0, z0], [x1 * s, b.y0 - y1, z1], 5), r, 12)
