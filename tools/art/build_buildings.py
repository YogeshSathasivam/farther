"""Everything the building kit's shader draws from: wall, roof and paving textures in one sheet of
layers, shop signs and advertisements. Called by tools/art/build_assets.py.

The order of the layers matters: native/src/world/kit_mesh.h refers to them by number.
"""
import os
import random

import numpy as np
from PIL import Image

SIZE = 1024
COLS, ROWS = 8, 5
# (name, original, how colour is treated, metal)
# own: keeps its colours. tint: neutral and of middling brightness, so the colour given by the kit is the colour seen.
LAYERS = [
    ("BRICK_RED", "red_brick", "own", 0.0),
    ("BRICK_OLD", "medieval_red_brick", "own", 0.0),
    ("BRICK_YELLOW", "yellow_brick", "own", 0.0),
    ("BRICK_PAINTED", "painted_brick", "tint", 0.0),
    ("BRICK_BROWN", "brick_wall_11", "own", 0.0),
    ("RENDER", "white_stucco", "tint", 0.0),
    ("RENDER_ROUGH", "white_stucco_02", "tint", 0.0),
    ("SANDSTONE", "seaworn_sandstone_brick", "soft", 0.0),
    ("RUBBLE", "stone_wall", "own", 0.0),
    ("RUBBLE_WARM", "rock_wall_11", "own", 0.0),
    ("STONE_OLD", "white_sandstone_blocks_02", "own", 0.0),
    ("CONCRETE", "concrete_wall_009", "tint", 0.0),
    ("CONCRETE_SLAB", "concrete_slab_wall", "tint", 0.0),
    ("STONE_PANEL", "concrete_tiles_02", "tint", 0.0),
    ("CLADDING", "box_profile_metal_sheet", "tint", 0.25),
    ("CORRUGATED", "corrugated_iron", "tint", 0.35),
    ("TIMBER_DARK", "weathered_plank_siding", "own", 0.0),
    ("CLAPBOARD", "brown_planks_05", "tint", 0.0),
    ("BOARDS", "white_planks_clean", "tint", 0.0),
    ("BARN", "brown_planks_03", "own", 0.0),
    ("SHUTTER", "painted_metal_shutter", "tint", 0.3),
    ("SLATE", "roof_slates_03", "own", 0.0),
    ("CLAY", "clay_roof_tiles_02", "own", 0.0),
    ("TILE", "roof_09", "own", 0.0),
    ("SHINGLE", "roof_slates_02", "own", 0.0),
    ("THATCH", "thatch_roof_angled", "own", 0.0),
    ("FELT", "bitumen", "own", 0.0),
    ("PAVING", "concrete_pavement_02", "own", 0.0),
    ("SEAM", None, "tint", 0.5),
    ("COBBLE", "cobblestone_floor_08", "own", 0.0),
    ("BLOCKS", "brick_pavement_03", "own", 0.0),
    ("ASPHALT", "clean_asphalt", "own", 0.0),
    ("GRAVEL", "gravel_floor_02", "own", 0.0),
    ("YARD", "concrete_floor_worn_001", "tint", 0.0),
    ("GRASS", "leafy_grass", "own", 0.0),
    ("GRANITE", "granite_tile", "tint", 0.0),
    ("ASHLAR", "marble_01", "own", 0.0),
    ("WOOD", "wood_cabinet_worn_long", "own", 0.0),
    ("PLAIN", None, "tint", 0.0),
    ("HEDGE", None, "own", 0.0),
]
# Metres one copy covers, where that is not the size the original was scanned at.
METRES = {"SEAM": 2.4, "PLAIN": 2.0, "HEDGE": 1.3, "FELT": 6.0, "THATCH": 1.6, "WOOD": 1.0, "BRICK_BROWN": 3.2, "TILE": 3.0, "CLAY": 2.4}

IMPORT_ARRAY = """[remap]

importer="2d_array_texture"
type="CompressedTexture2DArray"

[deps]

source_file="res://%(res)s"

[params]

compress/mode=2
compress/high_quality=%(fine)s
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
slices/horizontal=%(cols)d
slices/vertical=%(rows)d
"""


def to_linear(a):
    return np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)


def to_srgb(a):
    a = np.clip(a, 0.0, 1.0)
    return np.where(a <= 0.0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - 0.055)


