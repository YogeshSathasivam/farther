"""The four trailers a lorry can pull: box, flatbed with four loads, tanker, container.

    tools/art/build_vehicles.sh trailers [--out=folder]

Sizes are those of game/vehicle/trailer_specs.gd (by way of specs.json). Here y is forward from the middle of
the trailer and z up from the road. Each file has "body", the legs that wind up, its loads and the lamps; the
wheels are in "running". Each also gets a light copy for traffic."""
import os
from surf import *
from parts import quad, tube
import chassis as ch
import wheels

IRON = "frame"


def grid(P, mat, a, b, n, flip=False):
    """A sheet between two lines of points, shaded flat along each strip."""
    a, b = A(a, float), A(b, float)
    m = len(a)
    v = np.stack([a[:-1], a[1:], b[1:], b[:-1]], 1).reshape(-1, 3)
    f = unit(np.cross(a[1:] - a[:-1], b[:-1] - a[:-1])) * (-1 if flip else 1)
    k = np.arange(m - 1) * 4
    t = np.vstack([np.stack([k, k + 1, k + 2], 1), np.stack([k, k + 2, k + 3], 1)])
    P.add(mat, v, np.repeat(f, 4, 0), t[:, ::-1] if flip else t, None, np.full(len(v), 1.0))


def rows(P, mat, y0, y1, x, z0, z1, w=.04):
    brick(P, mat, (x - w, y0, z0), (x + w, y1, z1), .004)


def wheels_of(S):
    return [-z for z in S["axles"]]


def running(P, S, light):
    """Frame, axles, mudguards, guards against running under, rear bar with its lamps."""
    H, deck = S["length"] / 2, S["deck"]
    ax, R = wheels_of(S), S["wheel_radius"]
    pin, leg = -S["pin"][2], -S["legs"]
    for s in (1, -1):  # two deep beams that thin out over the lorry
        if light:
            brick(P, IRON, (s * .40, -H + .05, deck - .36), (s * .56, leg + .5, deck - .03), .01)
            brick(P, IRON, (s * .40, leg + .5, deck - .12), (s * .56, H - .05, deck - .03), .01)
            continue
        brick(P, IRON, (s * .47, -H + .05, deck - .36), (s * .482, leg + .55, deck - .03), .003)
        for z in (deck - .372, deck - .042):
            brick(P, IRON, (s * .405, -H + .05, z), (s * .545, leg + .55, z + .012), .003)
        brick(P, IRON, (s * .47, leg + .55, deck - .10), (s * .482, H - .05, deck - .03), .003)
        poly = fillet([(leg + .54, deck - .372, .01), (leg + 1.05, deck - .105, .10), (leg + 1.05, deck - .03, .01), (leg + .54, deck - .03, .01)])
        f = lambda X, Y, Z: smax(np.abs(X - s * .476) - .006, outline_distance(poly, Y, Z), .003)
        solid(P, IRON, f, (s * .476 - .03, leg + .5, deck - .40), (s * .476 + .03, leg + 1.1, deck), .02, relax=0)
        brick(P, IRON, (s * .405, leg + 1.0, deck - .112), (s * .545, H - .05, deck - .10), .003)
    if not light:
        for y in np.arange(-H + .35, leg + .3, .85):
            brick(P, IRON, (-.47, y - .03, deck - .20), (.47, y + .03, deck - .06), .003)
        brick(P, "grease", (-.62, pin - .75, deck - .062), (.62, pin + .75, deck - .050), .004)  # the plate and the pin it hangs on
        v, n, t, uv = lathe([(0, -.14), (.044, -.14), (.044, -.10), (.026, -.096), (.026, -.045), (.040, -.04), (.040, 0)], 20, "z")
        if (n[:, :2] * v[:, :2]).sum() < 0:
            n = -n
        P.add("metal", v + [0, pin, deck - .062], n, np.vstack([t, t[:, ::-1]]), uv)
    # Axles, springs, mudguards.
    for y in ax:
        if not light:
            tube(P, IRON, [(-.86, y, R), (0, y, R), (.86, y, R)], .074, 16)
            for s in (1, -1):
                brick(P, IRON, (s * .43, y - .32, R + .02), (s * .52, y + .50, R + .10), .01)
                brick(P, IRON, (s * .42, y + .42, R + .04), (s * .53, y + .56, deck - .36), .01)
                ch.bellows(P, s * .475, y - .28, R + .10, deck - .37, .13)
                tube(P, "metal_dark", [(s * .56, y + .02, R + .06), (s * .56, y + .22, deck - .25)], .028, 8)
                ch.drum(P, "metal_dark", (s * .60, y + .16, R + .02), (s * .60, y + .36, R + .02), .075, 16)
        for s in (1, -1):
            if light:
                ch.guard(P, "trim", s * .80, s * 1.24, y, R, R + .10, 25, 155, light=True)
            else:
                ch.guard(P, "trim", s * .80, s * 1.245, y, R, R + .115, 22, 158, lip=.022)
    # Guards along the sides, and a ledge for the marker lamps.
    a, b = max(ax) + .72, leg - .30
    for s in (1, -1):
        for z in (.56, .86):
            brick(P, "galvanised", (s * 1.215, a, z - .055), (s * 1.24, b, z + .055), .01)
        if light:
            continue
        for y in np.linspace(a + .15, b - .15, 4):
            brick(P, IRON, (s * 1.16, y - .03, .52), (s * 1.215, y + .03, deck - .10), .006)
            brick(P, IRON, (s * .54, y - .03, deck - .16), (s * 1.215, y + .03, deck - .10), .006)
        on_bars = S.get("id") == "tanker"  # nothing runs along a tanker's edge but its side guards
        for y in np.linspace(a + .2, b - .2, 4) if on_bars else np.linspace(-H + .5, H - .6, 7):
            c = A([s * 1.246, y, .86] if on_bars else [s * 1.262, y, deck - .075])
            f = lambda X, Y, Z: box(X, Y, Z, c, (.012, .05, .018), .007)
            solid(P, "marker", f, c - [.03, .07, .035], c + [.03, .07, .035], .011, relax=0)
    # Behind: the bar, the lamps, flaps, plate.
    brick(P, "galvanised" if not light else "frame", (-1.20, -H + .06, .44), (1.20, -H + .14, .56), .015)
    for s in (1, -1):
        brick(P, IRON, (s * .44, -H + .06, .50), (s * .52, -H + .14, deck - .30), .008)
    brick(P, IRON, (-1.25, -H + .01, deck - .30), (1.25, -H + .06, deck - .04), .01)
    ch.lamp_board(P, -H - .005, deck - .17, .68, 1.24, light)
    if light:
        return
    for s in (1, -1):
        ch.flap(P, s * .82, s * 1.24, min(ax) - R - .22, .16, .80)
        brick(P, "tape_red", (s * .80, -H - .010, .47), (s * 1.18, -H + .062, .53), .002)
        v, n, t, uv = lathe([(0, .012), (.040, .012), (.046, 0)], 20, "y")
        P.add("tape_red", v * [1, -1, 1] + [s * .60, -H - .002, deck - .17], n * [1, -1, 1], np.vstack([t, t[:, ::-1]]), uv)
    quad(P, "plate", (0, -H - .004, deck - .17), (.26, 0, 0), (0, 0, .056))
    brick(P, "trim", (-.275, -H + .0, deck - .235), (.275, -H + .02, deck - .105), .004)
    # Air tanks, a box for the straps, the spare wheel's cradle, chocks.
    ch.air_tanks(P, 0, leg - .75, deck - .58, 2, .13, .72)
    yb = leg - 1.2
    f = lambda X, Y, Z: box(X, Y, Z, (.92, yb - .35, .80), (.22, .42, .26), .03)
    solid(P, "trim", f, (.66, yb - .82, .5), (1.18, yb + .12, 1.1), .04, relax=1)
    brick(P, IRON, (-.60, H - .07, deck - .18), (.60, H - .012, deck - .03), .008)
    for s in (-1, 1):  # couplings for the air lines at the very front
        q = s * .17
        brick(P, "hose_red" if s < 0 else "hose_yellow", (q - .03, H - .035, deck - .10), (q + .03, H + .012, deck - .045), .006)
    brick(P, "hose_black", (-.03, H - .03, deck - .11), (.03, H + .01, deck - .05), .006)


