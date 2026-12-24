"""Shapes and helpers for building the vehicle models in Blender.

A car body is a lofted shell: at each station along its length a cross-section
is worked out from a few side-view and plan-view curves, and neighbouring
sections are joined. Wheel arches, glass, the cabin lining, lights and panel
lines all come from the same description, so they always fit.

Blender axes: X to the car's right, Y forwards (nose at +Y), Z up. The origin is
on the ground midway between the axles, matching the game's vehicle origin.
"""
import math
from math import sin, cos, tan, sqrt, pi, radians

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

# Points round half a cross-section, piece by piece, from the roof centre down
# and under to the floor centre.
PIECES = [("A", 10), ("B", 4), ("C", 7), ("D", 3), ("E", 10), ("F", 4), ("G", 3), ("H", 4)]
COARSE_PIECES = [("A", 4), ("B", 2), ("C", 3), ("D", 1), ("E", 4), ("F", 1), ("G", 1), ("H", 2)]
RING = sum(n for _, n in PIECES) + 1
PIECE_OF = [name for name, n in PIECES for _ in range(n)]


def lerp(a, b, t):
    return a + (b - a) * t


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


def dist2(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def toward(a, b, t):
    """The point a distance t from a towards b."""
    l = dist2(a, b)
    if l < 1e-9:
        return a
    return (a[0] + (b[0] - a[0]) / l * t, a[1] + (b[1] - a[1]) / l * t)


def bez(p0, p1, p2, t):
    u = 1.0 - t
    return (u * u * p0[0] + 2 * u * t * p1[0] + t * t * p2[0], u * u * p0[1] + 2 * u * t * p1[1] + t * t * p2[1])


def sup(t, p):
    """Quarter of a rounded square: 0 at t=0 rising steeply to 1 at t=1."""
    t = clamp(t, 0.0, 1.0)
    return (1.0 - (1.0 - t) ** p) ** (1.0 / p)


class Curve:
    """A line through points (d, value[, corner size]), with rounded corners.
    d is metres back from the nose; a negative d counts forward from the tail."""

    def __init__(self, pts, length):
        P = []
        for p in pts:
            d = p[0] if p[0] >= 0 else length + p[0]
            P.append((min(d, length), p[1], p[2] if len(p) > 2 else 0.0))
        xs, ys = [P[0][0]], [P[0][1]]
        for i in range(1, len(P) - 1):
            p0, p1, p2 = P[i - 1], P[i], P[i + 1]
            l0, l1 = dist2(p0, p1), dist2(p1, p2)
            t = min(p1[2], 0.45 * l0, 0.45 * l1)
            if t <= 1e-6:
                xs.append(p1[0])
                ys.append(p1[1])
                continue
            a, b = toward(p1, p0, t), toward(p1, p2, t)
            for k in range(9):
                q = bez(a, p1, b, k / 8.0)
                xs.append(q[0])
                ys.append(q[1])
        xs.append(P[-1][0])
        ys.append(P[-1][1])
        self.xs, self.ys = np.array(xs), np.array(ys)

    def __call__(self, d):
        return float(np.interp(d, self.xs, self.ys))

    def slope(self, d, h=0.012):
        return (self(d + h) - self(d - h)) / (2 * h)


class Body:
    def __init__(self, D, spec, y_nose=None, length=None, coarse=False):
        self.D = D
        self.coarse = coarse
        self.pieces = COARSE_PIECES if coarse else PIECES
        self.ring = sum(n for _, n in self.pieces) + 1
        self.piece_of = [name for name, n in self.pieces for _ in range(n)]
        self.count = dict(self.pieces)
        self.L = length if length is not None else spec["length"]
        self.Wh = D.get("width", spec["width"]) * 0.5
        self.clear = D.get("clearance", spec["clearance"])
        self.y_nose = y_nose if y_nose is not None else spec["wheelbase"] * 0.5 + D["oh_f"]
        self.top = Curve(D["top"], self.L)
        self.belt = Curve(D["belt"], self.L)
        self.bottom = Curve(D["bottom"], self.L)
        self.plan = Curve(D["plan"], self.L)
        self.axle_z = spec["wheel_radius"]
        self.arch_r = spec["wheel_radius"] + D.get("arch_gap", 0.07)
        self.arches = [self.y_nose - y for y in D["arch_y"]]  # as d
        self.well_in = spec["track"] * 0.5 - spec["wheel_width"] * 0.5 - D.get("well_room", 0.12)

    def y(self, d):
        return self.y_nose - d

    def shape(self, d):
        D, L = self.D, self.L
        ws = self.Wh * self.plan(d) * sup(d / D["nose_a"], D["nose_p"]) * sup((L - d) / D["tail_a"], D["tail_p"])
        v = sup(d / D["nose_av"], D["nose_pv"]) * sup((L - d) / D["tail_av"], D["tail_pv"])
        zm = lerp(D["nose_z"], D["tail_z"], d / L)
        hc = zm + (self.top(d) - zm) * v
        hs = zm + (self.belt(d) - zm) * v
        zb = zm + (self.bottom(d) - zm) * v
        zu = zm + (self.clear - zm) * v
        hs = min(hs, hc - 0.012 * v - 1e-5)
        zb = min(zb, hs - 0.05 * v - 1e-5)
        zu = min(max(zu, zb - 0.05), zb)
        return ws, hs, hc, zb, zu, v

    def arch_lip(self, d):
        """Height of the wheel arch opening at d, or None outside the arches."""
        for dc in self.arches:
            if abs(d - dc) < self.arch_r:
                return self.axle_z + sqrt(max(self.arch_r ** 2 - (d - dc) ** 2, 0.0))
        return None

    def stations(self):
        L, D = self.L, self.D
        end = D.get("end_len", 0.42)
        ds = set()
        end_n = 6 if self.coarse else 15
        for k in range(end_n):
            t = k / (end_n - 1.0)
            e = end * t * t if k > 0 else 0.0015
            ds.add(round(e, 5))
            ds.add(round(L - e, 5))
        d = end
        step = 0.22 if self.coarse else D.get("step", 0.065)
        while d < L - end:
            ds.add(round(d, 5))
            d += step
        feats = sorted(set(round(f, 5) for f in self.features()))
        # Keep feature lines exact; drop ordinary stations that crowd them.
        ds = [d for d in ds if all(abs(d - f) > (0.07 if self.coarse else 0.02) for f in feats)] + feats
        out = []
        for d in sorted(ds):
            lip = self.arch_lip(d)
            if lip is None:
                out.append((d, 0, None))
            elif d in feats:
                out.append((d, 0, lip))
        R = self.arch_r
        for dc in self.arches:
            n = 8 if self.coarse else 18
            for k in range(n + 1):
                th = pi * k / n
                out.append((dc - R * cos(th), 1 if k == 0 else 0, self.axle_z + R * sin(th)))
            out.append((dc - R, 0, None))
            out.append((dc + R, 1, None))
        # Sort by distance; at the arch ends the outside station comes first at
        # the front and last at the back.
        fixed = []
        for d, order, lip in out:
            at_rear_edge = any(abs(d - (dc + R)) < 1e-9 for dc in self.arches)
            if at_rear_edge:
                order = 1 if lip is None else 0
            fixed.append((d, order, lip))
        fixed.sort(key=lambda s: (s[0], s[1]))
        return [(d, lip) for d, _, lip in fixed]

    def features(self):
        D = self.D
        f = []
        for key in ("ws0", "ws1", "rw0", "rw1"):
            if key in D:
                f.append(D[key])
        if self.coarse:
            return f + ([D["sw0"], D["sw1"]] if "sw0" in D else [])
        if "ws0" in D:
            f += [D["ws0"] + D.get("m_cowl", 0.035), D["ws1"] - D.get("m_head", 0.035)]
        if "rw0" in D:
            f += [D["rw0"] + D.get("m_rw", 0.035), D["rw1"] - D.get("m_rw", 0.035)]
        if "sw0" in D:
            f += [D["sw0"], D["sw1"]]
        for a, b in D.get("pillars", []):
            f += [a, b]
        f += D.get("extra_stations", [])
        return f

    def section(self, d, lip=None):
        """Half a cross-section at d: RING points (x, z), from roof centre to floor centre."""
        D = self.D
        ws, hs, hc, zb, zu, v = self.shape(d)
        crown = (D["crown"] + D["sweep"] * min(abs(self.top.slope(d)), 1.3)) * v * min(1.0, ws / (0.5 * self.Wh))
        zr = max(hc - crown, hs + 0.012 * v)
        crown = hc - zr
        inset = max(D["inset_min"] * v, (zr - hs) * tan(radians(D["tumble"])))
        inset = min(inset, 0.45 * ws)
        wr = ws - inset
        override = D.get("roof_override")
        P0, Rc, S = (0.0, hc), (wr, zr), (ws, hs)
        wl = ws - D["tuck"] * v
        zl = zb if lip is None else clamp(lip, zb, hs - 0.04)
        Lp = (wl, zl)
        win = min(self.well_in, 0.75 * ws)
        if lip is None:
            Wr = (win, zu)
        else:
            Wr = (win, min(zl + 0.07, hs - 0.02))
        Ww = (win, zu)
        pts = []
        # A: across the roof (or bonnet, or glass).
        tB = min(D["r_roof"], 0.45 * wr, 0.45 * dist2(Rc, S))
        xe = max(wr - tB, 0.0)
        pa = 2.2
        nA = self.count["A"]
        prof = override(self, d, wr, hc, zr) if override else None
        for k in range(nA):
            x = xe * (k / float(nA)) ** 0.9
            z = hc - crown * (x / wr) ** pa if wr > 1e-6 else hc
            if prof is not None:
                x, z = prof(k / float(nA))
            pts.append((x, z))
        a_end = (xe, hc - crown * (xe / wr) ** pa if wr > 1e-6 else hc)
        if prof is not None:
            a_end = prof(1.0)
        b_end = toward(Rc, S, tB)
        for k in range(self.count["B"]):
            pts.append(bez(a_end, Rc, b_end, k / float(self.count["B"])))
        # C: the side glass, bowed out a little.
        tD = min(D["r_shoulder"], 0.45 * dist2(Rc, S), 0.3 * dist2(S, Lp))
        c_end = toward(S, Rc, tD)
        cl = dist2(b_end, c_end)
        nx, nz = (c_end[1] - b_end[1]), -(c_end[0] - b_end[0])
        nl = math.hypot(nx, nz) or 1.0
        bow = -0.022 * cl
        for k in range(self.count["C"]):
            s = k / float(self.count["C"])
            pts.append((lerp(b_end[0], c_end[0], s) + nx / nl * bow * sin(pi * s), lerp(b_end[1], c_end[1], s) + nz / nl * bow * sin(pi * s)))
        d_end = toward(S, Lp, tD)
        for k in range(self.count["D"]):
            pts.append(bez(c_end, S, d_end, k / float(self.count["D"])))
        # E: the body side, slightly barrelled.
        bulge = D["bulge"] * v
        for k in range(self.count["E"]):
            s = k / float(self.count["E"])
            pts.append((lerp(d_end[0], Lp[0], s) + bulge * sin(pi * s), lerp(d_end[1], Lp[1], s)))
        for k in range(self.count["F"]):
            s = k / float(self.count["F"])
            pts.append((lerp(Lp[0], Wr[0], s), lerp(Lp[1], Wr[1], s)))
        for k in range(self.count["G"]):
            s = k / float(self.count["G"])
            pts.append((lerp(Wr[0], Ww[0], s), lerp(Wr[1], Ww[1], s)))
        nH = self.count["H"]
        for k in range(nH + 1):
            s = k / float(nH)
            pts.append((lerp(Ww[0], 0.0, s), zu))
        return pts

    def face_material(self, d, piece, in_arch):
        D = self.D
        if piece == "A":
            m = 0.0 if self.coarse else 1.0
            if "ws0" in D and D["ws0"] + m * D.get("m_cowl", 0.035) < d < D["ws1"] - m * D.get("m_head", 0.035):
                return "glass"
            if "rw0" in D and D["rw0"] + m * D.get("m_rw", 0.035) < d < D["rw1"] - m * D.get("m_rw", 0.035):
                return "glass"
            for a, b in D.get("roof_glass", []):
                if a < d < b:
                    return "glass"
            for a, b, mat in D.get("deck", []):
                if a < d < b:
                    return mat
            return "paint"
        if piece == "C":
            if "sw0" in D and D["sw0"] < d < D["sw1"]:
                for a, b in D.get("pillars", []):
                    if a < d < b:
                        return "pillar"
                return "glass"
            return "paint"
        if piece in ("B", "D"):
            if "sw0" in D and D["sw0"] < d < D["sw1"] and piece == "D":
                return "pillar"
            return "paint"
        if piece == "E":
            return "paint"
        if piece in ("F", "G"):
            return "well" if in_arch else "under"
        return "under"

    def in_cabin(self, d):
        D = self.D
        return "ws0" in D and D["ws0"] - 0.02 < d < D.get("cabin_end", D.get("rw1", self.L) + 0.02)


# ---------------------------------------------------------------------------
# Mesh building
# ---------------------------------------------------------------------------

class Part:
    """One object being built: a bmesh plus the list of material names it uses."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []

    def mat(self, name):
        if name not in self.mats:
            self.mats.append(name)
        return self.mats.index(name)

    def face(self, verts, mat):
        uniq = []
        for v in verts:
            if v not in uniq:
                uniq.append(v)
        if len(uniq) < 3:
            return None
        try:
            f = self.bm.faces.new(uniq)
        except ValueError:
            return None
        f.material_index = self.mat(mat)
        f.smooth = True
        return f

    def absorb(self, other_bm, mat, matrix=None):
        """Copies another bmesh's geometry in, all in one material."""
        idx = self.mat(mat)
        new = {}
        for v in other_bm.verts:
            co = v.co if matrix is None else matrix @ v.co
            new[v] = self.bm.verts.new(co)
        flip = matrix is not None and matrix.determinant() < 0
        for f in other_bm.faces:
            vs = [new[v] for v in f.verts]
            if flip:
                vs.reverse()
            try:
                nf = self.bm.faces.new(vs)
            except ValueError:
                continue
            nf.material_index = idx
            nf.smooth = True

    def take(self, other, mapping, default="dark"):
        """Copies another part's geometry in, renaming its materials."""
        new = {}
        for v in other.bm.verts:
            new[v] = self.bm.verts.new(v.co)
        for f in other.bm.faces:
            try:
                nf = self.bm.faces.new([new[v] for v in f.verts])
            except ValueError:
                continue
            name = other.mats[f.material_index]
            nf.material_index = self.mat(mapping.get(name, default))
            nf.smooth = True

    def finish(self, materials, sharp_deg=38.0, merge=0.0):
        bm = self.bm
        if merge > 0.0:
            bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=merge)
            bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=merge * 0.5)
        th = radians(sharp_deg)
        for e in bm.edges:
            e.smooth = len(e.link_faces) != 2 or e.calc_face_angle(0.0) <= th
        me = bpy.data.meshes.new(self.name)
        bm.to_mesh(me)
        bm.free()
        for m in self.mats:
            me.materials.append(materials(m))
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        return ob


