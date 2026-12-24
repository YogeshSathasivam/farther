class_name VehicleSpecs
extends RefCounted
## The six vehicles. Each entry describes the car in real-world units; the
## physics, cameras, force feedback and sound all read from here.

const ORDER: Array[String] = ["hatchback", "coupe", "supercar", "sedan_ev", "pickup", "truck"]

const SPECS: Dictionary = {
	"hatchback": {
		"name": "Hatchback",
		"blurb": "Light, front-wheel drive and forgiving. A good place to start.",
		"mass": 1180.0, "wheelbase": 2.55, "track": 1.50, "com_height": 0.52, "front_weight": 0.61,
		"length": 4.05, "width": 1.74, "height": 1.46, "clearance": 0.15,
		"drive": "FWD", "wheel_radius": 0.305, "wheel_width": 0.20, "wheel_inertia": 1.1,
		"torque_curve": [1000, 110, 2000, 138, 3000, 150, 4200, 156, 5500, 148, 6300, 135, 6800, 118],
		"idle_rpm": 850.0, "redline_rpm": 6800.0, "engine_inertia": 0.14,
		"gears": [3.55, 1.96, 1.32, 1.03, 0.83, 0.69], "final_drive": 4.06, "reverse_ratio": 3.4, "shift_time": 0.28,
		"clutch_capacity": 240.0,
		"brake_torque": 5000.0, "brake_bias_front": 0.68, "handbrake_torque": 2400.0,
		"tyre_mu": 1.03, "tyre_peak_slip_angle_deg": 8.5, "tyre_offroad": 0.1,
		"ride_freq_front": 1.45, "ride_freq_rear": 1.65, "damping_ratio": 0.62, "travel_up": 0.09, "travel_down": 0.10,
		"arb_front": 14000.0, "arb_rear": 9000.0,
		"cda": 0.66, "cda_side": 1.9, "max_steer_deg": 35.0, "steer_ratio": 14.5, "lock_to_lock_deg": 940.0,
		"ffb_ref": 9.0, "power_steering": 0.55,
		"sound": {"cylinders": 4, "roughness": 0.5, "pitch": 1.0},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.36, 1.08, 0.05), "dial_kmh": 240.0, "paint": Color(0.75, 0.08, 0.06),
	},
	"coupe": {
		"name": "Sports coupe",
		"blurb": "Rear-wheel drive and well balanced. Will slide if you ask it to.",
		"mass": 1420.0, "wheelbase": 2.60, "track": 1.56, "com_height": 0.47, "front_weight": 0.53,
		"length": 4.38, "width": 1.84, "height": 1.30, "clearance": 0.12,
		"drive": "RWD", "wheel_radius": 0.335, "wheel_width": 0.26, "wheel_inertia": 1.5,
		"torque_curve": [1000, 200, 1800, 270, 2500, 300, 5000, 300, 6200, 270, 7000, 225, 7200, 200],
		"turbo_gain": 0.3, "turbo_spool_lo": 1500.0, "turbo_spool_hi": 3000.0,
		"idle_rpm": 800.0, "redline_rpm": 7200.0, "engine_inertia": 0.17,
		"gears": [4.11, 2.32, 1.54, 1.18, 1.0, 0.85], "final_drive": 3.15, "reverse_ratio": 3.7, "shift_time": 0.20,
		"clutch_capacity": 640.0, "lsd_rear": 0.45, "lsd_preload": 60.0,
		"brake_torque": 7200.0, "brake_bias_front": 0.63, "handbrake_torque": 3200.0,
		"tyre_mu": 1.16, "tyre_peak_slip_angle_deg": 7.5,
		"ride_freq_front": 1.8, "ride_freq_rear": 2.0, "damping_ratio": 0.68, "travel_up": 0.08, "travel_down": 0.09,
		"arb_front": 22000.0, "arb_rear": 13000.0,
		"cda": 0.62, "cda_side": 1.7, "cla_front": 0.10, "cla_rear": 0.18, "max_steer_deg": 36.0, "steer_ratio": 13.0, "lock_to_lock_deg": 900.0,
		"ffb_ref": 11.0, "power_steering": 0.5,
		"sound": {"cylinders": 6, "roughness": 0.35, "pitch": 1.0},
		"assists": {"abs": 1.0, "tc": 0.7, "esc": 0.7},
		"seat": Vector3(-0.37, 0.98, 0.25), "dial_kmh": 300.0, "paint": Color(0.06, 0.18, 0.42),
	},
	"supercar": {
		"name": "Supercar",
		"blurb": "Mid-engined, all-wheel drive, and very fast. Downforce builds with speed.",
		"mass": 1550.0, "wheelbase": 2.65, "track": 1.66, "com_height": 0.43, "front_weight": 0.42,
		"length": 4.55, "width": 1.96, "height": 1.19, "clearance": 0.105,
		"drive": "AWD", "awd_front_share": 0.32, "centre_lock": 260.0,
		"wheel_radius": 0.345, "wheel_width": 0.30, "wheel_inertia": 1.7,
		"torque_curve": [1500, 330, 3000, 430, 5000, 480, 7000, 470, 8000, 420, 8500, 380],
		"turbo_gain": 0.4, "turbo_spool_lo": 2200.0, "turbo_spool_hi": 3800.0,
		"idle_rpm": 950.0, "redline_rpm": 8500.0, "engine_inertia": 0.13,
		"gears": [3.40, 2.20, 1.60, 1.25, 1.02, 0.85, 0.72], "final_drive": 3.6, "reverse_ratio": 3.2, "shift_time": 0.09,
		"clutch_capacity": 1000.0, "lsd_rear": 0.5, "lsd_front": 0.2, "lsd_preload": 80.0,
		"brake_torque": 9800.0, "brake_bias_front": 0.60, "handbrake_torque": 3600.0,
		"tyre_mu": 1.34, "tyre_peak_slip_angle_deg": 6.5,
		"ride_freq_front": 2.3, "ride_freq_rear": 2.5, "damping_ratio": 0.72, "travel_up": 0.065, "travel_down": 0.075,
		"arb_front": 30000.0, "arb_rear": 20000.0,
		"cda": 0.70, "cda_side": 1.7, "cla_front": 1.1, "cla_rear": 1.7, "max_steer_deg": 33.0, "steer_ratio": 12.0, "lock_to_lock_deg": 820.0,
		"ffb_ref": 13.0, "power_steering": 0.45,
		"sound": {"cylinders": 8, "roughness": 0.3, "pitch": 1.15},
		"assists": {"abs": 1.0, "tc": 0.8, "esc": 0.8},
		"seat": Vector3(-0.38, 0.99, 0.05), "dial_kmh": 400.0, "paint": Color(0.92, 0.42, 0.02),
	},
	"sedan_ev": {
		"name": "Electric sedan",
		"blurb": "Silent, heavy and instantly quick. Slows itself when you lift off.",
		"mass": 2050.0, "wheelbase": 2.92, "track": 1.62, "com_height": 0.42, "front_weight": 0.49,
		"length": 4.85, "width": 1.90, "height": 1.44, "clearance": 0.14,
		"drive": "AWD", "awd_front_share": 0.45, "centre_lock": 400.0, "electric": true,
		"wheel_radius": 0.35, "wheel_width": 0.25, "wheel_inertia": 1.6,
		"torque_curve": [0, 620, 5500, 620, 8000, 426, 12000, 284, 16000, 213],
		"idle_rpm": 0.0, "redline_rpm": 16000.0, "engine_inertia": 0.06, "engine_friction": 4.0, "regen_torque": 110.0,
		"gears": [1.0], "final_drive": 9.0, "shift_time": 0.0,
		"clutch_capacity": 5000.0,
		"brake_torque": 9800.0, "brake_bias_front": 0.60, "handbrake_torque": 4000.0,
		"tyre_mu": 1.1, "tyre_peak_slip_angle_deg": 8.0,
		"ride_freq_front": 1.4, "ride_freq_rear": 1.55, "damping_ratio": 0.66, "travel_up": 0.09, "travel_down": 0.10,
		"arb_front": 20000.0, "arb_rear": 14000.0,
		"cda": 0.55, "cda_side": 2.0, "max_steer_deg": 35.0, "steer_ratio": 14.0, "lock_to_lock_deg": 900.0,
		"ffb_ref": 12.0, "power_steering": 0.6,
		"sound": {"cylinders": 1, "roughness": 0.0, "pitch": 1.0},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.38, 1.10, 0.10), "paint": Color(0.82, 0.84, 0.86),
	},
	"pickup": {
		"name": "4x4 pickup",
		"blurb": "Tall, soft and happy off the road. Low range for the steep bits.",
		"mass": 2250.0, "wheelbase": 3.22, "track": 1.64, "com_height": 0.74, "front_weight": 0.56,
		"length": 5.35, "width": 1.92, "height": 1.84, "clearance": 0.26,
		"drive": "AWD", "awd_front_share": 0.5, "centre_lock": 900.0, "low_range_ratio": 2.7,
		"wheel_radius": 0.40, "wheel_width": 0.27, "wheel_inertia": 2.6,
		"torque_curve": [800, 250, 1400, 330, 1800, 360, 2800, 360, 3600, 320, 4200, 260, 4400, 220],
		"turbo_gain": 0.4, "turbo_spool_lo": 1200.0, "turbo_spool_hi": 2000.0,
		"idle_rpm": 750.0, "redline_rpm": 4400.0, "engine_inertia": 0.28, "engine_friction": 30.0, "engine_friction_per_krpm": 16.0,
		"gears": [4.20, 2.40, 1.50, 1.0, 0.80, 0.65], "final_drive": 3.9, "reverse_ratio": 3.9, "shift_time": 0.32,
		"clutch_capacity": 760.0, "lsd_rear": 0.5, "lsd_preload": 100.0,
		"brake_torque": 11500.0, "brake_bias_front": 0.66, "handbrake_torque": 5000.0,
		"tyre_mu": 0.95, "tyre_peak_slip_angle_deg": 10.0, "tyre_offroad": 0.85, "tyre_relax_length": 0.5,
		"ride_freq_front": 1.25, "ride_freq_rear": 1.4, "damping_ratio": 0.58, "travel_up": 0.12, "travel_down": 0.16,
		"arb_front": 16000.0, "arb_rear": 6000.0,
		"cda": 1.15, "cda_side": 3.4, "cp_height": 0.25, "max_steer_deg": 36.0, "steer_ratio": 17.0, "lock_to_lock_deg": 1150.0,
		"ffb_ref": 14.0, "power_steering": 0.65,
		"sound": {"cylinders": 4, "roughness": 0.8, "pitch": 0.9},
		"assists": {"abs": 1.0, "tc": 0.8, "esc": 0.8},
		"seat": Vector3(-0.40, 1.52, -0.15), "dial_kmh": 220.0, "paint": Color(0.16, 0.24, 0.18),
	},
	"truck": {
		"name": "Box truck",
		"blurb": "Slow, heavy and tall. Brake early and mind the wind.",
		"mass": 5500.0, "wheelbase": 4.20, "track": 1.86, "com_height": 1.18, "front_weight": 0.40,
		"length": 7.2, "width": 2.30, "height": 3.25, "clearance": 0.28,
		"drive": "RWD", "wheel_radius": 0.42, "wheel_width": 0.30, "wheel_inertia": 5.0,
		"torque_curve": [700, 400, 1200, 560, 1500, 600, 2200, 600, 2800, 520, 3200, 420],
		"turbo_gain": 0.15, "turbo_spool_lo": 1000.0, "turbo_spool_hi": 1600.0,
		"idle_rpm": 650.0, "redline_rpm": 3200.0, "engine_inertia": 0.9, "engine_friction": 60.0, "engine_friction_per_krpm": 35.0,
		"gears": [6.0, 3.5, 2.1, 1.4, 1.0, 0.78], "final_drive": 4.9, "reverse_ratio": 5.6, "shift_time": 0.5,
		"clutch_capacity": 1100.0,
		"brake_torque": 27000.0, "brake_bias_front": 0.52, "handbrake_torque": 14000.0,
		"tyre_mu": 0.85, "tyre_peak_slip_angle_deg": 9.5, "tyre_offroad": 0.3, "tyre_relax_length": 0.7, "tyre_load_sens": 0.08,
		"ride_freq_front": 1.5, "ride_freq_rear": 1.7, "damping_ratio": 0.6, "travel_up": 0.10, "travel_down": 0.12,
		"arb_front": 60000.0, "arb_rear": 60000.0,
		"cda": 3.7, "cda_side": 15.0, "cp_height": 0.55, "cp_forward": -0.6, "max_steer_deg": 40.0, "steer_ratio": 20.0, "lock_to_lock_deg": 1500.0,
		"ffb_ref": 20.0, "power_steering": 0.75,
		"sound": {"cylinders": 6, "roughness": 0.9, "pitch": 0.75},
		"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
		"seat": Vector3(-0.52, 2.05, -2.15), "dial_kmh": 140.0, "twin_rear": true, "paint": Color(0.88, 0.88, 0.86),
	},
}


