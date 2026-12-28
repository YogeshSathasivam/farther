"""Car bodies as one smooth surface. A design (see designs.py) gives curves and outlines; this file
turns them into the shell with real shut lines, recessed grilles, lamps with depth, glass with a
painted border, and the cabin lining behind it."""
import re
import numpy as np
from surf import *

UP = A([0, 0, 1.0])


def tail_line(S, tall):
    """The lowest line the tail may have behind a rear tyre if the game's chase camera is to see that much of the tyre,
    in metres, and how far from the middle it begins. The camera stands as in game/vehicle/camera_rig.gd."""
    r, ya = S["wheel_radius"], -S["wheelbase"] / 2
    mid = (S["length"] - S["wheelbase"]) / 2 - S["overhang"]
    back = S["length"] * 1.02 + 1.05 + max(S["height"] - 1.9, 0) * 1.5 + mid
    up = 1.12 * S["height"] + .34
    d0 = -ya + np.sqrt(max(r ** 2 - (r - tall) ** 2, 0))  # where the tyre is that high above the road, behind
    fall = (up - tall) / (back - d0)
    return (lambda y: np.where(y < ya - .05, tall + .012 + fall * (-y - d0), -1.0)), S["track"] / 2 - S["wheel_width"] / 2 - .20


class Body:
    """The outside surface of a car. All the shape functions take y (forward) or z (up)."""

    def __init__(s, spec, D):
        s.spec, s.D = spec, D
        s.L, s.W, s.H = D.get("body_length", spec["length"]), D.get("body_width", spec["width"]), D.get("body_height", spec["height"])
        s.wb, s.R, s.ww = spec["wheelbase"], spec["wheel_radius"], spec["wheel_width"]
        s.track, s.clear = spec["track"], spec["clearance"]
        s.y0 = s.wb / 2 + D["front"]  # nose
        s.y1 = s.y0 - s.L  # tail
        s.ax = (s.wb / 2, -s.wb / 2)
        s.arch = [s.R + D.get("arch_gap", 0.045)] * 2 if not isinstance(D.get("arch_gap"), (list, tuple)) else [s.R + g for g in D["arch_gap"]]
        c = lambda k, d=None: Curve(sorted((p[0], p[1]) for p in D.get(k, d)))
        # Curves along the car are drawn with distance from the nose, so they read front to back.
        along = lambda k, d=None: Curve(sorted((s.y0 - p[0], p[1]) for p in D.get(k, d)))
        s.top = along("top")  # bonnet, scuttle and boot height on the centre line
        s.crown = along("crown", [(0, .03), (s.L, .03)])  # fall from centre to side of the top surfaces
        s.hump = along("hump", [(0, 0), (s.L, 0)])  # wing tops standing above the bonnet
        s.hump_x = D.get("hump_x", s.W / 2 - 0.2)
        s.hump_w = D.get("hump_w", 0.2)
        s.plan = along("plan")  # half width at the widest line
        s.sec = c("section")  # tuck-in by height (z, inset)
        s.line = along("shoulder")  # height of the crease along the side
        s.line_d = along("shoulder_depth", [(0, .012), (s.L, .012)])
        s.waist = along("waist", [(0, 0), (s.L, 0)])  # hollow in the doors
        s.waist_z = D.get("waist_z", 0.5)
        s.bottom = along("bottom")
        tall = D.get("tyre_seen", .165)
        s.kick = tail_line(spec, tall) if tall else None
        s.nose = c("nose")  # (z, distance back from the very front)
        s.tail = c("tail")
        s.nose_r = Curve(D["nose_plan"])  # (x, distance back)
        s.tail_r = Curve(D["tail_plan"])
        s.roof = along("roof")
        s.roof_crown = D.get("roof_crown", 0.05)
        s.belt = along("belt")
        s.cabin = along("cabin")  # half width of the glasshouse at the belt
        s.tumble = np.tan(np.radians(D.get("tumble", 24.0)))
        s.ws_bow = D.get("ws_bow", 0.16)  # how far the screens wrap round in plan
        s.rw_bow = D.get("rw_bow", 0.10)
        s.roof_mid = s.y0 - D.get("roof_mid", 2.3)
        s.flare = D.get("flare", (0.02, 0.02))
        s.flare_w = D.get("flare_w", 0.26)
        s.blend = D.get("blend", 0.05)
        s.carve = D.get("carve")
        s.add = D.get("add")

    # -- pieces of the surface
    def side(s, y, z):
        w = s.plan(y) - s.sec(z)
        d = s.line(y) - z
        # A pressed line: the panel falls away under the crease and comes back out below.
        w = w - s.line_d(y) * step(-0.004, 0.05, d) * (1 - step(0.05, 0.34, d) * 0.75)
        w = w - s.waist(y) * bump(z - s.waist_z, 0.24)
        for a, fl, R in zip(s.ax, s.flare, s.arch):
            r = np.sqrt((y - a) ** 2 + (z - s.R) ** 2)
            w = w + fl * (1 - step(R - 0.01, R + s.flare_w, r))
        return w

    def deck(s, x, y):
        q = np.abs(x) / (s.W / 2)
        t = s.top(y) - s.crown(y) * q ** 2.4
        t = t + s.hump(y) * bump(np.abs(x) - s.hump_x, s.hump_w)
        for xf, yf0, yf1, h, w in s.D.get("ridges", []):  # raised or sunk lines along the bonnet
            k = step(yf0 - .25, yf0, s.y0 - y) * (1 - step(yf1, yf1 + .25, s.y0 - y))
            xl = xf(s.y0 - y) if callable(xf) else xf
            t = t + h * k * step(-w, w, xl - np.abs(x))
        return t

    def lower(s, x, y, z):
        ax = np.abs(x)
        side = (ax - s.side(y, z)) / np.sqrt(1 + s.sec.slope(z) ** 2)
        top = (z - s.deck(x, y)) / np.sqrt(1 + s.top.slope(y) ** 2)
        f = (y - (s.y0 - s.nose(z) - s.nose_r(ax))) / np.sqrt(1 + np.minimum(s.nose.slope(z) ** 2, 9) + np.minimum(s.nose_r.slope(ax) ** 2, 9))
        r = ((s.y1 + s.tail(z) + s.tail_r(ax)) - y) / np.sqrt(1 + np.minimum(s.tail.slope(z) ** 2, 9) + np.minimum(s.tail_r.slope(ax) ** 2, 9))
        low = s.bottom(y)
        if s.kick is not None:  # the tail sweeps up, its corners most, so that the rear tyres show from behind
            edge, x0 = s.kick
            low = np.maximum(low, edge(y) - .03 * (1 - step(x0 - .06, x0 + .11, ax)))
        b = low - z
        k = s.blend
        d = smax(side, f, s.D.get("k_front", 0.10))
        d = smax(d, r, s.D.get("k_rear", 0.09))
        d = smax(d, top, k)
        return smax(d, b, s.D.get("k_bottom", 0.05))

    def house(s, x, y, z):
        """The glasshouse: screens, roof and side glass."""
        ax = np.abs(x)
        q = ax / (s.W / 2)
        bow = np.where(y > s.roof_mid, s.ws_bow, -s.rw_bow) * q ** 2 * step(0, 0.7, np.abs(y - s.roof_mid))
        yy = y + bow
        top = (z - s.roof(yy) + s.roof_crown * q ** 2) / np.sqrt(1 + s.roof.slope(yy) ** 2)
        up = z - s.belt(y)
        w = s.cabin(y) - up * s.tumble - s.D.get("glass_curve", 0.10) * up * np.abs(up)
        side = (ax - w) / np.sqrt(1 + s.tumble ** 2)
        d = smax(side, top, s.D.get("k_roof", 0.09))
        ends = np.maximum(y - (s.y0 - s.D.get("house_from", 0.5)), (s.y1 + s.tail(z) + s.tail_r(ax) + s.D.get("house_end", 0.12)) - y)
        return smax(np.maximum(d, ends), s.belt(y) - 0.22 - z, 0.02)

    def house_x(s, y, z):
        """How far out the side glass stands at y, z."""
        up = z - s.belt(y)
        return s.cabin(y) - up * s.tumble - s.D.get("glass_curve", 0.10) * up * np.abs(up)

    def outer(s, x, y, z):
        d = smin(s.lower(x, y, z), s.house(x, y, z), s.D.get("k_house", 0.035))
        if s.add is not None:
            d = s.add(s, d, x, y, z)
        return d

    def wells(s, x, y, z):
        """Wheel arches: positive outside them."""
        ax = np.abs(x)
        d = np.full(np.shape(x), 9.0)
        inner = s.track / 2 - s.ww / 2 - s.D.get("well_in", 0.10)
        for k, (a, R) in enumerate(zip(s.ax, s.arch)):
            r = np.sqrt((y - a) ** 2 + (z - s.R) ** 2) - R
            d = np.minimum(d, smax(r, (s.D["well_to"][k] if "well_to" in s.D else inner) - ax, 0.05))
        return d

    def __call__(s, x, y, z):
        x, y, z = np.broadcast_arrays(x, y, z)
        d = s.outer(x, y, z)
        d = smax(d, -s.wells(x, y, z), 0.014)
        if s.carve is not None:
            d = s.carve(s, d, x, y, z)
        return d