def prim_box(size, bevel=0.0, segments=2):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x *= size[0]
        v.co.y *= size[1]
        v.co.z *= size[2]
    if bevel > 0.0:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=min(bevel, 0.45 * min(size)), segments=segments, profile=0.5, affect='EDGES')
    return bm


def prim_cyl(radius, depth, segments=24, radius2=None):
    """A cylinder along Y."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments, radius1=radius, radius2=radius if radius2 is None else radius2, depth=depth, matrix=Matrix.Rotation(pi / 2, 4, 'X'))
    return bm


def prim_sphere(radius, scale=(1, 1, 1), u=16, v=10):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=u, v_segments=v, radius=radius)
    for vert in bm.verts:
        vert.co.x *= scale[0]
        vert.co.y *= scale[1]
        vert.co.z *= scale[2]
    return bm


def prim_lathe(profile, segments=48, closed=False):
    """Spins a profile [(radius, x)] round the X axis."""
    bm = bmesh.new()
    rings = []
    for r, x in profile:
        ring = []
        for k in range(segments):
            a = 2 * pi * k / segments
            ring.append(bm.verts.new((x, r * cos(a), r * sin(a))))
        rings.append(ring)
    n = len(rings)
    for i in range(n - 1 if not closed else n):
        r0, r1 = rings[i], rings[(i + 1) % n]
        for k in range(segments):
            k2 = (k + 1) % segments
            try:
                bm.faces.new([r0[k], r0[k2], r1[k2], r1[k]])
            except ValueError:
                pass
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def prim_torus(major, minor, seg_major=48, seg_minor=10):
    """A ring in the XZ plane (axis along Y)."""
    bm = bmesh.new()
    rings = []
    for i in range(seg_major):
        a = 2 * pi * i / seg_major
        ring = []
        for j in range(seg_minor):
            b = 2 * pi * j / seg_minor
            r = major + minor * cos(b)
            ring.append(bm.verts.new((r * cos(a), minor * sin(b), r * sin(a))))
        rings.append(ring)
    for i in range(seg_major):
        r0, r1 = rings[i], rings[(i + 1) % seg_major]
        for j in range(seg_minor):
            j2 = (j + 1) % seg_minor
            bm.faces.new([r0[j], r0[j2], r1[j2], r1[j]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return bm


def place(pos, rot_x=0.0, rot_y=0.0, rot_z=0.0, scale=None):
    m = Matrix.Translation(Vector(pos)) @ Matrix.Rotation(rot_z, 4, 'Z') @ Matrix.Rotation(rot_y, 4, 'Y') @ Matrix.Rotation(rot_x, 4, 'X')
    if scale is not None:
        m = m @ Matrix.Diagonal(Vector((scale[0], scale[1], scale[2], 1.0)))
    return m


def build_shell(body):
    """Returns (body part, glass part, liner part, bvh of the whole skin, the skin's bmesh)."""
    sts = body.stations()
    rows = []
    for d, lip in sts:
        y = body.y(d)
        rows.append([Vector((x, y, z)) for x, z in body.section(d, lip)])
    shell = Part("shell")
    n = len(rows)
    grid_r = [[shell.bm.verts.new(p) for p in row] for row in rows]
    grid_l = [[grid_r[i][j] if (j == 0 or j == body.ring - 1) else shell.bm.verts.new(Vector((-p.x, p.y, p.z))) for j, p in enumerate(row)] for i, row in enumerate(rows)]
    for i in range(n - 1):
        d_mid = 0.5 * (sts[i][0] + sts[i + 1][0])
        in_arch = sts[i][1] is not None or sts[i + 1][1] is not None
        for j in range(body.ring - 1):
            mat = body.face_material(d_mid, body.piece_of[j], in_arch)
            for side, grid in ((1, grid_r), (-1, grid_l)):
                quad = [grid[i][j], grid[i][j + 1], grid[i + 1][j + 1], grid[i + 1][j]]
                if side < 0:
                    quad.reverse()
                shell.face(quad, mat)
    for i, rev in ((0, False), (n - 1, True)):
        loop = grid_r[i][:] + [grid_l[i][j] for j in range(body.ring - 2, 0, -1)]
        if rev:
            loop.reverse()
        shell.face(loop, "paint")
    bm = shell.bm
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=0.0004)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges[:], dist=0.0002)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.normal_update()
    # Make sure "out" really is out: the roof must face up.
    top = max(bm.faces, key=lambda f: f.calc_center_median().z)
    if top.normal.z < 0:
        for f in bm.faces:
            f.normal_flip()
        bm.normal_update()
    bvh = BVHTree.FromBMesh(bm)
    # Split into painted body, glass, and the lining seen from inside.
    part, glass, liner = Part("body"), Part("glass"), Part("liner")
    maps = {"body": {}, "glass": {}, "liner": {}}

    def vert_in(target, v, co):
        m = maps[target.name]
        if v not in m:
            m[v] = target.bm.verts.new(co)
        return m[v]

    for f in bm.faces:
        mat = shell.mats[f.material_index]
        target = glass if mat == "glass" else part
        target.face([vert_in(target, v, v.co) for v in f.verts], mat)
        if mat not in ("glass", "well", "under") and body.in_cabin(body.y_nose - f.calc_center_median().y):
            vs = [vert_in(liner, v, v.co - v.normal * 0.022) for v in f.verts]
            vs.reverse()
            liner.face(vs, "liner")
    return part, glass, liner, bvh, bm


