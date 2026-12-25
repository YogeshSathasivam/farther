"""Reads the CC0 MakeHuman originals: the base mesh, body shapes, skins, hair and clothes.

Lengths come out in metres, Y up, the person facing -Z with the soles of their feet at Y = 0, as in the game.
"""
import functools
import glob
import os

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
SRC = os.path.join(ROOT, "assets", "_downloads", "makehuman")
RACES = ["african", "asian", "caucasian"]
AGES = [("baby", 0.0), ("child", 0.1875), ("young", 0.5), ("old", 1.0)]

# The game's skeleton. Each bone: name, parent, joint it turns about, joint it points at.
BONES = [
    ("pelvis", None, "pelvis", "spine-3"),
    ("spine1", "pelvis", "spine-3", "spine-2"),
    ("spine2", "spine1", "spine-2", "spine-1"),
    ("chest", "spine2", "spine-1", "neck"),
    ("neck", "chest", "neck", "head"),
    ("head", "neck", "head", "head-2"),
    ("eyeL", "head", "l-eye", None),
    ("eyeR", "head", "r-eye", None),
]
for _s, _l in (("L", "l"), ("R", "r")):
    BONES += [
        ("clav" + _s, "chest", _l + "-clavicle", _l + "-shoulder"),
        ("uarm" + _s, "clav" + _s, _l + "-shoulder", _l + "-elbow"),
        ("farm" + _s, "uarm" + _s, _l + "-elbow", _l + "-hand"),
        ("twist" + _s, "farm" + _s, _l + "-elbow", _l + "-hand"),
        ("hand" + _s, "farm" + _s, _l + "-hand", _l + "-finger-3-1"),
        ("fing" + _s, "hand" + _s, _l + "-finger-3-1", _l + "-finger-3-2"),
        ("tips" + _s, "fing" + _s, _l + "-finger-3-2", _l + "-finger-3-4"),
        ("thumb" + _s, "hand" + _s, _l + "-finger-1-2", _l + "-finger-1-4"),
    ]
for _s, _l in (("L", "l"), ("R", "r")):
    BONES += [
        ("thigh" + _s, "pelvis", _l + "-upper-leg", _l + "-knee"),
        ("calf" + _s, "thigh" + _s, _l + "-knee", _l + "-ankle"),
        ("foot" + _s, "calf" + _s, _l + "-ankle", _l + "-foot-1"),
        ("toe" + _s, "foot" + _s, _l + "-foot-1", _l + "-foot-2"),
    ]
BONE_NAMES = [b[0] for b in BONES]
BONE_ID = {n: i for i, n in enumerate(BONE_NAMES)}


def _to_ours(name):
    """Which of our bones carries the weight of one of MakeHuman's."""
    side = name[-1] if name[-2:] in (".L", ".R") else ""
    n = name[:-2] if side else name
    if n.startswith("breast") or n in ("spine01", "spine02"):
        return "chest"
    if n == "spine03":
        return "spine2"
    if n == "spine04":
        return "spine1"
    if n in ("spine05", "root", "pelvis"):
        return "pelvis"
    if n in ("neck01", "neck02", "neck03"):
        return "neck"
    if n == "eye":
        return "eye" + side
    if n in ("clavicle", "shoulder01"):
        return "clav" + side
    if n.startswith("upperarm"):
        return "uarm" + side
    if n == "lowerarm01":
        return "farm" + side
    if n == "lowerarm02":
        return "twist" + side
    if n == "wrist" or n.startswith("metacarpal"):
        return "hand" + side
    if n.startswith("finger1-"):
        return "hand" + side if n == "finger1-1" else "thumb" + side
    if n.startswith("finger"):
        return ("fing" if n.endswith("-1") else "tips") + side
    if n.startswith("upperleg"):
        return "thigh" + side
    if n.startswith("lowerleg"):
        return "calf" + side
    if n == "foot":
        return "foot" + side
    if n.startswith("toe"):
        return "toe" + side
    return "head"