# ---------------------------------------------------------------- outlines in each view

def side_view(b, poly, y_off=0.0):
    """poly in (distance from nose, height)."""
    p = A(poly, float).copy()
    p[:, 0] = b.y0 - p[:, 0]
    def fn(v):
        d = outline_distance(p, v[:, 1], v[:, 2])
        return np.where(np.abs(v[:, 0]) > 0.35, d, 0.12)
    return fn


def front_view(b, poly, mirrored=False):
    """poly in (x, height); `mirrored` outlines cross the middle."""
    p = A(poly, float)
    def fn(v):
        d = outline_distance(p, v[:, 0], v[:, 2])
        return np.where(v[:, 1] > b.ax[0] - 0.1, d, 0.12)
    return fn


def rear_view(b, poly):
    p = A(poly, float)
    def fn(v):
        d = outline_distance(p, v[:, 0], v[:, 2])
        return np.where(v[:, 1] < b.ax[1] + 0.1, d, 0.12)
    return fn


def top_view(b, poly, above=0.5):
    p = A(poly, float).copy()
    p[:, 1] = b.y0 - p[:, 1]
    def fn(v):
        d = outline_distance(p, v[:, 0], v[:, 1])
        return np.where(v[:, 2] > above, d, 0.12)
    return fn


def screen_view(b, poly, front):
    """Windscreen and rear window outlines in (x, height), kept to their own half of the cabin."""
    p = A(poly, float)
    def fn(v):
        d = outline_distance(p, v[:, 0], v[:, 2])
        ok = (v[:, 1] > b.roof_mid) if front else (v[:, 1] < b.roof_mid)
        return np.where(ok & (b.house(*v.T) < .02), d, 0.12)
    return fn


