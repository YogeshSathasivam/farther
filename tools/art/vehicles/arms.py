"""The driver's arms: leather gloves, bare wrists and jacket sleeves, with bones, for every vehicle.

The right hand is shaped as it holds a steering wheel, so the hold seen nearly all the time is exact and
only the open hand is bent out of shape. Coordinates are the game's, at the place where the hand holds
the rim: x away from the wheel's middle, y along the rim (up at three o'clock), z towards the driver.
The game (driver_arms.gd) relies on these names: arm_r, arm_l, the lighter arm_r_far, arm_l_far for looking
into the car from outside, and bones upper, fore, twist_a, twist_b,
hand, index1-3, middle1-3, ring1-3, little1-3, thumb1-3, each with _r or _l."""
from surf import *
from body import rolled
from parts import quat, tube

RIM = .185    # radius of the rim the hand is shaped round
GRIP = .0168  # and how thick that rim is
SKEW = np.radians(20)  # the fingers run round the rim a little upwards, as the arm comes from below
FORE, UPPER = .272, .312

F = A([0, np.sin(SKEW), -np.cos(SKEW)])  # wrist to knuckles
S = A([0, np.cos(SKEW), np.sin(SKEW)])   # across the palm, to the index finger
B = A([1.0, 0, 0])                       # out of the back of the hand
Y = A([0, 1.0, 0])
HELD = A([.0350, 0, 0])                  # the middle of the palm, where the rim lies


def at(f, s=0, b=0):
    return HELD + F * f + S * s + B * b


def rot(v, axis, ang):
    axis = unit(A(axis, float))
    return v * np.cos(ang) + np.cross(axis, v) * np.sin(ang) + axis * (axis @ v) * (1 - np.cos(ang))


def rim_middle(p):
    """Closest point on the middle line of the rim."""
    q = A([p[0] + RIM, p[1], 0])
    return q / np.linalg.norm(q) * RIM - A([RIM, 0, 0])


def rim_tube(x, y, z):
    return np.sqrt((np.sqrt((x + RIM) ** 2 + y * y) - RIM) ** 2 + z * z) - GRIP


# name, knuckle (forward, across, out), lengths, radii at the four points
FINGERS = [
    ("index", (.034, .0315, -.0010), (.046, .026, .017), (.0108, .0098, .0089, .0078)),
    ("middle", (.038, .0105, .0015), (.050, .030, .018), (.0110, .0100, .0091, .0080)),
    ("ring", (.033, -.0105, .0000), (.047, .028, .018), (.0106, .0096, .0088, .0077)),
    ("little", (.023, -.0305, -.0045), (.037, .021, .016), (.0096, .0086, .0079, .0070)),
]


def wrap(knuckle, lengths, radii, axis):
    """Bends each joint until the finger lies on the rim. Returns the joints."""
    pts = [knuckle]
    d = unit(F - axis * (F @ axis))
    for k, (ln, most) in enumerate(zip(lengths, (95, 105, 62))):
        best = d
        for deg in np.arange(0, most, .5):
            e = rot(d, axis, np.radians(deg))
            m = 9
            for t in np.linspace(.15, 1, m):
                p = pts[-1] + e * ln * t
                r = radii[k] + (radii[k + 1] - radii[k]) * t
                if np.linalg.norm(p - rim_middle(p)) < GRIP + r * .93:
                    break
            else:
                best = e
                continue
            break
        d = best
        pts.append(pts[-1] + d * ln)
    return A(pts)


def ring_point(y, deg, far):
    """A point beside the rim: `deg` round it from outside (0) by the driver's side (90) to inside (180)."""
    q = np.radians(deg)
    a = np.arcsin(y / RIM)
    out = A([np.cos(a), np.sin(a), 0])
    return A([-RIM, 0, 0]) + out * (RIM + far * np.cos(q)) + A([0, 0, far * np.sin(q)])


