"""The camper van: a high-roofed panel van with windows, an awning and a small home inside.
Metres back from the nose, metres above the road."""
from surf import *
from body import sym
from designs import ALL, KINDS, cladding
from designs_bus import rect
from parts import on_front, on_side, on_top, quad, tube


def camper(S):
    y0 = S["wheelbase"] / 2 + S["overhang"]
    ws = sym(fillet([(0, 1.185, 0), (.775, 1.195, .05), (.865, 1.235, .03), (.785, 1.90, .08), (0, 1.955, 0)])[1:-1])
    sky = sym(fillet([(0, 2.13, 0), (.46, 2.12, .06), (.41, 2.36, .06), (0, 2.38, 0)])[1:-1])
    d1w = fillet([(1.17, 1.215, .012), (2.03, 1.215, .05), (2.03, 1.915, .07), (1.90, 1.915, .08), (1.46, 1.56, .4)])
    d1 = fillet([(1.40, .37, .04), (2.12, .37, .04), (2.12, 2.03, .05), (1.86, 2.03, .09), (1.06, 1.29, .07), (1.03, 1.10, .1), (1.12, .90, .12), (1.38, .70, .12)])
    slide = fillet([(2.145, .345, .04), (3.445, .345, .04), (3.445, 2.12, .06), (2.145, 2.12, .05)])
    gr = sym(fillet([(0, .640, 0), (.48, .640, .04), (.56, .72, .04), (.50, .865, .05), (0, .885, 0)])[1:-1])
    low = sym(fillet([(0, .30, 0), (.56, .30, .03), (.66, .38, .04), (.58, .50, .04), (0, .51, 0)])[1:-1])
    lamp = fillet([(.595, .800, .04), (.80, .765, .06), (.945, .83, .05), (.955, 1.035, .04), (.83, 1.045, .06), (.63, .930, .06)])
    tail = fillet([(.885, .90, .02), (1.03, .90, .02), (1.03, 1.56, .03), (.915, 1.56, .04)])
    rear_door = sym(fillet([(0, .53, 0), (.80, .535, .06), (.862, .80, .06), (.862, 1.85, .10), (.80, 2.14, .08), (0, 2.17, 0)])[1:-1])
    rear_glass = fillet([(.075, 1.36, .05), (.73, 1.36, .05), (.69, 1.92, .06), (.075, 1.93, .05)])
    hood = sym(fillet([(0, .20, 0), (.60, .24, .08), (.76, .44, .12), (.80, .74, .10), (.70, .90, .06), (0, .82, 0)])[1:-1])
    line = Curve([(-.2, .86), (1.0, .875), (2.6, .89), (3.7, .97), (4.6, 1.20), (5.3, 1.62), (6.1, 2.35)])
    def ribbon(up, half, d_from=1.0):
        return lambda v: np.where(np.abs(v[:, 0]) > .5, np.maximum(np.abs(v[:, 2] - line(y0 - v[:, 1]) - up) / np.sqrt(1 + line.slope(y0 - v[:, 1]) ** 2) - half - .012 * np.clip(y0 - v[:, 1] - 2, 0, 4), d_from - (y0 - v[:, 1])), .12)

    def cuts(side):
        panes = [d1w] + ([rect(2.29, 3.30, 1.235, 1.86, .09), rect(3.68, 4.42, 1.56, 1.90, .07)] if side == "r" else [rect(2.27, 3.02, 1.235, 1.86, .09)]) + [rect(4.76, 5.46, 1.53, 1.90, .07)]
        c = [("ws", ws, "ws"), ("rear", rear_glass, "rw")] + [("side", p, "sw") for p in panes]
        c += [("ws", ws, "frit", {"ring": (0, .032), "only": "ws"}), ("rear", rear_glass, "frit", {"ring": (0, .030), "only": "rw"})] + [("side", p, "frit", {"ring": (0, .014 if k == 0 else .032), "only": "sw"}) for k, p in enumerate(panes)]
        c += [("front", sky, "sunroof"), ("front", gr, "grille"), ("front", low, "grille"), ("front", lamp, "head", {"back": (.60, 0)}), ("rear", tail, "tail", {"back": (5.74, 0)}),
              (cladding(S, .95, .345, .045), None, "clad"),
              (ribbon(0, .050), None, "", {"suffix": "@stripe", "only": "body", "length": .016}), (ribbon(-.115, .010), None, "", {"suffix": "@stripe", "only": "body", "length": .016}),
              ("side", d1, "", {"suffix": ":d1", "only": "panels"})]
        if side == "r":
            c += [("side", slide, "", {"suffix": ":slide", "only": "panels"})]
        else:
            c += [("side", rect(3.90, 4.10, .52, .70, .02), "", {"suffix": ":flap", "only": "panels"})]
        c += [("top", hood, "", {"suffix": ":hood", "only": "panels"}), ("rear", rear_door, "", {"suffix": ":rear", "only": "panels"})]
        return c

    def extra(b, pieces, light):
        P = pieces[0] if light else Piece("brightwork")
        # The awning's case along the right of the roof.
        a0, a1 = 2.20, 5.50
        z = 2.36
        x = on_side(b, np.linspace(y0 - a0, y0 - a1, 9), np.full(9, z)).max() + .045
        f = lambda X, Y, Z: smax(box(X, Y, Z, (x, y0 - (a0 + a1) / 2, z), (.050, (a1 - a0) / 2, .062), .035), X * 0 - 9, .01)
        if light:
            brick(P, "cupboard", (x - .05, y0 - a1, z - .06), (x + .05, y0 - a0, z + .06), .02)
            brick(P, "gloss_black", (-.45, y0 - 5.35, 2.62), (.45, y0 - 4.15, 2.665), .01)
            brick(P, "cupboard", (-.24, y0 - 3.65, 2.60), (.24, y0 - 3.17, 2.70), .02)
            return
        solid(P, "galvanised", f, (x - .08, y0 - a1 - .03, z - .09), (x + .08, y0 - a0 + .03, z + .09), .020, relax=1)
        brick(P, "gap", (x - .02, y0 - a1 + .03, z - .066), (x + .035, y0 - a0 - .03, z - .058), .002)
        for d in (a0 + .015, a1 - .015):
            brick(P, "trim", (x - .056, y0 - d - .02, z - .068), (x + .056, y0 - d + .02, z + .068), .02)
        for d in (2.7, 3.85, 5.0):
            q = on_side(b, y0 - d, z - .02)[0]
            brick(P, "trim", (q - .02, y0 - d - .03, z - .03), (x - .02, y0 - d + .03, z + .05), .006)
        # On the roof: a solar panel, two vents with smoked lids, an aerial.
        zt = on_top(b, 0, y0 - 4.75)[0]
        brick(P, "galvanised", (-.47, y0 - 5.37, zt + .015), (.47, y0 - 4.13, zt + .038), .006)
        brick(P, "gloss_black", (-.445, y0 - 5.345, zt + .03), (.445, y0 - 4.155, zt + .0395), .002)
        for k in range(1, 6):
            brick(P, "chrome_dark", (-.445, y0 - 5.345 + k * 1.19 / 6 - .001, zt + .0393), (.445, y0 - 5.345 + k * 1.19 / 6 + .001, zt + .0402), .0003)
        for d, s2 in ((3.41, .24), (5.62, .16)):
            zz = on_top(b, 0, y0 - d)[0]
            f = lambda X, Y, Z: box(X, Y, Z, (0, y0 - d, zz + .02), (s2 - .4 * np.maximum(Z - zz - .02, 0), s2 - .4 * np.maximum(Z - zz - .02, 0), .038), .025)
            solid(P, "cupboard" if s2 > .2 else "in_black", f, (-s2 - .03, y0 - d - s2 - .03, zz - .03), (s2 + .03, y0 - d + s2 + .03, zz + .08), .018, relax=1)
        # Behind: the line between the two doors, hinges, handle, a ladder on the left one.
        zs = np.linspace(.545, 2.15, 15)
        ys = on_front(b, zs * 0, zs, False)
        for k in range(14):
            brick(P, "gap", (-.0022, min(ys[k], ys[k + 1]) - .0012, zs[k]), (.0022, max(ys[k], ys[k + 1]) + .004, zs[k + 1]), .0003)
        for s in (1, -1):
            for zz in (.86, 1.24, 2.02):
                q = on_front(b, s * .885, zz, False)[0]
                brick(P, "trim", (s * .845, q - .016, zz - .035), (s * .915, q + .02, zz + .035), .006)
        q = on_front(b, .13, 1.10, False)[0]
        brick(P, "trim", (.05, q - .024, 1.075), (.22, q + .004, 1.125), .010)
        for xx in (-.62, -.34):
            pts = [(xx, on_front(b, xx, zz, False)[0] - .060, zz) for zz in np.linspace(.72, 2.30, 9)]
            pts = [(xx, on_front(b, xx, .70, False)[0], .69)] + pts + [(xx, on_front(b, xx, 2.38, False)[0] + .02, 2.42)]
            tube(P, "galvanised", bspline(pts, 26), .0125, 9)
        for zz in np.arange(.86, 2.3, .26):
            q = on_front(b, -.48, zz, False)[0] - .060
            tube(P, "galvanised", [(-.62, q, zz), (-.48, q, zz), (-.34, q, zz)], .0115, 8)
        brick(P, "brake", (-.16, on_front(b, 0, 2.25, False)[0] - .010, 2.235), (.16, on_front(b, 0, 2.25, False)[0] + .02, 2.262), .005)
        # The sliding door's rail and its handle.
        zr = 1.155
        yy = np.linspace(y0 - 3.50, y0 - 4.66, 12)
        xx = on_side(b, yy, np.full(12, zr))
        for k in range(11):
            brick(P, "in_black", (min(xx[k], xx[k + 1]) - .012, yy[k + 1], zr - .016), (max(xx[k], xx[k + 1]) + .0015, yy[k], zr + .016), .001)
        q = on_side(b, y0 - 2.29, 1.02)[0]
        f = lambda X, Y, Z: smax(np.abs(b.outer(X, Y, Z) - .012) - .0085, np.sqrt(np.maximum(np.abs(Z - 1.02) - .075, 0) ** 2 + (Y - (y0 - 2.29)) ** 2) - .015, .008)
        solid(P, "trim", f, (q - .04, y0 - 2.33, .92), (q + .05, y0 - 2.25, 1.12), .006)
        # Side markers and the step under the sliding door.
        for s in (1, -1):
            for d in (2.6, 5.5):
                q = on_side(b, y0 - d, .60)[0]
                brick(P, "marker", (s * (q - .01), y0 - d - .04, .588), (s * (q + .007), y0 - d + .04, .612), .004)
        brick(P, "galvanised", (.78, y0 - 3.22, .235), (1.00, y0 - 2.44, .262), .006)
        # A small table lamp by the awning, and the hook-up socket.
        brick(P, "trim", (-on_side(b, y0 - 4.35, .80)[0] - .010, y0 - 4.42, .73), (-on_side(b, y0 - 4.35, .80)[0] + .02, y0 - 4.28, .87), .010)
        pieces.append(P)

    return {
        "front": S["overhang"], "body_height": 2.64, "house_end": 0.0, "two_tone": False,
        "open": [dict(name="side", poly=slide, kind="slide", at=2.8, z=(.36, 2.1), sides=(1,))],
        "top": [(-.2, .84), (0, .93), (.12, .995), (.35, 1.07), (.65, 1.145), (.9, 1.195), (1.2, 1.21), (6.2, 1.21)], "crown": [(0, .035), (.7, .05), (1.2, .02), (6.2, .0)],
        "hump": [(-.1, .005), (.4, .022), (.85, .02), (1.3, 0), (6.2, 0)], "hump_x": .80, "hump_w": .22,
        "plan": [(-.1, .86), (.25, .935), (.6, .972), (.95, .990), (1.5, 1.004), (2.2, 1.014), (5.0, 1.017), (5.8, 1.008), (6.2, .985)],
        "section": [(.10, .085), (.22, .035), (.40, .008), (.62, .0), (1.0, .0), (1.22, .010), (1.4, .02)],
        "shoulder": [(0, .90), (.95, 1.02), (1.8, 1.075), (6.2, 1.085)], "shoulder_depth": [(-.1, 0), (.8, .006), (1.4, .013), (5.4, .013), (6.0, .006)],
        "waist": [(1.0, 0), (1.6, .008), (5.2, .008), (5.7, 0)], "waist_z": .68,
        "bottom": [(-.1, .28), (.2, .225), (.6, .20), (5.2, .20), (5.7, .27), (6.2, .36)],
        "nose": [(.05, .17), (.18, .07), (.32, .015), (.46, .0), (.64, .004), (.78, .028), (.90, .08), (1.0, .18), (1.1, .42), (1.2, .8)],
        "nose_plan": [(-.1, 0), (0, 0), (.1, 0), (.45, .022), (.68, .080), (.84, .175), (.95, .33), (1.05, .60)],
        "tail": [(.2, .14), (.36, .045), (.52, .0), (.70, .0), (1.4, .008), (2.1, .040), (2.38, .085), (2.54, .16), (2.64, .30), (2.8, .5)],
        "tail_plan": [(-.1, 0), (0, 0), (.1, 0), (.60, .008), (.82, .030), (.94, .085), (1.0, .17), (1.05, .36)],
        "roof": [(.45, .93), (.60, 1.05), (.78, 1.195), (1.15, 1.505), (1.55, 1.835), (1.80, 2.035), (2.05, 2.225), (2.30, 2.390), (2.55, 2.510), (2.85, 2.585), (3.3, 2.625), (4.2, 2.635), (6.4, 2.625)],
        "roof_crown": .055, "roof_mid": 2.8, "ws_bow": .23, "rw_bow": .0,
        "belt": [(.45, .99), (.75, 1.13), (1.1, 1.185), (1.6, 1.20), (6.2, 1.20)],
        "cabin": [(.45, .70), (.8, .845), (1.1, .910), (1.6, .965), (2.2, .994), (5.2, 1.002), (6.2, .985)],
        "tumble": 2.6, "glass_curve": .036, "k_roof": .16, "k_house": .035, "blend": .06, "k_front": .12, "k_rear": .07,
        "flare": (.014, .014), "flare_w": .16, "arch_gap": .055,
        "ridges": [(lambda d: .50 + .06 * d, .15, .7, .012, .03)],
        "cuts": cuts("r"), "cuts_left": cuts("l"), "kinds": KINDS, "extra": extra,
        "head_in": [("ball", .720, .862, .044, .050), ("ball", .850, .885, .036, .050), ("bar", "drl", [(.64, .815), (.80, .790), (.915, .848), (.925, .96)], .0065, .012), ("bar", "ind_r", [(.70, .950), (.82, 1.005), (.90, 1.010)], .008, .014)],
        "tail_in": [("cells", "ind_r", .915, .975, 1.44, 1.53, 1, 2, .02), ("cells", "brake", .905, .975, 1.24, 1.42, 1, 3, .02), ("cells", "taillight", .905, .975, 1.04, 1.22, 1, 3, .02), ("cells", "reverse", .905, .975, .925, 1.015, 1, 2, .02)],
        "handles": [(1.95, 1.02, .085)], "handle_mat": "trim", "mirror": {"at": 1.24, "rise": .185, "size": 1.25, "tall": .118, "mat": "trim", "out": .035}, "exhausts": [(-.62, .27, .032, 1.0, .10)],
        "plate_front": (.40, -2), "plate_rear": (.66, 0, .004), "fin": 2.95, "wheel": {"sidewall": .130}, "spoiler": {"at": 5.80, "half": .62},
        "wipers": {"arms": (("wiper_l", -.70, .74, 85), ("wiper_r", .02, .66, 85)), "z": 1.215},
        "cabin_in": {"gear": "none", "handbrake": False, "console": False, "seats": "comfort", "seat_w": .255, "seat_tall": .62, "cabin_back": 5.90 - y0 - S["seat"][2], "back_lean": 0.0, "floor": .66, "ceil": 2.55, "net": .022, "eye_drop": .73, "arm": -.02, "door": .075,
                     "walls": {"carpet": "bus_floor"}, "dash": .55, "dash_drop": .30, "dash_deep": .60, "hood_h": .080, "hood_w": .205, "cluster_h": .064, "wheel_r": .192, "wheel_tilt": 32, "wheel_drop": .37, "wheel_fwd": .40, "flat_bottom": False, "spokes": 4, "paddles": False,
                     "screen": (0.02, .000, .130, .078, 8, 9), "strip": .150, "strip_h": .016, "vents": [(-.80, .050, .028), (.80, .050, .028), (-.075, .062, .020, .175), (.095, .062, .020, .175)], "knob_z": .225, "buttons": .262, "visor": -.02, "inner_mirror": True, "fit": camper_fit},
    }


