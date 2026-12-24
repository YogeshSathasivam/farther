"""Builds the game's vehicle models. Run by Blender:

    /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup --python tools/build_vehicles.py -- [names]

Reads tools/vehicles/specs.json (written by tools/dump_specs.gd, so the models
match the physics) and writes assets/vehicles/<name>.glb.
"""
import json
import math
import os
import sys
from math import sin, cos, pi, radians

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools", "vehicles"))
import carlib as cl  # noqa: E402
import cardefs  # noqa: E402

OUT = os.path.join(ROOT, "assets", "vehicles")

# Colours here are only for looking at the models in Blender; the game swaps
# every material for its own by name.
PREVIEW = {
    "paint": (0.6, 0.05, 0.04), "glass": (0.1, 0.14, 0.16), "pillar": (0.02, 0.02, 0.02), "trim": (0.03, 0.03, 0.03),
    "well": (0.015, 0.015, 0.015), "under": (0.02, 0.02, 0.02), "liner": (0.06, 0.06, 0.065), "chrome": (0.8, 0.8, 0.8),
    "headlight": (0.9, 0.9, 0.85), "taillight": (0.5, 0.02, 0.02), "indicator": (0.9, 0.45, 0.05), "reverse": (0.85, 0.85, 0.85),
    "grille": (0.02, 0.02, 0.02), "line": (0.01, 0.01, 0.01), "plate": (0.85, 0.85, 0.8), "tyre": (0.02, 0.02, 0.02),
    "rim": (0.6, 0.62, 0.65), "disc": (0.35, 0.35, 0.36), "caliper": (0.7, 0.08, 0.05), "dash": (0.045, 0.045, 0.05),
    "seat": (0.07, 0.07, 0.075), "seat_accent": (0.25, 0.05, 0.04), "carpet": (0.03, 0.03, 0.03), "screen": (0.01, 0.012, 0.015),
    "dial": (0.012, 0.012, 0.014), "tick": (0.9, 0.9, 0.9), "tick_red": (0.9, 0.1, 0.05), "needle": (0.95, 0.25, 0.05),
    "wheel_leather": (0.03, 0.03, 0.03), "metal": (0.5, 0.5, 0.52), "mirror": (0.7, 0.75, 0.8), "lamp_dark": (0.05, 0.05, 0.055),
    "box": (0.82, 0.82, 0.8), "frame": (0.04, 0.04, 0.045), "bed": (0.05, 0.05, 0.055), "lamp_chrome": (0.7, 0.72, 0.75),
    "drl": (1.0, 1.0, 1.0), "rim_dark": (0.06, 0.06, 0.065), "dark": (0.02, 0.02, 0.02), "glass_dark": (0.03, 0.04, 0.05),
}
_materials = {}


def material(name):
    if name not in _materials:
        m = bpy.data.materials.new(name)
        m.diffuse_color = PREVIEW.get(name, (0.5, 0.5, 0.5)) + (1.0,)
        _materials[name] = m
    return _materials[name]


