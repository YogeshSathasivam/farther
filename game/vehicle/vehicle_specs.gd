class_name VehicleSpecs
extends RefCounted
## The vehicles. Each entry describes the car in real-world units; the
## physics, cameras, force feedback and sound all read from here.
##
## Points are in the vehicle's own axes: x to its right, y up from the road, z towards the back, from the middle
## between the first axle and the middle of the others. "overhang" is from the nose to the first axle.
## "seats" counts everyone who can sit, "seat_points" is where passengers' hips go. "doors": where people get in:
## "pos" on the sill, "step" on the ground beside it, "side" -1 left or 1 right. "tank" is litres, or kWh for "electric".
## "axles", for those with more than two or with two tyres a side: see axles() below.

## The camper, bus and lorry below join this list when their models are finished.
const ORDER: Array[String] = ["hatchback", "coupe", "muscle", "supercar", "sedan_ev", "suv", "pickup", "classic", "camper", "taxi", "truck", "bus", "lorry"]

const SPECS: Dictionary = {
	"hatchback": {
		"name": "Tavi Sprint", "make": "Tavi", "model": "Sprint", "kind": "Hot hatch",
		"blurb": "Light, eager front-wheel drive. Tucks its nose in when you lift.",
		"category": "car", "seats": 4, "seat_points": [Vector3(0.36, 0.51, 0.06), Vector3(0.34, 0.54, 0.84), Vector3(-0.34, 0.54, 0.84)],
		"doors": [{"name": "driver", "pos": Vector3(-0.87, 0.29, 0.01), "step": Vector3(-1.42, 0.0, 0.01), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(0.87, 0.29, 0.01), "step": Vector3(1.42, 0.0, 0.01), "side": 1, "kind": "hinged"}, {"name": "rear_left", "pos": Vector3(-0.87, 0.29, 0.91), "step": Vector3(-1.42, 0.0, 0.91), "side": -1, "kind": "hinged"}, {"name": "rear_right", "pos": Vector3(0.87, 0.29, 0.91), "step": Vector3(1.42, 0.0, 0.91), "side": 1, "kind": "hinged"}],
		"fuel": "petrol", "tank": 48.0, "price": 21000, "licence": "car", "overhang": 0.82,
		"mass": 1210.0, "wheelbase": 2.55, "track": 1.50, "com_height": 0.52, "front_weight": 0.61,
		"length": 4.05, "width": 1.74, "height": 1.46, "clearance": 0.15,
		"drive": "FWD", "wheel_radius": 0.305, "wheel_width": 0.20, "wheel_inertia": 1.1,
		"torque_curve": [1000, 150, 1800, 235, 2500, 262, 4500, 262, 5600, 236, 6400, 196, 6800, 165],
		"idle_rpm": 850.0, "redline_rpm": 6800.0, "engine_inertia": 0.12,
		"gears": [3.55, 1.96, 1.32, 1.03, 0.83, 0.69], "final_drive": 4.06, "reverse_ratio": 3.4, "shift_time": 0.18,
		"clutch_capacity": 420.0,
		"brake_torque": 5600.0, "brake_bias_front": 0.68, "handbrake_torque": 2400.0,
		"tyre_mu": 1.08, "tyre_peak_slip_angle_deg": 8.5, "tyre_offroad": 0.1,
		"ride_freq_front": 1.6, "ride_freq_rear": 1.85, "damping_ratio": 0.62, "travel_up": 0.085, "travel_down": 0.10,
		"arb_front": 14000.0, "arb_rear": 15000.0,
		"cda": 0.66, "cda_side": 1.9, "max_steer_deg": 35.0, "steer_ratio": 14.5, "steer_feel": 0.2, "lock_to_lock_deg": 940.0,
		"ffb_ref": 9.0, "power_steering": 0.55,
		"sound": {"layout": "i4", "level": 1.05, "exhaust": 0.9, "intake": 0.8, "mech": 0.4, "pipe": 2.4, "muffle": 0.55, "bright": 0.5, "drive": 0.45, "body": [125.0, 290.0, 680.0], "airbox": 190.0, "roughness": 0.45, "uneven": 0.6, "crackle": 0.15, "cabin": 84.0, "insulation": 0.5},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.36, 1.21, 0.06), "dial_kmh": 240.0, "paint": Color(0.75, 0.08, 0.06), "bonnet_cam": Vector3(0.0, 1.12, -1.12),
		"look": {"rim": "rim_ten", "rim_colour": Color(0.16, 0.165, 0.18), "caliper": Color(0.68, 0.02, 0.015), "sidewall": 0.085, "roof": 1, "finish": 1, "trim": Color(0.03, 0.03, 0.033), "accent": "aluminium", "gauges": "dials", "spoiler": 2},
		"lsd_front": 0.22,
		"lsd_preload": 30.0,
		"roll_centre": 0.08,
		"measured": {"top": 238.0, "t100": 6.9, "brake": 39.8, "lat_g": 0.96}, # from tests/physics_test.gd
	},
	"coupe": {
		"name": "Halden Larkspur", "make": "Halden", "model": "Larkspur", "kind": "Sports coupe",
		"blurb": "Rear-wheel drive and beautifully balanced. Will slide if you ask it to.",
		"category": "car", "seats": 4, "seat_points": [Vector3(0.37, 0.36, 0.27), Vector3(0.33, 0.38, 0.89), Vector3(-0.33, 0.38, 0.89)],
		"doors": [{"name": "driver", "pos": Vector3(-0.92, 0.26, 0.22), "step": Vector3(-1.47, 0.0, 0.22), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(0.92, 0.26, 0.22), "step": Vector3(1.47, 0.0, 0.22), "side": 1, "kind": "hinged"}],
		"fuel": "petrol", "tank": 58.0, "price": 44000, "licence": "car", "overhang": 0.86,
		"mass": 1420.0, "wheelbase": 2.60, "track": 1.56, "com_height": 0.47, "front_weight": 0.53,
		"length": 4.38, "width": 1.84, "height": 1.30, "clearance": 0.12, "rake": 0.17,
		"drive": "RWD", "wheel_radius": 0.335, "wheel_width": 0.26, "wheel_inertia": 1.5,
		"torque_curve": [1000, 200, 1800, 270, 2500, 300, 5000, 300, 6200, 270, 7000, 225, 7200, 200],
		"turbo_gain": 0.3, "turbo_spool_lo": 1500.0, "turbo_spool_hi": 3000.0,
		"idle_rpm": 800.0, "redline_rpm": 7200.0, "engine_inertia": 0.17,
		"gears": [4.11, 2.32, 1.54, 1.18, 1.0, 0.85], "final_drive": 3.15, "reverse_ratio": 4.1, "shift_time": 0.20,
		"clutch_capacity": 640.0, "lsd_rear": 0.4, "lsd_preload": 50.0,
		"brake_torque": 7600.0, "brake_bias_front": 0.63, "handbrake_torque": 3200.0,
		"tyre_mu": 1.18, "tyre_mu_rear": 1.09, "tyre_peak_slip_angle_deg": 7.5,
		"ride_freq_front": 1.8, "ride_freq_rear": 2.0, "damping_ratio": 0.68, "travel_up": 0.08, "travel_down": 0.09,
		"arb_front": 22000.0, "arb_rear": 13000.0,
		"cda": 0.62, "cda_side": 1.7, "cla_front": 0.10, "cla_rear": 0.18, "max_steer_deg": 36.0, "steer_ratio": 13.0, "steer_feel": 0.1, "lock_to_lock_deg": 900.0,
		"ffb_ref": 11.0, "power_steering": 0.5,
		"sound": {"layout": "v6", "level": 1.27, "exhaust": 1.0, "intake": 0.6, "mech": 0.3, "pipe": 2.5, "muffle": 0.42, "bright": 0.6, "drive": 0.55, "body": [105.0, 235.0, 560.0], "airbox": 160.0, "roughness": 0.35, "uneven": 0.8, "crackle": 0.35, "turbo": 0.35, "blowoff": 0.35, "cabin": 78.0, "insulation": 0.5},
		"assists": {"abs": 1.0, "tc": 0.7, "esc": 0.7},
		"seat": Vector3(-0.37, 1.06, 0.27), "dial_kmh": 300.0, "paint": Color(0.06, 0.18, 0.42), "bonnet_cam": Vector3(0.0, 1.10, -0.73),
		"look": {"rim": "rim_fork", "rim_colour": Color(0.2, 0.205, 0.215), "caliper": Color(0.9, 0.62, 0.02), "trim": Color(0.30, 0.13, 0.06), "accent": "aluminium", "gauges": "dials"},
		"show_springs": 0.7, "roll_centre": 0.07,
		"measured": {"top": 284.0, "t100": 5.3, "brake": 35.2, "lat_g": 1.00}, # from tests/physics_test.gd
	},
	"supercar": {
		"name": "Vireo Falcata", "make": "Vireo", "model": "Falcata", "kind": "Supercar",
		"blurb": "Mid-engined, all-wheel drive, and very fast. Downforce builds with speed.",
		"category": "car", "seats": 2, "seat_points": [Vector3(0.38, 0.31, 0.02)],
		"doors": [{"name": "driver", "pos": Vector3(-0.98, 0.24, -0.03), "step": Vector3(-1.53, 0.0, -0.03), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(0.98, 0.24, -0.03), "step": Vector3(1.53, 0.0, -0.03), "side": 1, "kind": "hinged"}],
		"fuel": "petrol", "tank": 74.0, "price": 230000, "licence": "car", "overhang": 0.98,
		"mass": 1550.0, "wheelbase": 2.65, "track": 1.66, "com_height": 0.43, "front_weight": 0.42,
		"length": 4.55, "width": 1.96, "height": 1.19, "clearance": 0.105,
		"drive": "AWD", "awd_front_share": 0.32, "centre_lock": 260.0,
		"wheel_radius": 0.345, "wheel_width": 0.30, "wheel_inertia": 1.7,
		"torque_curve": [1500, 330, 3000, 430, 5000, 480, 7000, 470, 8000, 420, 8500, 380],
		"turbo_gain": 0.4, "turbo_spool_lo": 2200.0, "turbo_spool_hi": 3800.0,
		"idle_rpm": 950.0, "redline_rpm": 8500.0, "engine_inertia": 0.13,
		"gears": [3.40, 2.24, 1.62, 1.25, 0.98, 0.76], "final_drive": 3.6, "reverse_ratio": 3.6, "shift_time": 0.09,
		"clutch_capacity": 1000.0, "lsd_rear": 0.5, "lsd_front": 0.2, "lsd_preload": 80.0,
		"brake_torque": 11000.0, "brake_bias_front": 0.60, "handbrake_torque": 3600.0,
		"tyre_mu": 1.38, "tyre_mu_rear": 1.07, "tyre_peak_slip_angle_deg": 6.5,
		"ride_freq_front": 2.3, "ride_freq_rear": 2.5, "damping_ratio": 0.72, "travel_up": 0.065, "travel_down": 0.075,
		"arb_front": 30000.0, "arb_rear": 20000.0,
		"cda": 0.70, "cda_side": 1.7, "cla_front": 1.1, "cla_rear": 1.7, "max_steer_deg": 33.0, "steer_ratio": 12.0, "steer_feel": 0.0, "lock_to_lock_deg": 820.0,
		"ffb_ref": 13.0, "power_steering": 0.45,
		"sound": {"layout": "v8_flat", "level": 1.07, "exhaust": 1.0, "intake": 0.75, "mech": 0.3, "pipe": 1.7, "muffle": 0.2, "bright": 0.85, "drive": 0.7, "body": [150.0, 380.0, 920.0], "airbox": 230.0, "roughness": 0.3, "uneven": 0.65, "crackle": 0.55, "turbo": 0.3, "blowoff": 0.3, "cabin": 92.0, "insulation": 0.3},
		"assists": {"abs": 1.0, "tc": 0.8, "esc": 0.8},
		"seat": Vector3(-0.38, 0.955, 0.02), "dial_kmh": 400.0, "paint": Color(0.92, 0.42, 0.02), "bonnet_cam": Vector3(0.0, 0.92, -1.20),
		"look": {"rim": "rim_mesh", "rim_colour": Color(0.02, 0.02, 0.022), "caliper": Color(0.9, 0.62, 0.02), "sidewall": 0.08, "roof": 3, "finish": 2, "trim": Color(0.03, 0.03, 0.033), "accent": "carbon", "gauges": "digital"},
		"show_springs": 0.8, "roll_centre": 0.05,
		"measured": {"top": 362.0, "t100": 3.1, "brake": 29.4, "lat_g": 1.13}, # from tests/physics_test.gd
	},
	"sedan_ev": {
		"name": "Ohmara S1", "make": "Ohmara", "model": "S1", "kind": "Electric saloon",
		"blurb": "Silent, heavy and instantly quick. Slows itself when you lift off.",
		"category": "car", "seats": 4, "seat_points": [Vector3(0.38, 0.48, 0.10), Vector3(0.36, 0.50, 1.02), Vector3(-0.36, 0.50, 1.02)],
		"doors": [{"name": "driver", "pos": Vector3(-0.95, 0.28, 0.05), "step": Vector3(-1.50, 0.0, 0.05), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(0.95, 0.28, 0.05), "step": Vector3(1.50, 0.0, 0.05), "side": 1, "kind": "hinged"}, {"name": "rear_left", "pos": Vector3(-0.95, 0.28, 0.95), "step": Vector3(-1.50, 0.0, 0.95), "side": -1, "kind": "hinged"}, {"name": "rear_right", "pos": Vector3(0.95, 0.28, 0.95), "step": Vector3(1.50, 0.0, 0.95), "side": 1, "kind": "hinged"}],
		"fuel": "electric", "tank": 86.0, "price": 64000, "licence": "car", "overhang": 0.86,
		"mass": 2050.0, "wheelbase": 2.92, "track": 1.62, "com_height": 0.42, "front_weight": 0.49,
		"length": 4.85, "width": 1.90, "height": 1.44, "clearance": 0.14,
		"drive": "AWD", "awd_front_share": 0.45, "centre_lock": 400.0, "electric": true,
		"wheel_radius": 0.35, "wheel_width": 0.25, "wheel_inertia": 1.6,
		"torque_curve": [0, 620, 5500, 620, 8000, 426, 12000, 284, 16000, 213],
		"idle_rpm": 0.0, "redline_rpm": 16000.0, "engine_inertia": 0.06, "engine_friction": 4.0, "regen_torque": 110.0,
		"gears": [1.0], "final_drive": 9.0, "shift_time": 0.0,
		"clutch_capacity": 5000.0,
		"brake_torque": 10400.0, "brake_bias_front": 0.60, "handbrake_torque": 4000.0,
		"tyre_mu": 1.12, "tyre_mu_rear": 1.03, "tyre_peak_slip_angle_deg": 8.0,
		"ride_freq_front": 1.4, "ride_freq_rear": 1.55, "damping_ratio": 0.66, "travel_up": 0.09, "travel_down": 0.10,
		"arb_front": 20000.0, "arb_rear": 14000.0,
		"cda": 0.55, "cda_side": 2.0, "max_steer_deg": 35.0, "steer_ratio": 14.0, "steer_feel": 0.35, "lock_to_lock_deg": 900.0,
		"ffb_ref": 12.0, "power_steering": 0.6,
		"sound": {"layout": "electric", "level": 1.5, "mesh": 8.0, "whine": 0.5, "hum": 0.6, "cabin": 70.0, "insulation": 0.75},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.38, 1.18, 0.10), "paint": Color(0.82, 0.84, 0.86), "bonnet_cam": Vector3(0.0, 1.08, -1.32),
		"look": {"rim": "rim_aero", "rim_colour": Color(0.2, 0.205, 0.215), "caliper": Color(0.1, 0.1, 0.11), "sidewall": 0.09, "roof": 1, "finish": 2, "trim": Color(0.55, 0.50, 0.43), "insert_dark": 0.0, "accent": "wood", "gauges": "electric"},
		"show_springs": 0.8, "roll_centre": 0.09,
		"measured": {"top": 234.0, "t100": 3.9, "brake": 38.1, "lat_g": 1.04}, # from tests/physics_test.gd
	},
	"pickup": {
		"name": "Brannock Ridge 4x4", "make": "Brannock", "model": "Ridge 4x4", "kind": "Pickup",
		"blurb": "Tall, soft and happy off the road. Low range for the steep bits.",
		"category": "van", "seats": 2, "seat_points": [Vector3(0.40, 0.80, -0.15)],
		"doors": [{"name": "driver", "pos": Vector3(-0.96, 0.40, -0.20), "step": Vector3(-1.51, 0.0, -0.20), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(0.96, 0.40, -0.20), "step": Vector3(1.51, 0.0, -0.20), "side": 1, "kind": "hinged"}],
		"fuel": "diesel", "tank": 80.0, "price": 42000, "licence": "car", "overhang": 0.93,
		"mass": 2250.0, "wheelbase": 3.22, "track": 1.64, "com_height": 0.74, "front_weight": 0.56,
		"length": 5.35, "width": 1.92, "height": 1.84, "clearance": 0.26,
		"drive": "AWD", "awd_front_share": 0.5, "centre_lock": 900.0, "low_range_ratio": 2.7,
		"wheel_radius": 0.40, "wheel_width": 0.27, "wheel_inertia": 2.6,
		"torque_curve": [800, 250, 1400, 330, 1800, 360, 2800, 360, 3600, 320, 4200, 260, 4400, 220],
		"turbo_gain": 0.4, "turbo_spool_lo": 1200.0, "turbo_spool_hi": 2000.0,
		"idle_rpm": 750.0, "redline_rpm": 4400.0, "engine_inertia": 0.28, "engine_friction": 30.0, "engine_friction_per_krpm": 16.0,
		"gears": [4.20, 2.40, 1.50, 1.0, 0.80, 0.65], "final_drive": 3.9, "reverse_ratio": 3.9, "shift_time": 0.32,
		"clutch_capacity": 760.0, "lsd_rear": 0.5, "lsd_preload": 100.0,
		"brake_torque": 12500.0, "brake_bias_front": 0.66, "handbrake_torque": 5000.0,
		"tyre_mu": 0.98, "tyre_peak_slip_angle_deg": 10.0, "tyre_offroad": 0.85, "tyre_relax_length": 0.5,
		"ride_freq_front": 1.25, "ride_freq_rear": 1.4, "damping_ratio": 0.58, "travel_up": 0.12, "travel_down": 0.16,
		"arb_front": 16000.0, "arb_rear": 6000.0,
		"cda": 1.15, "cda_side": 3.4, "cp_height": 0.25, "max_steer_deg": 36.0, "steer_ratio": 17.0, "steer_feel": 0.6, "lock_to_lock_deg": 1150.0,
		"ffb_ref": 14.0, "power_steering": 0.65,
		"sound": {"layout": "i4", "fuel": "diesel", "level": 1.12, "exhaust": 0.9, "intake": 0.5, "mech": 0.6, "pipe": 3.6, "muffle": 0.6, "bright": 0.3, "drive": 0.4, "body": [88.0, 205.0, 470.0], "airbox": 130.0, "roughness": 0.55, "uneven": 0.35, "clatter": 0.6, "turbo": 0.5, "cabin": 70.0, "insulation": 0.5},
		"assists": {"abs": 1.0, "tc": 0.8, "esc": 0.8},
		"seat": Vector3(-0.40, 1.54, -0.15), "dial_kmh": 220.0, "paint": Color(0.50, 0.38, 0.24), "bonnet_cam": Vector3(0.0, 1.38, -1.27),
		"look": {"rim": "rim_truck6", "rim_colour": Color(0.16, 0.165, 0.18), "sidewall": 0.135, "blocky": 1.0, "grille": 1, "trim": Color(0.13, 0.115, 0.10), "accent": "black", "gauges": "dials"},
		"show_springs": 0.7, "roll_centre": 0.16,
		"measured": {"top": 205.0, "t100": 8.2, "brake": 47.7, "lat_g": 0.80}, # from tests/physics_test.gd
	},
	"truck": {
		"name": "Karrow Hauler 75", "make": "Karrow", "model": "Hauler 75", "kind": "Box truck",
		"blurb": "Slow, heavy and tall. Brake early and mind the wind.",
		"category": "truck", "seats": 2, "seat_points": [Vector3(0.52, 1.21, -2.12)],
		"doors": [{"name": "driver", "pos": Vector3(-1.15, 1.00, -2.17), "step": Vector3(-1.70, 0.0, -2.17), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(1.15, 1.00, -2.17), "step": Vector3(1.70, 0.0, -2.17), "side": 1, "kind": "hinged"}],
		"fuel": "diesel", "tank": 130.0, "price": 72000, "licence": "truck", "overhang": 1.05,
		"mass": 5500.0, "wheelbase": 4.20, "track": 1.86, "com_height": 1.18, "front_weight": 0.40,
		"length": 7.2, "width": 2.30, "height": 3.25, "clearance": 0.28,
		"drive": "RWD", "wheel_radius": 0.42, "wheel_width": 0.30, "wheel_inertia": 5.0,
		"torque_curve": [700, 400, 1200, 560, 1500, 600, 2200, 600, 2800, 520, 3200, 420],
		"turbo_gain": 0.15, "turbo_spool_lo": 1000.0, "turbo_spool_hi": 1600.0,
		"idle_rpm": 650.0, "redline_rpm": 3200.0, "engine_inertia": 0.9, "engine_friction": 60.0, "engine_friction_per_krpm": 35.0,
		"gears": [6.0, 3.5, 2.1, 1.4, 1.0, 0.78], "final_drive": 4.9, "reverse_ratio": 5.6, "shift_time": 0.5,
		"clutch_capacity": 1100.0,
		"brake_torque": 27000.0, "brake_bias_front": 0.52, "handbrake_torque": 14000.0,
		"tyre_mu": 0.88, "tyre_peak_slip_angle_deg": 9.5, "tyre_offroad": 0.3, "tyre_relax_length": 0.7, "tyre_load_sens": 0.08,
		"ride_freq_front": 1.5, "ride_freq_rear": 1.7, "damping_ratio": 0.6, "travel_up": 0.10, "travel_down": 0.12,
		"arb_front": 60000.0, "arb_rear": 60000.0,
		"cda": 3.7, "cda_side": 15.0, "cp_height": 0.55, "cp_forward": -0.6, "max_steer_deg": 40.0, "steer_ratio": 20.0, "steer_feel": 0.85, "lock_to_lock_deg": 1500.0,
		"ffb_ref": 20.0, "power_steering": 0.75,
		"sound": {"layout": "i6", "fuel": "diesel", "level": 1.33, "exhaust": 1.0, "intake": 0.55, "mech": 0.7, "pipe": 4.4, "muffle": 0.55, "bright": 0.25, "drive": 0.4, "body": [70.0, 160.0, 380.0], "airbox": 100.0, "roughness": 0.5, "uneven": 0.4, "clatter": 0.75, "turbo": 0.8, "cabin": 58.0, "insulation": 0.4},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.52, 1.97, -2.12), "dial_kmh": 140.0, "dual_rear": true, "paint": Color(0.88, 0.88, 0.86), "bonnet_cam": Vector3(0.0, 1.79, -3.24), "eye_pitch": -0.13,
		"look": {"rim": "rim_steel", "rim_colour": Color(0.55, 0.55, 0.56), "sidewall": 0.175, "blocky": 0.6, "grille": 1, "finish": 1, "trim": Color(0.07, 0.08, 0.10), "accent": "rubber", "gauges": "truck"},
		"show_springs": 0.9, "roll_centre": 0.25,
		"measured": {"top": 132.0, "t100": 21.2, "brake": 48.7, "lat_g": 0.80}, # from tests/physics_test.gd
	},
	"muscle": {
		"name": "Rourke Thunder 440", "make": "Rourke", "model": "Thunder 440", "kind": "Muscle car",
		"blurb": "A big V8 and not quite enough tyre. Leans, squats and lights up its rears.",
		"category": "car", "seats": 4, "seat_points": [Vector3(0.38, 0.41, 0.30), Vector3(0.34, 0.43, 1.02), Vector3(-0.34, 0.43, 1.02)],
		"doors": [{"name": "driver", "pos": Vector3(-0.96, 0.28, 0.25), "step": Vector3(-1.52, 0.0, 0.25), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(0.96, 0.28, 0.25), "step": Vector3(1.52, 0.0, 0.25), "side": 1, "kind": "hinged"}],
		"fuel": "petrol", "tank": 68.0, "price": 51000, "licence": "car", "overhang": 0.90,
		"mass": 1740.0, "wheelbase": 2.76, "track": 1.62, "com_height": 0.52, "front_weight": 0.55,
		"length": 4.82, "width": 1.93, "height": 1.36, "clearance": 0.14,
		"drive": "RWD", "wheel_radius": 0.35, "wheel_width": 0.275, "wheel_inertia": 1.8,
		"torque_curve": [800, 420, 1600, 520, 2600, 590, 4000, 620, 5200, 585, 6000, 520, 6500, 440],
		"idle_rpm": 680.0, "redline_rpm": 6500.0, "engine_inertia": 0.26, "engine_friction": 30.0, "engine_friction_per_krpm": 13.0,
		"gears": [2.97, 1.98, 1.43, 1.06, 0.82, 0.63], "final_drive": 3.4, "reverse_ratio": 3.2, "shift_time": 0.24,
		"clutch_capacity": 1000.0, "lsd_rear": 0.5, "lsd_preload": 90.0,
		"brake_torque": 9200.0, "brake_bias_front": 0.65, "handbrake_torque": 4200.0,
		"tyre_mu": 1.08, "tyre_mu_rear": 1.16, "tyre_peak_slip_angle_deg": 8.8, "show_springs": 0.2, "roll_centre": 0.1,
		"ride_freq_front": 1.4, "ride_freq_rear": 1.5, "damping_ratio": 0.55, "travel_up": 0.095, "travel_down": 0.11,
		"arb_front": 20000.0, "arb_rear": 9000.0,
		"cda": 0.78, "cda_side": 1.9, "cla_front": 0.02, "cla_rear": 0.08, "max_steer_deg": 37.0, "steer_ratio": 15.5, "steer_feel": 0.3, "lock_to_lock_deg": 980.0,
		"ffb_ref": 12.0, "power_steering": 0.55,
		"sound": {"layout": "v8_cross", "level": 1.55, "exhaust": 1.1, "intake": 0.6, "mech": 0.3, "pipe": 3.3, "muffle": 0.32, "bright": 0.5, "drive": 0.7, "body": [82.0, 175.0, 410.0], "airbox": 120.0, "roughness": 0.55, "uneven": 0.85, "crackle": 0.4, "cabin": 66.0, "insulation": 0.4},
		"assists": {"abs": 1.0, "tc": 0.55, "esc": 0.55},
		"seat": Vector3(-0.38, 1.11, 0.30), "dial_kmh": 280.0, "paint": Color(0.92, 0.66, 0.02), "bonnet_cam": Vector3(0.0, 1.16, -0.78),
		"look": {"rim": "rim_dish", "rim_colour": Color(0.5, 0.51, 0.53), "caliper": Color(0.68, 0.02, 0.015), "sidewall": 0.105, "finish": 1, "stripe": Color(0.012, 0.012, 0.014), "spoiler": 2, "trim": Color(0.03, 0.03, 0.033), "accent": "aluminium", "gauges": "classic"},
		"measured": {"top": 295.0, "t100": 5.4, "brake": 37.7, "lat_g": 0.92}, # from tests/physics_test.gd
	},
	"suv": {
		"name": "Brannock Highfell", "make": "Brannock", "model": "Highfell", "kind": "Performance SUV",
		"blurb": "Tall, plush and quicker than it has any right to be. At home on gravel too.",
		"category": "car", "seats": 4, "seat_points": [Vector3(0.41, 0.68, 0.02), Vector3(0.38, 0.72, 0.94), Vector3(-0.38, 0.72, 0.94)],
		"doors": [{"name": "driver", "pos": Vector3(-0.99, 0.35, -0.03), "step": Vector3(-1.54, 0.0, -0.03), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(0.99, 0.35, -0.03), "step": Vector3(1.54, 0.0, -0.03), "side": 1, "kind": "hinged"}, {"name": "rear_left", "pos": Vector3(-0.99, 0.35, 0.87), "step": Vector3(-1.54, 0.0, 0.87), "side": -1, "kind": "hinged"}, {"name": "rear_right", "pos": Vector3(0.99, 0.35, 0.87), "step": Vector3(1.54, 0.0, 0.87), "side": 1, "kind": "hinged"}],
		"fuel": "petrol", "tank": 82.0, "price": 69000, "licence": "car", "overhang": 0.88,
		"mass": 2140.0, "wheelbase": 2.94, "track": 1.68, "com_height": 0.66, "front_weight": 0.53,
		"length": 4.88, "width": 1.98, "height": 1.70, "clearance": 0.21,
		"drive": "AWD", "awd_front_share": 0.42, "centre_lock": 500.0,
		"wheel_radius": 0.385, "wheel_width": 0.275, "wheel_inertia": 2.3,
		"torque_curve": [1000, 260, 1600, 370, 2200, 385, 4800, 385, 5800, 345, 6500, 290],
		"turbo_gain": 0.35, "turbo_spool_lo": 1300.0, "turbo_spool_hi": 2400.0,
		"idle_rpm": 720.0, "redline_rpm": 6500.0, "engine_inertia": 0.2, "engine_friction": 24.0,
		"gears": [4.50, 2.76, 1.84, 1.31, 0.95, 0.68], "final_drive": 3.3, "reverse_ratio": 4.4, "shift_time": 0.18,
		"clutch_capacity": 1000.0, "lsd_rear": 0.3, "lsd_preload": 60.0,
		"brake_torque": 12500.0, "brake_bias_front": 0.62, "handbrake_torque": 4800.0,
		"tyre_mu": 1.06, "tyre_peak_slip_angle_deg": 8.5, "tyre_offroad": 0.4, "tyre_relax_length": 0.42, "roll_centre": 0.17,
		"ride_freq_front": 1.4, "ride_freq_rear": 1.55, "damping_ratio": 0.68, "travel_up": 0.11, "travel_down": 0.13,
		"arb_front": 30000.0, "arb_rear": 22000.0,
		"cda": 0.93, "cda_side": 2.9, "cp_height": 0.18, "max_steer_deg": 36.0, "steer_ratio": 15.0, "steer_feel": 0.45, "lock_to_lock_deg": 960.0,
		"ffb_ref": 13.0, "power_steering": 0.62,
		"sound": {"layout": "i6", "level": 0.6, "exhaust": 0.85, "intake": 0.6, "mech": 0.35, "pipe": 3.0, "muffle": 0.68, "bright": 0.45, "drive": 0.35, "body": [98.0, 215.0, 500.0], "airbox": 140.0, "roughness": 0.25, "uneven": 0.5, "crackle": 0.08, "turbo": 0.3, "blowoff": 0.2, "cabin": 64.0, "insulation": 0.72},
		"assists": {"abs": 1.0, "tc": 0.9, "esc": 0.95},
		"seat": Vector3(-0.41, 1.41, 0.02), "dial_kmh": 280.0, "paint": Color(0.03, 0.17, 0.07), "bonnet_cam": Vector3(0.0, 1.29, -1.19),
		"look": {"rim": "rim_split", "rim_colour": Color(0.55, 0.56, 0.58), "sidewall": 0.11, "blocky": 0.3, "trim": Color(0.36, 0.19, 0.09), "accent": "wood", "gauges": "dials"},
		"measured": {"top": 265.0, "t100": 5.5, "brake": 41.8, "lat_g": 0.93}, # from tests/physics_test.gd
	},
	"classic": {
		"name": "Aldry Linnet", "make": "Aldry", "model": "Linnet", "kind": "Small classic",
		"blurb": "Sixty years old and still smiling. Weighs nothing, leans a lot, and has no helpers at all.",
		"category": "car", "seats": 4, "seat_points": [Vector3(0.29, 0.455, 0.02), Vector3(0.225, 0.455, 0.64), Vector3(-0.225, 0.455, 0.64)],
		"doors": [{"name": "driver", "pos": Vector3(-0.71, 0.27, 0.0), "step": Vector3(-1.26, 0.0, 0.0), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(0.71, 0.27, 0.0), "step": Vector3(1.26, 0.0, 0.0), "side": 1, "kind": "hinged"}],
		"fuel": "petrol", "tank": 32.0, "price": 9500, "licence": "car", "overhang": 0.62,
		"mass": 735.0, "wheelbase": 2.08, "track": 1.22, "com_height": 0.50, "front_weight": 0.54,
		"length": 3.32, "width": 1.44, "height": 1.36, "clearance": 0.165, "rake": 0.08,
		"drive": "RWD", "wheel_radius": 0.268, "wheel_width": 0.150, "wheel_inertia": 0.6,
		"torque_curve": [900, 58, 1600, 76, 2600, 88, 3600, 87, 4800, 78, 5600, 66, 6200, 52],
		"idle_rpm": 850.0, "redline_rpm": 6000.0, "engine_inertia": 0.09, "engine_friction": 9.0, "engine_friction_per_krpm": 4.0,
		"gears": [3.75, 2.20, 1.42, 1.0], "final_drive": 4.11, "reverse_ratio": 3.75, "shift_time": 0.30,
		"clutch_capacity": 150.0,
		"brake_torque": 2700.0, "brake_bias_front": 0.66, "handbrake_torque": 1300.0,
		"tyre_mu": 0.82, "tyre_mu_rear": 1.17, "tyre_peak_slip_angle_deg": 8.5, "tyre_offroad": 0.2, "tyre_relax_length": 0.35,
		"ride_freq_front": 1.35, "ride_freq_rear": 1.5, "damping_ratio": 0.50, "travel_up": 0.085, "travel_down": 0.11,
		"arb_front": 6500.0, "arb_rear": 300.0,
		"cda": 0.68, "cda_side": 1.6, "cp_height": 0.1, "max_steer_deg": 38.0, "steer_ratio": 16.0, "steer_feel": 0.2, "lock_to_lock_deg": 1060.0,
		"ffb_ref": 5.5, "power_steering": 0.0,
		"sound": {"layout": "i4", "level": 1.15, "exhaust": 1.0, "intake": 0.7, "mech": 0.75, "pipe": 1.9, "muffle": 0.50, "bright": 0.35, "drive": 0.35, "body": [150.0, 330.0, 760.0], "airbox": 240.0, "roughness": 0.65, "uneven": 0.55, "crackle": 0.25, "cabin": 104.0, "insulation": 0.15},
		"assists": {"abs": 0.0, "tc": 0.0, "esc": 0.0},
		"seat": Vector3(-0.29, 1.11, 0.02), "dial_kmh": 160.0, "paint": Color(0.30, 0.58, 0.60), "bonnet_cam": Vector3(0.0, 1.07, -0.95),
		"look": {"rim": "rim_hubcap", "rim_colour": Color(0.82, 0.81, 0.76), "caliper": Color(0.1, 0.1, 0.11), "sidewall": 0.100, "roof": 2, "finish": 1, "trim": Color(0.52, 0.10, 0.07), "insert_dark": 0.0, "accent": "paint", "gauges": "vintage", "spoiler": 1},
		"roll_centre": 0.12,
		"measured": {"top": 146.0, "t100": 12.5, "brake": 49.2, "lat_g": 0.76}, # from tests/physics_test.gd
	},
	"camper": {
		"name": "Norrin Meander", "make": "Norrin", "model": "Meander", "kind": "Camper van",
		"blurb": "A bed, a kettle and a wide view. In no hurry, and it will tell you so in a side wind.",
		"category": "van", "seats": 4, "seat_points": [Vector3(0.47, 1.03, -0.74), Vector3(-0.62, 1.03, -0.03), Vector3(-0.20, 1.03, -0.03)],
		"doors": [{"name": "driver", "pos": Vector3(-1.02, 0.42, -1.30), "step": Vector3(-1.60, 0.0, -1.30), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(1.02, 0.42, -1.30), "step": Vector3(1.60, 0.0, -1.30), "side": 1, "kind": "hinged"},
			{"name": "side", "pos": Vector3(1.02, 0.36, 0.02), "step": Vector3(1.65, 0.0, 0.02), "side": 1, "kind": "slide"}],
		"fuel": "diesel", "tank": 90.0, "price": 68000, "licence": "car", "overhang": 0.95,
		"mass": 3150.0, "wheelbase": 3.65, "track": 1.77, "com_height": 0.92, "front_weight": 0.55,
		"length": 5.99, "width": 2.05, "height": 2.66, "clearance": 0.19,
		"boxes": [[Vector3(0.0, 0.76, 0.22), Vector3(1.99, 0.92, 5.85)], [Vector3(0.0, 1.88, 0.72), Vector3(1.86, 1.46, 4.70)]],
		"drive": "FWD", "wheel_radius": 0.345, "wheel_width": 0.225, "wheel_inertia": 2.1,
		"torque_curve": [800, 190, 1200, 280, 1500, 312, 2500, 312, 3300, 270, 3900, 220, 4300, 170],
		"turbo_gain": 0.15, "turbo_spool_lo": 1100.0, "turbo_spool_hi": 1800.0,
		"idle_rpm": 780.0, "redline_rpm": 4200.0, "engine_inertia": 0.26, "engine_friction": 28.0, "engine_friction_per_krpm": 15.0,
		"gears": [3.90, 2.12, 1.36, 0.97, 0.75, 0.62], "final_drive": 4.56, "reverse_ratio": 3.7, "shift_time": 0.34,
		"clutch_capacity": 620.0, "lsd_front": 0.22, "lsd_preload": 40.0,
		"brake_torque": 13500.0, "brake_bias_front": 0.62, "handbrake_torque": 6000.0,
		"tyre_mu": 0.94, "tyre_peak_slip_angle_deg": 9.5, "tyre_offroad": 0.2, "tyre_relax_length": 0.55,
		"ride_freq_front": 1.3, "ride_freq_rear": 1.45, "damping_ratio": 0.55, "travel_up": 0.10, "travel_down": 0.12,
		"arb_front": 36000.0, "arb_rear": 26000.0,
		"cda": 1.95, "cda_side": 9.5, "cp_height": 0.45, "cp_forward": 0.15, "max_steer_deg": 38.0, "steer_ratio": 17.5, "steer_feel": 0.7, "lock_to_lock_deg": 1240.0,
		"ffb_ref": 14.0, "power_steering": 0.7,
		"sound": {"layout": "i4", "fuel": "diesel", "level": 1.10, "exhaust": 0.85, "intake": 0.5, "mech": 0.7, "pipe": 3.8, "muffle": 0.65, "bright": 0.25, "drive": 0.35, "body": [82.0, 190.0, 440.0], "airbox": 120.0, "roughness": 0.5, "uneven": 0.35, "clatter": 0.65, "turbo": 0.45, "cabin": 62.0, "insulation": 0.4},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.47, 1.76, -0.74), "glow": 0.30, "dial_kmh": 180.0, "paint": Color(0.80, 0.79, 0.75), "bonnet_cam": Vector3(0.0, 1.62, -1.95), "eye_pitch": -0.19,
		"look": {"rim": "rim_van", "rim_colour": Color(0.50, 0.51, 0.53), "sidewall": 0.130, "blocky": 0.3, "finish": 1, "stripe": Color(0.16, 0.27, 0.27), "trim": Color(0.34, 0.31, 0.27), "accent": "rubber", "gauges": "dials", "spoiler": 1},
		"show_springs": 1.5, "roll_centre": 0.18,
		"measured": {"top": 146.0, "t100": 17.7, "brake": 45.7, "lat_g": 0.85}, # from tests/physics_test.gd
	},
	"taxi": {
		"name": "Corden Citizen", "make": "Corden", "model": "Citizen", "kind": "Taxi",
		"blurb": "Tall doors, a flat floor and a tight turning circle. Knows every street, and so will you.",
		"category": "taxi", "seats": 5, "seat_points": [Vector3(0.38, 0.66, 0.04), Vector3(0.42, 0.69, 1.02), Vector3(-0.42, 0.69, 1.02), Vector3(0.0, 0.69, 1.02)],
		"doors": [{"name": "driver", "pos": Vector3(-0.92, 0.30, 0.0), "step": Vector3(-1.47, 0.0, 0.0), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(0.92, 0.30, 0.0), "step": Vector3(1.47, 0.0, 0.0), "side": 1, "kind": "hinged"},
			{"name": "rear_left", "pos": Vector3(-0.92, 0.30, 0.84), "step": Vector3(-1.52, 0.0, 0.86), "side": -1, "kind": "hinged"}, {"name": "rear_right", "pos": Vector3(0.92, 0.30, 0.84), "step": Vector3(1.52, 0.0, 0.86), "side": 1, "kind": "hinged"}],
		"fuel": "petrol", "tank": 45.0, "price": 36000, "licence": "taxi", "overhang": 0.86,
		"mass": 1640.0, "wheelbase": 2.82, "track": 1.58, "com_height": 0.60, "front_weight": 0.57,
		"length": 4.49, "width": 1.84, "height": 1.70, "clearance": 0.165,
		"drive": "FWD", "wheel_radius": 0.328, "wheel_width": 0.215, "wheel_inertia": 1.3,
		"torque_curve": [0, 215, 1000, 240, 2000, 262, 3500, 262, 4800, 235, 5600, 196, 6000, 170],
		"idle_rpm": 900.0, "redline_rpm": 5900.0, "engine_inertia": 0.14,
		"gears": [3.60, 2.10, 1.40, 1.03, 0.80, 0.65], "final_drive": 4.0, "reverse_ratio": 3.4, "shift_time": 0.16,
		"clutch_capacity": 460.0, "lsd_front": 0.22, "lsd_preload": 30.0,
		"brake_torque": 7600.0, "brake_bias_front": 0.65, "handbrake_torque": 3200.0,
		"tyre_mu": 1.0, "tyre_peak_slip_angle_deg": 8.5, "tyre_offroad": 0.15,
		"ride_freq_front": 1.3, "ride_freq_rear": 1.45, "damping_ratio": 0.62, "travel_up": 0.095, "travel_down": 0.11,
		"arb_front": 19000.0, "arb_rear": 13000.0,
		"cda": 0.74, "cda_side": 2.5, "cp_height": 0.12, "max_steer_deg": 41.0, "steer_ratio": 14.5, "steer_feel": 0.35, "lock_to_lock_deg": 1070.0,
		"ffb_ref": 9.5, "power_steering": 0.65,
		"sound": {"layout": "i4", "level": 0.80, "exhaust": 0.7, "intake": 0.5, "mech": 0.4, "pipe": 2.9, "muffle": 0.75, "bright": 0.35, "drive": 0.3, "body": [110.0, 250.0, 590.0], "airbox": 160.0, "roughness": 0.35, "uneven": 0.4, "cabin": 74.0, "insulation": 0.68},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.38, 1.38, 0.04), "dial_kmh": 200.0, "paint": Color(0.93, 0.60, 0.03), "bonnet_cam": Vector3(0.0, 1.24, -1.10),
		"look": {"rim": "rim_cover", "rim_colour": Color(0.52, 0.53, 0.55), "sidewall": 0.110, "roof": 0, "finish": 1, "stripe": Color(0.012, 0.012, 0.014), "trim": Color(0.05, 0.055, 0.07), "accent": "black", "gauges": "dials", "stripe_finish": 4, "spoiler": 1},
		"show_springs": 0.2, "roll_centre": 0.12,
		"measured": {"top": 210.0, "t100": 9.0, "brake": 43.1, "lat_g": 0.92}, # from tests/physics_test.gd
	},
	"bus": {
		"name": "Marlo Kerbside 12", "make": "Marlo", "model": "Kerbside 12", "kind": "City bus",
		"blurb": "Twelve metres, two doors and ninety people who are all standing up. Be gentle.",
		"category": "bus", "seats": 34, "seat_points": [Vector3(-0.97, 0.8, -1.72), Vector3(-0.53, 0.8, -1.72), Vector3(0.97, 0.8, -1.72), Vector3(0.53, 0.8, -1.72), Vector3(-0.97, 0.8, -0.97), Vector3(-0.53, 0.8, -0.97), Vector3(0.97, 0.8, -0.97), Vector3(0.53, 0.8, -0.97), Vector3(-0.97, 0.8, -0.22), Vector3(-0.53, 0.8, -0.22), Vector3(0.97, 0.8, -0.22), Vector3(0.53, 0.8, -0.22), Vector3(-0.97, 1.16, 2.28), Vector3(-0.53, 1.16, 2.28), Vector3(0.97, 1.16, 2.28), Vector3(0.53, 1.16, 2.28), Vector3(-0.97, 1.32, 3.05), Vector3(-0.53, 1.32, 3.05), Vector3(0.97, 1.32, 3.05), Vector3(0.53, 1.32, 3.05), Vector3(-0.97, 1.16, 3.83), Vector3(-0.53, 1.16, 3.83), Vector3(0.97, 1.16, 3.83), Vector3(0.53, 1.16, 3.83), Vector3(-0.97, 1.16, 4.55), Vector3(-0.53, 1.16, 4.55), Vector3(0.97, 1.16, 4.55), Vector3(0.53, 1.16, 4.55), Vector3(-0.96, 1.16, 5.23), Vector3(-0.48, 1.16, 5.23), Vector3(0, 1.16, 5.23), Vector3(0.48, 1.16, 5.23), Vector3(0.96, 1.16, 5.23)],
		"doors": [{"name": "front", "pos": Vector3(1.27, 0.34, -4.35), "step": Vector3(1.95, 0.0, -4.35), "side": 1, "kind": "plug", "width": 1.20}, {"name": "middle", "pos": Vector3(1.27, 0.34, 0.95), "step": Vector3(1.95, 0.0, 0.95), "side": 1, "kind": "plug", "width": 1.25}],
		"fuel": "diesel", "tank": 280.0, "price": 285000, "licence": "bus", "overhang": 2.72,
		"mass": 11600.0, "mass_full": 18000.0, "wheelbase": 5.90, "track": 2.10, "com_height": 1.12, "front_weight": 0.38,
		"axles": [{"z": -2.95, "share": 0.38, "track": 2.10, "steer": 1.0, "brake": 0.46, "rated": 6800.0, "air": true}, {"z": 2.95, "share": 0.62, "track": 1.84, "drive": 1.0, "brake": 0.54, "handbrake": 1.0, "rated": 11200.0, "air": true, "dual": true}],
		"length": 12.0, "width": 2.55, "height": 3.10, "clearance": 0.24,
		"boxes": [[Vector3(0.0, 1.70, 0.33), Vector3(2.50, 2.70, 11.90)]],
		"drive": "RWD", "wheel_radius": 0.478, "wheel_width": 0.285, "wheel_inertia": 11.0,
		"torque_curve": [600, 620, 900, 930, 1100, 1080, 1600, 1080, 1900, 960, 2200, 800, 2450, 480],
		"turbo_gain": 0.15, "turbo_spool_lo": 800.0, "turbo_spool_hi": 1250.0,
		"idle_rpm": 600.0, "redline_rpm": 2400.0, "engine_inertia": 1.7, "engine_friction": 90.0, "engine_friction_per_krpm": 70.0,
		"gears": [3.43, 2.01, 1.42, 1.0, 0.83, 0.59], "final_drive": 6.2, "reverse_ratio": 4.84, "shift_time": 0.45, "automatic": true,
		"clutch_capacity": 2400.0, "clutch_span": 400.0, "air_brakes": true, "brake_lag": 0.15, "engine_brake": 900.0,
		"brake_torque": 66000.0, "brake_bias_front": 0.46, "handbrake_torque": 34000.0,
		"tyre_mu": 0.84, "tyre_peak_slip_angle_deg": 8.5, "tyre_offroad": 0.1, "tyre_relax_length": 0.9, "tyre_load_sens": 0.07,
		"ride_freq_front": 1.2, "ride_freq_rear": 1.3, "damping_ratio": 0.62, "travel_up": 0.10, "travel_down": 0.11,
		"arb_front": 150000.0, "arb_rear": 190000.0,
		"cda": 4.7, "cda_side": 28.0, "cp_height": 0.35, "cp_forward": 0.1, "max_steer_deg": 48.0, "steer_ratio": 20.0, "steer_feel": 1.0, "lock_to_lock_deg": 1460.0,
		"ffb_ref": 26.0, "power_steering": 0.85,
		"sound": {"layout": "i6", "fuel": "diesel", "level": 1.20, "exhaust": 0.8, "intake": 0.5, "mech": 0.75, "pipe": 3.4, "muffle": 0.68, "bright": 0.2, "drive": 0.35, "body": [58.0, 138.0, 330.0], "airbox": 84.0, "roughness": 0.4, "uneven": 0.3, "clatter": 0.55, "turbo": 0.7, "cabin": 44.0, "insulation": 0.55, "air": 0.8, "beeper": 1100.0},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.72, 2.02, -4.32), "glow": 0.10, "dial_kmh": 120.0, "paint": Color(0.66, 0.07, 0.06), "bonnet_cam": Vector3(0.0, 1.95, -5.76), "eye_pitch": -0.21, "cabin_lights": [Vector3(0.0, 2.35, -1.2), Vector3(0.0, 2.35, 3.0)],
		"look": {"rim": "rim_hgv_front", "rim_rear": "rim_hgv_rear", "rim_colour": Color(0.55, 0.56, 0.57), "sidewall": 0.205, "blocky": 0.15, "finish": 1, "stripe": Color(0.80, 0.78, 0.73), "roof": 0, "trim": Color(0.05, 0.13, 0.22), "accent": "rubber", "gauges": "heavy"},
		"show_springs": 0.9, "roll_centre": 0.40,
		"measured": {"top": 118.0, "t100": 32.9, "brake": 48.5, "lat_g": 0.79}, # from tests/physics_test.gd
	},
	"lorry": {
		"name": "Karrow Farhaul 510", "make": "Karrow", "model": "Farhaul 510", "kind": "Lorry",
		"blurb": "Twelve gears, three axles and a bed behind the seats. Brings a trailer, or simply the horizon.",
		"category": "truck", "seats": 2, "seat_points": [Vector3(0.62, 1.96, -2.08)],
		"doors": [{"name": "driver", "pos": Vector3(-1.25, 1.42, -2.10), "step": Vector3(-1.85, 0.0, -2.20), "side": -1, "kind": "hinged"}, {"name": "passenger", "pos": Vector3(1.25, 1.42, -2.10), "step": Vector3(1.85, 0.0, -2.20), "side": 1, "kind": "hinged"}],
		"hitch": Vector3(0.0, 1.16, 1.50), "hitch_load": 14500.0,
		"fuel": "diesel", "tank": 780.0, "price": 128000, "licence": "lorry", "overhang": 1.38,
		"mass": 8900.0, "wheelbase": 3.90, "track": 2.06, "com_height": 1.05, "front_weight": 0.60,
		"axles": [{"z": -1.95, "share": 0.60, "track": 2.06, "steer": 1.0, "brake": 0.44, "rated": 7500.0}, {"z": 1.27, "share": 0.20, "track": 1.84, "drive": 0.5, "brake": 0.28, "handbrake": 0.5, "rated": 9500.0, "air": true, "group": 1, "dual": true}, {"z": 2.63, "share": 0.20, "track": 1.84, "drive": 0.5, "brake": 0.28, "handbrake": 0.5, "rated": 9500.0, "air": true, "group": 1, "dual": true}],
		"length": 6.80, "width": 2.50, "height": 3.92, "clearance": 0.28,
		"boxes": [[Vector3(0.0, 2.05, -2.22), Vector3(2.46, 2.90, 2.20)], [Vector3(0.0, 0.72, 0.95), Vector3(2.30, 0.46, 4.90)], [Vector3(0.0, 0.47, -3.18), Vector3(2.40, 0.32, 0.24)]],
		"drive": "RWD", "wheel_radius": 0.515, "wheel_width": 0.305, "wheel_inertia": 14.0,
		"torque_curve": [550, 1150, 800, 1800, 1000, 2170, 1400, 2170, 1700, 1830, 1900, 1520, 2100, 900],
		"turbo_gain": 0.18, "turbo_spool_lo": 700.0, "turbo_spool_hi": 1050.0,
		"idle_rpm": 550.0, "redline_rpm": 2100.0, "engine_inertia": 3.2, "engine_friction": 160.0, "engine_friction_per_krpm": 110.0,
		"gears": [14.94, 11.73, 9.04, 7.09, 5.54, 4.35, 3.44, 2.70, 2.08, 1.63, 1.27, 1.0], "ranges": 2, "final_drive": 2.85, "reverse_ratio": 13.2, "shift_time": 0.42, "automatic": true,
		"clutch_capacity": 5200.0, "clutch_span": 330.0, "shift_band": [1080, 1650, 880, 1080], "start_gear": 3, "engine_brake": 1900.0, "air_brakes": true, "brake_lag": 0.18, "lsd_rear": 0.1,
		"brake_torque": 58000.0, "brake_bias_front": 0.46, "handbrake_torque": 32000.0,
		"tyre_mu": 0.84, "tyre_peak_slip_angle_deg": 8.5, "tyre_offroad": 0.3, "tyre_relax_length": 0.9, "tyre_load_sens": 0.07,
		"ride_freq_front": 1.35, "ride_freq_rear": 1.55, "damping_ratio": 0.62, "travel_up": 0.11, "travel_down": 0.12,
		"arb_front": 120000.0, "arb_rear": 140000.0,
		"cda": 5.4, "cda_side": 15.0, "cp_height": 0.55, "cp_forward": 0.7, "max_steer_deg": 46.0, "steer_ratio": 18.0, "steer_feel": 1.0, "lock_to_lock_deg": 1440.0,
		"ffb_ref": 28.0, "power_steering": 0.85,
		"sound": {"layout": "i6", "fuel": "diesel", "level": 1.50, "exhaust": 1.05, "intake": 0.65, "mech": 0.8, "pipe": 4.8, "muffle": 0.5, "bright": 0.2, "drive": 0.45, "body": [48.0, 118.0, 290.0], "airbox": 72.0, "roughness": 0.45, "uneven": 0.35, "clatter": 0.65, "turbo": 1.0, "cabin": 48.0, "insulation": 0.6, "air": 1.0, "beeper": 1250.0},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.62, 2.72, -2.08), "glow": 0.30, "dial_kmh": 120.0, "paint": Color(0.03, 0.12, 0.30), "bonnet_cam": Vector3(0.0, 2.45, -3.22), "nose_cam": 0.22, "eye_pitch": -0.25,
		"look": {"rim": "rim_hgv_front", "rim_rear": "rim_hgv_rear", "rim_colour": Color(0.66, 0.67, 0.68), "sidewall": 0.230, "blocky": 0.5, "grille": 1, "finish": 0, "stripe": Color(0.70, 0.71, 0.72), "trim": Color(0.11, 0.10, 0.095), "accent": "wood", "gauges": "heavy"},
		"show_springs": 0.9, "roll_centre": 0.45,
		"measured": {"top": 141.0, "t100": 18.6, "brake": 51.2, "lat_g": 0.82}, # from tests/physics_test.gd
	},
}


