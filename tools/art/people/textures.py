"""Makes the people's texture sheets from the CC0 originals: skin, cloth (colour, and surface), and hair.

Each sheet is a grid of square pages that the game loads as one layered texture. Cloth is stored without its colour,
so every person can wear their own: the last channel says where a person's colour goes. Run by build_people.sh.
"""
import os
import site
import sys

sys.path.append(site.getusersitepackages())
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np  # noqa: E402
from PIL import Image, ImageDraw, ImageFilter  # noqa: E402

import mh  # noqa: E402
import wardrobe as wd  # noqa: E402

OUT = os.path.join(mh.ROOT, "assets", "people")
PAGE = 1024
LEATHER = {"shoes01", "shoes03", "shoes04", "toigo_ankle_boots_male", "toigo_ankle_boots_female", "toigo_ballet_flats"}
ROUGH = {"male_casualsuit05": 0.62, "male_elegantsuit01": 0.78, "spamrakuen_tbm_glasses_frames_01": 0.3}


def lin(a):
    a = np.asarray(a, np.float32) / 255.0
    return np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)


def enc(a):
    a = np.clip(a, 0.0, 1.0)
    return (np.where(a <= 0.0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - 0.055) * 255.0 + 0.5).astype(np.uint8)


def spread(img, mask, steps=10):
    """Grows what is inside the mask outwards, so nothing foreign bleeds in at a seam."""
    img, mask = img.copy(), mask.copy()
    for _ in range(steps):
        total = np.zeros_like(img)
        count = np.zeros(mask.shape, np.float32)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
            m = np.roll(mask, (dy, dx), (0, 1))
            total += np.roll(img, (dy, dx), (0, 1)) * m[..., None]
            count += m
        new = (~mask) & (count > 0)
        img[new] = total[new] / count[new][:, None]
        mask = mask | new
    if (~mask).any():
        img[~mask] = img[mask].mean(axis=0) if mask.any() else 0.0
    return img


def shrunk(mask, by):
    for _ in range(by):
        mask = mask & np.roll(mask, 1, 0) & np.roll(mask, -1, 0) & np.roll(mask, 1, 1) & np.roll(mask, -1, 1)
    return mask


def mend_edges(img, inside, by):
    """The outermost texels of a piece of cloth have some of the original's background in them: takes those from further in."""
    core = shrunk(inside, by)
    near = core.copy()
    for _ in range(by + 1):
        near = near | np.roll(near, 1, 0) | np.roll(near, -1, 0) | np.roll(near, 1, 1) | np.roll(near, -1, 1)
    ring = inside & ~core & near # what is thinner than that stays as it is
    fresh = spread(img, core, by + 1)
    img = img.copy()
    img[ring] = fresh[ring]
    return img


def slots(name, size):
    """Which slot each texel belongs to, 255 where no cloth is."""
    im = Image.new("L", (size, size), 255)
    d = ImageDraw.Draw(im)
    uv = mh.worn(name).obj.uvs
    for f in mh.worn(name).obj.fuv:
        p = uv[f]
        s = wd.SLOT_ID[wd.slot_of(name, p[:, 0].mean(), 1.0 - p[:, 1].mean())]
        q = [(a * size, (1.0 - b) * size) for a, b in p]
        d.polygon(q, fill=s, outline=s)
    return np.array(im)


def bump_normal(h, strength):
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.dstack([-gx, gy, np.ones_like(h)])
    return n / np.linalg.norm(n, axis=2, keepdims=True)


