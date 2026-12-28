"""The vehicles added in 2.0: a small classic, a camper van, a taxi, a city bus and a lorry tractor.
Drawn the same way as the others in designs.py: metres back from the nose, metres above the road."""
from surf import *
from body import sym
from designs import ALL, KINDS, boot_cut, cladding, line_x, pillar, windows
from parts import on_front, on_side, on_top, quad, tube


def oval(cx, cz, rx, rz, n=16, power=1.0):
    q = np.linspace(0, 2 * np.pi, n, endpoint=False)
    c, s = np.cos(q), np.sin(q)
    return loop(np.stack([cx + rx * np.sign(c) * np.abs(c) ** power, cz + rz * np.sign(s) * np.abs(s) ** power], 1))


def half_oval(cz, rx, rz, power=1.0):
    """The right-hand half of an outline across the middle, completed by sym()."""
    q = np.linspace(-np.pi / 2, np.pi / 2, 25)
    c, s = np.cos(q), np.sin(q)
    return sym(np.stack([rx * np.abs(c) ** power, cz + rz * np.sign(s) * np.abs(s) ** power], 1)[1:-1])


def around(b, z, a0, a1, out=0.0, n=40, front=True, deep=.7):
    """Points round the nose (or tail) at height z, `out` metres off the surface. Angles from straight ahead."""
    c = A([0.0, (b.y0 - deep) if front else (b.y1 + deep)])
    s = 1.0 if front else -1.0
    a = np.radians(np.linspace(a0, a1, n))
    d = np.stack([np.sin(a), np.cos(a) * s], 1)
    t = np.full(n, 3.0)
    for _ in range(260):
        p = c + d * t[:, None]
        t = t - np.clip(b.outer(p[:, 0], p[:, 1], np.full(n, z)), 0, .03) * .8
    p = c + d * (t + out)[:, None]
    return np.stack([p[:, 0], p[:, 1], np.full(n, z)], 1)


def band(piece, mat, path, h, t, sides=14, ao=1.0):
    """A pressed bar along a level path: h tall, t deep, with rounded edges."""
    p = A(path, float)
    d = unit(np.gradient(p, axis=0))
    a = unit(np.cross(d, np.tile([0, 0, 1.0], (len(p), 1))))
    th = np.linspace(0, 2 * np.pi, sides + 1)
    c, s = np.cos(th), np.sin(th)
    cx, cz = np.sign(c) * np.abs(c) ** .75 * t / 2, np.sign(s) * np.abs(s) ** .75 * h / 2
    nx, nz = c / t, s / h
    k = np.hypot(nx, nz)
    v = (p[:, None] + a[:, None] * cx[None, :, None] + A([0, 0, 1.0]) * cz[None, :, None]).reshape(-1, 3)
    n = (a[:, None] * (nx / k)[None, :, None] + A([0, 0, 1.0]) * (nz / k)[None, :, None]).reshape(-1, 3)
    m = sides + 1
    i, j = np.meshgrid(np.arange(len(p) - 1), np.arange(sides), indexing="ij")
    q = (i * m + j).ravel()
    tri = np.vstack([np.stack([q, q + m, q + 1], 1), np.stack([q + 1, q + m, q + m + 1], 1)])
    fn = np.cross(v[tri[:, 1]] - v[tri[:, 0]], v[tri[:, 2]] - v[tri[:, 0]])
    fl = (fn * n[tri].sum(1)).sum(1) < 0
    tri[fl] = tri[fl][:, ::-1]
    piece.add(mat, v, n, tri, None, np.full(len(v), ao))
    for e, w in ((0, -1), (len(p) - 1, 1)):  # closed ends
        ring = v[e * m:(e + 1) * m]
        vv = np.vstack([p[e:e + 1], ring])
        tt = np.stack([np.zeros(sides, int), np.arange(1, m), np.arange(2, m + 1)], 1)
        piece.add(mat, vv, np.tile(d[e] * w, (len(vv), 1)), tt, None, np.full(len(vv), ao))


