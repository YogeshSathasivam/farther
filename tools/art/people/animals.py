"""Models the animals: each is a set of round sections along the body, neck, head and legs, fused into one skin.
  Blender -b --factory-startup --python tools/art/people/animals.py -- <out folder> [names]
Writes <name>.json (shape at three levels of detail). pack_animals.gd turns them into assets/animals/. Everything is
made here, from proportions of real animals; no outside files.

Axes as in the game: y up, the animal looks along -z, metres. Sections are (x, y, z, half width, half height).
Each point also gets: which chain it hangs on (0 body, 1 neck and head, 2-5 legs front left, front right, hind left,
hind right, 6 tail, 7 and 8 wings), and how far each of the chain's three joints turns it (0 to 1)."""
import json
import math
import os
import sys

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))


def tube(sections, around=20, power=2.2):
    s = np.array(sections, float)
    # More rings between the given ones, on a smooth curve.
    n = len(s)
    fine = []
    for i in range(n - 1):
        p0, p1, p2, p3 = s[max(i - 1, 0)], s[i], s[i + 1], s[min(i + 2, n - 1)]
        for k in range(5):
            t = k / 5.0
            m1, m2 = (p2 - p0) * 0.5, (p3 - p1) * 0.5
            h = np.array([2 * t**3 - 3 * t**2 + 1, t**3 - 2 * t**2 + t, -2 * t**3 + 3 * t**2, t**3 - t**2])
            q = h[0] * p1 + h[1] * m1 + h[2] * p2 + h[3] * m2
            q[3:] = np.maximum(q[3:], np.minimum(p1[3:], p2[3:]) * 0.9)
            fine.append(q)
    fine.append(s[-1])
    s = np.array(fine)
    verts, faces = [], []
    for i in range(len(s)):
        d = s[min(i + 1, len(s) - 1), :3] - s[max(i - 1, 0), :3]
        d /= max(np.linalg.norm(d), 1e-9)
        side = np.array([1.0, 0.0, 0.0])
        side -= d * (side @ d)
        if np.linalg.norm(side) < 0.2:
            side = np.array([0.0, 0.0, 1.0]) - d * d[2]
        side /= np.linalg.norm(side)
        up = np.cross(d, side)
        for a in range(around):
            g = 2 * math.pi * a / around
            c, q = math.cos(g), math.sin(g)
            c, q = math.copysign(abs(c) ** (2 / power), c), math.copysign(abs(q) ** (2 / power), q)
            verts.append(s[i, :3] + side * c * s[i, 3] + up * q * s[i, 4])
    for i in range(len(s) - 1):
        for a in range(around):
            b = (a + 1) % around
            faces.append((i * around + a, i * around + b, (i + 1) * around + b, (i + 1) * around + a))
    for ring, flip in ((0, False), (len(s) - 1, True)):
        verts.append(s[ring, :3])
        c = len(verts) - 1
        for a in range(around):
            b = (a + 1) % around
            f = (c, ring * around + b, ring * around + a)
            faces.append(f if flip is False else f[::-1])
    return np.array(verts), faces


def both(sections):
    return [sections, [(-x, y, z, a, b) for x, y, z, a, b in sections]]


