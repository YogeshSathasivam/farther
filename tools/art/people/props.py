"""What people carry: umbrella, stick, bags, phone, pram. Each hangs from one of the holds in people_rig.h.

    python3 -I tools/art/people/props.py <folder>

Writes the same files as build.py, with one level only, for pack.gd.
"""
import json
import math
import os
import site
import sys

sys.path.append(site.getusersitepackages())
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np  # noqa: E402

import own_cloth  # noqa: E402
import wardrobe as wd  # noqa: E402

PAGE = wd.places()[1]
HAND_R, HAND_L, UPRIGHT, BACK, GROUND = 32, 33, 34, 35, 36
CLOTH = 0


class Shape:
    def __init__(self):
        self.p, self.n, self.uv, self.code, self.f = [], [], [], [], []

    def add(self, p, f, slot, box="plain", uv=None, smooth=True, shade=1.0):
        p, f = np.asarray(p, float), np.asarray(f, int)
        if not smooth:
            uv = None if uv is None else np.asarray(uv)[f.reshape(-1)]
            p, f = p[f].reshape(-1, 3), np.arange(len(f) * 3).reshape(-1, 3)
        fn = np.cross(p[f[:, 1]] - p[f[:, 0]], p[f[:, 2]] - p[f[:, 0]])
        n = np.zeros_like(p)
        for k in range(3):
            np.add.at(n, f[:, k], fn)
        # Points in the same place share a direction.
        _, inv = np.unique(np.round(p * 1e5).astype(int), axis=0, return_inverse=True)
        inv = inv.reshape(-1)
        if smooth:
            s = np.zeros((inv.max() + 1, 3))
            np.add.at(s, inv, n)
            n = s[inv]
        n /= np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]
        x, y, s = own_cloth.BOXES[box]
        t = np.full((len(p), 2), 0.5) if uv is None else np.clip(np.asarray(uv, float), 0.03, 0.97)
        base = sum(len(a) for a in self.p)
        self.p.append(p)
        self.n.append(n)
        self.uv.append(np.column_stack([x + t[:, 0] * s, y + t[:, 1] * s]))
        self.code.append(np.tile([PAGE, CLOTH, wd.SLOT_ID[slot], int(255 * shade)], (len(p), 1)))
        self.f.append(f + base)

    def tube(self, path, radius, slot, box="plain", sides=8, caps=True, shade=1.0):
        path = np.asarray(path, float)
        radius = np.broadcast_to(np.asarray(radius, float), (len(path),))
        p, f, uv = [], [], []
        up = np.array([0.0, 0.0, 1.0])
        for i, c in enumerate(path):
            d = path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]
            d /= max(np.linalg.norm(d), 1e-9)
            a = np.cross(d, up if abs(d @ up) < 0.95 else np.array([1.0, 0, 0]))
            a /= np.linalg.norm(a)
            up = np.cross(a, d)
            for k in range(sides):
                t = 2 * math.pi * k / sides
                p.append(c + (a * math.cos(t) + up * math.sin(t)) * radius[i])
                uv.append([k / sides, i / max(len(path) - 1, 1)])
        for i in range(len(path) - 1):
            for k in range(sides):
                a, b = i * sides + k, i * sides + (k + 1) % sides
                f += [[a, b, a + sides], [b, b + sides, a + sides]]
        if caps:
            for i, turn in ((0, 1), (len(path) - 1, -1)):
                p.append(path[i])
                uv.append([0.5, 0.5])
                for k in range(sides):
                    a, b = i * sides + k, i * sides + (k + 1) % sides
                    f.append([len(p) - 1, b, a] if turn > 0 else [len(p) - 1, a, b])
        self.add(p, f, slot, box, uv, shade=shade)

    def box(self, centre, size, slot, box="plain", round_=0.3, bulge=0.0, shade=1.0, n=6):
        """A box with rounded edges: a sphere of squares pulled out to its corners."""
        p, f, uv = [], [], []
        size = np.asarray(size, float) / 2
        r = min(size) * round_
        for axis in range(3):
            for sgn in (-1, 1):
                base = len(p)
                for i in range(n + 1):
                    for j in range(n + 1):
                        q = np.zeros(3)
                        q[axis] = sgn
                        q[(axis + 1) % 3], q[(axis + 2) % 3] = 2 * i / n - 1, 2 * j / n - 1
                        inner = np.sign(q) * np.minimum(np.abs(q) * size, size - r)
                        d = q * size - inner
                        d /= max(np.linalg.norm(d), 1e-9)
                        out = inner + d * r
                        w = 1 - np.abs(q)
                        out[axis] += sgn * bulge * math.prod(max(w[k], 0) for k in range(3) if k != axis)
                        p.append(np.asarray(centre) + out)
                        uv.append([i / n, j / n])
                for i in range(n):
                    for j in range(n):
                        a, b, c, d = base + i * (n + 1) + j, base + (i + 1) * (n + 1) + j, base + (i + 1) * (n + 1) + j + 1, base + i * (n + 1) + j + 1
                        f += [[a, b, c], [a, c, d]] if sgn > 0 else [[a, c, b], [a, d, c]]
        self.add(p, f, slot, box, uv, shade=shade)


