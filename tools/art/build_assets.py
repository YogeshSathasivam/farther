#!/usr/bin/env python3
"""Turns the Poly Haven originals in assets/_downloads/ into the texture files
the game loads, and writes Godot import settings beside them.

    python3 tools/art/fetch_assets.py
    python3 tools/art/build_assets.py [terrain] [road] [foliage] [buildings] [signs]
"""
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "assets", "_downloads", "maps")
Image.MAX_IMAGE_PIXELS = None

IMPORT_2D = """[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="res://%(res)s"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/normal_map=%(normal)d
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/fix_alpha_border=%(fix_alpha)s
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
"""

IMPORT_ARRAY = """[remap]

importer="2d_array_texture"
type="CompressedTexture2DArray"

[deps]

source_file="res://%(res)s"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/channel_pack=%(pack)d
mipmaps/generate=true
mipmaps/limit=-1
slices/horizontal=%(cols)d
slices/vertical=%(rows)d
"""


def src(asset, name):
    for ext in ("jpg", "png"):
        p = os.path.join(SRC, "%s__%s.%s" % (asset, name, ext))
        if os.path.exists(p):
            return Image.open(p)
    raise FileNotFoundError("%s %s: run tools/art/fetch_assets.py first" % (asset, name))


def out_path(rel):
    p = os.path.join(ROOT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    return p


def write_import(rel, template, **kw):
    """Writes import settings, unless they are already as wanted (so Godot does not re-import)."""
    kw.setdefault("normal", 0)
    kw.setdefault("fix_alpha", "true")
    text = template % dict(kw, res=rel)
    p = os.path.join(ROOT, rel + ".import")
    if os.path.exists(p):
        old = open(p).read()
        wanted = [l for l in text.splitlines() if "=" in l and not l.startswith("source_file")]
        if all(l in old for l in wanted):
            return
    with open(p, "w") as f:
        f.write(text)


def save(img, rel, quality=90):
    p = out_path(rel)
    if rel.endswith(".png"):
        img.save(p, optimize=True)
    else:
        img.convert("RGB").save(p, quality=quality, subsampling=0)
    return rel


def save_texture(img, rel, normal=False, quality=90):
    save(img, rel, quality)
    write_import(rel, IMPORT_2D, normal=1 if normal else 0)


# Order matters: the terrain shader refers to these layers by number.
TERRAIN_LAYERS = ["leafy_grass", "withered_grass", "brown_mud_leaves_01", "rock_face_03", "aerial_beach_01", "snow_02", "dirt", "rocky_trail"]


def build_terrain(size=1024):
    cols, rows = 4, 2
    for name, kind in (("Diffuse", "albedo"), ("nor_gl", "normal"), ("arm", "arm")):
        sheet = Image.new("RGB", (cols * size, rows * size))
        for i, layer in enumerate(TERRAIN_LAYERS):
            tile = src(layer, name).convert("RGB").resize((size, size), Image.LANCZOS)
            sheet.paste(tile, ((i % cols) * size, (i // cols) * size))
        rel = "assets/terrain/terrain_%s.jpg" % kind
        save(sheet, rel, 92)
        write_import(rel, IMPORT_ARRAY, cols=cols, rows=rows, pack=0)
        print("  ", rel)
    # Average colour of each layer, so the shader can keep colours steady far away.
    lines = []
    for layer in TERRAIN_LAYERS:
        r, g, b = src(layer, "Diffuse").convert("RGB").resize((1, 1), Image.BOX).getpixel((0, 0))
        lines.append("%s %d %d %d" % (layer, r, g, b))
    open(out_path("assets/terrain/layers.txt"), "w").write("\n".join(lines) + "\n")


def build_road(size=2048):
    for asset, short in (("asphalt_04", "asphalt_a"), ("asphalt_02", "asphalt_b"), ("rocky_trail", "gravel")):
        for name, kind in (("Diffuse", "albedo"), ("nor_gl", "normal"), ("arm", "arm")):
            img = src(asset, name).convert("RGB")
            if img.size[0] != size:
                img = img.resize((size, size), Image.LANCZOS)
            rel = "assets/road/%s_%s.jpg" % (short, kind)
            save_texture(img, rel, normal=(kind == "normal"))
            print("  ", rel)


def main():
    want = sys.argv[1:] or ["terrain", "road", "foliage", "buildings", "signs"]
    if "terrain" in want:
        print("terrain")
        build_terrain()
    if "road" in want:
        print("road")
        build_road()
    if "foliage" in want:
        import build_foliage
        print("foliage")
        build_foliage.build(ROOT, SRC, save, write_import, IMPORT_2D, IMPORT_ARRAY, os.environ.get("ART_DEBUG"))
    if "buildings" in want:
        import build_buildings
        print("buildings")
        build_buildings.build(ROOT, SRC, save, write_import, IMPORT_2D)
    if "signs" in want:
        import build_signs
        print("signs")
        build_signs.build(ROOT, write_import, IMPORT_ARRAY, IMPORT_2D)
    return 0


if __name__ == "__main__":
    sys.exit(main())