class Hand:
    def __init__(s):
        s.chains, s.radii, s.axes = [], [], []
        for name, k, ln, rad in FINGERS:
            axis = unit(S * .6 + Y * .4)
            s.chains.append(wrap(at(*k), ln, rad, axis))
            s.radii.append(rad)
            s.axes.append(axis)
        s.wrist = at(-.063, -.002, -.002)
        s.thumb = A([at(-.044, .020, -.010), ring_point(.032, 66, .0375), ring_point(.062, 92, .0276), ring_point(.085, 108, .0252)])
        s.thumb_r = (.0165, .0132, .0117, .0090)
        # The forearm comes up from below and a little outside.
        s.e = unit(A([.16, -.62, .77]))
        s.elbow = s.wrist + s.e * FORE
        s.shoulder = s.elbow + unit(A([-.32, .28, .90])) * UPPER
        s.ea = unit(S - s.e * (S @ s.e))
        s.eb = np.cross(s.ea, s.e)
        if s.eb @ B < 0:
            s.eb = -s.eb
        s.meta = []
        for i, c in enumerate(s.chains):
            off = [.013, .005, -.005, -.014][i]
            s.meta.append((s.wrist + F * .012 + S * off + B * .001, c[0]))

    # -- pieces of the hand, each a distance
    def palm(s, x, y, z):
        d = None
        for i, (p, q) in enumerate(s.meta):
            r1 = [.0125, .0130, .0125, .0110][i]
            c = capsule(x, y, z, p, q, .0135, r1)
            d = c if d is None else smin(d, c, .020)
        # The pads under the thumb and the little finger.
        d = smin(d, capsule(x, y, z, at(-.046, .010, -.009), at(-.012, .026, -.010), .0165, .0135), .016)
        d = smin(d, capsule(x, y, z, at(-.046, -.016, -.008), at(-.004, -.027, -.007), .0145, .0115), .016)
        # Knuckles stand up a little.
        for i, c in enumerate(s.chains):
            k = c[0] + B * .0030
            d = smin(d, np.sqrt((x - k[0]) ** 2 + (y - k[1]) ** 2 + (z - k[2]) ** 2) - s.radii[i][0] * .98, .009)
        return d

    def bone(s, i, k, x, y, z):
        """Finger i (4 = thumb), bone k."""
        c, r = (s.thumb, s.thumb_r) if i == 4 else (s.chains[i], s.radii[i])
        return capsule(x, y, z, c[k], c[k + 1], r[k], r[k + 1])

    def web(s, x, y, z):
        """Skin between the thumb and the index finger."""
        return capsule(x, y, z, s.thumb[1] + A([.004, -.008, .003]), at(.012, .027, -.004), .0085, .0095)

    def solid(s, x, y, z):
        d = s.palm(x, y, z)
        for i in range(4):
            d = smin(d, s.bone(i, 0, x, y, z), .0085)
        t = smin(s.bone(4, 0, x, y, z), s.bone(4, 1, x, y, z), .007)
        d = smin(d, t, .014)
        d = smin(d, s.web(x, y, z), .013)
        for i in range(4):
            g = smin(smin(s.bone(i, 0, x, y, z), s.bone(i, 1, x, y, z), .010), s.bone(i, 2, x, y, z), .008)
            # The bones between the joints are padded on the palm side, so a finger is not a row of beads.
            c, r = s.chains[i], s.radii[i]
            for k in range(3):
                m = c[k] * .5 + c[k + 1] * .5
                q = m + unit(rim_middle(m) - m) * .0012
                e = (c[k + 1] - c[k]) * .22
                g = smin(g, capsule(x, y, z, q - e, q + e, (r[k] + r[k + 1]) * .505), .008)
            d = smin(d, g, .0010)
        t = smin(s.bone(4, 1, x, y, z), s.bone(4, 2, x, y, z), .010)
        # The ball of the thumb.
        e = s.thumb[2] * .45 + s.thumb[3] * .55
        t = smin(t, capsule(x, y, z, e - (s.thumb[3] - s.thumb[2]) * .15, e + (s.thumb[3] - s.thumb[2]) * .15, .0109), .007)
        return smin(d, t, .0010)

    def inner(s, v):
        """Where the glove's palm piece is: below zero. How far each point is in front of the bones it belongs to."""
        x, y, z = v.T
        d, q = [s.palm(x, y, z)], [(v - HELD) @ B - .0035 - .004]
        for i in range(4):
            c = s.chains[i]
            for k in range(3):
                along = unit(c[k + 1] - c[k])
                out = np.cross(along, s.axes[i])
                if out @ (c[k] - rim_middle(c[k])) < 0:
                    out = -out
                d.append(s.bone(i, k, x, y, z))
                q.append((v - c[k]) @ out - .0015)
        d, q = np.stack(d, 1), np.stack(q, 1)
        w = np.exp(-(d - d.min(1, keepdims=True)) / .003)
        return (w * q).sum(1) / w.sum(1)

    # -- the arm: along it, across it and through it, from the wrist
    def along(s, x, y, z):
        d = np.stack([x - s.wrist[0], y - s.wrist[1], z - s.wrist[2]], -1)
        return d @ s.e, d @ s.ea, d @ s.eb

    def round_arm(s, x, y, z, prof):
        """A limb with an oval section: prof = (along, half width, half depth)..."""
        u, p, q = s.along(x, y, z)
        p_ = A(prof)
        w, h = np.interp(u, p_[:, 0], p_[:, 1]), np.interp(u, p_[:, 0], p_[:, 2])
        return (np.sqrt((p / w) ** 2 + (q / h) ** 2 + 1e-9) - 1) * np.minimum(w, h), u, np.arctan2(q, p)

    def wrist_skin(s, x, y, z):
        d, u, _ = s.round_arm(x, y, z, [(-.03, .0270, .0205), (.02, .0275, .0205), (.05, .0290, .0230), (.11, .0350, .0290)])
        return smax(d, np.abs(u - .04) - .062, .004)

    def glove(s, x, y, z, life=1.0):
        d = s.solid(x, y, z)
        c, u, a = s.round_arm(x, y, z, [(-.045, .0300, .0215), (-.012, .0296, .0222), (.010, .0290, .0224), (.028, .0306, .0246), (.044, .0325, .0265)])
        # Gathered at the wrist, with a hem at the end.
        c = c + life * .0009 * np.sin(u * 620 + 1.3 * np.sin(a * 2)) * bump(u - .006, .020) - .0010 * bump(u - .0385, .0045)
        c = smax(c, smax(u - .043, -.034 - u, .004), .004)
        d = smin(d, c, .016)
        # The leather creases where the hand bends.
        d = d + life * .0004 * np.sin((x * 260 + y * 190 - z * 310)) * np.sin(y * 330 + z * 140 + 1.0)
        return smax(d, -rim_tube(x, y, z) - .0002, .0015)

    def sleeve(s, x, y, z):
        d, u, a = s.round_arm(x, y, z, [(.02, .0385, .0335), (.066, .0405, .0355), (.10, .0440, .0395), (.17, .0505, .0475), (.262, .0530, .0520), (.40, .0530, .0520)])
        d = smax(d, u - FORE, .03)
        high = capsule(x, y, z, s.elbow, s.shoulder, .0535, .0660)
        m = np.clip(.5 + (d - high) / .05, 0, 1)
        d = smin(d, high, .030)
        # Folds: cloth pushed up the arm, with soft ridges and sharp valleys that run round it at a slant.
        v2 = (np.stack([x, y, z], -1) - s.elbow) @ unit(s.shoulder - s.elbow)
        t = u * (1 - m) + (FORE + v2) * m
        lean = .55 * np.sin(a + .6) + .30 * np.sin(2 * a + 2.1)
        def ridge(k, off):
            return 1.25 - 1.9 * np.sqrt(np.sin(k) ** 2 * .9 + .012) + off
        f1 = ridge(t * 74 + 1.9 * lean + 1.1 * np.sin(t * 17), 0)
        f2 = ridge(t * 121 - 2.3 * lean + .9 * np.sin(t * 29 + 2) + .8, 0)
        near = 1 - .75 * step(.0, 1.0, np.cos(a - 1.2))  # smooth where the arm stretches it
        deep = .0030 * bump(t - .105, .065) + .0050 * bump(t - .250, .11) * (.35 + .65 * near) + .0026 * bump(t - .38, .15) + .0009
        calm = step(.066, .078, u)  # the cuff lies flat
        d = d + deep * calm * (.62 * f1 + .38 * f2)
        return smax(d, .0465 - u, .004)


