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


## Of all that is seen: what only throws a shadow is not counted.
static func triangles(n: Node) -> int:
	var sum := 0
	for c: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		if c.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			sum += tris(c.mesh)
	return sum


static func tris(mesh: Mesh) -> int:
	var sum := 0
	if mesh != null and not mesh is PrimitiveMesh:
		for s in mesh.get_surface_count():
			var a := mesh.surface_get_arrays(s)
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
	_lever(id, spec)
	_moving_parts(id, spec, visual)
	_headlamps(id, visual)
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
	var part: Dictionary = light["parts"][0]
	var body: MeshInstance3D = part["body"]
	var lit := int(part["brake"]) if int(part["brake"]) >= 0 else int(part["tail"])
	VehicleModel.show_brake(light, true)
	check(lit >= 0 and body.get_surface_override_material(lit) == VehicleModel.light_material("brake"), id + ": traffic shows its brakes")
	check(int(part["head"]) >= 0 and int(part["tail"]) >= 0 and (part["indicators"] as Dictionary).size() == 2, id + ": traffic has head and tail lamps and indicators")
	var reach := 0.0 # of what stands out beside the cabin's front half
	for f in body.mesh.get_surface_count():
		for p: Vector3 in body.mesh.surface_get_arrays(f)[Mesh.ARRAY_VERTEX]:
			if p.y > float(spec["height"]) * 0.55 and p.z < middle + 0.6:
				reach = maxf(reach, absf(p.x))
	check(reach > float(spec["width"]) * 0.5 + 0.02, "%s: traffic has mirrors (%.2f m from the middle)" % [id, reach])
	var glow := VehicleModel.glow(light)
	check(tris(glow.mesh) == 8, "%s: its two headlamps and two rear lamps glow from afar" % id)
	var ahead := glow.get_aabb()
	check(absf(ahead.size.z - float(spec["length"])) < 0.9 and absf(ahead.get_center().x) < 0.01, "%s: the glow sits on the lamps (%s)" % [id, ahead])
	glow.free()
	var wheel := tris((((light["wheels"] as Array)[0] as Node3D).get_child(0) as MeshInstance3D).mesh)
	check(wheel > 300 and wheel < 1300, "%s: a wheel in traffic is round but light (%d triangles)" % [id, wheel])
	var shades := root.find_children("*", "MeshInstance3D", true, false).filter(func(c: MeshInstance3D) -> bool: return c.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var alone: bool = shades.size() == (light["parts"] as Array).size() and shades.all(func(c: MeshInstance3D) -> bool: return c.mesh.get_surface_count() == 1 and tris(c.mesh) > 200)
	check(alone, "%s: in traffic one plain piece for each body throws the shadow (%d)" % [id, shades.size()])
	var far := triangles(root)
	check(far > 300 and far < 30000, "%s: the copy for traffic is light (%d triangles)" % [id, far])
	print("%-10s %7d triangles, %5d in traffic, %4d a wheel" % [id, full, far, wheel])
	root.queue_free()
	car.queue_free()
	await get_tree().process_frame


## A gear lever has six places and reverse; a second range uses the same six again, all shorter by the same amount.
func _lever(id: String, spec: Dictionary) -> void:
	var gears: Array = spec["gears"]
	var ranges := int(spec.get("ranges", 1))
	var places := gears.size() / ranges
	check(places <= 6 and places * ranges == gears.size(), "%s: its %d gears fit a lever with six places, in %d ranges" % [id, gears.size(), ranges])
	for i in range(1, gears.size()):
		check(float(gears[i]) < float(gears[i - 1]) * 0.9, "%s: gear %d is clearly longer than the one below" % [id, i + 1])
	if ranges == 2:
		var gap := float(gears[0]) / float(gears[places])
		for i in places:
			check(absf(float(gears[i]) / float(gears[i + places]) / gap - 1.0) < 0.02, "%s: place %d is the same step apart in both ranges" % [id, i + 1])
	if not spec.get("electric", false):
		var kmh := TAU * float(spec["wheel_radius"]) / 60.0 * 3.6 / float(spec["final_drive"])
		var creep := float(spec["idle_rpm"]) * kmh / float(gears[0])
		check(creep < 10.5, "%s: it can pull away in first without slipping its clutch for long (%.1f km/h at idle)" % [id, creep])
		var back := float(spec["redline_rpm"]) * kmh / float(spec["reverse_ratio"])
		check(back < 90.0 and float(spec["reverse_ratio"]) > float(gears[0]) * 0.88, "%s: reverse is as short as first (%.0f km/h at most)" % [id, back])


## What moves takes nothing along that ought to stay, and leaves nothing hanging where it was: a door is a thin slab, its
## doorway is clear behind it, and a steering wheel, a wiper and a wheel each keep to their own size.
func _headlamps(id: String, visual: VehicleVisual) -> void:
	visual.set_lights(true)
	for dark: float in [1.0, 0.0]:
		Headlamps.adapt(1.0 - dark, 0.0, 0.0)
		visual._adapt_lamps()
		for l in visual.headlights:
			check(l.shadow_enabled or l.light_projector == null, id + ": a lamp without a shadow has no picture (Godot would put it anywhere)")
			check(-l.position.z > -VehicleSpecs.body_middle(visual.spec) + float(visual.spec["length"]) * 0.5 - 0.25, id + ": the headlamps are at the front")
		var beam := visual.headlights[0]
		if beam.light_projector == null:
			check(beam.spot_angle + beam.rotation_degrees.x < 1.0, id + ": the dipped beam ends at the horizon")
	check(visual.headlights[0].light_energy < 0.1, id + ": the headlamps are weak by day (%.3f)" % visual.headlights[0].light_energy)
	check(not visual.headlights[1].visible, id + ": full beam is off until asked for")
	visual.set_full_beam(true)
	check(visual.headlights[1].visible, id + ": full beam comes on")
	visual.full_beam = false
	visual.set_lights(false)
	check(visual.headlights.size() == 2, id + ": two lamps, one of them for full beam only")
	check(not visual.headlights[0].visible and not visual.headlights[1].visible, id + ": the headlamps go off")
	Headlamps.strength = 1.0


func _moving_parts(id: String, spec: Dictionary, visual: VehicleVisual) -> void:
	var home := visual.global_transform.affine_inverse()
	var fixed: Array[MeshInstance3D] = []
	for m: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		if m.mesh == null or m.mesh is PrimitiveMesh:
			continue
		if not String(m.name).begins_with("door_"):
			fixed.append(m)
			continue
		var out := 0.0
		var tri := _corners(m, home)
		for p in tri:
			out = maxf(out, absf(p.x))
		var deep := 0.0
		for i in range(0, tri.size(), 3):
			if absf(tri[i].x + tri[i + 1].x + tri[i + 2].x) / 3.0 < out - 0.35:
				deep += (tri[i + 1] - tri[i]).cross(tri[i + 2] - tri[i]).length() * 0.5
		check(deep < 0.004, "%s: %s takes only itself along (%.3f square metres of it lie deep in the cabin)" % [id, m.name, deep])
	if not visual.doors.names().is_empty():
		for d: Dictionary in spec["doors"]:
			if not visual.doors.names().has(d["name"]):
				continue
			var pos: Vector3 = d["pos"]
			var half := float(d.get("width", 0.8)) * 0.3
			var back := 0.08 if d["kind"] == "hinged" else half # the back edge of a rear door follows the wheel arch
			var way := AABB(Vector3(absf(pos.x) - 0.10, pos.y + 0.35, pos.z - half), Vector3(0.20, 0.45, half + back))
			var left := []
			for m in fixed:
				var tri := _corners(m, home)
				for i in range(0, tri.size(), 3):
					if tri[i].x * pos.x < 0.0:
						continue
					var box := AABB(tri[i].abs() * Vector3(1, 1, 0) + Vector3(0, 0, tri[i].z), Vector3.ZERO)
					for k in [1, 2]:
						box = box.expand(Vector3(absf(tri[i + k].x), tri[i + k].y, tri[i + k].z))
					if box.intersects(way) and not left.has(String(m.name)):
						left.append(String(m.name))
			check(left.is_empty(), "%s: nothing is left in the %s doorway %s" % [id, d["name"], left])
	if visual.steering_wheel != null:
		check(_reach(visual.steering_wheel) < 0.30, "%s: the steering wheel turns by itself (it reaches %.2f m)" % [id, _reach(visual.steering_wheel)])
	for w in visual.wipers:
		check(_reach(w) < 1.35, "%s: a wiper moves by itself (it reaches %.2f m)" % [id, _reach(w)])
	var axles := VehicleSpecs.axles(spec)
	for i in visual.wheel_nodes.size():
		var r := float((axles[i / 2] as Dictionary).get("radius", spec["wheel_radius"]))
		var size := Vector2(r, float(spec["wheel_width"]) * (1.7 if (axles[i / 2] as Dictionary).get("dual", false) else 1.0) + 0.12).length()
		check(_reach(visual.wheel_nodes[i]) < size, "%s: wheel %d turns by itself (it reaches %.2f m of %.2f)" % [id, i, _reach(visual.wheel_nodes[i]), size])


## The corners of a mesh's triangles, three by three, as seen from the vehicle.
static func _corners(m: MeshInstance3D, home: Transform3D) -> PackedVector3Array:
	var all := PackedVector3Array()
	var at := home * m.global_transform
	for s in m.mesh.get_surface_count():
		var a := m.mesh.surface_get_arrays(s)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		if a[Mesh.ARRAY_INDEX] == null:
			all.append_array(at * v)
			continue
		v = at * v
		for i: int in a[Mesh.ARRAY_INDEX]:
			all.append(v[i])
	return all


## How far a turning part reaches from the point it turns about.
static func _reach(n: Node3D) -> float:
	var far := 0.0
	for m: MeshInstance3D in ([n] if n is MeshInstance3D else []) + n.find_children("*", "MeshInstance3D", true, false):
		if m.mesh != null:
			for p in _corners(m, n.global_transform.affine_inverse()):
				far = maxf(far, p.length())
	return far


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
		check(int(light["parts"][0]["tail"]) >= 0, "trailer %s: the copy for traffic has lamps" % id)
		print("%-10s %7d triangles, %5d in traffic  %s" % [id, triangles(look), triangles(light["root"]), load_name])
		(light["root"] as Node).queue_free()
		look.queue_free()
