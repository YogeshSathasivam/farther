"""Wheels: rims in several designs (made once, scaled to each vehicle), tyres, discs and calipers.
The axle runs along x and the outside face points to +x."""
from surf import *

RR = 0.235  # the size rims are drawn at; the game scales them to the vehicle
HW = 0.125  # half width they are drawn at


def fold(ang, n):
    s = 2 * np.pi / n
    return (ang + s / 2) % s - s / 2


def rim_field(style):
    """Returns f(x, y, z) for the face of a rim."""
    def f(x, y, z):
        r = np.sqrt(y * y + z * z)
        a = np.arctan2(y, z)
        o = STYLES[style]
        face = np.interp(r, *zip(*o["face"]))  # height of the spoke face along the axle
        d = 9.0
        for sp in o["spokes"]:
            aa = fold(a + sp.get("twist", 0) * (r / RR) + sp.get("at", 0), sp["n"])
            w = np.interp(r, *zip(*sp["w"]))
            pair = sp.get("pair")
            s = r * np.sin(np.clip(aa, -1.5, 1.5))
            if pair:
                c = np.interp(r, *zip(*pair))
                s = np.abs(s) - c
            top = x - (face - sp.get("drop", 0.0) - sp.get("dish", 0.0) * (1 - np.minimum(np.abs(s) / w, 1.0) ** 2))
            e = smax(np.abs(s) - w - np.maximum(face - x, 0) * 0.12, smax(top, face - sp.get("t", 0.032) - x, 0.008), o.get("edge", 0.010))
            d = e if np.isscalar(d) else smin(d, e, o.get("web", 0.018))
        hub = smax(r - o.get("hub", 0.062), smax(x - o.get("hub_x", face[()] if np.ndim(face) == 0 else np.interp(0.05, *zip(*o["face"]))), -x - 0.01, 0.01), 0.014)
        d = smin(d, hub, 0.022)
        if "disc" in o:  # a plate with slots or holes instead of open spokes
            inner, thick = o["disc"]
            plate = smax(np.abs(x - face + thick / 2) - thick / 2, r - RR, 0.006)
            for h in o["holes"]:
                aa = fold(a + h.get("at", 0), h["n"])
                hy, hz = r * np.sin(aa), r * np.cos(aa)
                hole = np.sqrt((np.maximum(np.abs(hy) - h.get("wide", 0), 0)) ** 2 + (np.maximum(np.abs(hz - h["r"]) - h.get("long", 0), 0)) ** 2) - h["size"]
                plate = smax(plate, -hole, 0.010)
            d = smin(d, plate, 0.01)
        for k in range(o.get("bolts", 5)):  # sunk seats for the bolts
            q = 2 * np.pi * (k + 0.5) / o.get("bolts", 5)
            br = o.get("bolt_r", 0.040)
            d = smax(d, -smax(np.sqrt((y - br * np.sin(q)) ** 2 + (z - br * np.cos(q)) ** 2) - 0.0105, o.get("hub_x", 0.07) - 0.022 - x, 0.004), 0.004)
        # The rolled lip and the bead seat behind it.
        lip = capsule(r, x, 0 * r, (RR - 0.006, HW - 0.008, 0), (RR - 0.004, HW - 0.022, 0), 0.0075)
        d = smin(smax(d, r - RR + 0.002, 0.004), lip, o.get("lip_blend", 0.014))
        return d
    return f


