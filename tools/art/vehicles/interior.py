"""The cabin: lining, dashboard, console, seats, steering wheel and pedals, all placed round the
driver's eye so every car fits its driver."""
from surf import *
from body import rolled, sunk, side_view, screen_view
from parts import tube, quad, quat


class Cabin:
    def __init__(s, b):
        D, S = b.D, b.spec
        o = D.get("cabin_in", {})
        s.b, s.o = b, o
        s.ex, s.ez, s.ey = S["seat"][0], S["seat"][1], -S["seat"][2]
        s.floor = o.get("floor", b.clear + .055)
        s.hip = s.ez - o.get("eye_drop", .70)  # top of the seat cushion
        s.yb = s.ey + o.get("dash", .56)  # the edge of the dash nearest the driver
        cowl = min(np.min(A(c[1], float)[:, 1]) for c in D["cuts"] if c[2] == "ws")
        s.zt = min(cowl - .012, s.ez - o.get("dash_drop", .145))  # top of the dash, level with the base of the screen
        s.fire = s.yb + o.get("dash_deep", .62)
        s.back = s.ey - o.get("cabin_back", .55)
        s.thick = o.get("door", .085)
        s.cw = float(b.side(A(s.ey + .3), A(s.zt - .1))) - s.thick
        s.con_w = o.get("console_w", .115)
        s.con_z = s.hip + o.get("console_up", .10)

    # -- the hollow the cabin sits in: negative inside
    def hollow(s, x, y, z):
        b = s.b
        up = b.house(x, y, z) + .030
        lo = smax(b.lower(x, y, z) + s.thick, z - b.belt(y) - .02, .03)
        c = smin(up, lo, .03)
        c = smax(c, s.floor - z, .03)
        c = smax(c, y - s.fire, .03)
        c = smax(c, s.back + s.o.get("back_lean", -.25) * (z - s.hip) - y, .03)
        return smax(c, .028 - b.wells(x, y, z), .04)

    def armrest(s, x, y, z):
        """Shelf on the door, reaching to the dash."""
        ax = np.abs(x)
        w = s.b.side(y, z) - s.thick
        y0, y1 = s.ey - .22, s.yb + .05
        top = s.hip + .20
        k = step(y0 - .10, y0 + .04, y) * (1 - step(y1 - .02, y1 + .14, y))
        stick = .070 * k + .020
        d = smax(w - stick - ax, np.abs(z - top + .035) - .036 - .05 * (1 - k) * 0, .03)
        low = smax(w - .045 * k - ax, np.maximum(z - top + .20, s.floor + .06 - z), .05)
        return smin(d, low, .05)

    def lining(s, x, y, z):
        return smax(s.hollow(x, y, z), -s.armrest(x, y, z), .03)

    # -- dashboard: negative inside the solid
    def dash(s, x, y, z):
        o = s.o
        yb, zt = s.yb, s.zt
        ax = np.abs(x)
        q = np.clip(ax / s.cw, 0, 1.2)
        zz = zt - z
        # The face: rolls over at the top, runs in under the pad, then out over the knees.
        face = np.interp(zz, *zip(*o.get("face", [(-.10, .16), (-.02, .035), (.0, .012), (.03, .0), (.075, .006), (.11, .030), (.17, .036), (.23, .024), (.29, .036), (.36, .085), (.42, .16)])))
        f = yb + face + .055 * q ** 2.2 * o.get("wrap", 1.0) - y
        topz = zt - .018 * step(.0, .35, y - yb) - o.get("fall", .010) * q ** 2
        t = z - topz
        d = smax(f, t, .035)
        d = smax(d, zt - o.get("dash_tall", .37) + .10 * np.clip((y - yb) / .3, 0, 1) - z, .05)
        # Hood over the instruments.
        hx = np.abs(x - s.ex)
        hw = o.get("hood_w", .185)
        arch = o.get("hood_h", .064) * (1 - np.clip(hx / hw, 0, 1) ** 9)
        hood = smax(smax(z - zt - arch, hx - hw - .012, .03), smax(yb - .012 + .22 * np.maximum(z - zt, 0) - y, y - yb - .30, .03), .02)
        hood = smax(hood, zt - .104 - z, .012)
        d = smin(d, hood, .03)
        well = box(x, *turn(y, z, yb + .02, zt - .030, 16), (s.ex, 0, 0), (hw - .026, .070, o.get("cluster_h", .058)), .030)
        d = smax(d, -well, .010)
        # Centre stack leans towards the seats and runs into the console.
        cx = s.con_w + .035
        st = smax(ax - cx - .25 * np.maximum(z - (zt - .24), 0), smax(yb + .012 + .50 * np.maximum(zt - .16 - z, 0) * o.get("stack", 1.0) * -1 + .02 - y, z - zt + .10, .03), .035)
        st = smax(st, np.maximum(s.con_z - .06 - z, y - s.fire), .02)
        d = smin(d, st, .05)
        return smax(d, s.hollow(x, y, z) - .018, .006)

    def console(s, x, y, z):
        o = s.o
        ax = np.abs(x)
        y0, y1 = s.ey - .32, s.yb + .20
        rise = .05 * step(s.ey + .30, s.yb + .05, y) + o.get("arm_up", .075) * (1 - step(s.ey + .02, s.ey + .10, y))
        top = s.con_z + rise
        d = smax(ax - s.con_w + .02 * np.clip((z - s.con_z) / .1, -1, 1), z - top, .028)
        d = smax(d, np.maximum(y0 - y, y - y1), .03)
        # A shallow tray with raised sides between the arm rest and the dash.
        tray = box(x, y, z, (0, (s.ey + .14 + s.yb + .03) / 2, top + .012), (s.con_w - .030, (s.yb - s.ey - .10) / 2, .022), .015)
        d = smax(d, -tray, .008)
        for cup in o.get("cups", [(-.0, .19), (.0, .275)]):
            d = smax(d, -smax(np.sqrt((x - cup[0]) ** 2 + (y - s.ey - cup[1]) ** 2) - .037, s.con_z - .045 - z, .006), .006)
        return np.maximum(d, s.floor - .02 - z)

    def seat(s, cx, cy, hip, kind="sport", width=.255):
        """One seat, facing forward. Returns its surface and useful numbers."""
        lean = s.o.get("lean", 20.0)
        deep = {"sport": 1.0, "comfort": .55, "bench": .25}[kind]
        pan_y, back_y = cy + .10, cy - .175
        tall = s.o.get("seat_tall", .60)
        def f(x, y, z):
            ax = np.abs(x - cx)
            side = step(width * .50, width * .92, ax)
            # Cushion.
            yy, zz = turn(y, z, pan_y, hip - .075, 7)
            top = .070 + .050 * deep * side - .012 * np.cos(np.clip(ax / width, 0, 1) * np.pi) * 1.0 + .012 * step(.10, .24, yy)
            a = smax(smax(ax - width - .008 * np.clip(-zz / .1, -1, 1), np.maximum(zz - top, -.10 - zz), .045), np.abs(yy + .0) - .275 + .02 * (ax / width) ** 2, .055)
            # Back: narrower at the shoulders, bolsters hugging the ribs.
            yb, zb = turn(y, z, back_y, hip - .02, lean)
            h = np.clip(zb / tall, 0, 1.15)
            wd = width * (1.0 + .02 * np.sin(h * 3.0) - .22 * step(.62, 1.05, h))
            rib = step(wd * .50, wd * .93, ax) * (1 - step(.70, .98, h) * .75) * step(-.05, .18, h)
            front = .020 + .080 * deep * rib + .022 * np.exp(-((zb - .17) / .10) ** 2) - .010 * (1 - (ax / width) ** 2)
            c = smax(smax(ax - wd, np.maximum(yb - front, -.085 + .03 * h - yb), .050), np.maximum(-.09 - zb, zb - tall), .06)
            d = smin(a, c, .035)
            # Head rest: part of a sports seat, on two posts otherwise.
            hz = tall + (.085 if kind == "sport" else .125)
            hr = smax(smax(ax - (.115 if kind != "sport" else .125 - .04 * np.clip((zb - tall) / .2, 0, 1)), np.abs(yb + .012) - .048, .045), np.abs(zb - hz) - (.105 if kind == "sport" else .080), .055)
            d = smin(d, hr, .05 if kind == "sport" else .004)
            if kind != "sport":
                d = np.minimum(d, np.sqrt((ax - .055) ** 2 + (yb + .02) ** 2) - .006 + np.where((zb < tall - .05) | (zb > hz), 9, 0))
            return d
        def back_frame(y, z):
            return turn(y, z, back_y, hip - .02, lean)
        def pan_frame(y, z):
            return turn(y, z, pan_y, hip - .075, 7)
        return f, back_frame, pan_frame, tall


