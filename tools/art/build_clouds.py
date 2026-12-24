#!/usr/bin/env python3
"""Makes the small block of 3-D noise that the clouds are carved from.

Red is the billowing shape, green the finer wisps that eat into its edges.
The block repeats without a seam in every direction. Run by hand:
    python3 tools/art/build_clouds.py
"""
import os

import numpy as np
from PIL import Image

N = 64
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
rng = np.random.default_rng(5)


def grid(f):
    a = (np.arange(N) + 0.5) / N * f
    return np.stack(np.meshgrid(a, a, a, indexing="ij"), -1)


def worley(f):
    """1 at scattered points, falling to 0 between them."""
    pts = rng.random((f, f, f, 3))
    p = grid(f)
    base = np.floor(p).astype(int)
    best = np.full((N, N, N), 9.0)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                c = base + np.array([dx, dy, dz])
                q = c + pts[c[..., 0] % f, c[..., 1] % f, c[..., 2] % f]
                best = np.minimum(best, ((q - p) ** 2).sum(-1))
    return 1.0 - np.clip(np.sqrt(best), 0, 1)


def perlin(f):
    g = rng.normal(size=(f, f, f, 3))
    g /= np.linalg.norm(g, axis=-1, keepdims=True)
    p = grid(f)
    b = np.floor(p).astype(int)
    t = p - b
    s = t * t * t * (t * (t * 6 - 15) + 10)
    out = 0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                d = np.array([dx, dy, dz])
                gi = g[(b[..., 0] + dx) % f, (b[..., 1] + dy) % f, (b[..., 2] + dz) % f]
                w = np.prod(np.where(d == 1, s, 1 - s), -1)
                out = out + w * (gi * (t - d)).sum(-1)
    return out


def spread(a):
    lo, hi = np.percentile(a, 0.5), np.percentile(a, 99.5)
    return np.clip((a - lo) / (hi - lo), 0, 1)


pn = spread(perlin(4) + 0.5 * perlin(8) + 0.25 * perlin(16))
wo = 0.6 * worley(4) + 0.28 * worley(8) + 0.12 * worley(16)
shape = spread(pn * 0.55 + spread(wo) * 0.75)
fine = spread(0.55 * worley(8) + 0.3 * worley(14) + 0.15 * worley(22))
vol = (np.stack([shape, fine, np.zeros_like(shape)], -1) * 255).astype(np.uint8)
sheet = np.zeros((N * 8, N * 8, 3), np.uint8)
for z in range(N):
    sheet[(z // 8) * N:(z // 8 + 1) * N, (z % 8) * N:(z % 8 + 1) * N] = vol[:, :, z]
out = os.path.join(ROOT, "assets/terrain/cloud_noise.png")
Image.fromarray(sheet).save(out)
with open(out + ".import", "w") as f:
    f.write("""[remap]

importer="3d_texture"
type="CompressedTexture3D"

[deps]

source_file="res://assets/terrain/cloud_noise.png"

[params]

compress/mode=3
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/channel_pack=0
mipmaps/generate=false
mipmaps/limit=-1
slices/horizontal=8
slices/vertical=8
""")
print("wrote", out)