STYLES = {
    # Pairs of slim spokes that split towards the rim.
    "split": {"face": [(0, .066), (.05, .066), (.12, .084), (.20, .108), (.24, .112)], "hub_x": .068, "spokes": [
        {"n": 5, "pair": [(0, .004), (.06, .012), (.235, .046)], "w": [(0, .012), (.06, .0125), (.235, .0115)], "t": .036}]},
    # A fine web of crossing spokes.
    "mesh": {"face": [(0, .060), (.06, .064), (.14, .082), (.21, .106), (.24, .110)], "hub_x": .064, "hub": .066, "spokes": [
        {"n": 10, "twist": .22, "w": [(0, .008), (.235, .0065)], "t": .026}, {"n": 10, "twist": -.22, "w": [(0, .008), (.235, .0065)], "t": .026}]},
    # Many blades leaning like a fan.
    "turbine": {"face": [(0, .066), (.06, .070), (.15, .092), (.21, .110), (.24, .113)], "hub_x": .070, "hub": .058, "spokes": [
        {"n": 11, "twist": .55, "w": [(0, .011), (.10, .0085), (.235, .0105)], "t": .030}]},
    # Five broad spokes set deep behind a wide polished lip.
    "dish": {"face": [(0, .030), (.06, .030), (.15, .034), (.205, .044), (.24, .05)], "hub_x": .034, "hub": .066, "lip_blend": .004, "spokes": [
        {"n": 5, "w": [(0, .030), (.08, .026), (.18, .031), (.235, .042)], "t": .034, "dish": .006}]},
    # Five plain petals, as on cars of the sixties and seventies.
    "classic": {"face": [(0, .058), (.06, .060), (.14, .072), (.21, .088), (.24, .092)], "hub_x": .062, "hub": .056, "web": .030, "spokes": [
        {"n": 5, "w": [(0, .026), (.07, .024), (.15, .034), (.235, .052)], "t": .036, "dish": .010}]},
    # Five Y shapes: a stem that forks.
    "fork": {"face": [(0, .068), (.05, .068), (.12, .086), (.20, .108), (.24, .112)], "hub_x": .070, "spokes": [
        {"n": 5, "w": [(0, .020), (.09, .017), (.13, .010), (.16, .001), (.24, .001)], "t": .036},
        {"n": 5, "pair": [(0, .0), (.10, .006), (.235, .062)], "w": [(0, .010), (.10, .011), (.235, .011)], "t": .034}]},
    # Ten straight, sharp spokes.
    "ten": {"face": [(0, .070), (.05, .070), (.13, .088), (.20, .108), (.24, .112)], "hub_x": .072, "spokes": [
        {"n": 10, "w": [(0, .012), (.10, .0095), (.235, .0135)], "t": .038}]},
    # A smooth cover with slim slots, for the electric car.
    "aero": {"face": [(0, .098), (.08, .102), (.18, .108), (.24, .106)], "hub_x": .096, "hub": .035, "bolts": 0, "spokes": [{"n": 5, "w": [(0, .02), (.235, .05)], "t": .012}],
             "disc": (0, .012), "holes": [{"n": 5, "at": .628, "r": .165, "size": .007, "wide": .040, "long": .0}, {"n": 5, "at": .628, "r": .140, "size": .007, "wide": .031}, {"n": 5, "at": .628, "r": .115, "size": .007, "wide": .022}]},
    # Six chunky spokes for the pickup.
    "truck6": {"face": [(0, .056), (.06, .058), (.14, .070), (.20, .092), (.24, .098)], "hub_x": .062, "hub": .070, "bolts": 6, "bolt_r": .048, "spokes": [
        {"n": 6, "w": [(0, .030), (.09, .022), (.16, .025), (.235, .038)], "t": .040, "dish": .004}]},
    # A pressed steel wheel with hand holes.
    "steel": {"face": [(0, .072), (.095, .072), (.125, .040), (.17, .030), (.205, .050), (.24, .070)], "hub_x": .074, "hub": .095, "bolts": 8, "bolt_r": .072, "spokes": [{"n": 1, "w": [(0, .001), (.24, .001)], "t": .01}],
              "disc": (0, .010), "holes": [{"n": 8, "r": .168, "size": .021, "wide": .006}]},
    # Sixties steel: a painted dish with slots round a bright domed cap.
    "hubcap": {"fine": .0036, "face": [(0, .040), (.12, .040), (.15, .052), (.18, .060), (.205, .046), (.24, .040)], "hub_x": .042, "hub": .06, "bolts": 0, "dome": (.128, .058, .052, "chrome"), "lip_blend": .006,
               "spokes": [{"n": 1, "w": [(0, .001), (.24, .001)], "t": .01}], "disc": (0, .010), "holes": [{"n": 10, "r": .186, "size": .008, "wide": .014}]},
    # A plastic cover with seven pairs of slots, as town cars wear.
    "cover": {"fine": .0034, "face": [(0, .098), (.05, .098), (.10, .106), (.18, .114), (.24, .108)], "hub_x": .098, "hub": .046, "bolts": 0, "cap": .030, "spokes": [{"n": 7, "w": [(0, .012), (.10, .014), (.235, .022)], "t": .016}],
              "disc": (0, .010), "holes": [{"n": 7, "at": .449, "r": .165, "size": .011, "wide": .012, "long": .036}]},
    # A van's steel wheel: a deep dish and a ring of round holes behind a plain centre cap.
    "van": {"face": [(0, .078), (.075, .078), (.105, .058), (.15, .050), (.19, .062), (.24, .076)], "hub_x": .080, "hub": .074, "bolts": 5, "bolt_r": .056, "cap": .032, "spokes": [{"n": 1, "w": [(0, .001), (.24, .001)], "t": .01}],
            "disc": (0, .010), "holes": [{"n": 12, "r": .172, "size": .0135, "wide": .003}]},
    # Heavy wheels: the front ones bulge outwards, the rear ones are deep dishes with the hub standing out of them.
    "hgv_front": {"face": [(0, .104), (.142, .104), (.158, .098), (.176, .074), (.196, .046), (.215, .036), (.24, .036)], "hub_x": .104, "hub": .095, "bolts": 10, "bolt_r": .122, "nut": 1.55, "lip_blend": .008, "spokes": [{"n": 1, "w": [(0, .001), (.24, .001)], "t": .01}],
                  "disc": (0, .012), "holes": [{"n": 10, "r": .185, "size": .012, "wide": .008}], "dome": (.078, .062, .036, "rim")},
    "hgv_rear": {"face": [(0, -.066), (.142, -.066), (.160, -.060), (.182, -.036), (.202, -.014), (.24, -.004)], "hub_x": -.066, "hub": .10, "bolts": 10, "bolt_r": .122, "nut": 1.55, "low": -.12, "lip_blend": .008, "spokes": [{"n": 1, "w": [(0, .001), (.24, .001)], "t": .01}],
                 "disc": (0, .012), "holes": [{"n": 10, "r": .186, "size": .012, "wide": .008}], "dome": (.074, .130, .128, "rim")},
}