def build_wheel(spec, W):
    """Tyre and rim that spin, and the caliper that does not. Outer face at +X."""
    R, w = spec["wheel_radius"], spec["wheel_width"]
    side = W.get("sidewall", 0.09)
    Rr = R - side
    h = w * 0.5
    spin = cl.Part("wheel_spin")
    rim_mat = W.get("rim", "rim")
    # Tyre: bead, bulging sidewall, rounded shoulder, tread with grooves.
    prof = [(Rr - 0.004, -h * 0.84), (Rr + 0.012, -h * 0.97), (lerp(Rr, R, 0.5), -h * 1.0), (R - 0.03, -h * 0.985), (R - 0.011, -h * 0.9), (R - 0.002, -h * 0.76)]
    grooves = W.get("grooves", 4)
    span = h * 0.76 * 2
    for g in range(grooves):
        x = -h * 0.76 + span * (g + 1) / (grooves + 1.0)
        gw = 0.010
        prof += [(R, x - gw * 0.5 - 0.003), (R - 0.007, x - gw * 0.5), (R - 0.007, x + gw * 0.5), (R, x + gw * 0.5 + 0.003)]
    prof += [(R - 0.002, h * 0.76), (R - 0.011, h * 0.9), (R - 0.03, h * 0.985), (lerp(Rr, R, 0.5), h * 1.0), (Rr + 0.012, h * 0.97), (Rr - 0.004, h * 0.84)]
    spin.absorb(cl.prim_lathe(prof, 56), "tyre")
    # Rim barrel.
    barrel = [(Rr + 0.006, -h * 0.86), (Rr - 0.01, -h * 0.8), (Rr - 0.03, -h * 0.45), (Rr - 0.032, h * 0.35), (Rr - 0.012, h * 0.78), (Rr + 0.006, h * 0.86), (Rr - 0.004, h * 0.9), (Rr - 0.02, h * 0.84)]
    spin.absorb(cl.prim_lathe(barrel, 56), rim_mat)
    face_x = h * W.get("face", 0.62)
    hub_r = W.get("hub", 0.075)
    style = W.get("style", "spoke")
    n = W.get("spokes", 5)
    if style == "dish":
        dish = [(0.0, face_x + 0.012), (hub_r, face_x + 0.012), (hub_r + 0.02, face_x - 0.01), (Rr * 0.62, face_x - 0.03), (Rr - 0.03, face_x + 0.005), (Rr - 0.014, h * 0.8)]
        spin.absorb(cl.prim_lathe(dish, 40), rim_mat)
        for k in range(n):
            a = 2 * pi * k / n
            hole = cl.prim_cyl(Rr * 0.075, 0.02, 12)
            spin.absorb(hole, "lamp_dark", cl.place((face_x - 0.012, Rr * 0.7 * cos(a), Rr * 0.7 * sin(a)), rot_z=pi / 2))
    else:
        hub = [(0.0, face_x + 0.02), (hub_r * 0.5, face_x + 0.02), (hub_r, face_x + 0.008), (hub_r + 0.012, face_x - 0.02), (hub_r + 0.012, face_x - 0.05)]
        spin.absorb(cl.prim_lathe(hub, 32), rim_mat)
        tw, tn = W.get("spoke_w", (0.05, 0.035)), W.get("spoke_t", 0.028)
        twin = W.get("twin", 0.0)
        outer = Rr - 0.02
        for k in range(n):
            a0 = 2 * pi * k / n
            for off in ((-twin, twin) if twin > 0 else (0.0,)):
                bm = bmesh.new()
                # A tapered beam from hub to rim, bowed in towards the hub.
                secs = []
                for s in range(7):
                    t = s / 6.0
                    r = lerp(hub_r * 0.8, outer, t)
                    x = face_x - 0.004 + (h * 0.8 - face_x) * t ** 2.2 - W.get("dishing", 0.0) * sin(pi * t)
                    wd = lerp(tw[0], tw[1], t) * 0.5
                    a = off * t
                    ring = [bm.verts.new((x + tn * 0.5, r * sin(a) - wd, r * cos(a))), bm.verts.new((x + tn * 0.5, r * sin(a) + wd, r * cos(a))), bm.verts.new((x - tn * 0.5, r * sin(a) + wd * 0.8, r * cos(a))), bm.verts.new((x - tn * 0.5, r * sin(a) - wd * 0.8, r * cos(a)))]
                    secs.append(ring)
                for s in range(6):
                    for q in range(4):
                        q2 = (q + 1) % 4
                        bm.faces.new([secs[s][q], secs[s][q2], secs[s + 1][q2], secs[s + 1][q]])
                bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
                spin.absorb(bm, rim_mat, Matrix.Rotation(a0, 4, 'X'))
                bm.free()
    for k in range(W.get("nuts", 5)):
        a = 2 * pi * (k + 0.5) / W.get("nuts", 5)
        spin.absorb(cl.prim_cyl(0.011, 0.02, 6), "metal", cl.place((face_x + 0.012, hub_r * 0.62 * cos(a), hub_r * 0.62 * sin(a)), rot_z=pi / 2))
    # Brake disc behind the spokes.
    disc_r = Rr * W.get("disc", 0.8)
    spin.absorb(cl.prim_cyl(disc_r, 0.026, 40), "disc", cl.place((h * 0.12, 0, 0), rot_z=pi / 2))
    spin.absorb(cl.prim_cyl(disc_r * 0.42, 0.06, 24), "lamp_dark", cl.place((h * 0.2, 0, 0), rot_z=pi / 2))
    fixed = cl.Part("wheel_fixed")
    cal = cl.prim_box((0.07, disc_r * 0.75, 0.085), 0.012)
    fixed.absorb(cal, W.get("caliper", "caliper"), cl.place((h * 0.12, -disc_r * 0.72, disc_r * 0.2), rot_x=radians(-18)))
    return [spin.finish(material, 32.0, 1e-5), fixed.finish(material, 32.0)]


