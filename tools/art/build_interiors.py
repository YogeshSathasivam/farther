"""Takes pictures of the rooms seen through the windows of the game's buildings, with Blender.

    blender -b --factory-startup -P tools/art/build_interiors.py -- <work folder> [names...]
    python3 tools/art/build_interiors.py <work folder>       # then: puts the pictures together

A room is a box open to the front. The camera stands as far before the opening as the room is deep, so that
the opening fills the picture; game/shaders/kit.gdshader works back from there to walls, floor and ceiling.
"""
import math
import os
import random
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# In the order the shader counts them: see ROOMS in kit.gdshader and Room in kit_parts.h.
ROOMS = ["living_a", "living_b", "living_c", "living_d", "kitchen_a", "kitchen_b", "bedroom_a", "bedroom_b", "dining_a", "study",
         "office_a", "office_b", "office_c", "office_d", "hotel_a", "hotel_b", "school_a", "school_b", "ward_a", "ward_b",
         "works_a", "works_b", "stair_a", "stair_b"]
SHOPS = ["cafe", "clothes", "books", "grocer", "barber", "phones", "chemist", "meals", "bar", "flowers", "home", "bikes",
         "market", "news", "lobby", "hall"]


def join(work):
    from PIL import Image
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import build_assets
    for names, cols, size, rel in ((ROOMS, 6, (512, 512), "assets/buildings/kit_rooms.jpg"), (SHOPS, 4, (1024, 512), "assets/buildings/kit_shops.jpg")):
        rows = (len(names) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * size[0], rows * size[1]))
        for i, name in enumerate(names):
            img = Image.open(os.path.join(work, name + ".png")).convert("RGB").resize(size, Image.LANCZOS)
            sheet.paste(img, (i % cols * size[0], i // cols * size[1]))
        sheet.save(os.path.join(ROOT, rel), quality=88, subsampling=0)
        build_assets.write_import(rel, build_assets.IMPORT_ARRAY, cols=cols, rows=rows, pack=0)
        print(rel, os.path.getsize(os.path.join(ROOT, rel)) // 1000, "kB")


def shoot(work, only):
    import bpy
    from mathutils import Vector
    models = os.path.join(ROOT, "assets", "_downloads", "models")
    maps = os.path.join(ROOT, "assets", "_downloads", "maps")
    kept = {}
    mats = {}
    rng = random.Random(1)

    def lin(c):
        c = c.lstrip("#")
        v = [int(c[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
        return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in v) + (1.0,)

    def mat(colour, rough=0.6, metal=0.0, glow=0.0, texture=None, scale=1.0):
        key = (colour, rough, metal, glow, texture, scale)
        if key in mats:
            return mats[key]
        m = bpy.data.materials.new("m%d" % len(mats))
        m.use_nodes = True
        t = m.node_tree
        b = t.nodes["Principled BSDF"]
        b.inputs["Base Color"].default_value = lin(colour)
        b.inputs["Roughness"].default_value = rough
        b.inputs["Metallic"].default_value = metal
        if glow:
            b.inputs["Emission Color"].default_value = lin(colour)
            b.inputs["Emission Strength"].default_value = glow
        if texture:
            img = t.nodes.new("ShaderNodeTexImage")
            img.image = bpy.data.images.load(os.path.join(maps, texture + "__Diffuse.jpg"), check_existing=True)
            img.projection = "BOX"
            img.projection_blend = 0.1
            co = t.nodes.new("ShaderNodeTexCoord")
            mp = t.nodes.new("ShaderNodeMapping")
            mp.inputs["Scale"].default_value = (1 / scale,) * 3
            t.links.new(co.outputs["Object"], mp.inputs["Vector"])
            t.links.new(mp.outputs["Vector"], img.inputs["Vector"])
            mix = t.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            mix.inputs["B"].default_value = lin(colour)
            t.links.new(img.outputs["Color"], mix.inputs["A"])
            t.links.new(mix.outputs["Result"], b.inputs["Base Color"])
        mats[key] = m
        return m

    # x to the right, y away from the window, z up; the opening is at y = 0.
    def box(x0, y0, z0, x1, y1, z1, m, turn=0.0, bevel=0.0):
        me = bpy.data.meshes.new("b")
        w, d, h = (x1 - x0) / 2, (y1 - y0) / 2, (z1 - z0) / 2
        v = [(sx * w, sy * d, sz * h) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
        me.from_pydata(v, [], [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)])
        o = bpy.data.objects.new("b", me)
        o.location = ((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
        o.rotation_euler[2] = turn
        me.materials.append(m)
        bpy.context.scene.collection.objects.link(o)
        if bevel:
            b = o.modifiers.new("b", "BEVEL")
            b.width = bevel
            b.segments = 3
        return o

    def round_(x, y, z0, z1, r0, r1, m, n=24):
        bpy.ops.mesh.primitive_cone_add(vertices=n, radius1=r0, radius2=r1, depth=z1 - z0, location=(x, y, (z0 + z1) / 2))
        o = bpy.context.object
        o.data.materials.append(m)
        for p in o.data.polygons:
            p.use_smooth = len(p.vertices) == 4
        return o

    def ball(x, y, z, r, m, sz=1.0):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, radius=r, location=(x, y, z))
        o = bpy.context.object
        o.scale[2] = sz
        o.data.materials.append(m)
        for p in o.data.polygons:
            p.use_smooth = True
        return o

    def model(name, x, y, z=0.0, turn=0.0, height=None, width=None):
        if name not in kept:
            before = set(bpy.data.objects)
            path = os.path.join(models, name)
            files = [f for f in os.listdir(path) if f.endswith(".gltf")] if os.path.isdir(path) else []
            if not files:
                print("missing", name)
                return
            bpy.ops.import_scene.gltf(filepath=os.path.join(path, files[0]))
            new = [o for o in bpy.data.objects if o not in before]
            lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
            bpy.context.view_layer.update()
            for o in new:
                if o.type == "MESH":
                    for c in o.bound_box:
                        p = o.matrix_world @ Vector(c)
                        lo = Vector(map(min, lo, p))
                        hi = Vector(map(max, hi, p))
            kept[name] = ([(o.data, o.matrix_world.copy()) for o in new if o.type == "MESH"], lo, hi)
            for o in new:
                bpy.data.objects.remove(o)
        parts, lo, hi = kept[name]
        k = 1.0
        if height:
            k = height / max(hi.z - lo.z, 1e-3)
        elif width:
            k = width / max(hi.x - lo.x, 1e-3)
        holder = bpy.data.objects.new("h", None)
        bpy.context.scene.collection.objects.link(holder)
        holder.location = (x, y, z)
        holder.rotation_euler[2] = turn
        holder.scale = (k,) * 3
        mid = Vector(((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z))
        for data, world in parts:
            o = bpy.data.objects.new("p", data)
            bpy.context.scene.collection.objects.link(o)
            o.parent = holder
            world = world.copy()
            world.translation -= mid
            o.matrix_local = world
        return (hi - lo) * k

    def lamp(x, y, z, power, colour="#ffd9ac", r=0.12):
        d = bpy.data.lights.new("l", "POINT")
        d.energy = power
        d.color = lin(colour)[:3]
        d.shadow_soft_size = r
        o = bpy.data.objects.new("l", d)
        o.location = (x, y, z)
        bpy.context.scene.collection.objects.link(o)

    def panel_light(x, y, z, w, d, power, colour="#ffffff"):
        l = bpy.data.lights.new("a", "AREA")
        l.shape = "RECTANGLE"
        l.size, l.size_y, l.energy, l.color = w, d, power, lin(colour)[:3]
        o = bpy.data.objects.new("a", l)
        o.location = (x, y, z)
        bpy.context.scene.collection.objects.link(o)
        box(x - w / 2, y - d / 2, z + 0.01, x + w / 2, y + d / 2, z + 0.03, mat("#ffffff", glow=3.0))

    def shell(w, d, h, wall, floor, ceiling="#f0eee8", back=None):
        box(-w / 2 - 0.1, -0.02, -0.1, w / 2 + 0.1, d + 0.1, 0, floor)
        box(-w / 2 - 0.1, -0.02, h, w / 2 + 0.1, d + 0.1, h + 0.1, mat(ceiling, 0.9))
        box(-w / 2 - 0.1, -0.02, 0, -w / 2, d + 0.1, h, wall)
        box(w / 2, -0.02, 0, w / 2 + 0.1, d + 0.1, h, wall)
        box(-w / 2, d, 0, w / 2, d + 0.1, h, back or wall)
        skirt = mat("#e8e4da", 0.5)
        box(-w / 2, d - 0.02, 0, w / 2, d, 0.12, skirt)
        box(-w / 2, 0, 0, -w / 2 + 0.02, d, 0.12, skirt)
        box(w / 2 - 0.02, 0, 0, w / 2, d, 0.12, skirt)

    def picture(x, y, z, w, h, side=0, c=None):
        c = c or rng.choice(["#c8583a", "#3a6a8a", "#d8b04a", "#4a7a5a", "#e8dcc8", "#7a4a6a"])
        f = mat(rng.choice(["#1a1a1a", "#7a5a38", "#e8e4dc"]), 0.4)
        inner, art = mat("#f2eee4", 0.8), mat(c, 0.8)
        if side == 0:
            box(x - w / 2, y - 0.03, z, x + w / 2, y, z + h, f)
            box(x - w / 2 + 0.03, y - 0.035, z + 0.03, x + w / 2 - 0.03, y - 0.02, z + h - 0.03, inner)
            box(x - w * 0.3, y - 0.04, z + h * 0.2, x + w * 0.3, y - 0.02, z + h * 0.8, art)
        else:
            s = side
            box(min(x, x - s * 0.03), y - w / 2, z, max(x, x - s * 0.03), y + w / 2, z + h, f)
            box(min(x, x - s * 0.035), y - w / 2 + 0.03, z + 0.03, max(x, x - s * 0.035), y + w / 2 - 0.03, z + h - 0.03, inner)
            box(min(x, x - s * 0.04), y - w * 0.3, z + h * 0.2, max(x, x - s * 0.04), y + w * 0.3, z + h * 0.8, art)

    def books(x0, x1, y0, y1, z, tall=0.26):
        x = x0
        while x < x1 - 0.03:
            t = rng.uniform(0.02, 0.05)
            h = tall * rng.uniform(0.7, 1.0)
            c = rng.choice(["#7a2a24", "#22405a", "#c8a860", "#2f5a44", "#d8d0bc", "#4a3040", "#b86a3a", "#1f2428", "#6a8a98", "#e4e0d4"])
            box(x, y0 + rng.uniform(0, 0.03), z, x + t - 0.003, y1, z + h, mat(c, 0.7))
            x += t

    def shelves(x0, x1, y0, y1, h, rows, wood, fill, base=0.0):
        box(x0, y1 - 0.02, base, x1, y1, h, wood)
        box(x0, y0, base, x0 + 0.03, y1, h, wood)
        box(x1 - 0.03, y0, base, x1, y1, h, wood)
        for r in range(rows + 1):
            z = base + (h - base) * r / rows
            box(x0, y0, z, x1, y1, z + 0.03, wood)
            if r < rows:
                fill(x0 + 0.05, x1 - 0.05, y0 + 0.02, y1 - 0.03, z + 0.03, (h - base) / rows - 0.05)

    PACK = ["#c83a2a", "#e8b030", "#2a6aa8", "#3a8a4a", "#f0f0ea", "#e07a2a", "#7a3a8a", "#28a0a8", "#d8d0b8", "#1a1e24"]

    def goods(kinds=PACK, w=(0.06, 0.2), k=0.95):
        def fill(x0, x1, y0, y1, z, room):
            x = x0
            while x < x1 - 0.05:
                t = rng.uniform(*w)
                n = rng.randint(1, 4)
                c = mat(rng.choice(kinds), 0.45)
                h = min(room * k, rng.uniform(0.12, 0.34))
                for _ in range(n):
                    if x + t > x1:
                        x = x1
                        break
                    box(x, y0, z, x + t - 0.008, y1, z + h, c)
                    x += t
        return fill

    def bottles(x0, x1, y0, y1, z, room):
        x = x0 + 0.05
        while x < x1 - 0.04:
            c = rng.choice(["#2a4a2a", "#7a3a1a", "#d8d8c8", "#1a2a3a", "#c89a3a"])
            h = min(room * 0.9, rng.uniform(0.24, 0.32))
            round_(x, (y0 + y1) / 2, z, z + h * 0.65, 0.038, 0.036, mat(c, 0.15), 12)
            round_(x, (y0 + y1) / 2, z + h * 0.65, z + h, 0.03, 0.012, mat(c, 0.15), 12)
            x += rng.uniform(0.085, 0.12)

    def pendant(x, y, top, z, c="#1c1c1c", power=60, r=0.2, colour="#ffcf98"):
        round_(x, y, z + 0.2, top, 0.006, 0.006, mat("#111111"), 6)
        o = round_(x, y, z, z + 0.22, r, 0.05, mat(c, 0.4), 28)
        ball(x, y, z + 0.02, 0.05, mat("#ffe2b8", glow=18.0))
        lamp(x, y, z - 0.08, power, colour)

    def monitor(x, y, z, turn=0.0, c="#8ab4d8"):
        o = box(x - 0.28, y - 0.015, z + 0.12, x + 0.28, y + 0.015, z + 0.46, mat("#101214", 0.3), turn)
        box(x - 0.265, y - 0.02, z + 0.135, x + 0.265, y - 0.014, z + 0.445, mat(c, glow=1.2), turn)
        box(x - 0.03, y, z, x + 0.03, y + 0.04, z + 0.2, mat("#16181a"))
        box(x - 0.12, y - 0.08, z, x + 0.12, y + 0.1, z + 0.012, mat("#16181a"))

    def figure(x, y, coat, trousers, turn=0.0, z=0.0):
        # A dress form on a stand.
        skin = mat("#e6ddd0", 0.5)
        round_(x, y, z, z + 0.03, 0.18, 0.17, mat("#a8a8a8", 0.3, 1.0))
        for s in (-0.09, 0.09):
            round_(x + s, y, z + 0.06, z + 0.88, 0.055, 0.085, mat(trousers, 0.9))
        o = round_(x, y, z + 0.82, z + 1.42, 0.17, 0.2, mat(coat, 0.9))
        o.scale[1] = 0.62
        for s in (-1, 1):
            a = round_(x + s * 0.24, y, z + 0.82, z + 1.4, 0.04, 0.06, mat(coat, 0.9))
        ball(x, y, z + 1.42, 0.2, mat(coat, 0.9), 0.35).scale[1] = 0.62
        round_(x, y, z + 1.45, z + 1.56, 0.05, 0.05, skin)
        ball(x, y, z + 1.66, 0.1, skin, 1.25)

    def rail(x0, x1, y, z, colours):
        steel = mat("#b0b4b8", 0.25, 1.0)
        for x in (x0, x1):
            round_(x, y, 0, z, 0.014, 0.014, steel, 10)
        box(x0, y - 0.012, z - 0.012, x1, y + 0.012, z + 0.012, steel)
        x = x0 + 0.06
        while x < x1 - 0.05:
            c = mat(rng.choice(colours), 0.9)
            l = rng.uniform(0.65, 0.95)
            box(x, y - 0.22, z - 0.06 - l, x + 0.035, y + 0.22, z - 0.06, c, rng.uniform(-0.08, 0.08), 0.015)
            x += rng.uniform(0.045, 0.075)

    def sill_things():
        pass

    wood = lambda c="#ffffff", s=1.4: mat(c, 0.45, texture="wood_cabinet_worn_long", scale=s)
    plank = lambda c="#ffffff", s=2.0: mat(c, 0.5, texture="brown_planks_05", scale=s)
    tile = lambda c="#d8d4cc": mat(c, 0.3, texture="concrete_floor_worn_001", scale=2.4)
    brick = lambda c="#ffffff": mat(c, 0.8, texture="red_brick", scale=1.6)

    W, D, H = 4.2, 4.2, 2.9

    def rug(x0, y0, x1, y1, c, c2):
        box(x0, y0, 0.0, x1, y1, 0.012, mat(c, 0.95))
        box(x0 + 0.12, y0 + 0.12, 0.0, x1 - 0.12, y1 - 0.12, 0.014, mat(c2, 0.95))

    def living(wall, floor, sofa, k):
        shell(W, D, H, mat(wall, 0.9), floor)
        rug(-1.3, 0.9, 1.3, 3.0, *[("#8a3a34", "#a8584a"), ("#3a4a5a", "#c8c0b0"), ("#d8d0c0", "#b8a888"), ("#4a5a44", "#d0c8a8")][k % 4])
        model(sofa, 0.0 if k % 2 else -0.35, D - 0.62, 0, 0.0, width=2.1)
        model(["CoffeeTable_01", "modern_coffee_table_01"][k % 2], 0.0, 2.05, 0, 0, height=0.42)
        model(["mid_century_lounge_chair", "ArmChair_01", "modern_arm_chair_01", "Ottoman_01"][k % 4], 1.45, 1.8, 0, -1.9, height=0.8 if k != 3 else 0.42)
        if k % 2 == 0:
            model("wooden_bookshelf_worn", -W / 2 + 0.25, 2.2, 0, math.pi / 2, height=1.95)
        else:
            shelves(-1.0, 0.9, D - 0.02 - 0.24, D - 0.02, 2.55, 1, wood("#c8b090"), lambda *a: books(a[0], a[1], a[2], a[3], a[4]), 2.1)
            box(-W / 2, 1.2, 0, -W / 2 + 0.42, 2.9, 0.5, wood("#e0c8a8"))
            box(-W / 2 + 0.1, 1.45, 0.62, -W / 2 + 0.14, 2.65, 1.3, mat("#0c0e12", 0.2))
        model(["potted_plant_01", "potted_plant_02", "calathea_orbifolia_01", "potted_plant_04"][k % 4], 1.65, D - 0.5, 0, 0, height=[1.3, 1.1, 0.95, 1.2][k % 4])
        if k % 2 == 0:
            picture(-0.35, D, 1.45, 1.1, 0.75)
            picture(0.75, D, 1.55, 0.45, 0.6)
        picture(W / 2, 2.6, 1.4, 0.7, 0.9, 1)
        round_(-1.62, D - 0.45, 0, 1.45, 0.012, 0.012, mat("#b89a58", 0.3, 1.0), 8)
        round_(-1.62, D - 0.45, 1.38, 1.7, 0.2, 0.13, mat("#ffe0b0", glow=3.2), 24)
        lamp(-1.62, D - 0.6, 1.3, 45)
        if k % 2:
            pendant(0, 2.1, H, 2.05, "#e8e0d0", 70)
        else:
            round_(0, 2.1, H - 0.12, H, 0.24, 0.26, mat("#fff0d8", glow=5.0))
            lamp(0, 2.1, H - 0.35, 90)

    def kitchen(front, top, wall, k):
        shell(W, D, H, mat(wall, 0.85), tile("#d8d0c4") if k else plank("#d8c0a0"))
        body, stone, steel = mat(front, 0.4), mat(top, 0.25), mat("#c0c4c8", 0.25, 1.0)
        for i in range(5):
            x0 = -1.95 + 0.78 * i
            box(x0, D - 0.62, 0.1, x0 + 0.76, D, 0.88, body, 0, 0.006)
            box(x0 + 0.3, D - 0.64, 0.76, x0 + 0.46, D - 0.62, 0.775, steel)
            if i != 2:
                box(x0, D - 0.36, 1.5, x0 + 0.76, D, 2.25, body, 0, 0.006)
        box(-2.0, D - 0.66, 0.88, 1.98, D, 0.92, stone)
        box(-2.0, D - 0.02, 0.92, 1.98, D, 1.5, mat("#e8ecec" if k else "#8ab0a8", 0.15))
        model("electric_stove", 0.0, D - 0.42, 0, 0, height=0.93)
        box(-0.38, D - 0.45, 1.75, 0.38, D, 1.95, steel)
        box(-0.14, D - 0.3, 1.95, 0.14, D, H, steel)
        box(1.5, 2.35, 0, 2.1, 3.1, 1.95, mat("#e8eaec", 0.3), 0, 0.02)
        for i in range(6):
            round_(-1.7 + i * 0.16, D - 0.2, 0.92, 1.06 + 0.04 * (i % 3), 0.045, 0.045, mat(rng.choice(PACK), 0.4), 14)
        model("round_wooden_table_01" if k else "dining_table", -0.2, 1.75, 0, 0, height=0.75)
        for a in range(4):
            g = a * math.pi / 2 + 0.7
            model("dining_chair_02" if k else "GreenChair_01", -0.2 + math.cos(g) * 0.95, 1.75 + math.sin(g) * 0.8, 0, g + math.pi / 2, height=0.92)
        ball(-0.3, 1.75, 0.85, 0.1, mat("#c84a2a", 0.4))
        ball(-0.12, 1.7, 0.83, 0.07, mat("#d8a020", 0.4))
        pendant(-0.2, 1.75, H, 1.75, "#c84a2a" if k else "#24302c", 80, 0.22)
        panel_light(0.0, D - 1.0, H - 0.05, 1.8, 0.12, 60, "#fff2dc")

    def bedroom(cover, wall, k):
        shell(W, D, H, mat(wall, 0.9), mat("#b8a890", 0.95) if k else plank("#d8b890"))
        box(-1.0, D - 2.15, 0.0, 1.0, D - 0.08, 0.32, wood("#c8a880"))
        box(-0.98, D - 2.1, 0.32, 0.98, D - 0.1, 0.55, mat("#f0ece4", 0.95), 0, 0.05)
        box(-1.03, D - 2.16, 0.36, 1.03, D - 0.75, 0.62, mat(cover, 0.95), 0, 0.07)
        for x in (-0.48, 0.48):
            box(x - 0.36, D - 0.62, 0.56, x + 0.36, D - 0.18, 0.74, mat("#f6f2ea", 0.95), 0, 0.07)
        box(-1.08, D - 0.1, 0, 1.08, D, 1.15, mat("#5a6a72", 0.9) if k else wood("#a88058"))
        for x in (-1.45, 1.45):
            model("ClassicNightstand_01" if not k else "side_table_01", x, D - 0.32, 0, 0, height=0.55)
            round_(x, D - 0.3, 0.55, 0.78, 0.05, 0.03, mat("#8a6a4a", 0.4))
            round_(x, D - 0.3, 0.76, 1.0, 0.15, 0.1, mat("#ffdcac", glow=4.5))
            lamp(x, D - 0.4, 0.95, 28, "#ffcc90")
        model("painted_wooden_cabinet" if k else "vintage_cabinet_01", -W / 2 + 0.35, 1.7, 0, math.pi / 2, height=1.8)
        picture(0, D, 1.5, 1.2, 0.7)
        rug(0.2, 0.5, 1.9, 1.8, "#d8ccb8", "#c0a890")
        round_(0, 1.8, H - 0.12, H, 0.2, 0.22, mat("#fff0d8", glow=4.0))
        lamp(0, 1.8, H - 0.35, 55)

    def dining():
        shell(W, D, H, mat("#5a7068", 0.9), plank("#c89a68"))
        model("dining_table", 0, 2.2, 0, 0, width=1.9)
        for x in (-0.55, 0.55):
            model("dining_chair_02", x, 1.4, 0, math.pi, height=0.95)
            model("dining_chair_02", x, 3.0, 0, 0, height=0.95)
        model("vintage_cabinet_01", 0, D - 0.3, 0, 0, height=1.9)
        model("ceramic_vase_01", 0.0, 2.2, 0.76, 0, height=0.3)
        model("Chandelier_02", 0, 2.2, 1.75, 0, height=0.8)
        lamp(0, 2.2, 1.8, 90)
        picture(-1.55, D, 1.4, 0.6, 0.8)
        picture(1.55, D, 1.4, 0.6, 0.8)
        picture(W / 2, 2.0, 1.4, 0.9, 0.7, 1)
        model("anthurium_botany_01", -1.7, 3.6, 0, 0, height=0.9)

    def study():
        shell(W, D, H, mat("#d8d0bc", 0.9), plank("#b88858"))
        shelves(-W / 2 + 0.02, W / 2 - 0.02, D - 0.32, D - 0.01, 2.6, 6, wood("#b89468"), lambda *a: books(a[0], a[1], a[2], a[3], a[4], min(a[5], 0.3)))
        box(-0.2, 1.5, 0.72, 1.7, 2.25, 0.76, wood("#d0a878"))
        for x in (-0.15, 1.62):
            box(x, 1.55, 0, x + 0.05, 2.2, 0.72, wood("#d0a878"))
        monitor(0.75, 2.0, 0.76)
        model("desk_lamp_arm_01", 1.4, 2.0, 0.76, 0.6, height=0.5)
        lamp(1.2, 1.9, 1.15, 14)
        model("mid_century_lounge_chair", -1.3, 1.9, 0, 0.7, height=0.85)
        model("GreenChair_01", 0.7, 1.2, 0, math.pi, height=0.9)
        rug(-1.8, 0.7, 0.4, 2.7, "#6a2a28", "#a86a50")
        round_(0, 2.1, H - 0.1, H, 0.2, 0.22, mat("#fff0d8", glow=5.0))
        lamp(0, 2.1, H - 0.35, 90)

    def office(k):
        shell(W, D, H, mat(["#e8e8e4", "#dfe4e6", "#d8d8d0", "#c8d0cc"][k], 0.9), mat(["#5a6068", "#74787a", "#3f4a52", "#8a8478"][k], 0.95), "#f4f4f0")
        desk, leg = mat(["#e8e4da", "#d8c0a0", "#f0f0ee", "#b89a78"][k], 0.4), mat("#a0a4a8", 0.3, 1.0)
        rows = [1.0, 2.6] if k != 2 else [2.0]
        for y in rows:
            for x in ((-1.1, 1.05) if k != 2 else (0,)):
                w = 0.85 if k != 2 else 1.6
                box(x - w, y, 0.72, x + w, y + 0.75, 0.75, desk)
                for s in (-w + 0.03, w - 0.06):
                    box(x + s, y + 0.05, 0, x + s + 0.03, y + 0.7, 0.72, leg)
                monitor(x - 0.25, y + 0.5, 0.75, 0, rng.choice(["#8ab4d8", "#e8ecf0", "#5a7a98"]))
                if k != 2:
                    monitor(x + 0.36, y + 0.5, 0.75, 0, "#d8e4ec")
                box(x - 0.25, y - 0.35, 0.42, x + 0.2, y + 0.05, 0.5, mat("#20262c", 0.9), 0, 0.03)
                box(x - 0.24, y - 0.4, 0.5, x + 0.19, y - 0.33, 1.05, mat("#2a323a", 0.9), 0, 0.03)
                round_(x, y - 0.15, 0.05, 0.42, 0.03, 0.03, leg, 10)
                round_(x, y - 0.15, 0.0, 0.05, 0.3, 0.05, mat("#1a1c1e"), 10)
        if k == 1:
            for i in range(5):
                box(-2.0 + i * 0.8, D - 0.45, 0, -1.22 + i * 0.8, D, 1.3, mat("#d8dadc", 0.4), 0, 0.005)
        elif k == 2:
            shelves(-1.8, 1.8, D - 0.35, D - 0.01, 2.1, 5, mat("#e8e8e4", 0.5), goods(["#1f4a7a", "#d8d8d4", "#7a2a24", "#24282c", "#3a7a5a"], (0.05, 0.08)))
            model("modern_arm_chair_01", 1.3, 1.0, 0, 2.6, height=0.8)
        elif k == 3:
            box(-1.5, D - 0.03, 0.95, 1.5, D, 2.1, mat("#fafafa", 0.2))
            for i in range(9):
                box(-1.3 + i * 0.28, D - 0.035, 1.3 + 0.3 * (i % 3), -1.12 + i * 0.28, D - 0.03, 1.45 + 0.3 * (i % 3), mat(rng.choice(["#f0d850", "#f0a0b0", "#90c8e8"]), 0.8))
        model("potted_plant_02", 1.75, D - 0.4, 0, 0, height=1.2)
        for y in (1.2, 2.9):
            for x in (-1.0, 1.0):
                panel_light(x, y, H - 0.04, 1.1, 0.3, 42, "#f4f8ff")

    def hotel(k):
        shell(W, D, H, mat("#c8b89a" if k else "#8a9098", 0.9), mat("#5a4a42" if k else "#48505a", 0.95))
        box(-0.95, D - 2.1, 0, 0.95, D - 0.1, 0.5, mat("#f4f0e8", 0.95), 0, 0.05)
        box(-0.97, D - 2.12, 0.2, 0.97, D - 1.45, 0.56, mat("#7a2a34" if k else "#c89a48", 0.9), 0, 0.05)
        box(-1.9, D - 0.08, 0.3, 1.9, D, 1.5, mat("#5a3f2c", 0.5))
        for x in (-0.5, 0.5):
            box(x - 0.38, D - 0.55, 0.5, x + 0.38, D - 0.15, 0.72, mat("#ffffff", 0.95), 0, 0.07)
        for x in (-1.4, 1.4):
            box(x - 0.25, D - 0.5, 0, x + 0.25, D - 0.08, 0.5, wood("#a07850"))
            round_(x, D - 0.28, 0.5, 0.72, 0.03, 0.03, mat("#b89a58", 0.3, 1.0))
            round_(x, D - 0.28, 0.7, 0.98, 0.16, 0.13, mat("#ffdcac", glow=5.0))
            lamp(x, D - 0.4, 0.95, 32, "#ffcc90")
        picture(0, D, 1.65, 1.5, 0.6)
        model("modern_arm_chair_01", 1.3, 1.0, 0, 2.4, height=0.8)
        box(-2.1, 0.8, 0, -1.65, 2.2, 0.72, wood("#a07850"))
        box(-2.08, 1.0, 0.95, -2.03, 2.0, 1.55, mat("#0a0c10", 0.2))
        lamp(0, 1.6, H - 0.4, 45)

    def school(k):
        shell(W, D, H, mat("#ece6d0" if k else "#d8e4e4", 0.9), tile("#b8a888"))
        box(-1.6, D - 0.04, 0.9, 1.6, D, 2.05, mat("#1f3a30", 0.7) if k else mat("#fafafa", 0.2))
        for i in range(4):
            box(-1.4 + 0.2 * i, D - 0.045, 1.2 + 0.18 * i, 0.2 + 0.25 * (i % 3), D - 0.04, 1.22 + 0.18 * i, mat("#e8e8e0" if k else "#2a4a8a", 0.9))
        for y in (0.7, 1.75):
            for x in (-1.3, 0.0, 1.3):
                model("SchoolDesk_01", x, y + 0.2, 0, 0, height=0.72)
                model("SchoolChair_01", x, y - 0.25, 0, math.pi, height=0.8)
        for i in range(8):
            picture(-W / 2, 0.8 + 0.42 * i, 1.3 + 0.35 * (i % 2), 0.34, 0.28, -1)
        box(1.1, 3.0, 0, 1.9, 3.6, 0.75, wood("#d8b080"))
        for y in (1.0, 2.6):
            for x in (-1.0, 1.0):
                panel_light(x, y, H - 0.04, 1.2, 0.25, 45, "#fbfaf0")

    def ward(k):
        shell(W, D, H, mat("#e4ecea" if k else "#e8e4dc", 0.85), tile("#c8d4d4"))
        steel = mat("#c8ccd0", 0.25, 1.0)
        for x in (-1.05, 1.05):
            box(x - 0.45, D - 2.2, 0.45, x + 0.45, D - 0.25, 0.62, mat("#ffffff", 0.95), 0, 0.05)
            box(x - 0.47, D - 2.22, 0.5, x + 0.47, D - 0.95, 0.68, mat("#8ab8c8" if k else "#a8c4a0", 0.95), 0, 0.05)
            box(x - 0.32, D - 0.62, 0.6, x + 0.32, D - 0.28, 0.76, mat("#ffffff", 0.95), 0, 0.06)
            box(x - 0.47, D - 0.24, 0.2, x + 0.47, D - 0.2, 1.0, steel)
            box(x - 0.47, D - 2.3, 0.2, x + 0.47, D - 2.26, 0.85, steel)
            box(x - 0.6, D - 0.05, 1.25, x + 0.6, D, 1.45, mat("#d0d8dc", 0.4))
            box(x + 0.5, D - 0.5, 0, x + 0.85, D - 0.1, 0.75, mat("#f0f0ee", 0.4))
            round_(x - 0.62, D - 0.5, 0, 1.9, 0.012, 0.012, steel, 8)
        box(-0.03, 1.6, 0.3, 0.03, D, 2.1, mat("#7aa8b0" if k else "#c8b088", 0.95))
        for x in (-1.05, 1.05):
            panel_light(x, 2.2, H - 0.04, 0.6, 1.2, 55, "#f4faff")

    def works(k):
        shell(W, D, H, mat("#8a8a84", 0.95), tile("#a8a49c"), "#5a5c5c", brick("#c8b8a8") if k else None)
        for x in (-1.4, 0.0, 1.4):
            model("steel_frame_shelves_01" if k else "steel_frame_shelves_03", x, D - 0.4, 0, 0, height=2.2)
        model("drill_press_01", -1.4, 1.8, 0, 0.4, height=1.7)
        model("metal_tool_chest", 1.4, 1.7, 0, -0.4, height=1.0)
        box(-0.6, 1.6, 0, 0.7, 2.3, 0.9, mat("#3a5a6a", 0.5), 0, 0.01)
        for i in range(5):
            model("cardboard_box_01", -1.6 + 0.8 * i, 3.0, 0, 0.3 * i, height=0.4)
        for x in (-1.0, 1.0):
            panel_light(x, 1.9, H - 0.06, 0.2, 2.4, 75, "#fff6e4")

    def stair(k):
        shell(W, D, H, mat("#d8d8d2" if k else "#c8bca4", 0.85), tile("#a8a8a4"))
        step, steel = mat("#b8b8b2", 0.6), mat("#3a4044", 0.4, 1.0)
        for i in range(12):
            box(-1.9 + 0.3 * i, D - 1.3, 0.0, -1.6 + 0.3 * i, D - 0.1, 0.18 * (i + 1), step)
            round_(-1.75 + 0.3 * i, D - 1.28, 0.18 * (i + 1), 0.18 * (i + 1) + 0.9, 0.012, 0.012, steel, 8)
        if k:
            for x in (0.4, 1.4):
                box(x - 0.42, 0, 0, x - 0.38, 0.01, 0.1, steel)
        picture(-1.0, D, 1.7, 0.8, 0.6)
        panel_light(0, 1.6, H - 0.05, 1.6, 0.2, 90, "#fff4e0")

    # --- shops: eight metres wide, five deep, three and a half high
    SW, SD, SH = 8.0, 5.0, 3.5

    def spots(n=4, colour="#ffe4c0", power=70, y=(1.2, 3.4)):
        for j in y:
            for i in range(n):
                x = -SW / 2 + SW * (i + 0.5) / n
                round_(x, j, SH - 0.14, SH - 0.02, 0.05, 0.05, mat("#1a1a1a"), 12)
                round_(x, j, SH - 0.15, SH - 0.14, 0.04, 0.04, mat("#fff0d8", glow=14.0), 12)
                lamp(x, j, SH - 0.3, power, colour, 0.05)

    def counter(x0, x1, y, front, top, h=1.0, glass=False):
        box(x0, y, 0, x1, y + 0.6, h, front, 0, 0.01)
        box(x0 - 0.04, y - 0.05, h, x1 + 0.04, y + 0.65, h + 0.05, top)

    def shop(name):
        if name == "cafe":
            shell(SW, SD, SH, mat("#e8dcc8", 0.9), plank("#c89868"), back=mat("#2f5a50", 0.6))
            counter(-1.4, 2.6, 3.3, wood("#b88a5c"), mat("#e8e4dc", 0.2), 1.05)
            box(-1.2, 3.25, 1.1, 0.4, 3.8, 1.5, mat("#d8e4e4", 0.05))
            for i in range(6):
                model(["carrot_cake", "croissant"][i % 2], -1.05 + 0.25 * i, 3.45, 1.12, i, height=0.09)
            box(1.0, 3.5, 1.1, 1.9, 3.95, 1.62, mat("#c8ccd0", 0.2, 1.0), 0, 0.03)
            for z in (1.75, 2.25):
                box(-1.8, SD - 0.3, z, 3.2, SD, z + 0.04, wood("#d8b080"))
                goods(["#f0ece0", "#c8784a", "#3a4a44", "#e0c890"], (0.08, 0.14))(-1.7, 3.1, SD - 0.26, SD - 0.06, z + 0.04, 0.4)
            box(-1.0, SD - 0.05, 2.75, 2.4, SD, 3.35, mat("#1a1f1e", 0.9))
            for i in range(3):
                box(-0.8 + i * 1.1, SD - 0.06, 3.05, 0.0 + i * 1.1, SD - 0.05, 3.09, mat("#e8e0c8", 0.9))
                box(-0.8 + i * 1.1, SD - 0.06, 2.9, -0.2 + i * 1.1, SD - 0.05, 2.93, mat("#e8e0c8", 0.9))
            for x, y in ((-3.0, 1.1), (-1.1, 1.3), (1.4, 1.1), (3.1, 1.5), (-3.0, 3.0)):
                model("round_wooden_table_01", x, y, 0, 0, height=0.74)
                model("dining_chair_02", x - 0.65, y, 0, math.pi / 2, height=0.9)
                model("dining_chair_02", x + 0.65, y, 0, -math.pi / 2, height=0.9)
            for i in range(5):
                pendant(-3.0 + 1.5 * i, 1.6 + 0.9 * (i % 2), SH, 2.25, "#c8803a", 65, 0.17)
            model("potted_plant_01", 3.5, 4.3, 0, 0, height=1.7)
        elif name == "clothes":
            shell(SW, SD, SH, mat("#eceae4", 0.9), plank("#d8c4a8"), back=mat("#d8ccbc", 0.9))
            rail(-3.7, -1.9, 4.5, 1.6, ["#24303c", "#6a7a84", "#d8d0c0", "#8a5a44"])
            rail(1.9, 3.7, 4.5, 1.6, ["#c87a5a", "#e8dcc8", "#4a5a44", "#1f2428"])
            rail(-3.4, -2.0, 2.4, 1.4, ["#e8e4dc", "#a8b4b8", "#7a2f34", "#2a3a4a"])
            rail(2.1, 3.5, 2.4, 1.4, ["#1c2024", "#d8b070", "#5a6a5a", "#c8c0b0"])
            box(-0.9, 2.3, 0, 0.9, 3.2, 0.8, wood("#e0c8a4"))
            for i in range(8):
                box(-0.8 + 0.42 * (i % 4), 2.4 + 0.4 * (i // 4), 0.8, -0.46 + 0.42 * (i % 4), 2.7 + 0.4 * (i // 4), 0.86 + 0.03 * (i % 3), mat(rng.choice(["#24303c", "#c87a5a", "#e8e0d0", "#6a7a64", "#8a3a3a"]), 0.95), 0, 0.02)
            box(-3.8, 0.25, 0, 3.8, 1.05, 0.22, mat("#f4f2ec", 0.6))
            figure(-2.9, 0.65, "#7a2f2a", "#24303c", z=0.22)
            figure(-1.9, 0.7, "#d8c8a8", "#4a4a44", z=0.22)
            figure(1.8, 0.65, "#2a4a5a", "#c8b898", z=0.22)
            figure(2.8, 0.7, "#e8e4dc", "#1c1e22", z=0.22)
            box(-0.9, SD - 0.04, 0.4, 0.9, SD, 2.5, mat("#c8d4d8", 0.05, 0.9))
            spots(5, "#fff0dc", 75)
        elif name == "books":
            shell(SW, SD, SH, mat("#d8ccb0", 0.9), plank("#a87848"))
            f = lambda *a: books(a[0], a[1], a[2], a[3], a[4], min(a[5], 0.32))
            shelves(-3.98, 3.98, SD - 0.32, SD - 0.01, 3.0, 7, wood("#a87c50"), f)
            for x in (-2.4, 2.4):
                shelves(x - 1.0, x + 1.0, 2.7, 3.0, 1.5, 3, wood("#a87c50"), f)
            for x in (-2.0, 0.6, 2.8):
                box(x - 0.75, 0.9, 0, x + 0.75, 1.6, 0.72, wood("#c89a68"))
                for i in range(12):
                    box(x - 0.68 + 0.24 * (i % 6), 0.96 + 0.32 * (i // 6), 0.72, x - 0.5 + 0.24 * (i % 6), 1.22 + 0.32 * (i // 6), 0.75 + 0.03 * rng.randint(0, 4), mat(rng.choice(PACK + ["#7a2a24", "#22405a"]), 0.6))
            model("ArmChair_01", 0, 3.4, 0, 0, height=0.95)
            for x in (-2.4, 0.0, 2.4):
                pendant(x, 2.0, SH, 2.4, "#1f4a3c", 95, 0.24)
        elif name in ("grocer", "market"):
            big = name == "market"
            shell(SW, SD, SH, mat("#f0f0ea" if big else "#e0e4cc", 0.9), tile("#e0ddd4" if big else "#a88868"), back=None if big else mat("#3a5a3a", 0.8))
            shelves(-3.95, 3.95, SD - 0.42, SD - 0.01, 2.3, 5, mat("#e8e8e4", 0.4) if big else wood("#c8a070"), goods())
            fruit = ["#d83a24", "#e89020", "#e0c830", "#6a9a34", "#7a2f5a", "#c8b070", "#8ab84a"]
            if big:
                for x in (-2.7, -0.9, 0.9, 2.7):
                    for s in (-1, 1):
                        shelves(x - 0.42, x + 0.42, 2.0, 2.4, 1.6, 4, mat("#e8e8e4", 0.4), goods())
                for i in range(3):
                    box(-3.5 + i * 1.5, 0.7, 0, -2.5 + i * 1.5, 1.3, 0.9, mat("#3a4a54", 0.5), 0, 0.02)
                    monitor(-3.0 + i * 1.5, 1.1, 0.9)
                for x in (-2.6, 0.0, 2.6):
                    for y in (1.0, 2.6, 4.0):
                        panel_light(x, y, SH - 0.04, 1.6, 0.18, 75, "#f8fbff")
            else:
                for x in (-2.8, -0.9, 1.0, 2.9):
                    o = box(x - 0.85, 0.7, 0.0, x + 0.85, 1.7, 0.62, wood("#b8905c"))
                    for i in range(6):
                        bx, by, c = x - 0.56 + 0.56 * (i % 3), 0.95 + 0.48 * (i // 3), rng.choice(fruit)
                        box(bx - 0.26, by - 0.21, 0.62 + 0.1 * (i // 3), bx + 0.26, by + 0.21, 0.76 + 0.1 * (i // 3), wood("#d8b88a"))
                        for _ in range(14):
                            ball(bx + rng.uniform(-0.2, 0.2), by + rng.uniform(-0.15, 0.15), 0.79 + 0.1 * (i // 3) + rng.uniform(0, 0.05), 0.055, mat(c, 0.35))
                counter(1.4, 3.2, 3.2, wood("#b8905c"), wood("#d8b88a"))
                model("CashRegister_01", 2.3, 3.5, 1.05, 0, height=0.4)
                for x in (-2.4, 0.0, 2.4):
                    pendant(x, 1.8, SH, 2.4, "#2a4a34", 95, 0.24)
        elif name == "barber":
            shell(SW, SD, SH, mat("#e4e0d4", 0.85), mat("#ffffff", 0.3, texture="granite_tile", scale=2.0), back=mat("#2a4a54", 0.5))
            for x in (-2.6, 0.0, 2.6):
                model("BarberShopChair_01", x, 3.0, 0, 0.0, height=1.15)
                box(x - 0.6, SD - 0.05, 1.1, x + 0.6, SD, 2.4, mat("#c8d8dc", 0.03, 0.95), 0, 0.01)
                box(x - 0.75, SD - 0.4, 0.8, x + 0.75, SD, 0.86, mat("#f0eee8", 0.2))
                for i in range(5):
                    round_(x - 0.5 + 0.2 * i, SD - 0.2, 0.86, 1.02, 0.03, 0.025, mat(rng.choice(PACK), 0.3), 12)
                box(x - 0.62, SD - 0.08, 2.45, x + 0.62, SD - 0.02, 2.5, mat("#fff4e4", glow=8.0))
                lamp(x, SD - 0.6, 2.5, 45, "#fff0dc")
            box(-3.6, 0.6, 0.42, -1.4, 1.1, 0.5, mat("#7a2a24", 0.4), 0, 0.03)
            box(-3.6, 1.05, 0.5, -1.4, 1.14, 0.95, mat("#7a2a24", 0.4), 0, 0.03)
            counter(2.0, 3.6, 1.0, wood("#6a4428"), mat("#e8e4dc", 0.2))
            model("potted_plant_02", 3.6, 4.3, 0, 0, height=1.4)
            spots(4, "#ffeedd", 70)
        elif name == "phones":
            shell(SW, SD, SH, mat("#f2f2f0", 0.7), mat("#d0d0cc", 0.2), back=mat("#1a4a80", 0.5))
            for x in (-2.7, 0.0, 2.7):
                box(x - 1.0, 1.4, 0.86, x + 1.0, 2.1, 0.92, wood("#e8d0a8"))
                for s in (-0.9, 0.85):
                    box(x + s, 1.5, 0, x + s + 0.05, 2.0, 0.86, mat("#d8d8d8", 0.3))
                for i in range(6):
                    box(x - 0.86 + 0.3 * i, 1.6, 0.93, x - 0.78 + 0.3 * i, 1.75, 1.05, mat("#8ad0f0", glow=2.0))
                    box(x - 0.86 + 0.3 * i, 1.8, 0.92, x - 0.62 + 0.3 * i, 1.98, 0.94, mat("#14161a", 0.2))
            for i in range(4):
                box(-3.6 + 1.9 * i, SD - 0.06, 1.3, -2.1 + 1.9 * i, SD, 2.2, mat(["#58c8e8", "#f0a848", "#c878d8", "#78d088"][i], glow=2.2))
            for y in (1.4, 3.2):
                panel_light(0, y, SH - 0.05, 6.6, 0.16, 190, "#f6faff")
        elif name == "chemist":
            shell(SW, SD, SH, mat("#f0f4f0", 0.8), tile("#e8e8e0"), back=mat("#e0ece4", 0.8))
            pills = ["#ffffff", "#e8f0f4", "#7ac0a0", "#4a90c0", "#f0c8c0", "#f0e0a0", "#c0d8e8"]
            shelves(-3.95, 3.95, SD - 0.32, SD - 0.01, 2.5, 6, mat("#f4f4f0", 0.4), goods(pills, (0.05, 0.12)))
            counter(-1.6, 1.6, 3.3, mat("#1f7a58", 0.4), mat("#f0f0ec", 0.2))
            monitor(0.9, 3.6, 1.05)
            for x in (-2.8, 2.8):
                shelves(x - 0.9, x + 0.9, 1.6, 2.0, 1.5, 4, mat("#f4f4f0", 0.4), goods(pills, (0.05, 0.12)))
            box(-0.32, SD - 0.38, 2.75, 0.32, SD - 0.33, 2.95, mat("#30d080", glow=4.0))
            box(-0.1, SD - 0.38, 2.53, 0.1, SD - 0.33, 3.17, mat("#30d080", glow=4.0))
            for x in (-2.4, 0.0, 2.4):
                for y in (1.2, 3.0):
                    panel_light(x, y, SH - 0.04, 1.2, 0.5, 80, "#f8fbff")
        elif name == "meals":
            shell(SW, SD, SH, mat("#7a3a2a", 0.9), plank("#8a5a38"), "#3a302a", brick("#e0c8b8"))
            for x, y in ((-3.1, 1.0), (-1.1, 1.2), (1.1, 1.0), (3.1, 1.2), (-2.4, 3.1), (0.0, 3.2), (2.4, 3.1)):
                box(x - 0.45, y - 0.4, 0.72, x + 0.45, y + 0.4, 0.76, mat("#f4f0e8", 0.9))
                box(x - 0.46, y - 0.41, 0.45, x + 0.46, y + 0.41, 0.73, mat("#f0ece2", 0.95))
                for s in (-1, 1):
                    model("dining_chair_02", x + s * 0.72, y, 0, -s * math.pi / 2, height=0.95)
                    round_(x + s * 0.25, y - 0.1, 0.76, 0.93, 0.03, 0.04, mat("#d8e4e8", 0.05), 12)
                    round_(x + s * 0.25, y + 0.12, 0.76, 0.775, 0.12, 0.13, mat("#ffffff", 0.2), 20)
                round_(x, y, 0.76, 0.84, 0.03, 0.03, mat("#ffb860", glow=16.0), 12)
                lamp(x, y, 0.98, 10, "#ffb060", 0.03)
            shelves(-1.6, 1.6, SD - 0.32, SD - 0.01, 2.6, 3, wood("#6a4428"), bottles, 1.2)
            for i in range(5):
                pendant(-3.0 + 1.5 * i, 2.1, SH, 2.3, "#241c18", 75, 0.2, "#ffbe78")
        elif name == "bar":
            shell(SW, SD, SH, mat("#22382e", 0.7), plank("#7a4e30"), "#2a2622", wood("#7a4e30"))
            shelves(-2.8, 2.8, SD - 0.3, SD - 0.01, 2.7, 3, wood("#8a5a38"), bottles, 1.25)
            counter(-3.0, 3.0, 3.3, wood("#6a3e24"), wood("#a87048"), 1.08)
            for i in range(6):
                model("bar_chair_round_01", -2.5 + i, 2.85, 0, 0.3 * i, height=0.78)
                round_(-0.6 + 0.24 * i, 3.55, 1.13, 1.5, 0.018, 0.022, mat("#d0b060", 0.25, 1.0), 12)
            for x in (-2.8, 0.2, 2.9):
                model("round_wooden_table_01", x, 1.2, 0, 0, height=0.74)
                model("dining_chair_02", x - 0.7, 1.2, 0, math.pi / 2, height=0.92)
                model("dining_chair_02", x + 0.7, 1.2, 0, -math.pi / 2, height=0.92)
            for i in range(4):
                pendant(-2.4 + 1.6 * i, 3.3, SH, 2.3, "#c89a40", 75, 0.17, "#ffb868")
                pendant(-2.8 + 1.9 * i, 1.3, SH, 2.4, "#3a5a4a", 50, 0.17, "#ffb868")
            picture(-3.4, SD, 1.5, 0.8, 0.9)
            picture(3.4, SD, 1.5, 0.8, 0.9)
        elif name == "flowers":
            shell(SW, SD, SH, mat("#e8e8dc", 0.9), tile("#b8b0a0"), back=mat("#5a7a64", 0.9))
            petals = ["#d83a5a", "#f0c040", "#f4f0f0", "#c878c8", "#f08a50", "#8a5ac8", "#f0a8b8"]
            for j, y in enumerate((0.7, 1.4, 4.2)):
                for i in range(9):
                    x = -3.6 + 0.9 * i
                    if abs(x) < 0.7 and j < 2:
                        continue
                    z = [0.0, 0.35, 0.8][j]
                    if z:
                        box(x - 0.45, y - 0.25, 0, x + 0.45, y + 0.25, z, wood("#b89868"))
                    round_(x, y, z, z + 0.35, 0.13, 0.17, mat(rng.choice(["#8a9498", "#3a4a44", "#d8d4c8"]), 0.4), 16)
                    c = rng.choice(petals)
                    for _ in range(26):
                        a, r = rng.uniform(0, 6.28), rng.uniform(0, 0.24)
                        ball(x + math.cos(a) * r, y + math.sin(a) * r, z + rng.uniform(0.55, 0.85) - r * 0.5, 0.045, mat(c, 0.7))
                        if _ % 3 == 0:
                            ball(x + math.cos(a) * r, y + math.sin(a) * r, z + rng.uniform(0.38, 0.6), 0.07, mat("#3a6a34", 0.8), 0.5)
            for x in (-3.4, -1.8, 1.8, 3.4):
                model(rng.choice(["calathea_orbifolia_01", "anthurium_botany_01", "potted_plant_01"]), x, 2.6, 0, x, height=1.2)
            counter(-0.9, 0.9, 3.1, wood("#c8a878"), wood("#e0c8a0"))
            for x in (-2.4, 0.0, 2.4):
                pendant(x, 2.0, SH, 2.5, "#e8e8e0", 105, 0.24, "#ffe8c8")
        elif name == "home":
            shell(SW, SD, SH, mat("#e4e0d8", 0.9), plank("#d0b088"), back=mat("#3a5460", 0.9))
            model("sofa_03", -2.2, 1.6, 0, 0.25, width=2.1)
            model("CoffeeTable_01", -2.0, 0.7, 0, 0.1, height=0.42)
            model("mid_century_lounge_chair", 0.2, 1.4, 0, -0.5, height=0.85)
            model("dining_table", 2.4, 1.6, 0, 0, width=1.7)
            for s in (-0.5, 0.5):
                model("GreenChair_01", 2.4 + s, 0.95, 0, math.pi, height=0.9)
                model("GreenChair_01", 2.4 + s, 2.3, 0, 0, height=0.9)
            model("vintage_cabinet_01", -3.2, SD - 0.35, 0, 0, height=1.9)
            model("modern_wooden_cabinet", 0.0, SD - 0.35, 0, 0, height=0.9)
            model("wooden_display_shelves_01", 2.6, SD - 0.35, 0, 0, height=1.9)
            model("ceramic_vase_01", 0.2, SD - 0.35, 0.92, 0, height=0.4)
            for i, c in enumerate(["#c84a2a", "#e8e0d0", "#1c2a30", "#d8a83a", "#3a6a5a"]):
                pendant(-3.0 + 1.5 * i, 2.6, SH, 2.0 + 0.25 * (i % 2), c, 80, 0.22)
        elif name == "bikes":
            shell(SW, SD, SH, mat("#d8d4c8", 0.9), tile("#8a8a88"), "#d0d0cc", brick())
            steel, tyre = mat("#b8bcc0", 0.25, 1.0), mat("#141414", 0.8)

            def bike(x, y, z, c, turn=0.0):
                holder = bpy.data.objects.new("bike", None)
                bpy.context.scene.collection.objects.link(holder)
                made = []
                for s in (-0.52, 0.52):
                    bpy.ops.mesh.primitive_torus_add(major_radius=0.33, minor_radius=0.018, location=(s, 0, 0.34), rotation=(math.pi / 2, 0, 0), major_segments=32, minor_segments=8)
                    bpy.context.object.data.materials.append(tyre)
                    made.append(bpy.context.object)
                pts = {"crank": (-0.06, 0.3), "seat": (-0.2, 0.84), "head": (0.36, 0.8), "low": (0.4, 0.62), "rear": (-0.52, 0.34), "front": (0.52, 0.34), "bar": (0.34, 1.0)}
                for a, b, m in (("crank", "seat", c), ("seat", "head", c), ("crank", "low", c), ("rear", "crank", c), ("rear", "seat", c), ("front", "head", c), ("head", "bar", "#b0b0b0")):
                    p, q = Vector((pts[a][0], 0, pts[a][1])), Vector((pts[b][0], 0, pts[b][1]))
                    bpy.ops.mesh.primitive_cylinder_add(vertices=10, radius=0.017, depth=(q - p).length, location=(p + q) / 2)
                    o = bpy.context.object
                    o.rotation_mode = "QUATERNION"
                    o.rotation_quaternion = (q - p).to_track_quat("Z", "Y")
                    o.data.materials.append(mat(c if m == c else m, 0.3))
                    made.append(o)
                made.append(box(-0.33, -0.07, 0.88, -0.08, 0.07, 0.94, tyre, 0, 0.02))
                made.append(box(0.31, -0.28, 1.0, 0.35, 0.28, 1.03, tyre))
                for o in made:
                    o.parent = holder
                holder.location = (x, y, z)
                holder.rotation_euler[2] = turn
            for i, c in enumerate(["#c83a24", "#1f4a7a", "#e0b030", "#2a6a4a", "#e8e8e4", "#5a3a7a"]):
                bike(-3.0 + 1.2 * i, 1.0 + 0.3 * (i % 2), 0, c, 1.1)
            for i, c in enumerate(["#38a0b0", "#d87a2a", "#24282c"]):
                bike(-2.6 + 2.6 * i, SD - 0.25, 1.5, c)
            counter(-1.0, 1.4, 3.4, wood("#8a6a48"), wood("#c8a070"))
            model("metal_tool_chest", 2.6, 4.2, 0, 0, height=1.1)
            for x in (-2.4, 0.0, 2.4):
                panel_light(x, 2.2, SH - 0.05, 0.16, 3.2, 95, "#fff8ec")
        elif name == "news":
            shell(SW, SD, SH, mat("#e8e0cc", 0.9), tile("#b0a898"))
            shelves(-3.95, 3.95, SD - 0.32, SD - 0.01, 2.4, 6, mat("#e8e4dc", 0.5), goods(PACK, (0.08, 0.2)))
            for x in (-2.6, 2.6):
                for r in range(4):
                    box(x - 1.1, 1.2 + 0.18 * r, 0.3 + 0.28 * r, x + 1.1, 1.24 + 0.18 * r, 0.62 + 0.28 * r, mat("#c8c4b8", 0.7))
                    for i in range(8):
                        box(x - 1.05 + 0.265 * i, 1.18 + 0.18 * r, 0.33 + 0.28 * r, x - 0.83 + 0.265 * i, 1.2 + 0.18 * r, 0.6 + 0.28 * r, mat(rng.choice(PACK), 0.4))
            counter(-1.0, 1.0, 2.4, mat("#b8322a", 0.4), mat("#e8e8e4", 0.3))
            goods(PACK, (0.05, 0.1))(-0.9, 0.3, 2.42, 2.55, 1.05, 0.2)
            model("CashRegister_01", 0.6, 2.75, 1.05, 0, height=0.4)
            for x in (-2.4, 0.0, 2.4):
                panel_light(x, 1.8, SH - 0.04, 1.4, 0.2, 105, "#fff8ea")
        elif name == "lobby":
            shell(SW, SD, SH, mat("#d8d4cc", 0.6), mat("#ffffff", 0.12, texture="marble_01", scale=2.6), back=wood("#b88a60", 2.2))
            counter(-1.6, 1.6, 3.4, mat("#24282c", 0.3), mat("#e8e4dc", 0.15), 1.08)
            monitor(-0.6, 3.7, 1.0)
            monitor(0.6, 3.7, 1.0)
            box(-1.8, SD - 0.06, 2.1, 1.8, SD - 0.03, 2.14, mat("#ffe8c8", glow=6.0))
            for s in (-1, 1):
                model("sofa_02", s * 2.7, 2.3, 0, -s * math.pi / 2, width=1.9)
                model("modern_coffee_table_01", s * 1.9, 1.2, 0, 0, height=0.42)
                model("potted_plant_01", s * 3.5, 4.4, 0, 0, height=2.0)
                box(s * 3.6 - 0.25, 0.5, 0, s * 3.6 + 0.25, 1.0, SH, mat("#e8e6e0", 0.4))
            spots(5, "#fff0dc", 80)
            for i in range(3):
                pendant(-0.9 + 0.9 * i, 3.6, SH, 2.35, "#c8a050", 45, 0.13)
        else:  # a hall to look at things in
            shell(SW, SD, SH, mat("#f0f0ee", 0.8), mat("#b0b0ac", 0.12), back=mat("#24303a", 0.6))
            for x in (-2.0, 2.0):
                box(x - 1.3, 1.6, 0, x + 1.3, 3.2, 0.14, mat("#f8f8f6", 0.4))
                box(x - 1.0, 1.8, 0.14, x + 1.0, 3.0, 1.0, mat("#d8dce0", 0.3), 0, 0.12)
            for x in (-3.0, 0.0, 3.0):
                picture(x, SD, 1.2, 1.8, 1.2)
            for y in (1.4, 3.2):
                panel_light(0, y, SH - 0.05, 6.4, 0.16, 220, "#f6faff")

    builders = {
        "living_a": lambda: living("#d8cdb8", plank("#c89a6c"), "sofa_02", 0), "living_b": lambda: living("#7a8a8a", plank("#a87a54"), "sofa_03", 1),
        "living_c": lambda: living("#e4dcd0", mat("#a89a84", 0.95), "sofa_03", 2), "living_d": lambda: living("#a85a44", plank("#d8b080"), "sofa_02", 3),
        "kitchen_a": lambda: kitchen("#e8e4d8", "#3a3a3c", "#d8dcd0", 0), "kitchen_b": lambda: kitchen("#2f4a54", "#d8c4a0", "#ece8e0", 1),
        "bedroom_a": lambda: bedroom("#4a6a84", "#d8d4cc", 0), "bedroom_b": lambda: bedroom("#b8624a", "#c8c0a8", 1), "dining_a": dining, "study": study,
        "hotel_a": lambda: hotel(0), "hotel_b": lambda: hotel(1), "school_a": lambda: school(0), "school_b": lambda: school(1), "ward_a": lambda: ward(0), "ward_b": lambda: ward(1),
        "works_a": lambda: works(0), "works_b": lambda: works(1), "stair_a": lambda: stair(0), "stair_b": lambda: stair(1),
    }
    for i, n in enumerate("abcd"):
        builders["office_" + n] = lambda i=i: office(i)
    for n in SHOPS:
        builders[n] = lambda n=n: shop(n)

    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 96
    scene.cycles.use_denoising = True
    scene.cycles.max_bounces = 5
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        for d in prefs.devices:
            d.use = True
        scene.cycles.device = "GPU"
    except Exception as e:
        print("no GPU:", e)
    scene.view_settings.view_transform = "AgX"
    scene.render.image_settings.file_format = "PNG"
    scene.world = bpy.data.worlds.new("w")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.6, 0.75, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.25
    for name in ROOMS + SHOPS:
        if only and name not in only:
            continue
        for o in list(bpy.data.objects):
            bpy.data.objects.remove(o)
        rng.seed(name)
        big = name in SHOPS
        builders[name]()
        w, d, h = (SW, SD, SH) if big else (W, D, H)
        cam = bpy.data.cameras.new("c")
        cam.sensor_fit = "HORIZONTAL"
        cam.angle = 2.0 * math.atan(w / 2 / d)
        o = bpy.data.objects.new("c", cam)
        o.location = (0, -d, h / 2)
        o.rotation_euler = (math.pi / 2, 0, 0)
        scene.collection.objects.link(o)
        scene.camera = o
        scene.render.resolution_x = 1024 if big else 640
        scene.render.resolution_y = int(round(scene.render.resolution_x * h / w))
        scene.render.filepath = os.path.join(work, name + ".png")
        bpy.ops.render.render(write_still=True)
        print("ROOM", name, flush=True)


if __name__ == "__main__":
    if "--" in sys.argv:
        args = sys.argv[sys.argv.index("--") + 1:]
        shoot(args[0], args[1:])
    else:
        join(sys.argv[1])