def legs(pieces, S, light):
    """The sleeves stay; the inner legs wind up into them."""
    y, deck = -S["legs"], S["deck"]
    if light:
        for s in (1, -1):
            brick(pieces[0], IRON, (s * .74, y - .07, .42), (s * .88, y + .07, deck - .05), .01)
        return
    P = pieces[0]
    for s in (1, -1):
        brick(P, IRON, (s * .735, y - .075, .50), (s * .885, y + .075, deck - .06), .012)
        brick(P, IRON, (s * .50, y - .03, deck - .30), (s * .735, y + .03, deck - .10), .006)
        tube(P, IRON, [(s * .74, y, .62), (s * .50, y - .55, deck - .30)], .022, 8)
    tube(P, "metal_dark", [(-.74, y, .92), (.74, y, .92)], .020, 8)
    tube(P, "metal", [(.885, y, .92), (.96, y, .92), (.97, y - .02, .92), (.97, y - .20, .80), (.985, y - .21, .79), (1.06, y - .21, .79)], .011, 8)
    L = Piece("legs")
    for s in (1, -1):
        brick(L, "metal_dark", (s * .755, y - .055, .03), (s * .865, y + .055, .92), .008)
        brick(L, IRON, (s * .70, y - .13, .0), (s * .92, y + .13, .035), .010)
    pieces.append(L)


def van_sides(P, S, z0, z1, light):
    """Smooth sides with aluminium edges, and a sweep of the second colour."""
    H, W = S["length"] / 2, S["width"] / 2
    brick(P, "paint", (-W + .012, -H + .04, z0), (W - .012, H - .012, z1 - .012), .004)
    line = lambda y: np.interp(y, [-H, -H * .55, 0, H * .6, H], [z1 - .15, z1 - .75, z0 + .85, z0 + .42, z0 + .35])
    y = np.linspace(-H + .10, H - .10, 5 if light else 34)
    for s in (1, -1):
        x = s * (W - .0105)
        lo = np.stack([y * 0 + x, y, y * 0 + z0 + .10], 1)
        hi = np.stack([y * 0 + x, y, line(y)], 1)
        grid(P, "paint_stripe", lo, hi, None, s < 0)
        if light:
            continue
        a = np.stack([y * 0 + x * 1.0004, y, line(y) + .06], 1)
        grid(P, "paint_stripe", a, a + [0, 0, .05], None, s < 0)
        for z, h in ((z0, .10), (z1 - .09, .09)):  # rails along the bottom and the top
            brick(P, "galvanised", (s * (W - .035), -H, z), (s * W, H, z + h), .006)
        for q in (H - .05, -H + .0):
            brick(P, "galvanised", (s * (W - .06), q, z0), (s * W, q + .05, z1), .008)
        for q in np.arange(-H + 1.36, H - .5, 1.36):  # rivets and joints between the panels
            brick(P, "gap", (s * (W - .0125), q - .0015, z0 + .10), (s * (W - .0095), q + .0015, z1 - .09), .0005)
        ch.tape(P, "tape_white", (s * (W + .0005), H - .1, z0 + .05), (s * (W + .0005), -H + .1, z0 + .05), .05, (s, 0, 0), .60, .30)
    if not light:
        brick(P, "galvanised", (-W, H - .05, z1 - .06), (W, H, z1), .010)
        brick(P, "galvanised", (-W, H - .05, z0), (W, H, z0 + .12), .010)