VIEWS = {"ws": lambda b, p: screen_view(b, p, True), "rw": lambda b, p: screen_view(b, p, False), "side": side_view, "front": front_view, "rear": rear_view, "top": top_view}


def sym(poly):
    """Completes an outline given for x >= 0 across the middle."""
    p = A(poly, float)
    q = p[::-1] * A([-1.0, 1.0])
    return np.vstack([p, q])


# ---------------------------------------------------------------- the shell

GAP = 0.0017


def rolled(piece, mat, v, n, t, uv, ao, depth=0.012, gap=GAP, soft=0.0022, floor="gap", split=None):
    """A panel whose open edges are pulled back from its neighbour and rolled inwards.
    `split` = (more materials, which one per triangle, which one per vertex) paints parts differently."""
    b, w = rim(v, t, n)
    v = v.copy()
    k = np.unique(b)
    k = k[np.abs(v[k, 0]) > 1e-6]  # the middle of the car is not an edge
    m = np.zeros(len(v), bool)
    m[k] = True
    edge = v.copy()
    v[k] += w[k] * (gap + soft)
    mid = (np.abs(edge[b[:, 0], 0]) < 1e-6) & (np.abs(edge[b[:, 1], 0]) < 1e-6)
    b = b[~mid]
    if len(b):
        r1 = (v, n)
        c = 0.7071
        r2 = (v - w * soft * 0.7 - n * soft * 0.3, unit(n * c - w * c))
        r3 = (v - w * soft - n * soft, unit(-w + n * 0.05))
        r4 = (v - w * soft - n * depth, unit(-w))
        which = np.zeros(len(b), int) if split is None else split[2][b].min(1)
        for i2, m2 in enumerate([mat] + (split[0] if split else [])):
            k2 = which == i2
            if k2.any():
                strip(piece, m2, b[k2], [r1, r2, r3], [1, .95, .8])
                strip(piece, m2, b[k2], [r3, r4], [.7, .12])
        r5 = (edge - n * depth, n)
        strip(piece, floor, b, [(v - w * soft - n * depth, n), r5], [.1, .1])
    if split is None:
        piece.add(mat, v, n, t, uv, ao)
    else:
        for i2, m2 in enumerate([mat] + split[0]):
            piece.add(m2, v, n, t[split[1] == i2], uv, ao)


def sunk(piece, mat, v, n, t, uv, ao, push, wall="gap", wall_ao=(.7, .35), lip=0.0):
    """A patch moved by `push` (a vector per vertex) with walls joining it to where it was."""
    b, w = rim(v, t, n)
    mid = (np.abs(v[b[:, 0], 0]) < 1e-6) & (np.abs(v[b[:, 1], 0]) < 1e-6)
    b = b[~mid]
    if wall is not None and len(b):
        strip(piece, wall, b, [(v, w), (v + push, w)], wall_ao)
    if mat is not None:
        piece.add(mat, v + push, n, t, uv, ao)


