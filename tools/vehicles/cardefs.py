"""What each vehicle looks like. Distances d are metres back from the nose
(negative: forward from the tail); heights are metres above the ground.
Decals are outlines drawn in a flat view (front and rear: x, height; right:
y, height; top: x, y) and laid onto the body."""
from math import sin, cos, pi, sqrt, radians

import carlib as cl

BASE = {
    "nose_a": 0.55, "nose_p": 2.9, "tail_a": 0.40, "tail_p": 3.4,
    "nose_av": 0.16, "nose_pv": 2.6, "tail_av": 0.14, "tail_pv": 3.0,
    "crown": 0.035, "sweep": 0.17, "tumble": 18.0, "inset_min": 0.045,
    "r_roof": 0.07, "r_shoulder": 0.022, "tuck": 0.035, "bulge": 0.018,
}


def circ(cx, cz, r, n=14):
    return [(cx + r * cos(2 * pi * k / n), cz + r * sin(2 * pi * k / n)) for k in range(n)]


def lens(decals, view, cx, cz, r):
    decals.append((view, circ(cx, cz, r + 0.012), "lamp_dark", True, 1))
    decals.append((view, circ(cx, cz, r), "headlight", True, 2))


def rect(x0, x1, z0, z1):
    return [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]


def finish(S, D):
    """Fills in the defaults and adds door, bonnet and boot gaps from a few numbers."""
    for k, v in BASE.items():
        D.setdefault(k, v)
    L = D.get("body_length", S["length"])
    y_nose = D.get("y_nose", S["wheelbase"] * 0.5 + D["oh_f"])
    D["y_nose"] = y_nose
    belt, bottom = cl.Curve(D["belt"], L), cl.Curve(D["bottom"], L)
    R = S["wheel_radius"] + D.get("arch_gap", 0.07)
    arches = [y_nose - y for y in D["arch_y"]]
    lines = D.setdefault("lines", [])
    cuts = D.get("door_cuts", [])
    ends = []
    for d in cuts:
        z_bot = bottom(d) + 0.035
        for dc in arches:
            if abs(d - dc) < R:
                z_bot = S["wheel_radius"] + sqrt(R * R - (d - dc) ** 2) + 0.02
        lines.append(("right", [(y_nose - d, belt(d) - 0.014), (y_nose - d, z_bot)], "line", True))
        ends.append((d, z_bot))
    if len(ends) >= 2:
        d0, d1 = ends[0][0], ends[-1][0]
        for dc in arches:
            if abs(d1 - dc) < R:
                d1 = dc - R - 0.02
        lines.append(("right", [(y_nose - d0, bottom(d0) + 0.035), (y_nose - d1, bottom(d1) + 0.035)], "line", True))
    if "hood" in D:
        df, db, xf, xb = D["hood"]
        lines.append(("top", [(xf, y_nose - df), (xb, y_nose - db)], "line", True))
        lines.append(("top", [(-xf, y_nose - df), (xf, y_nose - df)], "line", False))
    return D


