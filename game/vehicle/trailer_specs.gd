class_name TrailerSpecs
extends RefCounted
## The trailers a lorry can pull. Lengths are in metres from the middle of the trailer, forward negative, and
## heights from the road, as for the vehicles.

const ORDER: Array[String] = ["box", "flatbed", "tanker", "container"]

## What they share: a European three-axle semi-trailer on air springs.
const COMMON := {
	"width": 2.55, "deck": 1.22, "clearance": 0.45, "track": 2.04, "wheel_radius": 0.5, "wheel_width": 0.385, "wheel_inertia": 14.0,
	"pin": Vector3(0.0, 1.15, -5.2), "legs": -2.7, "axles": [1.4, 2.71, 4.02], "axle_rated": 9000.0,
	"travel_up": 0.13, "travel_down": 0.15, "ride_freq": 1.45, "damping_ratio": 0.62, "arb": 170000.0,
	"tyre_mu": 0.80, "tyre_peak_slip_angle_deg": 8.0, "tyre_relax_length": 0.7, "tyre_load_sens": 0.06, "rolling_scale": 0.5,
	"brake_torque": 150000.0, "handbrake_torque": 110000.0, "brake_lag": 0.2, "roll_centre": 0.55,
	"cda": 1.6, "cp_height": 0.4, "cp_forward": -0.4,
}

## mass and com_height: empty, then full. com_z: where the weight sits, empty and full.
const SPECS := {
	"box": {
		"name": "Box trailer", "blurb": "Tall and slab-sided. Mind the wind when it is empty.",
		"length": 13.6, "height": 4.0, "mass": [7600.0, 31500.0], "com_height": [1.45, 1.95], "com_z": [0.55, -0.35], "cda_side": 34.0,
	},
	"flatbed": {
		"name": "Flatbed", "blurb": "Low and steady, for anything that can be tied down.",
		"length": 13.6, "height": 2.75, "mass": [6300.0, 31500.0], "com_height": [1.0, 1.65], "com_z": [0.7, -0.35], "cda_side": 14.0,
	},
	"tanker": {
		"name": "Tanker", "blurb": "Short, heavy and high. Take bends gently.",
		"length": 11.6, "height": 3.65, "mass": [6900.0, 31800.0], "com_height": [1.4, 2.0], "com_z": [0.6, -0.3], "cda_side": 22.0,
		"pin": Vector3(0.0, 1.15, -4.7), "legs": -2.2, "axles": [1.1, 2.41, 3.72],
	},
	"container": {
		"name": "Container trailer", "blurb": "A forty-foot box on a bare frame.",
		"length": 12.4, "height": 4.0, "mass": [8900.0, 32000.0], "com_height": [1.5, 1.95], "com_z": [0.5, -0.35], "cda_side": 31.0,
		"pin": Vector3(0.0, 1.15, -5.0), "legs": -2.5, "axles": [1.2, 2.51, 3.82],
	},
}


static func get_spec(id: String) -> Dictionary:
	var spec: Dictionary = COMMON.duplicate(true)
	spec.merge(SPECS.get(id, SPECS["box"]), true)
	return spec


## The solver's version of a spec, loaded from 0 (empty) to 1 (full).
static func sim_config(spec: Dictionary, cargo: float) -> Dictionary:
	var cfg := spec.duplicate(true)
	var mass := lerpf(spec["mass"][0], spec["mass"][1], cargo)
	# Cargo and trailer each have their own middle, so the heavier part counts for more.
	var part := (mass - float(spec["mass"][0])) / mass
	var full := (float(spec["mass"][1]) - float(spec["mass"][0])) / float(spec["mass"][1])
	var share := part / full if full > 0.0 else 0.0
	var com := Vector3(0.0, lerpf(spec["com_height"][0], spec["com_height"][1], share), lerpf(spec["com_z"][0], spec["com_z"][1], share))
	var list: Array = spec["axles"]
	var middle := 0.0
	for z: float in list:
		middle += z / list.size()
	var on_pin := mass * (middle - com.z) / (middle - (spec["pin"] as Vector3).z)
	cfg["mass"] = mass
	cfg["com"] = com
	cfg["on_pin"] = on_pin
	cfg["bogie"] = middle
	cfg["towed"] = true
	var axles := []
	for z: float in list:
		axles.append({
			"z": z, "track": spec["track"], "radius": spec["wheel_radius"], "width": spec["wheel_width"], "inertia": spec["wheel_inertia"],
			"load": (mass - on_pin) / list.size(), "rated": spec["axle_rated"], "air": true, "group": 0, "freq": spec["ride_freq"],
			"arb": spec["arb"], "steer": 0.0, "drive": 0.0, "brake": 1.0 / list.size(), "handbrake": 1.0 / list.size(), "twin": false,
		})
	cfg["axles"] = axles
	return cfg