def ring_on(b, piece, mat, cx, cz, rx, rz, r, front=True, out=.0, n=40):
    """A bead of trim round an oval on the nose or the tail, on both sides when it is off the middle."""
    q = np.linspace(0, 2 * np.pi, n + 1)
    x, z = cx + rx * np.cos(q), cz + rz * np.sin(q)
    y = on_front(b, x, z, front) + (out if front else -out)
    for s in ((1, -1) if cx else (1,)):
        tube(piece, mat, np.stack([x * s, y, z], 1), r, 8)


def flank(b, piece, mat, d0, d1, z, h, t, n=40):
    """A strip along both sides at height z (a number or a curve of the distance from the nose)."""
    d = np.linspace(d0, d1, n)
    zz = np.full(n, z) if np.isscalar(z) else z(d)
    x = on_side(b, b.y0 - d, zz)
    for s in (1, -1):
        band(piece, mat, np.stack([(x + t * .3) * s, b.y0 - d, zz], 1), h, t, 10)


# ---------------------------------------------------------------- classic

def classic(S):
    ws = sym(fillet([(0, .925, 0), (.46, .930, .05), (.535, .960, .04), (.478, 1.235, .06), (0, 1.268, 0)])[1:-1])
    rw = sym(fillet([(0, 1.238, 0), (.40, 1.222, .07), (.475, .985, .06), (0, .970, 0)])[1:-1])
    dlo = fillet([(1.17, .922, .010), (2.46, .930, .03), (2.60, .965, .05), (2.44, 1.170, .10), (2.18, 1.252, .15), (1.70, 1.262, .08), (1.43, 1.150, .25)])
    door = fillet([(1.13, .27, .06), (1.96, .27, .10), (2.05, .48, .12), (2.045, 1.32, .01), (1.5, 1.32, .01), (1.07, .88, .05), (1.09, .6, .3)])
    mouth = half_oval(.445, .295, .075, .78)
    hood = sym(fillet([(0, .10, 0), (.30, .13, .10), (.385, .40, .2), (.455, .85, .15), (.45, .955, .03), (0, .985, 0)])[1:-1])
    boot = sym(fillet([(0, .43, 0), (.40, .44, .06), (.47, .60, .1), (.43, .86, .08), (0, .885, 0)])[1:-1])
    y0 = S["wheelbase"] / 2 + .62
    sweep = Curve([(-.2, .655), (.3, .690), (1.0, .690), (1.8, .672), (2.6, .665), (3.4, .640)])
    def extra(b, pieces, light):
        P = pieces[0] if light else Piece("brightwork")
        n = 14 if light else 60
        for front, z in ((True, .315), (False, .330)):
            path = around(b, z, -62, 62, .042, n, front, .62)
            band(P, "chrome", path, .088, .034, 6 if light else 14)
            if light:
                continue
            band(P, "chrome", around(b, z + .046, -60, 60, .040, n, front, .62), .014, .040, 10)
            for s in (1, -1):  # overriders and the irons behind them
                x = s * .30
                y = on_front(b, x, z, front)[0] + (.066 if front else -.066)
                f = lambda X, Y, Z: box(X, Y, Z, (x, y, z + .018), (.020, .022, .082), .019)
                solid(P, "chrome", f, (x - .04, y - .05, z - .09), (x + .04, y + .05, z + .13), .008, relax=1)
                q = y - (.09 if front else -.09)
                tube(P, "frame", [(x * .8, q - (.10 if front else -.10), z), (x * .8, q + (.05 if front else -.05), z)], .012, 8)
        flank(b, P, "chrome", .50, 2.98, sweep, .017, .012, 12 if light else 50)
        if light:
            return
        ring_on(b, P, "chrome", .505, .628, .094, .094, .0105)
        ring_on(b, P, "chrome", 0, .445, .303, .083, .0085, True, .0, 72)
        ring_on(b, P, "chrome", .548, .600, .043, .088, .006, False)
        # Two bright bars across the mouth, and the centre line of the bonnet.
        for z in (.420, .470):
            x = np.linspace(-.27, .27, 24)
            tube(P, "chrome", np.stack([x, on_front(b, x, np.full(24, z)) - .012, np.full(24, z)], 1), .0055, 8)
        d = np.linspace(.16, .93, 24)
        tube(P, "chrome", np.stack([np.zeros(24), y0 - d, on_top(b, np.zeros(24), y0 - d) + .001], 1), .005, 8, 1.2)
        # Bright frames round the screens and the gutters over the doors.
        for poly, front in ((ws, True), (rw, False)):
            p = A(poly) * [1.012, 1] + [0, .0]
            keep = p[::2]
            y = np.array([_house_y(b, x, z, front) for x, z in keep])
            ring = np.stack([keep[:, 0], y, keep[:, 1]], 1)
            tube(P, "chrome", np.vstack([ring, ring[:1]]), .0055, 8)
        z = b.belt(b.y0 - np.linspace(1.12, 2.62, 30)) + .012
        for s in (1, -1):
            ln = np.linspace(1.12, 2.62, 30)
            tube(P, "chrome", np.stack([s * (b.house_x(b.y0 - ln, z + .014) + .003), b.y0 - ln, z + .014], 1), .0045, 8)
        # A filler cap, the boot handle and a number plate lamp.
        tube(P, "chrome", [(-.05, on_front(b, 0, .60, False)[0] - .010, .60), (.05, on_front(b, 0, .60, False)[0] - .010, .60)], .011, 10)
        v, nn, t, uv = lathe([(0, .012), (.030, .010), (.036, .002), (.036, -.01)][::-1], 28)
        at = A([on_side(b, y0 - 2.90, .765)[0], y0 - 2.90, .765])
        P.add("chrome", v + at, nn, t, uv)
        # A thin aerial on the wing.
        a = A([-.565, y0 - .86, on_top(b, -.565, y0 - .86)[0]])
        tube(P, "chrome", [a, a + [0, -.10, .26], a + [0, -.24, .62]], .0026, 6)
        pieces.append(P)
    return {
        "front": .62,
        "top": [(-.2, .66), (0, .735), (.25, .818), (.6, .874), (.95, .905), (1.3, .905), (2.3, .905), (2.65, .892), (2.95, .845), (3.15, .775), (3.4, .64)],
        "crown": [(0, .055), (.6, .075), (1.1, .060), (2.6, .070), (3.3, .060)],
        "hump": [(-.1, .035), (.22, .062), (.62, .050), (1.0, .018), (1.4, 0), (2.3, .0), (2.7, .018), (3.0, .020), (3.4, .0)], "hump_x": .515, "hump_w": .20,
        "plan": [(-.1, .640), (.2, .690), (.62, .716), (1.3, .712), (2.0, .716), (2.5, .716), (2.9, .690), (3.2, .635), (3.4, .57)],
        "section": [(.05, .115), (.15, .065), (.27, .022), (.42, .002), (.56, .0), (.68, .012), (.78, .040), (.88, .095), (1.0, .19)],
        "shoulder": [(0, .70), (.6, .715), (1.8, .700), (3.3, .660)], "shoulder_depth": [(-.1, 0), (.5, .004), (1.4, .007), (2.6, .005), (3.3, .0)],
        "waist": [(1.0, 0), (1.4, .004), (2.0, .004), (2.4, 0)], "waist_z": .48,
        "bottom": [(-.1, .23), (.2, .205), (.5, .185), (2.8, .185), (3.1, .22), (3.4, .29)],
        "nose": [(.05, .20), (.18, .09), (.28, .035), (.40, .004), (.50, .0), (.60, .014), (.69, .058), (.77, .15), (.84, .33), (.95, .75)],
        "nose_plan": [(-.1, .002), (0, 0), (.1, .003), (.28, .028), (.42, .070), (.54, .130), (.64, .235), (.72, .42), (.80, .70)],
        "tail": [(.05, .24), (.18, .11), (.30, .04), (.44, .004), (.56, .0), (.67, .032), (.76, .11), (.84, .25), (.95, .42), (1.1, .50), (1.6, .50)],
        "tail_plan": [(-.1, .002), (0, 0), (.1, .004), (.28, .034), (.42, .080), (.54, .15), (.63, .26), (.71, .44), (.8, .7)],
        "roof": [(.60, .60), (.78, .750), (.93, .880), (1.02, .955), (1.24, 1.125), (1.42, 1.250), (1.62, 1.330), (1.86, 1.362), (2.12, 1.352), (2.34, 1.300), (2.54, 1.195), (2.71, 1.050), (2.84, .915), (2.98, .76), (3.1, .60)],
        "roof_crown": .055, "roof_mid": 1.95, "ws_bow": .17, "rw_bow": .16,
        "belt": [(.7, .860), (1.2, .892), (2.0, .900), (2.6, .896), (3.1, .850)],
        "cabin": [(.6, .47), (.95, .575), (1.4, .632), (1.9, .640), (2.3, .618), (2.6, .555), (2.9, .455), (3.2, .34)],
        "tumble": 15.0, "glass_curve": .18, "k_roof": .15, "k_house": .030, "blend": .085, "k_front": .15, "k_rear": .14,
        "flare": (.016, .012), "flare_w": .16, "arch_gap": .040, "light_h": .024,
        "ridges": [(line_x([(.1, .02), (.6, .02), (1.0, .02)]), .2, .8, .010, .05)],
        "cuts": windows(ws, rw, dlo, [pillar(2.005, 2.055, 0), pillar(1.335, 1.355, .035)], (.017, .017, .015)) + [
            ("front", oval(.505, .628, .088, .088), "head"), ("front", mouth, "grille"), ("rear", oval(.548, .600, .038, .083), "tail"),
            ("side", door, "", {"suffix": ":door"}), ("top", hood, "", {"suffix": ":hood"}),
            (lambda v: np.where(v[:, 1] < -1.0, outline_distance(boot, v[:, 0], v[:, 2]), .12), None, "", {"suffix": ":boot"})],
        "kinds": dict(KINDS, grille=("gap", "grille", {"push": (0, -.05, 0)}), head=("lens", "lamp", {"push": (0, -.055, 0), "back": "chrome_dark", "wall": "chrome_dark"})), "extra": extra,
        "head_in": [("ball", .505, .628, .066, .034), ("ball", .505, .468, .024, -.006, "ind_r")],
        "tail_in": [("ball", .548, .648, .026, .020, "ind_r"), ("ball", .548, .592, .027, .020, "brake"), ("ball", .548, .546, .017, .020, "taillight"), ("bar", "reverse", [(.36, .385), (.43, .385)], .013, -.004)],
        "handles": [(1.92, .775, .062)], "handle_mat": "chrome", "mirror": {"at": 1.22, "rise": .070, "size": .72, "mat": "chrome", "black_below": 3.0, "out": .035}, "exhausts": [(-.30, .215, .017, 1.0, -.03)],
        "plate_front": (.335, 0, .062), "plate_rear": (.475, -4),
        "wheel": {"sidewall": .100, "drum": True}, "spoiler": {"at": 3.02, "half": .42, "lip_mat": "paint"},
        "wipers": {"arms": (("wiper_l", -.33, .33, 84), ("wiper_r", .06, .33, 84)), "z": .945},
        "cabin_in": {"gear": "manual", "seats": "comfort", "seat_w": .215, "seat_tall": .50, "head": False, "visors": False, "rear": (.62, .0, .185, (-.225, .225)), "cabin_back": .98, "back_lean": -.45, "eye_drop": .655, "dash": .50, "dash_drop": .165, "dash_deep": .42,
                     "door": .060, "arm_out": .022, "round_vents": True, "vents": [(-.45, .028, .028, .150), (.45, .028, .028, .150)], "slats": 3, "screen": (0, -.058, .062, .040), "strip": .095, "strip_h": .034, "wheel_r": .192, "grip": .0155, "spokes": 3, "hub": .042, "flat_bottom": False,
                     "paddles": False, "keys": False, "spoke_mat": "chrome", "wheel_tilt": 27, "wheel_fwd": .41, "hood_w": .125, "hood_h": .062, "cluster_h": .056, "console_w": .080, "console_up": -.09, "cups": [], "console_accent": False, "buttons": 0, "knobs": (-.135, -.105, .105, .135), "knob_z": .152,
                     "wrap": .5, "stack": .1, "knob": "gloss_black", "handbrake": True, "visor": -.02},
    }


