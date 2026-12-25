extends Node
## Measures real pavements in a village, a town and a city: how far the ground behind them lies below, what solid things
## stand there, and whether a car on the grass gets back to the street.
##   tools/godot_run.sh 280 --headless --fixed-fps 30 res://tests/probes/kerb_look.tscn -- --start=8 [--vehicle=coupe] [--drives=30]

var world: World


func _ready() -> void:
	_run.call_deferred()


func _hit(p: Vector3, up: float) -> Dictionary:
	return world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * up, p + Vector3.DOWN * 3.0, 1 | 4))


## What stands before the nose: how high, and where it belongs.
func _ahead(car: Vehicle, dir: Vector3) -> String:
	var space := world.get_world_3d().direct_space_state
	var half := float(car.spec["length"]) * 0.5
	var side := dir.cross(Vector3.UP)
	var text := ""
	for x: float in [-0.85, 0.0, 0.85]:
		var top := 0.0
		var path := ""
		for k in 24:
			var from := car.global_position + side * x + Vector3.UP * (0.05 + k * 0.05)
			var q := PhysicsRayQueryParameters3D.create(from, from + dir * (half + 0.3), 1 | 4, [car.get_rid()])
			var hit := space.intersect_ray(q)
			if not hit.is_empty() and absf((hit["normal"] as Vector3).y) < 0.7:
				top = 0.05 + k * 0.05
				path = str((hit["collider"] as Node).get_path()).trim_prefix("/root/").replace("@", "")
		if path != "":
			text += "%.2f high %s; " % [top, path]
	return text


