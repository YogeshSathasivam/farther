"""Puts the people together: body, face, hair and clothes in one mesh with three levels of detail, on one skeleton.

    Blender -b --factory-startup --python tools/art/people/build.py -- <folder> [names...]

Writes <name>.json and <name>.bin for pack.gd, which turns them into what the game loads.
"""
import json
import math
import os
import sys

import bmesh  # noqa: F401
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import cast  # noqa: E402
import mh  # noqa: E402
import own_cloth  # noqa: E402
import wardrobe as wd  # noqa: E402

NB = len(mh.BONES)
# Sheets, as the shader numbers them.
CLOTH, SKIN, HAIR, EYE = 0, 1, 2, 3
B = mh.BONE_ID
PLACES, PAGES = wd.places()


class Part:
    """A piece of a person: points with weights, triangles with texture places."""

    def __init__(self, p, f, uv, w, sheet, page, slot, near, mid, name=""):
        self.p = np.asarray(p, np.float64)
        self.f = np.asarray(f, np.int64).reshape(-1, 3)
        self.uv = np.asarray(uv, np.float64).reshape(-1, 3, 2)
        self.w = np.asarray(w, np.float64)
        self.sheet = sheet
        self.page = page
        self.slot = np.asarray(slot if np.ndim(slot) else [slot] * len(self.f), np.int64)
        self.near, self.mid = near, mid
        self.name = name
        self.morph = np.zeros((len(self.p), 3))
        self.morph_kind = np.zeros(len(self.p))
        self.n = None

    def normals(self):
        a, b, c = (self.p[self.f[:, k]] for k in range(3))
        fn = np.cross(b - a, c - a)
        n = np.zeros_like(self.p)
        for k in range(3):
            np.add.at(n, self.f[:, k], fn)
        # Points that share a place (a seam in the original) share a direction too.
        key = np.round(self.p * 20000).astype(np.int64)
        _, inv = np.unique(key, axis=0, return_inverse=True)
        inv = inv.reshape(-1)
        s = np.zeros((inv.max() + 1, 3))
        np.add.at(s, inv, n)
        n = s[inv]
        self.n = n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def triangles(faces, fuv, uvs, keep):
    f, t, src = [], [], []
    for i, (a, b) in enumerate(zip(faces, fuv)):
        if not keep[i]:
            continue
        for k in range(1, len(a) - 1):
            f.append([a[0], a[k], a[k + 1]])
            t.append([uvs[b[0]], uvs[b[k]], uvs[b[k + 1]]])
            src.append(i)
    return np.array(f, np.int64).reshape(-1, 3), np.array(t, np.float64).reshape(-1, 3, 2), np.array(src, np.int64)


def compact(p, f, *arrays):
    used = np.unique(f)
    new = np.full(len(p), -1, np.int64)
    new[used] = np.arange(len(used))
    return (p[used], new[f]) + tuple(a[used] for a in arrays)


def garment_part(name, v, floor, near, mid):
    g = mh.worn(name)
    p = mh.to_game(g.fit(v), floor)
    f, uv, _ = triangles(g.obj.faces, g.obj.fuv, g.obj.uvs, np.ones(len(g.obj.faces), bool))
    slot = [wd.SLOT_ID[wd.slot_of(name, q[:, 0].mean(), 1.0 - q[:, 1].mean())] for q in uv]
    page, x, y, s = PLACES[name]
    q = np.empty_like(uv)
    q[..., 0] = x + np.clip(uv[..., 0], 0.002, 0.998) * s
    q[..., 1] = y + np.clip(1.0 - uv[..., 1], 0.002, 0.998) * s
    return Part(p, f, q, g.weights(), CLOTH, page, slot, near, mid, name)


def skin_uv(uv):
    """From the originals' layout to a skin page (see textures.py)."""
    u, v = uv[..., 0], 1.0 - uv[..., 1]
    mu, mv = u.mean(axis=1), v.mean(axis=1)
    x0, y0, x1, y1 = wd.HEAD_BOX
    out = np.empty_like(uv)
    head = (mu > x0) & (mv > y0) & (mv < y1)
    strip = ~head & (mv > 0.83)
    rest = ~head & ~strip
    # Turned a quarter to the right: the new x runs against the old y.
    out[head, :, 0] = 1.0 - (v[head] - y0) / (y1 - y0)
    out[head, :, 1] = (u[head] - x0) / (x1 - x0) * (560 / 1024)
    out[strip, :, 0] = np.clip(u[strip] / 0.76, 0.0, 1.0)
    out[strip, :, 1] = (560 + 160 * (v[strip] - 0.83) / 0.17) / 1024
    out[rest, :, 0] = 1.0 - v[rest] / 0.83
    out[rest, :, 1] = (720 + 304 * u[rest] / 0.64) / 1024
    return np.clip(out, 0.001, 0.999), head