def hatchback(S):
    L, H = S["length"], S["height"]
    wb = S["wheelbase"]
    sill = S["clearance"] + 0.045
    dec = [
        ("front", [(0.42, 0.575), (0.60, 0.565), (0.78, 0.60), (0.805, 0.66), (0.76, 0.70), (0.52, 0.675), (0.42, 0.635)], "lamp_chrome", True),
        ("front", [(0.72, 0.605), (0.775, 0.61), (0.795, 0.66), (0.755, 0.69)], "indicator", True, 1),
        ("front", [(-0.36, 0.585), (0.36, 0.585), (0.38, 0.635), (-0.38, 0.635)], "grille", False),
        ("front", [(-0.52, sill + 0.085), (0.52, sill + 0.085), (0.60, 0.43), (-0.60, 0.43)], "grille", False),
        ("front", [(0.64, sill + 0.105), (0.76, sill + 0.115), (0.77, 0.39), (0.66, 0.41)], "lamp_dark", True),
        ("rear", [(0.46, 0.80), (0.78, 0.785), (0.795, 0.93), (0.66, 0.985), (0.46, 0.93)], "taillight", True),
        ("rear", [(0.47, 0.815), (0.57, 0.81), (0.57, 0.865), (0.47, 0.87)], "reverse", True, 1),
        ("rear", [(0.67, 0.90), (0.775, 0.885), (0.78, 0.925), (0.67, 0.955)], "indicator", True, 1),
        ("rear", [(-0.62, 0.36), (0.62, 0.36), (0.66, 0.47), (-0.66, 0.47)], "trim", False),
    ]
    lens(dec, "front", 0.54, 0.622, 0.034)
    lens(dec, "front", 0.655, 0.632, 0.034)
    return finish(S, {
        "oh_f": 0.82, "arch_y": [wb * 0.5, -wb * 0.5],
        "top": [(0, 0.50), (0.10, 0.72, 0.06), (0.98, 0.905, 0.10), (1.05, 0.92, 0.04), (1.75, 1.40, 0.16), (2.4, H, 0.6), (3.5, 1.40, 0.10), (3.86, 1.0, 0.05), (3.99, 0.93, 0.04), (L, 0.58)],
        "belt": [(0, 0.50), (0.12, 0.66, 0.05), (1.0, 0.84, 0.3), (2.6, 0.90, 0.6), (3.6, 0.96, 0.2), (3.99, 0.91, 0.05), (L, 0.58)],
        "bottom": [(0, 0.40), (0.10, sill + 0.055, 0.05), (0.45, sill, 0.12), (3.5, sill, 0.12), (3.95, sill + 0.085, 0.06), (L, 0.38)],
        "plan": [(0, 0.955), (0.8, 0.985, 0.4), (1.6, 1.0, 0.5), (2.8, 1.0, 0.5), (3.6, 0.975, 0.3), (L, 0.94)],
        "nose_z": 0.50, "tail_z": 0.62,
        "ws0": 1.05, "ws1": 1.75, "rw0": 3.52, "rw1": 3.85, "sw0": 1.15, "sw1": 3.42, "pillars": [(2.30, 2.38), (2.98, 3.03)],
        "door_cuts": [1.24, 2.34, 3.06], "hood": (0.16, 1.0, 0.66, 0.76),
        "handles": [2.26, 2.96], "exhausts": [0.42], "plate_front_z": 0.50, "plate_rear_z": 0.63,
        "decals": dec,
        "lines": [("rear", [(-0.44, 0.98), (-0.44, 0.52), (0.44, 0.52), (0.44, 0.98)], "line", False)],
        "wheel": {"sidewall": 0.095, "spokes": 5, "spoke_w": (0.075, 0.05), "hub": 0.07, "face": 0.66},
        "interior": {},
    })


