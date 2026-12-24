"""Pages drawn by the project itself, for what it models itself: the eye, and later coats, bags and the like."""
import os

import numpy as np

import mh

# Places on the first page of our own: name -> (x, y, size).
BOXES = {"eye": (0.0, 0.0, 0.25), "plain": (0.25, 0.0, 0.25)}


def pages(size):
    from PIL import Image
    a = np.zeros((size, size, 4), np.uint8)
    a[...] = (137, 137, 137, 255)
    b = np.zeros((size, size, 4), np.uint8)
    b[...] = (128, 128, 215, 255)
    q = size // 4
    eye = os.path.join(mh.SRC, "makehuman_system_assets", "eyes", "materials", "brownlight_eye.png")
    p = np.asarray(Image.open(eye).convert("RGB").resize((q, q), Image.LANCZOS), np.float32) / 255.0
    sat = (p.max(axis=2) - p.min(axis=2)) / np.maximum(p.max(axis=2), 0.01)
    yy, xx = np.mgrid[0:q, 0:q] / q
    iris = np.zeros((q, q), np.float32)
    for cx, cy in ((0.705, 0.303), (0.293, 0.775)):
        r = np.hypot(xx - cx, yy - cy)
        iris = np.maximum(iris, 1.0 - np.clip((r - 0.112) / 0.01, 0.0, 1.0))
    grey = p @ np.array([0.3, 0.6, 0.1], np.float32)
    white = p * 0.93
    neutral = np.clip(grey / max(float(np.median(grey[(iris > 0.9) & (grey > 0.12)])), 0.05), 0.0, 1.9) * 0.54
    out = white * (1.0 - iris[..., None]) + neutral[..., None] * iris[..., None]
    a[0:q, 0:q, :3] = (np.clip(out, 0, 1) * 255).astype(np.uint8)
    a[0:q, 0:q, 3] = (iris * 255).astype(np.uint8)
    b[0:q, 0:q] = (128, 128, 14, 255)
    return [(a, b)]


def make(name, v, floor, game, J, Part, sheet, page):
    raise KeyError(name)