def cow():
    fore = [(.15, 1.08, -.52, .10, .20), (.17, .86, -.52, .10, .155), (.17, .70, -.50, .072, .098), (.165, .54, -.50, .052, .064),
        (.165, .42, -.505, .05, .056), (.165, .30, -.495, .032, .038), (.165, .18, -.49, .031, .036), (.165, .115, -.50, .043, .046), (.165, .06, -.525, .047, .058), (.165, .0, -.545, .056, .075)]
    hind = [(.13, 1.14, .58, .12, .25), (.17, .92, .55, .125, .215), (.175, .76, .55, .092, .15), (.17, .62, .64, .056, .085),
        (.165, .50, .735, .043, .066), (.165, .40, .735, .036, .048), (.165, .24, .715, .033, .038), (.165, .125, .705, .044, .047), (.165, .06, .68, .047, .058), (.165, .0, .66, .056, .075)]
    return dict(
        solids=[
            [(0, 1.06, -.88, .07, .12), (0, 1.03, -.78, .18, .27), (0, 1.05, -.58, .245, .37), (0, 1.03, -.25, .32, .40), (0, 1.00, .10, .365, .42), (0, 1.02, .40, .34, .385), (0, 1.10, .66, .27, .29), (0, 1.15, .84, .17, .20), (0, 1.18, .92, .06, .09)],
            [(0, 1.11, -.55, .16, .33), (0, 1.17, -.80, .12, .27), (0, 1.26, -1.02, .095, .20), (0, 1.36, -1.20, .085, .13)],
            [(0, 1.43, -1.13, .07, .07), (0, 1.41, -1.22, .115, .115), (0, 1.35, -1.32, .11, .115), (0, 1.26, -1.44, .08, .092), (0, 1.17, -1.55, .066, .074), (0, 1.12, -1.62, .072, .066), (0, 1.095, -1.655, .05, .045)],
            *both(fore), *both(hind),
            *both([(.09, 1.405, -1.16, .022, .035), (.17, 1.415, -1.14, .020, .062), (.25, 1.39, -1.13, .015, .055), (.31, 1.36, -1.125, .008, .018)]),
            [(0, .70, .34, .10, .06), (0, .62, .42, .14, .12), (0, .64, .52, .12, .12), (0, .74, .60, .08, .07)],
            [(0, 1.36, .86, .03, .035), (0, 1.30, .95, .026, .028), (0, 1.0, .985, .02, .02), (0, .74, .98, .019, .019), (0, .60, .985, .042, .042), (0, .47, .985, .034, .034), (0, .42, .985, .012, .012)],
        ],
        horns=both([(.075, 1.475, -1.17, .022, .022), (.13, 1.50, -1.175, .018, .018), (.165, 1.545, -1.20, .011, .011), (.17, 1.58, -1.215, .003, .003)]),
        eyes=(.104, 1.385, -1.285, .021), fore=(1.02, -.52, .44, -.50, .12, -.49), hind=(1.06, .56, .68, .58, .50, .735), leg_x=.165,
        neck=(1.12, -.62, 1.36, -1.16), tail=(1.32, .92), voxel=.0125, tris=(5200, 1500, 340))


def horse():
    fore = [(.13, 1.22, -.56, .10, .22), (.15, 1.02, -.55, .10, .16), (.15, .88, -.52, .075, .105), (.145, .70, -.52, .052, .066),
        (.14, .50, -.52, .046, .052), (.14, .40, -.515, .031, .036), (.14, .26, -.51, .028, .034), (.14, .18, -.515, .038, .042), (.14, .11, -.545, .032, .036), (.14, .06, -.565, .048, .055), (.14, .0, -.58, .06, .072)]
    hind = [(.11, 1.30, .56, .13, .27), (.15, 1.08, .53, .14, .235), (.155, .90, .53, .10, .16), (.15, .74, .63, .058, .09),
        (.145, .58, .745, .043, .068), (.14, .47, .74, .034, .046), (.14, .30, .72, .03, .036), (.14, .19, .715, .04, .043), (.14, .115, .69, .033, .037), (.14, .06, .672, .048, .055), (.14, .0, .655, .06, .072)]
    return dict(
        solids=[
            [(0, 1.18, -.88, .06, .10), (0, 1.16, -.78, .16, .23), (0, 1.19, -.56, .215, .33), (0, 1.17, -.22, .265, .335), (0, 1.16, .12, .285, .325), (0, 1.21, .42, .275, .30), (0, 1.26, .66, .235, .26), (0, 1.27, .82, .15, .18), (0, 1.27, .90, .05, .08)],
            [(0, 1.27, -.56, .13, .30), (0, 1.41, -.78, .10, .235), (0, 1.60, -.98, .078, .175), (0, 1.77, -1.10, .068, .135), (0, 1.86, -1.16, .06, .09)],
            [(0, 1.87, -1.09, .055, .06), (0, 1.86, -1.18, .09, .105), (0, 1.77, -1.27, .095, .12), (0, 1.62, -1.38, .068, .088), (0, 1.50, -1.46, .052, .064), (0, 1.42, -1.515, .056, .056), (0, 1.385, -1.535, .035, .035)],
            *both(fore), *both(hind),
            *both([(.045, 1.93, -1.12, .018, .026), (.058, 2.0, -1.125, .016, .03), (.062, 2.07, -1.14, .004, .008)]),
            [(0, 1.44, .84, .035, .035), (0, 1.38, .95, .045, .045), (0, 1.12, 1.0, .06, .06), (0, .84, .985, .065, .06), (0, .62, .97, .03, .03)],
            [(0, 1.98, -1.13, .02, .03), (0, 1.90, -1.02, .022, .06), (0, 1.74, -.86, .024, .075), (0, 1.58, -.70, .022, .07), (0, 1.50, -.52, .015, .035)],
        ],
        horns=[], eyes=(.089, 1.80, -1.235, .023), fore=(1.18, -.55, .50, -.52, .18, -.51), hind=(1.24, .55, .82, .56, .58, .745), leg_x=.14,
        neck=(1.28, -.62, 1.83, -1.14), tail=(1.42, .88), voxel=.012, tris=(5200, 1500, 340))