def camper_fit(c, P, pieces):
    """The home behind the seats: a bench and table on the left, kitchen by the sliding door, a wardrobe, a bed across the back."""
    b = c.b
    y0 = b.y0
    fl = c.floor
    wall = lambda d, z: float(b.house_x(y0 - d, max(z, 1.21))) - .034
    def cabinet(x0, x1, d0, d1, z0, z1, mat="cupboard"):
        brick(P, mat, (x0, y0 - d1, z0), (x1, y0 - d0, z1), .008)
    def door(x, d0, d1, z0, z1, side, handle="metal"):  # a cupboard door on a face looking into the cabin
        brick(P, "gap", (x, y0 - d1, z0), (x - side * .001, y0 - d0, z1), .0004)
        brick(P, "cupboard", (x, y0 - d1 + .003, z0 + .003), (x - side * .014, y0 - d0 - .003, z1 - .003), .004)
        m = (d0 + d1) / 2
        brick(P, handle, (x - side * .014, y0 - m - .05, z1 - .055), (x - side * .026, y0 - m + .05, z1 - .043), .004)
    # Bench with two belted places behind the driver.
    cabinet(-.955, .02, 2.42, 2.98, fl, .925)
    f = lambda X, Y, Z: box(X, Y, Z, (-.415, y0 - 2.655, .975), (.425, .275, .062), .045) - .004 * np.cos(X * 24) * np.cos((Y - y0) * 24)
    solid(P, "bedding", f, (-.88, y0 - 2.97, .88), (.05, y0 - 2.35, 1.08), .024)
    f = lambda X, Y, Z: box(X, *turn(Y, Z, y0 - 2.935, 1.36, 8), (-.415, 0, 0), (.425, .055, .33), .045)
    solid(P, "bedding", f, (-.88, y0 - 3.08, .98), (.05, y0 - 2.80, 1.74), .024)
    for x in (-.62, -.20):
        f = lambda X, Y, Z: box(X, *turn(Y, Z, y0 - 2.965, 1.78, 8), (x, 0, 0), (.115, .035, .070), .04)
        solid(P, "bedding", f, (x - .15, y0 - 3.05, 1.68), (x + .15, y0 - 2.88, 1.89), .018)
        tube(P, "belt", [(x - .17, y0 - 2.87, 1.05), (x - .15, y0 - 2.855, 1.35), (x - .14, y0 - 2.905, 1.68)], .022, 6, .12)
    # Table on one leg.
    f = lambda X, Y, Z: smax(outline_distance(fillet([(-.93, y0 - 2.42, .02), (-.18, y0 - 2.42, .10), (-.18, y0 - 2.10, .10), (-.93, y0 - 2.10, .02)]), X, Y), np.abs(Z - 1.345) - .013, .006)
    solid(P, "worktop", f, (-.96, y0 - 2.45, 1.32), (-.15, y0 - 2.07, 1.37), .012, relax=0)
    tube(P, "metal", [(-.50, y0 - 2.26, fl), (-.50, y0 - 2.26, 1.33)], .026, 14)
    # Kitchen: fridge and drawers below, a hob and a sink in the top.
    k0, k1, kx, kz = 3.50, 4.56, .43, 1.50
    cabinet(kx, .955, k0, k1, fl, kz - .03)
    brick(P, "worktop", (kx - .022, y0 - k1, kz - .03), (.965, y0 - k0 + .015, kz), .006)
    door(kx, 3.53, 4.02, fl + .05, 1.22, 1)
    for z0, z1 in ((fl + .05, .98), (.99, 1.22), (1.23, 1.44)):
        door(kx, 4.03, 4.53, z0, z1, 1)
    door(kx, 3.53, 4.02, 1.23, 1.44, 1)
    brick(P, "gloss_black", (.50, y0 - 3.98, kz), (.86, y0 - 3.58, kz + .008), .004)
    for x, d in ((.68, 3.68), (.68, 3.88)):
        for r in (.075, .045):
            tube(P, "metal_dark", [(x + r * np.cos(q), y0 - d + r * np.sin(q), kz + .020) for q in np.linspace(0, 2 * np.pi, 19)], .004, 6)
        for q in np.radians([0, 90, 180, 270]):
            tube(P, "metal_dark", [(x + .02 * np.cos(q), y0 - d + .02 * np.sin(q), kz + .010), (x + .09 * np.cos(q), y0 - d + .09 * np.sin(q), kz + .026)], .004, 5)
    v, n, t, uv = lathe([(0, -.13), (.13, -.13), (.155, -.10), (.160, .0), (.172, .004), (.176, .0)], 32, "z")
    n = np.where((n[:, 2:3] < -.2), -n, n) * [1, 1, 1]
    n[:, :2] = np.where((v[:, 2:3] < -.001) & (np.linalg.norm(v[:, :2], axis=1, keepdims=True) > .1), -unit(v[:, :2] + 1e-9), n[:, :2])
    P.add("steel", v + [.68, y0 - 4.28, kz + .003], unit(n + 1e-9), np.vstack([t, t[:, ::-1]]), uv)
    tube(P, "chrome", bspline([(.89, y0 - 4.28, kz), (.89, y0 - 4.28, kz + .14), (.88, y0 - 4.28, kz + .24), (.80, y0 - 4.28, kz + .27), (.73, y0 - 4.28, kz + .24), (.72, y0 - 4.28, kz + .20)], 20), .011, 10)
    # A kettle on the hob.
    v, n, t, uv = lathe([(0, 0), (.070, 0), (.074, .01), (.068, .07), (.045, .115), (.02, .125), (.012, .14), (0, .142)], 26, "z")
    if (n * (v - v.mean(0))).sum() < 0:
        n = -n
    P.add("hose_red", v + [.68, y0 - 3.68, kz + .026], n, np.vstack([t, t[:, ::-1]]), uv)
    tube(P, "in_black", [(.68 + .07 * np.cos(q), y0 - 3.68, kz + .12 + .075 * np.sin(q)) for q in np.linspace(.1, np.pi - .1, 11)], .007, 6)
    tube(P, "hose_red", [(.73, y0 - 3.68, kz + .08), (.80, y0 - 3.68, kz + .135)], .010, 8)
    # Wardrobe behind the bench; lockers under the roof on both sides.
    w = wall(3.6, 2.4)
    cabinet(-.955, -.36, 3.10, 4.30, fl, 1.60)
    cabinet(-w, -.36, 3.10, 4.30, 1.60, 2.52)
    door(-.36, 3.13, 3.70, fl + .06, 2.44, -1)
    door(-.36, 3.71, 4.27, fl + .06, 1.52, -1)
    door(-.36, 3.71, 4.27, 1.54, 2.44, -1)
    for s, d0, d1 in ((1, 3.50, 4.60), (1, 4.64, 5.84), (-1, 4.34, 5.84)):
        w = wall(5.0, 2.45) + .01
        cabinet(s * .56, s * w, d0, d1, 2.12, 2.52)
        m = (d0 + d1) / 2
        for a, z in ((d0 + .02, m - .002), (m + .002, d1 - .02)):
            door(s * .56, a, z, 2.15, 2.48, s)
        brick(P, "tube_light", (s * .58, y0 - d1 + .05, 2.105), (s * .60, y0 - d0 - .05, 2.121), .003)
    # The bed across the back, with drawers under it.
    bz = 1.20
    cabinet(-.95, .95, 4.62, 5.86, fl, bz - .12)
    for x in (-.62, 0, .62):
        brick(P, "gap", (x - .30, y0 - 4.62, fl + .06), (x + .30, y0 - 4.619, bz - .16), .0004)
        brick(P, "cupboard", (x - .297, y0 - 4.62, fl + .063), (x + .297, y0 - 4.606, bz - .163), .004)
        brick(P, "metal", (x - .05, y0 - 4.608, bz - .215), (x + .05, y0 - 4.596, bz - .203), .004)
    f = lambda X, Y, Z: box(X, Y, Z, (0, y0 - 5.24, bz - .05), (.93, .60, .075), .045)
    solid(P, "curtain", f, (-.97, y0 - 5.88, bz - .15), (.97, y0 - 4.60, bz + .06), .034)
    f = lambda X, Y, Z: box(X, Y, Z, (.20, y0 - 5.235, bz + .040 + .012 * np.sin(X * 13 + Y * 8) + .008 * np.sin(X * 31)), (.75, .615, .036), .034)
    solid(P, "bedding", f, (-.60, y0 - 5.89, bz - .03), (.98, y0 - 4.58, bz + .12), .028)
    for d in (4.94, 5.52):
        f = lambda X, Y, Z: (np.sqrt(((X + .74) / .19) ** 2 + ((Y - y0 + d) / .25) ** 2 + ((Z - bz - .075) / .075) ** 2 + 1e-9) - 1) * .075
        solid(P, "pillow", f, (-.95, y0 - d - .27, bz - .04), (-.53, y0 - d + .27, bz + .17), .022)
    # Curtains gathered at the sides of the living-room windows; a lamp in the ceiling.
    for s, d in ((-1, 2.29), (-1, 3.03), (1, 4.72), (-1, 4.72), (1, 5.50), (-1, 5.50)):
        x = wall(d, 1.6) - .030
        z0, z1 = (1.20 if d < 4 else 1.47), 1.95
        f = lambda X, Y, Z: np.maximum(np.sqrt(((X - s * x) / .028) ** 2 + ((Y - y0 + d) / .055) ** 2 + 1e-9) * .028 - .028 - .006 * np.sin((Y - y0) * 210), np.maximum(Z - z1, z0 - Z))
        solid(P, "bedding", f, (s * x - .05, y0 - d - .08, z0 - .02), (s * x + .05, y0 - d + .08, z1 + .02), .014, relax=0)
    brick(P, "tube_light", (-.10, y0 - 3.10, 2.535), (.10, y0 - 2.70, 2.555), .006)


ALL.update({"camper": camper})