## The less common vehicles on the road: what a new one should be, for a throw of 0..1, or "" to choose among the
## ordinary ones. heavy: this one is to be a lorry. Buses and taxis belong in towns.
static func traffic_pick(throw: float, heavy: bool, town: bool) -> String:
	var shares: Array = [["bus", 0.30 if town else 0.06], ["lorry", 0.10 if town else 0.50]] if heavy else [["taxi", 0.12 if town else 0.02], ["camper", 0.015 if town else 0.04], ["classic", 0.03]]
	for s: Array in shares:
		if throw < float(s[1]):
			return s[0] if ORDER.has(s[0]) else ""
		throw -= float(s[1])
	return ""


## The colour one of them wears in traffic: working vehicles keep their own, or None (alpha 0) to choose any.
static func traffic_colour(id: String, throw: float) -> Color:
	match id:
		"taxi": return SPECS[id]["paint"]
		"bus": return [SPECS[id]["paint"], Color(0.05, 0.20, 0.42), Color(0.06, 0.26, 0.17), Color(0.78, 0.76, 0.70)][int(throw * 3.99)]
		"camper": return [SPECS[id]["paint"], Color(0.42, 0.44, 0.45), Color(0.24, 0.32, 0.30), Color(0.60, 0.55, 0.46)][int(throw * 3.99)]
		"classic": return [SPECS[id]["paint"], Color(0.42, 0.55, 0.50), Color(0.50, 0.06, 0.05), Color(0.70, 0.66, 0.54), Color(0.10, 0.20, 0.32)][int(throw * 4.99)]
	return Color(0, 0, 0, 0)


