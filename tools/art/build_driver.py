"""Builds the driver's arms, shared by every vehicle:

    tools/art/build_driver.sh [--quick] [--out=folder]

Writes assets/vehicles/driver_arms.glb. The rest of the driver is made with each vehicle, in interior.py."""
import os
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools", "art", "vehicles"))
import arms  # noqa: E402

t = time.time()
out = next((a[6:] for a in sys.argv[1:] if a.startswith("--out=")), os.path.join(ROOT, "assets", "vehicles"))
hand, bones, parts = arms.build("--quick" in sys.argv)
path = os.path.join(out, "driver_arms.glb")
far = arms.build_far(hand, [b[0] for b in bones])
total = arms.write_rigged(path, bones, [("", parts), ("_far", far)])
print("driver_arms: %d triangles, from outside %d, %.1f MB, %.1f s" % (total[""], total["_far"], os.path.getsize(path) / 1e6, time.time() - t))
for piece, _ in parts + far:
    print("   ", piece.name, {m: sum(len(i[4]) for i in it) for m, it in piece.parts.items()})