def covered(p, n, cover, reach=0.06):
    """Which skin points lie under cloth: something close outside them, on every side."""
    out = np.zeros(len(p), bool)
    if not cover:
        return out
    verts, faces, base = [], [], 0
    for c in cover:
        verts.append(c.p)
        faces.append(c.f + base)
        base += len(c.p)
    tree = BVHTree.FromPolygons(np.concatenate(verts).tolist(), np.concatenate(faces).tolist())
    for i in range(len(p)):
        o = Vector(p[i])
        d = Vector(n[i])
        hit = tree.ray_cast(o - d * 0.012, d, reach)
        out[i] = hit[0] is not None
    return out


def push_out(part, inner, gap=0.004):
    """Moves cloth that dips into what it covers just outside it."""
    tree = BVHTree.FromPolygons(inner.p.tolist(), inner.f.tolist())
    for i in range(len(part.p)):
        co, no, _, d = tree.find_nearest(Vector(part.p[i]), 0.05)
        if co is None:
            continue
        side = (Vector(part.p[i]) - co).dot(no)
        if side < gap:
            part.p[i] = np.array(co + no * gap)


def trim_shoes(clothes):
    """Takes away what trousers hide of the shoes, and lets the hems fall outside the rest."""
    for shoe in clothes:
        if shoe.near >= 1000 or shoe.p[:, 1].max() > 0.6:
            continue
        shoe.normals()
        over = [c for c in clothes if c.near >= 1000 and c.p[:, 1].min() < 0.25]
        if not over:
            continue
        inside = np.zeros(len(shoe.p), bool)
        for c in over:
            tree = BVHTree.FromPolygons(c.p.tolist(), c.f.tolist())
            hem = c.p[c.p[:, 1] < 0.4][:, 1].min()
            for i in np.nonzero(shoe.p[:, 1] > hem + 0.012)[0]:
                # Under the hem when cloth lies all round, however close it is.
                o = Vector(shoe.p[i])
                hits = sum(tree.ray_cast(o, Vector((math.sin(a), 0.0, math.cos(a))), 0.25)[0] is not None for a in np.arange(8) * math.pi / 4)
                inside[i] |= hits >= 5
        gone = inside[shoe.f].all(axis=1)
        shoe.f, shoe.uv, shoe.slot = shoe.f[~gone], shoe.uv[~gone], shoe.slot[~gone]
        rest = Part(shoe.p, shoe.f, shoe.uv, shoe.w, shoe.sheet, shoe.page, shoe.slot, 0, 0)
        for c in over:
            low = np.nonzero(c.p[:, 1] < 0.22)[0]
            tree = BVHTree.FromPolygons(rest.p.tolist(), rest.f.tolist())
            for i in low:
                co, no, _, _ = tree.find_nearest(Vector(c.p[i]), 0.03)
                if co is not None and (Vector(c.p[i]) - co).dot(no) < 0.004:
                    c.p[i] = np.array(co + no * 0.004)


def layers(clothes):
    """What is worn over something else lies outside it, and hides what it covers."""
    big = [c for c in clothes if c.near >= 500 and c.p[:, 1].max() > 0.6]
    for i, c in enumerate(big):
        for d in big[:i]:
            if d.name.split("_skirt")[0] != c.name.split("_skirt")[0]:
                push_out(c, d, 0.006)
        c.normals()
    for i, c in enumerate(big[:-1]):
        over = [d for d in big[i + 1:] if d.name.startswith("own_")]
        if not over or c.name.startswith("own_"):
            continue
        gone = covered(c.p, c.n, over, 0.09)[c.f].all(axis=1)
        c.f, c.uv, c.slot = c.f[~gone], c.uv[~gone], c.slot[~gone]
        c.near, c.mid = max(300, int(c.near * (~gone).mean())), max(120, int(c.mid * (~gone).mean()))
        c.p, c.f, c.w, c.n, c.morph, c.morph_kind = compact(c.p, c.f, c.w, c.n, c.morph, c.morph_kind)


def tuck(parts):
    """After the shapes are made simpler: what lies under cloth goes back under it, so that nothing pokes through."""
    big = [c for c in parts if c.sheet == CLOTH and c.name != "head" and len(c.f) > 60 and c.p[:, 1].max() > 0.6]
    under = [c for c in parts if c.name == "limbs"] + big
    for outer in big:
        tree = BVHTree.FromPolygons(outer.p.tolist(), outer.f.tolist())
        for c in under:
            if c is outer:
                break
            if c.name.split("_skirt")[0] == outer.name.split("_skirt")[0]:
                continue
            for i in range(len(c.p)):
                q = Vector(c.p[i])
                co, no, _, _ = tree.find_nearest(q, 0.03)
                if co is None:
                    continue
                away = (q - co).dot(no)
                # Beyond a hem the nearest cloth is its edge, off to the side: that part is meant to show.
                if away > -0.009 and (q - co - no * away).length < 0.004:
                    c.p[i] = np.array(co - no * 0.009)