def build_shell(b, h=0.017, coarse=1.0, plain=False):
    """Meshes and cuts the body. Returns the labelled skin. `coarse` loosens the cuts for distant copies, and
    `plain` leaves out the painted border of the glass and the second colour of the roof."""
    D = b.D
    lo, hi = (-0.1, b.y1 - 0.1, b.clear - 0.12), (b.W / 2 + 0.14, b.y0 + 0.1, b.H + 0.05)
    sk = mesh(b, lo, hi, h, half=True)
    # The wheel wells are where the arch cylinder wins over the outside.
    well = lambda v: b.outer(*v.T) + D.get("arch_lip", .010)
    sk.cut(lambda v: np.where(np.abs(v[:, 0]) > 0.3, well(v), 0.12), "well", length=0.010 * coarse)
    if D.get("under", True):
        lv = D.get("under_z", b.clear + 0.05)
        sk.cut(lambda v: v[:, 2] - lv, "under", only="body", length=0.02 * coarse)
    for c in D["cuts"]:
        if plain and c[2] == "frit":
            continue
        view, poly, name = c[0], c[1], c[2]
        opt = c[3] if len(c) > 3 else {}
        s_fn = view if callable(view) else VIEWS[view](b, poly)
        if "ring" in opt:  # a band just inside the outline
            base, r0, r1 = s_fn, *opt["ring"]
            s_fn = lambda v, base=base, r0=r0, r1=r1: np.maximum(base(v) + r0, -(base(v) + r1))
        if "back" in opt:  # how far round the side it may run: distance from the nose at the road, and lean
            base2, (at, lean) = s_fn, opt["back"]
            sign = 1 if view == "front" else -1
            s_fn = lambda v, f=base2, at=at, lean=lean, sg=sign: np.maximum(f(v), sg * ((b.y0 - v[:, 1]) - at - lean * v[:, 2]))
        only = opt.get("only", "body")
        if only == "panels":
            only = [n for n in sk.names if n.startswith("body")]
        if "suffix" in opt:
            sk.cut(s_fn, None, only, opt.get("length", 0.011) * coarse, reline=lambda old, x=opt["suffix"]: None if old in ("well", "under") else old + x)
        else:
            sk.cut(s_fn, name, only, opt.get("length", 0.011) * coarse)
    # The glasshouse can wear its own colour. "@roof" marks a change of paint without a gap.
    if D.get("two_tone", True) and not plain:
        sk.cut(lambda v: np.maximum(b.house(*v.T) - b.lower(*v.T), b.belt(v[:, 1]) - .035 - v[:, 2]), None, [n for n in sk.names if n.startswith("body") and "@" not in n], .02, reline=lambda old: old + "@roof")
    return sk


def material_of(b, label):
    """(material, how it is finished, settings) for a label of the shell."""
    kinds = b.D.get("kinds", {})
    base = label.split(":")[0]
    if label in kinds:
        return kinds[label]
    if base in kinds:
        return kinds[base]
    return {"well": ("well", "flat", {}), "under": ("under", "flat", {}), "ws": ("glass", "glass", {}), "rw": ("glass", "glass", {}), "sw": ("glass", "glass", {}),
            "frit": ("frit", "glass", {}), "seal": ("seal", "sink", {"depth": 0.004})}.get(base, ("paint", "panel", {}))


def tidy(name):
    """A label's own name, then the panel it belongs to, then its second colour, whichever was cut first."""
    marks = re.findall(r"[@:][^@:]+", name)
    return re.split("[@:]", name)[0] + "".join(m for m in marks if m[0] == ":") + "".join([m for m in marks if m[0] == "@"][-1:])