def barn_doors(P, S, z0, z1, light, mat="paint", W=None, H=None):
    """Two doors at the back with hinges and locking bars."""
    H, W = H or S["length"] / 2, W or S["width"] / 2
    y = -H
    if light:
        brick(P, "gap", (-.006, y - .003, z0 + .08), (.006, y + .03, z1 - .10), .001)
        brick(P, "galvanised", (-W, y - .002, z1 - .10), (W, y + .05, z1), .004)
        for x in (.45, -.45):
            brick(P, "galvanised", (x - .02, y - .03, z0 + .06), (x + .02, y + .01, z1 - .12), .004)
        return
    frame = "galvanised" if mat == "paint" else mat
    brick(P, frame, (-W, y, z1 - .13), (W, y + .06, z1), .010)
    brick(P, frame, (-W, y, z0 - .02), (W, y + .06, z0 + .08), .010)
    for s in (1, -1):
        brick(P, frame, (s * (W - .07), y, z0), (s * W, y + .06, z1), .010)
        brick(P, mat, (s * .004, y + .004, z0 + .088), (s * (W - .078), y + .05, z1 - .138), .006)
        tube(P, "seal", [(s * .012, y + .003, z0 + .10), (s * (W - .085), y + .003, z0 + .10), (s * (W - .085), y + .003, z1 - .15), (s * .012, y + .003, z1 - .15), (s * .012, y + .003, z0 + .10)], .008, 6)
        for z in np.linspace(z0 + .35, z1 - .45, 4):
            brick(P, "galvanised", (s * (W - .30), y - .016, z - .035), (s * (W + .002), y + .006, z + .035), .006)
            tube(P, "metal", [(s * (W - .035), y - .014, z - .06), (s * (W - .035), y - .014, z + .06)], .015, 8)
        for x in ((.24, .62) if mat == "paint" else (.24, .72)):
            tube(P, "galvanised", [(s * x, y - .030, z0 + .0), (s * x, y - .030, (z0 + z1) / 2), (s * x, y - .030, z1 - .02)], .0165, 10)
            for z in (z0 + .03, z1 - .06):
                brick(P, "metal_dark", (s * x - .05, y - .045, z - .03), (s * x + .05, y + .003, z + .03), .006)
            for z in np.linspace(z0 + .5, z1 - .6, 3):
                brick(P, "metal_dark", (s * x - .035, y - .040, z - .02), (s * x + .035, y + .006, z + .02), .005)
            zh = z0 + (.62 if x < .5 else .50)
            brick(P, "galvanised", (s * x, y - .055, zh - .018), (s * (x + .36), y - .042, zh + .018), .005)
            brick(P, "metal_dark", (s * (x + .28), y - .052, zh - .045), (s * (x + .34), y + .006, zh + .045), .006)


def box_body(pieces, S, light):
    P = pieces[0]
    z0, z1 = S["deck"] - .03, S["height"]
    van_sides(P, S, z0, z1, light)
    barn_doors(P, S, z0, z1, light)
    H, W = S["length"] / 2, S["width"] / 2
    if light:
        return
    for s in (1, -1):
        ch.tape(P, "tape_red", (s * (W - .035), -H - .0005, z0 + .15), (s * (W - .035), -H - .0005, z1 - .20), .05, (0, -1, 0), .30, .02)
        for y, mat in ((H - .02, "drl"), ):  # position lamps on the front corners
            brick(P, mat, (s * (W - .12), H - .004, z1 - .17), (s * (W - .05), H + .012, z1 - .14), .004)
        brick(P, "marker", (s * (W - .16), -H - .012, z1 - .085), (s * (W - .06), -H + .01, z1 - .050), .004)
    ch.tape(P, "tape_red", (-W + .1, -H - .0008, z0 + .03), (W - .1, -H - .0008, z0 + .03), .05, (0, -1, 0), .30, .02)
    brick(P, "in_black", (-.28, H - .004, z0 + .25), (.28, H + .02, z0 + .62), .008)  # where papers are kept
    # Rubber buffers and a folding step.
    for s in (1, -1):
        brick(P, "hose_black", (s * .92, -H - .10, z0 - .06), (s * 1.12, -H + .02, z0 + .10), .015)


def strap(P, y, pts, mat="hose_yellow", w=.025):
    """A webbing strap over a load at y, along points (x, z)."""
    p = A([(x, y, z) for x, z in pts], float)
    d = np.diff(p, axis=0)
    for k in range(len(d)):
        n = unit(np.cross([0, 1.0, 0], d[k])[None])[0]
        n = n if n @ (p[k] - A([0, y, 1.5])) > 0 else -n
        a, b = p[k] + n * .004, p[k + 1] + n * .004
        v = np.stack([a - [0, w, 0], b - [0, w, 0], b + [0, w, 0], a + [0, w, 0]])
        t = A([[0, 1, 2], [0, 2, 3]])
        if np.cross(v[1] - v[0], v[2] - v[0]) @ n < 0:
            t = t[:, ::-1]
        P.add(mat, v, np.tile(n, (4, 1)), t)


def flatbed_body(pieces, S, light):
    P = pieces[0]
    H, W, deck = S["length"] / 2, S["width"] / 2, S["deck"]
    top = S["height"]
    rng = np.random.default_rng(4)
    if light:
        brick(P, "worktop", (-W + .04, -H, deck - .02), (W - .04, H, deck + .06), .004)
    else:
        n = 14
        for k in range(n):  # long planks, no two quite level
            x0 = -W + .05 + (2 * W - .10) * k / n
            x1 = -W + .05 + (2 * W - .10) * (k + 1) / n
            brick(P, "worktop", (x0 + .003, -H + .04, deck + .02), (x1 - .003, H - .08, deck + .058 + rng.random() * .004), .003, .8 + .2 * rng.random())
        for y in np.arange(-H + .3, H - .2, .45):
            brick(P, IRON, (-W + .03, y - .025, deck - .06), (W - .03, y + .025, deck + .02), .003)
    for s in (1, -1):
        brick(P, "paint", (s * (W - .055), -H, deck - .10), (s * W, H, deck + .066), .008)
        if light:
            continue
        ch.tape(P, "tape_white", (s * (W + .0006), H - .1, deck + .02), (s * (W + .0006), -H + .1, deck + .02), .05, (s, 0, 0), .60, .30)
        for y in np.arange(-H + .5, H - .4, .85):  # rings to tie to, sunk in the edge
            tube(P, "metal", [(s * (W + .004), y - .05, deck - .045), (s * (W + .016), y - .045, deck - .09), (s * (W + .016), y + .045, deck - .09), (s * (W + .004), y + .05, deck - .045)], .007, 6)
        for y in np.arange(-H + .9, H - .6, 1.7):  # stakes
            pass
    brick(P, "paint", (-W, -H - .0, deck - .10), (W, -H + .05, deck + .066), .008)
    # The headboard: a frame with ribbed steel in it.
    brick(P, "paint", (-W, H - .07, deck), (W, H, deck + .10), .01)
    brick(P, "paint", (-W, H - .07, top - .08), (W, H, top), .01)
    for x in ((-W + .04, W - .04) if light else (-W + .04, -.62, 0, .62, W - .04)):
        brick(P, "paint", (x - .04, H - .07, deck), (x + .04, H, top), .01)
    if light:
        brick(P, "galvanised", (-W + .05, H - .045, deck + .05), (W - .05, H - .03, top - .05), .002)
        return
    m = 96
    x = np.linspace(-W + .05, W - .05, m)
    y = H - .038 + .016 * np.clip(np.sin(np.arange(m) * np.pi / 3.0) * 1.6, -1, 1)
    a = np.stack([x, y, x * 0 + deck + .08], 1)
    for f in (True, False):
        grid(P, "galvanised", a, a + [0, 0, top - deck - .15], None, f)