def add_labelled(piece, sk, f, field, mats, n=None, soft=.006, depth=.010, gap=.0003):
    """Adds a cut skin with upholstery-style rolled edges between its labels."""
    if n is None:
        sk.simplify(field, SMALL * 1.4, .08, 15.0, .10)
        n = unit(gradient(f, sk.v))
    ao = shade(field, sk.v, n, (.012, .04, .10, .22), .32)
    for i, nm in enumerate(sk.names):
        t = sk.t[sk.lab == i]
        if len(t) == 0:
            continue
        mat, how = mats.get(nm, (nm, "roll"))
        if how == "roll":
            rolled(piece, mat, sk.v, n, t, None, ao, depth, gap, soft, floor="gap")
        elif how == "hard":
            rolled(piece, mat, sk.v, n, t, None, ao, .006, .0004, .0012, floor="gap")
        elif how == "inset":
            sunk(piece, mat, sk.v, n, t, None, ao * .8, -n * .010, "in_black", (.8, .4))
        elif how == "vent":
            sunk(piece, None, sk.v, n, t, None, ao, np.tile([0, .05, 0], (len(sk.v), 1)), "in_black", (.7, .15))
            sunk(piece, "gap", sk.v, n, t, None, ao * .3, np.tile([0, .05, 0], (len(sk.v), 1)), None)


def facing(poly):
    """Outline in (x, height) on surfaces seen by someone sitting in the car."""
    p = A(poly, float)
    return lambda v: outline_distance(p, v[:, 0], v[:, 2])


def rrect(cx, cz, hw, hh, r=.01):
    return fillet([(cx - hw, cz - hh, r), (cx + hw, cz - hh, r), (cx + hw, cz + hh, r), (cx - hw, cz + hh, r)])


