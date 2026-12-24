#!/usr/bin/env python3
"""Downloads the free (CC0) Poly Haven originals the game's textures are built from.

Originals go to assets/_downloads/, which is not stored in git. Run
tools/art/build_assets.py afterwards to turn them into the files the game loads.

    python3 tools/art/fetch_assets.py            # fetch everything missing
    python3 tools/art/fetch_assets.py --list     # show what would be fetched
"""
import concurrent.futures
import json
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DEST = os.path.join(ROOT, "assets", "_downloads")
AGENT = "FartherAssetFetch/1.0"
API = "https://api.polyhaven.com/files/"

T = ["Diffuse", "nor_gl", "arm"]
# asset id -> (resolution, [map names])
MAPS = {
    # Ground
    "leafy_grass": ("2k", T), "withered_grass": ("2k", T), "brown_mud_leaves_01": ("2k", T),
    "rock_face_03": ("2k", T), "aerial_beach_01": ("2k", T), "snow_02": ("2k", T),
    "dirt": ("2k", T), "rocky_trail": ("2k", T),
    # Roads
    "asphalt_04": ("2k", T), "asphalt_02": ("2k", T),
    # Bark
    "pine_bark": ("1k", T), "bark_brown_02": ("1k", T), "bark_willow": ("1k", T),
    # Leaves and twigs, taken from tree models
    "fir_tree_01": ("2k", ["twig_diff", "twig_alpha", "twig_nor_gl"]),
    "pine_tree_01": ("2k", ["twig_diff", "twig_alpha", "twig_nor_gl"]),
    "island_tree_02": ("2k", ["leaves_diff", "leaves_alpha", "leaves_nor_gl"]),
    "jacaranda_tree": ("2k", ["leaves_diff", "leaves_alpha", "leaves_nor_gl"]),
    "shrub_02": ("2k", ["Diffuse", "Alpha", "nor_gl"]),
    "searsia_lucida": ("2k", ["Diffuse", "Alpha", "nor_gl"]),
    # Buildings and street
    "red_brick_03": ("1k", T), "white_plaster_02": ("1k", T), "yellow_plaster": ("1k", T),
    "concrete_wall_008": ("1k", T), "roof_tiles_14": ("1k", T), "grey_roof_tiles_02": ("1k", T),
    "corrugated_iron": ("1k", T), "concrete_pavement": ("1k", T), "weathered_brown_planks": ("1k", T),
    "stone_wall_04": ("1k", T),
}
# The building kit: one layer each, in the order build_buildings.py lists them.
for _name in """red_brick medieval_red_brick yellow_brick painted_brick brick_wall_11 white_stucco white_stucco_02
        seaworn_sandstone_brick stone_wall rock_wall_11 white_sandstone_blocks_02 concrete_wall_009 concrete_slab_wall
        concrete_tiles_02 box_profile_metal_sheet corrugated_iron weathered_plank_siding brown_planks_05 white_planks_clean
        brown_planks_03 painted_metal_shutter roof_slates_03 clay_roof_tiles_02 roof_09 roof_slates_02 thatch_roof_angled
        bitumen concrete_pavement_02 cobblestone_floor_08 brick_pavement_03 clean_asphalt
        concrete_floor_worn_001 leafy_grass granite_tile marble_01 wood_cabinet_worn_long
        gravel_floor_02""".split():
    MAPS.setdefault(_name, ("1k", T))
