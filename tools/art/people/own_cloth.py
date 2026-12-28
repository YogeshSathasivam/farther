"""What the project models and draws itself: the eye's page, coats, rain jackets with hoods, hi-vis vests, beanies and
scarves. The clothes are cut from the base model's helper shapes, so they fit every body, children too."""
import math
import os

import numpy as np

import mh

# Places on the first page of our own: name -> (x, y, size).
BOXES = {"eye": (0.0, 0.0, 0.25), "plain": (0.25, 0.0, 0.25), "knit": (0.5, 0.0, 0.25), "leather": (0.75, 0.0, 0.25)}
# Pages after the first, in order.
OWN = ["coat", "rain", "vest"]
TORSO = 0.62  # the part of a page the trunk takes; the sleeves have the rest

# hem: how far down it goes between hip (0) and ankle (1). thick: how far it stands off, metres. up: sleeves or not.
CLOTHES = {
    "own_long_coat": dict(page="coat", hem=0.50, thick=0.021, sleeves=True, slot="outer", flare=1.05),
    "own_short_coat": dict(page="coat", hem=0.14, thick=0.021, sleeves=True, slot="outer", flare=1.0),
    "own_rain_jacket": dict(page="rain", hem=0.10, thick=0.019, sleeves=True, slot="outer", flare=1.0),
    "own_rain_coat": dict(page="rain", hem=0.42, thick=0.019, sleeves=True, slot="outer", flare=1.08),
    "own_vest": dict(page="vest", hem=0.06, thick=0.020, sleeves=False, slot="outer", flare=1.0),
}


def _noise(rng, n, cells):
    from PIL import Image
    a = rng.random((cells, cells)).astype(np.float32)
    a = np.pad(a, ((0, 1), (0, 1)), mode="wrap")
    return np.asarray(Image.fromarray(a).resize((n, n), Image.BICUBIC))


def _finish(height, tone, rough, strength=1.0, keep=None, colour=None):
    """A page from a height map: colour to be tinted (or kept where keep is 1), slopes, roughness and shade."""
    n = height.shape[0]
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    l = np.sqrt(gx * gx + gy * gy + 1.0)
    b = np.dstack([0.5 - 0.5 * gx / l, 0.5 + 0.5 * gy / l, rough, np.ones((n, n)) if tone is None else np.clip(0.55 + 0.45 * tone, 0, 1)])
    lin = np.clip(0.25 * tone, 0, 1)[..., None].repeat(3, 2)
    a = np.where(lin < 0.0031308, lin * 12.92, 1.055 * np.maximum(lin, 1e-6) ** (1 / 2.4) - 0.055)
    alpha = np.ones((n, n))
    if keep is not None:
        a = a * (1 - keep[..., None]) + colour * keep[..., None]
        alpha = 1 - keep
    return (np.clip(np.dstack([a, alpha]), 0, 1) * 255).astype(np.uint8), (np.clip(b, 0, 1) * 255).astype(np.uint8)


def _line(d, w):
    return np.exp(-(d / w) ** 2)


