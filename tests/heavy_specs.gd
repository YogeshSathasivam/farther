class_name HeavySpecs
extends RefCounted
## Plain stand-ins for the heavy vehicles, for testing the physics of many axles, trailers, air brakes and big
## diesels. Not in the game's list: the real ones have specs and models of their own.

const DIESEL := {
	"torque_curve": [500, 1300, 900, 2250, 1000, 2500, 1400, 2500, 1600, 2280, 1800, 1950, 2000, 1500, 2150, 900],
	"idle_rpm": 550.0, "redline_rpm": 2050.0, "engine_inertia": 3.2, "engine_friction": 130.0, "engine_friction_per_krpm": 110.0, "engine_brake": 1900.0,
	"gears": [14.94, 11.73, 9.04, 7.09, 5.54, 4.35, 3.44, 2.70, 2.08, 1.63, 1.27, 1.0], "final_drive": 2.7, "reverse_ratio": 13.7,
	"shift_time": 0.45, "start_gear": 3, "clutch_capacity": 5200.0, "clutch_span": 330.0, "shift_band": [1080, 1650, 880, 1080],
	"wheel_radius": 0.5, "wheel_width": 0.315, "wheel_inertia": 14.0, "dual_rear": true, "track": 2.03,
	"handbrake_torque": 60000.0, "brake_lag": 0.18, "brake_bias_front": 0.5,
	"tyre_mu": 0.80, "tyre_peak_slip_angle_deg": 8.0, "tyre_offroad": 0.1, "tyre_relax_length": 0.7, "tyre_load_sens": 0.06, "rolling_scale": 0.55,
	"damping_ratio": 0.62, "travel_up": 0.13, "travel_down": 0.15, "roll_centre": 0.5,
	"max_steer_deg": 48.0, "steer_ratio": 20.0, "steer_feel": 1.0, "lock_to_lock_deg": 1620.0, "ffb_ref": 26.0, "power_steering": 0.82,
	"assists": {"abs": 1.0, "tc": 1.0, "esc": 1.0},
}

const SPECS := {
	"lorry": {
		"name": "Test lorry", "mass": 7700.0, "wheelbase": 3.7, "com_height": 1.05, "front_weight": 0.68,
		"length": 6.0, "width": 2.5, "height": 3.7, "clearance": 0.3, "drive": "RWD", "hitch": Vector3(0.0, 1.15, 1.35),
		"axles": [
			{"z": -1.65, "share": 0.68, "steer": 1.0, "brake": 0.45, "air": true, "rated": 7500.0, "freq": 1.35, "arb": 130000.0},
			{"z": 2.05, "share": 0.32, "drive": 1.0, "brake": 0.55, "handbrake": 1.0, "dual": true, "air": true, "rated": 11500.0, "freq": 1.4, "arb": 190000.0, "lsd": 0.05, "inertia": 26.0, "track": 1.85},
		],
		"brake_torque": 95000.0, "cda": 5.2, "cda_side": 8.0, "cp_height": 0.7,
		"boxes": [[Vector3(0.0, 2.2, -1.75), Vector3(2.45, 2.9, 2.2)], [Vector3(0.0, 0.75, 0.3), Vector3(1.9, 0.5, 5.2)]],
	},
	"bus": {
		"name": "Test bus", "mass": 13500.0, "wheelbase": 6.0, "com_height": 1.25, "front_weight": 0.36,
		"length": 12.0, "width": 2.55, "height": 3.1, "clearance": 0.32, "drive": "RWD",
		"axles": [
			{"z": -3.3, "share": 0.36, "steer": 1.0, "brake": 0.42, "air": true, "rated": 7500.0, "freq": 1.2, "arb": 110000.0},
			{"z": 2.7, "share": 0.64, "drive": 1.0, "brake": 0.58, "handbrake": 1.0, "dual": true, "air": true, "rated": 12000.0, "freq": 1.2, "arb": 150000.0, "inertia": 26.0, "track": 1.85},
		],
		"brake_torque": 90000.0, "cda": 4.6, "cda_side": 28.0, "cp_height": 0.5,
	},
	"rigid8": {
		"name": "Test eight-wheel-drive lorry on four axles", "mass": 29000.0, "wheelbase": 4.95, "com_height": 1.7, "front_weight": 0.4,
		"length": 9.4, "width": 2.5, "height": 3.4, "clearance": 0.35, "drive": "RWD", "centre_lock": 900.0,
		"axles": [
			{"z": -3.2, "share": 0.21, "steer": 1.0, "brake": 0.2, "rated": 8000.0, "air": true, "group": 0, "freq": 1.5, "arb": 150000.0},
			{"z": -1.4, "share": 0.21, "steer": 1.0, "brake": 0.2, "rated": 8000.0, "air": true, "group": 0, "freq": 1.5, "arb": 150000.0},
			{"z": 1.9, "share": 0.29, "drive": 0.5, "brake": 0.3, "handbrake": 0.5, "dual": true, "rated": 10500.0, "air": true, "group": 1, "freq": 1.6, "arb": 200000.0, "track": 1.85},
			{"z": 3.25, "share": 0.29, "drive": 0.5, "brake": 0.3, "handbrake": 0.5, "dual": true, "rated": 10500.0, "air": true, "group": 1, "freq": 1.6, "arb": 200000.0, "track": 1.85},
		],
		"brake_torque": 170000.0, "cda": 6.0, "cda_side": 18.0, "cp_height": 0.5,
	},
}


## Lets the game itself drive one of these, wearing the box truck's body.
static func lend(id: String) -> void:
	var spec: Dictionary = VehicleSpecs.SPECS["truck"].duplicate(true)
	spec.erase("dual_rear")
	spec.merge(get_spec(id), true)
	VehicleSpecs.extra["truck"] = spec


static func get_spec(id: String) -> Dictionary:
	var spec: Dictionary = DIESEL.duplicate(true)
	spec.merge(SPECS[id], true)
	return spec