class Obj:
    def __init__(self, path):
        verts, uvs, faces, fuv, groups = [], [], [], [], []
        group = ""
        with open(path, errors="ignore") as f:
            for line in f:
                p = line.split()
                if not p:
                    continue
                if p[0] == "v":
                    verts.append([float(a) for a in p[1:4]])
                elif p[0] == "vt":
                    uvs.append([float(a) for a in p[1:3]])
                elif p[0] == "g":
                    group = p[1] if len(p) > 1 else ""
                elif p[0] == "f":
                    c = [q.split("/") for q in p[1:]]
                    vi = [int(q[0]) - 1 for q in c]
                    ti = [int(q[1]) - 1 if len(q) > 1 and q[1] else 0 for q in c]
                    faces.append(vi)
                    fuv.append(ti)
                    groups.append(group)
        self.verts = np.array(verts, np.float64)
        self.uvs = np.array(uvs if uvs else [[0.0, 0.0]], np.float64)
        self.faces = faces
        self.fuv = fuv
        self.groups = groups


@functools.lru_cache(None)
def base():
    return Obj(os.path.join(SRC, "base", "3dobjs", "base.obj"))


@functools.lru_cache(None)
def target(rel):
    path = os.path.join(SRC, "base", "targets", rel + ".target")
    if not os.path.exists(path):
        raise FileNotFoundError(rel)
    idx, d = [], []
    with open(path, errors="ignore") as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            p = line.split()
            if len(p) < 4:
                continue
            idx.append(int(p[0]))
            d.append([float(p[1]), float(p[2]), float(p[3])])
    return np.array(idx, np.int64), np.array(d, np.float64).reshape(-1, 3)


def _three(v, names):
    lo, mid, hi = names
    if v < 0.5:
        return [(lo, 1.0 - v * 2.0), (mid, v * 2.0)]
    return [(hi, v * 2.0 - 1.0), (mid, 2.0 - v * 2.0)]


def _ages(years):
    """MakeHuman's age scale: 1 year at 0, 25 at the middle, 90 at the end."""
    v = (years - 1.0) / 48.0 if years < 25.0 else 0.5 + (years - 25.0) / 130.0
    v = min(max(v, 0.0), 1.0)
    for (na, a), (nb, b) in zip(AGES, AGES[1:]):
        if v <= b:
            t = (v - a) / (b - a)
            return [(na, 1.0 - t), (nb, t)]
    return [("old", 1.0)]


def body(look):
    """The base mesh shaped for one person. look: gender 0 to 1 (1 male), age in years, muscle, weight, height,
    proportions 0 to 1, race {name: share}, extra {target: amount}. Raw units and axes of the originals."""
    v = base().verts.copy()

    def put(rel, w):
        if abs(w) < 1e-4:
            return
        i, d = target(rel)
        v[i] += d * w

    genders = [("female", 1.0 - look["gender"]), ("male", look["gender"])]
    ages = _ages(look["age"])
    muscles = _three(look.get("muscle", 0.5), ("minmuscle", "averagemuscle", "maxmuscle"))
    weights = _three(look.get("weight", 0.5), ("minweight", "averageweight", "maxweight"))
    heights = _three(look.get("height", 0.5), ("minheight", None, "maxheight"))
    props = _three(look.get("proportions", 0.5), ("uncommonproportions", None, "idealproportions"))
    race = look["race"]
    total = sum(race.values())
    for g, wg in genders:
        for a, wa in ages:
            for r, wr in race.items():
                put("macrodetails/%s-%s-%s" % (r, g, a), wg * wa * wr / total)
            for m, wm in muscles:
                for w, ww in weights:
                    k = wg * wa * wm * ww
                    if k < 1e-4:
                        continue
                    put("macrodetails/universal-%s-%s-%s-%s" % (g, a, m, w), k)
                    for h, wh in heights:
                        if h:
                            put("macrodetails/height/%s-%s-%s-%s-%s" % (g, a, m, w, h), k * wh)
                    for p, wp in props:
                        if p and a in ("young", "old", "child"):  # none are drawn for the very youngest
                            put("macrodetails/proportions/%s-%s-%s-%s-%s" % (g, a, m, w, p), k * wp)
                    if g == "female" and a in ("young", "old") and "cup" in look:
                        for c, wc in _three(look["cup"], ("mincup", "averagecup", "maxcup")):
                            name = "breast/female-%s-%s-%s-%s-averagefirmness" % (a, m, w, c)
                            if os.path.exists(os.path.join(SRC, "base", "targets", name + ".target")):
                                put(name, k * wc)
    for rel, w in look.get("extra", {}).items():
        if "{lr}" in rel:
            put(rel.replace("{lr}", "l"), w)
            put(rel.replace("{lr}", "r"), w)
        else:
            put(rel, w)
    return v