def build_cabin(b, pieces):
    c = Cabin(b)
    o, S = c.o, b.spec
    P = Piece("interior")
    solids = [c.dash, c.console]
    seats = []
    kind = o.get("seats", "sport")
    sw = o.get("seat_w", .255)
    for cx in (c.ex, -c.ex):
        seats.append(c.seat(cx, c.ey, c.hip, kind, sw) + (cx, c.ey, c.hip, kind, sw))
    if o.get("rear", None):
        ry, rh = c.ey - o["rear"][0], c.hip + o["rear"][1]
        rw = o["rear"][2]
        for cx in o["rear"][3]:
            seats.append(c.seat(cx, ry, rh, "comfort" if kind != "sport" else "bench", rw) + (cx, ry, rh, "bench", rw))
    lining = c.lining
    def field(x, y, z):
        d = np.maximum(-lining(x, y, z), -9)
        d = np.minimum(d, c.dash(x, y, z))
        d = np.minimum(d, c.console(x, y, z))
        for st in seats:
            d = np.minimum(d, st[0](x, y, z))
        return d

    # ---- lining
    lo = (-.1, c.back - .55, c.floor - .05)
    hi = (b.W / 2 + .05, c.fire + .08, b.H + .03)
    sk = mesh(lining, lo, hi, .019, half=True)
    for cut in b.D["cuts"]:
        if cut[2] in ("ws", "rw"):
            sk.cut(screen_view(b, cut[1], cut[2] == "ws"), "hole", length=.014)
        elif cut[2] == "sw":
            sk.cut(side_view(b, cut[1]), "hole", length=.014)
    sk.cut(lambda v: c.floor + .035 - v[:, 2] if False else v[:, 2] - c.floor - .030, "carpet", only="body", length=.03)
    belt = lambda v: b.belt(v[:, 1]) - .01 - v[:, 2]
    sk.cut(belt, "liner", only="body", length=.02)
    arm_z = c.hip + .20
    door = lambda v: np.where(v[:, 0] > .3, outline_distance(fillet([(c.ey - .30, arm_z + .052, .03), (c.yb - .07, arm_z + .052, .05), (c.yb - .03, arm_z + .16, .07), (c.ey - .32, arm_z + .19, .05)]), v[:, 1], v[:, 2]), .12)
    sk.cut(door, "leather_b", only="body", length=.016)
    pad = lambda v: np.where(v[:, 0] > .3, outline_distance(fillet([(c.ey - .24, arm_z - .040, .02), (c.yb + .02, arm_z - .040, .03), (c.yb + .04, arm_z + .022, .03), (c.ey - .26, arm_z + .022, .02)]), v[:, 1], v[:, 2]), .12)
    sk.cut(pad, "leather_a", only="body", length=.016)
    sp = lambda v: np.where(v[:, 0] > .3, np.sqrt((v[:, 1] - c.yb + .02) ** 2 + (v[:, 2] - c.floor - .20) ** 2) - .082, .12)
    sk.cut(sp, "speaker", only="body", length=.012)
    trim = lambda v: np.where(v[:, 0] > .3, outline_distance(fillet([(c.ey - .28, arm_z + .222, .003), (c.yb + .03, arm_z + .200, .003), (c.yb + .03, arm_z + .213, .003), (c.ey - .28, arm_z + .235, .003)]), v[:, 1], v[:, 2]), .12)
    sk.cut(trim, "accent", only="body", length=.007)
    sk.simplify(lambda x, y, z: -lining(x, y, z), SMALL * 1.8, .10, 15.0, 9)
    n = -unit(gradient(lining, sk.v))
    n[sk.v[:, 0] == 0, 0] = 0
    ao = shade(field, sk.v, unit(n), (.015, .05, .12, .25), .42)
    half = Piece("half")
    for i, nm in enumerate(sk.names):
        if nm == "hole" or not (sk.lab == i).any():
            continue
        t = sk.t[sk.lab == i][:, ::-1]
        if nm in ("leather_a", "leather_b"):
            rolled(half, nm, sk.v, n, t, None, ao, .008, .0003, .006)
        elif nm == "accent":
            rolled(half, nm, sk.v, n, t, None, ao, .005, .0004, .0012)
        elif nm == "speaker":
            sunk(half, nm, sk.v, n, t, None, ao, -n * .004, "in_black")
        else:
            half.add({"body": "in_soft"}.get(nm, nm), sk.v, n, t, None, ao)
    # Door pull and window switches.
    dw = lambda y, z: float(b.side(A(y), A(z))) - c.thick
    y = c.yb - .13
    tube(half, "metal", [(dw(y - .06, arm_z + .10) - .012, y - .07, arm_z + .105), (dw(y, arm_z + .10) - .030, y - .035, arm_z + .110), (dw(y, arm_z + .10) - .030, y + .035, arm_z + .110), (dw(y + .06, arm_z + .10) - .010, y + .07, arm_z + .105)], .0075, 10, 1.3)
    for k in range(2):
        yy = c.yb - .17 - k * .045
        f = lambda X, Y, Z: box(X, Y, Z, (dw(yy, arm_z) - .055, yy, arm_z + .002), (.012, .017, .007), .004)
        solid(half, "gloss_black", f, (dw(yy, arm_z) - .08, yy - .03, arm_z - .02), (dw(yy, arm_z) - .03, yy + .03, arm_z + .02), .005, relax=0)
    # Sun visors.
    yv = _roof_front(b) + o.get("visor", 0.0)
    zv = float(b.roof(A(yv - .16))) - .042
    f = lambda X, Y, Z: box(X, *turn(Y, Z, yv - .16, zv, -5), (.36, 0, 0), (.17, .055, .008), .007)
    solid(half, "liner", f, (.15, yv - .27, zv - .06), (.56, yv - .05, zv + .06), .012, relax=0)
    mirror(half)
    for m, i in half.parts.items():
        P.parts.setdefault(m, []).extend(i)

    # ---- dashboard
    sk = mesh(c.dash, (-c.cw - .12, c.yb - .05, c.zt - .50), (c.cw + .12, c.fire + .05, c.zt + .12), .0125)
    sth = o.get("strip_h", .016)
    zs = c.zt - max(o.get("strip", .118), .126 + sth) # clear of the instrument hood
    front = lambda s_fn: (lambda v: np.where(v[:, 1] < c.yb + .16, s_fn(v), .12))
    sk.cut(front(facing(rrect(0, zs, c.cw + .3, sth, .003))), "accent", length=.009)
    vents = o.get("vents", [(-c.cw + .095, .062, .026), (c.cw - .095, .062, .026), (-.066, .058, .017, .143), (.066, .058, .017, .143)])
    vents = [v if len(v) > 3 else (*v, o.get("vent_z", .074)) for v in vents]
    vlab = []
    for k, (vx, hw, hh, vz) in enumerate(vents):
        vz = c.zt - vz
        shape = loop([(vx + hw * np.cos(q), vz + hh * np.sin(q)) for q in np.linspace(0, 2 * np.pi, 16, endpoint=False)]) if o.get("round_vents") else rrect(vx, vz, hw, hh, .010)
        sk.cut(front(facing(shape)), "vent%d" % k, only=["body", "accent"], length=.008)
        vlab.append("vent%d" % k)
    sk.cut(front(facing(fillet([(-c.ex - .20, c.zt - .315, .02), (-c.ex + .20, c.zt - .315, .02), (-c.ex + .205, zs - sth - .012, .015), (-c.ex - .205, zs - sth - .012, .015)]))), "glove", only="body", length=.010)
    # A hair into the strip, so the two outlines do not share a line.
    pad = lambda v: np.maximum(zs + sth - .002 - v[:, 2], c.yb - .2 - v[:, 1])
    sk.cut(pad, "pad", only="body", length=.014)
    hood_in = lambda v: np.maximum(-.040 - turn(v[:, 1], v[:, 2], c.yb + .02, c.zt - .030, 16)[0], box(v[:, 0], *turn(v[:, 1], v[:, 2], c.yb + .02, c.zt - .030, 16), (c.ex, 0, 0), (o.get("hood_w", .185) - .026, .070, o.get("cluster_h", .058)), .030) - .004)
    sk.cut(hood_in, "in_black", only=["body", "pad", "accent"], length=.006)
    btn = front(facing(rrect(0, c.zt - o.get("buttons", .218), .085, .011, .005)))
    if o.get("buttons", .218):
        sk.cut(btn, "gloss_black", only=["body", "accent"], length=.008)
    mats = {"body": ("in_soft", "roll"), "pad": ("leather_a", "roll"), "accent": ("accent", "hard"), "glove": ("in_soft", "hard"), "in_black": ("in_black", "flat"), "gloss_black": ("gloss_black", "hard")}
    mats.update({v: ("gap", "vent") for v in vlab})
    sk.simplify(None, SMALL * 1.4, .08, 15.0, .10)
    n = unit(gradient(c.dash, sk.v))
    i = sk.names.index("in_black") if "in_black" in sk.names else -1
    if i >= 0:
        P.add("in_black", sk.v, n, sk.t[sk.lab == i], None, np.full(len(sk.v), .6))
        sk.lab[sk.lab == i] = 999
    add_labelled(P, sk, c.dash, field, mats, n)
    # Vent slats.
    for vx, hw, hh, vz in vents:
        vz = c.zt - vz
        y = _face(c.dash, vx, vz, c.yb - .05)
        for k in range(o.get("slats", 4)):
            z = vz - hh + 2 * hh * (k + .5) / o.get("slats", 4)
            w2 = hw * (np.sqrt(max(.05, 1 - ((z - vz) / hh) ** 2)) if o.get("round_vents") else .97)
            f = lambda X, Y, Z: box(X, *turn(Y, Z, y + .016, z, -78), (vx, 0, 0), (w2, .0012, .011), .001)
            solid(P, "in_black", f, (vx - w2 - .008, y - .01, z - .012), (vx + w2 + .008, y + .04, z + .012), .006, relax=0)
        f = lambda X, Y, Z: box(X, Y, Z, (vx, y + .008, vz), (.008, .008, .006), .002)
        solid(P, "metal", f, (vx - .014, y - .006, vz - .012), (vx + .014, y + .022, vz + .012), .004, relax=0)
    # Instruments: the game draws a live picture on this sheet.
    t = np.radians(16)
    cy, cz = c.yb + .072, c.zt - .010
    cl = Piece("cluster")
    ch = o.get("cluster_h", .058)
    up = A([0, np.sin(t), np.cos(t)])
    quad(cl, "cluster", (c.ex, cy, cz - .023), A([o.get("hood_w", .185) - .034, 0, 0]), up * (ch - .010))
    pieces.append(cl)
    # Centre screen: a slim slab, also drawn live.
    sc = o.get("screen", (0.0, -.055, .125, .062))
    sx, sz, hw, hh = sc[:4]
    lean = np.radians(sc[4] if len(sc) > 4 else 10)
    aim = -np.radians(sc[5] if len(sc) > 5 else 7)
    yy = min(_face(c.dash, sx + q * hw, c.zt + sz + w * hh, c.yb - .10) for q in (-1, 0, 1) for w in (-1, -.5, 0, .5) if c.zt + sz + w * hh < c.zt - .012) - .026
    ctr = A([sx, yy, c.zt + sz])
    r = A([np.cos(aim), np.sin(aim) * 1.0, 0])
    fwd = A([np.sin(aim) * np.cos(lean) * -1, np.cos(aim) * np.cos(lean), -np.sin(lean)])
    up = np.cross(r, fwd)
    def slab(X, Y, Z):
        p = np.stack([X - ctr[0], Y - ctr[1], Z - ctr[2]], -1)
        return box(p @ r, p @ fwd, p @ up, (0, .006, 0), (hw + .006, .007, hh + .006), .005)
    solid(P, "gloss_black", slab, ctr - .22, ctr + .22, .0075, relax=0)
    s2 = Piece("screen")
    quad(s2, "screen", ctr - fwd * .0016, r * hw, up * hh)
    pieces.append(s2)
    # Knobs under the screen.
    for kx in o.get("knobs", (-.055, .055)):
        z = c.zt - o.get("knob_z", .182)
        y = _face(c.dash, kx, z, c.yb - .10)
        v, n2, t2, uv = lathe([(0, .020), (.013, .020), (.0155, .017), (.0165, .0)], 28, "y")
        v = v * [1, -1, 1]
        n2 = unit(np.stack([v[:, 0], np.where(-v[:, 1] > .016, -.03, 0), v[:, 2]], 1) + 1e-9)
        n2[-v[:, 1] > .0195] = [0, -1, 0]
        P.add("metal", v + [kx, y, z], n2, t2, uv)

    # ---- console
    sk = mesh(c.console, (-c.con_w - .04, c.ey - .40, c.floor - .03), (c.con_w + .04, c.yb + .26, c.con_z + .19), .0115)
    top = lambda v: c.con_z - .012 - v[:, 2]
    sk.cut(lambda v: np.maximum(top(v), v[:, 1] - c.ey - .055), "leather_a", length=.012)
    for hx, hy in o.get("cups", [(-.0, .19), (.0, .275)]):  # crisp rims for the cup holders
        sk.cut(lambda v: np.maximum(np.sqrt((v[:, 0] - hx) ** 2 + (v[:, 1] - c.ey - hy) ** 2) - .0385, c.con_z - .05 - v[:, 2]), "cup", length=.0045)
    tr = rrect(0, (c.ey + .14 + c.yb + .03) / 2, c.con_w - .022, (c.yb - c.ey - .10) / 2 + .008, .018)
    sk.cut(lambda v: np.maximum(outline_distance(tr, v[:, 0], v[:, 1]), c.con_z - .06 - v[:, 2]), "accent", only="body", length=.006)
    add_labelled(P, sk, c.console, field, {"body": ("in_soft", "roll"), "cup": ("in_black", "hard"), "leather_a": ("leather_a", "roll"), "accent": ("accent" if o.get("console_accent", True) else "gloss_black", "hard")})
    gear = o.get("gear", "auto")
    gy, gz = c.yb - .095 + o.get("gear_y", 0), c.con_z + .035
    if gear == "manual":
        f = lambda X, Y, Z: smax(np.sqrt(X * X + (Y - gy) ** 2) - .046 + .62 * np.clip(Z - gz + .035, 0, .06), gz - .06 - Z, .01)
        solid(P, "leather_a", f, (-.07, gy - .07, gz - .07), (.07, gy + .07, gz + .055), .007)
        tube(P, "metal", [(0, gy, gz), (0, gy - .008, gz + .075)], .0055, 10)
        f = lambda X, Y, Z: np.sqrt((X / .024) ** 2 + ((Y - gy + .010) / .024) ** 2 + ((Z - gz - .092) / .029) ** 2 + 1e-9) * .024 - .024
        solid(P, o.get("knob", "metal"), f, (-.04, gy - .05, gz + .05), (.04, gy + .04, gz + .135), .006)
    elif gear == "auto":
        f = lambda X, Y, Z: smin(smax(np.sqrt((X / .020) ** 2 + ((Y - gy + .015) / .032) ** 2 + 1e-9) * .020 - .020, np.abs(Z - gz - .055) - .032, .018), capsule(X, Y, Z, (0, gy, gz - .02), (0, gy - .008, gz + .05), .012), .02)
        solid(P, "leather_a", f, (-.05, gy - .07, gz - .03), (.05, gy + .05, gz + .105), .006)
        f = lambda X, Y, Z: box(X, Y, Z, (0, gy - .015, gz + .086), (.012, .020, .004), .003)
        solid(P, "gloss_black", f, (-.02, gy - .045, gz + .075), (.02, gy + .015, gz + .1), .004, relax=0)
    if o.get("handbrake", gear == "manual"):
        tube(P, "leather_a", [(.062, c.ey + .10, c.con_z + .03), (.062, c.ey + .20, c.con_z + .065), (.062, c.ey + .27, c.con_z + .085)], .014, 12)
        tube(P, "metal", [(.062, c.ey + .265, c.con_z + .0835), (.062, c.ey + .285, c.con_z + .0885)], .009, 10)

    # ---- seats
    for f, back_fr, pan_fr, tall, cx, cy, hip, kd, wd in seats:
        sk = mesh(f, (cx - wd - .04, cy - .60, hip - .22), (cx + wd + .04, cy + .43, hip + tall + .30), .0175)
        def insert(v, sh=0.0):
            x = v[:, 0] - cx
            yb, zb = back_fr(v[:, 1], v[:, 2])
            yp, zp = pan_fr(v[:, 1], v[:, 2])
            a = np.maximum(outline_distance(fillet([(-wd * .50, .03, .02), (wd * .50, .03, .02), (wd * .46, tall * .74, .05), (-wd * .46, tall * .74, .05)]), x, zb), -.01 - yb)
            q = np.maximum(outline_distance(fillet([(-wd * .52, -.20, .02), (wd * .52, -.20, .02), (wd * .52, .235, .05), (-wd * .52, .235, .05)]), x, yp), -zp)
            return np.minimum(a, q)
        sk.cut(insert, "seat_insert", length=.013)
        def flute(v):  # stitched ribs across the insert
            x = v[:, 0] - cx
            yb, zb = back_fr(v[:, 1], v[:, 2])
            yp, zp = pan_fr(v[:, 1], v[:, 2])
            u = np.where(yb + .02 > zp * .2, np.where(zb > .05, zb, yp + 3), yp + 3)
            return u
        shell = lambda v: back_fr(v[:, 1], v[:, 2])[0] + .040
        if kd != "bench":
            sk.cut(shell, "seat_back", only="body", length=.016)
        add_labelled(P, sk, f, field, {"body": ("seat_side", "roll"), "seat_insert": ("seat_insert", "roll"), "seat_back": (o.get("seat_shell", "seat_back"), "hard")}, soft=.009)
        # Runners and frame, belt and buckle.
        if kd != "bench":
            for s in (-1, 1):
                g = lambda X, Y, Z: box(X, Y, Z, (cx + s * wd * .72, cy + .09, (c.floor + hip - .15) / 2), (.018, .26, max((hip - .15 - c.floor) / 2, .02)), .008)
                solid(P, "in_black", g, (cx + s * wd * .72 - .03, cy - .20, c.floor - .02), (cx + s * wd * .72 + .03, cy + .38, hip - .10), .014, relax=0)
            si = -np.sign(cx)
            belt = [(cx - si * (wd + .012), cy - .30, hip + .02), (cx - si * (wd + .02), cy - .34, hip + .30), (cx - si * (wd + .005), cy - .42, hip + .60), (cx - si * (wd + .03), cy - .47, hip + .70)]
            # Where the cabin is narrow the belt lies against its side, never outside it.
            for k, (bx, by, bz) in enumerate(belt):
                while abs(bx) > .2 and float(c.hollow(A([bx]), A([by]), A([bz]))[0]) > -.035:
                    bx -= np.sign(bx) * .005
                belt[k] = (bx, by, bz)
            tube(P, "belt", belt, .022, 6, .10)
            tube(P, "in_black", [(cx + si * (wd - .015), cy - .05, hip - .06), (cx + si * (wd - .010), cy - .02, hip + .055)], .014, 8, .6)
            tube(P, "ind_glow", [(cx + si * (wd - .010), cy - .0205, hip + .054), (cx + si * (wd - .010), cy - .0195, hip + .058)], .010, 8, .6)

    # ---- pedals, mirror
    fy = c.fire - .10
    if c.b.D.get("cab_forward"):
        fy = c.fire - .06
    feet = [(c.ex + .115, .030, .075, 0)] + ([(c.ex - .115, .032, .036, 1)] if gear == "manual" else []) + [(c.ex + .0, .036 if gear == "manual" else .055, .036, 1)]
    for px, hw, hh, arm in feet:
        zc = c.floor + .155
        f = lambda X, Y, Z: box(X, *turn(Y, Z, fy - .10, zc, -28), (px, 0, 0), (hw, .006, hh), .005)
        solid(P, "pedal", f, (px - hw - .01, fy - .19, zc - hh - .02), (px + hw + .01, fy + .0, zc + hh + .02), .007, relax=0)
        tube(P, "in_black", [(px, fy - .09, zc), (px, fy - .04, zc + .10), (px, fy + .02, zc + .24)], .008, 6)
    y1, z1 = yv - .035, float(b.roof(A(yv - .03))) - .125
    f = lambda X, Y, Z: smax(smax(np.abs(X) - .115 + .10 * np.abs(Z - z1), np.abs(Z - z1) - .034, .03), smax(y1 - .010 - Y, Y - y1 - .028 + 1.2 * (X * X + (Z - z1) ** 2), .008), .008)
    sk = mesh(f, (-.14, y1 - .03, z1 - .06), (.14, y1 + .05, z1 + .06), .007)
    face = rrect(0, z1, .108, .0285, .022)
    sk.cut(lambda v: np.where(v[:, 1] < y1 - .004, outline_distance(face, v[:, 0], v[:, 2]), .12), "mirror", length=.006)
    sk.simplify(None, SMALL, .05, 15.0, .10)
    n = unit(gradient(f, sk.v))
    for i, nm in enumerate(sk.names):
        P.add("mirror" if nm == "mirror" else "gloss_black", sk.v, n if nm != "mirror" else np.tile([0, -1.0, 0], (len(sk.v), 1)), sk.t[sk.lab == i])
    tube(P, "in_black", [(0, y1 + .02, z1), (0, y1 + .05, z1 + .05), (0, y1 + .055, z1 + .09)], .009, 8)
    pieces.append(P)
    steering(c, pieces, gear)


