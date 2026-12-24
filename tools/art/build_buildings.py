"""Wall, roof and paving textures for buildings, packed into sheets the
building shader reads as layers. Called by tools/art/build_assets.py.

The order of the layers matters: game/world/town_builder.gd refers to them by number.
"""
from PIL import Image

WALLS = ["red_brick_03", "concrete_wall_008", "white_plaster_02", "yellow_plaster", "stone_wall_04", "weathered_brown_planks"]
ROOFS = ["grey_roof_tiles_02", "roof_tiles_14", "corrugated_iron", "concrete_pavement"]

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
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
slices/horizontal=%(cols)d
slices/vertical=%(rows)d
"""


def build(root, src_dir, save, write_import, import_2d, size=1024):
    import os

    def src(asset, name):
        return Image.open(os.path.join(src_dir, "%s__%s.jpg" % (asset, name)))

    for label, layers, cols, rows in (("walls", WALLS, 3, 2), ("roofs", ROOFS, 2, 2)):
        for name, kind in (("Diffuse", "albedo"), ("nor_gl", "normal"), ("arm", "arm")):
            sheet = Image.new("RGB", (cols * size, rows * size))
            for i, layer in enumerate(layers):
                tile = src(layer, name).convert("RGB").resize((size, size), Image.LANCZOS)
                sheet.paste(tile, ((i % cols) * size, (i // cols) * size))
            rel = "assets/buildings/%s_%s.jpg" % (label, kind)
            save(sheet, rel, 90)
            write_import(rel, IMPORT_ARRAY, cols=cols, rows=rows)
            print("  ", rel)
