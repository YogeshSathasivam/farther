"""Working parts under and behind lorries, buses and trailers: rails, mudguards, tanks, air springs,
the fifth wheel, air lines, lamp boards, reflecting tape. Everything takes y forward and z up."""
from surf import *
from parts import quad, tube


def rail(piece, mat, x, y0, y1, z0, z1, wide=.075, t=.009):
    """A pressed channel along the vehicle, on both sides, its open face inwards."""
    for s in (1, -1):
        a, b = x * s, (x - wide) * s
        brick(piece, mat, (a, y0, z0), (a - s * t, y1, z1), .003)
        brick(piece, mat, (a, y0, z1 - t), (b, y1, z1), .003)
        brick(piece, mat, (a, y0, z0), (b, y1, z0 + t), .003)


def guard(piece, mat, x0, x1, yc, zc, R, a0, a1, t=.006, lip=.035, n=22, light=False):
    """A mudguard over one side's wheels: an arc from angle a0 to a1 (0 is forwards, 90 straight up)."""
    n = 7 if light else n
    a = np.radians(np.linspace(a0, a1, n))
    c = np.stack([np.cos(a), np.sin(a)], 1)
    lo, hi = min(x0, x1), max(x0, x1)
    prof = [(lo, 0), (hi, 0)] if light else [(lo, -lip), (lo, -.004), (lo + .004, 0), (hi - .004, 0), (hi, -.004), (hi, -lip)]
    for off, flip in ((t, 1), (0, -1)):
        v, nn = [], []
        for ci in c:
            for x, d in prof:
                v.append((x, yc + ci[0] * (R + off + d), zc + ci[1] * (R + off + d)))
                nn.append((0, ci[0] * flip, ci[1] * flip))
        v, nn = A(v), A(nn, float)
        m = len(prof)
        i, j = np.meshgrid(np.arange(n - 1), np.arange(m - 1), indexing="ij")
        q = (i * m + j).ravel()
        tri = np.vstack([np.stack([q, q + m, q + 1], 1), np.stack([q + 1, q + m, q + m + 1], 1)])
        piece.add(mat, v, nn, tri, None, np.full(len(v), 1.0 if flip > 0 else .35))


def drum(piece, mat, a, b, r, n=28, dish=.25, cap=None):
    """A round tank or roller from a to b, along x or y, with domed ends."""
    a, b = A(a, float), A(b, float)
    ax = int(np.abs(b - a).argmax())
    ln = b[ax] - a[ax]
    q = np.linspace(0, np.pi / 2, 7)
    e = r * dish
    prof = [(r * np.sin(k), -e * np.cos(k) + e) for k in q] + [(r * np.cos(k), abs(ln) - e + e * np.sin(k)) for k in q]
    v, nn, t, uv = lathe(prof, n, "xy"[ax] if ax < 2 else "z")
    if (nn * (v - v.mean(0))).sum() < 0:
        nn = -nn
    piece.add(mat, v * 1.0 + np.minimum(a, b), nn, t, uv)