def _roof_front(b):
    """Where the windscreen meets the roof."""
    top = max(c[1][:, 1].max() if False else np.max(A(c[1], float)[:, 1]) for c in b.D["cuts"] if c[2] == "ws")
    y = b.y0 - 1.0
    while float(b.roof(A(y))) < top - .01 and y > b.roof_mid - 1:
        y -= .005
    return y


def _face(f, x, z, y):
    for _ in range(160):
        d = float(f(A([x]), A([y]), A([z]))[0])
        if d < .0005:
            break
        y += max(d * .8, .0004)
    return y


def steering(c, pieces, gear):
    """The wheel spins about its own y axis; the column leans it towards the driver."""
    o = c.o
    P = Piece("steering_wheel")
    R = o.get("wheel_r", .182)
    flat = o.get("flat_bottom", True)
    def ring(x, z):
        r = np.sqrt(x * x + z * z) + 1e-9
        d = r - R
        if flat:
            d = smax(d, -z - R * .87, .05)
        return d
    grip = o.get("grip", .0165)
    def f(x, y, z):
        a = np.degrees(np.arctan2(np.abs(x), z))
        g = grip + .0025 * np.exp(-((a - 62) / 14) ** 2) - .001 * np.exp(-((a - 95) / 12) ** 2)
        return np.sqrt(ring(x, z) ** 2 + (y * .92) ** 2) - g
    sk = mesh(f, (-R - .04, -.04, -R - .04), (R + .04, .04, R + .04), .0075, relax=2)
    ang = lambda v: np.degrees(np.arctan2(np.abs(v[:, 0]), v[:, 2]))
    sk.cut(lambda v: (np.abs(ang(v) - 92) - 34) * .0032, "grip", length=.008)
    sk.simplify(None, SMALL, .05, 15.0, .10)
    n = unit(gradient(f, sk.v))
    hub_w = o.get("hub", .066)
    def boss(x, y, z):
        d = smax(np.sqrt((np.abs(x) / 1.18) ** 2.6 + np.abs(z + .004) ** 2.6 + 1e-9) ** (1 / 1.3) * 0 + (np.abs(x) ** 2.8 + (np.abs(z + .004) * 1.12) ** 2.8 + 1e-12) ** (1 / 2.8) - hub_w, np.abs(y - .010 + .10 * (x * x + z * z)) - .026, .018)
        return d
    n_sp = o.get("spokes", 3)
    def arms(x, y, z):
        ax = np.abs(x)
        droop = .012 * ax / R
        d = smax(np.abs(z + .012 + droop) - (.021 - .05 * (ax - .06) * (ax > .06)), smax(np.abs(y - .014 + .05 * (ax - .06)) - .0085, ax - R + .004, .006), .008)
        if n_sp == 3:
            e = smax(np.abs(ax - .018 * o.get("split_spoke", 1.0)) - .0095, smax(np.abs(y - .016) - .007, np.maximum(-z - R * (.87 if flat else 1) + .002, z), .006), .006)
            d = smin(d, e, .01)
        elif n_sp == 4:
            e = capsule(ax, y, z, (.05, .014, -.03), (.115, .008, -R * .78), .0105)
            d = smin(d, e, .01)
        return d
    body = lambda x, y, z: smin(boss(x, y, z), arms(x, y, z), .012)
    fld = lambda x, y, z: np.minimum(f(x, y, z), body(x, y, z))
    ao = shade(fld, sk.v, n, (.008, .025, .06), .3)
    for i, nm in enumerate(sk.names):
        P.add("wheel_grip" if nm == "grip" else "wheel_leather", sk.v, n, sk.t[sk.lab == i], None, ao)
    sk = mesh(body, (-R - .02, -.04, -R - .02), (R + .02, .05, .1), .0068)
    pad = lambda v: np.where(v[:, 1] < .004, (np.abs(v[:, 0]) ** 2.8 + (np.abs(v[:, 2] + .004) * 1.12) ** 2.8 + 1e-12) ** (1 / 2.8) - hub_w + .009, .12)
    sk.cut(pad, "leather_a", length=.007)
    sw = lambda v: np.where(v[:, 1] < .012, outline_distance(fillet([(.082, -.030, .006), (.135, -.028, .008), (.138, -.002, .008), (.080, .003, .006)]), np.abs(v[:, 0]), v[:, 2]), .12)
    sk.cut(sw, "gloss_black", only="body", length=.006)
    sk.simplify(None, SMALL, .05, 15.0, .10)
    n = unit(gradient(body, sk.v))
    ao = shade(fld, sk.v, n, (.008, .025, .06), .3)
    for i, nm in enumerate(sk.names):
        t = sk.t[sk.lab == i]
        rolled(P, {"body": o.get("spoke_mat", "metal_dark")}.get(nm, nm), sk.v, n, t, None, ao, .004, .0003, .0015)
    for s in (-1, 1):  # little keys on the spokes
        for k in range(3):
            for j in (0, 1):
                bx, bz = s * (.094 + k * .016), -.021 + j * .013
                g = lambda X, Y, Z: box(X, Y, Z, (bx, .0015, bz), (.0058, .0035, .0042), .0018)
                solid(P, "keys", g, (bx - .01, -.006, bz - .009), (bx + .01, .008, bz + .009), .0032, relax=0)
        if gear != "manual" and o.get("paddles", True):
            g = lambda X, Y, Z: smax(np.abs(Y - .036) - .0018, outline_distance(fillet([(.060, -.022, .008), (.150, -.030, .01), (.158, .052, .012), (.062, .024, .008)]), s * np.asarray(X, float), np.asarray(Z, float)), .002)
            solid(P, "metal_dark", g, (min(s * .05, s * .17), .028, -.04), (max(s * .05, s * .17), .044, .065), .005, relax=0)
    v, n2, t, uv = lathe([(0, .0), (.013, .0)], 24, "y")
    P.add("metal", v + [0, -.0225, -.002], np.tile([0, -1.0, 0], (len(v), 1)), t, uv)
    tilt = np.radians(o.get("wheel_tilt", 23))
    # Low enough that the driver sees the dials between the rim and the hub.
    ahead = o.get("wheel_fwd", .43)
    line = c.ez + .03 + (c.zt - .085 - c.ez - .03) * ahead / (c.yb + .072 - c.ey)
    P.origin = A([c.ex, c.ey + ahead, min(c.ez - o.get("wheel_drop", .315), line - .070)])
    # The column runs down and forward from here.
    M = A([[1, 0, 0], [0, np.cos(tilt), np.sin(tilt)], [0, -np.sin(tilt), np.cos(tilt)]])
    G = A([[1, 0, 0], [0, 0, 1], [0, -1, 0.0]])
    P.turn = quat(G @ M @ G.T)
    for mat in P.parts:
        P.parts[mat] = [(v + P.origin, n, uv, ao, t) for v, n, uv, ao, t in P.parts[mat]]
    pieces.append(P)
    # Shroud and stalks stay still.
    K = Piece("column")
    to = lambda p: P.origin + M @ A(p, float)
    def shroud(x, y, z):
        p = np.stack([x - P.origin[0], y - P.origin[1], z - P.origin[2]], -1) @ M
        return smax(box(p[..., 0], p[..., 1], p[..., 2], (0, .155, -.004), (.050, .105, .040), .024), c.hollow(x, y, z), .01)
    solid(K, "in_black", shroud, P.origin + [-.08, -.02, -.20], P.origin + [.08, .32, .10], .011)
    for s in (-1, 1):
        tube(K, "in_black", [to((s * .045, .060, .004)), to((s * .110, .056, .012)), to((s * .165, .046, .020))], .0065, 8, 1.2)
        tube(K, "gloss_black", [to((s * .165, .046, .020)), to((s * .178, .044, .022))], .0085, 8, 1.2)
    pieces.append(K)
    driver(c, pieces, [to((sx * R * .985, -.004, R * .16)) for sx in (-1, 1)])