def lerp(a, b, t):
    return a + (b - a) * t


def build_interior(spec, D, body):
    """Dashboard, wheel, dials, seats and floor, placed around the driver's eye."""
    ex, ez, ey = spec["seat"][0], spec["seat"][1], -spec["seat"][2]  # eye, in Blender axes
    I = D.get("interior", {})
    part = cl.Part("interior")
    cowl_y = body.y(D["ws0"])
    ws, hs, hc, zb, zu, v = body.shape(D["ws0"] + 0.1)
    cabin_w = ws - 0.05
    between = body.well_in - 0.015
    floor_z = I.get("floor_z", body.clear + 0.09)
    high_floor = "floor_z" in I
    dash_top = min(hs - 0.015, ez - 0.24) + I.get("dash_rise", 0.0)
    dash_back = ey + 0.62
    seat_z = ez - 0.74
    # Floor, firewall and rear wall close the cabin; they stay between the wheel wells.
    rear_y = body.y(D.get("cabin_end", D.get("rw1", body.L)))
    arch_ends = sorted(body.y(a) for a in body.arches)
    y_full_front = cowl_y - 0.02 if high_floor else min(cowl_y - 0.02, body.y(body.arches[0] + body.arch_r + 0.02))
    y_full_rear = rear_y
    if len(body.arches) > 1 and not high_floor:
        y_full_rear = max(rear_y, body.y(body.arches[1] - body.arch_r - 0.02))
    part.absorb(cl.prim_box((cabin_w * 2, y_full_front - y_full_rear, 0.03)), "carpet", cl.place((0, (y_full_front + y_full_rear) * 0.5, floor_z)))
    part.absorb(cl.prim_box((between * 2, cowl_y + 0.14 - rear_y, 0.03)), "carpet", cl.place((0, (cowl_y + 0.14 + rear_y) * 0.5, floor_z)))
    wall_w = cabin_w if high_floor else between
    part.absorb(cl.prim_box((wall_w * 2, 0.03, dash_top - floor_z)), "carpet", cl.place((0, cowl_y + 0.12, (dash_top + floor_z) * 0.5)))
    part.absorb(cl.prim_box((wall_w * 2, 0.03, hs - floor_z)), "carpet", cl.place((0, rear_y - 0.02, (hs + floor_z) * 0.5)))
    if not high_floor:
        part.absorb(cl.prim_box((cabin_w * 2, 0.03, hs - 0.02 - (body.axle_z + body.arch_r + 0.09))), "carpet", cl.place((0, rear_y - 0.02, (hs - 0.02 + body.axle_z + body.arch_r + 0.09) * 0.5)))
    # Dashboard: a deep shelf under the glass and a face towards the cabin.
    depth = cowl_y - 0.02 - dash_back
    part.absorb(cl.prim_box((cabin_w * 2 + 0.04, depth, 0.16), 0.045, 3), "dash", cl.place((0, dash_back + depth * 0.5, dash_top - 0.08)))
    part.absorb(cl.prim_box((cabin_w * 2, 0.16, 0.30), 0.04, 3), "dash", cl.place((0, dash_back + 0.09, dash_top - 0.27), rot_x=radians(-12)))
    part.absorb(cl.prim_box((cabin_w * 2 - 0.1, 0.012, 0.035), 0.004), "metal", cl.place((0, dash_back + 0.012, dash_top - 0.165), rot_x=radians(-12)))
    for vx in (-cabin_w + 0.16, cabin_w - 0.16):
        part.absorb(cl.prim_box((0.16, 0.014, 0.075), 0.01, 2), "lamp_dark", cl.place((vx, dash_back + 0.002, dash_top - 0.1), rot_x=radians(-12)))
    # Instrument hood and dials in front of the driver.
    bx, by, bz = ex, dash_back + 0.03, dash_top - 0.005
    part.absorb(cl.prim_box((0.40, 0.2, 0.15), 0.05, 3), "dash", cl.place((bx, by + 0.07, bz + 0.03)))
    tilt = radians(18)
    face = cl.place((bx, by - 0.032, bz + 0.03), rot_x=-tilt)
    part.absorb(cl.prim_box((0.34, 0.006, 0.105), 0.0), "dial", face)
    needles = []
    if not spec.get("electric"):
        for side, name, red_from in ((-1, "rpm", 0.82), (1, "speed", 2.0)):
            cx = side * 0.092
            for k in range(25):
                t = k / 24.0
                a = radians(-120 + 240 * t)
                long = k % 3 == 0
                tick = cl.prim_box((0.0022, 0.002, 0.012 if long else 0.007))
                m = face @ cl.place((cx, -0.005, 0.0)) @ Matrix.Rotation(a, 4, 'Y') @ cl.place((0, 0, 0.040 - (0.006 if long else 0.0035)))
                part.absorb(tick, "tick_red" if t >= red_from else "tick", m)
            nd = cl.Part("needle_" + name)
            nd.absorb(cl.prim_box((0.003, 0.002, 0.04)), "needle", cl.place((0, 0, 0.016)))
            nd.absorb(cl.prim_cyl(0.007, 0.004, 12), "lamp_dark")
            ob = nd.finish(material)
            ob.matrix_world = face @ cl.place((cx, -0.008, 0.0))
            needles.append(ob)
    else:
        part.absorb(cl.prim_box((0.30, 0.004, 0.09)), "screen", face @ cl.place((0, -0.004, 0)))
    # Centre screen and console.
    big = I.get("big_screen", False)
    part.absorb(cl.prim_box((0.40 if big else 0.26, 0.012, 0.25 if big else 0.16), 0.004), "screen", cl.place((0.0, dash_back - (0.03 if big else 0.0), dash_top - (0.04 if big else 0.10)), rot_x=radians(-12)))
    cons_top = seat_z + 0.16
    part.absorb(cl.prim_box((0.24, dash_back - ey + 0.75, cons_top - floor_z), 0.03, 2), "dash", cl.place((0, ey - 0.35 + (dash_back - ey + 0.75) * 0.5, (cons_top + floor_z) * 0.5)))
    if not spec.get("electric"):
        part.absorb(cl.prim_cyl(0.012, 0.11, 10), "metal", cl.place((0.0, ey + 0.28, cons_top + 0.05), rot_x=radians(80)))
        part.absorb(cl.prim_sphere(0.027, (1, 1, 1.15)), "wheel_leather", cl.place((0.0, ey + 0.27, cons_top + 0.115)))
    # Seats.
    rows = [(ey, True)]
    if I.get("rear_seats", True):
        rows.append((ey - I.get("rear_gap", 0.85), False))
    for sy, front in rows:
        single = front or not I.get("bench", True)
        xs = (ex, -ex) if single else (0.0,)
        for sx in xs:
            wide = 0.50 if single else min(cabin_w * 1.85, between * 2 - 0.02)
            z0 = seat_z if front else seat_z + 0.02
            part.absorb(cl.prim_box((wide, 0.50, 0.15), 0.05, 3), "seat", cl.place((sx, sy + 0.14, z0 - 0.06), rot_x=radians(6)))
            part.absorb(cl.prim_box((wide, 0.14, 0.62), 0.055, 3), "seat", cl.place((sx, sy - 0.20, z0 + 0.27), rot_x=radians(-20)))
            part.absorb(cl.prim_box((wide * 0.62, 0.02, 0.42), 0.008, 2), "seat_accent", cl.place((sx, sy - 0.135, z0 + 0.28), rot_x=radians(-20)))
            if z0 - floor_z > 0.3:
                part.absorb(cl.prim_box((wide * 0.8, 0.4, z0 - 0.12 - floor_z), 0.02, 2), "dash", cl.place((sx, sy + 0.1, (z0 - 0.12 + floor_z) * 0.5)))
            if single:
                part.absorb(cl.prim_box((0.26, 0.10, 0.20), 0.045, 3), "seat", cl.place((sx, sy - 0.33, z0 + 0.67), rot_x=radians(-12)))
                for bs in (-1, 1):
                    part.absorb(cl.prim_box((0.07, 0.42, 0.12), 0.03, 2), "seat", cl.place((sx + bs * wide * 0.45, sy + 0.12, z0 - 0.01), rot_x=radians(6)))
            else:
                for hx in (-wide * 0.3, wide * 0.3):
                    part.absorb(cl.prim_box((0.24, 0.10, 0.18), 0.04, 3), "seat", cl.place((hx, sy - 0.33, z0 + 0.66), rot_x=radians(-12)))
    # Door armrests and pedals.
    for s in (-1, 1):
        part.absorb(cl.prim_box((0.07, 0.75, 0.07), 0.025, 2), "dash", cl.place((s * (cabin_w - 0.055), ey + 0.2, seat_z + 0.2)))
    for px, pw in ((ex + 0.11, 0.06), (ex - 0.03, 0.075)):
        part.absorb(cl.prim_box((pw, 0.02, 0.10), 0.006), "metal", cl.place((px, ey + 0.88, floor_z + 0.17), rot_x=radians(-35)))
    # Rear-view mirror at the top of the screen.
    hy, hz = body.y(D["ws1"]), body.shape(D["ws1"])[2]
    part.absorb(cl.prim_box((0.22, 0.03, 0.065), 0.012, 2), "dash", cl.place((0.0, hy + 0.10, hz - 0.115)))
    part.absorb(cl.prim_box((0.20, 0.003, 0.05)), "mirror", cl.place((0.0, hy + 0.083, hz - 0.115)))
    objs = [part.finish(material, 35.0)] + needles
    # Steering wheel: spins about its own Y axis, tilted on the column.
    sw = cl.Part("steering_wheel")
    rad = I.get("wheel_r", 0.185)
    sw.absorb(cl.prim_torus(rad, 0.0165, 56, 12), "wheel_leather")
    sw.absorb(cl.prim_box((0.14, 0.05, 0.11), 0.03, 3), "dash", cl.place((0, 0.025, -0.005)))
    for a, wd in ((0, 0.045), (pi, 0.045), (-pi / 2, 0.04)):
        sw.absorb(cl.prim_box((rad - 0.05, 0.02, wd), 0.008, 2), "dash", Matrix.Rotation(a, 4, 'Y') @ cl.place((0.05 + (rad - 0.05) * 0.5, 0.018, 0)))
    sw.absorb(cl.prim_cyl(0.03, 0.22, 14), "dash", cl.place((0, 0.14, 0)))
    ob = sw.finish(material, 35.0)
    ob.matrix_world = cl.place((ex, ey + I.get("wheel_fwd", 0.40), ez - I.get("wheel_drop", 0.37)), rot_x=radians(-I.get("wheel_tilt", 24)))
    objs.append(ob)
    return objs