def noise(size, cells, seed):
    """Soft tiling noise from 0 to 1."""
    rng = np.random.default_rng(seed)
    g = rng.random((cells, cells))
    t = np.arange(size) * cells / size
    i = t.astype(int)
    f = t - i
    f = f * f * (3 - 2 * f)
    a = g[i % cells][:, i % cells]
    b = g[i % cells][:, (i + 1) % cells]
    c = g[(i + 1) % cells][:, i % cells]
    d = g[(i + 1) % cells][:, (i + 1) % cells]
    fx, fy = f[None, :], f[:, None]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def normal_from(height, strength):
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    n = np.dstack([-dx, dy, np.ones_like(height)])
    return n / np.linalg.norm(n, axis=2, keepdims=True)


def make_seam():
    """Standing seam metal: broad flat trays between upright folds, eaves at the foot."""
    s = SIZE
    x = (np.arange(s) + 0.5) / s * 5.0 % 1.0
    fold = np.clip(1.0 - np.abs(x - 0.5) / 0.028, 0.0, 1.0)
    fold = np.minimum(fold * 1.8, 1.0)
    dull = noise(s, 7, 1) * 0.5 + noise(s, 23, 2) * 0.3 + noise(s, 90, 3) * 0.2
    height = fold[None, :] * 9.0 + noise(s, 9, 4) * 2.0
    grey = 0.5 * (0.9 + 0.2 * dull) * (1.0 - 0.35 * np.roll(fold, 9)[None, :])
    return np.repeat(grey[:, :, None], 3, 2), normal_from(height, 0.35), 0.42 + 0.2 * dull


def make_plain():
    """Paint on metal or joinery: almost nothing, a little uneven."""
    s = SIZE
    fine = noise(s, 200, 5) * 0.5 + noise(s, 60, 6) * 0.5
    broad = noise(s, 6, 7)
    grey = 0.5 * (0.95 + 0.06 * fine + 0.05 * broad)
    return np.repeat(grey[:, :, None], 3, 2), normal_from(fine, 0.25), 0.42 + 0.12 * fine