# ------------------------------------------------------------------ bones

def bones(h):
    """[(name, parent, place, 3x3 with columns x: the joint's axis, y: along the bone, z)]"""
    def frame(axis, along):
        y = unit(along)
        x = unit(axis - y * (axis @ y))
        return np.stack([x, y, np.cross(x, y)], 1)
    fore = frame(h.ea, -h.e)
    out = [("upper", None, h.shoulder, frame(h.ea, h.elbow - h.shoulder)),
           ("fore", None, h.elbow, fore),
           ("twist_a", None, h.elbow - h.e * FORE * .5, fore),
           ("twist_b", None, h.elbow - h.e * FORE * .82, fore),
           ("hand", None, h.wrist, frame(S, F))]
    for i, (name, *_ ) in enumerate(FINGERS):
        for k in range(3):
            out.append(("%s%d" % (name, k + 1), "hand" if k == 0 else "%s%d" % (name, k), h.chains[i][k], frame(h.axes[i], h.chains[i][k + 1] - h.chains[i][k])))
    # The thumb folds across the palm, about a line along the rim's own depth.
    for k in range(3):
        d = h.thumb[k + 1] - h.thumb[k]
        near = h.thumb[k + 1] - rim_middle(h.thumb[k + 1])
        out.append(("thumb%d" % (k + 1), "hand" if k == 0 else "thumb%d" % k, h.thumb[k], frame(np.cross(d, -unit(near)), d)))
    return out