def build_extras(spec, D, body, bvh):
    part = cl.Part("extras")
    # Door mirrors.
    md = D.get("mirror_d", D["ws0"] + 0.16)
    loc, normal = cl.surface_point(bvh, "right", body.y(md), body.shape(md)[1] + 0.03)
    if loc is not None:
        for s in (1, -1):
            base = Vector((s * loc.x, loc.y, loc.z))
            part.absorb(cl.prim_box((0.12, 0.05, 0.03), 0.012, 2), "pillar", cl.place((base.x + s * 0.05, base.y, base.z + 0.01)))
            part.absorb(cl.prim_sphere(0.075, (1.25, 0.6, 0.85), 14, 8), "paint", cl.place((base.x + s * 0.15, base.y + 0.005, base.z + 0.055)))
            part.absorb(cl.prim_box((0.14, 0.004, 0.085), 0.0), "mirror", cl.place((base.x + s * 0.15, base.y - 0.036, base.z + 0.055)))
    # Door handles.
    for hd in D.get("handles", []):
        loc, normal = cl.surface_point(bvh, "right", body.y(hd), body.shape(hd)[1] - 0.075)
        if loc is not None:
            for s in (1, -1):
                part.absorb(cl.prim_box((0.022, 0.16, 0.028), 0.01, 2), D.get("handle_mat", "paint"), cl.place((s * (loc.x + 0.004), loc.y, loc.z)))
    # Wipers resting on the screen base.
    wy, wz = body.y(D["ws0"] + 0.045), body.shape(D["ws0"] + 0.045)[2]
    for wx, ln in ((-0.30, 0.52), (0.28, 0.46)):
        part.absorb(cl.prim_box((ln, 0.012, 0.012)), "trim", cl.place((wx, wy, wz + 0.012), rot_y=radians(-3)))
    # Exhaust tips.
    for x in D.get("exhausts", []):
        ty = body.y(body.L) + 0.06
        part.absorb(cl.prim_cyl(0.036, 0.14, 16), "chrome", cl.place((x, ty, D.get("exhaust_z", body.clear + 0.07))))
        part.absorb(cl.prim_cyl(0.029, 0.142, 16), "lamp_dark", cl.place((x, ty - 0.002, D.get("exhaust_z", body.clear + 0.07))))
    # Number plates.
    for view, z in (("front", D.get("plate_front_z")), ("rear", D.get("plate_rear_z"))):
        if z is None:
            continue
        loc, normal = cl.surface_point(bvh, view, 0.0, z)
        if loc is not None:
            tilt = math.atan2(normal.z, abs(normal.y))
            part.absorb(cl.prim_box((0.50, 0.012, 0.11), 0.003), "plate", cl.place((0, loc.y + (0.008 if view == "front" else -0.008), z), rot_x=-tilt if view == "front" else tilt))
    for fn in D.get("extras", []):
        fn(part, spec, D, body, bvh)
    return part.finish(material, 35.0)