## The paint a vehicle should wear: the player's choice for it, or its factory colour.
static func paint_colour(id: String) -> Color:
	return VehicleOptions.colour(id, "drive/paint", VehicleOptions.PAINTS, get_spec(id)["paint"])


## The facts menus show about a vehicle. Bars are 0..1; "class" is a letter and "rating" a number up to 999.
static func card(id: String) -> Dictionary:
	var s := get_spec(id)
	var curve: Array = s["torque_curve"]
	var gain := 1.0 + float(s.get("turbo_gain", 0.0))
	var kw := 0.0
	var nm := 0.0
	for i in range(0, curve.size(), 2):
		nm = maxf(nm, float(curve[i + 1]) * gain)
		kw = maxf(kw, float(curve[i]) * TAU / 60.0 * float(curve[i + 1]) * gain / 1000.0)
	var measured: Dictionary = s.get("measured", {})
	var top := float(measured.get("top", 200.0))
	var t100 := float(measured.get("t100", 8.0))
	var brake := float(measured.get("brake", 40.0))
	var grip := float(measured.get("lat_g", 0.9))
	var speed_bar := clampf((top - 90.0) / 260.0, 0.05, 1.0)
	var accel_bar := clampf(1.0 - (t100 - 2.6) / 14.0, 0.05, 1.0)
	var brake_bar := clampf(1.0 - (brake - 28.0) / 32.0, 0.05, 1.0)
	var grip_bar := clampf((grip - 0.55) / 0.75, 0.05, 1.0)
	var rating := int(clampf(100.0 + 899.0 * (speed_bar * 0.3 + accel_bar * 0.3 + brake_bar * 0.15 + grip_bar * 0.25), 100.0, 999.0))
	var letter := "S" if rating >= 850 else ("A" if rating >= 680 else ("B" if rating >= 520 else ("C" if rating >= 360 else "D")))
	return {
		"id": id, "make": s["make"], "model": s["model"], "kind": s["kind"], "blurb": s["blurb"],
		"hp": int(round(kw * 1.341)), "kw": int(round(kw)), "nm": int(round(nm)), "kg": int(s["mass"]),
		"drive": s["drive"], "gears": 1 if s.get("electric", false) else (s["gears"] as Array).size(), "electric": s.get("electric", false),
		"top_kmh": int(top), "t100": t100, "brake_m": brake, "lat_g": grip,
		"speed": speed_bar, "accel": accel_bar, "braking": brake_bar, "handling": grip_bar, "offroad": clampf(float(s.get("tyre_offroad", 0.0)) + 0.08, 0.0, 1.0),
		"rating": rating, "class": letter,
	}