def hand_weights(h, v, names):
    """Each point follows the bones it is nearest to, blended over a few millimetres."""
    x, y, z = v.T
    w = np.zeros((len(v), len(names)))
    d = [h.palm(x, y, z)]
    k = [names.index("hand")]
    for i, (name, *_ ) in enumerate(FINGERS + [("thumb",)]):
        for j in range(3):
            d.append(h.bone(i, j, x, y, z))
            k.append(names.index("%s%d" % (name, j + 1)))
    d = np.stack(d, 1)
    q = np.exp(-(d - d.min(1, keepdims=True)) / .0024)
    q[q < .02] = 0
    q /= q.sum(1, keepdims=True)
    for j, c in enumerate(k):
        w[:, c] += q[:, j]
    # Beyond the wrist the glove belongs to the forearm.
    u, _, _ = h.along(x, y, z)
    t = step(-.022, .022, u)[:, None]
    f = np.zeros_like(w)
    f[:, names.index("twist_b")] = 1
    return w * (1 - t) + f * t


def arm_weights(h, v, names, skin):
    x, y, z = v.T
    w = np.zeros((len(v), len(names)))
    ix = names.index
    u, _, _ = h.along(x, y, z)
    if skin:
        t = step(-.022, .022, u)
        w[:, ix("hand")], w[:, ix("twist_b")] = 1 - t, t
        return w
    # The cloth turns half as far as the wrist does.
    low = capsule(x, y, z, h.wrist, h.elbow, .045, .052)
    up = capsule(x, y, z, h.elbow, h.shoulder, .053, .066)
    m = np.clip(.5 + (low - up) / .060, 0, 1)
    m = m * m * (3 - 2 * m)
    g = 1 - np.clip((u - .06) / (FORE * .80 - .06), 0, 1)
    w[:, ix("upper")] = m
    w[:, ix("twist_a")] = (1 - m) * g
    w[:, ix("fore")] = (1 - m) * (1 - g)
    return w