def coupe(S):
    L, H = S["length"], S["height"]
    wb = S["wheelbase"]
    sill = S["clearance"] + 0.045
    dec = [
        ("front", [(0.40, 0.545), (0.62, 0.54), (0.83, 0.575), (0.875, 0.62), (0.80, 0.635), (0.50, 0.61), (0.40, 0.59)], "lamp_chrome", True),
        ("front", [(0.42, 0.55), (0.62, 0.547), (0.82, 0.58), (0.82, 0.59), (0.62, 0.558), (0.42, 0.561)], "drl", True, 1),
        ("front", [(-0.50, sill + 0.085), (0.50, sill + 0.085), (0.60, 0.36), (0.52, 0.47), (-0.52, 0.47), (-0.60, 0.36)], "grille", False),
        ("front", [(0.68, sill + 0.095), (0.82, sill + 0.115), (0.82, 0.40), (0.70, 0.38)], "lamp_dark", True),
        ("rear", [(-0.80, 0.765), (0.80, 0.765), (0.86, 0.80), (0.80, 0.835), (-0.80, 0.835), (-0.86, 0.80)], "taillight", False),
        ("rear", [(-0.06, 0.778), (0.06, 0.778), (0.06, 0.822), (-0.06, 0.822)], "reverse", False, 1),
        ("rear", [(0.70, 0.775), (0.80, 0.775), (0.845, 0.80), (0.80, 0.825), (0.70, 0.825)], "indicator", True, 1),
        ("rear", [(-0.55, 0.33), (0.55, 0.33), (0.62, 0.47), (-0.62, 0.47)], "trim", False),
    ]
    lens(dec, "front", 0.56, 0.585, 0.022)
    lens(dec, "front", 0.66, 0.592, 0.022)
    return finish(S, {
        "oh_f": 0.86, "arch_y": [wb * 0.5, -wb * 0.5],
        "top": [(0, 0.46), (0.10, 0.66, 0.06), (0.8, 0.82, 0.3), (1.34, 0.875, 0.12), (1.42, 0.89, 0.04), (2.20, 1.275, 0.18), (2.65, H, 0.5), (3.70, 1.0, 0.3), (4.22, 0.91, 0.08), (4.33, 0.87, 0.04), (L, 0.54)],
        "belt": [(0, 0.46), (0.12, 0.62, 0.05), (0.8, 0.79, 0.3), (1.4, 0.82, 0.3), (2.8, 0.86, 0.6), (3.7, 0.92, 0.3), (4.33, 0.86, 0.05), (L, 0.54)],
        "bottom": [(0, 0.36), (0.10, sill + 0.045, 0.05), (0.45, sill, 0.1), (3.9, sill, 0.1), (4.3, sill + 0.1, 0.06), (L, 0.36)],
        "plan": [(0, 0.93), (0.9, 0.97, 0.4), (2.0, 0.975, 0.5), (3.3, 1.0, 0.5), (4.0, 0.985, 0.3), (L, 0.93)],
        "nose_z": 0.46, "tail_z": 0.6, "tumble": 23.0, "crown": 0.03,
        "ws0": 1.42, "ws1": 2.18, "rw0": 2.98, "rw1": 3.62, "sw0": 1.52, "sw1": 2.95, "pillars": [(2.52, 2.57)], "cabin_end": 3.2,
        "door_cuts": [1.40, 2.70], "hood": (0.2, 1.36, 0.60, 0.74),
        "handles": [2.54], "exhausts": [-0.42, 0.42], "exhaust_z": 0.39, "plate_front_z": 0.34, "plate_rear_z": 0.62,
        "decals": dec,
        "lines": [("rear", [(-0.62, 0.72), (0.62, 0.72)], "line", False)],
        "wheel": {"sidewall": 0.085, "spokes": 5, "spoke_w": (0.045, 0.03), "twin": 0.2, "hub": 0.07, "face": 0.7, "disc": 0.86},
        "interior": {"rear_seats": False},
    })


def supercar_wing(part, S, D, body, bvh):
    y = body.y(S["length"] - 0.2)
    part.absorb(cl.prim_box((S["width"] - 0.3, 0.26, 0.022), 0.008, 2), "paint", cl.place((0, y, 1.09), rot_x=radians(-6)))
    for s in (-1, 1):
        part.absorb(cl.prim_box((0.02, 0.16, 0.2), 0.004), "trim", cl.place((s * 0.5, y + 0.02, 1.0)))
        part.absorb(cl.prim_box((0.02, 0.3, 0.09), 0.004), "paint", cl.place((s * (S["width"] * 0.5 - 0.15), y, 1.085), rot_x=radians(-6)))