def garment(name, size):
    """Colour (with its mask) and surface (normal, roughness, shade) of one garment."""
    g = wd.GARMENTS[name]
    w = mh.worn(name)
    im = Image.open(w.map("diffuse")).convert("RGBA").resize((size, size), Image.LANCZOS)
    arr = np.asarray(im)
    col = lin(arr[..., :3]).astype(np.float32)
    for x0, y0, x1, y1, *left in g.get("blank", []):
        a, b, c, d = [int(k * size) for k in (x0, y0, x1, y1)]
        if left: # from the cloth to the left of it
            col[b:d, a:c] = col[b:d, 2 * a - c:a][:, ::-1].copy()
            continue
        h = d - b
        src = col[d:d + h, a:c] if d + h < size else col[b - h:b, a:c]
        fresh = src[::-1].copy()
        col[b:b + fresh.shape[0], a:c] = fresh
    s = slots(name, size)
    lum = col @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    out = np.zeros((size, size, 4), np.float32)
    detail = np.zeros((size, size), np.float32)
    for k, slot in enumerate(wd.SLOTS):
        m = s == k
        if not m.any():
            continue
        if slot == "keep":
            out[m, :3] = col[m]
            detail[m] = lum[m]
            continue
        l = lum.copy()
        if g.get("plain"):
            l[m] = 1.0
        if slot in ("top",) and g.get("flat_top"):
            # A printed trim in another colour: even out big differences and keep the fine weave and folds.
            pic = Image.fromarray(enc(np.where(m, l, l[m].mean())))
            wide = lin(np.asarray(pic.filter(ImageFilter.MedianFilter(9)), np.float32))
            l = np.where(m, np.clip(l / np.maximum(wide, 0.01), 0.6, 1.5) * l[m].mean(), l)
        mean = max(float(np.median(l[m])), 1e-4)
        t = np.clip(l / mean, g.get("least", 0.0), 3.6)
        out[m, :3] = (0.25 * t[m])[:, None]
        out[m, 3] = 1.0
        detail[m] = t[m]
    inside = s < 255
    cloth_only = inside & (s != wd.SLOTS.index("keep")) if "keep" in wd.SLOTS else inside
    by = max(1, size // 340)
    out = mend_edges(out, cloth_only, by)
    detail = mend_edges(detail[..., None], cloth_only, by)[..., 0]
    out = spread(out, inside)
    rgba = np.dstack([enc(out[..., :3]), (np.clip(out[..., 3], 0, 1) * 255).astype(np.uint8)])
    # Surface
    nfile = w.map("normal")
    if nfile:
        n = np.asarray(Image.open(nfile).convert("RGB").resize((size, size), Image.LANCZOS), np.float32) / 127.5 - 1.0
        n[~inside] = [0.0, 0.0, 1.0]
    else:
        # Past the edge the cloth goes on, or every seam would look like a cliff.
        on = spread(np.clip(detail, 0, 2)[..., None], inside, 4)[..., 0]
        n = mend_edges(bump_normal(on, 0.9 if size >= 512 else 0.6), inside, 1)
        n[~inside] = [0.0, 0.0, 1.0]
    rough = np.full((size, size), ROUGH.get(name, 0.42 if name in LEATHER else 0.86), np.float32)
    surf = np.dstack([n[..., 0] * 0.5 + 0.5, n[..., 1] * 0.5 + 0.5, rough, np.ones((size, size), np.float32)])
    surf = spread(surf, inside)
    flat = ~inside
    surf[flat, :2] = 0.5 + (surf[flat, :2] - 0.5) * 0.3
    return rgba, (np.clip(surf, 0, 1) * 255 + 0.5).astype(np.uint8)


def cloth():
    where, pages = wd.places()
    extra = extra_pages()
    total = pages + len(extra)
    cols = 6
    rows = (total + cols - 1) // cols
    a = np.zeros((rows * PAGE, cols * PAGE, 4), np.uint8)
    b = np.zeros((rows * PAGE, cols * PAGE, 4), np.uint8)
    b[...] = (128, 128, 220, 255)
    for name, (page, x, y, s) in where.items():
        size = int(PAGE * s)
        ca, cb = garment(name, size)
        ox = (page % cols) * PAGE + int(x * PAGE)
        oy = (page // cols) * PAGE + int(y * PAGE)
        a[oy:oy + size, ox:ox + size] = ca
        b[oy:oy + size, ox:ox + size] = cb
    for i, (ca, cb) in enumerate(extra):
        page = pages + i
        ox, oy = (page % cols) * PAGE, (page // cols) * PAGE
        a[oy:oy + PAGE, ox:ox + PAGE] = ca
        b[oy:oy + PAGE, ox:ox + PAGE] = cb
    save(a, "cloth_albedo", cols, rows, True)
    save(b, "cloth_surface", cols, rows, False)


def extra_pages():
    """Pages for what the project models itself: the eye, bags, coats and the like."""
    import own_cloth
    return own_cloth.pages(PAGE)


def hair():
    cols = 4
    pages = []
    for name in wd.HAIR:
        im = Image.open(mh.worn(name).map("diffuse")).convert("RGBA").resize((PAGE, PAGE), Image.LANCZOS)
        pages.append(hair_page(np.asarray(im)))
    small = np.zeros((PAGE, PAGE, 4), np.uint8)
    half = PAGE // 4
    for i, name in enumerate(wd.BROWS + wd.LASHES):
        im = Image.open(mh.worn(name).map("diffuse")).convert("RGBA").resize((half, half), Image.LANCZOS)
        p = np.asarray(im).copy()
        p[..., :3] = 137
        small[(i // 4) * half:(i // 4 + 1) * half, (i % 4) * half:(i % 4 + 1) * half] = p
    pages.append(small)
    rows = (len(pages) + cols - 1) // cols
    a = np.zeros((rows * PAGE, cols * PAGE, 4), np.uint8)
    for i, p in enumerate(pages):
        a[(i // cols) * PAGE:(i // cols + 1) * PAGE, (i % cols) * PAGE:(i % cols + 1) * PAGE] = p
    save(a, "hair", cols, rows, True)


def hair_page(p):
    alpha = p[..., 3].astype(np.float32) / 255.0
    m = alpha > 0.25
    lum = lin(p[..., :3]) @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    mean = max(float(np.median(lum[m])), 1e-4)
    t = np.clip((lum / mean) ** 0.8, 0.15, 3.4) * 0.25
    col = spread(np.dstack([t, t, t]).astype(np.float32), m, 14)
    return np.dstack([enc(col), p[..., 3]])


def calm(d):
    """Some of the skins are far redder than the others: brings those back among them."""
    a = lin(d)
    r, g, _ = np.median(a[100:460, 300:724].reshape(-1, 3), axis=0)
    grey = a @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    l = float(np.median(grey[100:460, 300:724]))
    most = 2.05 if l > 0.15 else 2.45
    if r / g <= most:
        return d
    k = l * (most - 1.0) / (r - l - most * (g - l))
    return enc(grey[..., None] + (a - grey[..., None]) * k)


def skin():
    cols = 5
    rows = (len(wd.SKINS) + cols - 1) // cols
    a = np.zeros((rows * PAGE, cols * PAGE, 3), np.uint8)
    for i, name in enumerate(wd.SKINS):
        im = Image.open(mh.skin_file(name)).convert("RGB")
        w, h = im.size

        def crop(x0, y0, x1, y1):
            return im.crop((int(x0 * w), int(y0 * h), int(x1 * w), int(y1 * h)))

        page = Image.new("RGB", (PAGE, PAGE))
        head = crop(*wd.HEAD_BOX).transpose(Image.ROTATE_270)
        page.paste(head.resize((PAGE, 560), Image.LANCZOS), (0, 0))
        page.paste(crop(0.0, 0.83, 0.76, 1.0).resize((PAGE, 160), Image.LANCZOS), (0, 560))
        page.paste(crop(0.0, 0.0, 0.64, 0.83).transpose(Image.ROTATE_270).resize((PAGE, 304), Image.LANCZOS), (0, 720))
        # The strip beside the forehead has the maker's web address on it, outside every face: plain skin instead.
        d = np.asarray(page).copy()
        d[505:560, 0:190] = np.median(d[440:500, 200:320].reshape(-1, 3), axis=0)
        page = Image.fromarray(calm(d))
        a[(i // cols) * PAGE:(i // cols + 1) * PAGE, (i % cols) * PAGE:(i % cols + 1) * PAGE] = np.asarray(page)
    save(a, "skin", cols, rows, True)


def save(a, name, cols, rows, colour):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name + ".webp")
    im = Image.fromarray(a)
    if colour:
        im.save(path, quality=90, method=6, exact=True)
    else:
        im.save(path, lossless=True, quality=60, method=4, exact=True)
    print("%s: %d x %d pages, %.1f MB" % (name, cols, rows, os.path.getsize(path) / 1e6))


if __name__ == "__main__":
    what = sys.argv[1:] or ["cloth", "hair", "skin"]
    for w in what:
        {"cloth": cloth, "hair": hair, "skin": skin}[w]()