def swept(piece, mat, path, prof):
    """A closed profile of (forward, up) steps carried along a path across the vehicle, with its ends shut."""
    p = A(path, float)
    m, k = len(p), len(prof)
    for i in range(k):
        a, b = A([0, *prof[i]], float), A([0, *prof[(i + 1) % k]], float)
        v = np.vstack([p + a, p + b])
        n = unit(np.cross(np.gradient(p, axis=0), np.tile(b - a, (m, 1))))
        j = np.arange(m - 1)
        t = np.vstack([np.stack([j, j + 1, j + m], 1), np.stack([j + 1, j + m + 1, j + m], 1)])
        mid = A([0, *np.mean(prof, 0)])
        if (n[m // 2] @ ((a + b) / 2 - mid)) < 0:
            n = -n
        if np.cross(v[t[0, 1]] - v[t[0, 0]], v[t[0, 2]] - v[t[0, 0]]) @ n[0] < 0:
            t = t[:, ::-1]
        piece.add(mat, v, np.vstack([n, n]), t)
    for e, s in ((0, -1.0), (m - 1, 1.0)):
        v = p[e] + np.hstack([np.zeros((k, 1)), A(prof, float)])
        t = A([[0, j, j + 1] for j in range(1, k - 1)])
        piece.add(mat, v, np.tile([s, 0, 0], (k, 1)), np.vstack([t, t[:, ::-1]]))


def air_tanks(piece, x, y, z, n=2, r=.105, ln=.62, mat="frame"):
    for k in range(n):
        drum(piece, mat, (x - ln / 2, y - k * (r * 2 + .03), z), (x + ln / 2, y - k * (r * 2 + .03), z), r, 22)
        for q in (-.2, .2):
            tube(piece, "metal_dark", [(x + q, y - k * (r * 2 + .03) + (r + .003) * np.cos(a), z + (r + .003) * np.sin(a)) for a in np.linspace(0, 2 * np.pi, 17)], .006, 5)


def bellows(piece, x, y, z0, z1, r=.13):
    """An air spring."""
    m = (z0 + z1) / 2
    h = (z1 - z0) / 2
    prof = [(0, -h), (r * .62, -h), (r * .70, -h * .86), (r, -h * .55), (r * .96, -h * .12), (r * .84, 0), (r * .96, h * .12), (r, h * .55), (r * .72, h * .9), (0, h * .92)]
    v, n, t, uv = lathe(prof, 24, "z")
    if (n * v).sum() < 0:
        n = -n
    piece.add("hose_black", v + [x, y, m], n, t, uv)


def axle(piece, y, z, half, drive=True, r=.075):
    f = lambda X, Y, Z: smin(smax(np.sqrt((Y - y) ** 2 + (Z - z) ** 2) - r, np.abs(X) - half, .01), np.sqrt((X * .9) ** 2 + (Y - y) ** 2 + (Z - z) ** 2) - (.205 if drive else .05), .08)
    solid(piece, "frame", f, (-half - .02, y - .24, z - .24), (half + .02, y + .24, z + .24), .030, relax=1)
    if drive:
        tube(piece, "metal_dark", [(0, y + .15, z), (0, y + .30, z + .02)], .055, 14)


def fifth_wheel(piece, y, top, light=False):
    """The greased plate that carries a trailer: a round-fronted table with a wedge cut to the lock."""
    if light:
        brick(piece, "frame", (-.46, y - .40, top - .05), (.46, y + .40, top - .005), .02)
        brick(piece, "frame", (-.42, y - .18, top - .30), (.42, y + .18, top - .05), .02)
        return
    def plate(X, Y, Z):
        u = Y - y
        ax = np.abs(X)
        out = smax(np.sqrt(X * X + (np.minimum(u + .02, 0) * .9 + np.maximum(u + .02, 0) * 1.12) ** 2) - .475, ax - .455, .03)
        out = smax(out, -u - .47, .05)
        cut = ax - .050 - .40 * np.maximum(-u - .03, 0) * 1.05  # the wedge the pin slides up
        slot = np.where(u < .035, cut, np.sqrt(X * X + (u - .035) ** 2) - .050)
        droop = .16 * np.maximum(-u - .22, 0)
        thick = np.abs(Z - (top - .024) + droop) - .024
        return smax(smax(out, -slot, .015), thick, .012)
    solid(piece, "grease", plate, (-.50, y - .52, top - .16), (.50, y + .48, top + .02), .0115, relax=2)
    web = lambda X, Y, Z: smax(box(np.abs(X), Y, Z, (.30, y, top - .105), (.014, .30, .075), .01), -(np.abs(X) - .06), .01)
    solid(piece, "frame", web, (-.36, y - .36, top - .20), (.36, y + .36, top - .02), .022, relax=0)
    brick(piece, "metal_dark", (-.17, y + .03, top - .13), (.17, y + .17, top - .05), .02)
    for s in (1, -1):  # it rocks on two brackets standing on the frame
        f = lambda X, Y, Z: smax(np.abs(X - s * .425) - .035, np.maximum(np.abs(Y - y) - .05 - .45 * np.maximum(top - .09 - Z, 0), np.maximum(Z - top + .06, top - .275 - Z)), .02)
        solid(piece, "frame", f, (s * .425 - .06, y - .22, top - .30), (s * .425 + .06, y + .22, top - .03), .018, relax=0)
        tube(piece, "metal", [(s * .37, y, top - .10), (s * .475, y, top - .10)], .026, 14)
    tube(piece, "metal", [(.12, y + .10, top - .10), (.40, y + .16, top - .105), (.62, y + .20, top - .11)], .011, 8)
    tube(piece, "metal", [(.62, y + .15, top - .11), (.62, y + .25, top - .11)], .011, 8)


def coil(piece, mat, path, r=.030, wire=.0065, turns=16, sides=6):
    """A coiled air line hanging along a path."""
    p = bspline(path, 24)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    m = turns * 12
    u = np.linspace(0, s[-1], m)
    c = np.stack([np.interp(u, s, p[:, k]) for k in range(3)], 1)
    d = unit(np.gradient(c, axis=0))
    ref = np.tile([1.0, 0, 0], (m, 1))
    ref[np.abs(d[:, 0]) > .8] = [0, 1.0, 0]
    a = unit(np.cross(d, ref))
    e = np.cross(d, a)
    q = np.linspace(0, turns * 2 * np.pi, m)[:, None]
    grow = np.clip(np.minimum(np.arange(m), np.arange(m)[::-1]) / 14.0, 0, 1)[:, None]
    tube(piece, mat, c + (a * np.cos(q) + e * np.sin(q)) * r * grow, wire, sides)


def tread_plate(piece, lo, hi, mat="galvanised"):
    brick(piece, mat, lo, hi, .004)
    nx, ny = int(abs(hi[0] - lo[0]) / .075), int(abs(hi[1] - lo[1]) / .075)
    x0, y0 = min(lo[0], hi[0]), min(lo[1], hi[1])
    z = max(lo[2], hi[2])
    for i in range(nx):
        for j in range(ny):
            cx, cy = x0 + .045 + i * .075, y0 + .045 + j * .075
            k = 1 if (i + j) % 2 else -1
            d, w = A([.020 * k, .020, 0]), A([-.005, .005 * k, 0])
            c = A([cx, cy, z + .0035])
            v = np.stack([c - d - w, c + d - w, c + d + w, c - d + w])
            piece.add(mat, v, np.tile([0, 0, 1.0], (4, 1)), A([[0, 1, 2], [0, 2, 3]]), None, np.full(4, 1.0))


def flap(piece, x0, x1, y, z0, z1, words=False):
    """A rubber mud flap."""
    brick(piece, "hose_black", (x0, y - .006, z0), (x1, y + .006, z1), .004)
    brick(piece, "metal", (x0 - .005, y - .010, z1 - .03), (x1 + .005, y + .010, z1 + .005), .004)


def tape(piece, mat, a, b, h=.050, out=(1, 0, 0), step_=.30, gap=.012):
    """Reflecting tape: short strips from a to b."""
    a, b, o = A(a, float), A(b, float), A(out, float)
    ln = np.linalg.norm(b - a)
    d = (b - a) / ln
    n = max(int(round(ln / step_)), 1)
    up = np.cross(d, o)
    up = up if np.abs(up[2]) > .5 or np.abs(d[2]) > .5 else A([0, 0, 1.0])
    up = up * np.sign((up * [.3, .2, 1]).sum())
    for k in range(n):
        c = a + d * ln * (k + .5) / n
        r = d * (ln / n - gap) / 2
        if np.dot(np.cross(r, up), o) < 0:
            r = -r
        quad(piece, mat, c + o * .0016, r, up * h / 2)


def lamp_board(piece, y, z, x0, x1, light=False, out=-1.0):
    """A strip of rear lamps on each side, from x0 out to x1: reverse, brake, tail, indicator."""
    hh = .062
    for s in (1, -1):
        lo, hi = s * x0, s * x1
        brick(piece, "frame", (lo, y, z - hh - .012), (hi, y + .06, z + hh + .012), .010)
        parts = [("reverse", .20), ("brake", .26), ("taillight", .30), ("ind_r" if s > 0 else "ind_l", .24)]
        u = x0 + .012
        w = (x1 - x0 - .024)
        for mat, share in parts:
            a, b = u, u + w * share
            if not (light and mat == "reverse"):
                if light:
                    quad(piece, mat, ((a + b) / 2 * s, y + out * .012, z), ((b - a) / 2 * .92 * (1 if out < 0 else -1), 0, 0), (0, 0, hh * .8))
                else:
                    brick(piece, mat, (a * s + s * .004, y + out * .016, z - hh), (b * s - s * .004, y + .01, z + hh), .007)
            u = b