# ---------------------------------------------------------------------------
# Details projected onto the skin
# ---------------------------------------------------------------------------

VIEWS = {
    "front": (lambda a, b: Vector((a, 30.0, b)), Vector((0, -1, 0))),
    "rear": (lambda a, b: Vector((a, -30.0, b)), Vector((0, 1, 0))),
    "right": (lambda a, b: Vector((30.0, a, b)), Vector((-1, 0, 0))),
    "left": (lambda a, b: Vector((-30.0, a, b)), Vector((1, 0, 0))),
    "top": (lambda a, b: Vector((a, b, 30.0)), Vector((0, 0, -1))),
}


def decal(part, bvh, view, poly, mat, offset=0.004, grid=0.03, graze=0.3):
    """Lays a flat outline (in the view's own 2D coordinates) onto the skin."""
    origin_of, direction = VIEWS[view]
    bm = bmesh.new()
    vs = [bm.verts.new((p[0], p[1], 0.0)) for p in poly]
    try:
        bm.faces.new(vs)
    except ValueError:
        bm.free()
        return
    xs = [p[0] for p in poly]
    ys = [p[1] for p in poly]
    for axis, lo, hi in ((0, min(xs), max(xs)), (1, min(ys), max(ys))):
        n = int((hi - lo) / grid)
        for k in range(1, n + 1):
            co = [0.0, 0.0, 0.0]
            no = [0.0, 0.0, 0.0]
            co[axis] = lo + (hi - lo) * k / (n + 1.0)
            no[axis] = 1.0
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-6, plane_co=co, plane_no=no)
    hit = {}
    for v in bm.verts:
        loc, normal, _, _ = bvh.ray_cast(origin_of(v.co.x, v.co.y), direction)
        if loc is None:
            continue
        if normal.dot(direction) > 0:
            normal = -normal
        # Nothing is laid where the skin turns edge-on to the view: it would smear.
        if -normal.dot(direction) < graze:
            continue
        hit[v] = part.bm.verts.new(loc + normal * offset)
    idx = part.mat(mat)
    for f in bm.faces:
        if all(v in hit for v in f.verts):
            vs = [hit[v] for v in f.verts]
            try:
                nf = part.bm.faces.new(vs)
            except ValueError:
                continue
            nf.normal_update()
            if nf.normal.dot(direction) > 0:
                nf.normal_flip()
            nf.material_index = idx
            nf.smooth = True
    bm.free()


