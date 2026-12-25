"""The lorry tractor and the city bus. Metres back from the nose, metres above the road."""
from surf import *
from body import sym
from designs import ALL, KINDS, cladding, line_x, pillar
from designs_more import around, band, oval
from parts import on_front, on_side, on_top, quad, tube
import chassis as ch


# ---------------------------------------------------------------- lorry

def lorry(S):
    ws = sym(fillet([(0, 2.10, 0), (.96, 2.105, .06), (1.075, 2.16, .07), (1.045, 2.88, .10), (0, 2.96, 0)])[1:-1])
    dlo = fillet([(.38, 2.00, .05), (.80, 2.12, .15), (1.50, 2.18, .05), (1.52, 2.84, .09), (.66, 2.88, .10), (.44, 2.50, .3)])
    door = fillet([(.28, 1.23, .06), (1.60, 1.20, .07), (1.62, 2.98, .09), (.58, 3.00, .12), (.30, 2.40, .4), (.25, 1.70, .3)])
    mask = sym(fillet([(0, 1.845, 0), (1.02, 1.85, .05), (1.16, 1.93, .06), (1.14, 2.15, .04), (0, 2.14, 0)])[1:-1])
    gr = sym(fillet([(0, 1.02, 0), (.74, 1.02, .05), (.86, 1.13, .06), (.80, 1.76, .08), (0, 1.80, 0)])[1:-1])
    low = sym(fillet([(0, .43, 0), (.50, .43, .04), (.58, .56, .04), (.54, .73, .04), (0, .74, 0)])[1:-1])
    lamp = fillet([(.66, .60, .05), (1.02, .56, .06), (1.17, .64, .05), (1.18, .90, .04), (.98, .88, .10), (.70, .78, .06)])
    steps = fillet([(.24, .47, .04), (.67, .47, .05), (.70, .80, .10), (.66, 1.10, .05), (.24, 1.10, .05)])
    locker = fillet([(1.74, 1.24, .04), (2.24, 1.24, .04), (2.24, 1.84, .04), (1.74, 1.84, .04)])
    y0 = S["wheelbase"] / 2 + S["overhang"]
    ax = [-a["z"] for a in S["axles"]]
    R = S["wheel_radius"]

    def extra(b, pieces, light):
        P = pieces[0] if light else Piece("brightwork")
        Q = P if light else Piece("chassis")
        yb = y0 - S["length"]  # the very back
        cab = y0 - 2.42
        ch.rail(Q, "frame", .42, yb + .06, y0 - .55, .80, 1.05, .085)
        hitch = -S["hitch"][2]
        ch.fifth_wheel(Q, hitch, S["hitch"][1], light)
        # Mudguards over the twin tyres.
        for s in (1, -1):
            for y in ax[1:]:
                if light:
                    ch.guard(Q, "trim", s * .62, s * 1.24, y, R, R + .11, 20, 160, light=True)
                else:
                    ch.guard(Q, "trim", s * .60, s * 1.245, y, R, R + .112, 57, 123, lip=.024)
                    ch.guard(Q, "trim", s * .60, s * 1.245, y, R, R + .112, 4 if y == ax[1] else 29, 56.5, lip=.024)
                    ch.guard(Q, "trim", s * .60, s * 1.245, y, R, R + .112, 123.5, 178 if y == ax[2] else 151, lip=.024)
        # Tanks along the sides: fuel on the right, silencer and batteries on the left.
        ya, yz = y0 - 2.62, y0 - 3.92
        def tank(X, Y, Z, s, a, z, lo=.45, hi=1.02):
            return smax(box(X, Y, Z, (s * .86, (a + z) / 2, (lo + hi) / 2), (.345, abs(a - z) / 2, (hi - lo) / 2), .14), -9 + 0 * X, .01)
        h = .055 if light else .026
        solid(Q, "galvanised" if not light else "chrome_dark", lambda X, Y, Z: tank(X, Y, Z, 1, ya, yz), (.48, yz - .05, .40), (1.25, ya + .05, 1.07), h)
        solid(Q, "chrome_dark", lambda X, Y, Z: tank(X, Y, Z, -1, ya, ya - .62), (-1.25, ya - .67, .40), (-.48, ya + .05, 1.07), h)
        solid(Q, "trim", lambda X, Y, Z: box(X, Y, Z, (-.86, yz + .30, .735), (.345, .30, .285), .03), (-1.25, yz - .05, .40), (-.48, yz + .65, 1.07), h)
        # Lamps, plate and the last cross member.
        brick(Q, "frame", (-.42, yb + .06, .82), (.42, yb + .14, 1.04), .01)
        ch.lamp_board(Q, yb + .02, .80, .70, 1.20, light)
        brick(Q, "frame", (-1.20, yb + .05, .73), (1.20, yb + .10, .80), .01)
        # Fairings that close the gap behind the cab.
        for s in (1, -1):
            side = fillet([(cab + .06, 1.20, .02), (cab - .36, 1.20, .06), (cab - .30, 3.70, .12), (cab + .06, 3.78, .02)])
            def f(X, Y, Z, s=s, side=side):
                # Thicker towards the front, right up to the cab, so no light shows between the two.
                t = .013 + .032 * np.clip((Y - cab + .05) / .05, 0, 1)
                out = 1.218 - .045 * np.clip((Z - 1.9) / 1.9, 0, 1)
                return smax(smax(np.abs(X * s - out + t) - t, outline_distance(side, Y, Z), .006), -b.outer(X, Y, Z) - .006, .002)
            if light:
                brick(P, "paint", (s * 1.150, cab - .33, 1.22), (s * 1.185, cab + .05, 3.66), .01)
            else:
                solid(P, "paint", f, (s * 1.16 - .09, cab - .42, 1.15), (s * 1.16 + .09, cab + .08, 3.84), .020, relax=0)
        if light:
            x = np.linspace(-1.08, 1.08, 7)
            y = on_front(b, x, np.full(7, 2.985))
            ch.swept(P, "gloss_black", np.stack([x, y, np.full(7, 2.985)], 1), [(0, .02), (.185, -.03), (.0, 0)])
            return
        # ---- only on the full model from here
        for s in (1, -1):
            for q in (cab - .335,):
                tube(P, "seal", [(s * 1.203, q - .015, 1.24), (s * 1.18, q + .005, 2.4), (s * 1.16, q + .045, 3.62)], .014, 8)
        # Straps and steps on the tanks, the filler cap, the battery box handles.
        for y in np.linspace(ya - .18, yz + .18, 3):
            p = [(.86 + .350 * np.cos(a) * min(1, 1.18), y, .735 + .29 * np.sin(a) * min(1, 1.18)) for a in np.radians([90, 60, 30, 0, -30, -60, -90])]
            tube(Q, "metal", [(.62, y, 1.024), (1.06, y, 1.024), (1.165, y, .985), (1.208, y, .88), (1.208, y, .59), (1.165, y, .485), (1.06, y, .446), (.62, y, .446)], .016, 6, .45)
        ch.drum(Q, "gloss_black", (1.16, ya - .42, .93), (1.235, ya - .42, .93), .052, 24, .1)
        for k, z in enumerate((.55, .80)):
            ch.tread_plate(Q, (.98, yz + .50, z), (1.235, yz + .86, z + .03))
        for q in (.16, .44):
            tube(Q, "metal", [(-1.206, yz + q - .05, .90), (-1.222, yz + q - .04, .90), (-1.222, yz + q + .04, .90), (-1.206, yz + q + .05, .90)], .007, 6)
        brick(Q, "gap", (-1.207, yz + .298, .47), (-1.20, yz + .302, 1.0), .001)
        for k in range(7):  # louvres on the silencer's heat shield
            brick(Q, "metal_dark", (-1.212, ya - .12 - k * .062, .56), (-1.198, ya - .15 - k * .062, .92), .004)
        tube(Q, "exhaust", [(-.86, ya - .35, .47), (-.92, ya - .35, .40), (-1.10, ya - .40, .36)], .055, 18)
        # Walkway, headboard rails and the air lines hanging from them.
        ch.tread_plate(Q, (-.60, cab - 1.10, 1.06), (.60, cab - .08, 1.085))
        yr = cab - .10
        for s in (1, -1):
            tube(P, "metal", [(s * .50, yr, 1.10), (s * .50, yr - .02, 2.10), (s * .44, yr - .02, 2.18), (0, yr - .02, 2.20)], .017, 10)
            tube(P, "metal", [(s * .50, yr, 1.45), (s * .50, yr + .12, 1.45)], .012, 8)
        tube(P, "metal", [(-.50, yr - .02, 1.75), (.50, yr - .02, 1.75)], .014, 8)
        brick(P, "in_black", (-.24, yr - .06, 1.66), (.24, yr - .025, 1.84), .008)
        for x, mat in ((-.17, "hose_red"), (0, "hose_black"), (.17, "hose_yellow")):
            brick(P, mat, (x - .022, yr - .10, 1.72), (x + .022, yr - .05, 1.78), .008)
            ch.coil(P, mat, [(x, yr - .10, 1.74), (x * 1.15, yr - .20, 1.52), (x * 1.3, yr - .22, 1.28), (x * 1.6, yr - .16, 1.22), (x * 2.0, yr - .10, 1.40), (x * 2.1, yr - .04, 1.72)], .030, .0065, 26)
        # Axles, springs, tanks and shaft.
        for k, y in enumerate(ax[1:]):
            ch.axle(Q, y, R, .62)
            for s in (1, -1):
                for d in (.33, -.33):
                    ch.bellows(Q, s * .42, y + d, .56, .80, .115)
                brick(Q, "frame", (s * .36, y - .42, .52), (s * .48, y + .42, .565), .01)
        tube(Q, "metal_dark", [(0, ax[1] + .28, R + .03), (0, ya - .2, .66), (0, y0 - 2.4, .70)], .055, 14)
        tube(Q, "metal_dark", [(0, ax[1] - .16, R), (0, ax[2] + .28, R)], .05, 14)
        ch.air_tanks(Q, 0, (ax[1] + ax[2]) / 2 + .13, .93, 2, .095, .56)
        f = lambda X, Y, Z: box(X, Y, Z, (0, y0 - 1.75, .78), (.34, .85, .30), .14)
        solid(Q, "metal_dark", f, (-.4, y0 - 2.7, .4), (.4, y0 - .8, 1.12), .05, relax=0)
        ch.axle(Q, S["wheelbase"] / 2, R - .06, .72, False, .06)
        # Behind the back axle.
        for s in (1, -1):
            ch.flap(Q, s * .62, s * 1.22, yb + .13, .20, .72)
        quad(next(p for p in pieces if p.name == "extras"), "plate", (0, yb + .043, .80), (.26, 0, 0), (0, 0, .056))
        brick(Q, "trim", (-.275, yb + .046, .735), (.275, yb + .07, .865), .004)
        tube(Q, "metal_dark", [(0, yb + .10, .93), (0, yb + .015, .93)], .045, 16)
        # Front: chrome slats across the grille, a badge bar, wipers' ledge, steps.
        for z in np.linspace(1.12, 1.70, 6):
            hw = .775 - .06 * (z - 1.02) / .7
            pts = [(x, on_front(b, x, z)[0] - .012, z) for x in np.linspace(-hw, hw, 25)]
            band(P, "chrome_dark", pts[::-1], .030, .034)
        for k, w in enumerate((.10, .065, .03)):  # its badge: three bars, wide to narrow
            z = 1.885 + k * .026
            pts = [(x, on_front(b, x, z)[0] + .004, z) for x in np.linspace(-w, w, 9)]
            band(P, "chrome", pts[::-1], .014, .014)
        for s in (1, -1):
            for z in (.505, .80, 1.085):
                y = np.linspace(y0 - .36, y0 - .64, 9)
                x = on_side(b, y, np.full(9, min(z, 1.02)))
                brick(P, "galvanised" if z < 1 else "trim", (s * (x.min() - .135), y0 - .36, z - .016), (s * (x.min() + .004), y0 - .645, z + .010), .005)
            # Grab rails beside the door.
            for d, za, zc in ((.235, 1.24, 1.68), (1.665, 1.35, 2.35)):
                y = y0 - d
                p = []
                for z in np.linspace(za, zc, 7):
                    p.append((s * (on_side(b, y, z)[0] + .042), y, z))
                p = [(s * on_side(b, y, za)[0], y, za - .03)] + p + [(s * on_side(b, y, zc)[0], y, zc + .03)]
                tube(P, "gloss_black", p, .013, 10)
            # Side markers.
            for y, z in ((y0 - 2.0, 1.16), (yz - .04, 1.0)):
                x = 1.236 if z > 1.1 else 1.206
                f = lambda X, Y, Z: box(X, Y, Z, (s * x, y, z), (.010, .05, .018), .006)
                solid(P, "marker", f, (s * x - .02, y - .07, z - .03), (s * x + .02, y + .07, z + .03), .010, relax=0)
        # A smoked visor over the windscreen, with five amber lamps above it, and two horns.
        x = np.concatenate([np.linspace(-1.10, 1.10, 45)])
        y = on_front(b, x, np.full(45, 2.985)) + .004
        ch.swept(P, "gloss_black", np.stack([x, y, np.full(45, 2.985)], 1), [(.0, .022), (.10, .002), (.185, -.030), (.188, -.040), (.180, -.044), (.095, -.012), (.0, .006)])
        for x in (-.92, -.24, 0, .24, .92):
            z = 3.30
            y = on_front(b, x, z)[0]
            f = lambda X, Y, Z: box(X, Y, Z, (x, y - .002, z), (.055, .024, .016), .010)
            solid(P, "marker", f, (x - .07, y - .04, z - .03), (x + .07, y + .04, z + .03), .011, relax=0)
        for s in (1, -1):
            zt = on_top(b, s * .55, y0 - 1.55)[0]
            v, n, t, uv = lathe([(.012, 0), (.016, .30), (.026, .46), (.052, .56), (.078, .60), (.076, .602), (.048, .55), (.02, .45)], 24, "y")
            P.add("chrome", v + [s * .55, y0 - 1.95, zt + .075], n, np.vstack([t, t[:, ::-1]]), uv)
            tube(P, "chrome_dark", [(s * .55, y0 - 1.72, zt - .01), (s * .55, y0 - 1.72, zt + .07)], .014, 8)
        # Mirror pair below the tall one: a small wide-angle glass, and one over the windscreen corner.
        pieces.append(P)
        pieces.append(Q)
    bump_line = lambda v: np.where(v[:, 1] > y0 - .74, v[:, 2] - .975, .12)
    return {
        "front": S["overhang"], "house_from": -.05, "body_length": 2.42, "body_width": 2.50, "body_height": 3.90, "two_tone": False,
        "top": [(-.2, 1.93), (2.6, 1.93)], "crown": [(0, .0), (2.6, .0)],
        "plan": [(-.1, 1.20), (.3, 1.232), (1.0, 1.238), (2.6, 1.238)],
        "section": [(.25, .035), (.40, .008), (.55, .0), (1.6, .0), (1.95, .004), (2.2, .008)],
        "shoulder": [(0, 1.20), (2.6, 1.20)], "shoulder_depth": [(-.1, .0), (2.6, .0)], "waist": [(0, .0), (2.6, .0)],
        "bottom": [(-.1, .33), (.25, .30), (.75, .32), (1.9, .60), (2.6, .98)],
        "nose": [(.25, .10), (.36, .035), (.48, .0), (.90, .0), (1.05, .012), (1.40, .030), (1.80, .055), (1.95, .070), (2.2, .12)],
        "nose_plan": [(-.1, 0), (0, 0), (.1, 0), (.50, .018), (.80, .055), (1.00, .115), (1.13, .21), (1.22, .36), (1.28, .55)],
        "tail": [(.2, .0), (1.6, .0), (2.0, -.12), (4.0, -.12)], "tail_plan": [(-.1, 0), (.6, .0), (1.0, .0), (1.15, .02), (1.24, .08)],
        "roof": [(-.2, 1.45), (.03, 1.90), (.075, 2.10), (.16, 2.55), (.245, 2.96), (.31, 3.16), (.44, 3.42), (.66, 3.64), (1.0, 3.78), (1.4, 3.845), (2.0, 3.86), (2.7, 3.86)],
        "roof_crown": .05, "roof_mid": 1.8, "ws_bow": .26, "rw_bow": .0,
        "belt": [(0, 1.92), (2.7, 1.92)], "cabin": [(-.1, 1.19), (.3, 1.226), (2.7, 1.232)],
        "tumble": 1.6, "glass_curve": .012, "k_roof": .16, "k_house": .08, "blend": .06, "k_front": .10, "k_rear": .05, "k_bottom": .05,
        "flare": (.012, 0), "flare_w": .10, "arch_gap": .085, "well_in": .14, "under_z": .40,
        "ridges": [],
        "cuts": [("ws", ws, "ws"), ("side", dlo, "sw"), ("ws", ws, "frit", {"ring": (0, .045), "only": "ws"}), ("side", dlo, "frit", {"ring": (0, .026), "only": "sw"}),
                 ("side", pillar(.60, .632, .02, 1.8, 3.0), "frit", {"only": "sw"}),
                 ("front", mask, "black", {"back": (.24, 0), "only": "panels"}), ("front", gr, "grille"), ("front", low, "grille"), ("front", lamp, "head", {"back": (.52, 0)}), ("side", steps, "step"),
                 (cladding(S, 1.05, .43, .050), None, "clad"),
                 (bump_line, None, "", {"suffix": ":bumper", "only": "panels"}),
                 ("side", door, "", {"suffix": ":door", "only": "panels"}), ("side", locker, "", {"suffix": ":locker", "only": "panels"}),
                 (lambda v: np.maximum(np.abs(v[:, 2] - 1.115 - .05 * (y0 - v[:, 1])) - .035, .30 - (y0 - v[:, 1])), None, "", {"suffix": "@stripe", "only": "panels"})],
        "kinds": KINDS | {"step": ("trim", "grille", {"push": (-.15, 0, 0)}), "head": ("lens", "lamp", {"push": (0, -.08, 0)})}, "extra": extra,
        "head_in": [("ball", .80, .705, .058, .055), ("ball", .965, .720, .058, .055), ("bar", "drl", [(.70, .795), (.86, .845), (1.00, .872), (1.13, .884)], .0085, .014), ("bar", "ind_r", [(1.085, .665), (1.115, .74), (1.12, .82)], .012, .02)],
        "handles": [(1.46, 1.40, .085)], "handle_mat": "trim", "mirror": {"at": .30, "rise": .62, "size": 1.35, "tall": .185, "mat": "trim", "out": .13}, "exhausts": [],
        "plate_front": (.88, 0), "wheel": {"sidewall": .230, "blocky": True, "drum": True}, "spoiler": {"at": 1.9, "half": .8},
        "wipers": {"arms": (("wiper_l", -.86, .80, 86), ("wiper_r", -.02, .80, 86)), "z": 2.085},
        "lined": 1.45, "cabin_in": {"walls": {"liner": "cab_lining"}, "gear": "none", "handbrake": False, "seats": "comfort", "seat_w": .265, "seat_tall": .66, "cabin_back": 1.06, "back_lean": -.01, "floor": 1.40, "eye_drop": .76, "arm": .09, "door": .07, "dash": .50, "dash_drop": .28, "hood_h": .100, "hood_w": .260, "cluster_h": .080, "dash_deep": .45,
                     "console": False, "visors": False, "inner_mirror": False, "wheel_r": .228, "wheel_tilt": 40, "wheel_drop": .42, "wheel_fwd": .37, "flat_bottom": False, "spokes": 4, "hub": .070, "paddles": False, "grip": .0155,
                     "screen": (.02, -.070, .115, .070, 8, 14), "strip": .155, "strip_h": .024, "vents": [(-1.05, .045, .034), (1.0, .06, .034), (-.17, .060, .024, .235), (.21, .060, .024, .235)], "knobs": (-.04, .01, .06), "knob_z": .235, "buttons": .290, "fit": lorry_fit},
    }