def umbrella():
    s = Shape()
    # The hand holds it near the bottom; the shaft goes up from there.
    s.tube([[0, -0.10, -0.035], [0, -0.13, -0.025], [0, -0.135, -0.008], [0, -0.12, 0], [0, 0.05, 0]], 0.011, "keep", "leather")
    s.tube([[0, 0.05, 0], [0, 0.93, 0]], 0.0045, "keep")
    top, r, ribs, rings = 0.90, 0.52, 8, 6
    p, uv, f = [], [], []
    n = ribs * 4
    for i in range(rings + 1):
        t = i / rings
        for k in range(n):
            a = 2 * math.pi * k / n
            sag = abs(math.sin(a * ribs / 2))  # cloth between two ribs hangs in
            rr = r * math.sin(t * 1.12) / math.sin(1.12) * (1 - 0.055 * sag * t * t)
            y = top - 0.24 * (1 - math.cos(t * 1.12)) / (1 - math.cos(1.12)) + 0.018 * sag * t * t
            p.append([math.cos(a) * rr, y, math.sin(a) * rr])
            uv.append([0.5 + 0.45 * t * math.cos(a), 0.5 + 0.45 * t * math.sin(a)])
    for i in range(rings):
        for k in range(n):
            a, b = i * n + k, i * n + (k + 1) % n
            f += [[a, a + n, b], [b, a + n, b + n]]
    s.add(p, f, "accent", uv=uv)
    s.tube([[0, 0.895, 0], [0, 0.95, 0]], [0.008, 0.003], "keep", sides=6)
    for k in range(ribs):
        a = 2 * math.pi * k / ribs
        s.tube([[math.cos(a) * 0.01, 0.70, math.sin(a) * 0.01], [math.cos(a) * 0.27, 0.812, math.sin(a) * 0.27]], 0.0018, "keep", sides=3, caps=False)
    return s, UPRIGHT


def stick():
    s = Shape()
    s.tube([[0, -0.80, 0], [0, -0.77, 0]], 0.013, "keep", "leather", sides=8)
    s.tube([[0, -0.77, 0], [0, -0.04, 0], [0, -0.012, 0]], [0.0085, 0.010, 0.011], "shoes", sides=8)
    s.tube([[0, -0.004, 0.055], [0, 0.004, 0.03], [0, 0.006, 0], [0, 0.0, -0.04], [0, -0.012, -0.062]], [0.009, 0.012, 0.013, 0.012, 0.008], "shoes", sides=8)
    return s, UPRIGHT