def finish_shell(b, sk, pieces, side=None):
    """Turns the labelled skin into the body, glass and lamp pieces."""
    sk.names = [tidy(n) for n in sk.names]
    f = b
    around = lambda x, y, z: np.minimum(b(x, y, z), z + 0.0)
    sk.simplify(around)
    n = unit(gradient(f, sk.v))
    # Shut lines on the middle plane must stay on it.
    n[sk.v[:, 0] == 0, 0] = 0
    n = unit(n)
    ao = shade(around, sk.v, n)
    out = {k: Piece(k) for k in ("body", "glass", "lens")}
    groups = {}
    for i, name in enumerate(sk.names):
        if (sk.lab == i).any():
            name = name.split("@")[0]
            mat, how, opt = material_of(b, name)
            groups.setdefault((mat, how, name if how not in ("flat",) else "", ), [opt, []])[1].append(i)
    glass_ids = [i for i, nm in enumerate(sk.names) if nm.split(":")[0] in ("ws", "rw", "sw", "frit")]
    for (mat, how, name), (opt, ids) in groups.items():
        t = sk.t[np.isin(sk.lab, ids)]
        if len(t) == 0:
            continue
        v = sk.v
        uv = None
        if how == "panel":
            extra = sorted({sk.names[i].split("@")[1] for i in ids if "@" in sk.names[i]})
            split = None
            if extra:
                of = np.zeros(len(sk.names) + 1, int)
                for i in ids:
                    if "@" in sk.names[i]:
                        of[i] = 1 + extra.index(sk.names[i].split("@")[1])
                tri = of[sk.lab[np.isin(sk.lab, ids)]]
                vert = np.zeros(len(v), int)
                for k in range(3):
                    np.maximum.at(vert, t[:, k], tri)
                split = (["paint_" + e for e in extra], tri, vert)
            rolled(out["body"], mat, v, n, t, uv, ao, floor="gap", gap=opt.get("gap", GAP), split=split)
        elif how == "flat":
            out["body"].add(mat, v, n, t, uv, ao)
        elif how == "sink":
            sunk(out["body"], mat, v, n, t, uv, ao, -n * opt.get("depth", 0.006), opt.get("wall", "gap"))
        elif how == "glass":
            continue
        elif how == "grille":
            push = np.tile(A(opt.get("push", (0, -0.035, 0)), float), (len(v), 1))
            uv = np.stack([v[:, 0], v[:, 2]], 1)
            sunk(out["body"], mat, v, n, t, uv, ao * 0.8, push, opt.get("wall", "trim"), (.8, .35))
        elif how == "lamp":
            lamp(b, out, name, v, n, t, opt)
    # Glass and its painted border are one sheet, set in a hair below the panels.
    for ids_mat, piece, mat in ((("frit",), "body", "frit"), (("ws",), "glass", "glass_ws"), (("rw", "sw"), "glass", "glass")):
        ids = [i for i in glass_ids if sk.names[i].split(":")[0] in ids_mat]
        t = sk.t[np.isin(sk.lab, ids)]
        if len(t):
            out[piece].add(mat, sk.v - n * 0.003, n, t, None, ao if mat == "frit" else None)
    t = sk.t[np.isin(sk.lab, glass_ids)]
    if len(t):
        e, w = rim(sk.v, t, n)
        mid = (sk.v[e[:, 0], 0] == 0) & (sk.v[e[:, 1], 0] == 0)
        strip(out["body"], "seal", e[~mid], [(sk.v, unit(w + n)), (sk.v - n * 0.0045 + w * 0.002, unit(w + n * 0.4))], [.9, .4])
    # From the inside the edge of every opening is wrapped in dark trim.
    clear = sk.t[np.isin(sk.lab, [i for i in glass_ids if sk.names[i].split(":")[0] != "frit"])]
    if len(clear):
        frit = sk.t[np.isin(sk.lab, [i for i in glass_ids if sk.names[i].split(":")[0] == "frit"])]
        if len(frit):
            out["body"].add("frit", sk.v - n * 0.005, -n, frit[:, ::-1], None, np.full(len(sk.v), .08)) # dark: it must not mirror the grass or the sky
    # In tall cabs the driver sees past the edge of the lining, so the backs of the panels are lined too ("lined": from which height up).
    if "lined" in b.D:
        t = sk.t[np.isin(sk.lab, [i for (m, how, nm), (opt, ids) in groups.items() if how == "panel" for i in ids])]
        t = t[sk.v[t].mean(1)[:, 2] > b.D["lined"]]
        out["body"].add("in_black", sk.v - n * .007, -n, t[:, ::-1], None, None)
    for p in out.values():
        sided(p, side)
    for p in out.values():
        old = next((q for q in pieces if q.name == p.name), None)
        if old is not None:
            for m, i in p.parts.items():
                old.parts.setdefault(m, []).extend(i)
        elif p.parts:
            pieces.append(p)
    return n, ao


def shell(b, h, pieces):
    """The finished shell. A design with "cuts_left" has other windows and doors on its left side."""
    if "cuts_left" not in b.D:
        return finish_shell(b, build_shell(b, h), pieces)
    keep = b.D["cuts"]
    finish_shell(b, build_shell(b, h), pieces, "r")
    b.D["cuts"] = b.D["cuts_left"]
    finish_shell(b, build_shell(b, h), pieces, "l")
    b.D["cuts"] = keep


def lamp(b, out, name, v, n, t, opt):
    """A clear lens flush with the body over a dark box with reflectors and light bars inside."""
    push = np.tile(A(opt.get("push", (0, -0.06, 0)), float), (len(v), 1))
    lens = opt.get("lens", "lens")
    out["lens"].add(lens, v - n * 0.001, n, t, None, None)
    e, w = rim(v, t, n)
    strip(out["body"], "gap", e, [(v, unit(w + n)), (v - n * 0.004 + w * 0.0012, w)], [.6, .3])
    sunk(out["body"], opt.get("back", "lamp_dark"), v, n, t, None, np.full(len(v), .6), push, opt.get("wall", "lamp_dark"), (.8, .5))