def lorry_fit(c, P, pieces):
    """Behind the seats: a bunk, a second one folded up, lockers over the windscreen, a fridge, curtains."""
    b = c.b
    y0 = b.y0
    back = c.back + .02
    w = 1.09
    bed = c.floor + .56
    brick(P, "cupboard", (-w, back, c.floor), (w, back + .56, bed - .15), .01)
    for x in (-.55, .20):
        brick(P, "gap", (x - .30, back + .561, c.floor + .07), (x + .30, back + .5625, bed - .19), .0005)
        brick(P, "cupboard", (x - .296, back + .56, c.floor + .074), (x + .296, back + .567, bed - .194), .003)
        brick(P, "metal", (x - .05, back + .566, bed - .235), (x + .05, back + .578, bed - .222), .004)
    f = lambda X, Y, Z: box(X, Y, Z, (0, back + .285, bed - .07), (w - .01, .280, .085), .045) - .004 * np.cos(X * 21) * np.cos(Y * 21)
    solid(P, "curtain", f, (-w - .03, back - .03, bed - .18), (w + .03, back + .60, bed + .04), .028)
    f = lambda X, Y, Z: box(X, Y, Z, (.22, back + .290, bed + .012 + .010 * np.sin(X * 17 + Y * 9) + .006 * np.sin(X * 41)), (.80, .292, .034), .030)
    solid(P, "bedding", f, (-.62, back - .03, bed - .06), (1.06, back + .62, bed + .09), .022)
    f = lambda X, Y, Z: (np.sqrt(((X + .80) / .25) ** 2 + ((Y - back - .27) / .21) ** 2 + ((Z - bed - .055) / .075) ** 2 + 1e-9) - 1) * .075
    solid(P, "pillow", f, (-1.10, back, bed - .06), (-.50, back + .52, bed + .16), .020)
    # The upper bunk, folded against the back wall.
    f = lambda X, Y, Z: box(X, *turn(Y, Z, back + .10, 3.12, -10), (0, 0, 0), (w - .06, .055, .30), .03)
    solid(P, "in_soft", f, (-w, back - .03, 2.75), (w, back + .30, 3.50), .035)
    for s in (1, -1):
        tube(P, "belt", [(s * .8, back + .13, 3.38), (s * .8, back + .09, 3.70)], .018, 6, .15)
        # Curtains gathered behind the side windows.
        f = lambda X, Y, Z: np.maximum(np.sqrt(((X - s * 1.125) / .040) ** 2 + ((Y - (y0 - 1.665)) / .060) ** 2 + 1e-9) * .040 - .040 - .009 * np.sin((Y - y0) * 190), np.maximum(Z - 3.05, 1.98 - Z))
        solid(P, "curtain", f, (s * 1.12 - .07, y0 - 1.76, 1.94), (s * 1.12 + .07, y0 - 1.57, 3.09), .016, relax=0)
    # Lockers over the windscreen, with the radio and the tachograph in the middle.
    f = lambda X, Y, Z: smax(box(X, *turn(Y, Z, y0 - .80, 3.215, 14), (0, 0, 0), (1.06, .20, .150), .03), b.house(X, Y, Z) + .035, .01)
    solid(P, "in_soft", f, (-1.10, y0 - 1.10, 2.95), (1.10, y0 - .45, 3.50), .030)
    def on(x, dz, out=0.0):  # a point on the lockers' face
        a = np.radians(14)
        return A([x, y0 - .80, 3.215]) + A([0, np.cos(a), np.sin(a)]) * (-.200 - out) + A([0, -np.sin(a), np.cos(a)]) * dz
    up = A([0, -np.sin(np.radians(14)), np.cos(np.radians(14))])
    for x, hw in ((-.70, .30), (.70, .30)):
        quad(P, "in_black", on(x, 0, .0012), (hw, 0, 0), up * .118)
        q = on(x, -.085, .012)
        brick(P, "metal", q - [.055, .006, .008], q + [.055, .006, .008], .004)
    quad(P, "gloss_black", on(0, .035, .0012), (.345, 0, 0), up * .078)
    for x, w2, dz in ((-.17, .13, .045), (.17, .13, .045)):
        quad(P, "in_black", on(x, dz, .003), (w2, 0, 0), up * .024)
        quad(P, "ind_glow" if x > 0 else "accent", on(x, dz - .040, .003), (.02, 0, 0), up * .003)
    q = on(0, -.095, .012)
    brick(P, "in_black", q - [.03, .012, .05], q + [.03, .012, .028], .008)
    ch.coil(P, "hose_black", [q + [0, 0, -.05], q + [.05, 0, -.11], q + [.11, 0, -.10], q + [.14, .01, -.01]], .009, .0022, 26, 5)
    # Fridge between the seats, with holes for two cups in its lid; the brake valves on the dash.
    z1 = c.floor + .40
    f = lambda X, Y, Z: smax(box(X, Y, Z, (0, c.ey - .02, (c.floor + z1) / 2), (.20, .30, (z1 - c.floor) / 2 + .0), .03), -smax(np.minimum(np.sqrt((X - .08) ** 2 + (Y - c.ey - .16) ** 2), np.sqrt((X + .08) ** 2 + (Y - c.ey - .16) ** 2)) - .040, z1 - .06 - Z, .005), .006)
    solid(P, "in_soft", f, (-.24, c.ey - .36, c.floor - .02), (.24, c.ey + .32, z1 + .03), .015)
    brick(P, "gap", (-.203, c.ey - .30, z1 - .125), (.203, c.ey + .283, z1 - .121), .0005)
    for x, mat in ((.30, "hose_yellow"), (.37, "hose_red")):
        from interior import _face
        z = c.zt - .235
        y = _face(c.dash, x, z, c.yb - .12)
        f = lambda X, Y, Z: smax(np.abs(X - x) + np.abs(Z - z) * 1.0 - .034, np.abs(Y - y + .024) - .009, .008)
        solid(P, mat, f, (x - .045, y - .045, z - .045), (x + .045, y, z + .045), .006, relax=0)
        tube(P, "metal", [(x, y - .02, z), (x, y + .01, z)], .007, 8)
    # Ceiling lamp and hatch.
    zr = float(b.roof(A(y0 - 1.5))) - .06
    brick(P, "tube_light", (-.16, y0 - 1.36, zr - .012), (.16, y0 - 1.30, zr + .01), .005)
    brick(P, "in_black", (-.30, y0 - 2.0, zr - .012), (.30, y0 - 1.55, zr + .01), .01)


ALL.update({"lorry": lorry})