def build_details(spec, D, body, bvh):
    """Lights, grilles and panel gaps laid on the skin."""
    part = cl.Part("details")
    base = D.get("decal_offset", 0.005)
    for entry in D.get("decals", []):
        view, poly, mat, both = entry[:4]
        level = entry[4] if len(entry) > 4 else 0
        views = [(view, poly)]
        if both:
            views.append((view, cl.mirror_x(poly)) if view in ("front", "rear", "top") else ("left", poly))
        for vw, pl in views:
            cl.decal(part, bvh, vw, pl, mat, base + 0.003 * level, 0.014)
            if mat in ("lamp_chrome", "taillight") and level == 0:
                cl.outline(part, bvh, vw, pl, "lamp_dark", 0.012, base + 0.0015)
    for view, line, mat, both in D.get("lines", []):
        cl.ribbon(part, bvh, view, line, mat)
        if both:
            if view in ("front", "rear", "top"):
                cl.ribbon(part, bvh, view, cl.mirror_x(line), mat)
            else:
                cl.ribbon(part, bvh, "left", line, mat)
    return part.finish(material, 60.0, 1e-5)


LOD_MATS = {
    "paint": "paint", "glass": "glass_dark", "lamp_chrome": "headlight", "headlight": "headlight", "drl": "headlight",
    "taillight": "taillight", "box": "box", "chrome": "metal", "metal": "metal", "mirror": "metal", "plate": "box",
}