# ------------------------------------------------------------------ surfaces

def stitches(piece, mat, f, path, gap=.0038, long=.0024, wide=.00038, lift=.00010, side=None):
    """A line of thread along a path laid on the surface f."""
    p = bspline(path, 160) if len(path) < 60 else A(path)
    p = project(f, p, 6, .01)
    ln = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    m = int(ln[-1] / gap)
    if m < 1:
        return
    for c in (np.arange(m) + .5) * ln[-1] / m:
        a, b = (A([np.interp(c + s * long / 2, ln, p[:, k]) for k in range(3)]) for s in (-1, 1))
        q = np.stack([a, (a + b) / 2, b])
        n = unit(gradient(f, q))
        q = q + n * lift
        d = unit(b - a)
        s = unit(np.cross(n, d))
        hw = A([.35, 1.0, .35])[:, None] * wide
        top = q + n * A([.0000, .00042, .0000])[:, None]
        v = np.vstack([q - s * hw, top, q + s * hw])
        nn = np.vstack([unit(n * .5 - s), n, unit(n * .5 + s)])
        t = []
        for j in range(2):
            for r in range(2):
                i0, i1, i2, i3 = r * 3 + j, r * 3 + j + 1, r * 3 + j + 3, r * 3 + j + 4
                t += [[i0, i1, i2], [i1, i3, i2]]
        piece.add(mat, v, nn, A(t))


def lay(piece, mat, f, path, r, sides=5):
    """A raised cord along a path on the surface f."""
    p = project(f, bspline(path, 26), 6, .01)
    p = p - unit(gradient(f, p)) * r * .25
    tube(piece, mat, p, r, sides)