def sheep():
    fore = [(.09, .60, -.28, .06, .11), (.095, .46, -.28, .05, .075), (.095, .33, -.275, .032, .038), (.095, .23, -.275, .025, .028), (.095, .12, -.27, .019, .022), (.095, .06, -.275, .025, .028), (.095, .0, -.295, .03, .042)]
    hind = [(.08, .62, .32, .07, .13), (.095, .48, .31, .062, .10), (.095, .37, .36, .034, .05), (.095, .26, .405, .024, .035), (.095, .13, .39, .019, .023), (.095, .06, .385, .025, .028), (.095, .0, .365, .03, .042)]
    return dict(
        solids=[
            [(0, .64, -.50, .08, .12), (0, .62, -.40, .17, .21), (0, .62, -.18, .225, .25), (0, .61, .08, .245, .26), (0, .63, .30, .225, .24), (0, .65, .46, .15, .17), (0, .66, .53, .05, .07)],
            [(0, .70, -.36, .13, .17), (0, .80, -.50, .10, .13), (0, .87, -.60, .075, .09)],
            [(0, .92, -.58, .05, .05), (0, .91, -.65, .066, .07), (0, .86, -.73, .056, .062), (0, .80, -.80, .04, .046), (0, .765, -.84, .034, .034), (0, .755, -.855, .018, .018)],
            *both(fore), *both(hind),
            *both([(.05, .915, -.61, .012, .018), (.10, .90, -.605, .01, .026), (.15, .87, -.60, .004, .010)]),
            [(0, .74, .50, .03, .03), (0, .66, .555, .032, .03), (0, .54, .565, .025, .022), (0, .47, .56, .01, .01)],
        ],
        horns=[], eyes=(.058, .885, -.69, .011), fore=(.58, -.28, .23, -.275, .06, -.27), hind=(.60, .32, .40, .33, .26, .405), leg_x=.095,
        neck=(.68, -.42, .88, -.60), tail=(.73, .52), voxel=.0075, tris=(3400, 1000, 260))


def deer(antlers):
    fore = [(.075, .94, -.34, .06, .14), (.085, .80, -.34, .055, .10), (.085, .66, -.33, .036, .05), (.08, .52, -.33, .025, .03), (.08, .41, -.33, .026, .029), (.08, .30, -.325, .016, .019), (.08, .12, -.325, .016, .018), (.08, .08, -.33, .021, .023), (.08, .035, -.345, .02, .025), (.08, .0, -.355, .022, .034)]
    hind = [(.07, .98, .38, .075, .17), (.085, .82, .36, .075, .135), (.09, .68, .38, .045, .075), (.085, .55, .46, .024, .038), (.08, .46, .50, .022, .034), (.08, .32, .485, .017, .021), (.08, .13, .47, .017, .019), (.08, .08, .465, .022, .024), (.08, .035, .45, .02, .025), (.08, .0, .44, .022, .034)]
    horns = []
    if antlers:
        horns = both([(.035, 1.50, -.74, .015, .015), (.09, 1.62, -.70, .013, .013), (.17, 1.76, -.68, .011, .011), (.20, 1.90, -.73, .009, .009), (.17, 2.02, -.80, .003, .003)])
        horns += both([(.06, 1.555, -.72, .010, .010), (.08, 1.60, -.82, .008, .008), (.085, 1.67, -.88, .002, .002)])
        horns += both([(.17, 1.76, -.68, .009, .009), (.21, 1.80, -.78, .007, .007), (.21, 1.88, -.84, .002, .002)])
        horns += both([(.20, 1.89, -.725, .008, .008), (.25, 1.96, -.70, .006, .006), (.27, 2.04, -.70, .002, .002)])
    return dict(
        solids=[
            [(0, .92, -.56, .04, .07), (0, .90, -.48, .11, .16), (0, .92, -.32, .145, .215), (0, .91, -.05, .17, .205), (0, .92, .20, .165, .19), (0, .97, .42, .14, .165), (0, .99, .54, .085, .11), (0, 1.0, .60, .03, .05)],
            [(0, .98, -.36, .085, .20), (0, 1.10, -.50, .062, .135), (0, 1.26, -.62, .048, .095), (0, 1.40, -.69, .042, .07)],
            [(0, 1.47, -.66, .035, .035), (0, 1.465, -.72, .056, .062), (0, 1.43, -.78, .054, .062), (0, 1.375, -.86, .036, .043), (0, 1.33, -.92, .028, .031), (0, 1.315, -.945, .018, .019)],
            *both(fore), *both(hind),
            *both([(.04, 1.50, -.69, .012, .018), (.095, 1.56, -.68, .012, .036), (.14, 1.61, -.68, .008, .026), (.165, 1.64, -.68, .002, .005)]),
            [(0, 1.08, .56, .025, .02), (0, 1.03, .62, .03, .02), (0, .94, .645, .022, .016), (0, .90, .645, .005, .005)],
        ],
        horns=horns, eyes=(.052, 1.448, -.765, .013), fore=(.90, -.34, .41, -.33, .08, -.325), hind=(.96, .37, .64, .39, .46, .50), leg_x=.08,
        neck=(1.0, -.42, 1.44, -.69), tail=(1.07, .57), voxel=.0068, tris=(4200, 1200, 300))


