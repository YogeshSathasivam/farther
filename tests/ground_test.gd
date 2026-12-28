extends Node
## Whenever the dark is lifted after the player has been taken somewhere, the ground that is drawn must be the
## finished one: streets cut into it, and the ground, the drawn road and the solid road at the same height. Then
## it goes down a road into a town or city at 250 km/h and looks whether the ground ahead is always finished in time.
##   tools/godot_run.sh 150 --windowed --resolution 1280x720 res://tests/ground_test.tscn -- [--slow] [--short]
## Without a window (--headless) it needs --slowly, or there is no curtain to test.
## With --slow only four threads are left to the game and the picture stands still again and again.

const REACH := 300.0
const ABOVE := 0.03 # the drawn ground may stand this far above a road, metres
const APART := 0.05 # the drawn and the solid road may differ this much

var failures := 0
var main: Node
var slow := false
var _was_dark := true
var _lifts := 0
var _way := "Begin"
var _stop := false
var _frame := 0
var _triangles := {} # of the drawn roads


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100000 # after everything else of the frame, right before it is drawn
	slow = Args.has("slow")
	if slow:
		for i in maxi(OS.get_processor_count() - 4, 0):
			WorkerThreadPool.add_task(func() -> void:
				while not _stop:
					OS.delay_msec(20), true) # else they would fill the few places for unhurried work and nothing would move
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _process(_dt: float) -> void:
	_frame += 1
	if slow and _frame % 7 == 0:
		OS.delay_msec(110)
	if not is_instance_valid(main) or main.session == null or main.session.vehicle == null:
		return
	var s: DriveSession = main.session
	var dark: bool = s.fader._rect.color.a > 0.97 if main.loading == null else main.loading.modulate.a > 0.97
	if _was_dark and not dark:
		_lifts += 1
		_look(s)
	_was_dark = dark


## The height at which the ground is drawn, or NAN where there is none. Places are those of the world.
func _drawn_ground(w: World, x: float, z: float, seen: Dictionary) -> float:
	var top := NAN
	for lod in 8:
		var size := TerrainStreamer.BASE * float(1 << lod)
		var key := Vector3i(lod, floori(x / size), floori(z / size))
		var c: Dictionary = w.terrain.chunks.get(key, {})
		if int(c.get("state", 0)) != 1 or not (c["node"] as Node3D).visible:
			continue
		if not seen.has(key):
			seen[key] = ((c["node"] as MeshInstance3D).mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var v: PackedVector3Array = seen[key]
		var u := (x - float(c["ox"])) / size * 64.0
		var t := (z - float(c["oz"])) / size * 64.0
		var i := clampi(int(u), 0, 63)
		var j := clampi(int(t), 0, 63)
		var a := lerpf(v[j * 65 + i].y, v[j * 65 + i + 1].y, u - i)
		var b := lerpf(v[(j + 1) * 65 + i].y, v[(j + 1) * 65 + i + 1].y, u - i)
		var h := lerpf(a, b, t - j)
		top = h if is_nan(top) else maxf(top, h)
	return top


## How the drawn ground lies to the roads within reach: [worst height above a road, how far away that is,
## the nearest place where it is too high, places looked at, places without a solid road].
func _ground_and_roads(w: World, at: Vector3, reach: float, every: int = 1) -> Array:
	var worst := -INF
	var worst_at := 0.0
	var nearest := INF
	var n := 0
	var bare := 0
	var seen := {}
	for key: Vector3i in w.roads.roads:
		var pts: PackedFloat64Array = w.roads.roads[key]["data"]["points"]
		for i in range(0, pts.size() / 2, every):
			var d := Vector2(pts[i * 2] - at.x, pts[i * 2 + 1] - at.z).length()
			if d > reach:
				continue
			var there := w.gen.surface_at(pts[i * 2], pts[i * 2 + 1])
			if there[10] >= 0.0 or there[7] > 0.0: # in a tunnel, on a bridge
				continue
			var road := _solid_road(w, Vector3(pts[i * 2] - w.origin_x, there[6], pts[i * 2 + 1] - w.origin_z))
			if is_nan(road):
				bare += 1
				continue
			var ground := _drawn_ground(w, pts[i * 2], pts[i * 2 + 1], seen)
			var above := ground - road if not is_nan(ground) else 100.0
			n += 1
			if above > worst:
				worst = above
				worst_at = d
			if above > ABOVE:
				nearest = minf(nearest, d)
	return [worst, worst_at, nearest, n, bare]


## The height of the solid road at a point of the scene, whatever stands or lies over it; NAN without one.
func _solid_road(w: World, p: Vector3) -> float:
	var space := w.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 4.0, p - Vector3.UP * 4.0, 1)
	var past: Array[RID] = []
	for i in 6:
		q.exclude = past
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return NAN
		if (hit["collider"] as Object).has_meta("road"):
			return (hit["position"] as Vector3).y
		past.append(hit["rid"])
	return NAN