def build(quick=False):
    h = Hand()
    bn = bones(h)
    names = [b[0] for b in bn]
    glove, skin, sleeve = Piece("glove"), Piece("skin"), Piece("sleeve")
    lo = np.vstack(h.chains + [h.thumb, [h.wrist + h.e * .044]]).min(0) - .035
    hi = np.vstack(h.chains + [h.thumb, [h.wrist + h.e * .044]]).max(0) + .035

    # ---- glove: a back and a palm piece, and a thumb set in
    f = h.glove
    sk = mesh(f, lo, hi, .0034 if quick else .0023)
    def thumb_part(v):
        x, y, z = v.T
        t = np.minimum(np.minimum(h.bone(4, 0, x, y, z) + .001, h.bone(4, 1, x, y, z)), h.bone(4, 2, x, y, z))
        o = np.minimum(h.palm(x, y, z), np.minimum.reduce([h.bone(i, k, x, y, z) for i in range(4) for k in range(3)]))
        return np.clip((t - o), -.02, .02) + .0015
    wr = lambda v: h.along(*v.T)[0]
    sk.cut(h.inner, "palm", length=.0035)
    sk.cut(thumb_part, "thumb", length=.0035)
    sk.cut(lambda v: -.018 - wr(v), "cuff", length=.0035)
    sk.simplify(None, SMALL * (1.0 if quick else .55), .012, 14.0, .12)
    n = unit(gradient(f, sk.v, .0008))
    whole = lambda x, y, z: np.minimum(f(x, y, z), rim_tube(x, y, z) + .0015)
    ao = shade(f, sk.v, n, (.003, .008, .02), .35)
    for i, nm in enumerate(sk.names):
        t = sk.t[sk.lab == i]
        if len(t):
            rolled(glove, "hand_palm" if nm == "palm" else "hand_glove", sk.v, n, t, None, ao, .0012, .00005, .0009, floor="hand_seam")
    # Three raised lines on the back of the hand, as good gloves have.
    for i in range(3):
        a, b = (h.meta[i][0] + h.meta[i + 1][0]) / 2, (h.meta[i][1] + h.meta[i + 1][1]) / 2
        pts = [a + (b - a) * t + B * .02 for t in (.34, .55, .75, .93)]
        lay(glove, "hand_glove", f, pts, .0011)
        stitches(glove, "hand_stitch", lambda x, y, z: f(x, y, z) - .0007, pts)
    # Thread round the hem and along the seams.
    th = np.linspace(0, 2 * np.pi, 90)
    for u0 in (.0335,):
        hoop = [h.wrist + h.e * u0 + h.ea * .034 * np.cos(q) + h.eb * .028 * np.sin(q) for q in th]
        stitches(glove, "hand_stitch", f, hoop)

    # ---- a strap over the back of the wrist, with its stud
    def band(x, y, z):
        u, p, q = h.along(x, y, z)
        return smax(np.abs(h.glove(x, y, z, 0.0) - .0014) - .0012, smax(np.abs(u - .0075) - .0075, np.maximum(-q - .002, p - .024 - .4 * q), .004), .0014)
    sk = mesh(band, h.wrist + h.e * .0075 - .045, h.wrist + h.e * .0075 + .045, .0016)
    sk.simplify(None, SMALL * .5, .012, 14.0, .2)
    glove.add("hand_glove", sk.v, unit(gradient(band, sk.v, .0006)), sk.t)
    st = project(f, (h.wrist + h.e * .0075 + h.eb * .024 + h.ea * .010)[None], 6)[0]
    sn = unit(gradient(f, st[None]))[0]
    g = lambda x, y, z: smax(np.sqrt((x - st[0]) ** 2 + (y - st[1]) ** 2 + (z - st[2]) ** 2) - .0046, (np.stack([x, y, z], -1) - st) @ sn - .0027, .0012)
    solid(glove, "metal", g, st - .008, st + .008, .0013)

    # ---- bare wrist, sleeve
    solid(skin, "hand_skin", h.wrist_skin, h.wrist + h.e * .04 - .085, h.wrist + h.e * .04 + .085, .0045)
    f2 = h.sleeve
    ends = A([h.wrist, h.elbow, h.shoulder])
    sk = mesh(f2, ends.min(0) - .09, ends.max(0) + .09, .0080 if quick else .0050)
    sk.cut(lambda v: h.along(*v.T)[0] - .0665, "cuff", length=.005)
    sk.simplify(None, SMALL * .9, .04, 14.0, .10)
    n = unit(gradient(f2, sk.v))
    ao = shade(f2, sk.v, n, (.006, .02, .05), .4)
    rolled(sleeve, "hand_sleeve", sk.v + n * .0009, n, sk.t[sk.lab == 1], None, ao, .0030, -.0010, .0012, floor="hand_sleeve")
    sleeve.add("hand_sleeve", sk.v, n, sk.t[sk.lab == 0], None, ao)
    hoop = lambda u0: [h.wrist + h.e * u0 + h.ea * .044 * np.cos(q) + h.eb * .038 * np.sin(q) for q in th]
    for u0 in (.0510, .0625):
        stitches(sleeve, "hand_thread", lambda x, y, z: f2(x, y, z) - .0009, hoop(u0), .0042, .0028)
    return h, bn, [(glove, lambda v: hand_weights(h, v, names)), (skin, lambda v: arm_weights(h, v, names, True)), (sleeve, lambda v: arm_weights(h, v, names, False))]