def build_rims(pieces):
    for style in STYLES:
        p = Piece("rim_" + style)
        f = rim_field(style)
        o = STYLES[style]
        m = mesh(f, (o.get("low", -.015), -RR - .012, -RR - .012), (HW + .012, RR + .012, RR + .012), o.get("fine", .0048), relax=2)
        m.simplify(None, .00016, .05, 15.0, .12)
        n = unit(gradient(f, m.v, 0.0008))
        p.add("rim", m.v, n, m.t, None, shade(f, m.v, n, (.006, .02, .05), .3))
        barrel = [(RR + .004, -HW * 1.0), (RR - .004, -HW * .98), (RR - .012, -HW * .8), (RR - .020, -HW * .5), (RR - .022, HW * .3), (RR - .012, HW * .8), (RR - .007, HW * .92)]
        v, nn, t, uv = lathe(barrel, 72)
        p.add("rim_inner", v, -nn if (nn[:, 1] * v[:, 1]).sum() > 0 else nn, t if (nn[:, 1] * v[:, 1]).sum() <= 0 else t[:, ::-1], uv, np.full(len(v), .55))
        bolts = o.get("bolts", 5)
        for k in range(bolts):
            q = 2 * np.pi * (k + .5) / bolts
            br = o.get("bolt_r", .040)
            x0 = o.get("hub_x", .07) - .022
            nut = o.get("nut", 1.0)
            v, nn, t, uv = lathe([(0, x0 + .015), (.0055, x0 + .015), (.0075, x0 + .012), (.0078, x0)][::-1], 6)
            v = v * [1 if nut == 1.0 else 2.2, nut, nut] + [x0 * (0 if nut == 1.0 else -1.2), 0, 0]
            p.add("bolt", v + [0, br * np.sin(q), br * np.cos(q)], nn, t, uv)
        if "dome" in o:  # a pressed cap: radius, how far it stands out, how much of that is dome
            rad, tall, dome, mat = o["dome"]
            x0 = o.get("hub_x", .07)
            q = np.linspace(0, np.pi / 2, 12)
            prof = [(rad * np.sin(a), x0 + tall - dome + dome * np.cos(a)) for a in q] + [(rad, x0 + tall - dome), (rad, x0 - .012)]
            v, nn, t, uv = lathe(prof[::-1], 40)
            p.add(mat, v, nn, t, uv)
            pieces.append(p)
            continue
        c = o.get("cap", .024 if bolts != 8 else .05)
        x0 = o.get("hub_x", .07)
        v, nn, t, uv = lathe([(0, x0 + .005), (c * .7, x0 + .0045), (c * .95, x0 + .002), (c, x0 - .004)][::-1], 32)
        p.add("cap", v, nn, t, uv)
        pieces.append(p)