func _look(s: DriveSession) -> void:
	if not s.world is World:
		return
	var w: World = s.world
	var at := s.vehicle.global_position + Vector3(w.origin_x, 0.0, w.origin_z)
	var g := _ground_and_roads(w, at, REACH)
	check(float(g[0]) <= ABOVE, "%s: the drawn ground has its streets cut in, at %d places within %d m: highest %+.3f m to the road, %d m away; %d places have no solid road" % [_way, g[3], REACH, g[0], g[1], g[4]])
	check(int(g[3]) > 20 and int(g[4]) <= int(g[3]) / 8, "%s: the roads there are solid" % _way)
	_look_for_others(s, w)
	# Close by, the solid road and the drawn one.
	var apart := 0.0
	var n := 0
	var missing: PackedStringArray = []
	for key: Vector3i in w.roads.roads:
		var pts: PackedFloat64Array = w.roads.roads[key]["data"]["points"]
		for i in pts.size() / 2:
			if Vector2(pts[i * 2] - at.x, pts[i * 2 + 1] - at.z).length() > 40.0:
				continue
			var here := Vector3(pts[i * 2] - w.origin_x, w.gen.surface_at(pts[i * 2], pts[i * 2 + 1])[6], pts[i * 2 + 1] - w.origin_z)
			var road := _solid_road(w, here)
			if is_nan(road):
				continue
			var drawn := _drawn_road(w, here)
			if is_nan(drawn) and missing.size() < 3:
				missing.append("%s, point %d of %d" % [key, i, pts.size() / 2])
			if not is_nan(drawn):
				apart = maxf(apart, absf(road - drawn))
			n += 1
	if n > 0:
		check(missing.is_empty(), "%s: the road round the car is drawn wherever it is solid%s" % [_way, "" if missing.is_empty() else ", but not at " + "; ".join(missing)])
		check(apart <= APART, "%s: round the car the solid and the drawn road are within %.3f m of each other, at %d places" % [_way, apart, n])
	else:
		print("        no road within 40 m")


## Nobody may stand where the vehicle has been put.
func _look_for_others(s: DriveSession, w: World) -> void:
	var half := float(s.vehicle.spec["length"]) * 0.5
	var inside: PackedStringArray = []
	var nearest := INF
	for car: TrafficCar in w.traffic.cars:
		var at := s.vehicle.to_local(car.global_position)
		nearest = minf(nearest, at.length())
		if absf(at.x) < 1.6 and absf(at.y) < 3.0 and absf(at.z) < half + car.length * 0.5 + 0.3:
			inside.append("a car %.1f m away" % at.length())
	for who: Person in w.people.folk.values():
		var p := who.place()
		var at := s.vehicle.to_local(w.to_local_pos(p[0], p[1], p[2]))
		if absf(at.x) < 1.2 and absf(at.y) < 3.0 and absf(at.z) < half + 0.6 and not who.job:
			inside.append("somebody %.1f m away" % at.length())
	check(inside.is_empty(), "%s: nobody in the way%s; the nearest car %.0f m away" % [_way, "" if inside.is_empty() else ", but " + ", ".join(inside), minf(nearest, 9999.0)])


## The height at which the road is drawn at a point in the scene, or NAN where none is.
func _drawn_road(w: World, p: Vector3) -> float:
	var y := NAN
	for node: Node in w.roads.get_children():
		var m := node as MeshInstance3D
		if m == null or m.mesh == null or not m.visible or not m.get_aabb().grow(4.0).has_point(m.to_local(p)):
			continue
		if not _triangles.has(m.mesh):
			_triangles[m.mesh] = m.mesh.generate_triangle_mesh()
		var shape: TriangleMesh = _triangles[m.mesh]
		var hit := shape.intersect_ray(m.to_local(p) + Vector3.UP * 3.0, Vector3.DOWN)
		if not hit.is_empty():
			var there := m.to_global(hit["position"]).y
			if absf(there - p.y) < 3.0 and (is_nan(y) or there > y):
				y = there
	return y


func _settled(s: DriveSession) -> void:
	var from := Time.get_ticks_msec()
	while (s.moving or s.fader.dark()) and Time.get_ticks_msec() - from < 70000:
		await get_tree().process_frame
	print("        %.1f s in the dark" % ((Time.get_ticks_msec() - from) / 1000.0))


func _cities(w: World, most: int) -> PackedVector2Array:
	var out: PackedVector2Array = []
	for r in 30:
		for i in range(-r, r + 1):
			for j in range(-r, r + 1):
				if maxi(absi(i), absi(j)) == r and out.size() < most:
					var place := w.gen.get_place(i, j)
					if int(place.get("type", 0)) == 3: # a city
						out.append(Vector2(place["x"], place["z"]))
	return out