def end_grain(P, mat, x, z, y, w, h, s, ao=.9):
    quad(P, mat, (x, y, z), (w * s, 0, 0), (0, 0, h), True)


def load_timber(S, light):
    P = Piece("load_timber")
    deck = S["deck"] + .065
    rng = np.random.default_rng(7)
    for j, y in enumerate((3.35, -2.55)):
        L = 2.72
        for s in (-1, 1):
            for k in range(2):
                z0 = deck + .08 + k * .93
                x0, x1 = (s * .035, s * 1.145)
                lo, hi = min(x0, x1), max(x0, x1)
                if light:
                    brick(P, "timber", (lo, y - L, z0), (hi, y + L, z0 + .80), .005)
                    continue
                for q in (-2.0, -.7, .7, 2.0):
                    brick(P, "timber", (lo, y + q - .045, z0 - .08), (hi, y + q + .045, z0 - .002), .003, .7)
                nx, nz = 6, 9
                for a in range(nx):
                    for b in range(nz):
                        if 0 < a < nx - 1 and 0 < b < nz - 1:  # nobody sees the middle of the stack, only its ends
                            d = rng.random() * .05
                            cx, cz = lo + (hi - lo) * (a + .5) / nx, z0 + .80 * (b + .5) / nz
                            for e in (1, -1):
                                quad(P, "timber", (cx, y + e * (L - d), cz), (-e * (hi - lo) / nx * .485, 0, 0), (0, 0, .80 / nz * .475))
                            continue
                        d0, d1 = rng.random(2) * .06
                        brick(P, "timber", (lo + (hi - lo) * a / nx + .003, y - L + d0, z0 + .80 * b / nz + .0015), (lo + (hi - lo) * (a + 1) / nx - .003, y + L - d1, z0 + .80 * (b + 1) / nz - .0015), .003, .75 + .25 * rng.random())
                for q in (-1.7, 0, 1.7):  # bands of steel tape round each bundle
                    for u, v_ in (((lo - .002, z0), (lo - .002, z0 + .80)), ((lo, z0 + .802), (hi, z0 + .802)), ((hi + .002, z0 + .80), (hi + .002, z0))):
                        strap(P, y + q, [u, v_], "metal", .010)
    if not light:
        zt = deck + .08 + .93 + .81
        for y in (5.3, 3.4, 1.5, -.8, -2.6, -4.5):
            strap(P, y, [(-1.26, deck - .06), (-1.155, zt - .03), (-1.12, zt + .004), (1.12, zt + .004), (1.155, zt - .03), (1.26, deck - .06)])
    return P


def load_pipes(S, light):
    P = Piece("load_pipes")
    deck = S["deck"] + .065
    r = .40
    at = [(-.81, 0), (0, 0), (.81, 0), (-.405, .702), (.405, .702)]
    for y0, L in ((-6.2, 5.9), (.05, 5.9)):
        for x, z in at:
            c = A([x, y0, deck + .10 + r + z])
            prof = [(r, 0), (r, L), (r - .035, L), (r - .035, 0)]
            n = 12 if light else 36
            for (ra, ya), (rb, yb), out in ((prof[0], prof[1], 1), (prof[3], prof[2], -1)):
                q = np.linspace(0, 2 * np.pi, n + 1)
                ring = np.stack([np.cos(q), q * 0, np.sin(q)], 1)
                v = np.vstack([ring * ra + [0, ya, 0], ring * rb + [0, yb, 0]]) + c
                nn = np.vstack([ring, ring]) * out
                i = np.arange(n)
                t = np.vstack([np.stack([i, i + n + 1, i + 1], 1), np.stack([i + 1, i + n + 1, i + n + 2], 1)])
                fn = np.cross(v[t[0, 1]] - v[t[0, 0]], v[t[0, 2]] - v[t[0, 0]])
                if fn @ nn[0] < 0:
                    t = t[:, ::-1]
                P.add("pipe" if out > 0 else "gap", v, nn, t, None, np.full(len(v), 1.0 if out > 0 else .5))
            for e, y in ((-1, y0), (1, y0 + L)):
                v, nn, t, uv = lathe([(r - .035, 0), (r, 0)], n, "y")
                P.add("steel", v + c * [1, 0, 1] + [0, y, 0], np.tile([0, e, 0.0], (len(v), 1)), np.vstack([t, t[:, ::-1]]), uv)
        if light:
            continue
        for q in (.9, 2.95, 5.0):
            brick(P, "timber", (-1.2, y0 + q - .05, deck), (1.2, y0 + q + .05, deck + .098), .004, .8)
            for s in (1, -1):
                f = lambda X, Y, Z: np.maximum(np.abs(Y - y0 - q) - .05, np.maximum(deck + .098 - Z, (Z - deck - .098) + (s * X - 1.02) * -1.0 - .13 + 0 * X))
                brick(P, "timber", (s * 1.17, y0 + q - .05, deck + .098), (s * 1.24, y0 + q + .05, deck + .26), .006, .8)
    if not light:
        k = np.radians(np.linspace(150, 90, 5))
        left = [(-.405 + r * np.cos(a), deck + .10 + r + .702 + r * np.sin(a)) for a in k]
        for y in (-5.7, -3.3, -.9, .6, 3.0, 5.3):
            strap(P, y, [(-1.26, deck - .06), (-1.215, deck + .10 + r)] + left + [(-x, z) for x, z in left[::-1]] + [(1.215, deck + .10 + r), (1.26, deck - .06)])
    return P