def handbag():
    s = Shape()
    s.box([0, -0.27, 0], [0.095, 0.20, 0.27], "accent", "leather", 0.55, 0.012)
    for x in (-0.026, 0.026):
        s.tube([[x, -0.17, 0.075], [x * 0.8, -0.07, 0.055], [x * 0.35, -0.006, 0.018], [x * 0.35, -0.006, -0.018], [x * 0.8, -0.07, -0.055], [x, -0.17, -0.075]], 0.0055, "accent", "leather", sides=6)
    s.box([0, -0.185, 0], [0.012, 0.014, 0.05], "keep", "plain", 0.5)
    return s, HAND_L


def shopping():
    s = Shape()
    # A paper carrier: flat sides, open at the top.
    w, d, h, top = 0.055, 0.13, 0.31, -0.145
    q = np.array([[-w, 0, -d], [w, 0, -d], [w, 0, d], [-w, 0, d]])
    p = np.concatenate([q + [0, top, 0], q * [0.92, 1, 0.97] + [0, top - h, 0]])
    f, uv = [], [[k % 2, 0.05] for k in range(4)] + [[k % 2, 0.95] for k in range(4)]
    for k in range(4):
        a, b = k, (k + 1) % 4
        f += [[a, a + 4, b], [b, a + 4, b + 4]]
    f += [[4, 6, 5], [4, 7, 6]]
    s.add(p, f, "accent", uv=uv, smooth=False)
    for x in (-w, w):
        s.tube([[x, top, 0.05], [x * 0.3, -0.01, 0.02], [x * 0.3, -0.01, -0.02], [x, top, -0.05]], 0.003, "accent", sides=5)
    return s, HAND_L


def briefcase():
    s = Shape()
    s.box([0, -0.235, 0], [0.085, 0.29, 0.39], "shoes", "leather", 0.35, 0.006)
    s.tube([[0, -0.095, 0.06], [0, -0.012, 0.045], [0, -0.004, 0], [0, -0.012, -0.045], [0, -0.095, -0.06]], 0.0095, "shoes", "leather", sides=7)
    return s, HAND_L


def backpack():
    s = Shape()
    s.box([0, -0.02, 0.185], [0.30, 0.43, 0.15], "accent", "plain", 0.75, 0.03, n=8)
    s.box([0, -0.10, 0.275], [0.23, 0.20, 0.06], "accent", "plain", 0.75, 0.012, shade=0.9)
    s.box([0, 0.185, 0.165], [0.05, 0.05, 0.02], "keep", "leather", 0.5)
    return s, BACK


def phone():
    s = Shape()
    s.box([-0.012, -0.015, -0.012], [0.0085, 0.150, 0.072], "keep", "leather", 0.9, n=3)
    return s, HAND_R