def _coat(n, rng, kind):
    yy, xx = np.mgrid[0:n, 0:n] / n
    weave = (np.sin(xx * n * 1.1 + np.sin(yy * n * 0.9)) * np.sin(yy * n * 1.1)) * 0.5
    folds = _noise(rng, n, 7) * 0.6 + _noise(rng, n, 17) * 0.4 - 0.5
    trunk = yy < TORSO
    v = yy / TORSO
    h = folds * (5.0 if kind != "coat" else 3.0)
    tone = 1.0 + folds * 0.16
    rough = np.full((n, n), 0.88 if kind == "coat" else 0.55)
    if kind == "coat":
        h += weave * 0.35 + (_noise(rng, n, n // 3) - 0.5) * 0.8
        tone += (_noise(rng, n, n // 3) - 0.5) * 0.22
    else:
        h += (_noise(rng, n, 60) - 0.5) * 0.7
    # Down the front: the edge that laps over, and what closes it.
    edge = 0.535 if kind == "coat" else 0.5
    for x, w, k in ((edge, 0.0016, 0.55), (0.25, 0.0012, 0.22), (0.75, 0.0012, 0.22), (0.985, 0.0012, 0.25), (0.015, 0.0012, 0.25)):
        g = _line(xx - x, w) * trunk
        tone -= k * g
        h -= 3.0 * g
    if kind == "coat":
        for i in range(5):
            d = np.hypot(xx - 0.515, (yy - TORSO * (0.20 + 0.105 * i)) * 1.0)
            b = np.clip((0.0085 - d) / 0.0012, 0, 1)
            tone = tone * (1 - b) + 0.35 * b
            h += b * 3.0
            rough = rough * (1 - b) + 0.35 * b
    elif kind == "rain":
        zipper = (np.abs(xx - 0.5) < 0.0045) & trunk
        tone = np.where(zipper, 0.45 + 0.25 * np.sin(yy * n * 0.9), tone)
        rough = np.where(zipper, 0.4, rough)
    # Pockets
    for s in (-1, 1):
        cx = 0.5 + s * 0.125
        slant = (xx - cx) * s * 0.0
        g = _line(yy - TORSO * 0.60 - slant, 0.0014) * (np.abs(xx - cx) < 0.052)
        tone -= 0.5 * g
        h -= 3.0 * g
        g = _line(yy - TORSO * 0.575, 0.0010) * (np.abs(xx - cx) < 0.052)
        tone -= 0.22 * g
    # Hems and cuffs
    for y in (TORSO * 0.982, TORSO + 0.012):
        g = _line(yy - y, 0.0013)
        tone -= 0.25 * g
    keep, colour = None, None
    if kind == "vest":
        # Light bands that throw headlamps back: two round the trunk, one over each shoulder.
        band = np.zeros((n, n))
        for y in (0.56, 0.74):
            band = np.maximum(band, ((np.abs(v - y) < 0.036) & trunk).astype(float))
        for x in (0.36, 0.64, 0.14, 0.86):
            band = np.maximum(band, ((np.abs(xx - x) < 0.017) & trunk & (v < 0.56)).astype(float))
        keep = band
        colour = np.full((n, n, 3), 0.80) + 0.04 * np.sin((xx + yy) * n * 0.7)[..., None]
        rough = np.where(band > 0.5, 0.28, 0.8)
    return _finish(h, np.clip(tone, 0.05, 2.0), rough, 0.35, keep, colour)


def pages(size):
    from PIL import Image
    a = np.zeros((size, size, 4), np.uint8)
    a[...] = (137, 137, 137, 255)
    b = np.zeros((size, size, 4), np.uint8)
    b[...] = (128, 128, 215, 255)
    q = size // 4
    eye = os.path.join(mh.SRC, "makehuman_system_assets", "eyes", "materials", "brownlight_eye.png")
    p = np.asarray(Image.open(eye).convert("RGB").resize((q, q), Image.LANCZOS), np.float32) / 255.0
    yy, xx = np.mgrid[0:q, 0:q] / q
    iris = np.zeros((q, q), np.float32)
    for cx, cy in ((0.705, 0.303), (0.297, 0.688)):
        r = np.hypot(xx - cx, yy - cy)
        iris = np.maximum(iris, 1.0 - np.clip((r - 0.112) / 0.01, 0.0, 1.0))
    grey = p @ np.array([0.3, 0.6, 0.1], np.float32)
    white = p * 0.93
    neutral = np.clip(grey / max(float(np.median(grey[(iris > 0.9) & (grey > 0.12)])), 0.05), 0.0, 1.9) * 0.54
    out = white * (1.0 - iris[..., None]) + neutral[..., None] * iris[..., None]
    a[0:q, 0:q, :3] = (np.clip(out, 0, 1) * 255).astype(np.uint8)
    a[0:q, 0:q, 3] = (iris * 255).astype(np.uint8)
    b[0:q, 0:q] = (128, 128, 14, 255)
    rng = np.random.default_rng(11)
    # Knitted: ribs running down.
    rib = np.abs(np.sin(xx * math.pi * 40)) ** 0.7
    loops = 0.5 + 0.5 * np.sin(yy * math.pi * 120 + np.cos(xx * math.pi * 80))
    ka, kb = _finish(rib * 2.0 + loops * 0.5, 0.62 + 0.38 * rib + 0.1 * loops, np.full((q, q), 0.95), 0.5)
    a[0:q, 2 * q:3 * q], b[0:q, 2 * q:3 * q] = ka, kb
    grain = _noise(rng, q, 90) - 0.5
    la, lb = _finish(grain * 1.2, 1.0 + grain * 0.18, np.full((q, q), 0.46) + grain * 0.1, 0.5)
    a[0:q, 3 * q:], b[0:q, 3 * q:] = la, lb
    return [(a, b)] + [_coat(size, np.random.default_rng(20 + i), k) for i, k in enumerate(OWN)]


# --- Cutting ---

def _faces(group):
    b = mh.base()
    f = []
    for face, g in zip(b.faces, b.groups):
        if g == group:
            for k in range(1, len(face) - 1):
                f.append([face[0], face[k], face[k + 1]])
    return np.array(f, np.int64)


def _smooth(p, f, rounds, share=0.5):
    e = np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    e = np.unique(np.sort(e, axis=1), axis=0)
    edge = np.concatenate([f[:, [0, 1]], f[:, [1, 2]], f[:, [2, 0]]])
    key = np.sort(edge, axis=1)
    _, inv, cnt = np.unique(key, axis=0, return_inverse=True, return_counts=True)
    rim = np.zeros(len(p), bool)
    rim[edge[cnt[inv.reshape(-1)] == 1].reshape(-1)] = True
    p = p.copy()
    for _ in range(rounds):
        s, c = np.zeros_like(p), np.zeros(len(p))
        np.add.at(s, e[:, 0], p[e[:, 1]])
        np.add.at(s, e[:, 1], p[e[:, 0]])
        np.add.at(c, e[:, 0], 1)
        np.add.at(c, e[:, 1], 1)
        q = s / np.maximum(c, 1)[:, None]
        move = (q - p) * share
        move[rim] *= 0.0
        p += move
    return p


def _normals(p, f):
    fn = np.cross(p[f[:, 1]] - p[f[:, 0]], p[f[:, 2]] - p[f[:, 0]])
    n = np.zeros_like(p)
    for k in range(3):
        np.add.at(n, f[:, k], fn)
    return n / np.maximum(np.linalg.norm(n, axis=1), 1e-12)[:, None]


def make(name, v, floor, game, J, Part, sheet, page):
    import wardrobe as wd
    if name in ("own_hood", "own_beanie"):
        return [_cap(name, game, J, Part, sheet, page)]
    if name == "own_scarf":
        return [_scarf(game, J, Part, sheet, page)]
    c = CLOTHES[name]
    w = mh.base_weights()
    neck, hip, ankle = J["neck"], J["l-upper-leg"][1], J["l-ankle"][1]
    waist = J["pelvis"][1] + 0.04
    hem = hip - 0.02 - (hip - ankle) * c["hem"]
    wrist = abs(J["l-hand"][0])
    elbow = abs(J["l-elbow"][0])
    shoulder = abs(J["l-shoulder"][0])
    tights = _faces("helper-tights")
    mid = game[tights].mean(axis=1)
    armw = w[:, [mh.BONE_ID[b + s] for b in ("uarm", "farm", "twist", "hand") for s in "LR"]].sum(axis=1)
    arm_face = armw[tights].mean(axis=1) > 0.5
    # Every face that reaches inside the cut, whose corners are then drawn back to it: straight cuffs and armholes.
    axis = {s: (J[s + "-hand"] - J[s + "-shoulder"]) for s in "lr"}
    long = {s: np.linalg.norm(a) for s, a in axis.items()}
    end = 0.985 if c["sleeves"] else 0.085

    def along_arm(q):
        t = np.full(len(q), -1.0)
        for s, k in (("l", -1), ("r", 1)):
            m = q[:, 0] * k > 0
            t[m] = (q[m] - J[s + "-shoulder"]) @ axis[s] / long[s] ** 2
        return t

    t = along_arm(game)
    on_arm = armw > 0.35
    top_y = neck[1] + 0.03
    ok_point = (game[:, 1] > waist - 0.07) & (game[:, 1] < top_y) & (~on_arm | (t < end))
    keep = ok_point[tights].any(axis=1) & (mid[:, 1] > waist - 0.10) & (mid[:, 1] < top_y + 0.02)
    top, arm_top = tights[keep], arm_face[keep] & (np.abs(mid[keep][:, 0]) > shoulder + 0.01)
    out = []
    thick = c["thick"]
    used = np.unique(top)
    new = np.full(len(game), -1)
    new[used] = np.arange(len(used))
    p, f = game[used], new[top]
    p = p.copy()
    for s_, k in (("l", -1), ("r", 1)):
        far = on_arm[used] & (p[:, 0] * k > 0) & (t[used] > end)
        p[far] -= np.outer((t[used][far] - end), axis[s_])
    p[:, 1] = np.minimum(p[:, 1], top_y + 0.004)
    p = _smooth(p, f, 6)
    p = p + _normals(p, f) * thick
    # The collar stands up a little.
    near = np.clip((p[:, 1] - neck[1] + 0.02) / 0.05, 0, 1)
    p[:, 1] += near * 0.012
    out.append(Part(p, f, _uv(p, f, arm_top, neck[1] + 0.05, hem, J), w[used], sheet, page + 1 + OWN.index(c["page"]), wd.SLOT_ID[c["slot"]], 2600, 640, name))
    # Below the waist it hangs from the helper skirt.
    skirt = _faces("helper-skirt")
    mid = game[skirt].mean(axis=1)
    skirt = skirt[mid[:, 1] > hem - 0.03]
    used = np.unique(skirt)
    new = np.full(len(game), -1)
    new[used] = np.arange(len(used))
    p, f = game[used].copy(), new[skirt]
    n = _normals(p, f)
    p = _smooth(p, f, 2) + n * (thick + 0.005)
    p[:, 1] = np.maximum(p[:, 1], hem)
    k = np.clip((waist - p[:, 1]) / max(waist - hem, 0.05), 0, 1)
    centre = np.array([0.0, 0.0, J["pelvis"][2]])
    p[:, 0] *= 1 + (c["flare"] - 1) * k
    p[:, 2] = centre[2] + (p[:, 2] - centre[2]) * (1 + (c["flare"] - 1) * k)
    ww = w[used].copy()
    # Cloth in front of and behind the legs follows both of them, half with the hips.
    th = [mh.BONE_ID["thighL"], mh.BONE_ID["thighR"]]
    side = np.clip(0.5 - p[:, 0] / 0.20, 0.0, 1.0)
    down = np.clip((hip + 0.02 - p[:, 1]) / 0.28, 0.0, 1.0) * 0.72
    ww[:] = 0.0
    ww[:, mh.BONE_ID["pelvis"]] = 1.0 - down
    ww[:, th[0]], ww[:, th[1]] = down * side, down * (1 - side)
    out.append(Part(p, f, _uv(p, f, np.zeros(len(f), bool), neck[1] + 0.05, hem, J), ww, sheet, page + 1 + OWN.index(c["page"]), wd.SLOT_ID[c["slot"]], 700, 180, name + "_skirt"))
    return out


def _uv(p, f, arm, top, bottom, J):
    q = p[f]
    uv = np.zeros((len(f), 3, 2))
    a = np.arctan2(q[..., 0], -(q[..., 2] - J["pelvis"][2])) / (2 * math.pi) + 0.5
    m = a[:, :1]
    a = np.where(a - m > 0.5, a - 1, np.where(a - m < -0.5, a + 1, a))
    uv[..., 0] = np.clip(0.03 + a * 0.94, 0.002, 0.998)
    uv[..., 1] = np.clip((top - q[..., 1]) / (top - bottom), 0.004, 0.996) * TORSO
    for s, l in ((-1, "l"), (1, "r")):
        sel = arm & (q[..., 0].mean(axis=1) * s > 0)
        if not sel.any():
            continue
        sh, wr = J[l + "-shoulder"], J[l + "-hand"]
        d = (wr - sh) / np.linalg.norm(wr - sh)
        r = q[sel] - sh
        t = r @ d / np.linalg.norm(wr - sh)
        e1 = np.cross(d, [0, 0, 1.0])
        e1 /= np.linalg.norm(e1)
        e2 = np.cross(d, e1)
        g = np.arctan2(r @ e2, r @ e1) / (2 * math.pi) + 0.5
        m = g[:, :1]
        g = np.where(g - m > 0.5, g - 1, np.where(g - m < -0.5, g + 1, g))
        uv[sel, :, 0] = np.clip(0.02 + g * 0.96, 0.002, 0.998)
        uv[sel, :, 1] = np.clip(TORSO + 0.005 + (1 - TORSO - 0.01) * (1.0 - t), TORSO + 0.004, 0.996)
    return uv


def _box_uv(uv, name):
    x, y, s = BOXES[name]
    return np.dstack([x + np.clip(uv[..., 0], 0.02, 0.98) * s, y + np.clip(uv[..., 1], 0.02, 0.98) * s])


def _cap(name, game, J, Part, sheet, page):
    """A hood drawn up or a woollen hat, over the scalp."""
    import wardrobe as wd
    if name == "own_hood":
        return _hood(game, J, Part, sheet, page)
    b = mh.base()
    f = _faces("body")
    w = mh.base_weights()
    eye = (J["l-eye"] + J["r-eye"]) * 0.5
    top = game[mh.group_verts("body")][:, 1].max()
    mid = game[f].mean(axis=1)
    f = f[mid[:, 1] > eye[1] + 0.036 - np.clip((mid[:, 2] - eye[2]) * 0.55, 0.0, 0.055)]
    used = np.unique(f)
    new = np.full(len(game), -1)
    new[used] = np.arange(len(used))
    p, f = game[used], new[f]
    c = np.array([0.0, eye[1] + 0.02, eye[2] + 0.085])
    # A round shape a little larger than the skull: the ears and nape vanish under it.
    d = p - c
    n = d / np.maximum(np.linalg.norm(d, axis=1), 1e-9)[:, None]
    p = _smooth(p, f, 14, 0.6) + n * 0.017
    a = np.arctan2(d[:, 0], -d[:, 2]) / (2 * math.pi) + 0.5
    q = np.dstack([a[f], np.clip((top + 0.03 - p[f][..., 1]) / 0.30, 0, 1)])
    m = q[:, :1, 0]
    q[..., 0] = np.where(q[..., 0] - m > 0.5, q[..., 0] - 1, np.where(q[..., 0] - m < -0.5, q[..., 0] + 1, q[..., 0]))
    return Part(p, f, _box_uv(q, "knit"), w[used], sheet, page, wd.SLOT_ID["accent"], 620, 160, name)


def _hood(game, J, Part, sheet, page):
    """A rain hood drawn up: a loose shell round the skull, open from the forehead to under the chin, its brim turned in."""
    import wardrobe as wd
    eye = (J["l-eye"] + J["r-eye"]) * 0.5
    low = J["neck"][1] + 0.02
    body = np.array(mh.group_verts("body"))
    head = game[body]
    head = head[(head[:, 1] > low) & (np.abs(head[:, 0]) < 0.12) & (head[:, 2] > eye[2] - 0.025)]
    c = np.array([0.0, eye[1] + 0.02, eye[2] + 0.085])
    # Cloth lies on what sticks out most, so it follows the hull of the head and not its ears.
    rng = np.random.default_rng(3)
    u = rng.normal(size=(4000, 3))
    u /= np.linalg.norm(u, axis=1)[:, None]
    far = ((head - c) @ u.T).max(axis=0)
    round_, deep = 30, 13
    rows = []
    for i in range(-2, deep + 1):
        row = []
        for k in range(round_ + 1):
            phi = math.pi + 2 * math.pi * k / round_  # from under the chin, up over the head and down again
            start = math.radians(47.0 - 17.0 * math.cos(phi))
            t = max(i, 0) / deep
            th = start + (math.radians(176.0) - start) * t
            d = np.array([math.sin(th) * math.sin(phi), math.sin(th) * math.cos(phi), -math.cos(th)])
            k_ = u @ d
            r = float((far[k_ > 0.2] / k_[k_ > 0.2]).min()) + 0.017
            up = max(math.cos(phi), 0.0)
            r += 0.014 * math.exp(-(((math.degrees(th) - 140.0) / 28.0) ** 2)) * up  # loose at the crown
            q = c + d * r
            q[2] -= 0.020 * up * max(1.0 - t * 4.0, 0.0)  # and out over the forehead
            if i < 0:  # the brim, turned in
                q = q - d * (0.007 if i == -1 else 0.012) + np.array([0.0, 0.0, 0.002 if i == -1 else 0.022])
            q[1] = max(q[1], low)
            row.append(q)
        rows.append(row)
    p = np.array(rows).reshape(-1, 3)
    wide = round_ + 1
    f, uv = [], []
    for i in range(len(rows) - 1):
        for k in range(round_):
            a, b_, e, g = i * wide + k, i * wide + k + 1, (i + 1) * wide + k + 1, (i + 1) * wide + k
            at = lambda j: (j % wide / round_, (j // wide) / (len(rows) - 1))
            if p[[a, b_, e, g], 1].max() < low + 0.003:  # the floor of it, inside the collar
                continue
            for tri in ((a, b_, e), (a, e, g)):
                f.append(tri)
                uv.append([at(j) for j in tri])
    f, uv = np.array(f), np.array(uv)
    # Faces look outward.
    n = np.cross(p[f[:, 1]] - p[f[:, 0]], p[f[:, 2]] - p[f[:, 0]])
    out = np.einsum("ij,ij->i", n, p[f].mean(axis=1) - c)
    if out[len(out) // 3:].mean() < 0:
        f, uv = f[:, ::-1].copy(), uv[:, ::-1].copy()
    near = np.array([body[np.argmin(((game[body] - q) ** 2).sum(axis=1))] for q in p])
    return Part(p, f, _box_uv(uv, "plain"), mh.base_weights()[near], sheet, page, wd.SLOT_ID["outer"], 1000, 220, "own_hood")


def _scarf(game, J, Part, sheet, page):
    import wardrobe as wd
    neck = J["neck"]
    rings, sides = 20, 8
    p, f, uv = [], [], []
    body = game[mh.group_verts("body")]
    band = body[np.abs(body[:, 1] - neck[1] - 0.02) < 0.03]
    band = band[np.abs(band[:, 0]) < 0.12]
    cz = (band[:, 2].min() + band[:, 2].max()) * 0.5
    rx, rz = np.abs(band[:, 0]).max() + 0.004, (band[:, 2].max() - band[:, 2].min()) * 0.5 + 0.008
    for i in range(rings):
        t = 2 * math.pi * i / rings
        o = np.array([math.sin(t), 0.0, -math.cos(t)])
        at = np.array([o[0] * rx, neck[1] + 0.022 + 0.018 * math.cos(t + math.pi) + 0.004 * math.sin(3 * t), cz + o[2] * rz])
        for k in range(sides):
            g = 2 * math.pi * k / sides
            p.append(at + o * math.cos(g) * 0.012 + np.array([0, math.sin(g) * 0.030, 0]))
    for i in range(rings):
        for k in range(sides):
            a, b2, c, d = i * sides + k, i * sides + (k + 1) % sides, ((i + 1) % rings) * sides + k, ((i + 1) % rings) * sides + (k + 1) % sides
            for tri in ((a, c, b2), (b2, c, d)):
                f.append(tri)
                uv.append([[(x // sides - i) % rings * 0.05 + (i % 10) / 10.5, ((x % sides - k) % sides + k) / 8.5] for x in tri])
    w = np.zeros((len(p), len(mh.BONES)))
    w[:, mh.BONE_ID["neck"]] = 0.55
    w[:, mh.BONE_ID["chest"]] = 0.45
    return Part(np.array(p), np.array(f), _box_uv(np.array(uv), "knit"), w, sheet, page, wd.SLOT_ID["accent"], 320, 120, "own_scarf")