def build_wheel(S, D, pieces):
    """Tyre, brake disc and caliper at this vehicle's own size."""
    R, h = S["wheel_radius"], S["wheel_width"] / 2
    W = D.get("wheel", {})
    Rr = R - W.get("sidewall", 0.095)
    blocky = W.get("blocky", False)
    g = 0.010 if blocky else 0.007
    prof = [(Rr - .008, -h * .80), (Rr + .004, -h * .90), (Rr + .012, -h * .955), (Rr + (R - Rr) * .5, -h * 1.02), (R - .030, -h * .985), (R - .012, -h * .90), (R - .004, -h * .80)]
    span = h * .74
    for i in range(4 if not blocky else 3):
        c = -span + 2 * span * (i + 1) / (5.0 if not blocky else 4.0)
        gw = .0045 if not blocky else .006
        prof += [(R - .0005, c - gw - .002), (R - .001, c - gw), (R - .001, c - gw), (R - g, c - gw * .8), (R - g, c - gw * .8), (R - g, c + gw * .8), (R - g, c + gw * .8), (R - .001, c + gw), (R - .001, c + gw), (R - .0005, c + gw + .002)]
    prof += [(R - .004, h * .80), (R - .012, h * .90), (R - .030, h * .985), (Rr + (R - Rr) * .55, h * 1.02), (Rr + (R - Rr) * .5, h * 1.022), (Rr + .016, h * .97), (Rr + .010, h * .95), (Rr + .006, h * .93), (Rr + .004, h * .90), (Rr - .008, h * .82)]
    p = Piece("tyre")
    v, n, t, uv = lathe(prof, 72)
    if (n[:, 1] * v[:, 1] + n[:, 2] * v[:, 2]).sum() < 0:
        n, t = -n, t[:, ::-1]
    # u: metres round the tyre, v: how far across the tread (-1..1), so the shader can draw blocks and lettering
    r = np.sqrt(v[:, 1] ** 2 + v[:, 2] ** 2)
    uv = np.stack([uv[:, 0], np.where(r > R - .02, v[:, 0] / h * .5, np.sign(v[:, 0]) * (1 + (R - r) / (R - Rr)))], 1)
    p.add("tyre", v, n, t, uv, np.clip(1 - (R - .002 - r) * 60, .35, 1) * (np.abs(v[:, 0]) < span + .01) + (np.abs(v[:, 0]) >= span + .01))
    pieces.append(p)
    if W.get("drum"):  # nothing to see behind a hubcap or a heavy dish
        v, n, t, uv = lathe([(0, h * .1), (Rr * .72, h * .1), (Rr * .74, h * .06), (Rr * .74, -h * .7)][::-1], 32)
        p = Piece("disc")
        p.add("rim_inner", v, n, t, uv, np.full(len(v), .6))
        pieces.append(p)
        return
    # Brake: a vented disc on a dark hat.
    dr = Rr * W.get("disc", .80)
    x0 = h * W.get("disc_x", .10)
    p = Piece("disc")
    for side in (1, -1):
        v, n, t, uv = lathe([(dr * .56, x0 + side * .015), (dr * .58, x0 + side * .0155), (dr * .985, x0 + side * .0155), (dr, x0 + side * .0145)], 64)
        if (n[:, 0] * side).sum() < 0:
            n, t = -n, t[:, ::-1]
        p.add("disc", v, n, t, np.stack([v[:, 1], v[:, 2]], 1) / dr)
    v, n, t, uv = lathe([(dr, x0 + .0145), (dr, x0 - .0145)], 64)
    if (n[:, 1] * v[:, 1]).sum() < 0:
        n, t = -n, t[:, ::-1]
    p.add("rim_inner", v, n, t, uv, np.full(len(v), .5))
    v, n, t, uv = lathe([(0, x0 + .040), (dr * .40, x0 + .040), (dr * .43, x0 + .036), (dr * .46, x0 + .010), (dr * .56, x0 + .008), (dr * .57, x0)], 40)
    if (n[:, 0]).sum() < 0:
        n, t = -n, t[:, ::-1]
    p.add("rim_inner", v, n, t, uv, np.full(len(v), .7))
    pieces.append(p)
    p = Piece("caliper")
    big = W.get("caliper", 1.0)
    def f(x, y, z):
        r, a = np.sqrt(y * y + z * z), np.arctan2(z, -y)
        d = smax(np.abs(x - x0) - .046 * big, smax(np.abs(r - dr * .87) - dr * .165, r * (np.abs(a) - .52 * big), .02), .014)
        for q in (-.30, 0, .30):
            d = smin(d, np.sqrt((r - dr * .85) ** 2 + (r * (a - q * big)) ** 2 + (x - x0 - .030) ** 2) - .025, .012)
        return smax(d, -smax(np.abs(x - x0) - .019, r - dr * 1.01, .004), .004)
    m = mesh(f, (x0 - .08, -dr * 1.12, -dr * .75), (x0 + .08, -dr * .3, dr * .75), .007)
    m.simplify(None, SMALL, .05, 15.0, .10)
    n = unit(gradient(f, m.v))
    p.add("caliper", m.v, n, m.t, np.stack([m.v[:, 2], m.v[:, 1]], 1), shade(f, m.v, n, (.01, .03), .4))
    pieces.append(p)