def build_lod(name, spec, D):
    """A light copy for traffic and parked cars: one mesh, a handful of materials, no interior."""
    body = cl.Body(D, spec, D.get("y_nose"), D.get("body_length"), coarse=True)
    part, glass, liner, bvh, skin = cl.build_shell(body)
    lod = cl.Part("lod_body")
    lod.take(part, LOD_MATS)
    lod.take(glass, LOD_MATS)
    details = cl.Part("d")
    for entry in D.get("decals", []):
        view, poly, mat, both = entry[:4]
        if (len(entry) > 4 and entry[4] > 0) or mat in ("indicator", "reverse", "chrome"):
            continue
        views = [(view, poly)]
        if both:
            views.append((view, cl.mirror_x(poly)) if view in ("front", "rear", "top") else ("left", poly))
        for vw, pl in views:
            cl.decal(details, bvh, vw, pl, mat, 0.012, 0.07)
    lod.take(details, LOD_MATS)
    extras = cl.Part("e")
    md = D.get("mirror_d", D["ws0"] + 0.16)
    loc, normal = cl.surface_point(bvh, "right", body.y(md), body.shape(md)[1] + 0.03)
    if loc is not None:
        for s in (1, -1):
            extras.absorb(cl.prim_sphere(0.075, (1.25, 0.6, 0.85), 6, 4), "paint", cl.place((s * (loc.x + 0.13), loc.y, loc.z + 0.05)))
    for fn in D.get("extras", []):
        fn(extras, spec, D, body, bvh)
    lod.take(extras, LOD_MATS)
    skin.free()
    for p in (part, glass, liner, details, extras):
        p.bm.free()
    # Wheel: tyre and a plain rim face.
    R, w = spec["wheel_radius"], spec["wheel_width"]
    h = w * 0.5
    Rr = R - D.get("wheel", {}).get("sidewall", 0.09)
    wheel = cl.Part("lod_tyre")
    wheel.absorb(cl.prim_lathe([(Rr, -h), (R - 0.02, -h), (R, -h * 0.75), (R, h * 0.75), (R - 0.02, h), (Rr, h)], 16), "dark")
    wheel.absorb(cl.prim_lathe([(Rr, -h * 0.9), (0.0, -h * 0.9)], 16), "dark")
    wheel.absorb(cl.prim_lathe([(0.0, h * 0.55), (Rr * 0.55, h * 0.5), (Rr, h * 0.85), (Rr, h * 0.99)], 16), "metal" if D.get("wheel", {}).get("rim", "rim") == "rim" else "dark")
    return [lod.finish(material, 40.0, 1e-4), wheel.finish(material, 40.0, 1e-5)]