def driver(c, pieces, hands):
    """A driver in overalls and a helmet, hands on the wheel. The game hides them in the view from their own eyes."""
    P = Piece("driver")
    x0, y0, hip, eye = c.ex, c.ey, c.hip, c.ez
    top = eye - .20
    seat = c.seat(x0, y0, hip, c.o.get("seats", "sport"), c.o.get("seat_w", .255))[0]
    def rest(z):  # how far back the body goes before it meets the seat
        for y in np.arange(y0 + .02, y0 - .50, -.005):
            if float(seat(A([x0]), A([y]), A([z]))[0]) < 0:
                return y + .112
        return y0 - .17
    low, high = rest(hip + .20), rest(top - .12)
    head = A([x0, min(y0 - .120, high + .115), eye + .004])
    knee_y = min(y0 + .40, c.yb - .10)
    def suit(x, y, z):
        d = capsule(x, y, z, (x0 - .055, low + .01, hip + .11), (x0 - .075, high, top - .10), .115, .120)
        d = smin(d, capsule(x, y, z, (x0 + .055, low + .01, hip + .11), (x0 + .075, high, top - .10), .115, .120), .05)
        d = smin(d, capsule(x, y, z, (x0, high, top - .05), head - [0, .015, .10], .058, .050), .06)
        for sx, hand in zip((-1, 1), hands):
            sh = A([x0 + sx * .185, high + .015, top - .055])
            el = (sh + hand) / 2 + [sx * .060, -.035, -.105]
            d = smin(d, capsule(x, y, z, (x0 + sx * .08, high + .005, top - .05), sh, .066, .064), .05)
            d = smin(d, capsule(x, y, z, sh, el, .060, .046), .03)
            d = smin(d, capsule(x, y, z, el, hand + (el - hand) * .20, .046, .033), .025)
            kn = (x0 + sx * .125, knee_y, hip + .125)
            d = smin(d, capsule(x, y, z, (x0 + sx * .085, low + .075, hip + .085), kn, .084, .062), .05)
            d = smin(d, capsule(x, y, z, kn, (x0 + sx * .115, knee_y + .22, max(c.floor + .11, hip - .20)), .060, .044), .03)
        return d
    solid(P, "suit", suit, (x0 - .36, min(low, high) - .20, c.floor + .01), (x0 + .36, knee_y + .30, eye + .02), .016)
    for sx, hand in zip((-1, 1), hands):
        def glove(x, y, z):
            d = np.sqrt(((x - hand[0]) / .030) ** 2 + ((y - hand[1]) / .036) ** 2 + ((z - hand[2]) / .046) ** 2 + 1e-9) * .032 - .032
            el = hand + (A([x0 + sx * .20, y0 - .02, top - .20]) - hand) * .16
            return smin(d, capsule(x, y, z, hand, el, .026, .036), .02)
        solid(P, "glove", glove, hand - .11, hand + .11, .009)
    def shell(x, y, z, grow=0.0):
        a, b, h = (x - head[0]) / .124, (y - head[1]) / .148, (z - head[2]) / .138
        d = np.sqrt(a * a + b * b + h * h + 1e-9) * .135 - .135
        chin = capsule(x, y, z, head + [-.045, .070, -.082], head + [.045, .070, -.082], .056)
        return smax(smin(d, chin, .05), head[2] - .128 - z, .02) - grow
    window = lambda x, y, z: smax(np.abs(z - head[2] - .006) - .046, head[1] + .010 - y, .02)
    solid(P, "helmet", lambda x, y, z: smax(shell(x, y, z), -window(x, y, z) - .003, .004), head - .19, head + .19, .0085)
    solid(P, "visor", lambda x, y, z: smax(shell(x, y, z, -.004), window(x, y, z) - .004, .006), head - .19, head + .19, .0085)
    pieces.append(P)