def supercar(S):
    L, H = S["length"], S["height"]
    wb = S["wheelbase"]
    sill = S["clearance"] + 0.04
    yn = wb * 0.5 + 1.02
    dec = [
        ("front", [(0.50, 0.50), (0.70, 0.52), (0.86, 0.60), (0.88, 0.66), (0.80, 0.665), (0.60, 0.585), (0.50, 0.545)], "lamp_chrome", True),
        ("front", [(0.52, 0.507), (0.70, 0.527), (0.85, 0.602), (0.85, 0.615), (0.70, 0.54), (0.52, 0.52)], "drl", True, 1),
        ("front", [(-0.45, sill + 0.06), (0.45, sill + 0.06), (0.50, 0.34), (-0.50, 0.34)], "grille", False),
        ("front", [(0.58, sill + 0.06), (0.84, sill + 0.1), (0.84, 0.37), (0.60, 0.35)], "grille", True),
        ("right", [(yn - 2.90, 0.50), (yn - 3.20, 0.42), (yn - 3.23, 0.68), (yn - 2.98, 0.76)], "grille", True),
        ("rear", [(0.36, 0.80), (0.84, 0.80), (0.88, 0.83), (0.84, 0.86), (0.36, 0.86)], "taillight", True),
        ("rear", [(0.74, 0.808), (0.83, 0.808), (0.86, 0.83), (0.83, 0.852), (0.74, 0.852)], "indicator", True, 1),
        ("rear", [(0.37, 0.81), (0.45, 0.81), (0.45, 0.85), (0.37, 0.85)], "reverse", True, 1),
        ("rear", [(-0.80, 0.54), (0.80, 0.54), (0.84, 0.76), (-0.84, 0.76)], "grille", False),
        ("rear", [(-0.60, 0.29), (0.60, 0.29), (0.66, 0.47), (-0.66, 0.47)], "trim", False),
    ]
    lens(dec, "front", 0.64, 0.565, 0.02)
    lens(dec, "front", 0.73, 0.605, 0.02)
    return finish(S, {
        "oh_f": 1.02, "arch_y": [wb * 0.5, -wb * 0.5],
        "top": [(0, 0.42), (0.08, 0.55, 0.05), (0.70, 0.80, 0.3), (1.44, 0.865, 0.06), (2.22, 1.165, 0.2), (2.55, H, 0.4), (3.35, 1.04, 0.3), (4.28, 0.93, 0.1), (4.50, 0.91, 0.03), (L, 0.56)],
        "belt": [(0, 0.42), (0.1, 0.52, 0.05), (0.70, 0.785, 0.3), (1.4, 0.82, 0.3), (2.6, 0.84, 0.5), (3.5, 0.90, 0.3), (4.5, 0.88, 0.05), (L, 0.56)],
        "bottom": [(0, 0.30), (0.08, sill + 0.04, 0.04), (0.4, sill, 0.1), (4.1, sill, 0.1), (4.45, sill + 0.1, 0.06), (L, 0.36)],
        "plan": [(0, 0.88), (0.9, 0.955, 0.4), (2.2, 0.965, 0.5), (3.5, 1.0, 0.5), (4.2, 0.99, 0.3), (L, 0.94)],
        "nose_z": 0.42, "tail_z": 0.62, "tumble": 27.0, "crown": 0.03, "nose_a": 0.7, "nose_p": 2.6, "tail_a": 0.35, "tail_p": 3.6,
        "ws0": 1.44, "ws1": 2.20, "rw0": 2.95, "rw1": 3.55, "sw0": 1.56, "sw1": 2.90, "cabin_end": 2.92,
        "door_cuts": [1.50, 2.78], "hood": (0.25, 1.38, 0.55, 0.70),
        "handles": [], "exhausts": [-0.14, 0.14], "exhaust_z": 0.65, "plate_rear_z": 0.38,
        "decals": dec, "extras": [supercar_wing],
        "wheel": {"sidewall": 0.07, "spokes": 5, "spoke_w": (0.035, 0.024), "twin": 0.26, "hub": 0.065, "face": 0.72, "disc": 0.9, "rim": "rim_dark"},
        "interior": {"rear_seats": False, "wheel_r": 0.17},
    })


