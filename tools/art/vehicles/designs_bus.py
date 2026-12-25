"""The city bus: low floor, two double doors, seats where the spec says passengers sit.
Metres back from the nose, metres above the road."""
from surf import *
from body import sunk, sym
from designs import ALL, KINDS
from parts import on_front, on_side, on_top, quad, tube
import chassis as ch


def rect(d0, d1, z0, z1, r=.02):
    return fillet([(d0, z0, r), (d1, z0, r), (d1, z1, r), (d0, z1, r)])


def board(pieces, name, at, right, up, nx=1, light=False, ny=1):
    """A sheet for a display. `at(u, v)` gives the point for u from the viewer's left, v from the bottom."""
    u = np.linspace(0, 1, nx + 1)
    v = np.vstack([A([at(q, k / ny) for q in u], float) for k in range(ny + 1)])
    n = np.tile(unit(np.cross(A(right, float), A(up, float))[None]), (len(v), 1))
    m = nx + 1
    t = A([[i + k * m, i + 1 + k * m, i + 1 + m + k * m] for k in range(ny) for i in range(nx)] + [[i + k * m, i + 1 + m + k * m, i + m + k * m] for k in range(ny) for i in range(nx)])
    uv = np.stack([np.tile(u, ny + 1), np.repeat(np.linspace(0, 1, ny + 1), m)], 1)
    if light:
        pieces[0].add("display", v, n, t, uv)
        return
    p = Piece(name)
    p.add("display", v, n, t, uv)
    pieces.append(p)


def hanging_mirror(P, x, y, z, hx, hy, hz, mat="trim", light=False):
    """A mirror head hanging from an arm, its glass looking back."""
    def f(X, Y, Z):
        q = np.clip((Y - y) / hy, 0, 1)
        k = 1 - .16 * q ** 2
        return smax(box(X, Y, Z, (x, y, z), (hx, hy, hz), .045), np.maximum(np.abs(X - x) - hx * k, np.abs(Z - z) - hz * k), .02)
    s = mesh(f, (x - hx - .03, y - hy - .03, z - hz - .03), (x + hx + .03, y + hy + .03, z + hz + .03), .035 if light else .012)
    pane = fillet([(x - hx + .014, z - hz + .014, .035), (x + hx - .014, z - hz + .014, .035), (x + hx - .014, z + hz - .014, .035), (x - hx + .014, z + hz - .014, .035)])
    if not light:
        s.cut(lambda v: np.where(v[:, 1] < y - hy * .5, outline_distance(pane, v[:, 0], v[:, 2]), .12), "mirror", length=.01)
    s.simplify(None, SMALL * (4 if light else 1), .10, 14.0, .10)
    n = unit(gradient(f, s.v))
    for i, nm in enumerate(s.names):
        t = s.t[s.lab == i]
        if nm == "mirror":
            sunk(P, "mirror", s.v, np.tile([0, -1.0, 0], (len(s.v), 1)), t, None, None, np.tile([0, .006, 0], (len(s.v), 1)), "gap")
        else:
            P.add(mat, s.v, n, t)


def swoop(y0):
    """The second colour: the skirt, sweeping up over the tail."""
    line = Curve([(-.3, .50), (3.0, .50), (7.0, .53), (8.6, .72), (9.7, 1.25), (10.6, 2.05), (11.3, 2.85), (12.2, 3.9)])
    return lambda v: (v[:, 2] - line(y0 - v[:, 1])) / np.sqrt(1 + line.slope(y0 - v[:, 1]) ** 2)