def build_far(h, names):
    """The same arms with a fraction of the triangles, for views from outside: no seams, no thread."""
    glove, skin, sleeve = Piece("glove_far"), Piece("skin_far"), Piece("sleeve_far")
    pts = np.vstack(h.chains + [h.thumb, [h.wrist + h.e * .044]])
    f = lambda x, y, z: h.glove(x, y, z, 0.0)
    sk = mesh(f, pts.min(0) - .035, pts.max(0) + .035, .0036)
    sk.cut(h.inner, "palm", length=.006)
    sk.simplify(None, SMALL * 3.0, .030, 34.0, .45)
    n = unit(gradient(f, sk.v, .0008))
    ao = shade(f, sk.v, n, (.003, .008, .02), .35)
    for i, nm in enumerate(sk.names):
        if (sk.lab == i).any():
            glove.add("hand_palm" if nm == "palm" else "hand_glove", sk.v, n, sk.t[sk.lab == i], None, ao)
    sk = mesh(h.wrist_skin, h.wrist + h.e * .04 - .085, h.wrist + h.e * .04 + .085, .0080)
    sk.simplify(None, SMALL * 4.0, .05, 34.0, 1.0)
    skin.add("hand_skin", sk.v, unit(gradient(h.wrist_skin, sk.v)), sk.t)
    ends = A([h.wrist, h.elbow, h.shoulder])
    sk = mesh(h.sleeve, ends.min(0) - .09, ends.max(0) + .09, .0085)
    sk.simplify(None, SMALL * 6.0, .07, 34.0, .45)
    n = unit(gradient(h.sleeve, sk.v))
    sleeve.add("hand_sleeve", sk.v, n, sk.t, None, shade(h.sleeve, sk.v, n, (.006, .02, .05), .4))
    return [(glove, lambda v: hand_weights(h, v, names)), (skin, lambda v: arm_weights(h, v, names, True)), (sleeve, lambda v: arm_weights(h, v, names, False))]


# ------------------------------------------------------------------ file

def flat_uv(v, n, t):
    """Coordinates in metres from the side each face looks to; points are doubled where that changes."""
    fn = np.abs(np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]]))
    k = fn.argmax(1)
    key = t * 3 + k[:, None]
    u, inv = np.unique(key, return_inverse=True)
    p, ax = u // 3, u % 3
    uv = np.empty((len(u), 2))
    for i, (a, b) in enumerate(((2, 1), (0, 2), (0, 1))):
        m = ax == i
        uv[m] = v[p[m]][:, [a, b]]
    return p, uv, inv.reshape(-1, 3)