## Specs only tests use, by id. They come before the real ones.
static var extra := {}


## How far the middle of the body lies behind the vehicle's own middle, which is halfway between its axles.
static func body_middle(spec: Dictionary) -> float:
	return (float(spec["length"]) - float(spec["wheelbase"])) * 0.5 - float(spec.get("overhang", (float(spec["length"]) - float(spec["wheelbase"])) * 0.5))


static func get_spec(id: String) -> Dictionary:
	var spec: Dictionary = extra[id] if extra.has(id) else SPECS.get(id, SPECS["hatchback"])
	return spec


## The axles from the front, each with everything filled in. A car needs none of this in its spec: its two come
## from "wheelbase", "track", "drive" and so on. Anything longer lists them in "axles", with these keys:
##   z: metres behind the middle of the body (forward is negative). share: of the weight it carries, all adding to 1.
##   steer: 1 if it steers (each finds its own angle for the turn), 0 fixed; less than 1 steers less.
##   drive, brake, handbrake: shares of the engine's pull and of the brakes, each adding to 1.
##   air: air springs that pump themselves level. rated: kg it is built for (with air), for springs and tyres.
##   group: axles with the same number share their load. dual: two tyres a side.
##   track, radius, width, freq (springs, Hz), arb, lsd, grip, inertia: as for the whole vehicle if left out.
static func axles(spec: Dictionary) -> Array:
	var list: Array = []
	var mass := float(spec["mass"])
	var bias := float(spec.get("brake_bias_front", 0.64))
	if not spec.has("axles"):
		var front := float(spec["front_weight"])
		var drive: String = spec.get("drive", "FWD")
		var pull := 1.0 if drive == "FWD" else (0.0 if drive == "RWD" else float(spec.get("awd_front_share", 0.4)))
		var half := float(spec["wheelbase"]) * 0.5
		list = [
			{"z": -half, "share": front, "steer": 1.0, "drive": pull, "brake": bias, "handbrake": 0.0},
			{"z": half, "share": 1.0 - front, "steer": 0.0, "drive": 1.0 - pull, "brake": 1.0 - bias, "handbrake": 1.0, "dual": spec.get("dual_rear", false)},
		]
	else:
		list = (spec["axles"] as Array).duplicate(true)
	for i in list.size():
		var a: Dictionary = list[i]
		var end := "front" if i == 0 else "rear"
		var share := float(a.get("share", 1.0 / list.size()))
		a["load"] = mass * share
		for key: Array in [["steer", 0.0], ["drive", 0.0], ["brake", share], ["handbrake", 0.0], ["dual", false], ["air", false],
				["group", i], ["rated", a["load"]], ["track", spec["track"]], ["radius", spec["wheel_radius"]], ["width", spec["wheel_width"]],
				["inertia", spec["wheel_inertia"]], ["freq", spec.get("ride_freq_" + end, 1.5 if i == 0 else 1.7)],
				["arb", spec.get("arb_" + end, 12000.0 if i == 0 else 8000.0)], ["lsd", spec.get("lsd_" + end, 0.0)],
				["grip", 1.0 if i == 0 else spec.get("tyre_mu_rear", 1.0)]]:
			if not a.has(key[0]):
				a[key[0]] = key[1]
	return list


## Builds the dictionary the native solver expects. "shift_band" is [up gently, up flat out, down gently, down flat
## out] in rpm; "start_gear", "clutch_span", "engine_brake", "brake_lag", "speed_limit_kmh" and "rolling_scale" are
## for the heavy ones and may be left out. "ranges": 2 says that the gears are one lever's six positions in a low and
## then a high range; without it there is one range, and never more than six gears.
static func sim_config(spec: Dictionary) -> Dictionary:
	var cfg := spec.duplicate()
	var wb: float = spec["wheelbase"]
	var com_z := -wb * 0.5 + wb * (1.0 - float(spec["front_weight"]))
	cfg["axles"] = axles(spec)
	if spec.has("axles"):
		# The weight sits where the axles' loads balance.
		com_z = 0.0
		for a: Dictionary in cfg["axles"]:
			com_z += float(a["z"]) * float(a["load"]) / float(spec["mass"])
	cfg["com"] = Vector3(0.0, spec["com_height"], com_z)
	cfg["torque_curve"] = PackedFloat32Array(spec["torque_curve"])
	cfg["gears"] = PackedFloat32Array(spec["gears"])
	if spec.has("shift_band"):
		cfg["shift_band"] = PackedFloat32Array(spec["shift_band"])
	return cfg