def _house_y(b, x, z, front):
    y = b.y0 + .1 if front else b.y1 - .1
    s = -1 if front else 1
    for _ in range(500):
        d = float(b.house(A([x]), A([y]), A([z]))[0])
        if d < .0006:
            break
        y += s * max(d * .8, .0004)
    return y


ALL.update({"classic": classic})


# ---------------------------------------------------------------- taxi

def taxi(S):
    ws = sym(fillet([(0, 1.035, 0), (.62, 1.04, .05), (.695, 1.078, .03), (.62, 1.558, .06), (0, 1.598, 0)])[1:-1])
    rw = sym(fillet([(0, 1.558, 0), (.52, 1.536, .06), (.615, 1.14, .06), (0, 1.129, 0)])[1:-1])
    dlo = fillet([(1.4, 1.035, .012), (3.479, 1.078, .05), (3.73, 1.163, .05), (3.63, 1.446, .09), (3.232, 1.558, .25), (2.1, 1.564, .15), (1.8, 1.412, .3)])
    d1 = fillet([(1.28, .34, .05), (2.42, .34, .03), (2.46, 1, .3), (2.44, 1.649, .01), (1.64, 1.649, .01), (1.19, .98, .05), (1.22, .7, .3)])
    d2 = fillet([(2.44, .34, .03), (3.077, .34, .10), (3.232, .66, .22), (3.356, 1.02, .15), (3.41, 1.542, .05), (2.46, 1.587, .02), (2.48, 1, .3)])
    gr = sym(fillet([(0, .600, 0), (.40, .600, .03), (.47, .660, .04), (.435, .765, .03), (0, .775, 0)])[1:-1])
    low = sym(fillet([(0, .255, 0), (.56, .255, .03), (.64, .32, .03), (.58, .430, .04), (0, .435, 0)])[1:-1])
    lamp = fillet([(.505, .660, .03), (.66, .640, .06), (.835, .690, .05), (.850, .800, .04), (.74, .835, .06), (.545, .800, .05)])
    fog = oval(.745, .385, .052, .036)
    tail = fillet([(.665, .745, .02), (.80, .735, .03), (.925, .745, .02), (.925, 1.030, .02), (.80, 1.040, .05), (.695, .985, .05)])
    hood = sym(fillet([(0, .15, 0), (.52, .19, .08), (.69, .42, .18), (.72, .88, .2), (.68, 1.05, .04), (0, 1.09, 0)])[1:-1])
    boot = sym(fillet([(0, .5, 0), (.56, .51, .05), (.645, .62, .05), (.675, 1.129, .06), (.6, 1.587, .02), (0, 1.609, 0)])[1:-1])
    y0 = S["wheelbase"] / 2 + S["overhang"]
    # The livery: a dark waistband of slanted blocks along the doors.
    def blocks(v):
        d = b_y0 - v[:, 1]
        z = v[:, 2] - (.800 + .010 * d)
        u = d - z * .55
        cell = np.abs((u / .150) % 1.0 - .5) * .150 - .0375 * 1.25
        return np.where((d > 1.24) & (d < 3.30), smax(np.abs(z) - .036, cell * .87, .002), .12)
    b_y0 = y0
    def extra(b, pieces, light):
        P = pieces[0] if light else Piece("brightwork")
        # The sign on the roof, on a low black foot.
        ys = y0 - 2.10
        zs = on_top(b, 0, ys)[0]
        shape = lambda x, y, z: smax(box(x, y, z, (0, ys, zs + .082), (.235 - .10 * np.clip(z - zs - .05, 0, 1), .062 - .22 * np.clip(z - zs - .03, 0, .2), .060), .022), 0 * x - 9, .01)
        solid(P, "taxi_sign", shape, (-.27, ys - .09, zs), (.27, ys + .09, zs + .17), .03 if light else .010, relax=0 if light else 1)
        foot = lambda x, y, z: box(x, y, z, (0, ys, zs + .008), (.215, .070, .018), .012)
        if not light:
            solid(P, "gloss_black", foot, (-.25, ys - .09, zs - .03), (.25, ys + .09, zs + .05), .010, relax=0)
            for s, nm in ((1, "taxi_word_f"), (-1, "taxi_word_r")):
                w = Piece(nm)
                quad(w, "taxi_word", (0, ys + s * .0545, zs + .083), (-.20 * s, 0, 0), (0, -s * .0098, .044))
                pieces.append(w)
            for s in (1, -1):  # push plate and grab handle beside the rear doors, licence disc behind
                f = lambda X, Y, Z: smax(box(X, Y, Z, (s * .30, y0 - 4.62, .905), (.045, .05, .045), .01), -b.outer(X, Y, Z) - .003, .002)
            pieces.append(P)
            q = on_front(b, .36, .62, False)[0]
            brick(P, "plate", (.30, q - .012, .525), (.42, q + .01, .595), .003)
    return {
        "front": S["overhang"], "open": [dict(name="rear", poly=d2, kind="hinged", at=2.47, z=(.32, 1.53))],
        "top": [(-0.2, .78), (0, .83), (.25, .905), (.6, .965), (1, 1.01), (1.45, 1.035), (3, 1.055), (4.53, 1.08)],
        "crown": [(0, .035), (.8, .05), (1.45, .045), (4.53, .04)],
        "hump": [(-0.1, .01), (.4, .03), (.86, .034), (1.4, .008), (2, 0), (4.53, 0)], "hump_x": .71, "hump_w": .24,
        "plan": [(-0.1, .82), (.3, .87), (.86, .89), (1.6, .888), (2.5, .895), (3.232, .902), (3.73, .895), (4.13, .872), (4.53, .83)],
        "section": [(.05, .095), (.17, .050), (.29, .018), (.48, .002), (.68, .0), (.84, .008), (.96, .030), (1.06, .068), (1.2, .15)],
        "shoulder": [(0, .8), (.86, .905), (1.7, .93), (3, .95), (3.83, .975), (4.53, .99)], "shoulder_depth": [(-0.1, 0), (.8, .005), (1.5, .013), (3, .014), (3.63, .009), (4.53, .006)],
        "waist": [(1.1, 0), (1.6, .01), (2.6, .015), (3.155, .009), (3.387, 0)], "waist_z": .56,
        "bottom": [(-0.1, .215), (.15, .19), (.5, .172), (3.541, .172), (4.03, .215), (4.53, .3)],
        "nose": [(.0, .13), (.16, .055), (.28, .012), (.42, .0), (.58, .004), (.70, .022), (.79, .065), (.87, .16), (.95, .36), (1.1, .85)],
        "nose_plan": [(-.1, 0), (0, 0), (.1, 0), (.38, .026), (.58, .090), (.74, .195), (.86, .36), (.98, .66)],
        "tail": [(.1, .24), (.24, .12), (.38, .045), (.55, .015), (.72, .004), (.92, .0), (1.08, .012), (1.25, .05), (1.7, .16)],
        "tail_plan": [(-.1, 0), (0, 0), (.1, 0), (.42, .016), (.64, .055), (.80, .13), (.90, .235), (1.0, .46)],
        "roof": [(.8, .74), (1, .905), (1.15, 1.025), (1.5, 1.304), (1.8, 1.525), (2.03, 1.643), (2.35, 1.696), (2.85, 1.708), (3.309, 1.685), (3.68, 1.638), (3.88, 1.581), (4, 1.423), (4.12, 1.22), (4.23, 1.02), (4.38, .82)],
        "roof_crown": .05, "roof_mid": 2.8, "ws_bow": .21, "rw_bow": .09,
        "belt": [(.8, .975), (1.5, 1.02), (2.6, 1.045), (3.464, 1.075), (4.53, 1.095)],
        "cabin": [(.8, .62), (1.2, .705), (1.7, .77), (2.5, .795), (3.232, .79), (3.73, .752), (4.13, .7), (4.53, .64)],
        "tumble": 13.5, "glass_curve": .15, "k_roof": .11, "k_house": .035, "blend": .06, "k_front": .13, "k_rear": .10,
        "flare": (.018, .018), "flare_w": .20, "arch_gap": .042,
        "ridges": [(line_x([(.1, .36), (.6, .43), (1.2, .52)]), .2, 1.1, .011, .03)],
        "cuts": windows(ws, rw, dlo, [pillar(2.40, 2.51), pillar(3.37, 3.43, .02)]) + [
            ("front", gr, "grille"), ("front", low, "grille"), ("front", lamp, "head", {"back": (.60, 0)}), ("front", fog, "duct"), ("rear", tail, "tail", {"back": (4.07, 0)}),
            (blocks, None, "", {"suffix": "@stripe", "only": "body", "length": .025}),
            (cladding(S, .86, .315, .040), None, "clad", {"only": ["body", "body@stripe"]}),
            ("side", d1, "", {"suffix": ":d1", "only": "panels"}), ("side", d2, "", {"suffix": ":d2", "only": "panels"}), ("top", hood, "", {"suffix": ":hood", "only": "panels"}), (boot_cut(boot, y0, 3.81), None, "", {"suffix": ":boot", "only": "panels"})],
        "kinds": KINDS, "extra": extra,
        "head_in": [("ball", .635, .738, .036, .045), ("ball", .752, .756, .028, .045), ("bar", "drl", [(.53, .690), (.66, .668), (.80, .706)], .0055, .012), ("bar", "ind_r", [(.60, .800), (.70, .812), (.78, .806)], .0055, .014)],
        "tail_in": [("cells", "brake", .722, .806, .945, 1.010, 2, 2, .022), ("cells", "taillight", .700, .806, .875, .937, 3, 2, .022), ("cells", "ind_r", .690, .806, .824, .866, 3, 1, .022), ("cells", "reverse", .690, .806, .775, .816, 3, 1, .022)],
        "handles": [(2.26, .905, .085), (3.17, .925, .080)], "mirror": {"at": 1.52, "rise": .095, "size": 1.10, "tall": .080}, "exhausts": [(.52, .265, .032, 1.3, .03)],
        "plate_front": (.345, -3), "plate_rear": (.700, -2, .010), "fin": 3.55, "wheel": {"sidewall": .110, "disc": .78}, "spoiler": {"at": 3.81, "half": .56, "rise": .10, "wing_half": .66},
        "wipers": {"arms": (("wiper_l", -.55, .62, 84), ("wiper_r", .04, .50, 84)), "z": 1.055},
        "cabin_in": {"gear": "auto", "seats": "comfort", "seat_w": .255, "rear": (.98, .03, .26, (-.42, .42)), "cabin_back": 1.58, "back_lean": -.26, "eye_drop": .72, "dash": .56, "screen": (0, -.020, .130, .078, 8, 6), "strip": .128, "strip_h": .012, "wheel_r": .194, "flat_bottom": False,
                     "console_w": .100, "console_up": .02, "vents": [(-.62, .058, .024), (.62, .058, .024), (-.078, .058, .018, .150), (.078, .058, .018, .150)], "knob_z": .195, "buttons": .230, "fit": taxi_fit},
    }


