extends SceneTree
## Writes the vehicle specifications to a file the Blender model builder reads,
## so the models always match the physics.
##     tools/godot_run.sh 60 --headless -s tools/art/dump_specs.gd


func _initialize() -> void:
	var out := {}
	for id: String in VehicleSpecs.ORDER:
		var spec: Dictionary = VehicleSpecs.SPECS[id]
		var d := {}
		for key: String in ["length", "width", "height", "clearance", "wheelbase", "track", "wheel_radius", "wheel_width", "travel_up", "redline_rpm"]:
			d[key] = spec[key]
		var seat: Vector3 = spec["seat"]
		d["seat"] = [seat.x, seat.y, seat.z]
		d["electric"] = bool(spec.get("electric", false))
		out[id] = d
	var f := FileAccess.open("res://tools/art/vehicles/specs.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	print("wrote tools/art/vehicles/specs.json")
	quit(0)