def make_hedge(root):
    """A clipped hedge: small leafy twigs laid over each other from the dark inside outwards."""
    s = SIZE
    rng = random.Random(11)
    # The third of the sixteen places on the sheet of leaves holds four branches of a broadleaf tree.
    sheet = Image.open(os.path.join(root, "assets/foliage/leaves.webp")).convert("RGBA").crop((2048, 0, 3072, 1024)).resize((2048, 2048), Image.LANCZOS)
    half = sheet.size[0] // 2
    twigs = []
    for k in range(4):
        box = (k % 2 * half, k // 2 * half, (k % 2 + 1) * half, (k // 2 + 1) * half)
        # The leafy middle of each branch, without its bare stem.
        cut = (int(half * 0.2), int(half * 0.05), int(half * 0.85), int(half * 0.7))
        twigs.append((sheet.crop(box).crop(cut), None))
    canvas = Image.new("RGB", (s, s), (10, 14, 6))
    height = Image.new("L", (s, s), 0)
    count = 760
    for i in range(count):
        depth = i / count
        twig = twigs[rng.randrange(4)][0]
        w = int(s * rng.uniform(0.2, 0.34))
        t = twig.resize((w, w), Image.LANCZOS).rotate(rng.uniform(0, 360), Image.BICUBIC, expand=True)
        a = t.getchannel("A").point(lambda v: 255 if v > 110 else 0)
        shade = 0.25 + 0.75 * depth ** 1.3
        g = 0.92 + 0.16 * rng.random()
        rgb = Image.merge("RGB", [c.point(lambda v, k=k: int(min(255, v * k))) for c, k in zip(t.convert("RGB").split(), (shade * 0.8 * g, shade * g, shade * 0.72))])
        lum = t.convert("L").point(lambda v, d=depth: int(min(255, 40 + 160 * d + v * 0.3)))
        x, y = rng.randrange(s), rng.randrange(s)
        for ox in (-s, 0, s):
            for oy in (-s, 0, s):
                if x + ox + t.size[0] > 0 and y + oy + t.size[1] > 0 and x + ox < s and y + oy < s:
                    canvas.paste(rgb, (x + ox, y + oy), a)
                    height.paste(lum, (x + ox, y + oy), a)
    rgb = soften(to_linear(np.asarray(canvas, dtype=np.float32) / 255.0), 0.3) * 0.95
    h = np.asarray(height, dtype=np.float32) / 255.0 * 14.0
    return rgb, normal_from(h, 0.3), np.full((s, s), 0.62)


def soften(rgb, amount):
    grey = rgb @ np.array([0.2126, 0.7152, 0.0722])
    return rgb * (1 - amount) + grey[:, :, None] * amount


def layer(name, asset, mode, src):
    if asset is None:
        return None
    def load(what):
        im = src(asset, what).convert("RGB")
        if im.size[0] != im.size[1]:
            # A long plank picture: laid twice, so that it is square.
            sq = Image.new("RGB", (im.size[0], im.size[0]))
            for y in range(0, im.size[0], im.size[1]):
                sq.paste(im, (0, y))
            im = sq
        return np.asarray(im.resize((SIZE, SIZE), Image.LANCZOS), dtype=np.float32) / 255.0
    rgb = to_linear(load("Diffuse"))
    arm = load("arm")
    nrm = load("nor_gl") * 2.0 - 1.0
    rgb = rgb * (0.45 + 0.55 * arm[:, :, :1])
    if mode == "tint":
        rgb = soften(rgb, 0.92)
        mean = rgb.mean()
        # Around a middle of 0.5, with dark spots and stains kept within bounds.
        rgb = 0.5 * np.clip(rgb / mean, 0.15, 1.9) ** 0.9
        rgb *= 0.5 / rgb.mean()
    elif mode == "soft":
        rgb = soften(rgb, 0.35) * 1.45
    return rgb, nrm, arm[:, :, 1]


def build_layers(root, src, save, write_import):
    albedo = np.zeros((ROWS * SIZE, COLS * SIZE, 3), np.uint8)
    normal = np.zeros((ROWS * SIZE, COLS * SIZE, 3), np.uint8)
    import json
    api = os.path.join(root, "assets", "_downloads", "_api", "textures.json")
    sizes = json.load(open(api)) if os.path.exists(api) else {}
    lines = []
    for i, (name, asset, mode, metal) in enumerate(LAYERS):
        if name == "SEAM":
            rgb, nrm, rough = make_seam()
        elif name == "PLAIN":
            rgb, nrm, rough = make_plain()
        elif name == "HEDGE":
            rgb, nrm, rough = make_hedge(root)
        else:
            rgb, nrm, rough = layer(name, asset, mode, src)
        y, x = i // COLS * SIZE, i % COLS * SIZE
        albedo[y:y + SIZE, x:x + SIZE] = (to_srgb(rgb) * 255.0 + 0.5).astype(np.uint8)
        packed = np.dstack([nrm[:, :, 0] * 0.5 + 0.5, nrm[:, :, 1] * 0.5 + 0.5, rough])
        normal[y:y + SIZE, x:x + SIZE] = (np.clip(packed, 0, 1) * 255.0 + 0.5).astype(np.uint8)
        metres = METRES.get(name, sizes.get(asset, {}).get("dimensions", [2000])[0] / 1000.0)
        mean = rgb.reshape(-1, 3).mean(0)
        lines.append("%s %.3f %.2f %.4f %.4f %.4f %.3f" % (name, metres, metal, mean[0], mean[1], mean[2], float(rough.mean())))
        print("   ", i, lines[-1])
    for rel, data, fine, quality in (("assets/buildings/kit_albedo.jpg", albedo, "false", 86), ("assets/buildings/kit_normal.jpg", normal, "true", 86)):
        Image.fromarray(data).save(os.path.join(root, rel), quality=quality, subsampling=0)
        write_import(rel, IMPORT_ARRAY, cols=COLS, rows=ROWS, fine=fine)
        print("  ", rel, os.path.getsize(os.path.join(root, rel)) // 1000, "kB")
    # Name, metres a copy covers, metal, average colour and roughness: read by game/world/kit/kit_look.gd.
    open(os.path.join(root, "assets/buildings/kit_layers.txt"), "w").write("\n".join(lines) + "\n")


def build(root, src_dir, save, write_import, import_2d, size=1024):
    def src(asset, name):
        return Image.open(os.path.join(src_dir, "%s__%s.jpg" % (asset, name)))
    os.makedirs(os.path.join(root, "assets/buildings"), exist_ok=True)
    build_layers(root, src, save, write_import)
