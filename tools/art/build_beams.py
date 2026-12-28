"""Paints how headlamps throw their light: assets/vehicles/beam_dipped.png.
    python3 tools/art/build_beams.py      (needs numpy and Pillow)
Across and up are the tangents of the angle, as a spot light projects them; ANGLE must be the one in game/vehicle/headlamps.gd."""
import os
import numpy as np
from PIL import Image

ANGLE = 44.0
N = 512


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def bell(x, wide):
    return np.exp(-(x / wide) ** 2)


side = np.tan(np.radians(ANGLE))
at = ((np.arange(N) + .5) / N * 2 - 1) * side
h, v = np.meshgrid(np.degrees(np.arctan(at)), np.degrees(np.arctan(-at)))  # degrees to the right, and up

# Dipped: cut off just below the horizon; wide close by and narrower far off; a little stray light for signs and walls.
dipped = bell(h, 19 + 23 * smooth(.6, 7, -v)) * (1 - smooth(-.80, -.25, v)) * smooth(-40, -14, v)
dipped = dipped * (.55 + .45 * smooth(1.2, 6, -v))  # more of it close by, where there are feet and no faces
dipped = dipped + .014 * bell(h, 26) * bell(v, 9)

e = np.clip(dipped * (1 - smooth(ANGLE - 18, ANGLE - 1, np.hypot(h, v))), 0, 1)
e = np.where(e <= .0031308, e * 12.92, 1.055 * e ** (1 / 2.4) - .055)
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "vehicles", "beam_dipped.png")
Image.fromarray(np.uint8(np.round(e * 255)), "L").save(out, optimize=True)