def dog():
    fore = [(.055, .44, -.20, .035, .075), (.06, .34, -.205, .03, .05), (.06, .26, -.19, .021, .027), (.06, .15, -.195, .016, .02), (.06, .09, -.195, .017, .019), (.06, .045, -.20, .017, .02), (.06, .015, -.22, .025, .036), (.06, .0, -.225, .024, .036)]
    hind = [(.05, .46, .21, .045, .09), (.06, .36, .20, .04, .075), (.062, .28, .21, .026, .04), (.06, .20, .265, .015, .023), (.06, .15, .29, .013, .02), (.06, .07, .275, .014, .017), (.06, .015, .255, .023, .034), (.06, .0, .25, .022, .034)]
    return dict(
        solids=[
            [(0, .43, -.32, .03, .05), (0, .42, -.27, .075, .095), (0, .42, -.16, .098, .13), (0, .425, .0, .095, .115), (0, .44, .14, .08, .09), (0, .455, .25, .07, .085), (0, .46, .32, .03, .04)],
            [(0, .47, -.22, .06, .10), (0, .54, -.30, .05, .075), (0, .61, -.36, .045, .06)],
            [(0, .65, -.32, .035, .035), (0, .65, -.37, .058, .055), (0, .635, -.42, .052, .052), (0, .605, -.47, .033, .035), (0, .59, -.52, .026, .027), (0, .585, -.55, .017, .018)],
            *both(fore), *both(hind),
            *both([(.04, .685, -.36, .012, .022), (.062, .66, -.365, .010, .028), (.07, .61, -.37, .007, .02), (.07, .585, -.372, .003, .006)]),
            [(0, .50, .30, .018, .018), (0, .55, .38, .018, .018), (0, .62, .44, .016, .016), (0, .68, .46, .005, .005)],
        ],
        horns=[], eyes=(.036, .655, -.425, .009), fore=(.42, -.20, .15, -.195, .05, -.195), hind=(.44, .21, .27, .21, .155, .29), leg_x=.06,
        neck=(.48, -.26, .63, -.36), tail=(.50, .31), voxel=.0042, tris=(3000, 900, 220))


def bird():
    # About as big as a crow. The wings are flat plates, added after fusing.
    return dict(
        solids=[
            [(0, .155, -.13, .012, .014), (0, .155, -.10, .036, .040), (0, .145, -.02, .052, .056), (0, .135, .07, .040, .040), (0, .13, .13, .022, .018), (0, .128, .20, .030, .006), (0, .127, .27, .036, .004)],
            [(0, .18, -.10, .028, .032), (0, .205, -.14, .029, .030), (0, .208, -.165, .022, .022), (0, .202, -.19, .009, .010), (0, .196, -.225, .003, .003)],
            *both([(.022, .11, .0, .009, .012), (.024, .06, .012, .004, .004), (.024, .012, .0, .004, .004), (.024, .003, -.03, .008, .003)]),
        ],
        horns=[], eyes=(.022, .212, -.158, .005), fore=(.1, 0, .06, 0, .01, 0), hind=(.1, 0, .08, 0, .05, 0), leg_x=.024,
        neck=(.17, -.10, .20, -.14), tail=(.13, .13), voxel=.0036, tris=(900, 300, 120), wings=True)