def flat_lamps(b, p):
    """The lights inside every lamp as flat patches, each where the full model has it."""
    from parts import on_front
    for front, items in ((True, b.D.get("head_in", [])), (False, b.D.get("tail_in", []))):
        s = 1.0 if front else -1.0
        def put(mat, x, z, t, deep):
            y = on_front(b, x, z, front)
            for _ in range(30): # a corner that misses the body would land far along its side: draw it in
                off = np.abs(y - np.median(y)) > .10
                if not off.any():
                    break
                x = np.where(off, x * .994, x)
                y = on_front(b, x, z, front)
            v = np.stack([x, y - s * min(deep, .030), z], 1)
            p.add(mat, v, np.tile([0, s, 0.0], (len(v), 1)), t)
        for it in items:
            if it[0] == "ball":
                x, z, r = it[1:4]
                q = np.arange(8) * np.pi / 4
                put(it[5] if len(it) > 5 else ("headlight" if front else "taillight"), x + r * np.cos(q), z + r * np.sin(q), A([[0, i, i + 1] for i in range(1, 7)]), it[4] if len(it) > 4 else .035)
            elif it[0] == "bar":
                pts, r = A(it[2], float), max(it[3], .012 if it[1] == "ind_r" else .006)
                k = np.linspace(0, len(pts) - 1, max(6, min(len(pts), 12)))
                c = np.stack([np.interp(k, np.arange(len(pts)), pts[:, i]) for i in (0, 1)], 1)
                d = np.gradient(c, axis=0)
                d /= np.maximum(np.linalg.norm(d, axis=1, keepdims=True), 1e-9)
                o = np.stack([-d[:, 1], d[:, 0]], 1) * r
                m, i = len(c), np.arange(len(c) - 1)
                put(it[1], np.concatenate([c[:, 0] - o[:, 0], c[:, 0] + o[:, 0]]), np.concatenate([c[:, 1] - o[:, 1], c[:, 1] + o[:, 1]]),
                    np.concatenate([np.stack([i, i + 1, i + 1 + m], 1), np.stack([i, i + 1 + m, i + m], 1)]), it[4] if len(it) > 4 else .022)
            elif it[0] == "cells":
                x = np.linspace(it[2], it[3], 5)
                i = np.arange(4)
                h = (it[5] - it[4]) * (.10 if it[7] == 1 else .03)
                put(it[1], np.tile(x, 2), np.repeat([it[4] + h, it[5] - h], 5), np.concatenate([np.stack([i, i + 1, i + 6], 1), np.stack([i, i + 6, i + 5], 1)]), it[8] if len(it) > 8 else .03)


# Dark things that nobody can tell apart on a car in traffic.
LIGHT_SAME = {"well": "gap", "under": "gap", "frit": "gloss_black", "lamp_dark": "gloss_black"}


def build_light(b, pieces):
    """The copy for traffic and parked cars. It is seen from two metres away as well as from two hundred: clean outlines,
    sunk lamps and grilles, mirrors and plates, but dark windows, and as few triangles as that allows. The game's own
    import thins it out further for the distance."""
    import parts
    p = Piece("lod_body")
    if "cuts_left" not in b.D:
        light_half(b, p)
    else:
        keep = b.D["cuts"]
        light_half(b, p, "r")
        b.D["cuts"] = b.D["cuts_left"]
        light_half(b, p, "l")
        b.D["cuts"] = keep
    parts.mirrors(b, p, True)
    parts.plates(b, p, True)
    parts.handles(b, p, True)
    parts.rails(b, p, True)
    p.join(LIGHT_SAME)
    pieces.append(p)
    if "line" in p.parts:
        lines = Piece("lod_lines")
        lines.parts["line"] = p.parts.pop("line")
        pieces.append(lines)


def crumbs(v, t):
    """Which triangles belong to patches far smaller than the largest one."""
    group = np.arange(len(v))
    while True:
        low = group[t].min(1)
        was = group.copy()
        for j in range(3):
            np.minimum.at(group, t[:, j], low)
        group = group[group]
        if (group == was).all():
            break
    area = np.linalg.norm(np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]), axis=1)
    size = np.bincount(group[t[:, 0]], area, len(v))
    return size[group[t[:, 0]]] < .08 * size.max()


def true_slope(b, q):
    """The slope of the skin at any place on it, as the light copy shows it."""
    n = unit(gradient(b, q, .014)) # over a few centimetres: so few points cannot show less
    skin = unit(gradient(b.outer, q, .030))
    on = np.clip((.020 - np.abs(b.outer(*q.T))) / .010, 0, 1)[:, None] # round the lip of a wheel arch the paint keeps the slope of the side
    return unit(skin * on + n * (1 - on))


FIT = {}  # how far the shading is off, in degrees: mean and worst twentieth, before and after