def to_game(p, floor):
    """From the originals' decimetres facing +Z to metres facing -Z."""
    q = np.asarray(p, np.float64)
    out = np.empty_like(q)
    out[..., 0] = -q[..., 0] * 0.1
    out[..., 1] = (q[..., 1] - floor) * 0.1
    out[..., 2] = -q[..., 2] * 0.1
    return out


@functools.lru_cache(None)
def _group_verts():
    out = {}
    b = base()
    for f, g in zip(b.faces, b.groups):
        out.setdefault(g, set()).update(f)
    return {g: np.array(sorted(s)) for g, s in out.items()}


def group_verts(name):
    return _group_verts()[name]


def floor_of(v):
    return v[group_verts("body"), 1].min()


def joints(v):
    """The middle of each joint marker of a shaped body, in its own units."""
    return {g[6:]: v[i].mean(axis=0) for g, i in _group_verts().items() if g.startswith("joint-")}


@functools.lru_cache(None)
def _source_weights():
    import json
    with open(os.path.join(SRC, "base", "rigs", "default_weights.mhw")) as f:
        return json.load(f)["weights"]


def ease_hands(v):
    """The model's fingers are spread wide. Brings them together the way a hand at rest has them."""
    v = v.copy()
    src = _source_weights()
    for side, l in (("L", "l"), ("R", "r")):
        J = joints(v)
        middle = J[l + "-finger-3-2"] - J[l + "-finger-3-1"]
        middle /= np.linalg.norm(middle)
        turns = []
        for f, share in ((1, 0.30), (2, 0.8), (4, 0.8), (5, 0.8)):
            at = J["%s-finger-%d-%d" % (l, f, 1 if f > 1 else 2)]
            d = J["%s-finger-%d-%d" % (l, f, 2 if f > 1 else 3)] - at
            d /= np.linalg.norm(d)
            axis = np.cross(d, middle)
            n = np.linalg.norm(axis)
            a = np.arcsin(min(n, 1.0)) * share
            axis /= max(n, 1e-9)
            k = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
            turns.append((f, at, np.eye(3) + np.sin(a) * k + (1 - np.cos(a)) * k @ k))
        for f, at, m in turns:
            w = np.zeros(len(v))
            for name, pairs in src.items():
                if name.startswith("finger%d-" % f) and name.endswith("." + side) and not (f == 1 and name.startswith("finger1-1")):
                    for i, a in pairs:
                        w[int(i)] += a
            w = np.clip(w, 0.0, 1.0)
            for g, i in _group_verts().items():
                if g.startswith("joint-%s-finger-%d-" % (l, f)) and not g.endswith("-1"):
                    w[i] = 1.0
            v += (((v - at) @ m.T + at) - v) * w[:, None]
    return v


@functools.lru_cache(None)
def base_weights():
    """Weights of every base vertex on our bones: array (vertices, bones)."""
    src = _source_weights()
    w = np.zeros((len(base().verts), len(BONES)), np.float64)
    for name, pairs in src.items():
        b = BONE_ID[_to_ours(name)]
        for i, a in pairs:
            w[int(i), b] += a
    s = w.sum(axis=1)
    lost = s < 1e-6
    w[lost, BONE_ID["pelvis"]] = 1.0
    s[lost] = 1.0
    return w / s[:, None]