def light_rim(style, most=620):
    """The outside of a rim for traffic: the real design, thinned out until it has few enough triangles."""
    f, o = rim_field(style), STYLES[style]
    for tol, bend in ((.0015, 34.0), (.0022, 42.0), (.0032, 52.0), (.0045, 65.0), (.0065, 80.0), (.009, 100.0)):
        m = mesh(f, (o.get("low", -.015), -RR - .012, -RR - .012), (HW + .012, RR + .012, RR + .012), .0070, relax=2)
        m.simplify(None, tol, .30, bend, 9.0, times=60)
        n = unit(gradient(f, m.v, .003))
        t = m.t[n[m.t].mean(1)[:, 0] > .22] # its face alone, in front of the dark
        if len(t) <= most:
            break
    return m.v, n, t, shade(f, m.v, n, (.006, .02, .05), .3)


def turned_rim(style, seg=28):
    """The outside of a rim that is one plate with holes, for traffic: turned on a lathe, the holes laid on as dark
    patches. As many corners as the tyre has, or the two would cut through each other. Returns (material, points, normals, triangles) for each part."""
    o = STYLES[style]
    face = lambda r: np.interp(r, *zip(*o["face"]))
    edge = RR - .010
    prof = [(r, x) for r, x in o["face"] if r < edge - .008] + [(edge, face(edge)), (edge + .001, HW - .012), (RR - .003, HW), (RR + .004, HW - .012)]
    parts = []
    def add(mat, prof):
        v, n, t, _ = lathe(prof[::-1], seg)
        if n[:, 0].sum() < 0:
            n, t = -n, t[:, ::-1]
        parts.append((mat, v, n, t))
    if "dome" in o:
        rad, tall, dome, mat = o["dome"]
        top = o["hub_x"] + tall
        add(mat, [(0, top), (rad * .45, top - dome * .10), (rad * .80, top - dome * .40), (rad, top - dome), (rad, face(rad) - .004)])
        prof = [(rad, face(rad))] + [q for q in prof if q[0] > rad + .004]
    add("rim", prof)
    q = (np.arange(8) + .5) * np.pi / 4
    fan = A([[0, i + 1, i] for i in range(1, 7)])
    for h in o["holes"]:
        w, l = (h.get("wide", 0) + h["size"]) * 1.04, (h.get("long", 0) + h["size"]) * 1.04
        y, z = np.clip(np.cos(q) * 1.3, -1, 1) * w, h["r"] + np.clip(np.sin(q) * 1.3, -1, 1) * l
        for k in range(h["n"]):
            a = 2 * np.pi * k / h["n"] - h.get("at", 0)
            v = np.stack([face(np.hypot(y, z)) + .003, y * np.cos(a) + z * np.sin(a), z * np.cos(a) - y * np.sin(a)], 1)
            t = fan if np.cross(v[2] - v[0], v[1] - v[0])[0] > 0 else fan[:, ::-1]
            parts.append(("gap", v, np.tile([1.0, 0, 0], (8, 1)), t))
    if o.get("bolts", 5) >= 8:
        for k in range(o["bolts"]):
            a, br = 2 * np.pi * (k + .5) / o["bolts"], o["bolt_r"]
            c, s = np.cos(a), np.sin(a)
            e = A([[0, c, -s], [0, s, c]]) * .012
            m = A([face(br), br * s, br * c])
            v = np.stack([m + e[0], m + e[1], m - e[0], m - e[1], m + [.016 * o.get("nut", 1.0), 0, 0]])
            t = A([[i, (i + 1) % 4, 4] for i in range(4)])
            if np.cross(v[1] - v[0], v[4] - v[0])[0] < 0:
                t = t[:, ::-1]
            parts.append(("rim", v, unit(v - m + [.004, 0, 0]), t))
    return parts


