#!/usr/bin/env python3
"""Reads the pictures of tests/shimmer_look.tscn and says how much each kind of smoothing shimmers, and where.

mean, worst hundredth, over 12: how much the error against the true picture changes from one picture to the next, in
steps of 255. Blur counts as an error too. flashing: how much points go to and fro over three pictures, as a share of
what they do in the true picture; more than 100 % is shimmer, less is blur.
"""
import glob, os, sys
import numpy as np
from PIL import Image

folder = sys.argv[1]


def flashing(paths):
    pics = [read(p).mean(axis=2) for p in paths]
    return float(np.mean([np.abs(a - 2 * b + c).mean() for a, b, c in zip(pics, pics[1:], pics[2:])]))


def read(path):
    raw = np.fromfile(path, dtype=np.uint8)
    w, h = np.frombuffer(raw[:8].tobytes(), dtype=np.uint32)
    return raw[8:].reshape(h, w, 3).astype(np.float32)


names = sorted({os.path.basename(p).rsplit("_", 2)[0] for p in glob.glob(folder + "/*.rgb")})
speeds = sorted({int(p.rsplit("_", 2)[1]) for p in glob.glob(folder + "/*.rgb")})
for kmh in speeds:
    truth = [read(p) for p in sorted(glob.glob(f"{folder}/truth_{kmh}_*.rgb"))]
    calm = flashing(sorted(glob.glob(f"{folder}/truth_{kmh}_*.rgb")))
    for name in names:
        if name == "truth":
            continue
        last, total, n = None, 0.0, 0
        for p, t in zip(sorted(glob.glob(f"{folder}/{name}_{kmh}_*.rgb")), truth):
            e = (read(p) - t).mean(axis=2)
            if last is not None:
                total, n = total + np.abs(e - last), n + 1
            last = e
        heat = total / n
        print(f"{kmh:4d} km/h  {name:6s} mean {heat.mean():5.2f}   worst hundredth {np.percentile(heat, 99):5.1f}   over 12: {100 * (heat > 12).mean():5.2f} %   flashing {100 * flashing(sorted(glob.glob(f"{folder}/{name}_{kmh}_*.rgb"))) / calm:4.0f} %")
        Image.fromarray(np.clip(heat * 6, 0, 255).astype(np.uint8)).save(f"{folder}/heat_{name}_{kmh}.png")
        Image.fromarray(read(sorted(glob.glob(f"{folder}/{name}_{kmh}_*.rgb"))[8]).astype(np.uint8)).save(f"{folder}/pic_{name}_{kmh}.png")