# Whole models (glTF plus its textures)
MODELS = {
    "boulder_01": "1k", "rock_07": "1k", "rock_09": "1k", "rock_moss_set_01": "1k",
    "namaqualand_boulder_02": "1k", "stone_01": "1k",
}
# Furniture for the rooms behind the windows (build_interiors.py takes pictures of them).
for _name in """sofa_02 sofa_03 ArmChair_01 CoffeeTable_01 modern_coffee_table_01 television_02 wooden_bookshelf_worn
        painted_wooden_shelves steel_frame_shelves_01 steel_frame_shelves_03 metal_office_desk dining_table dining_chair_02
        GreenChair_01 SchoolChair_01 SchoolDesk_01 potted_plant_01 potted_plant_02 potted_plant_04 desk_lamp_arm_01
        BarberShopChair_01 CashRegister_01 CoffeeCart_01 wine_bottles_01 bar_chair_round_01 modern_ceiling_lamp_01
        hanging_picture_frame_01 hanging_picture_frame_02 fancy_picture_frame_01 side_table_01 drawer_cabinet
        painted_wooden_cabinet vintage_cabinet_01 modern_arm_chair_01 mid_century_lounge_chair wooden_display_shelves_01
        plastic_crate_01 wooden_crate_01 metal_tool_chest drill_press_01 round_wooden_table_01
        wicker_basket_01 cardboard_box_01 carrot_cake croissant ceramic_vase_01 brass_vase_01 electric_stove
        calathea_orbifolia_01 anthurium_botany_01 ClassicNightstand_01 Ottoman_01 modern_wooden_cabinet
        Chandelier_02 hanging_industrial_lamp""".split():
    MODELS[_name] = "1k"


def curl(url, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".part"
    r = subprocess.run(["curl", "-s", "-f", "-L", "-m", "600", "-A", AGENT, url, "-o", tmp])
    if r.returncode != 0 or not os.path.exists(tmp) or os.path.getsize(tmp) < 200:
        if os.path.exists(tmp):
            os.remove(tmp)
        return False
    os.replace(tmp, path)
    return True


def files_of(asset):
    cache = os.path.join(DEST, "_api", asset + ".json")
    if not os.path.exists(cache):
        if not curl(API + asset, cache):
            return None
    with open(cache) as f:
        return json.load(f)


def plan():
    jobs = []  # (url, path)
    # Sizes of the textures in metres, for build_buildings.py
    jobs.append(("https://api.polyhaven.com/assets?t=textures", os.path.join(DEST, "_api", "textures.json")))
    for asset, (res, maps) in MAPS.items():
        info = files_of(asset)
        if info is None:
            print("  not found:", asset)
            continue
        for m in maps:
            if m not in info:
                print("  %s has no map %s (has %s)" % (asset, m, ", ".join(k for k in info if k not in ("blend", "gltf", "usd", "fbx"))))
                continue
            entry = info[m][res] if res in info[m] else info[m][sorted(info[m])[0]]
            fmt = "png" if ("alpha" in m.lower() and "png" in entry) else ("jpg" if "jpg" in entry else "png")
            jobs.append((entry[fmt]["url"], os.path.join(DEST, "maps", "%s__%s.%s" % (asset, m, fmt))))
    for asset, res in MODELS.items():
        info = files_of(asset)
        if info is None or "gltf" not in info:
            print("  not found:", asset)
            continue
        entry = info["gltf"][res]["gltf"]
        base = os.path.join(DEST, "models", asset)
        jobs.append((entry["url"], os.path.join(base, os.path.basename(entry["url"]))))
        for rel, inc in entry.get("include", {}).items():
            jobs.append((inc["url"], os.path.join(base, rel)))
    return jobs


def main():
    jobs = plan()
    todo = [j for j in jobs if not os.path.exists(j[1])]
    print("%d files, %d to download" % (len(jobs), len(todo)))
    if "--list" in sys.argv:
        for url, path in todo:
            print(" ", os.path.relpath(path, ROOT))
        return 0
    failed = 0
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        for ok, (url, path) in zip(pool.map(lambda j: curl(*j), todo), todo):
            if not ok:
                failed += 1
                print("  FAILED", url)
    size = sum(os.path.getsize(os.path.join(d, f)) for d, _, fs in os.walk(DEST) for f in fs)
    print("done, %d failed, downloads folder is %.0f MB" % (failed, size / 1e6))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