def pram():
    s = Shape()
    z = -0.86  # the middle of the carriage, in front of the person
    for x in (-0.25, 0.25):
        s.tube([[x, 1.00, -0.36], [x, 0.93, -0.42], [x, 0.52, z + 0.05], [x * 0.96, 0.16, z - 0.30]], 0.011, "keep")
        s.tube([[x, 0.60, z + 0.13], [x * 0.96, 0.17, z + 0.30]], 0.011, "keep")
        for zz, r in ((z - 0.32, 0.125), (z + 0.32, 0.15)):
            ring = [[x * 1.06, r + r * 0.88 * math.cos(a), zz + r * 0.88 * math.sin(a)] for a in np.linspace(0, 2 * math.pi, 21)]
            s.tube(ring, 0.017, "keep", "leather", sides=6, caps=False)
            for a in np.arange(5) * 2 * math.pi / 5:
                s.tube([[x * 1.06, r, zz], [x * 1.06, r + r * 0.84 * math.cos(a), zz + r * 0.84 * math.sin(a)]], 0.005, "keep", sides=4, caps=False)
    s.tube([[-0.25, 1.00, -0.36], [0.25, 1.00, -0.36]], 0.015, "keep", "leather")
    for zz, y in ((z - 0.32, 0.125), (z + 0.32, 0.15)):
        s.tube([[-0.26, y, zz], [0.26, y, zz]], 0.008, "keep", sides=6)
    # The tub, with a mattress and blanket, and its hood
    p, f, uv = [], [], []
    n = 24
    for i, (y, k) in enumerate(((0.80, 1.0), (0.70, 0.99), (0.60, 0.92), (0.545, 0.72))):
        for j in range(n):
            a = 2 * math.pi * j / n
            e = 0.62
            c, q = math.cos(a), math.sin(a)
            p.append([0.205 * k * math.copysign(abs(c) ** e, c), y, z + 0.40 * k * math.copysign(abs(q) ** e, q)])
            uv.append([j / n, i / 3])
    for i in range(3):
        for j in range(n):
            a, b = i * n + j, i * n + (j + 1) % n
            f += [[a, b, a + n], [b, b + n, a + n]]
    p.append([0, 0.545, z])
    uv.append([0.5, 0.5])
    f += [[len(p) - 1, 3 * n + j, 3 * n + (j + 1) % n] for j in range(n)]
    s.add(p, f, "accent", uv=uv)
    s.box([0, 0.775, z + 0.04], [0.37, 0.09, 0.66], "top", "knit", 0.8, 0.03, shade=0.85)
    p, f, uv = [], [], []
    m = 8
    for i in range(m + 1):
        t = math.radians(-8 + 108 * i / m)
        for j in range(13):
            a = math.pi * j / 12
            r = np.array([0.212 * math.cos(a), 0.30 * math.sin(a)])
            # The hood folds round an axis across the pram, at the far end from the pusher's view of the child.
            p.append([r[0], 0.80 + r[1] * math.sin(t) if t > 0 else 0.80, z - 0.08 - (0.06 + r[1]) * math.cos(t)])
            uv.append([j / 12, i / m])
    for i in range(m):
        for j in range(12):
            a = i * 13 + j
            f += [[a, a + 1, a + 13], [a + 1, a + 14, a + 13]]
    s.add(p, f, "accent", uv=uv)
    return s, GROUND


PROPS = [("umbrella", umbrella), ("stick", stick), ("handbag", handbag), ("shopping", shopping), ("briefcase", briefcase),
         ("backpack", backpack), ("phone", phone), ("pram", pram)]


def main():
    folder = sys.argv[1]
    os.makedirs(folder, exist_ok=True)
    for i, (name, make) in enumerate(PROPS):
        s, hold = make()
        p, n, uv = np.concatenate(s.p), np.concatenate(s.n), np.concatenate(s.uv)
        code, f = np.concatenate(s.code), np.concatenate(s.f)
        t = np.cross(n, [0.0, 1.0, 0.01])
        t /= np.maximum(np.linalg.norm(t, axis=1), 1e-9)[:, None]
        head, blob = {"name": name, "order": i, "arrays": []}, b""
        arrays = dict(p=p.astype("f4"), n=n.astype("f4"), uv=uv.astype("f4"), morph=np.zeros((len(p), 4), "f4"),
                      tan=np.column_stack([t, np.ones(len(p))]).astype("f4"), code=code.astype("u1"),
                      bones=np.tile([hold, 0, 0, 0], (len(p), 1)).astype("u1"), weights=np.tile([255, 0, 0, 0], (len(p), 1)).astype("u1"),
                      index=f[:, [0, 2, 1]].astype("i4"))
        for k, a in arrays.items():
            a = np.ascontiguousarray(a)
            head["arrays"].append([0, k, str(a.dtype), list(a.shape), len(blob)])
            blob += a.tobytes()
        json.dump(head, open(os.path.join(folder, name + ".json"), "w"))
        open(os.path.join(folder, name + ".bin"), "wb").write(blob)
        print("  %s: %d points, %d triangles" % (name, len(p), len(f)))


main()