def sedan_ev(S):
    L, H = S["length"], S["height"]
    wb = S["wheelbase"]
    sill = S["clearance"] + 0.045
    dec = [
        ("front", [(0.36, 0.60), (0.62, 0.59), (0.84, 0.62), (0.885, 0.665), (0.82, 0.68), (0.50, 0.655), (0.36, 0.64)], "lamp_chrome", True),
        ("front", [(-0.34, 0.612), (0.34, 0.612), (0.34, 0.628), (-0.34, 0.628)], "drl", False),
        ("front", [(-0.60, sill + 0.08), (0.60, sill + 0.08), (0.66, 0.37), (-0.66, 0.37)], "grille", False),
        ("rear", [(-0.82, 0.86), (0.82, 0.86), (0.89, 0.895), (0.82, 0.93), (-0.82, 0.93), (-0.89, 0.895)], "taillight", False),
        ("rear", [(0.72, 0.87), (0.82, 0.87), (0.875, 0.895), (0.82, 0.92), (0.72, 0.92)], "indicator", True, 1),
        ("rear", [(-0.07, 0.872), (0.07, 0.872), (0.07, 0.918), (-0.07, 0.918)], "reverse", False, 1),
        ("rear", [(-0.60, 0.40), (0.60, 0.40), (0.66, 0.51), (-0.66, 0.51)], "trim", False),
    ]
    lens(dec, "front", 0.56, 0.632, 0.022)
    lens(dec, "front", 0.66, 0.64, 0.022)
    return finish(S, {
        "oh_f": 0.90, "arch_y": [wb * 0.5, -wb * 0.5],
        "top": [(0, 0.50), (0.10, 0.70, 0.07), (0.9, 0.87, 0.3), (1.12, 0.93, 0.05), (2.0, 1.385, 0.22), (2.7, H, 0.9), (3.75, 1.25, 0.5), (4.40, 1.04, 0.12), (4.76, 0.99, 0.05), (L, 0.6)],
        "belt": [(0, 0.50), (0.12, 0.66, 0.05), (0.9, 0.83, 0.3), (1.2, 0.87, 0.3), (3.0, 0.93, 0.6), (4.2, 1.0, 0.3), (4.76, 0.96, 0.05), (L, 0.6)],
        "bottom": [(0, 0.40), (0.10, sill + 0.05, 0.05), (0.45, sill, 0.12), (4.3, sill, 0.12), (4.75, sill + 0.1, 0.06), (L, 0.4)],
        "plan": [(0, 0.95), (0.8, 0.985, 0.4), (1.6, 1.0, 0.5), (3.6, 1.0, 0.5), (4.3, 0.98, 0.3), (L, 0.94)],
        "nose_z": 0.52, "tail_z": 0.66, "tumble": 20.0, "nose_p": 3.1,
        "ws0": 1.12, "ws1": 1.98, "rw0": 3.72, "rw1": 4.36, "sw0": 1.24, "sw1": 3.70, "pillars": [(2.52, 2.60), (3.38, 3.43)], "roof_glass": [(2.08, 3.62)],
        "door_cuts": [1.38, 2.56, 3.46], "hood": (0.2, 1.08, 0.62, 0.76),
        "handles": [2.44, 3.34], "handle_mat": "chrome", "exhausts": [], "plate_front_z": 0.48, "plate_rear_z": 0.68,
        "decals": dec,
        "lines": [("rear", [(-0.66, 0.80), (0.66, 0.80)], "line", False)],
        "wheel": {"sidewall": 0.08, "spokes": 5, "spoke_w": (0.12, 0.13), "spoke_t": 0.02, "hub": 0.08, "face": 0.74, "rim": "rim_dark", "caliper": "lamp_dark"},
        "interior": {"big_screen": True},
    })