def bus(S):
    y0 = S["wheelbase"] / 2 + S["overhang"]
    ax = [S["wheelbase"] / 2, -S["wheelbase"] / 2]
    R = S["wheel_radius"]
    f_at, m_at = [y0 + d for d in (-4.35, .95)]  # the middles of the two doors
    ws = sym(fillet([(0, .985, 0), (1.02, .99, .08), (1.15, 1.06, .10), (1.115, 2.34, .10), (0, 2.42, 0)])[1:-1])
    mask = sym(fillet([(0, .90, 0), (1.10, .905, .05), (1.262, .98, .06), (1.262, 2.30, .10), (1.215, 2.80, .10), (0, 2.86, 0)])[1:-1])
    low = sym(fillet([(0, .36, 0), (.60, .36, .04), (.68, .42, .04), (.64, .515, .04), (0, .525, 0)])[1:-1])
    lamp = fillet([(.72, .585, .05), (1.02, .565, .05), (1.225, .60, .05), (1.235, .765, .05), (1.04, .775, .05), (.76, .735, .05)])
    tail = fillet([(1.03, .80, .04), (1.235, .80, .03), (1.235, 1.60, .05), (1.07, 1.60, .05)])
    engine = sym(fillet([(0, .50, 0), (.90, .50, .05), (.93, 1.42, .06), (0, 1.44, 0)])[1:-1])
    vent = sym(fillet([(0, .58, 0), (.70, .58, .03), (.72, .92, .03), (0, .93, 0)])[1:-1])
    back_top = sym(fillet([(0, 1.52, 0), (1.00, 1.52, .06), (1.165, 1.66, .06), (1.12, 2.78, .10), (0, 2.82, 0)])[1:-1])
    zb, zt = 1.10, 2.36  # the side glass
    right = [(1.98, 3.72), (3.80, 5.90), (7.34, 9.04), (9.12, 10.78)]
    left = [(.60, 1.84), (1.92, 3.72), (3.80, 5.62), (5.70, 7.42), (7.50, 9.22), (9.30, 10.78)]
    leaf = {}
    for nm, mid, w in (("front", f_at, 1.20), ("middle", m_at, 1.25)):
        leaf[nm + "_a"] = rect(mid - w / 2, mid, .315, 2.46, .03)
        leaf[nm + "_b"] = rect(mid, mid + w / 2, .315, 2.46, .03)
    panes = {k: rect(p[:, 0].min() + .055, p[:, 0].max() - .055, .47, 2.36, .05) for k, p in leaf.items()}
    air = rect(10.30, 11.45, .56, .92, .03)

    def cuts(side):
        glass = [rect(a, z, zb if not (side == "l" and k == 0) else .99, zt, .06) for k, (a, z) in enumerate(right if side == "r" else left)]
        c = [("ws", ws, "ws")] + [("side", g, "sw") for g in glass]
        if side == "r":
            c += [("side", p, "sw") for p in panes.values()]
        c += [("ws", ws, "frit", {"ring": (0, .05), "only": "ws"})] + [("side", g, "frit", {"ring": (0, .022), "only": "sw"}) for g in glass]
        if side == "r":
            c += [("side", p, "frit", {"ring": (0, .016), "only": "sw"}) for p in panes.values()]
        c += [("front", mask, "black", {"back": (.46, 0)}), ("front", low, "grille"), ("front", lamp, "head", {"back": (.60, 0)}),
              ("rear", tail, "tail", {"back": (11.45, 0)}), ("rear", vent, "rgrille"), ("rear", back_top, "black", {"back": (11.60, 0)}), ("side", air, "air")]
        # One long dark band joins the side windows; the doors are dark too.
        band = rect(.52 if side == "l" else 1.94, 10.86, zb - .045 if side == "r" else zb - .045, 2.60, .08)
        c += [("side", band, "black")]
        if side == "l":
            c += [("side", rect(.52, 1.90, .945, 1.2, .06), "black")]
        else:
            c += [("side", p, "black", {"length": .014}) for p in leaf.values()]
            c += [("side", p, "", {"suffix": ":" + k, "only": "panels"}) for k, p in leaf.items() if k.endswith("a")]
        # Rings of black rubber round the wheels.
        ring = lambda v: np.where(np.abs(v[:, 0]) > .5, np.min([np.sqrt((v[:, 1] - a) ** 2 + (v[:, 2] - R) ** 2) for a in ax], 0) - (R + .085 + .042), .12)
        c += [(ring, None, "clad")]
        c += [(swoop(y0), None, "", {"suffix": "@stripe", "only": "body", "length": .016})]
        c += [("rear", engine, "", {"suffix": ":engine", "only": "panels"})]
        # Skirt panels that lift off.
        edges = ([3.36, 4.62, 5.90] if side == "r" else [3.36, 4.70, 6.05, 7.40, 7.98]) + [9.26, 10.24, 11.52]
        for k in range(len(edges) - 1):
            if k % 2 == 0:
                c += [("side", rect(edges[k], edges[k + 1], .2, .985, .012), "", {"suffix": ":s%d" % k, "only": "panels"})]
        c += [("side", rect(8.98 if side == "r" else 3.9, 9.20 if side == "r" else 4.2, .62 if side == "l" else 1.2, .82 if side == "l" else 1.21, .02), "", {"suffix": ":flap", "only": "panels"})] if side == "l" else []
        return c

    def extra(b, pieces, light):
        P = pieces[0] if light else Piece("brightwork")
        # ---- the displays
        front = lambda u, v: (.88 - 1.76 * u, on_front(b, .88 - 1.76 * u, 2.505 + .22 * v)[0] + .004, 2.505 + .22 * v)
        board(pieces, "display_front", front, (-1, 0, 0), (0, 0, 1), 14, light, 6)
        d0, d1 = 2.10, 3.24
        x = on_side(b, y0 - d0, 2.49)[0] + .004
        board(pieces, "display_side", lambda u, v: (x + .002 - .004 * v, y0 - d1 + (d1 - d0) * u, 2.425 + .119 * v), (0, 1, 0), (0, 0, 1), 1, light)
        yr = on_front(b, 0, 2.55, False)[0] - .010
        board(pieces, "display_rear", lambda u, v: (-.33 + .66 * u, yr - .004 + .012 * v, 2.44 + .22 * v), (1, 0, 0), (0, 0, 1), 1, light)
        # ---- mirrors on arms from the corners of the roof
        for s in (1, -1):
            hanging_mirror(P, s * 1.435, y0 + .02, 1.98, .125, .055, .235, "trim", light)
            pts = [(s * 1.02, y0 - .36, 2.74), (s * 1.18, y0 - .10, 2.76), (s * 1.34, y0 + .05, 2.68), (s * 1.42, y0 + .06, 2.45), (s * 1.435, y0 + .03, 2.18)]
            tube(P, "trim", pts if light else bspline(pts, 12), .026, 5 if light else 12)
            if not light:
                hanging_mirror(P, s * 1.435, y0 + .02, 1.62, .115, .050, .095, "trim")
                tube(P, "trim", [(s * 1.435, y0 + .02, 1.80), (s * 1.435, y0 + .02, 1.68)], .020, 8)
        # ---- what stands on the roof
        for a, z, hw, h in ((3.6, 6.5, .92, .12), (8.1, 9.7, .80, .10)):
            if light:
                brick(P, "paint", (-hw, y0 - z, 2.97), (hw, y0 - a, 2.985 + h), .04)
                continue
            f = lambda X, Y, Z: box(X, Y, Z, (0, y0 - (a + z) / 2, 2.96), (hw - .5 * np.maximum(Z - 2.99, 0), (z - a) / 2 - .8 * np.maximum(Z - 2.99, 0), .03 + h), .05)
            solid(P, "paint", f, (-hw - .05, y0 - z - .05, 2.94), (hw + .05, y0 - a + .05, 3.12), .030, relax=1)
            for k in range(3):
                yy = y0 - a - (z - a) * (k + .5) / 3
                v, n, t, uv = lathe([(0, .004), (.20, .004), (.205, .0), (.225, .0), (.23, -.006)], 28, "z")
                n = np.tile([0, 0, 1.0], (len(v), 1))
                P.add("in_black", v + [0, yy, 2.992 + h], n, np.vstack([t, t[:, ::-1]]), uv)
                for q in np.radians([0, 60, 120]):
                    tube(P, "metal_dark", [(-.21 * np.cos(q), yy - .21 * np.sin(q), 2.998 + h), (.21 * np.cos(q), yy + .21 * np.sin(q), 2.998 + h)], .006, 5)
        if light:
            for s in (1, -1):
                brick(P, "ind_r" if s > 0 else "ind_l", (s * 1.05, b.y1 - .004, 2.56), (s * 1.10, b.y1 + .10, 2.72), .01)
            return
        # ---- behind: a second pair of brake lamps and indicators high up, louvres, plate, bumper line
        for s in (1, -1):
            for z, mat in ((2.62, "ind_r" if s > 0 else "ind_l"), (2.50, "brake")):
                y = on_front(b, s * 1.02, z, False)[0]
                f = lambda X, Y, Z: box(X, Y, Z, (s * 1.02, y, z), (.045, .012, .045), .012)
                solid(P, mat, f, (s * 1.02 - .06, y - .03, z - .06), (s * 1.02 + .06, y + .03, z + .06), .010, relax=0)
        for k in range(9):
            z = .605 + k * .037
            y = on_front(b, 0, z, False)[0]
            brick(P, "trim", (-.71, y + .004, z), (.71, y + .030, z + .012), .004)
        y = on_front(b, 0, 1.40, False)[0]
        brick(P, "trim", (-.14, y - .016, 1.385), (.14, y + .01, 1.405), .006)
        for k in range(8):
            z = .59 + k * .040
            for s in (1, -1):
                x = on_side(b, y0 - 10.9, z)[0]
                brick(P, "trim", (s * (x - .026), y0 - 11.44, z), (s * (x - .002), y0 - 10.31, z + .012), .004)
        # ---- along the sides: reflectors, marker lamps, a rubbing strip, door buttons
        for s in (1, -1):
            for d in (3.55, 5.1, 6.7 if s < 0 else 5.8, 9.9, 11.3):
                x = on_side(b, y0 - d, .70)[0]
                f = lambda X, Y, Z: box(X, Y, Z, (s * x, y0 - d, .70), (.009, .045, .016), .006)
                solid(P, "marker", f, (s * x - .02, y0 - d - .06, .67), (s * x + .02, y0 - d + .06, .73), .010, relax=0)
            x = on_side(b, y0 - 1.2, 1.55)[0]
        for mid in (f_at, m_at):
            x = on_side(b, y0 - mid, 1.2)[0]
            for s in (1, -1):  # a rubber edge where the leaves meet, and a grab bar on each seen through the glass
                pass
        for s in (1, -1):  # amber lamps on the front corners of the roof
            z = 2.87
            y = on_front(b, s * .98, z)[0]
            f = lambda X, Y, Z: box(X, Y, Z, (s * .98, y, z), (.05, .02, .014), .008)
            solid(P, "marker", f, (s * .98 - .07, y - .04, z - .03), (s * .98 + .07, y + .04, z + .03), .010, relax=0)
        # Its badge: three bars under the windscreen, wide to narrow.
        from designs_more import band
        for k, w in enumerate((.12, .08, .04)):
            z = .800 + k * .030
            pts = [(x, on_front(b, x, z)[0] + .003, z) for x in np.linspace(-w, w, 9)]
            band(P, "chrome", pts[::-1], .016, .012)
        tube(P, "exhaust", [(-.95, b.y1 + .55, .33), (-1.02, b.y1 + .20, .32), (-1.02, b.y1 + .06, .31)], .045, 18)
        # ---- underneath
        for y, half in ((ax[0], .82), (ax[1], .62)):
            if y < 0:
                ch.axle(P, y, R, half, True, .07)
            else:  # a dropped beam that passes under the low floor
                tube(P, "frame", [(-.92, y, R), (-.74, y, R - .04), (-.62, y, .235), (.62, y, .235), (.74, y, R - .04), (.92, y, R)], .045, 10)
            for s in (1, -1):
                for d in (.36, -.36):
                    ch.bellows(P, s * (.46 if y < 0 else .76), y + d * (1 if y < 0 else .5), .34, .60, .12 if y < 0 else .08)
        tube(P, "metal_dark", [(0, ax[1] - .2, R), (0, ax[1] - 1.1, .52)], .05, 12)
        f = lambda X, Y, Z: box(X, Y, Z, (0, ax[1] - 2.0, .56), (.42, .75, .24), .10)
        solid(P, "metal_dark", f, (-.5, ax[1] - 2.8, .28), (.5, ax[1] - 1.2, .84), .05, relax=0)
        ch.air_tanks(P, .0, ax[0] - 1.1, .36, 2, .085, .7)
        pieces.append(P)

    return {
        "front": S["overhang"], "tyre_seen": 0, "house_from": -.05, "house_end": 0.0, "body_height": 2.98, "two_tone": False, "net": .022, "light_h": .040, "light_open": True,
        "open": [dict(name=k, poly=p, kind="plug", at=float(p[:, 0].mean()), z=(.34, 2.44), sides=(1,), edge="gloss_black") for k, p in leaf.items()],
        "top": [(-.2, .945), (12.2, .945)], "crown": [(0, 0), (12.2, 0)],
        "plan": [(-.1, 1.245), (.4, 1.268), (1.0, 1.272), (11.2, 1.272), (12.1, 1.262)],
        "section": [(.20, .040), (.34, .012), (.50, .0), (.90, .0), (.95, .003), (1.2, .02)],
        "shoulder": [(0, .3), (12.2, .3)], "shoulder_depth": [(-.1, 0), (12.2, 0)], "waist": [(0, 0), (12.2, 0)],
        "bottom": [(-.1, .36), (.25, .29), (.7, .25), (10.9, .25), (11.6, .34), (12.2, .44)],
        "nose": [(.20, .12), (.32, .035), (.46, .0), (.85, .006), (.95, .018), (1.2, .05)],
        "nose_plan": [(-.1, 0), (0, 0), (.1, 0), (.50, .016), (.80, .050), (1.00, .105), (1.13, .185), (1.22, .31), (1.29, .52)],
        "tail": [(.2, .14), (.42, .03), (.60, .0), (2.2, .0), (2.55, .02), (2.78, .065), (2.90, .13), (2.99, .26), (3.1, .5)],
        "tail_plan": [(-.1, 0), (0, 0), (.1, 0), (.60, .010), (.95, .030), (1.12, .075), (1.21, .16), (1.28, .34)],
        "roof": [(-.2, .50), (.012, .92), (.030, 1.20), (.060, 1.60), (.115, 2.05), (.19, 2.45), (.27, 2.70), (.38, 2.85), (.56, 2.935), (.90, 2.975), (1.5, 2.98), (12.4, 2.98)],
        "roof_crown": .035, "roof_mid": 3.0, "ws_bow": .24, "rw_bow": .0,
        "belt": [(0, .94), (12.2, .94)], "cabin": [(-.1, 1.240), (.4, 1.262), (12.2, 1.268)],
        "tumble": .9, "glass_curve": .006, "k_roof": .16, "k_house": .03, "blend": .03, "k_front": .10, "k_rear": .06, "k_bottom": .05,
        "flare": (.0, .0), "arch_gap": .085, "well_to": (.60, .57), "under_z": .30, "arch_lip": .010,
        "cuts": cuts("r"), "cuts_left": cuts("l"),
        "kinds": KINDS | {"air": ("grille", "grille", {"push": (-.035, 0, 0)}), "head": ("lens", "lamp", {"push": (0, -.07, 0)}), "clad": ("trim", "panel", {"gap": .0008})}, "extra": extra,
        "head_in": [("ball", .835, .665, .050, .050), ("ball", .985, .668, .050, .050), ("bar", "drl", [(.76, .735), (.95, .752), (1.10, .752), (1.20, .735)], .0075, .014), ("bar", "ind_r", [(1.10, .615), (1.165, .66), (1.18, .715)], .012, .02)],
        "tail_in": [("ball", 1.135, 1.50, .046, .018, "ind_r"), ("ball", 1.135, 1.36, .046, .018, "taillight"), ("ball", 1.130, 1.22, .046, .018, "brake"), ("ball", 1.125, 1.08, .046, .018, "taillight"), ("ball", 1.120, .94, .046, .018, "reverse")],
        "handles": [], "mirror": None, "exhausts": [], "plate_front": (.31, 0), "plate_rear": (1.20, 0, .004), "wheel": {"sidewall": .205, "blocky": True, "drum": True}, "spoiler": {"at": 11.0, "half": .8},
        "wipers": {"arms": (("wiper_l", -1.00, .98, 86), ("wiper_r", .02, .94, 86)), "z": 1.03},
        "lined": .95, "cabin_in": {"gear": "none", "handbrake": False, "console": False, "visors": False, "inner_mirror": False, "passenger": False, "trim": False, "keys": False,
                     "floor": .34, "feet": .80, "rise": [(7.35, .36)], "ceil": 2.70, "net": .030, "door": .070, "cabin_back": 11.15 - y0 - S["seat"][2], "back_lean": 0.0,
                     "walls": {"body": "bus_panel", "liner": "bus_ceiling", "carpet": "bus_floor"},
                     "seats": "comfort", "seat_w": .255, "seat_tall": .64, "eye_drop": .74, "dash": .52, "dash_z": 1.52, "dash_deep": .66, "dash_tall": .40, "dash_span": (-1.30, -.22), "wrap": .35,
                     "hood_h": .085, "hood_w": .250, "cluster_h": .078, "wheel_r": .212, "wheel_tilt": 52, "wheel_drop": .43, "wheel_fwd": .345, "flat_bottom": False, "spokes": 4, "spoke_h": .016, "hub": .062, "paddles": False, "grip": .0155,
                     "screen": (-.325, .045, .075, .050, 14, 24), "strip": .165, "strip_h": .016, "vents": [(-1.08, .050, .030)], "knobs": (-1.14, -1.06), "knob_z": .235, "buttons": 0, "fit": bus_fit},
    }