def export(path):
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=False, export_apply=True, export_yup=True, export_materials="EXPORT", export_cameras=False, export_lights=False)


def build(name, spec):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _materials.clear()
    D = cardefs.DEFS[name](spec)
    body = cl.Body(D, spec, D.get("y_nose"), D.get("body_length"))
    part, glass, liner, bvh, skin = cl.build_shell(body)
    objs = [part.finish(material, 40.0), glass.finish(material, 60.0), liner.finish(material, 50.0)]
    objs.append(build_details(spec, D, body, bvh))
    objs.append(build_extras(spec, D, body, bvh))
    objs += build_interior(spec, D, body)
    objs += build_wheel(spec, D.get("wheel", {}))
    skin.free()
    tris = sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)
    path = os.path.join(OUT, name + ".glb")
    export(path)
    print("VEHICLE %s: %d objects, %d triangles (one wheel counted once), %.0f kB" % (name, len(objs), tris, os.path.getsize(path) / 1024.0))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _materials.clear()
    objs = build_lod(name, spec, D)
    tris = sum(len(p.vertices) - 2 for o in objs for p in o.data.polygons)
    path = os.path.join(OUT, name + "_lod.glb")
    export(path)
    print("  light copy: %d triangles, %.0f kB" % (tris, os.path.getsize(path) / 1024.0))


def main():
    names = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    specs = json.load(open(os.path.join(ROOT, "tools", "vehicles", "specs.json")))
    os.makedirs(OUT, exist_ok=True)
    for name in (names or list(cardefs.DEFS.keys())):
        build(name, specs[name])


main()