def load_bales(S, light):
    P = Piece("load_bales")
    deck = S["deck"] + .065
    rng = np.random.default_rng(3)
    made = []
    for k in range(1 if light else 4):
        a = rng.random(6) * 9
        T = Piece("bale")
        if light:
            brick(T, "straw", (-.60, -.74, .01), (.60, .74, .87), .05)
        else:
            half, mid = A([.598, .745, .432]), A([0, 0, .44])
            for ax in range(3):  # six pressed faces, uneven and round at the edges
                for way in (1, -1):
                    m = 12
                    q = np.linspace(-1, 1, m)
                    u, w = np.meshgrid(q, q, indexing="ij")
                    c = np.empty((m, m, 3))
                    c[..., ax] = way
                    c[..., (ax + 1) % 3], c[..., (ax + 2) % 3] = u, w
                    v = c * half
                    edge = np.clip((1 - np.maximum(np.abs(u), np.abs(w))) / .3, 0, 1)
                    lump = .016 * np.sin(v[..., 0] * 17 + a[0]) * np.sin(v[..., 1] * 15 + a[1]) + .012 * np.sin(v[..., 2] * 24 + v[..., 0] * 9 + v[..., 1] * 7 + a[2 + ax])
                    v[..., ax] += way * (lump - .010) * edge
                    for o in ((ax + 1) % 3, (ax + 2) % 3):
                        v[..., ax] -= way * .035 * np.clip((np.abs(c[..., o]) - .86) / .14, 0, 1) ** 2
                    n = np.cross(np.gradient(v, axis=0), np.gradient(v, axis=1)) * way
                    n = unit(n.reshape(-1, 3)) * .8 + unit(c.reshape(-1, 3)) * .2 * edge.reshape(-1, 1)
                    idx = np.arange(m * m).reshape(m, m)
                    p0, p1, p2, p3 = idx[:-1, :-1].ravel(), idx[1:, :-1].ravel(), idx[1:, 1:].ravel(), idx[:-1, 1:].ravel()
                    t = np.concatenate([np.stack([p0, p1, p2], 1), np.stack([p0, p2, p3], 1)])
                    if way < 0:
                        t = t[:, ::-1]
                    ao = .55 + .45 * edge.reshape(-1)
                    T.add("straw", v.reshape(-1, 3) + mid, unit(n), t, None, ao)
            for q in (-.42, -.14, .14, .42):
                for lo, hi in (((q, -.745, .02), (q, -.745, .86)), ((q, -.72, .872), (q, .72, .872)), ((q, .745, .86), (q, .745, .02))):
                    tube(T, "hose_yellow", [lo, hi], .004, 4)
        made.append(T)
    i = 0
    for y in np.arange(-5.95, 6.0, 1.52):
        for s in (-1, 1):
            for h in range(2 if abs(y - .1) < 5.6 else 1):
                T = made[i % len(made)]
                i += 1
                for m, items in T.parts.items():
                    for v, n, uv, ao, t in items:
                        flip = A([-1, -1, 1]) if (i // 4) % 2 else A([1, 1, 1])
                        P.parts.setdefault(m, []).append((v * flip + [s * .605, y, deck + h * .87], n * flip, uv, ao, t))
    if not light:
        zt = deck + 1.75
        for y in np.arange(-5.2, 5.4, 1.52):
            strap(P, y, [(-1.27, deck - .06), (-1.225, zt - .06), (-1.17, zt + .006), (1.17, zt + .006), (1.225, zt - .06), (1.27, deck - .06)])
    return P


def load_machine(S, light):
    """A tracked digger, folded up for the road."""
    P = Piece("load_machine")
    deck = S["deck"] + .065
    y0 = -.6
    yel, dark = "machine", "metal_dark"
    for s in (1, -1):  # tracks
        c = A([s * .92, y0, deck + .40])
        if light:
            brick(P, "hose_black", c - [.24, 1.75, .40], c + [.24, 1.75, .38], .2)
            continue
        f = lambda X, Y, Z: smax(np.abs(X - c[0]) - .235, np.sqrt(np.maximum(np.abs(Y - c[1]) - 1.38, 0) ** 2 + (Z - c[2]) ** 2) - .375, .02)
        solid(P, "hose_black", f, c - [.30, 1.85, .45], c + [.30, 1.85, .45], .05, relax=1)
        n = 46
        per = 2 * np.pi * .39 + 4 * 1.38
        for k in range(n):  # grousers
            u = per * k / n
            if u < 2.76: p, q = A([1.38 - u, .385]), 0.0
            elif u < 2.76 + np.pi * .39:
                a = (u - 2.76) / .39; p, q = A([-1.38 - .385 * np.sin(a), .385 * np.cos(a)]), a
            elif u < 5.52 + np.pi * .39: p, q = A([-1.38 + (u - 2.76 - np.pi * .39), -.385]), 0.0
            else:
                a = (u - 5.52 - np.pi * .39) / .39; p, q = A([1.38 + .385 * np.sin(a), -.385 * np.cos(a)]), a
            brick(P, "hose_black", (c[0] - .245, c[1] + p[0] - .022, c[2] + p[1] - .022), (c[0] + .245, c[1] + p[0] + .022, c[2] + p[1] + .022), .005)
        for y in np.linspace(-1.38, 1.38, 7):
            r = .26 if abs(y) > 1.3 else .10
            ch.drum(P, yel if r > .2 else dark, (c[0] - .20 * 0 + s * .10, c[1] + y, c[2] - (0 if r > .2 else .22)), (c[0] + s * .245, c[1] + y, c[2] - (0 if r > .2 else .22)), r, 20, .1)
    brick(P, dark, (-.75, y0 - .8, deck + .28), (.75, y0 + .8, deck + .62), .05)
    z0 = deck + .82
    if light:
        brick(P, yel, (-1.15, y0 - 1.9, z0), (1.15, y0 + .9, z0 + .85), .06)
        brick(P, "gloss_black", (-1.12, y0 - .15, z0 + .3), (-.25, y0 + 1.05, z0 + 1.45), .06)
        brick(P, yel, (-.05, y0 + .4, z0 + .3), (.35, y0 + 3.6, z0 + 1.2), .05)
        brick(P, yel, (-.05, y0 + 3.2, deck + .4), (.35, y0 + 3.7, z0 + 1.1), .05)
        return P
    ch.drum(P, dark, (0, y0 - .55, deck + .62), (0, y0 + .55, deck + .62), .20, 20)
    house = lambda X, Y, Z: smax(smax(box(X, Y, Z, (0, y0 - .55, z0 + .42), (1.17, 1.42, .42), .09), np.sqrt(X * X * .6 + (Y - y0 - .2) ** 2) - 2.12, .05), Z - z0 - .86 + .12 * np.maximum(Y - y0 - .2, 0), .05)
    solid(P, yel, house, (-1.25, y0 - 2.05, z0 - .05), (1.25, y0 + .95, z0 + .95), .045, relax=1)
    weight = lambda X, Y, Z: smax(box(X, Y, Z, (0, y0 - 1.75, z0 + .36), (1.18, .30, .40), .10), np.sqrt(X * X * .5 + (Y - y0 - .2) ** 2) - 2.16, .08)
    solid(P, dark, weight, (-1.25, y0 - 2.2, z0 - .1), (1.25, y0 - 1.4, z0 + .85), .045, relax=1)
    cab = lambda X, Y, Z: smax(box(X, Y, Z, (-.70, y0 + .36, z0 + .86), (.44, .66, .82), .12), Y - y0 - 1.05 + .25 * np.maximum(Z - z0 - .9, 0), .08)
    s_ = mesh(cab, (-1.2, y0 - .4, z0 - .05), (-.2, y0 + 1.2, z0 + 1.8), .035)
    side = rect2(y0 - .20, y0 + .86, z0 + .62, z0 + 1.52)
    s_.cut(lambda v: np.where(np.abs(v[:, 0] + .70) > .38, outline_distance(side, v[:, 1], v[:, 2]), .12), "gloss_black", length=.03)
    face = rect2(-1.04, -.36, z0 + .40, z0 + 1.52)
    s_.cut(lambda v: np.where(np.abs(v[:, 1] - y0 - .36) > .45, outline_distance(face, v[:, 0], v[:, 2]), .12), "gloss_black", only="body", length=.03)
    s_.simplify(None, SMALL * 4, .2, 15.0, .10)
    n = unit(gradient(cab, s_.v))
    for i, nm in enumerate(s_.names):
        P.add(yel if nm == "body" else nm, s_.v, n, s_.t[s_.lab == i])
    tube(P, "exhaust", [(.75, y0 - 1.0, z0 + .8), (.75, y0 - 1.0, z0 + 1.15), (.75, y0 - 1.06, z0 + 1.22)], .045, 12)
    for k in range(6):
        brick(P, "gap", (1.158, y0 - 1.25 + k * .10, z0 + .30), (1.172, y0 - 1.20 + k * .10, z0 + .68), .002)
    # Boom, stick and bucket lying forward.
    def beam(pts, wide, x=.18):
        p = A(pts, float)
        f = lambda X, Y, Z: smax(np.abs(X - x) - wide, outline_distance(p, Y, Z, far=.6), .02)
        solid(P, yel, f, (x - wide - .05, p[:, 0].min() - .05, p[:, 1].min() - .05), (x + wide + .05, p[:, 0].max() + .05, p[:, 1].max() + .05), .035, relax=1)
    b0 = y0 + .80
    beam([(b0 - .1, z0 + .20), (b0 + .15, z0 + .12), (b0 + 1.3, z0 + 1.02), (b0 + 3.1, z0 + .92), (b0 + 3.15, z0 + 1.10), (b0 + 1.15, z0 + 1.42), (b0 - .05, z0 + .55)], .17)
    beam([(b0 + 2.95, z0 + 1.25), (b0 + 3.30, z0 + 1.18), (b0 + 3.00, deck + .35), (b0 + 2.80, deck + .35)], .12)
    for a, b_, r in (((.18, b0 + .35, z0 + .02), (.18, b0 + 1.35, z0 + .95), .05), ((.18, b0 + 1.5, z0 + 1.50), (.18, b0 + 2.9, z0 + 1.28), .045)):
        a, b_ = A(a), A(b_)
        tube(P, dark, [a, (a + b_) / 2, a + (b_ - a) * .62], r, 12)
        tube(P, "steel", [a + (b_ - a) * .6, b_], r * .55, 10)
    bucket = lambda X, Y, Z: smax(np.abs(np.sqrt((Y - b0 - 2.62) ** 2 + (Z - deck - .42) ** 2) - .34) - .02, smax(np.abs(X - .18) - .40, -(Y - b0 - 2.55) - .30 * 0 - .28, .02), .01)
    solid(P, dark, bucket, (-.27, b0 + 2.15, deck), (.63, b0 + 3.05, deck + .82), .028, relax=0)
    for s in (1, -1):
        side_ = lambda X, Y, Z: smax(np.abs(X - .18 - s * .39) - .012, smax(np.sqrt((Y - b0 - 2.62) ** 2 + (Z - deck - .42) ** 2) - .35, -(Y - b0 - 2.34), .01), .004)
        solid(P, dark, side_, (.18 + s * .39 - .03, b0 + 2.2, deck), (.18 + s * .39 + .03, b0 + 3.05, deck + .82), .022, relax=0)
        for y in (y0 + 1.9, y0 - 1.95):  # chains to the deck
            tube(P, "metal", [(s * .90, y0 + 1.35 * np.sign(y - y0), deck + .30), (s * 1.22, y0 + 2.4 * np.sign(y - y0), deck + .02)], .016, 6)
    return P


def rect2(a0, a1, b0, b1, r=.08):
    return fillet([(a0, b0, r), (a1, b0, r), (a1, b1, r), (a0, b1, r)])


def tanker_body(pieces, S, light):
    P = pieces[0]
    H, deck, top = S["length"] / 2, S["deck"], S["height"]
    zc, rx, rz = (deck + .02 + top - .18) / 2, 1.235, (top - .18 - deck - .02) / 2
    n = 16 if light else 64
    q = np.linspace(0, 2 * np.pi, n + 1)
    pw = .82  # a little squarer than an ellipse
    ring = np.stack([rx * np.sign(np.cos(q)) * np.abs(np.cos(q)) ** pw, q * 0, rz * np.sign(np.sin(q)) * np.abs(np.sin(q)) ** pw], 1)
    e = np.linspace(0, np.pi / 2, 3 if light else 8)
    dome = .24
    prof = [(np.sin(a), -H + .10 + dome * (1 - np.cos(a))) for a in e] + [(1, y) for y in (np.linspace(-H + .42, H - .42, 2 if light else 9))] + [(np.sin(a), H - .10 - dome * (1 - np.cos(a))) for a in e[::-1]]
    v = np.vstack([ring * [max(k, .001), 1, max(k, .001)] + [0, y, zc] for k, y in prof])
    m = len(prof)
    i, j = np.meshgrid(np.arange(m - 1), np.arange(n), indexing="ij")
    k = (i * (n + 1) + j).ravel()
    t = np.vstack([np.stack([k, k + 1, k + n + 1], 1), np.stack([k + 1, k + n + 2, k + n + 1], 1)])
    fn = np.cross(v[t[:, 1]] - v[t[:, 0]], v[t[:, 2]] - v[t[:, 0]])
    if (fn * (v[t[:, 0]] - [0, 0, zc]) * [1, 0, 1]).sum() < 0:
        t, fn = t[:, ::-1], -fn
    nn = np.zeros_like(v)
    for c in range(3):
        np.add.at(nn, t[:, c], fn)
    nn[(np.arange(m) * (n + 1))[:, None] + [0, n]] = nn[np.arange(m) * (n + 1)][:, None] + nn[np.arange(m) * (n + 1) + n][:, None]
    P.add("tank", v, unit(nn + 1e-12), t)
    # A band of colour along each flank.
    ys = np.linspace(-H + .50, H - .50, 2 if light else 24)
    for s in (1, -1):
        for z0, z1 in ((-.16, .16),) if light else ((-.16, .16), (.21, .25)):
            zz = np.linspace(z0, z1, 2 if light else 5)
            for a, b in zip(zz[:-1], zz[1:]):
                xa, xb = [rx * (1 - (abs(z) / rz) ** (2 / pw)) ** (pw / 2) + .003 for z in (a, b)]
                grid(P, "paint", [(s * xa, y, zc + a) for y in ys], [(s * xb, y, zc + b) for y in ys], None, s < 0)
    for y in np.linspace(-H + .55, H - .55, 3 if light else 7):  # hoops, and saddles on the frame
        if not light:
            tube(P, "steel", ring * 1.004 + [0, y, zc], .020, 6, .5)
            for s in (1, -1):
                brick(P, IRON, (s * .40, y - .05, deck - .10), (s * .95, y + .05, deck + .20), .02)
    # The walkway on top with its rail, hatches, and the ladder behind.
    zt = zc + rz
    brick(P, "galvanised", (-.42, -H + .55, zt - .01), (.42, H - .60, zt + .03), .006)
    hat = np.linspace(-H + 1.4, H - 1.5, 5)
    for y in hat:
        if light:
            brick(P, "steel", (-.26, y - .26, zt), (.26, y + .26, zt + .14), .05)
            continue
        v2, n2, t2, uv = lathe([(.29, 0), (.29, .09), (.27, .11), (.24, .115), (.06, .15), (0, .15)], 28, "z")
        if (n2 * (v2 - [0, 0, -.2])).sum() < 0:
            n2 = -n2
        P.add("steel", v2 + [0, y, zt + .02], n2, np.vstack([t2, t2[:, ::-1]]), uv)
        for a in np.radians(np.arange(0, 360, 60)):
            brick(P, "metal_dark", (.28 * np.cos(a) - .02, y + .28 * np.sin(a) - .02, zt + .08), (.28 * np.cos(a) + .02, y + .28 * np.sin(a) + .02, zt + .145), .005)
    if light:
        return
    for s in (1, -1):
        tube(P, "galvanised", [(s * .50, y, zt + .0 if 0 < i2 < 3 else zt - .05) for i2, y in enumerate((-H + .55, -H + .56, H - .61, H - .60))], .018, 8)
    x = -.50  # the folding hand rail, lying down
    for y in np.linspace(-H + .7, H - .8, 7):
        tube(P, "galvanised", [(x, y, zt), (x + .02, y + .02, zt + .13)], .013, 8)
    tube(P, "galvanised", [(x + .02, -H + .7, zt + .13), (x + .02, 0, zt + .13), (x + .02, H - .78, zt + .13)], .016, 8)
    for s in (.36, .74):
        pts = [(s, -H + .02, .62), (s, -H + .02, 1.4), (s, -H - .02, zc), (s, -H + .02, zt - .30), (s, -H + .18, zt - .02), (s, -H + .55, zt + .03)]
        tube(P, "galvanised", bspline(pts, 24), .017, 9)
    for z in np.arange(.70, zt - .3, .29):
        tube(P, "galvanised", [(.36, -H + .01, z), (.74, -H + .01, z)], .014, 8)
    # The cabinet with the outlets, on the right, and their pipes.
    yc = -S["legs"] - 2.2
    brick(P, "steel", (.70, yc - .75, .62), (1.24, yc + .75, .66), .008)
    brick(P, "steel", (.70, yc - .75, 1.05), (1.24, yc + .75, 1.08), .008)
    for s in (1, -1):
        brick(P, "steel", (.70, yc + s * .74, .62), (1.24, yc + s * .77, 1.08), .006)
    brick(P, "gap", (.70, yc - .74, .66), (.74, yc + .74, 1.05), .004)
    for k in range(5):
        y = yc - .56 + k * .28
        ch.drum(P, "hose_red", (1.02, y, .84), (1.12, y, .84), .085, 18, .1)
        ch.drum(P, "steel", (1.12, y, .84), (1.20, y, .84), .062, 18, .15)
        tube(P, "steel", [(.74, y, .84), (.9, y, .84), (1.03, y, .84)], .045, 12)
        tube(P, "metal", [(1.07, y, .92), (1.07, y, .99), (1.10, y + .05, 1.0)], .009, 6)
    # Orange boards with nothing dangerous written on them, diamonds, and a fire extinguisher.
    brick(P, "marker", (-.62, -H - .004, zc - .15), (-.22, -H + .03, zc + .15), .006)
    brick(P, "in_black", (-.61, -H - .0055, zc - .006), (-.23, -H + .02, zc + .006), .001)
    for s in (1, -1):
        brick(P, "hose_red", (s * .98, -S["legs"] + .35, .60), (s * 1.22, -S["legs"] + .62, 1.02), .03)
        ch.tape(P, "tape_yellow", (s * 1.2415, H - .4, zc - .30), (s * 1.2415, -H + .4, zc - .30), .05, (s, 0, 0), .50, .10)


def container_body(pieces, S, light):
    """Four locks on the bare frame; the container is a part of its own, so it can be taken off."""
    P = pieces[0]
    H, deck, top = S["length"] / 2, S["deck"], S["height"]
    L = 12.19 / 2
    if not light:
        for y in (L - .10, -L + .10):
            brick(P, "paint_stripe", (-1.20, y - .09, deck - .22), (1.20, y + .09, deck - .03), .010)
            for s in (1, -1):
                brick(P, "metal", (s * 1.10, y - .05, deck - .04), (s * 1.19, y + .05, deck + .0), .012)
    C = pieces[0] if light else Piece("container")
    W, z0, z1 = 1.219, deck + .0, top - .02
    mat = "paint"
    if light:
        brick(C, mat, (-W, -L, z0), (W, L, z1), .01)
        barn_doors(C, S, z0, z1, True, mat, W, L)
        return
    # Corner posts, rails and castings.
    for s in (1, -1):
        for y in (L, -L):
            e = np.sign(y)
            brick(C, mat, (s * (W - .13), y - e * .12, z0), (s * W, y, z1), .010)
            for z in (z0, z1 - .118):
                brick(C, mat, (s * (W - .162), y - e * .178, z), (s * (W + .003), y + e * .003, z + .118), .012)
                f = [(s * (W + .0035), y - e * .089, z + .059)]
                quad(C, "gap", (s * (W + .0036), y - e * .089, z + .059), (0, s * .032, 0), (0, 0, .022))
                quad(C, "gap", (s * (W - .08), y + e * .0036, z + .059), (-e * .022, 0, 0), (0, 0, .032))
        brick(C, mat, (s * (W - .06), -L, z0), (s * W, L, z0 + .15), .008)
        brick(C, mat, (s * (W - .06), -L, z1 - .07), (s * W, L, z1), .008)
        # Folded steel sides.
        n = 42
        per = (2 * L - .28) / n
        u, d = [], []
        for k in range(n):
            a = -L + .14 + k * per
            u += [a, a + per * .32, a + per * .50, a + per * .82]
            d += [0, 0, .036, .036]
        u, d = A([-L + .09] + u + [L - .14, L - .09]), A([0.0] + d + [0.0, 0.0])
        a = np.stack([s * (W - .006 - d), u, u * 0 + z0 + .14], 1)
        grid(C, mat, a, a + [0, 0, z1 - z0 - .20], None, s < 0)
    # Roof and front wall, folded the same way.
    n = 40
    per = (2 * L - .2) / n
    u, d = [], []
    for k in range(n):
        a = -L + .10 + k * per
        u += [a, a + per * .4, a + per * .5, a + per * .9]
        d += [0, 0, .020, .020]
    u, d = A(u + [L - .10]), A(d + [0.0])
    a = np.stack([u * 0 - W + .05, u, z1 - .012 - d], 1)
    grid(C, mat, a, a + [2 * W - .10, 0, 0], None, True)
    m = 11
    per = (2 * W - .26) / m
    u, d = [], []
    for k in range(m):
        a = -W + .13 + k * per
        u += [a, a + per * .32, a + per * .50, a + per * .82]
        d += [0, 0, .036, .036]
    u, d = A([-W + .09] + u + [W - .13, W - .09]), A([0.0] + d + [0.0, 0.0])
    a = np.stack([u, L - .012 - d, u * 0 + z0 + .12], 1)
    grid(C, mat, a, a + [0, 0, z1 - z0 - .20], None, True)
    brick(C, mat, (-W, L - .10, z0), (W, L, z0 + .14), .008)
    brick(C, mat, (-W, L - .10, z1 - .10), (W, L, z1), .008)
    brick(C, "under", (-W + .06, -L + .06, z0 + .02), (W - .06, L - .06, z0 + .05), .004)
    barn_doors(C, S, z0 + .02, z1, False, mat, W, L)
    pieces.append(C)


BODIES = {"box": box_body, "flatbed": flatbed_body, "tanker": tanker_body, "container": container_body}
LOADS = (load_timber, load_pipes, load_machine, load_bales)


def build(specs, out, only=()):
    os.makedirs(out, exist_ok=True)
    shared = []
    S = {k: v for k, v in specs["box"].items() if k != "axles"}  # plain metres here, not the vehicles' list
    wheels.build_wheel(S, {"wheel": {"sidewall": .215, "blocky": True, "drum": True}}, shared)
    wheels.build_light_wheel(dict(S, look={"rim": "rim_hgv_front", "sidewall": .215}), {}, shared)
    write_glb(os.path.join(out, "running.glb"), shared)
    for name, S in specs.items():
        S = dict(S, id=name)
        if only and name not in only:
            continue
        for light in (False, True):
            pieces = [Piece("body")]
            running(pieces[0], S, light)
            legs(pieces, S, light)
            BODIES[name](pieces, S, light)
            if name == "flatbed":
                pieces += [f(S, light) for f in LOADS]
            path = os.path.join(out, name + ("_lod" if light else "") + ".glb")
            write_glb(path, pieces)
            print("trailer %s%s: %s, %.1f MB" % (name, " (light)" if light else "", ", ".join("%s %d" % (p.name, p.triangles()) for p in pieces), os.path.getsize(path) / 1e6))
