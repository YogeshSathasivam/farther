"""Run by Blender: reduces Poly Haven's scanned rocks to a few thousand
triangles each (their fine detail stays in the textures) and saves them as
single .glb files the game loads.

    Blender -b --factory-startup --python tools/art/process_rocks.py
"""
import os

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "assets", "_downloads", "models")
OUT = os.path.join(ROOT, "assets", "rocks")
TARGET_TRIS = 2200
ROCKS = [r for r in ["rock_07", "rock_09", "namaqualand_boulder_02", "stone_01"] if not os.environ.get("ONLY") or r == os.environ.get("ONLY")]

os.makedirs(OUT, exist_ok=True)
for name in ROCKS:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    folder = os.path.join(SRC, name)
    gltf = [f for f in os.listdir(folder) if f.endswith(".gltf")][0]
    bpy.ops.import_scene.gltf(filepath=os.path.join(folder, gltf))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    # Keep the largest piece if the file holds several.
    meshes.sort(key=lambda o: -len(o.data.polygons))
    keep = meshes[0]
    for o in list(bpy.context.scene.objects):
        if o is not keep:
            bpy.data.objects.remove(o, do_unlink=True)
    bpy.context.view_layer.objects.active = keep
    keep.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    tris = sum(len(p.vertices) - 2 for p in keep.data.polygons)
    for _ in range(4):
        now = sum(len(p.vertices) - 2 for p in keep.data.polygons)
        if now <= TARGET_TRIS * 1.2:
            break
        if _ == 1:
            # Loose shells stop the reduction; weld them first.
            bpy.ops.object.mode_set(mode="EDIT")
            bpy.ops.mesh.select_all(action="SELECT")
            bpy.ops.mesh.remove_doubles(threshold=0.0005)
            bpy.ops.object.mode_set(mode="OBJECT")
        mod = keep.modifiers.new("reduce", "DECIMATE")
        mod.ratio = TARGET_TRIS / float(now)
        bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.ops.object.shade_smooth()
    # Stand it on the ground, centred.
    xs = [v.co.x for v in keep.data.vertices]
    ys = [v.co.y for v in keep.data.vertices]
    zs = [v.co.z for v in keep.data.vertices]
    cx, cy, lo = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, min(zs)
    for v in keep.data.vertices:
        v.co.x -= cx
        v.co.y -= cy
        v.co.z -= lo
    keep.location = (0, 0, 0)
    after = sum(len(p.vertices) - 2 for p in keep.data.polygons)
    bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, name + ".glb"), export_format="GLB", export_image_format="JPEG", export_jpeg_quality=88, export_tangents=True, use_selection=False)
    print("ROCK %s: %d -> %d triangles, size %.2f x %.2f x %.2f m" % (name, tris, after, max(xs) - min(xs), max(ys) - min(ys), max(zs) - min(zs)))
