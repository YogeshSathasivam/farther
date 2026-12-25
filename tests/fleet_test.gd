class_name FleetTest
extends Node3D
## Every vehicle and trailer is complete: its models load, its doors open and shut again, its lamps and boards are
## there, its light copy has all its wheels, and the driver sits inside. Costs are printed.
##   godot --headless --fixed-fps 60 --path . res://tests/fleet_test.tscn [-- --vehicle=bus --loud]

const NEEDS: Array[String] = ["name", "make", "model", "kind", "blurb", "category", "seats", "doors", "fuel", "price", "licence"]

var failures := 0
var loud := false


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok or loud:
		print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	loud = Args.has("loud")
	var only := Args.text("vehicle", "")
	for id: String in VehicleSpecs.ORDER:
		if only == "" or only == id:
			await _vehicle(id)
	if only == "":
		for id: String in TrailerSpecs.ORDER:
			_trailer(id)
	print("PASSED" if failures == 0 else "FAILED: %d" % failures)
	get_tree().quit(0 if failures == 0 else 1)


static func triangles(n: Node) -> int:
	var sum := 0
	for c: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		if c.mesh != null and not c.mesh is PrimitiveMesh:
			for s in c.mesh.get_surface_count():
				var a := c.mesh.surface_get_arrays(s)
				var idx: Variant = a[Mesh.ARRAY_INDEX]
				sum += ((idx as PackedInt32Array).size() if idx != null else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return sum


func _vehicle(id: String) -> void:
	var spec := VehicleSpecs.get_spec(id)
	for key in NEEDS:
		check(spec.has(key), "%s: its description has \"%s\"" % [id, key])
	var car := Vehicle.new()
	add_child(car)
	car.setup(id)
	car.freeze = true
	car.set_physics_process(false)
	var visual := VehicleVisual.new()
	visual.is_player = true
	car.add_child(visual)
	visual.setup(car)
	await get_tree().process_frame
	var axles := VehicleSpecs.axles(spec)
	check(car.wheel_count == axles.size() * 2, id + ": two wheels, or pairs of wheels, on every axle")
	var known := []
	for d: Dictionary in spec.get("doors", []):
		known.append(d["name"])
	for n: String in visual.doors.names():
		check(known.has(n), "%s: the door part %s is one of the doors people use" % [id, n])
	if not visual.doors.names().is_empty():
		visual.doors.open_all()
		for i in 150:
			visual.doors.process(1.0 / 60.0)
		for n: String in visual.doors.names():
			check(visual.doors.is_open(n), "%s: the %s door opens" % [id, n])
		visual.doors.open_all(false)
		for i in 150:
			visual.doors.process(1.0 / 60.0)
		check(not visual.doors.any_open(), id + ": the doors shut again")
	if id in ["taxi", "bus", "camper"]:
		check(not visual.doors.names().is_empty(), id + ": it has doors that open")
	if id == "bus":
		for n: String in ["display_front", "display_side", "display_rear"]:
			check(visual.boards.has(n), "bus: it has a " + n)
		visual.set_route("42", "Harbour")
	if id == "taxi":
		check(visual.boards.has("meter"), "taxi: it has a meter")
		visual.set_fare("12.40")
		visual.set_roof_sign(1)
	for lamp: String in ["headlight", "taillight", "brake", "ind_l", "ind_r", "reverse"]:
		check(visual.lamps.has(lamp), "%s: it has lamps called %s" % [id, lamp])
	var seat: Vector3 = spec["seat"]
	var middle := VehicleSpecs.body_middle(spec)
	check(absf(seat.x) < float(spec["width"]) * 0.5 and absf(seat.z - middle) < float(spec["length"]) * 0.5 and seat.y < float(spec["height"]), id + ": the driver sits inside it")
	for d: Dictionary in spec.get("doors", []):
		var step: Vector3 = d["step"]
		check(absf(step.x) > float(spec["width"]) * 0.5, "%s: people stand outside its %s door" % [id, d["name"]])
	var light := VehicleModel.light(id, Color.WHITE)
	var root: Node3D = light["root"]
	add_child(root)
	var full := triangles(visual)
	var far := triangles(root)
	check(far > 300 and far < 30000, "%s: the copy for traffic is light (%d triangles)" % [id, far])
	print("%-10s %7d triangles, %5d in traffic" % [id, full, far])
	root.queue_free()
	car.queue_free()
	await get_tree().process_frame


func _trailer(id: String) -> void:
	var spec := TrailerSpecs.get_spec(id)
	var loads: Array = TrailerVisual.LOADS if id == "flatbed" else [""]
	for load_name: String in loads:
		var look := TrailerVisual.new()
		add_child(look)
		look.dress(id, 1, load_name)
		check(look.parts.has("body") and look.parts.has("legs"), "trailer %s: its model loads, with legs" % id)
		check(look.wheels.size() == (spec["axles"] as Array).size() * 2, "trailer %s: it has all its wheels" % id)
		check(load_name == "" or look.parts.has("load_" + load_name), "trailer %s: it can carry %s" % [id, load_name])
		var light := TrailerVisual.light(id, 1, load_name)
		add_child(light["root"])
		check(int(light["tail"]) >= 0, "trailer %s: the copy for traffic has lamps" % id)
		print("%-10s %7d triangles, %5d in traffic  %s" % [id, triangles(look), triangles(light["root"]), load_name])
		(light["root"] as Node).queue_free()
		look.queue_free()