def bus_seat():
    """A moulded shell with a cloth cushion and back, hip point at the origin."""
    T = Piece("seat")
    w = .212
    def shell(X, Y, Z):
        yb, zb = turn(Y, Z, -.195, .0, 12)
        back = smax(np.maximum(np.abs(X) - w + .05 * np.clip(zb / .6, 0, 1) ** 3, np.abs(yb + .030) - .020 - .02 * (X / w) ** 2), np.maximum(-.08 - zb, zb - .60), .03)
        pan = smax(np.maximum(np.abs(X) - w, np.abs(Z + .068) - .016), np.abs(Y - .02) - .225, .03)
        return smin(back, pan, .05)
    solid(T, "seat_shell", shell, (-w - .03, -.42, -.14), (w + .03, .30, .66), .020, relax=1)
    f = lambda X, Y, Z: box(X, Y, Z, (0, .035, -.030), (w - .022, .205, .032 - .010 * np.clip((Y - .12) / .1, 0, 1)), .030)
    solid(T, "moquette", f, (-w, -.20, -.08), (w, .27, .03), .024, relax=1)
    def pad(X, Y, Z):
        yb, zb = turn(Y, Z, -.195, .0, 12)
        return smax(box(X, yb, zb, (0, -.002, .285), (w - .030, .024, .265), .024), np.abs(X) - w + .03 + .05 * np.clip(zb / .6, 0, 1) ** 3, .02)
    solid(T, "moquette", pad, (-w, -.40, -.02), (w, -.12, .60), .024, relax=1)
    return T