ANIMALS = {"cow": cow, "horse": horse, "sheep": sheep, "doe": lambda: deer(False), "stag": lambda: deer(True), "dog": dog, "bird": bird}


def mesh_object(name, parts):
    v, f, at = [], [], 0
    for p, q in parts:
        v += [(a[0], -a[2], a[1]) for a in p] # to Blender's z up
        f += [tuple(i + at for i in face) for face in q]
        at += len(p)
    me = bpy.data.meshes.new(name)
    me.from_pydata(v, [], f)
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob


def apply(ob, kind, **set_):
    bpy.context.view_layer.objects.active = ob
    m = ob.modifiers.new(kind, kind)
    for k, x in set_.items():
        setattr(m, k, x)
    bpy.ops.object.modifier_apply(modifier=m.name)


def points(ob):
    me = ob.data
    me.calc_loop_triangles()
    v = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", v)
    v = v.reshape(-1, 3)
    n = np.empty(len(me.vertices) * 3)
    me.vertex_normals.foreach_get("vector", n)
    n = n.reshape(-1, 3)
    t = np.empty(len(me.loop_triangles) * 3, np.int32)
    me.loop_triangles.foreach_get("vertices", t)
    back = lambda a: np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1)
    return back(v), back(n), t.reshape(-1, 3)


def unfold(ob, who):
    """Simplifying can leave a small fold in the smooth trunk: such points go back between their neighbours."""
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    low = who["fore"][0] * 0.8
    front, back = who["fore"][1], who["hind"][1]
    total = 0
    for _ in range(12):
        bm.normal_update()
        bad = []
        for v in bm.verts:
            if v.co.z < low or not front < -v.co.y < back or abs(v.co.x) < 0.02:
                continue
            around = [e.other_vert(v) for e in v.link_edges]
            mean = sum((o.normal for o in around), v.normal * 0.0)
            if mean.length > 0 and v.normal.dot(mean.normalized()) < 0.6:
                bad.append((v, sum((o.co for o in around), v.co * 0.0) / len(around)))
        if not bad:
            break
        total += len(bad)
        for v, co in bad:
            v.co = co
    bm.to_mesh(ob.data)
    bm.free()
    ob.data.update()
    return total


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def bend(p, who):
    """The chain each point hangs on and how much its three joints turn it."""
    chain = np.zeros(len(p))
    w = np.zeros((len(p), 3))
    size = who["neck"][0]
    # Legs: below the belly by distance to the leg's own axis, above it fading into the body.
    for hind, spec in ((0, who["fore"]), (1, who["hind"])):
        y1, z1, y2, z2, y3, z3 = spec
        for side in (0, 1):
            axis = np.interp(p[:, 1], [y3, y2, y1], [z3, z2, z1])
            d = p[:, 2] - axis
            thigh = step(y2 - size * 0.05, y2 + size * 0.12, p[:, 1]) # further from the axis up there
            back = size * (0.115 + 0.12 * thigh)
            front = size * (0.24 - 0.02 * thigh)
            near = np.where(d > 0, step(back, back - size * (0.004 + 0.11 * thigh), d), step(front, front - size * (0.02 + 0.11 * thigh), -d))
            share = step(y1 + size * 0.02, y1 - size * 0.30, p[:, 1]) * near
            share *= np.where(p[:, 1] > y2 - size * 0.02, step(size * 0.005, size * 0.085, np.abs(p[:, 0])), 1.0)
            m = (p[:, 0] * (1 if side else -1) > 0) & (share > 0.001)
            chain[m] = 2 + hind * 2 + side
            r = size * 0.045
            w[m] = np.stack([share, step(y2 + r, y2 - r, p[:, 1]), step(y3 + r, y3 - r, p[:, 1])], 1)[m]
    # Neck and head.
    ny, nz, hy, hz = who["neck"]
    d = np.array([hy - ny, hz - nz])
    l = np.linalg.norm(d)
    along = ((p[:, 1] - ny) * d[0] + (p[:, 2] - nz) * d[1]) / l
    m = (along > -0.12 * l) & (p[:, 2] < nz + 0.12 * l) & (chain == 0)
    chain[m] = 1
    w[m] = np.stack([step(-0.12 * l, 0.42 * l, along), step(0.25 * l, 0.8 * l, along), step(0.86 * l, 1.08 * l, along)], 1)[m]
    # The face goes with the head all the way, also where it hangs down beside the neck (a horse).
    face = np.where(m, step(0.06 * l, 0.22 * l, hz - p[:, 2]), 0.0)
    w[:, 1] = np.where(m, np.maximum(w[:, 1], face), w[:, 1])
    w[:, 2] = np.where(m, np.maximum(w[:, 2], face), w[:, 2])
    # Tail.
    ty, tz = who["tail"]
    m = (p[:, 2] > tz) & (chain == 0)
    if not who.get("wings"):
        chain[m] = 6
        w[m] = np.stack([step(tz, tz + 0.08 * size, p[:, 2]), step(ty - 0.15 * size, ty - 0.5 * size, p[:, 1]), 0 * p[:, 0]], 1)[m]
    return chain, w