def write_rigged(path, bn, sets):
    """Writes both arms, the left one mirrored, on one set of bones. `sets` = (end of the name, parts)...
    Returns how many triangles each set has."""
    import json
    import struct
    blob, views, acc, mats, nodes, meshes = bytearray(), [], [], [], [], []

    def put(arr, ctype, kind, target=None, limits=False):
        while len(blob) % 4:
            blob.append(0)
        view = {"buffer": 0, "byteOffset": len(blob), "byteLength": arr.nbytes}
        if target:
            view["target"] = target
        views.append(view)
        blob.extend(arr.tobytes())
        a = {"bufferView": len(views) - 1, "componentType": ctype, "count": arr.size if kind == "SCALAR" else len(arr), "type": kind}
        if limits:
            a["min"], a["max"] = arr.min(0).tolist(), arr.max(0).tolist()
        acc.append(a)
        return len(acc) - 1

    M = np.diag([-1.0, 1, 1])
    all_bones = []
    for side in ("r", "l"):
        for name, parent, at_, m in bn:
            if side == "l":
                at_, m = M @ at_, M @ m @ M
            all_bones.append((name + "_" + side, parent and parent + "_" + side, at_, m))
    index = {b[0]: i for i, b in enumerate(all_bones)}
    inverse = np.zeros((len(all_bones), 4, 4), np.float32)
    for i, (name, parent, at_, m) in enumerate(all_bones):
        lm, lp = m, at_
        if parent:
            pm, pp = all_bones[index[parent]][3], all_bones[index[parent]][2]
            lm, lp = pm.T @ m, pm.T @ (at_ - pp)
        nodes.append({"name": name, "translation": [float(q) for q in lp], "rotation": [float(q) for q in quat(lm)]})
        g = np.eye(4)
        g[:3, :3], g[:3, 3] = m.T, -m.T @ at_
        inverse[i] = g.T  # column by column
    for i, b in enumerate(all_bones):
        if b[1]:
            nodes[index[b[1]]].setdefault("children", []).append(i)
    ibm = put(inverse.reshape(-1, 16), 5126, "MAT4")
    base = len(bn)
    total = {}
    tops = [i for i, b in enumerate(all_bones) if not b[1]]
    mesh_nodes = []
    for side, (end, parts) in [(q, one) for one in sets for q in ("r", "l")]:
        prims = []
        by_mat = {}
        for piece, weigh in parts:
            for mat, v, n, _, ao, t in piece.merged():
                by_mat.setdefault(mat, []).append((v, n, ao, t, weigh(v)))
        for mat, items in by_mat.items():
            v, n, ao, w = (np.concatenate([i[k] for i in items]) for k in (0, 1, 2, 4))
            t, off = [], 0
            for i in items:
                t.append(i[3] + off)
                off += len(i[0])
            t = np.vstack(t)
            p, uv, t = flat_uv(v, n, t)
            v, n, ao, w = v[p], n[p], ao[p], w[p]
            key = np.round(np.hstack([v / 1e-5, n / .004, uv / 1e-5]), 0).astype(np.int64)
            _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
            t = inv.reshape(-1)[t]
            t = t[(t[:, 0] != t[:, 1]) & (t[:, 1] != t[:, 2]) & (t[:, 0] != t[:, 2])]
            v, n, uv, ao, w = v[first], unit(n[first]), uv[first], ao[first], w[first]
            if side == "l":
                v, n, t = v @ M, n @ M, t[:, ::-1]
            order = np.argsort(-w, 1)[:, :4]
            top = np.take_along_axis(w, order, 1)
            top /= top.sum(1, keepdims=True)
            order = np.where(top > 0, order + (base if side == "l" else 0), 0)
            if mat not in mats:
                mats.append(mat)
            col = np.clip(np.stack([ao, ao, ao, np.ones(len(ao))], 1) * 255, 0, 255).astype(np.uint8)
            c = put(col, 5121, "VEC4", 34962)
            acc[c]["normalized"] = True
            prims.append({"attributes": {"POSITION": put(v.astype(np.float32), 5126, "VEC3", 34962, True), "NORMAL": put(n.astype(np.float32), 5126, "VEC3", 34962),
                                         "TEXCOORD_0": put(uv.astype(np.float32), 5126, "VEC2", 34962), "COLOR_0": c,
                                         "JOINTS_0": put(order.astype(np.uint16), 5123, "VEC4", 34962), "WEIGHTS_0": put(top.astype(np.float32), 5126, "VEC4", 34962)},
                          "indices": put(t.astype(np.uint32).ravel(), 5125, "SCALAR", 34963), "material": mats.index(mat)})
            total[end] = total.get(end, 0) + len(t)
        meshes.append({"name": "arm_" + side + end, "primitives": prims})
        nodes.append({"name": "arm_" + side + end, "mesh": len(meshes) - 1, "skin": 0})
        mesh_nodes.append(len(nodes) - 1)
    nodes.append({"name": "arms", "children": tops + mesh_nodes})
    doc = {"asset": {"version": "2.0", "generator": "Farther vehicle builder"}, "scene": 0, "scenes": [{"nodes": [len(nodes) - 1]}],
           "nodes": nodes, "meshes": meshes, "materials": [{"name": m, "pbrMetallicRoughness": {}} for m in mats],
           "skins": [{"joints": list(range(len(all_bones))), "inverseBindMatrices": ibm}],
           "accessors": acc, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}
    j = json.dumps(doc, separators=(",", ":")).encode()
    j += b" " * (-len(j) % 4)
    while len(blob) % 4:
        blob.append(0)
    with open(path, "wb") as fh:
        fh.write(struct.pack("<III", 0x46546C67, 2, 20 + len(j) + 8 + len(blob)))
        fh.write(struct.pack("<II", len(j), 0x4E4F534A) + j)
        fh.write(struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))
    return total