def fit_slopes(b, v, t, n0, what):
    """Slopes for the points of a coarse skin, chosen so that what is drawn between them comes as near as it can to the
    true ones everywhere. Taking the true slope at each point instead lets one that lies on a crease spread its own
    over the long triangles around it: dents and diamonds in a flat door."""
    if len(t) == 0:
        return n0
    m = 5
    w = A([[i, j, m - i - j] for i in range(m + 1) for j in range(m + 1 - i)], float)
    w = (w * .94 + m * .02) / m
    w /= w.sum(1, keepdims=True)
    area = np.linalg.norm(np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]), axis=1)
    q = np.einsum("ka,tac->tkc", w, v[t]).reshape(-1, 3)
    want = true_slope(b, q).reshape(len(t), len(w), 3)
    face = unit(np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]))
    good = (np.einsum("tkc,tc->tk", want, face) > .5) * area[:, None] # not where it folds round an edge
    a = np.einsum("tk,ka,kb->tab", good, w, w)
    r = np.einsum("tk,ka,tkc->tac", good, w, want)
    ii, jj = np.repeat(t, 3, 1).ravel(), np.tile(t, (1, 3)).ravel()
    own = np.zeros(len(v))
    np.add.at(own, t.ravel(), np.repeat(area, 3) * len(w) / 3)
    hold = .02 * own + 1e-9 # leans a little on the slope of the place itself
    rhs = hold[:, None] * n0
    np.add.at(rhs, t.ravel(), r.reshape(-1, 3))
    diag = hold + np.bincount(t.ravel(), np.einsum("taa->ta", a).ravel(), len(v))
    def times(x):
        y = hold[:, None] * x
        for c in range(3):
            y[:, c] += np.bincount(ii, a.ravel() * x[jj, c], len(v))
        return y
    x = n0.copy()
    res = rhs - times(x)
    z = res / diag[:, None]
    d = z.copy()
    rz = (res * z).sum(0)
    for _ in range(80):
        ad = times(d)
        al = rz / np.maximum((d * ad).sum(0), 1e-20)
        x += al * d
        res -= al * ad
        z = res / diag[:, None]
        new = (res * z).sum(0)
        d = z + d * (new / np.maximum(rz, 1e-20))
        rz = new
    x[v[:, 0] == 0, 0] = 0
    x = unit(x)
    def off(n):
        got = unit(np.einsum("ka,tac->tkc", w, n[t]).reshape(-1, 3))
        deg = np.degrees(np.arccos(np.clip((got * want.reshape(-1, 3)).sum(1), -1, 1)))
        order = np.argsort(deg)
        share = np.cumsum(good.ravel()[order])
        return (deg * good.ravel()).sum() / share[-1], deg[order][np.searchsorted(share, share[-1] * .95)]
    FIT.setdefault(what, []).append((off(n0), off(x)))
    return x


def slope_picture(b, path):
    """The true slope of the sides, seen from the side, for the light copy's paint: however few points a door has left,
    what it mirrors stays smooth. Red and green hold how far the paint leans up and forward, blue how far out the side
    stands (so that a mirror in front of it does not take its slope), alpha where there is a side at all.
    game/vehicle/vehicle_model.gd lays it on with the same measures."""
    import struct
    import zlib
    S = b.spec
    wide, tall = (1024 if S["length"] > 7.5 else 512), 256
    nose = S["wheelbase"] / 2 + S["overhang"] + .05
    long, high = S["length"] + .10, S["height"] + .05
    y = nose - (np.arange(wide) + .5) / wide * long
    z = high - (np.arange(tall) + .5) / tall * high
    y, z = (g.ravel() for g in np.meshgrid(y, z))
    x = np.full(len(y), S["width"] / 2 + .12)
    hit = np.zeros(len(y), bool)
    for _ in range(60): # inwards until the skin is met
        go = ~hit
        if x[go].size == 0 or x[go].max() < .3:
            break
        hit[go] = b.outer(x[go], y[go], z[go]) <= 0
        x[~hit] -= .015
    lo, hi = x.copy(), x + .015
    for _ in range(9):
        mid = (lo + hi) / 2
        inside = b.outer(mid, y, z) <= 0
        lo, hi = np.where(inside, mid, lo), np.where(inside, hi, mid)
    n = np.zeros((len(y), 3))
    n[hit] = unit(gradient(b.outer, np.stack([lo, y, z], 1)[hit], .010))
    good = hit & (n[:, 0] > .30)
    pic = np.stack([n[:, 2], n[:, 1], lo, good.astype(float)], 1).reshape(tall, wide, 4)
    known = good.reshape(tall, wide)
    for _ in range(12): # carried outwards a little, so that nothing bleeds in where the side ends
        total, count = np.zeros((tall, wide, 3)), np.zeros((tall, wide))
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            k = np.roll(known, (dy, dx), (0, 1))
            total += np.roll(pic[..., :3], (dy, dx), (0, 1)) * k[..., None]
            count += k
        new = ~known & (count > 0)
        pic[new, :3] = total[new] / count[new][:, None]
        known = known | new
    out = np.stack([pic[..., 0] / 1.9 + .5, pic[..., 1] / 1.9 + .5, pic[..., 2] / 1.5, pic[..., 3]], -1)
    out = np.clip(np.round(out * 255), 0, 255).astype(np.uint8)
    rows = b"".join(b"\0" + r.tobytes() for r in out)
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", wide, tall, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))