## A road that ends in a settlement of a kind: its points in the direction of the settlement.
func _road_into(w: World, kind: int, longest: float) -> PackedVector2Array:
	var best: PackedVector2Array = []
	for key: Vector3i in w.roads.roads:
		var d: Dictionary = w.roads.roads[key]["data"]
		var pts: PackedFloat64Array = d["points"]
		if d["in_town"] or not (int(d["a_type"]) == kind or int(d["b_type"]) == kind):
			continue
		var line: PackedVector2Array = []
		for i in pts.size() / 2:
			line.append(Vector2(pts[i * 2], pts[i * 2 + 1]))
		if int(d["b_type"]) != kind:
			line.reverse()
		if line.size() > best.size() and line.size() * 6.0 < longest:
			best = line
	return best


func _run() -> void:
	main = load("res://game/main.tscn").instantiate()
	main.heedless = true
	add_child(main)
	while main.menu == null:
		await get_tree().process_frame
	Settings.put_base("world/start", 6) # in a town
	var began := Time.get_ticks_msec()
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	while main.session == null or main.loading != null:
		await get_tree().process_frame
	print("        loading took %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	var s: DriveSession = main.session
	await get_tree().create_timer(1.0).timeout
	if not s.driver.reset_by.is_valid():
		print("ground test: FAILED, there is no curtain: without a window it needs --slowly")
		_stop = true
		get_tree().quit(1)
		return
	_way = "a reset"
	s.driver.reset_by.call()
	await _settled(s)
	_way = "another vehicle"
	s._on_action("next_vehicle")
	await _settled(s)
	_way = "a time trial"
	if s.acts.start_trial():
		await _settled(s)
		s.acts.finish()
	var short := Args.has("short") # for tools/test_all.sh: every kind of jump once
	for i in 1 if short else 4:
		_way = "a jump of 5 km (%d)" % (i + 1)
		var w: World = s.world
		var to := s.vehicle.global_position + Vector3(w.origin_x, 0.0, w.origin_z) + Vector3(5000.0, 0.0, 0.0).rotated(Vector3.UP, i * 1.9)
		s.take(w.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, to), Vector3.FORWARD, 3000.0))
		await _settled(s)
		await get_tree().create_timer(0.5).timeout
	for city: Vector2 in _cities(s.world, 1 if short else 2):
		_way = "a jump to the middle of a city"
		s.take(s.world.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, Vector3(city.x, 0.0, city.y)), Vector3.FORWARD, 3000.0))
		await _settled(s)
		await get_tree().create_timer(3.0).timeout # traffic is about now
		_way = "a reset in a city"
		s.driver.reset_by.call()
		await _settled(s)
	await _fast(s)
	check(_lifts >= (7 if short else 11), "the dark was lifted %d times" % _lifts)
	print("ground test: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	_stop = true
	main.queue_free()
	await get_tree().process_frame
	get_tree().quit(1 if failures > 0 else 0)


## Down the longest road into a town or city at 250 km/h, looking at the ground ahead all the time.
func _fast(s: DriveSession) -> void:
	var w: World = s.world
	var line := _road_into(w, 3, 9000.0)
	if line.size() < 200:
		line = _road_into(w, 2, 9000.0)
	if line.size() < 100:
		check(false, "there is a road into a town to drive down")
		return
	line = line.slice(maxi(line.size() - (200 if Args.has("short") else 420), 0))
	_way = "the start of the fast road"
	var dir := line[1] - line[0]
	s.take(w.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, Vector3(line[0].x, 0.0, line[0].y)), Vector3(dir.x, 0.0, dir.y), 60.0))
	await _settled(s)
	s.vehicle.freeze = true
	var speed := 250.0 / 3.6
	var gone := 0.0
	var i := 0
	var worst := -INF
	var nearest := INF
	var looks := 0
	var last := Time.get_ticks_usec()
	while i < line.size() - 2:
		await get_tree().physics_frame
		var now := Time.get_ticks_usec()
		gone += speed * minf((now - last) / 1e6, 0.25)
		last = now
		while i < line.size() - 2 and gone > line[i].distance_to(line[i + 1]):
			gone -= line[i].distance_to(line[i + 1])
			i += 1
		var along := (line[i + 1] - line[i]).normalized()
		var p := line[i] + along * gone
		s.vehicle.global_transform = Transform3D(Basis.looking_at(Vector3(along.x, 0.0, along.y), Vector3.UP), Vector3(p.x - w.origin_x, w.gen.surface_at(p.x, p.y)[6] + 0.6, p.y - w.origin_z))
		s.vehicle.linear_velocity = Vector3(along.x, 0.0, along.y) * speed
		looks += 1
		if looks % 20 == 0:
			var g := _ground_and_roads(w, Vector3(p.x, 0.0, p.y), REACH, 3)
			worst = maxf(worst, g[0])
			nearest = minf(nearest, g[2])
	check(worst <= ABOVE, "at 250 km/h for %.1f km into a town the drawn ground is finished %d m ahead and around: highest %.3f m to a road%s" % [line.size() * 6.0 / 1000.0, REACH, worst, "" if is_inf(nearest) else ", nearest %d m away" % nearest])
	s.vehicle.freeze = false