def graze(p, chain, w, who):
    """The three neck angles that bring the mouth to the grass, with the head hanging."""
    m = chain == 1
    q, u = p[m], w[m]
    ny, nz, hy, hz = who["neck"]
    root, poll = np.array([ny, nz]), np.array([hy, hz])
    mid = (root + poll) / 2
    front = q[np.argsort(q[:, 2])[: max(len(q) // 40, 3)]].mean(axis=0)
    rest = math.atan2(front[1] - hy, -(front[2] - hz)) # the way the face points, up from level

    def turned(a, at, k, yz):
        c, s_ = np.cos(a * k), np.sin(a * k)
        d = yz - at
        return at + np.stack([d[:, 0] * c - d[:, 1] * s_, d[:, 0] * s_ + d[:, 1] * c], 1)

    def low(a):
        third = math.radians(-68) - rest - 1.75 * a
        yz = turned(third, poll, u[:, 2], q[:, 1:])
        yz = turned(a * 0.75, mid, u[:, 1], yz)
        yz = turned(a, root, u[:, 0], yz)
        return yz[:, 0].min(), third

    best = min((abs(low(math.radians(-g))[0] - 0.015) + g * 1e-4, g) for g in range(0, 64))[1]
    a = math.radians(-best)
    # What is still missing the neck gives by stretching.
    return [a, a * 0.75, low(a)[1], max(0.0, low(a)[0] - 0.015)]


def wing(side):
    """A spread wing: chain 7 or 8, joints at shoulder, wrist and tip."""
    span = [(.03, -.075, .085, .010), (.12, -.095, .11, .008), (.21, -.105, .11, .006), (.30, -.085, .12, .005), (.39, -.045, .115, .004), (.45, .01, .085, .002)]
    v, f = [], []
    for x, z0, z1, thick in span:
        for k in range(5):
            t = k / 4.0
            v.append([x * side, .165 + thick * math.sin(math.pi * min(t * 1.5, 1.0)) + 0.012 * (1 - t), z0 + (z1 - z0) * t])
    for i in range(len(span) - 1):
        for k in range(4):
            a, b = i * 5 + k, i * 5 + k + 1
            quad = (a, b, b + 5, a + 5) if side > 0 else (a, a + 5, b + 5, b)
            f += [quad, quad[::-1]]
    # Two skins, so both sides are lit.
    n = len(v)
    f = [tuple(i + (n if j % 2 else 0) for i in q) for j, q in enumerate(f)]
    v = np.array(v + v)
    tris = []
    for q in f:
        tris += [(q[0], q[1], q[2]), (q[0], q[2], q[3])]
    x = np.abs(v[:, 0])
    w = np.stack([step(.0, .06, x), step(.19, .25, x), step(.32, .42, x)], 1)
    normal = np.zeros_like(v)
    for t in tris:
        c = np.cross(v[t[1]] - v[t[0]], v[t[2]] - v[t[0]])
        for i in t:
            normal[i] += c
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-12)
    return v, normal, np.array(tris), np.full(len(v), 7 if side < 0 else 8), w


def build(name, out):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    who = ANIMALS[name]()
    ob = mesh_object(name, [tube(s) for s in who["solids"]])
    apply(ob, "REMESH", mode="VOXEL", voxel_size=who["voxel"], use_smooth_shade=True)
    apply(ob, "SMOOTH", factor=0.5, iterations=5)
    extra = [mesh_object("h%d" % i, [tube(s, 7, 2.0)]) for i, s in enumerate(who["horns"])]
    ex, ey, ez, er = who["eyes"]
    for side in (-1, 1):
        a = [(side * ex, ey, ez + er * math.cos(g), max(er * math.sin(g), .0005), max(er * math.sin(g), .0005)) for g in np.linspace(math.pi, 0, 5)]
        extra.append(mesh_object("eye%d" % side, [tube(a, 8, 2.0)]))
    levels = []
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree
    pv, pn, pt = points(ob)
    tree = BVHTree.FromPolygons([tuple(x) for x in pv], [tuple(x) for x in pt])
    rng = np.random.default_rng(3)
    rays = rng.normal(size=(40, 3))
    rays /= np.linalg.norm(rays, axis=1, keepdims=True)
    for level, tris in enumerate(who["tris"]):
        c = ob.copy()
        c.data = ob.data.copy()
        bpy.context.collection.objects.link(c)
        apply(c, "TRIANGULATE")
        apply(c, "DECIMATE", ratio=min(1.0, tris / max(len(c.data.polygons), 1)), use_symmetry=True, symmetry_axis="X")
        if not who.get("wings"):
            print(name, level, "folds smoothed:", unfold(c, who))
        p, n, t = points(c)
        chain, w = bend(p, who)
        if level == 0:
            down = [0.0, 0.0, 0.0, 0.0] if who.get("wings") else graze(p, chain, w, who)
            print(name, "grazes with", np.round(np.degrees(down[:3]), 0), "degrees and", round(down[-1], 3), "m more")
        kind = np.zeros(len(p)) # 0 coat, 1 horn, 2 eye, 3 wing
        blocks = [(p, n, t, chain, w, kind)]
        for i, e in enumerate(extra):
            if e.name.startswith("eye") and level == 2:
                continue
            ep, en, et = points(e)
            if level > 0 and not e.name.startswith("eye") and len(et) > 40:
                d = e.copy()
                d.data = e.data.copy()
                bpy.context.collection.objects.link(d)
                apply(d, "DECIMATE", ratio=0.3 if level == 1 else 0.12)
                ep, en, et = points(d)
            blocks.append((ep, en, et, np.full(len(ep), 1.0), np.ones((len(ep), 3)), np.full(len(ep), 2.0 if e.name.startswith("eye") else 1.0)))
        if who.get("wings"):
            for side in (-1, 1):
                b = wing(side)
                blocks.append((*b, np.full(len(b[0]), 3.0)))
        at, all_ = 0, [[], [], [], [], [], []]
        for b in blocks:
            for k in range(6):
                all_[k].append(b[k] + at if k == 2 else b[k])
            at += len(b[0])
        p, n, t, chain, w, kind = [np.concatenate(a) for a in all_]
        dark = np.ones(len(p))
        for i in range(len(p)):
            hit = seen = 0
            for r in rays:
                k = r if r @ n[i] > 0 else -r
                k = k + np.array([0, 0.25, 0]) # more light from the sky than from the grass
                if k @ n[i] <= 0:
                    continue
                seen += 1
                if tree.ray_cast(Vector(p[i] + n[i] * 0.012), Vector(k), who["neck"][0] * 0.6)[0] is not None:
                    hit += 1
            dark[i] = 1.0 - 0.85 * hit / max(seen, 1)
        # Clockwise in Godot.
        levels.append({"p": np.round(p, 4).reshape(-1).tolist(), "n": np.round(n, 3).reshape(-1).tolist(), "t": t[:, [0, 2, 1]].reshape(-1).tolist(),
            "chain": chain.astype(int).tolist(), "w": np.round(w, 3).reshape(-1).tolist(), "kind": kind.astype(int).tolist(), "ao": np.round(dark, 3).tolist()})
        print(name, "level", level, len(p), "points", len(t), "triangles")
    with open(os.path.join(out, name + ".json"), "w") as f:
        json.dump({"name": name, "levels": levels, "fore": who["fore"], "hind": who["hind"], "neck": who["neck"], "tail": who["tail"], "leg_x": who["leg_x"], "graze": down}, f)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    os.makedirs(args[0], exist_ok=True)
    for name in args[1:] or list(ANIMALS):
        build(name, args[0])