class Worn:
    """Something that is fitted to the body: clothes, hair, eyes, brows, lashes, glasses."""

    def __init__(self, folder):
        self.name = os.path.basename(folder)
        self.folder = folder
        path = sorted(glob.glob(os.path.join(folder, "*.mhclo")))[0]
        idx, w, off = [], [], []
        self.delete = np.zeros(len(base().verts), bool)
        self.scale = [None, None, None]
        mode = ""
        obj = None
        with open(path, errors="ignore") as f:
            for line in f:
                p = line.split()
                if not p or p[0] == "#":
                    continue
                if p[0] == "obj_file":
                    obj = p[1]
                elif p[0] in ("x_scale", "y_scale", "z_scale"):
                    self.scale["xyz".index(p[0][0])] = (int(p[1]), int(p[2]), float(p[3]))
                elif p[0] == "verts":
                    mode = "verts"
                elif p[0] == "delete_verts":
                    mode = "delete"
                elif mode == "verts" and p[0][0] in "-0123456789":
                    if len(p) == 1:
                        idx.append([int(p[0])] * 3)
                        w.append([1.0, 0.0, 0.0])
                        off.append([0.0, 0.0, 0.0])
                    else:
                        idx.append([int(a) for a in p[:3]])
                        w.append([float(a) for a in p[3:6]])
                        off.append([float(a) for a in p[6:9]] if len(p) >= 9 else [0.0, 0.0, 0.0])
                elif mode == "delete" and p[0][0] in "0123456789":
                    k = 0
                    while k < len(p):
                        if k + 2 < len(p) and p[k + 1] == "-":
                            self.delete[int(p[k]):int(p[k + 2]) + 1] = True
                            k += 3
                        else:
                            self.delete[int(p[k])] = True
                            k += 1
                # Anything else in between (a material, a drawing order) does not end the list.
        self.obj = Obj(os.path.join(folder, obj))
        n = len(self.obj.verts)
        self.idx = np.array(idx[:n], np.int64)
        self.w = np.array(w[:n], np.float64)
        self.off = np.array(off[:n], np.float64)

    def fit(self, v):
        s = np.ones(3)
        for k in range(3):
            if self.scale[k]:
                a, b, den = self.scale[k]
                s[k] = abs(v[a, k] - v[b, k]) / den
        return (v[self.idx] * self.w[:, :, None]).sum(axis=1) + self.off * s

    def weights(self):
        w = (base_weights()[self.idx] * np.abs(self.w)[:, :, None]).sum(axis=1)
        return w / np.maximum(w.sum(axis=1), 1e-9)[:, None]

    def map(self, kind):
        """The file of one of its textures: diffuse, normal."""
        want = {"diffuse": "diffuseTexture", "normal": "normalmapTexture", "bump": "bumpmapTexture"}[kind]
        for m in sorted(glob.glob(os.path.join(self.folder, "*.mhmat"))):
            with open(m, errors="ignore") as f:
                for line in f:
                    p = line.split(None, 1)
                    if len(p) == 2 and p[0] == want:
                        path = os.path.join(self.folder, p[1].strip())
                        if os.path.exists(path):
                            return path
        return None


def must_be_free(folder):
    """Stops unless the item's own files say that it is CC0. The packs are published as CC0, but some files in them
    name another licence, sometimes only in one of several files, and some say nothing at all: none of those are used."""
    import licences
    found = {}
    for name in sorted(os.listdir(folder)):
        if name.endswith(licences.TEXT):
            found[name] = licences.says(os.path.join(folder, name))
    for name, (free, line, _) in found.items():
        if free is False:
            raise PermissionError("%s/%s says: %s" % (os.path.basename(folder), name, line))
    if not any(f[0] for f in found.values()):
        raise PermissionError("%s does not say that it is CC0" % os.path.basename(folder))


@functools.lru_cache(None)
def worn(name):
    hits = glob.glob(os.path.join(SRC, "*", "*", name))
    hits = [h for h in hits if glob.glob(os.path.join(h, "*.mhclo"))]
    if not hits:
        raise FileNotFoundError(name)
    must_be_free(sorted(hits)[0])
    return Worn(sorted(hits)[0])


def skin_file(name):
    hits = sorted(glob.glob(os.path.join(SRC, "*", "skins", name)))
    must_be_free(hits[0])
    for m in sorted(glob.glob(os.path.join(hits[0], "*.mhmat"))):
        with open(m, errors="ignore") as f:
            for line in f:
                p = line.split(None, 1)
                if len(p) == 2 and p[0] == "diffuseTexture":
                    path = os.path.join(hits[0], p[1].strip())
                    if os.path.exists(path):
                        return path
    return sorted(glob.glob(os.path.join(hits[0], "*.png")))[0]