def build_light_wheel(S, D, pieces):
    R, h = S["wheel_radius"], S["wheel_width"] / 2
    look = S["look"]
    Rr = R - look.get("sidewall", D.get("wheel", {}).get("sidewall", .095))
    seg = 28
    v, n, t, uv = lathe([(R - .03, -h), (R, -h * .80), (R, h * .80), (R - .022, h * .97), (Rr + (R - Rr) * .5, h * 1.02), (Rr - .006, h * .86)], seg)
    if (n[:, 1] * v[:, 1] + n[:, 2] * v[:, 2]).sum() < 0:
        n, t = -n, t[:, ::-1]
    bv, bn, bt, buv = lathe([(0, -h * .1), (Rr - .012, -h * .1), (Rr - .004, h * .86)][::-1], seg) # dark behind the spokes
    if bn[:, 0].sum() < 0:
        bn, bt = -bn, bt[:, ::-1]
    iv, i_n, it, iuv = lathe([(0, -h * .7), (R - .03, -h)], seg) # the side towards the vehicle, seen under tall ones
    if i_n[:, 0].sum() > 0:
        i_n, it = -i_n, it[:, ::-1]
    grow = A([h / HW * .97, Rr / RR, Rr / RR])
    duals = any(x.get("dual") for x in S.get("axles", []))
    for name, style, offs in [("lod_tyre", look["rim"], [0.0])] + ([("lod_tyre_dual", look.get("rim_rear", look["rim"]), [h * 1.12, -h * 1.12])] if duals else []):
        p = Piece(name)
        for off in offs:
            p.add("tyre", v + [off, 0, 0], n, t, uv)
        p.add("gap", bv + [offs[0], 0, 0], bn, bt, buv, np.full(len(bv), .6))
        p.add("gap", iv + [offs[-1], 0, 0], i_n, it, iuv, np.full(len(iv), .8))
        style = style.removeprefix("rim_")
        if "disc" in STYLES[style]:
            for mat, rv, rn, rt in turned_rim(style):
                p.add(mat, rv * grow + [offs[0], 0, 0], unit(rn / grow), rt)
        else:
            rv, rn, rt, ao = light_rim(style)
            p.add("rim", rv * grow + [offs[0], 0, 0], unit(rn / grow), rt, None, ao)
        p.join({"gap": "tyre"})
        pieces.append(p)