def to_mesh(part):
    me = bpy.data.meshes.new("part")
    me.from_pydata(part.p.tolist(), [], part.f.tolist())
    me.materials.clear()
    uv = me.uv_layers.new(name="uv")
    uv.data.foreach_set("uv", part.uv.reshape(-1))
    for k in range(NB // 4):
        a = me.attributes.new("w%d" % k, "FLOAT_COLOR", "POINT")
        a.data.foreach_set("color", part.w[:, k * 4:k * 4 + 4].astype(np.float32).reshape(-1))
    a = me.attributes.new("morph", "FLOAT_VECTOR", "POINT")
    a.data.foreach_set("vector", part.morph.astype(np.float32).reshape(-1))
    a = me.attributes.new("nrm", "FLOAT_VECTOR", "POINT")
    a.data.foreach_set("vector", part.n.astype(np.float32).reshape(-1))
    a = me.attributes.new("mkind", "FLOAT", "POINT")
    a.data.foreach_set("value", part.morph_kind.astype(np.float32))
    a = me.attributes.new("slot", "INT", "FACE")
    a.data.foreach_set("value", part.slot.astype(np.int32))
    return me


def from_mesh(me, like):
    n, m = len(me.vertices), len(me.polygons)
    p = np.empty(n * 3, np.float32)
    me.vertices.foreach_get("co", p)
    me.calc_loop_triangles()
    m = len(me.loop_triangles)
    tri = np.empty(m * 3, np.int32)
    loops = np.empty(m * 3, np.int32)
    poly = np.empty(m, np.int32)
    me.loop_triangles.foreach_get("vertices", tri)
    me.loop_triangles.foreach_get("loops", loops)
    me.loop_triangles.foreach_get("polygon_index", poly)
    uv = np.empty(len(me.loops) * 2, np.float32)
    me.uv_layers["uv"].data.foreach_get("uv", uv)
    w = np.empty((n, NB), np.float32)
    for k in range(NB // 4):
        c = np.empty(n * 4, np.float32)
        me.attributes["w%d" % k].data.foreach_get("color", c)
        w[:, k * 4:k * 4 + 4] = c.reshape(-1, 4)
    slot = np.empty(len(me.polygons), np.int32)
    me.attributes["slot"].data.foreach_get("value", slot)
    out = Part(p.reshape(-1, 3), tri.reshape(-1, 3), uv.reshape(-1, 2)[loops].reshape(-1, 3, 2), w, like.sheet, like.page, slot[poly], like.near, like.mid, like.name)
    c = np.empty(n * 3, np.float32)
    me.attributes["morph"].data.foreach_get("vector", c)
    out.morph = c.reshape(-1, 3).astype(np.float64)
    me.attributes["nrm"].data.foreach_get("vector", c)
    nn = c.reshape(-1, 3).astype(np.float64)
    out.n = nn / np.maximum(np.linalg.norm(nn, axis=1), 1e-9)[:, None]
    k = np.empty(n, np.float32)
    me.attributes["mkind"].data.foreach_get("value", k)
    out.morph_kind = np.round(k)
    return out


def reduce(part, tris, keep=None):
    """The same piece with fewer triangles. keep: 0 to 1 for each point, how much it matters."""
    if len(part.f) <= tris:
        return part
    me = to_mesh(part)
    ob = bpy.data.objects.new("part", me)
    bpy.context.scene.collection.objects.link(ob)
    mod = ob.modifiers.new("less", "DECIMATE")
    mod.ratio = tris / len(part.f)
    if keep is not None:
        g = ob.vertex_groups.new(name="keep")
        for level in range(1, 11):
            idx = np.nonzero(np.round(keep * 10) == level)[0]
            if len(idx):
                g.add(idx.tolist(), level / 10.0, "REPLACE")
        mod.vertex_group = "keep"
        mod.invert_vertex_group = True
        mod.vertex_group_factor = 1.0
    deps = bpy.context.evaluated_depsgraph_get()
    done = bpy.data.meshes.new_from_object(ob.evaluated_get(deps))
    out = from_mesh(done, part)
    bpy.data.objects.remove(ob)
    bpy.data.meshes.remove(me)
    bpy.data.meshes.remove(done)
    return out


def unit(a):
    return a / max(np.linalg.norm(a), 1e-12)


def frame_to(d, axis_from, target_d, target_axis):
    """The turn that takes direction d to target_d and axis_from (squared up to it) to target_axis."""
    d = unit(d)
    a = unit(axis_from - d * axis_from.dot(d))
    src = np.column_stack([d, a, np.cross(d, a)])
    dst = np.column_stack([target_d, target_axis, np.cross(target_d, target_axis)])
    return dst @ src.T


def skeleton(v, floor):
    """Where each bone sits, and how to turn it from the pose it was modelled in to standing with arms hanging."""
    raw = mh.joints(v)
    J = {k: mh.to_game(p, floor) for k, p in raw.items()}
    pos = np.array([J[b[2]] for b in mh.BONES])
    fix = np.array([np.eye(3)] * NB)
    down, x, z = np.array([0, -1.0, 0]), np.array([1.0, 0, 0]), np.array([0, 0, 1.0])
    for s, l in (("L", "l"), ("R", "r")):
        sh, el, wr = J[l + "-shoulder"], J[l + "-elbow"], J[l + "-hand"]
        # Arms that hang pull the shoulders down with them.
        drop = math.radians(15.0) * (1.0 if s == "L" else -1.0)
        fix[B["clav" + s]] = np.array([[math.cos(drop), -math.sin(drop), 0], [math.sin(drop), math.cos(drop), 0], [0, 0, 1.0]])
        hinge = np.cross(el - sh, wr - el)
        fix[B["uarm" + s]] = frame_to(el - sh, hinge, down, x)
        fix[B["farm" + s]] = frame_to(wr - el, hinge, down, x)
        across = J[l + "-finger-5-1"] - J[l + "-finger-2-1"]
        k1, k2, k4 = J[l + "-finger-3-1"], J[l + "-finger-3-2"], J[l + "-finger-3-4"]
        fix[B["hand" + s]] = frame_to(k1 - wr, across, down, z)
        fix[B["fing" + s]] = frame_to(k2 - k1, across, down, z)
        fix[B["tips" + s]] = frame_to(k4 - k2, across, down, z)
        fix[B["thumb" + s]] = fix[B["hand" + s]]
        turn = fix[B["hand" + s]] @ fix[B["farm" + s]].T
        roll = math.atan2(turn[0, 2], turn[2, 2]) * 0.5
        c, q = math.cos(roll), math.sin(roll)
        fix[B["twist" + s]] = np.array([[c, 0, q], [0, 1, 0], [-q, 0, c]]) @ fix[B["farm" + s]]
        hip, kn, an = J[l + "-upper-leg"], J[l + "-knee"], J[l + "-ankle"]
        fix[B["thigh" + s]] = frame_to(kn - hip, x, down, x)
        fix[B["calf" + s]] = frame_to(an - kn, x, down, x)
    return pos, fix, J


def face_morphs(look_, idx, floor):
    """How the skin moves to shut the eyes and to open the mouth."""
    n = len(mh.base().verts)
    lid, mouth = np.zeros((n, 3)), np.zeros((n, 3))
    race = max(look_["race"], key=look_["race"].get)
    for side in ("left", "right"):
        i, d = mh.target("expression/units/%s/eye-%s-closure" % (race, side))
        lid[i] += d
    for rel, k in (("mouth-open", 0.55), ("mouth-part-later", 0.3)):
        i, d = mh.target("expression/units/%s/%s" % (race, rel))
        mouth[i] += d * k
    s = np.array([-0.1, 0.1, -0.1])
    lid, mouth = lid * s, mouth * s
    a, b = np.linalg.norm(lid, axis=1), np.linalg.norm(mouth, axis=1)
    kind = np.where((a > b) & (a > 2e-4), 1.0, np.where(b > 2e-4, 2.0, 0.0))
    morph = np.where(kind[:, None] == 1.0, lid, np.where(kind[:, None] == 2.0, mouth, 0.0))
    return morph, kind


def assemble(name):
    who = cast.CAST[name]
    look_ = who["look"]
    v = mh.ease_hands(mh.body(look_))
    floor = mh.floor_of(v)
    pos, fix, J = skeleton(v, floor)
    base = mh.base()
    game = mh.to_game(v, floor)
    parts = []
    clothes = []
    wear = who["wear"]
    big = [n for n in wear if n in wd.GARMENTS and wd.GARMENTS[n]["size"] < 4]
    for n in wear:
        if n in wd.GARMENTS:
            small = wd.GARMENTS[n]["size"] == 4
            near, mid = (900, 200) if small else (3300 // max(len(big), 1) + 300, 1100 // max(len(big), 1))
            clothes.append(garment_part(n, v, floor, near, mid))
        else:
            clothes += own_cloth.make(n, v, floor, game, J, Part, CLOTH, PAGES)
    # Skin that no cloth covers.
    body = np.array([g == "body" for g in base.groups])
    hide = np.zeros(len(v), bool)
    for n in wear:
        if n in wd.GARMENTS:
            hide |= mh.worn(n).delete
    f, uv, _ = triangles(base.faces, base.fuv, base.uvs, body)
    whole = Part(game, f, uv, mh.base_weights(), SKIN, wd.SKINS.index(who["skin"]), wd.SLOT_ID["skin"], 0, 0, "skin")
    whole.normals()
    for c in clothes:
        push_out(c, whole, 0.003 if c.near < 1000 else 0.004)
        c.normals()
    layers(clothes)
    trim_shoes(clothes)
    for c in clothes:
        if c.near >= 1000:
            even_hems(c, J["neck"][1] - 0.12)
        c.normals()
    used = np.unique(f)
    under = np.zeros(len(v), bool)
    neck_y = J["neck"][1]
    test = used[~hide[used]]
    under[test] = covered(game[test], whole.n[test], clothes)
    under[game[:, 1] > neck_y - 0.02] = False
    hide[game[:, 1] > neck_y - 0.02] = False
    hide |= under
    # Keep a margin of skin under every edge.
    hf = hide[f].all(axis=1)
    f, uv = f[~hf], uv[~hf]
    morph, kind = face_morphs(look_, used, floor)
    uv2, head = skin_uv(uv)
    whole.normals()
    centre = game[f].mean(axis=1)
    # The inside of the mouth and what lies behind the eyes is never seen.
    for sel, near, mid, label in ((centre[:, 1] > neck_y - 0.05, 3000, 700, "head"), (centre[:, 1] <= neck_y - 0.05, 2200, 420, "limbs")):
        if label == "limbs":
            hands = np.abs(centre[:, 0]) > abs(J["l-hand"][0]) - 0.03
            groups = [(sel & hands, 1150, 220, "hands"), (sel & ~hands, 900, 220, "limbs")]
        else:
            groups = [(sel, near, mid, label)]
        for s, a, b, lab in groups:
            if not s.any():
                continue
            pp, ff, ww, mm, kk, nn = compact(game, f[s], mh.base_weights(), morph, kind, whole.n)
            part = Part(pp, ff, uv2[s], ww, SKIN, wd.SKINS.index(who["skin"]), wd.SLOT_ID["skin"], a, b, lab)
            part.morph, part.morph_kind, part.n = mm, kk, nn
            parts.append(part)
    parts += clothes
    # Eyes
    eye = mh.worn("low-poly")
    p = mh.to_game(eye.fit(v), floor)
    ff, uu, _ = triangles(eye.obj.faces, eye.obj.fuv, eye.obj.uvs, np.ones(len(eye.obj.faces), bool))
    x, y, s = own_cloth.BOXES["eye"]
    q = np.dstack([x + uu[..., 0] * s, y + (1.0 - uu[..., 1]) * s])
    w = np.zeros((len(p), NB))
    left = p[:, 0] < 0
    w[left, B["eyeL"]] = 1.0
    w[~left, B["eyeR"]] = 1.0
    part = Part(p, ff, q, w, EYE, PAGES, wd.SLOT_ID["iris"], 172, 110, "eyes")
    part.normals()
    parts.append(part)
    # Brows, lashes and hair
    cells = wd.BROWS + wd.LASHES
    for n, near, mid in ((who["brow"], 90, 40), (who.get("lash", "eyelashes01"), 260, 0)):
        g = mh.worn(n)
        p = mh.to_game(g.fit(v), floor)
        ff, uu, _ = triangles(g.obj.faces, g.obj.fuv, g.obj.uvs, np.ones(len(g.obj.faces), bool))
        k = cells.index(n)
        q = np.dstack([(k % 4 + uu[..., 0]) / 4, (k // 4 + 1.0 - uu[..., 1]) / 4])
        part = Part(p, ff, q, head_weights(p, J), HAIR, len(wd.HAIR), wd.SLOT_ID["hair"], near, mid, n)
        if n in wd.LASHES:
            i = nearest_index(p, game, kind == 1.0)
            part.morph, part.morph_kind = morph[i], np.ones(len(p))
        part.normals()
        # A brow lies flat on the face: it takes the light the skin does.
        part.n = whole.n[nearest_index(p, game, np.isin(np.arange(len(game)), used))]
        parts.append(part)
    if who.get("hair"):
        g = mh.worn(who["hair"])
        hat = [c for c in clothes if c.name in ("own_hood", "own_beanie")]
        p = mh.to_game(g.fit(v), floor)
        ff, uu, _ = triangles(g.obj.faces, g.obj.fuv, g.obj.uvs, np.ones(len(g.obj.faces), bool))
        q = np.dstack([uu[..., 0], 1.0 - uu[..., 1]])
        part = Part(p, ff, q, head_weights(p, J), HAIR, wd.HAIR.index(who["hair"]), wd.SLOT_ID["hair"], 2600, 620, "hair")
        part.normals()
        if hat or who.get("cap"):
            # Under a hat only what hangs below it is left.
            at = hat[0].p if hat else clothes[[c.name for c in clothes].index(who["cap"])].p
            low = at[:, 1].min() + (0.01 if hat and hat[0].name == "own_beanie" else 0.0)
            if hat and hat[0].name == "own_hood":
                gone = np.ones(len(part.f), bool)
            else:
                gone = part.p[part.f][..., 1].max(axis=1) > low + 0.02
            part.f, part.uv, part.slot = part.f[~gone], part.uv[~gone], part.slot[~gone]
            if len(part.f) < 20:
                return parts, pos, fix, J
        parts.append(part)
    return parts, pos, fix, J


def nearest_index(p, q, mask):
    from mathutils.kdtree import KDTree
    idx = np.nonzero(mask)[0]
    t = KDTree(len(idx))
    for i in idx:
        t.insert(q[i], int(i))
    t.balance()
    return np.array([t.find(a)[1] for a in p], np.int64)


def head_weights(p, J):
    """Hair goes with the head; where it is long, its ends lie on the back."""
    w = np.zeros((len(p), NB))
    k = np.clip((J["neck"][1] + 0.03 - p[:, 1]) / 0.12, 0.0, 0.85)
    w[:, B["head"]] = 1.0 - k
    w[:, B["chest"]] = k
    return w


def edges(part):
    """Which points lie on an open edge."""
    e = np.sort(np.concatenate([part.f[:, [0, 1]], part.f[:, [1, 2]], part.f[:, [2, 0]]]), axis=1)
    lone, count = np.unique(e, axis=0, return_counts=True)
    out = np.zeros(len(part.p), bool)
    out[lone[count == 1].ravel()] = True
    return out


def even_hems(part, below, rounds=6):
    """Pushing cloth outward leaves its open edges wavy: evens those below a height, each along its own line."""
    e = np.sort(np.concatenate([part.f[:, [0, 1]], part.f[:, [1, 2]], part.f[:, [2, 0]]]), axis=1)
    lone, count = np.unique(e, axis=0, return_counts=True)
    lone = lone[count == 1]
    n = np.bincount(lone.ravel(), minlength=len(part.p))
    on = (n == 2) & (part.p[:, 1] < below)
    for _ in range(rounds):
        total = np.zeros_like(part.p)
        np.add.at(total, lone[:, 0], part.p[lone[:, 1]])
        np.add.at(total, lone[:, 1], part.p[lone[:, 0]])
        part.p[on] = part.p[on] * 0.5 + total[on] / 2.0 * 0.5


def shade(parts, rays=40, reach=0.22):
    """How much sky each point sees past the rest of the person: 1 open, 0 shut in."""
    verts, faces, base = [], [], 0
    for c in parts:
        if c.sheet == HAIR and c.name != "hair":
            continue
        verts.append(c.p)
        faces.append(c.f + base)
        base += len(c.p)
    tree = BVHTree.FromPolygons(np.concatenate(verts).tolist(), np.concatenate(faces).tolist())
    rng = np.random.default_rng(5)
    dirs = rng.normal(size=(rays, 3))
    dirs /= np.linalg.norm(dirs, axis=1)[:, None]
    for c in parts:
        ao = np.ones(len(c.p))
        for i in range(len(c.p)):
            n = c.n[i]
            o = c.p[i] + n * 0.006
            got = tot = 0.0
            for d in dirs:
                k = float(d @ n)
                if k < 0.0:
                    d, k = -d, -k
                k += 0.05
                tot += k
                hit = tree.ray_cast(o, d, reach)
                if hit[0] is not None:
                    got += k * (1.0 - hit[3] / reach)
            ao[i] = 1.0 - got / tot
        c.ao = ao


def corners(parts):
    """All pieces as one list of points for the graphics card: split where texture places differ."""
    out = {k: [] for k in ("p", "n", "uv", "code", "bones", "weights", "morph", "tan")}
    index, base = [], 0
    for c in parts:
        fi = c.f.reshape(-1)
        uv = c.uv.reshape(-1, 2)
        slot = np.repeat(c.slot, 3)
        key = np.column_stack([fi, np.round(uv * 8192).astype(np.int64), slot])
        _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
        inv = inv.reshape(-1)
        vi = fi[first]
        tan = tangents(c, inv, len(first), vi)
        order = np.argsort(-c.w[vi], axis=1)[:, :4]
        wt = np.take_along_axis(c.w[vi], order, axis=1)
        wt = np.maximum(wt, 0.0)
        wt[wt < 0.02] = 0.0
        wt /= np.maximum(wt.sum(axis=1), 1e-9)[:, None]
        q = np.round(wt * 255).astype(np.int64)
        q[:, 0] += 255 - q.sum(axis=1)
        out["p"].append(c.p[vi])
        out["n"].append(c.n[vi])
        out["uv"].append(uv[first])
        ao = np.clip(c.ao[vi], 0, 1) * 255
        out["code"].append(np.column_stack([np.full(len(vi), c.page), np.full(len(vi), c.sheet), slot[first], ao]).astype(np.uint8))
        out["bones"].append(order.astype(np.uint8))
        out["weights"].append(q.astype(np.uint8))
        out["morph"].append(np.column_stack([c.morph[vi], c.morph_kind[vi]]))
        out["tan"].append(tan)
        # Godot draws the side on which the corners run clockwise.
        index.append(inv.reshape(-1, 3)[:, [0, 2, 1]] + base)
        base += len(first)
    res = {k: np.concatenate(a) for k, a in out.items()}
    res["index"] = np.concatenate(index)
    return res


def tangents(c, inv, count, vi):
    p = c.p[c.f]
    uv = c.uv
    e1, e2 = p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]
    d1, d2 = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
    r = np.where(np.abs(det) > 1e-14, 1.0 / np.where(np.abs(det) > 1e-14, det, 1.0), 0.0)[:, None]
    t = (e1 * d2[:, 1:2] - e2 * d1[:, 1:2]) * r
    b = (e2 * d1[:, 0:1] - e1 * d2[:, 0:1]) * r
    ts, bs = np.zeros((count, 3)), np.zeros((count, 3))
    for k in range(3):
        np.add.at(ts, inv.reshape(-1, 3)[:, k], t)
        np.add.at(bs, inv.reshape(-1, 3)[:, k], b)
    n = c.n[vi]
    ts -= n * (ts * n).sum(axis=1)[:, None]
    l = np.linalg.norm(ts, axis=1)
    bad = l < 1e-10
    ts[bad] = np.cross(n[bad], [0.0, 1.0, 0.01])
    ts /= np.maximum(np.linalg.norm(ts, axis=1), 1e-12)[:, None]
    # v runs down the page here, and the normal maps are drawn with up as positive.
    hand = np.where((np.cross(n, ts) * bs).sum(axis=1) < 0.0, 1.0, -1.0)
    return np.column_stack([ts, hand])


def solid(c, size):
    """A part as a closed body: openings of clothes are covered over, and the thin sheets of hair get some thickness.
    Without it the skin laid round them would have an inside and holes."""
    if c.sheet == HAIR:
        # Every triangle becomes a flat box of its own; the skin laid round them joins them up.
        q = c.p[c.f]
        n = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0])
        l = np.linalg.norm(n, axis=1)
        q, n = q[l > 1e-9], n[l > 1e-9] / l[l > 1e-9][:, None]
        off = n[:, None, :] * size * 0.6
        v = np.concatenate([q + off, q - off], 1).reshape(-1, 3)
        f = []
        for i in range(0, len(v), 6):
            f += [(i, i + 1, i + 2), (i + 5, i + 4, i + 3), (i, i + 3, i + 4, i + 1), (i + 1, i + 4, i + 5, i + 2), (i + 2, i + 5, i + 3, i)]
        return v, f
    import bmesh
    bm = bmesh.new()
    vs = [bm.verts.new(q) for q in c.p.tolist()]
    for a in c.f.tolist():
        if len(set(a)) == 3 and not bm.faces.get([vs[i] for i in a]):
            bm.faces.new([vs[i] for i in a])
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    if c.name.startswith("own_") and c.name.endswith("_skirt"):
        # The lower half of a coat is open in front from top to bottom.
        made = bmesh.ops.convex_hull(bm, input=list(bm.verts))
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f not in set(g for g in made["geom"] if isinstance(g, bmesh.types.BMFace))], context="FACES_ONLY")
        bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.verts.index_update()
    v = np.array([q.co[:] for q in bm.verts])
    f = [tuple(q.index for q in g.verts) for g in bm.faces]
    bm.free()
    return v, f


def far_shape(parts, size, tris, neck):
    """One closed skin round the whole person, for the distance: three corners a triangle, each with its own colours."""
    keep = [c for c in parts if c.name not in wd.BROWS + wd.LASHES and c.sheet != EYE]
    verts, faces, base, owner = [], [], 0, []
    for k, c in enumerate(keep):
        verts.append(c.p)
        faces.append(c.f + base)
        owner += [(k, i) for i in range(len(c.f))]
        base += len(c.p)
    vv, ff = np.concatenate(verts), np.concatenate(faces)
    sv, sf, base = [], [], 0
    for c in keep:
        v, f = solid(c, size)
        sv += v.tolist()
        sf += [tuple(i + base for i in g) for g in f]
        base += len(v)
    me = bpy.data.meshes.new("far")
    me.from_pydata(sv, [], sf)
    ob = bpy.data.objects.new("far", me)
    bpy.context.scene.collection.objects.link(ob)
    m = ob.modifiers.new("skin", "REMESH")
    m.mode = "VOXEL"
    m.voxel_size = size
    deps = bpy.context.evaluated_depsgraph_get()
    skin = bpy.data.meshes.new_from_object(ob.evaluated_get(deps))
    # The head is made larger while triangles are taken out, so that more of them are left there.
    ys = np.linspace(-0.5, 2.6, 4000)
    up = np.clip((ys - neck[1]) / 0.09, 0, 1)
    grow = 1.0 + 0.8 * up * up * (3 - 2 * up)
    high = neck[1] + (ys - neck[1]) * grow
    p = np.empty(len(skin.vertices) * 3, np.float32)
    skin.vertices.foreach_get("co", p)
    p = p.reshape(-1, 3).astype(np.float64)
    g = np.interp(p[:, 1], ys, grow)
    p = np.stack([neck[0] + (p[:, 0] - neck[0]) * g, np.interp(p[:, 1], ys, high), neck[2] + (p[:, 2] - neck[2]) * g], 1)
    skin.vertices.foreach_set("co", p.astype(np.float32).ravel())
    skin.update()
    small = bpy.data.objects.new("less", skin)
    bpy.context.scene.collection.objects.link(small)
    m = small.modifiers.new("less", "DECIMATE")
    m.ratio = min(1.0, tris / max(len(skin.polygons) * 2, 1))
    deps = bpy.context.evaluated_depsgraph_get()
    done = bpy.data.meshes.new_from_object(small.evaluated_get(deps))
    done.calc_loop_triangles()
    p = np.empty(len(done.vertices) * 3, np.float32)
    done.vertices.foreach_get("co", p)
    p = p.reshape(-1, 3).astype(np.float64)
    y = np.interp(p[:, 1], high, ys)
    g = np.interp(y, ys, grow)
    p = np.stack([neck[0] + (p[:, 0] - neck[0]) / g, y, neck[2] + (p[:, 2] - neck[2]) / g], 1)
    t = np.empty(len(done.loop_triangles) * 3, np.int32)
    done.loop_triangles.foreach_get("vertices", t)
    t = t.reshape(-1, 3)
    for o in (ob, small):
        bpy.data.objects.remove(o)
    for o in (me, skin, done):
        bpy.data.meshes.remove(o)
    tree = BVHTree.FromPolygons(vv.tolist(), ff.tolist())
    # Rounded shading from the coarse shape itself.
    fn = np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]])
    nn = np.zeros_like(p)
    for k in range(3):
        np.add.at(nn, t[:, k], fn)
    nn /= np.maximum(np.linalg.norm(nn, axis=1), 1e-12)[:, None]
    w = np.zeros((len(p), NB))
    ao = np.ones(len(p))
    for i in range(len(p)):
        _, _, f, _ = tree.find_nearest(Vector(p[i]))
        k, j = owner[f]
        c = keep[k]
        w[i] = c.w[c.f[j]].mean(axis=0)
        ao[i] = c.ao[c.f[j]].mean()
    tri = []
    fl = fn / np.maximum(np.linalg.norm(fn, axis=1), 1e-12)[:, None]
    for a, out in zip(t, fl):
        # Asked from a little outside, so that the outermost layer answers: hair, not the head under it.
        mid = p[a].mean(axis=0) + out * size
        votes = {}
        for q in (mid, (mid * 2 + p[a[0]]) / 3, (mid * 2 + p[a[1]]) / 3, (mid * 2 + p[a[2]]) / 3):
            _, _, f, _ = tree.find_nearest(Vector(q))
            k, j = owner[f]
            c = keep[k]
            votes.setdefault((c.sheet, c.page, int(c.slot[j])), []).append(c.uv[j].mean(axis=0))
        (sheet, page, slot), uvs = max(votes.items(), key=lambda kv: len(kv[1]))
        tri.append((sheet, page, slot, np.mean(uvs, axis=0)))
    return p, nn, w, ao, t, tri