def put(P, T, at):
    for m, items in T.parts.items():
        for v, n, uv, ao, t in items:
            P.parts.setdefault(m, []).append((v + A(at, float), n, uv, ao, t))


def bus_fit(c, P, pieces):
    """Seats, poles, bells, lights, the driver's cab and the ticket machine."""
    b, S = c.b, c.b.spec
    y0 = b.y0
    low, deck = c.floor, c.floor + .36
    zc = c.o["ceil"]
    G = Piece("partition")  # clear screens, drawn after everything solid
    # ---- seats, where the game puts passengers
    T = bus_seat()
    seats = [(p[0], -p[2], p[1]) for p in S["seat_points"]]
    for x, y, z in seats:
        put(P, T, (x, y, z))
        d = y0 - y
        fl = float(c.floor_at(A(y)))
        if abs(x) > .7 and d < 10.6:  # each pair stands on one frame: a rail to the wall and a leg by the aisle
            s = np.sign(x)
            on_well = z > fl + .53
            zf = z - .20 if on_well else fl
            for q in (.10, -.12):
                tube(P, "metal_dark", [(s * 1.17, y + q, z - .10), (s * .36, y + q, z - .10)], .016, 6)
            if not on_well:
                tube(P, "metal_dark", [(s * .50, y - .02, z - .10), (s * .50, y - .02, zf)], .024, 8)
                brick(P, "metal_dark", (s * .44, y - .14, zf), (s * .56, y + .10, zf + .012), .004)
            tube(P, "pole", [(s * .335, y - .235, z + .40), (s * .315, y - .262, z + .60), (s * .36, y - .280, z + .645), (s * .50, y - .285, z + .650), (s * .62, y - .283, z + .640)], .013, 8)
    brick(P, "bus_panel", (-1.16, y0 - 11.10, deck), (1.16, y0 - 10.72, 1.06), .02)  # the plinth of the back bench
    # The step up to the raised floor at the back: a clean face with a yellow edge.
    brick(P, "bus_floor", (-1.195, y0 - 7.390, low - .01), (1.195, y0 - 7.342, deck + .002), .003)
    brick(P, "pole", (-1.190, y0 - 7.382, deck - .034), (1.190, y0 - 7.338, deck + .005), .003)
    # ---- poles from floor to ceiling, rails along the ceiling, straps
    rail = 2.14
    poles = [(.34, 4.20), (-.34, 4.20), (.34, 5.68), (-.34, 5.68), (.90, 5.94), (.90, 7.30), (-.34, 7.42), (.92, 2.02), (.36, 7.42), (.36, 9.72), (-.36, 9.72), (.36, 10.45), (-.36, 10.45)]
    for x, d in poles:
        z0 = float(c.floor_at(A(y0 - d)))
        tube(P, "pole", [(x, y0 - d, z0), (x, y0 - d, (z0 + zc) / 2), (x, y0 - d, zc + .01)], .0165, 10)
        for z in (z0, zc):
            v, n, t, uv = lathe([(.045, -.012), (.045, .010), (.030, .014), (.0165, .014)], 14, "z")
            P.add("pole", v + [x, y0 - d, z], n, np.vstack([t, t[:, ::-1]]), uv)
    for s in (1, -1):
        path = [(s * .35, y0 - d, rail) for d in np.linspace(3.45 if s > 0 else 2.6, 10.45, 12)]
        tube(P, "pole", path, .0165, 10)
        for d in (3.46 if s > 0 else 2.61, 6.60, 8.6):
            tube(P, "pole", [(s * .35, y0 - d, rail), (s * .35, y0 - d, zc)], .0125, 8)
        for d in np.arange(4.55, 9.5, .62):
            y = y0 - d
            tube(P, "belt", [(s * .35, y, rail + .02), (s * .35, y, rail - .12)], .013, 6, .25)
            ring = [(s * .35, y + .048 * np.cos(q), rail - .175 + .055 * np.sin(q)) for q in np.linspace(0, 2 * np.pi, 13)]
            tube(P, "seat_shell", ring, .0085, 6)
    # Bars beside the doors, and the luggage rack over the right-hand front wheel.
    for d in (5.94, 7.30):
        tube(P, "pole", [(.90, y0 - d, low + .95), (1.17, y0 - d, low + .95)], .014, 8)
    wt = b.R + .085 + b.R + .03
    for z in (wt + .16, wt + .40):
        tube(P, "pole", [(1.17, y0 - 2.20, z), (.66, y0 - 2.20, z), (.62, y0 - 2.26, z), (.62, y0 - 3.20, z), (.66, y0 - 3.26, z), (1.17, y0 - 3.26, z)], .012, 8)
    for d in (2.26, 2.74, 3.20):
        tube(P, "pole", [(.62, y0 - d, wt), (.62, y0 - d, wt + .40)], .012, 8)
    # A padded board for wheelchairs and prams across from the middle door, with its folding seat.
    f = lambda X, Y, Z: box(X, Y, Z, (-.92, y0 - 5.90, low + .82), (.18, .035, .52), .035)
    solid(P, "moquette", f, (-1.13, y0 - 5.97, low + .26), (-.71, y0 - 5.83, low + 1.38), .024, relax=1)
    tube(P, "pole", [(-1.16, y0 - 6.0, low + .92), (-1.12, y0 - 6.05, low + .92), (-1.12, y0 - 7.10, low + .92), (-1.16, y0 - 7.15, low + .92)], .014, 8)
    # Bells: a red button in a black box.
    bells = [(.34, 4.20, low), (-.34, 5.68, low), (.90, 5.94, low), (.90, 7.30, low), (.36, 9.72, deck), (-.36, 10.45, deck), (-.34, 4.20, low)]
    for x, d, z in bells:
        y, z = y0 - d, z + 1.22
        s = -np.sign(x)
        brick(P, "in_black", (x - .026, y - .024, z - .050), (x + .026, y + .024, z + .050), .010)
        v, n, t, uv = lathe([(0, .010), (.012, .009), (.017, .004), (.017, 0)], 16, "x")
        if s < 0:
            v, n = v * [-1, 1, 1], n * [-1, 1, 1]
        P.add("bell", v + [x + s * .026, y, z], n, np.vstack([t, t[:, ::-1]]), uv)
    # ---- ceiling: two rows of lamps, coving with panels for posters, hatches
    for s in (1, -1):
        for k in range(8):
            d = 2.35 + k * 1.10
            brick(P, "tube_light", (s * .62, y0 - d - .98, zc - .012), (s * .74, y0 - d, zc + .01), .005)
        for k in range(8):  # joints between the panels above the windows
            d = 2.0 + k * 1.15
            x = b.house_x(y0 - d, 2.52) - .034
            brick(P, "gap", (s * x, y0 - d - .003, 2.40), (s * (x - .004), y0 - d + .003, zc), .001)
    for d in (4.6, 8.4):
        brick(P, "in_black", (-.36, y0 - d - .36, zc - .010), (.36, y0 - d + .36, zc + .01), .006)
        brick(P, "bus_ceiling", (-.33, y0 - d - .33, zc - .016), (.33, y0 - d + .33, zc + .01), .006)
    # ---- the driver's own corner: a raised floor, a half door, a wall behind
    w = b.house_x(y0 - 1.5, 1.2) - .05
    f = lambda X, Y, Z: smax(box(X, Y, Z, (-(w + .24) / 2, (y0 - 2.06 + c.fire + .04) / 2, (low + c.foot) / 2), ((w - .24) / 2, (c.fire + .04 - y0 + 2.06) / 2, (c.foot - low) / 2), .01), b.outer(X, Y, Z) + .055, .01)
    solid(P, "bus_floor", f, (-w - .02, y0 - 2.09, low - .03), (-.21, c.fire + .08, c.foot + .03), .034, relax=1)
    f = lambda X, Y, Z: smax(box(X, Y, Z, (-.73, c.fire - .10, .98), (.50, .02, .22), .008), b.outer(X, Y, Z) + .055, .01)
    solid(P, "in_soft", f, (-1.26, c.fire - .16, .74), (-.21, c.fire - .04, 1.24), .026, relax=1)
    brick(P, "metal", (-.262, y0 - 2.06, c.foot - .03), (-.236, c.fire + .04, c.foot + .004), .004)
    brick(P, "bus_panel", (-w, y0 - 2.10, low), (-.24, y0 - 2.06, 1.52), .008)
    brick(P, "bus_panel", (-.262, c.ey - .72, c.foot), (-.236, c.yb + .06, 1.30), .008)
    tube(P, "metal", [(-.249, c.ey - .72, 1.315), (-.249, c.yb + .06, 1.315)], .015, 8)
    tube(P, "pole", [(-.249, y0 - 2.08, low), (-.249, y0 - 2.08, 1.6), (-.249, y0 - 2.08, zc)], .0165, 10)
    def pane(a, bb, mat="lens"):
        a, bb = A(a, float), A(bb, float)
        brick(G, mat, a, bb, .002)
    pane((-w, y0 - 2.084, 1.52), (-.27, y0 - 2.076, 2.46))
    pane((-.253, c.ey - .30, 1.33), (-.245, c.yb + .02, 1.86))
    # Ticket machine by the door, with a small lit screen; a tray for change.
    x, y, z = -.205, c.yb + .02, 1.30
    f = lambda X, Y, Z: box(X, *turn(Y, Z, y, z + .10, 0), (x, 0, 0), (.055, .105, .150), .02)
    solid(P, "gloss_black", f, (x - .08, y - .13, z - .08), (x + .08, y + .13, z + .28), .012, relax=0)
    quad(P, "drl", (x + .0565, y, z + .165), (0, .070, 0), (0, 0, .045))
    quad(P, "accent", (x + .0565, y, z + .055), (0, .045, 0), (0, 0, .030))
    brick(P, "metal", (-.24, y - .30, 1.295), (-.13, y - .13, 1.31), .004)
    # A panel of switches by the driver's window: door buttons lit green and red, and the parking brake.
    ys = c.ey + .16
    f = lambda X, Y, Z: box(X, Y, Z, (-w + .10, ys, 1.20), (.10, .26, .17), .03)
    solid(P, "in_soft", f, (-w - .02, ys - .30, 1.0), (-w + .24, ys + .30, 1.41), .016, relax=1)
    for k in range(5):
        for j in range(2):
            q = A([-w + .065 + j * .065, ys - .15 + k * .075, 1.371])
            brick(P, "keys" if k > 1 else ("bell" if j == 0 else "hose_yellow"), q - [.021, .026, .006], q + [.021, .026, .007], .004)
    tube(P, "in_black", [(-w + .16, ys + .20, 1.36), (-w + .16, ys + .21, 1.43)], .010, 8)
    f = lambda X, Y, Z: np.sqrt((X + w - .16) ** 2 + (Y - ys - .213) ** 2 + (Z - 1.448) ** 2) - .022
    solid(P, "hose_red", f, (-w + .12, ys + .17, 1.41), (-w + .20, ys + .25, 1.49), .008, relax=0)
    # The driver's fan, sun blind and the locker over the windscreen.
    f = lambda X, Y, Z: smax(box(X, Y, Z, (0, y0 - .52, 2.60), (1.10, .24, .15), .04), b.house(X, Y, Z) + .035, .01)
    solid(P, "bus_ceiling", f, (-1.15, y0 - .80, 2.40), (1.15, y0 - .20, 2.78), .030, relax=1)
    brick(P, "liner", (-.96, y0 - .385, 2.25), (-.10, y0 - .375, 2.46), .003)
    tube(P, "metal", [(-.97, y0 - .38, 2.25), (-.09, y0 - .38, 2.25)], .008, 6)
    # A round mirror so the driver can see the passengers.
    f = lambda X, Y, Z: box(X, *turn(Y, Z, y0 - .60, 2.30, 14), (-.02, 0, 0), (.17, .012, .075), .012)
    solid(P, "in_black", f, (-.22, y0 - .68, 2.18), (.18, y0 - .52, 2.42), .012, relax=0)
    a = np.radians(14)
    quad(P, "mirror", A([-.02, y0 - .60, 2.30]) + A([0, -np.cos(a), -np.sin(a)]) * .0135, (.155, 0, 0), A([0, -np.sin(a), np.cos(a)]) * .062)
    tube(P, "in_black", [(-.02, y0 - .585, 2.36), (-.02, y0 - .56, 2.47)], .008, 6)
    pieces.append(G)


ALL.update({"bus": bus})
