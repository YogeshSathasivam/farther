extends SceneTree
## Writes the vehicle specifications to a file the Blender model builder reads,
## so the models always match the physics.
##     tools/godot_run.sh 60 --headless -s tools/art/dump_specs.gd


func _initialize() -> void:
	var out := {}
	for id: String in VehicleSpecs.SPECS:
		var spec: Dictionary = VehicleSpecs.SPECS[id]
		var d := {}
		for key: String in ["length", "width", "height", "clearance", "wheelbase", "track", "wheel_radius", "wheel_width", "travel_up", "redline_rpm", "overhang"]:
			d[key] = spec[key]
		var seat: Vector3 = spec["seat"]
		d["seat"] = [seat.x, seat.y, seat.z]
		var points: Array = []
		for q: Vector3 in spec.get("seat_points", []):
			points.append([q.x, q.y, q.z])
		d["seat_points"] = points
		d["axles"] = spec.get("axles", [])
		if spec.has("hitch"):
			d["hitch"] = [spec["hitch"].x, spec["hitch"].y, spec["hitch"].z]
		var look := {}
		for key: String in ["rim", "rim_rear", "sidewall"]:
			if (spec["look"] as Dictionary).has(key):
				look[key] = spec["look"][key]
		d["look"] = look
		d["electric"] = bool(spec.get("electric", false))
		out[id] = d
	var towed := {}
	for id: String in TrailerSpecs.ORDER:
		var spec := TrailerSpecs.get_spec(id)
		var d := {}
		for key: String in ["length", "width", "height", "deck", "axles", "legs", "track", "wheel_radius", "wheel_width"]:
			d[key] = spec[key]
		var pin: Vector3 = spec["pin"]
		d["pin"] = [pin.x, pin.y, pin.z]
		towed[id] = d
	out["trailers"] = towed
	var f := FileAccess.open("res://tools/art/vehicles/specs.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	print("wrote tools/art/vehicles/specs.json")
	quit(0)