## Colours a vehicle can be painted. The setting drive/paint is an index here, or -1 for the factory colour.
const PAINTS: Array = [
	["White", Color(0.86, 0.86, 0.84)], ["Silver", Color(0.55, 0.57, 0.6)], ["Graphite", Color(0.12, 0.13, 0.14)], ["Black", Color(0.02, 0.02, 0.025)],
	["Red", Color(0.62, 0.03, 0.03)], ["Orange", Color(0.92, 0.36, 0.02)], ["Yellow", Color(0.9, 0.7, 0.04)], ["Green", Color(0.05, 0.25, 0.1)],
	["Teal", Color(0.02, 0.3, 0.32)], ["Blue", Color(0.03, 0.12, 0.45)], ["Sky", Color(0.3, 0.52, 0.75)], ["Plum", Color(0.25, 0.04, 0.2)],
]


## The paint a vehicle should wear: the player's choice for it, or its factory colour.
static func paint_colour(id: String) -> Color:
	# Looked up by name so this file still loads in tools that run without the game's settings.
	var settings: Node = (Engine.get_main_loop() as SceneTree).root.get_node_or_null("Settings")
	var i := int(settings.call("for_vehicle", id, "drive/paint")) if settings != null else -1
	if i >= 0 and i < PAINTS.size():
		return PAINTS[i][1]
	return get_spec(id)["paint"]


static func get_spec(id: String) -> Dictionary:
	var spec: Dictionary = SPECS.get(id, SPECS["hatchback"])
	return spec


## Builds the dictionary the native solver expects.
static func sim_config(spec: Dictionary) -> Dictionary:
	var cfg := spec.duplicate()
	var wb: float = spec["wheelbase"]
	var tr: float = spec["track"]
	var r: float = spec["wheel_radius"]
	var com_z := -wb * 0.5 + wb * (1.0 - float(spec["front_weight"]))
	cfg["com"] = Vector3(0.0, spec["com_height"], com_z)
	cfg["wheel_pos"] = [
		Vector3(-tr * 0.5, r, -wb * 0.5), Vector3(tr * 0.5, r, -wb * 0.5),
		Vector3(-tr * 0.5, r, wb * 0.5), Vector3(tr * 0.5, r, wb * 0.5),
	]
	cfg["torque_curve"] = PackedFloat32Array(spec["torque_curve"])
	cfg["gears"] = PackedFloat32Array(spec["gears"])
	return cfg
