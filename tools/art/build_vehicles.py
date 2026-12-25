"""Builds the game's vehicle models:

    tools/art/build_vehicles.sh [names] [--light|--near]     (--light: only the light copies seen in traffic; --near: only those shown close by)

Reads tools/art/vehicles/specs.json (written by tools/art/dump_specs.gd, so the models match the physics)
and writes assets/vehicles/<name>.glb."""
import json
import os
import sys
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools", "art", "vehicles"))
import body as bd  # noqa: E402
import designs  # noqa: E402
import designs_more  # noqa: E402
import designs_heavy  # noqa: E402,F401  (these add their vehicles to designs.ALL)
import designs_bus  # noqa: E402,F401
import designs_camper  # noqa: E402,F401
import doors  # noqa: E402
import interior  # noqa: E402
import parts  # noqa: E402
import surf  # noqa: E402
import trailers  # noqa: E402
import wheels  # noqa: E402

OUT = os.path.join(ROOT, "assets", "vehicles")


def main():
    args = sys.argv[1:]
    quick = "--quick" in args
    out = next((a[6:] for a in args if a.startswith("--out=")), OUT)
    if "rims" in args or not [a for a in args if not a.startswith("--")]:
        t = time.time()
        pieces = []
        wheels.build_rims(pieces)
        surf.write_glb(os.path.join(out, "rims.glb"), pieces)
        print("rims: %s, %.1f s" % (", ".join("%s %d" % (p.name, p.triangles()) for p in pieces), time.time() - t))
        if "rims" in args:
            args.remove("rims")
            if not [a for a in args if not a.startswith("--")]:
                return
    specs = json.load(open(os.path.join(ROOT, "tools", "art", "vehicles", "specs.json")))
    everything = not [a for a in args if not a.startswith("--")]
    if "trailers" in args or everything:
        trailers.build(specs["trailers"], os.path.join(out, "trailers"), [a[7:] for a in args if a.startswith("--only=")])
        if not everything:
            args.remove("trailers")
            if not [a for a in args if not a.startswith("--")]:
                return
    names = [a for a in args if not a.startswith("--")] or list(designs.ALL)
    for name in names:
        t = time.time()
        spec = specs[name]
        b = bd.Body(spec, designs.ALL[name](spec))
        if "--light" not in args and "--near" not in args:
            pieces = []
            if "--inside" not in args:
                bd.shell(b, 0.022 if quick else b.D.get("net", 0.017), pieces)
            extras = surf.Piece("extras")
            parts.lamps(b, extras)
            parts.mirrors(b, extras)
            parts.handles(b, extras)
            parts.exhausts(b, extras)
            parts.plates(b, extras)
            parts.fin(b, extras)
            parts.rails(b, extras)
            parts.towing(b, extras)
            pieces.append(extras)
            if "extra" in b.D:
                b.D["extra"](b, pieces, False)
            parts.wipers(b, pieces)
            parts.wings(b, pieces)
            wheels.build_wheel(spec, b.D, pieces)
            if "--outside" not in args:
                interior.build_cabin(b, pieces)
                if "--inside" not in args:
                    doors.split_doors(b, interior.Cabin(b), pieces)
            if "--count" in args:
                for p in pieces:
                    print("   ", p.name, {m: sum(len(i[4]) for i in it) for m, it in p.parts.items()})
            path = os.path.join(out, name + ".glb")
            surf.write_glb(path, pieces)
            print("%s: %d triangles, %.1f MB, %.1f s" % (name, sum(p.triangles() for p in pieces), os.path.getsize(path) / 1e6, time.time() - t))
        near = []
        if "--light" not in args:
            bd.build_near(b, near)
            if "extra" in b.D:
                b.D["extra"](b, near, True)
            wheels.build_near_wheel(spec, b.D, near)
            surf.write_glb(os.path.join(out, name + "_near.glb"), near)
            print("%s: near copy %s, %.1f s" % (name, ", ".join("%s %d" % (p.name, p.triangles()) for p in near), time.time() - t))
            if "--count" in args:
                print("   ", {m: sum(len(i[4]) for i in it) for m, it in near[0].parts.items()})
        if "--near" in args:
            continue
        light = []
        bd.build_light(b, light)
        if "extra" in b.D:
            b.D["extra"](b, light, True)
        wheels.build_light_wheel(spec, b.D, light)
        surf.write_glb(os.path.join(out, name + "_lod.glb"), light)
        print("%s: light copy %d triangles" % (name, sum(p.triangles() for p in light)))


main()