def pickup(S):
    L, H = S["length"], S["height"]
    wb = S["wheelbase"]
    sill = S["clearance"] + 0.18
    dec = [
        ("front", rect(0.60, 0.905, 0.83, 0.99), "lamp_chrome", True),
        ("front", rect(0.61, 0.895, 0.835, 0.855), "drl", True, 1),
        ("front", [(-0.54, 0.68), (0.54, 0.68), (0.56, 0.99), (-0.56, 0.99)], "grille", False),
        ("front", rect(-0.54, 0.54, 0.755, 0.775), "chrome", False, 1),
        ("front", rect(-0.55, 0.55, 0.83, 0.85), "chrome", False, 1),
        ("front", rect(-0.555, 0.555, 0.905, 0.925), "chrome", False, 1),
        ("front", rect(-0.90, 0.90, sill + 0.09, 0.655), "trim", False),
        ("rear", rect(0.80, 0.93, 0.80, 1.16), "taillight", True),
        ("rear", rect(0.82, 0.91, 0.83, 0.90), "reverse", True, 1),
        ("rear", rect(0.82, 0.91, 1.07, 1.14), "indicator", True, 1),
        ("rear", rect(-0.92, 0.92, 0.58, 0.72), "trim", False),
    ]
    lens(dec, "front", 0.69, 0.925, 0.04)
    lens(dec, "front", 0.815, 0.925, 0.04)
    return finish(S, {
        "oh_f": 0.95, "arch_y": [wb * 0.5, -wb * 0.5], "arch_gap": 0.11,
        "top": [(0, 0.80), (0.06, 1.08, 0.06), (1.36, 1.18, 0.1), (1.46, 1.21, 0.04), (2.05, 1.79, 0.12), (2.7, H, 0.6), (3.56, 1.80, 0.07), (3.68, 1.27, 0.03), (5.31, 1.27, 0.03), (L, 0.95)],
        "belt": [(0, 0.80), (0.06, 1.02, 0.05), (1.4, 1.13, 0.3), (3.6, 1.19, 0.3), (3.7, 1.225, 0.02), (5.31, 1.225, 0.03), (L, 0.95)],
        "bottom": [(0, 0.72), (0.08, sill + 0.06, 0.04), (0.4, sill, 0.1), (4.95, sill, 0.1), (5.3, sill + 0.08, 0.05), (L, 0.64)],
        "plan": [(0, 0.97), (0.6, 0.99, 0.2), (1.5, 1.0, 0.3), (5.0, 1.0, 0.3), (L, 0.985)],
        "nose_z": 0.80, "tail_z": 0.88, "nose_a": 0.32, "nose_p": 3.6, "nose_av": 0.10, "nose_pv": 2.4, "tail_a": 0.16, "tail_p": 4.0, "tail_av": 0.08,
        "tumble": 13.0, "crown": 0.03, "sweep": 0.1, "inset_min": 0.03, "r_roof": 0.06, "r_shoulder": 0.03, "tuck": 0.03, "bulge": 0.012,
        "ws0": 1.46, "ws1": 2.03, "rw0": 3.57, "rw1": 3.67, "m_rw": 0.012, "sw0": 1.58, "sw1": 3.50, "pillars": [(2.44, 2.52)], "cabin_end": 3.62,
        "deck": [(3.70, 5.29, "bed")],
        "door_cuts": [1.56, 2.48, 3.46, 3.70], "hood": (0.12, 1.40, 0.78, 0.86),
        "handles": [2.38, 3.32], "handle_mat": "chrome", "exhausts": [0.55], "plate_front_z": 0.60, "plate_rear_z": 0.65,
        "decals": dec,
        "lines": [("rear", [(-0.78, 1.20), (-0.78, 0.74), (0.78, 0.74), (0.78, 1.20)], "line", False)],
        "wheel": {"sidewall": 0.13, "spokes": 6, "spoke_w": (0.08, 0.06), "spoke_t": 0.035, "hub": 0.085, "face": 0.6, "nuts": 6, "grooves": 5, "disc": 0.7},
        "interior": {"rear_gap": 0.8},
    })