## Why it stands: every point where the body touches something, and what the wheels do. Forward and up are seen from the car.
func _tell(car: Vehicle, dir: Vector3) -> void:
	var state := PhysicsServer3D.body_get_direct_state(car.get_rid())
	var to := car.global_transform.affine_inverse()
	print("      %.1f km/h, turned %.0f degrees, nose %.0f, side %.0f, gear %d, %d wheels down" % [car.speed_kmh(), rad_to_deg((-car.global_transform.basis.z).angle_to(dir)), rad_to_deg(asin(-car.global_transform.basis.z.y)), rad_to_deg(asin(car.global_transform.basis.x.y)), int(car.out[Vehicle.O_GEAR]), car.wheels_on_ground()])
	for i in state.get_contact_count():
		var p := to * state.get_contact_collider_position(i)
		var n := to.basis * state.get_contact_local_normal(i)
		var who := state.get_contact_collider_object(i) as Node
		print("      touches %s at %.2f right, %.2f up, %.2f forward, pushed %.2f right %.2f up %.2f forward" % ["/".join(str(who.get_path()).split("/").slice(-3)) if who != null else "?", p.x, p.y, -p.z, n.x, n.y, -n.z])
	var text := "      wheels"
	for i in car.wheel_count:
		text += " | slip %.2f load %.0f surface %d" % [car.wheel_value(i, Vehicle.W_SLIP_RATIO), car.wheel_value(i, Vehicle.W_LOAD), car.wheel_surface[i]]
	print(text)


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": int(Args.number("seed", 20261224)), "start": int(Args.number("start", 8)), "time": 13.0, "weather": "fair"})
	world = session.world
	Settings.put("people/density", "off")
	var ways := (world.people as People).walkways
	for i in 5400:
		await get_tree().process_frame
		if world.is_ready() and ways.ways.size() > 6 and ways.settled():
			break
	for i in 240:
		await get_tree().process_frame
	var car := session.vehicle
	var me := Vector2(car.global_position.x + world.origin_x, car.global_position.z + world.origin_z)
	var drops: Array[float] = []
	var fronts: Array[float] = []
	var solids := {}
	var spots: Array = []
	var places := 0
	for id: int in ways.ways:
		var w: Walkways.Way = ways.ways[id]
		if w.kind != Walkways.Kind.STREET or w.mid.distance_to(me) > Args.number("far", 240.0):
			continue
		var along := 6.0
		while along < w.length - 6.0:
			var s := Walkways.spot(w, along)
			var here := world.to_local_pos(s[0], s[1], s[2])
			along += 4.0
			if Vector2(s[0], s[2]).distance_to(me) > Args.number("far", 240.0):
				continue
			var right := Vector3(-s[4], 0.0, s[3])
			var out := -right if w.kerb_right else right # away from the street
			places += 1
			# Forward to the street.
			var last := here.y
			for k in 60:
				var h := _hit(here - out * (k * 0.05), 0.6)
				if h.is_empty():
					break
				var y: float = h["position"].y
				if last - y > 0.05:
					fronts.append(last - y)
					break
				last = y
			# Back to the grass.
			var gone := false
			var level := here.y
			var back := 0.0
			var solid := ""
			for k in 90:
				var h := _hit(here + out * (k * 0.05), 1.3)
				if h.is_empty():
					continue
				var y: float = h["position"].y
				var path := str((h["collider"] as Node).get_path())
				if y > level + 0.35:
					solid = path
					break
				if not gone and (path.contains("/Terrain/") or y < level - 0.04):
					gone = true
					back = k * 0.05
				if not gone:
					level = y
				elif k * 0.05 > back + 0.35 and k * 0.05 < back + 0.42:
					drops.append(level - y)
			if solid != "":
				var bits := solid.split("/")
				var name := "/".join(bits.slice(maxi(bits.size() - 3, 0))).replace("@", "")
				for d in "0123456789":
					name = name.replace(d, "")
				solids[name] = int(solids.get(name, 0)) + 1
			elif gone:
				spots.append([here + out * back, -out, level])
	drops.sort()
	fronts.sort()
	var q := func(list: Array[float], f: float) -> float: return list[int((list.size() - 1) * f)] if not list.is_empty() else NAN
	print("%d ways, %d streets among them, %d near" % [ways.ways.size(), ways.ways.values().filter(func(w: Walkways.Way) -> bool: return w.kind == Walkways.Kind.STREET).size(), ways.ways.values().filter(func(w: Walkways.Way) -> bool: return w.kind == Walkways.Kind.STREET and w.mid.distance_to(me) < 240.0).size()])
	print("%d places. Kerb on the street side: middle %.2f, most %.2f. Ground 0.4 m behind the pavement lies lower by: 10%% %.2f, middle %.2f, 90%% %.2f, 98%% %.2f, most %.2f (%d places)" % [places, q.call(fronts, 0.5), q.call(fronts, 1.0), q.call(drops, 0.1), q.call(drops, 0.5), q.call(drops, 0.9), q.call(drops, 0.98), q.call(drops, 1.0), drops.size()])
	print("%d open behind, the rest shut by %s" % [spots.size(), solids])
	seed(5)
	spots.shuffle()
	var ok := 0
	var tried := 0
	var walled := 0
	var long := float(car.spec["length"])
	for s: Array in spots:
		if tried >= int(Args.number("drives", 30)):
			break
		var degrees: float = [90.0, 45.0, 20.0][tried % 3]
		var inn: Vector3 = s[1]
		var dir := inn.rotated(Vector3.UP, deg_to_rad(90.0 - degrees))
		var from: Vector3 = s[0] - dir * (long * 0.5 + 0.5) - inn * (float(car.spec["width"]) * 0.5 * cos(deg_to_rad(degrees)))
		var h := _hit(from, 1.5)
		if h.is_empty():
			continue
		var spot: Vector3 = h["position"]
		# Room for the car itself?
		var box := BoxShape3D.new()
		# As far as the kerb: whatever stands higher than any kerb is a wall, and not what is asked here.
		var run := long + 2.5
		box.size = Vector3(float(car.spec["width"]) + 0.2, 1.4, run)
		var ask := PhysicsShapeQueryParameters3D.new()
		ask.shape = box
		ask.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), Vector3(spot.x, maxf(spot.y, float(s[2])), spot.z) + dir * (run - long) * 0.5 + Vector3.UP * 1.05)
		ask.collision_mask = 1 | 4
		if not world.get_world_3d().direct_space_state.intersect_shape(ask, 1).is_empty():
			walled += 1
			continue
		tried += 1
		session.driver.put(Transform3D(Basis.looking_at(dir, Vector3.UP), spot + Vector3.UP * 0.05))
		for i in 40:
			Controls.script_input = {"steer": 0.0}
			await get_tree().physics_frame
		var over := false
		var time := 0.0
		var goal: Vector3 = s[0]
		var touched := {}
		while time < 12.0 and not over:
			Controls.script_input = {"throttle": 1.0 if car.speed_kmh() < 10.0 else 0.0}
			await get_tree().physics_frame
			time += 1.0 / 120.0
			var least := INF
			for i in car.wheel_count:
				least = minf(least, (car.global_transform * car.wheel_local_position(i) - goal).dot(inn))
			if car.get_contact_count() > 0:
				touched[_ahead(car, dir)] = true
			over = least > 0.6
		ok += int(over)
		print("  %s %2.0f degrees, step %.2f, %4.1f s, at %.0f %.0f%s" % ["over " if over else "STUCK", degrees, float(s[2]) - spot.y, time, spot.x + world.origin_x, spot.z + world.origin_z, ", touched %s" % [touched.keys().slice(-1)] if not touched.is_empty() else ""])
		if not over:
			_tell(car, dir)
	print("%s: %d of %d back on the pavement; %d other places have a wall in the way" % [car.spec_id, ok, tried, walled])
	get_tree().quit()
