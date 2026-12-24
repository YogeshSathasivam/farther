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
# Whole models (glTF plus its textures)
MODELS = {
    "boulder_01": "1k", "rock_07": "1k", "rock_09": "1k", "rock_moss_set_01": "1k",
    "namaqualand_boulder_02": "1k", "stone_01": "1k",
}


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