def truck_parts(part, S, D, body, bvh):
    L, r, wb = S["length"], S["wheel_radius"], S["wheelbase"]
    hw = S["width"] * 0.5
    y0, y1 = body.y(2.30), body.y(L)
    z0, z1 = 1.14, S["height"]
    mid, ln = (y0 + y1) * 0.5, y0 - y1
    part.absorb(cl.prim_box((hw * 2, ln, z1 - z0), 0.03, 2), "box", cl.place((0, mid, (z0 + z1) * 0.5)))
    part.absorb(cl.prim_box((hw * 2 - 0.08, ln - 0.04, 0.11)), "frame", cl.place((0, mid, z0 - 0.055)))
    # Corner posts and the rear door frame.
    for sx in (-1, 1):
        for y in (y0 - 0.03, y1 + 0.03):
            part.absorb(cl.prim_box((0.07, 0.07, z1 - z0 + 0.01), 0.01), "metal", cl.place((sx * (hw - 0.03), y, (z0 + z1) * 0.5)))
        part.absorb(cl.prim_box((0.07, ln, 0.07), 0.01), "metal", cl.place((sx * (hw - 0.03), mid, z1 - 0.03)))
        part.absorb(cl.prim_box((0.07, ln, 0.06), 0.01), "metal", cl.place((sx * (hw - 0.03), mid, z0 + 0.03)))
        for bx in (0.3, 0.78):
            part.absorb(cl.prim_cyl(0.014, z1 - z0 - 0.2, 8), "metal", cl.place((sx * bx, y1 - 0.02, (z0 + z1) * 0.5), rot_x=pi / 2))
            part.absorb(cl.prim_box((0.05, 0.03, 0.12), 0.006), "metal", cl.place((sx * bx, y1 - 0.025, z0 + 0.9)))
    part.absorb(cl.prim_box((0.02, 0.012, z1 - z0 - 0.12)), "frame", cl.place((0, y1 - 0.006, (z0 + z1) * 0.5)))
    part.absorb(cl.prim_box((hw * 2 - 0.1, 0.012, 0.03)), "frame", cl.place((0, y1 - 0.006, z0 + 0.08)))
    part.absorb(cl.prim_box((hw * 2 - 0.1, 0.012, 0.03)), "frame", cl.place((0, y1 - 0.006, z1 - 0.08)))
    # Chassis rails and cross members.
    ry0 = body.y(1.4)
    for sx in (-1, 1):
        part.absorb(cl.prim_box((0.09, ry0 - y1 - 0.1, 0.24), 0.01), "frame", cl.place((sx * 0.43, (ry0 + y1 + 0.1) * 0.5, 0.86)))
    for k in range(7):
        y = ry0 - 0.5 - k * (ry0 - y1 - 0.8) / 6.0
        part.absorb(cl.prim_box((0.86, 0.08, 0.14)), "frame", cl.place((0, y, 0.88)))
    # Axles.
    for ya in (wb * 0.5, -wb * 0.5):
        part.absorb(cl.prim_cyl(0.075, S["track"] - 0.2, 12), "frame", cl.place((0, ya, r), rot_z=pi / 2))
    part.absorb(cl.prim_sphere(0.21, (1, 1, 1), 14, 8), "frame", cl.place((0, -wb * 0.5, r)))
    part.absorb(cl.prim_cyl(0.045, wb * 0.55, 10), "frame", cl.place((0, -wb * 0.5 + wb * 0.3, r + 0.1), rot_x=radians(4)))
    # Mudguards and flaps over the rear wheels.
    for sx in (-1, 1):
        x = sx * (hw - 0.35)
        part.absorb(cl.prim_box((0.68, 1.16, 0.03), 0.01), "frame", cl.place((x, -wb * 0.5, 2 * r + 0.12)))
        part.absorb(cl.prim_box((0.68, 0.03, 0.2), 0.008), "frame", cl.place((x, -wb * 0.5 + 0.57, 2 * r + 0.03)))
        part.absorb(cl.prim_box((0.66, 0.015, 0.5)), "trim", cl.place((x, -wb * 0.5 - 0.58, 2 * r - 0.13)))
        # Side guard rails between the axles.
        for z in (0.58, 0.82):
            part.absorb(cl.prim_box((0.035, wb - 2.0, 0.09), 0.008), "metal", cl.place((sx * (hw - 0.04), 0.1, z)))
        for y in (0.9, -0.7):
            part.absorb(cl.prim_box((0.04, 0.05, 0.6)), "frame", cl.place((sx * (hw - 0.08), y, 0.82)))
    # Fuel tank and battery box.
    part.absorb(cl.prim_cyl(0.27, 1.0, 20), "metal", cl.place((hw - 0.42, 0.25, 0.74)))
    part.absorb(cl.prim_box((0.5, 0.6, 0.42), 0.02), "frame", cl.place((-(hw - 0.42), 0.4, 0.76)))
    # Rear under-run bar, lamps and plate.
    part.absorb(cl.prim_box((hw * 2 - 0.1, 0.1, 0.13), 0.02), "frame", cl.place((0, y1 + 0.07, 0.62)))
    for sx in (-1, 1):
        part.absorb(cl.prim_box((0.05, 0.08, 0.4)), "frame", cl.place((sx * 0.43, y1 + 0.08, 0.8)))
        part.absorb(cl.prim_box((0.24, 0.035, 0.1), 0.008), "taillight", cl.place((sx * 0.86, y1 + 0.03, 0.80)))
        part.absorb(cl.prim_box((0.1, 0.036, 0.1), 0.008), "indicator", cl.place((sx * 1.03, y1 + 0.03, 0.80)))
        part.absorb(cl.prim_box((0.09, 0.036, 0.1), 0.008), "reverse", cl.place((sx * 0.68, y1 + 0.03, 0.80)))
        part.absorb(cl.prim_box((0.06, 0.02, 0.03), 0.004), "taillight", cl.place((sx * (hw - 0.1), y1 - 0.01, z1 - 0.06)))
    part.absorb(cl.prim_box((0.50, 0.012, 0.11), 0.003), "plate", cl.place((0, y1 + 0.015, 0.82)))
    # Wind deflector on the cab roof.
    part.absorb(cl.prim_box((2.0, 0.95, 0.04), 0.015), "paint", cl.place((0, body.y(1.62), 2.83), rot_x=radians(-32)))
    for sx in (-1, 1):
        part.absorb(cl.prim_box((0.03, 0.62, 0.36), 0.01), "paint", cl.place((sx * 0.985, body.y(1.86), 2.76), rot_x=radians(-32)))