def taxi_fit(c, P, pieces):
    """The meter on the dash, a licence card, a clear screen behind the driver and a third seat between the two."""
    x, y, z = .235, c.yb + .10, c.zt + .012
    aim = np.radians(14)
    r = A([np.cos(aim), np.sin(aim), 0]) * A([1, -1, 1])
    fwd = A([-r[1], r[0], 0])
    f = lambda X, Y, Z: box((X - x) * r[0] + (Y - y) * r[1], (X - x) * fwd[0] + (Y - y) * fwd[1], Z, (0, 0, z + .022), (.078, .024, .030), .008)
    solid(P, "gloss_black", f, (x - .11, y - .06, z - .02), (x + .11, y + .06, z + .07), .007, relax=0)
    brick(P, "in_black", (x - .03, y - .02, z - .03), (x + .03, y + .03, z), .003)
    m = Piece("meter")
    quad(m, "meter", A([x, y, z + .026]) - fwd * .0246, r * .068, (0, 0, .0205))
    pieces.append(m)
    for k in range(3):
        q = A([x, y, z - .001]) - fwd * .025 + r * (-.04 + .04 * k)
        brick(P, "keys", q - [.010, .003, .003], q + [.010, .003, .003], .002)
    # Grab rail along the back of the front seats, and a clear partition above it.
    yb = c.ey - .47
    zb = c.hip + .42
    w = c.cw - .10
    tube(P, "metal", [(-w, yb, zb), (-w * .5, yb, zb + .01), (0, yb, zb + .01), (w * .5, yb, zb + .01), (w, yb, zb)], .013, 12)
    # The licence card hangs from the rail where passengers can read it.
    brick(P, "plate", (-.09, yb - .022, zb - .125), (.09, yb - .016, zb - .020), .002)


ALL.update({"taxi": taxi})
