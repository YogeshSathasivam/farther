#!/usr/bin/env python3
"""Downloads the CC0 MakeHuman originals the game's people are built from.

Everything goes to assets/_downloads/makehuman/, which is not stored in git. Only the asset packs their
makers publish as CC0 are used, and only the asset folder of the MakeHuman program (its code is not CC0).

    python3 tools/art/people/fetch.py
"""
import os
import re
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
DEST = os.path.join(ROOT, "assets", "_downloads", "makehuman")
AGENT = "FartherAssetFetch/1.0"
COMMIT = "a8bc2d54ff0ac92e78ff71431b1023eda42bf482"
BASE = "https://codeload.github.com/makehumancommunity/makehuman/zip/" + COMMIT
PACKS = "https://files.makehumancommunity.org/asset_packs/%s/%s_cc0.zip"
NAMES = ["makehuman_system_assets", "skins01", "skins02", "hair01", "suits01", "shirts01", "pants01", "shoes01",
         "skirts01", "dress01", "hats01", "glasses01", "eyebrows01", "eyelashes01", "bodyparts05"]
PLAIN = re.compile(r"\.(obj|mhclo|mhmat|mhskel|mhw|mhpxy|proxy|target|json|txt|md|png|jpe?g|thumb|bvh|mhuv|mhm)$", re.I)


def fetch(url, path):
    if os.path.exists(path):
        return True
    os.makedirs(os.path.dirname(path), exist_ok=True)
    part = path + ".part"
    r = subprocess.run(["curl", "-s", "-f", "-L", "--proto", "=https", "--proto-redir", "=https", "-m", "1500", "-A", AGENT, url, "-o", part])
    if r.returncode != 0:
        return False
    os.replace(part, path)
    return True


def unpack(archive, folder, keep):
    """Takes out plain data files only, each kept inside its own folder."""
    if os.path.isdir(folder):
        return
    base = os.path.realpath(folder)
    with zipfile.ZipFile(archive) as z:
        for info in z.infolist():
            name = keep(info.filename)
            if name is None or info.is_dir() or not PLAIN.search(name):
                continue
            path = os.path.realpath(os.path.join(base, name))
            if not path.startswith(base + os.sep):
                continue
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with z.open(info) as src, open(path, "wb") as out:
                out.write(src.read())


def data_only(name):
    m = re.match(r"[^/]+/makehuman/data/(.+)$", name)
    return m.group(1) if m else None


def main():
    failed = 0
    base = os.path.join(DEST, "_zip", "base.zip")
    if fetch(BASE, base):
        unpack(base, os.path.join(DEST, "base"), data_only)
    else:
        failed += 1
        print("  FAILED", BASE)
    for name in NAMES:
        path = os.path.join(DEST, "_zip", name + ".zip")
        if fetch(PACKS % (name, name), path):
            unpack(path, os.path.join(DEST, name), lambda n: n)
            print("  ready", name)
        else:
            failed += 1
            print("  FAILED", name)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