def truck(S):
    wb = S["wheelbase"]
    CL = 2.2
    dec = [
        ("front", rect(0.62, 1.0, 1.06, 1.22), "lamp_chrome", True),
        ("front", rect(0.90, 0.99, 1.075, 1.205), "indicator", True, 1),
        ("front", rect(-0.56, 0.56, 1.10, 1.40), "grille", False),
        ("front", rect(-0.55, 0.55, 1.19, 1.21), "chrome", False, 1),
        ("front", rect(-0.55, 0.55, 1.29, 1.31), "chrome", False, 1),
        ("front", rect(-1.04, 1.04, 0.70, 0.99), "trim", False),
        ("front", rect(0.66, 0.92, 0.80, 0.90), "lamp_chrome", True, 1),
    ]
    lens(dec, "front", 0.69, 1.14, 0.045)
    lens(dec, "front", 0.81, 1.14, 0.045)
    return finish(S, {
        "oh_f": 1.25, "y_nose": wb * 0.5 + 1.25, "body_length": CL, "width": 2.2, "clearance": 0.55,
        "arch_y": [wb * 0.5], "arch_gap": 0.11,
        "top": [(0, 1.0), (0.04, 1.48, 0.04), (0.20, 1.60, 0.06), (0.56, 2.46, 0.12), (1.1, 2.58, 0.4), (2.14, 2.58, 0.04), (CL, 1.5)],
        "belt": [(0, 1.0), (0.04, 1.42, 0.04), (0.3, 1.52, 0.1), (2.14, 1.52, 0.04), (CL, 1.5)],
        "bottom": [(0, 0.85), (0.04, 0.64, 0.03), (2.14, 0.64, 0.03), (CL, 0.8)],
        "plan": [(0, 1.0), (CL, 1.0)],
        "nose_z": 1.0, "tail_z": 1.5, "nose_a": 0.22, "nose_p": 4.0, "nose_av": 0.06, "nose_pv": 2.5, "tail_a": 0.05, "tail_p": 4.0, "tail_av": 0.05,
        "tumble": 6.0, "inset_min": 0.03, "crown": 0.04, "sweep": 0.05, "r_roof": 0.09, "r_shoulder": 0.03, "tuck": 0.02, "bulge": 0.008, "end_len": 0.2,
        "ws0": 0.20, "ws1": 0.55, "m_cowl": 0.03, "m_head": 0.03, "sw0": 0.42, "sw1": 1.45, "cabin_end": 2.15,
        "door_cuts": [0.40, 1.62], "handles": [1.5], "handle_mat": "trim", "exhausts": [], "plate_front_z": 0.84,
        "mirror_d": 0.40,
        "decals": dec, "extras": [truck_parts],
        "wheel": {"sidewall": 0.14, "style": "dish", "spokes": 8, "hub": 0.11, "face": 0.5, "nuts": 8, "grooves": 5, "disc": 0.6},
        "interior": {"rear_seats": False, "floor_z": 1.08, "dash_rise": 0.06, "wheel_r": 0.22, "wheel_tilt": 38, "wheel_drop": 0.40},
    })


DEFS = {"hatchback": hatchback, "coupe": coupe, "supercar": supercar, "sedan_ev": sedan_ev, "pickup": pickup, "truck": truck}