def far_corners(shape, tris):
    p, nn, w, ao, t, tri = shape
    n = tris * 3
    out = {k: np.zeros((n, c), np.float32) for k, c in (("p", 3), ("n", 3), ("uv", 2))}
    code = np.zeros((n, 4), np.uint8)
    bones = np.zeros((n, 4), np.uint8)
    weights = np.zeros((n, 4), np.uint8)
    m = min(len(t), tris)
    for i in range(m):
        sheet, page, slot, uv = tri[i]
        for k, c in enumerate((0, 2, 1)):
            j = t[i][c]
            o = i * 3 + k
            out["p"][o], out["n"][o], out["uv"][o] = p[j], nn[j], uv
            code[o] = (page, sheet, slot, int(np.clip(ao[j], 0, 1) * 255))
            order = np.argsort(-w[j])[:4]
            ww = w[j][order]
            q = np.round(ww / ww.sum() * 255).astype(int)
            q[0] += 255 - q.sum()
            bones[o], weights[o] = order, q
    out.update(code=code, bones=bones, weights=weights)
    return out, m


FAR = [(520, 0.02), (170, 0.032)]


def write(name, folder):
    parts, pos, fix, J = assemble(name)
    near, mid = [], []
    for c in parts:
        keep = None
        if c.name == "head":
            # The front of the face matters most, then the ears.
            eye = J["l-eye"]
            front = np.clip((-(c.p[:, 2] - eye[2]) + 0.05) / 0.05, 0, 1) * np.clip((c.p[:, 1] - J["neck"][1] - 0.02) / 0.04, 0, 1)
            keep = 0.15 + 0.6 * front
        elif c.sheet == CLOTH:
            # Hems, cuffs and collars show most: a ragged edge is seen before a coarse fold.
            keep = np.where(edges(c), 0.9, 0.2)
        near.append(reduce(c, c.near, keep))
        if c.mid:
            mid.append(reduce(c, c.mid, keep))
    tuck(near)
    tuck(mid)
    shade(near)
    shade(mid, 20)
    head = {"name": name, "tags": cast.CAST[name].get("tags", []), "gender": cast.CAST[name]["look"]["gender"], "age": cast.CAST[name]["look"]["age"],
            "fair": cast.CAST[name]["look"]["race"].get("caucasian", 0.0) / sum(cast.CAST[name]["look"]["race"].values()),
            "tall": float(max(c.p[:, 1].max() for c in near)), "joints": pos.tolist(), "fix": fix.tolist(), "arrays": [], "far": []}
    blob = b""

    def put(level, key, a):
        nonlocal blob
        a = np.ascontiguousarray(a)
        head["arrays"].append([level, key, str(a.dtype), list(a.shape), len(blob)])
        blob += a.tobytes()

    for level, group in enumerate((near, mid)):
        c = corners(group)
        for k in ("p", "n", "uv", "morph", "tan"):
            put(level, k, c[k].astype(np.float32))
        for k in ("code", "bones", "weights"):
            put(level, k, c[k])
        put(level, "index", c["index"].astype(np.int32))
        print("  %s level %d: %d points, %d triangles" % (name, level, len(c["p"]), len(c["index"])), {x.name: len(x.f) for x in group})
    for i, (tris, size) in enumerate(FAR):
        c, m = far_corners(far_shape(near, size, tris, J["neck"]), tris)
        for k, a in c.items():
            put(2 + i, k, a)
        head["far"].append(m)
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, name + ".json"), "w") as f:
        json.dump(head, f)
    with open(os.path.join(folder, name + ".bin"), "wb") as f:
        f.write(blob)


def main():
    args = sys.argv[sys.argv.index("--") + 1:]
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o)
    names = args[1:] or list(cast.CAST)
    for n in names:
        write(n, args[0])


main()