def light_half(b, into, side=None):
    # The ledge under the cabin is rounder here.
    sharp = b.D.get("k_house")
    b.D["k_house"] = max(sharp or .035, .06)
    sk = build_shell(b, b.D.get("light_h", .026), 1.3, plain=True)
    # Wheel wells are dark and mostly hidden, and plastic does not mirror the road.
    kinds = {i: material_of(b, tidy(nm).split("@")[0])[0] for i, nm in enumerate(sk.names)}
    ease = {"well": (9.0, 80.0), "under": (9.0, 80.0), "bed": (3.0, 50.0), "trim": (1.8, 40.0), "glass": (1.0, 9.0)}
    how_of = {i: material_of(b, tidy(nm).split("@")[0])[1] for i, nm in enumerate(sk.names)}
    sk.simplify(None, .0027, .60, 24.0, .30, times=50, loose={i: ease[m] for i, m in kinds.items() if m in ease})
    v = sk.v
    n = unit(gradient(b, v, .014))
    side_n = true_slope(b, v)
    for q in (n, side_n):
        q[v[:, 0] == 0, 0] = 0
    side_n = unit(side_n)
    fitted = {}
    for what in ("panel", "glass"):
        fitted[what] = fit_slopes(b, v, sk.t[np.isin(sk.lab, [i for i, h in how_of.items() if h == what])], side_n, what)
    ao = shade(lambda x, y, z: np.minimum(b(x, y, z), z), v, unit(n))
    if sharp is None:
        del b.D["k_house"]
    else:
        b.D["k_house"] = sharp
    p = Piece("half")
    holes, rims = {}, []
    for i, nm in enumerate(tidy(nm) for nm in sk.names):
        t = sk.t[sk.lab == i]
        base = nm.split("@")[0]
        mat, how, opt = material_of(b, base)
        if len(t) == 0:
            continue
        if how in ("lamp", "grille"):  # one cut in several patches is still one hole
            holes.setdefault(base, (mat, how, opt, []))[3].append(t)
            continue
        if mat == "under" and b.D.get("light_open"):  # nobody sees the flat underside of something this low and long
            t = t[n[t].mean(1)[:, 2] > -.8]
        if "@" in nm:
            mat = "paint_" + nm.split("@")[1]
        flat = mat in ("well", "under")
        p.add("glass_dark" if how == "glass" else mat, v, n if flat else fitted.get(how, side_n), t, None, ao)
        if how == "panel":
            rims.append(rim(v, t, side_n))
    # The gaps between doors, bonnet and wings are narrow dark ribbons laid along the edges, only where two panels meet.
    # Their normals point out from the middle of the line, see game/shaders/gap_line.gdshader.
    if rims:
        key = np.sort(np.concatenate([r[0] for r in rims]), axis=1)
        _, inv, cnt = np.unique(key[:, 0].astype(np.int64) * len(v) + key[:, 1], return_inverse=True, return_counts=True)
        at = 0
        for er, wr in rims:
            both = cnt[inv[at:at + len(er)]] > 1
            at += len(er)
            both &= ~((v[er[:, 0], 0] == 0) & (v[er[:, 1], 0] == 0))
            if both.any():
                strip(p, "line", er[both], [(v + side_n * .0015, -unit(wr)), (v + side_n * .0015 - wr * .0034, -unit(wr))], [0.0, 1.0])
    for base, (mat, how, opt, ts) in holes.items():
        t = np.concatenate(ts)
        crumb = crumbs(v, t)
        if crumb.any():  # a stray fleck beside a lamp is painted over
            p.add("paint", v, fitted["panel"], t[crumb], None, ao)
            t = t[~crumb]
        if how == "grille":
            push = np.tile(A(opt.get("push", (0, -.035, 0)), float), (len(v), 1))
            sunk(p, mat, v, n, t, np.stack([v[:, 0], v[:, 2]], 1), ao * .8, push, opt.get("wall", "trim"), (.8, .35))
        else:
            dark = "lens_dark" if mat.endswith("red") or base.startswith("tail") else "lamp_dark"
            push = np.tile(A(opt.get("push", (0, -.06, 0)), float), (len(v), 1))
            # Where it wraps round the side it goes inwards instead, or it would come out behind the lamp.
            round_ = np.clip((np.abs(n[:, :1]) - .70) / .25, 0, 1)
            push = push * (1 - round_) - n * round_ * .008
            sunk(p, dark, v, n, t, None, np.full(len(v), .7), push, dark, (.9, .6))
    flat_lamps(b, p)
    sided(p, side)
    for m, i in p.parts.items():
        into.parts.setdefault(m, []).extend(i)