def ribbon(part, bvh, view, line, mat, width=0.007, offset=0.003, step=0.025):
    """A thin strip along a line, for panel gaps and trim."""
    pts = []
    for i in range(len(line) - 1):
        a, b = line[i], line[i + 1]
        n = max(1, int(dist2(a, b) / step))
        for k in range(n):
            pts.append((lerp(a[0], b[0], k / n), lerp(a[1], b[1], k / n)))
    pts.append(line[-1])
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        dx, dy = b[0] - a[0], b[1] - a[1]
        l = math.hypot(dx, dy) or 1.0
        nx, ny = -dy / l * width * 0.5, dx / l * width * 0.5
        decal(part, bvh, view, [(a[0] - nx, a[1] - ny), (b[0] - nx, b[1] - ny), (b[0] + nx, b[1] + ny), (a[0] + nx, a[1] + ny)], mat, offset, grid=10.0)


def surface_point(bvh, view, a, b):
    origin_of, direction = VIEWS[view]
    loc, normal, _, _ = bvh.ray_cast(origin_of(a, b), direction)
    if loc is None:
        return None, None
    if normal.dot(direction) > 0:
        normal = -normal
    return loc, normal


def outline(part, bvh, view, poly, mat, width=0.012, offset=0.006):
    ribbon(part, bvh, view, list(poly) + [poly[0]], mat, width, offset)


def mirror_x(poly):
    return [(-p[0], p[1]) for p in poly]
