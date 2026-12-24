extends Node
## Drives through a tunnel unattended and checks the way is open, the floor is
## whole, and the world knows the car is inside.
##   godot --headless --fixed-fps 30 --path . res://tests/tunnel_test.tscn

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


## The nearest tunnel to the middle of the world: [road data, first sample, last sample].
func _find(gen: WorldGen) -> Array:
	var best: Array = []
	var near := INF
	for cj in range(-8, 9):
		for ci in range(-8, 9):
			for dir in 4:
				if not gen.has_road(ci, cj, dir):
					continue
				var d := gen.get_road(ci, cj, dir)
				for run: Array in Tunnels.runs(d):
					var far := Vector2(ci, cj).length()
					if far < near:
						near = far
						best = [d, run[0], run[1]]
	return best


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": 20261224, "start": 0})
	var world: World = session.world
	world.sync_loading = true
	var v: Vehicle = session.vehicle
	var found := _find(world.gen)
	check(not found.is_empty(), "there is a tunnel in the world")
	if not found.is_empty():
		for way in 2:
			await _through(session, world, v, found, way)
	print("TUNNEL TEST PASSED" if failures == 0 else "TUNNEL TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _through(session: DriveSession, world: World, v: Vehicle, found: Array, way: int) -> void:
	var d: Dictionary = found[0]
	var pts: PackedFloat64Array = d["points"]
	var first: int = int(found[1]) - 14 if way == 0 else int(found[2]) + 14
	var last: int = int(found[2]) + 10 if way == 0 else int(found[1]) - 10
	var step := 1 if way == 0 else -1
	var facing := Vector3(pts[(first + step) * 2] - pts[first * 2], 0.0, pts[(first + step) * 2 + 1] - pts[first * 2 + 1])
	v.place(world.teleport(pts[first * 2], pts[first * 2 + 1], facing))
	world.settle()
	session.driver.active = false
	v.in_handbrake = 0.0
	var falls := world.falls
	var most := 0.0
	var bump := 0.0
	var off := 0.0
	var out := false
	var slowest := 1e9
	check(world.space_at(v.global_position) < 0.05, "in the open before the mouth")
	for i in 70 * Engine.physics_ticks_per_second:
		# Held to the right-hand lane at 72 km/h, so that only the floor and walls are under test.
		var wx := v.global_position.x + world.origin_x
		var wz := v.global_position.z + world.origin_z
		var hit := world.gen.nearest_road(wx, wz, 60.0)
		var t := Vector3(float(hit["tx"]), 0.0, float(hit["tz"]))
		if t.dot(-v.global_basis.z) < 0.0:
			t = -t
		var right := Vector3(-t.z, 0.0, t.x)
		var lane := Vector3(float(hit["x"]) - wx, 0.0, float(hit["z"]) - wz) + right * float(d["half_width"]) * 0.5
		v.linear_velocity = Vector3(0.0, v.linear_velocity.y, 0.0) + t * 20.0 + right * lane.dot(right) * 2.0
		v.angular_velocity.y = v.global_basis.z.cross(-t).y * -4.0 * -1.0
		await get_tree().physics_frame
		slowest = minf(slowest, v.linear_velocity.length())
		var inside := world.space_at(v.global_position)
		most = maxf(most, inside)
		if inside > 0.2:
			bump = maxf(bump, absf(v.linear_velocity.y - t.y))
			off = maxf(off, absf(v.global_position.y - world.gen.height(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)))
		if Vector2(pts[last * 2] - wx, pts[last * 2 + 1] - wz).length() < 14.0:
			out = true
			break
	check(out, "came out at the other end (way %d, %d m)" % [way + 1, (int(found[2]) - int(found[1])) * 6])
	check(most > 0.98, "the world knew the car was inside (%.2f)" % most)
	check(world.space_at(v.global_position) < 0.05, "and in the open again after")
	check(world.falls == falls, "never fell through the floor")
	check(off < 1.6, "stayed on the floor (at most %.2f m above it)" % off)
	check(slowest > 12.0, "nothing stood in the way (slowest %.0f km/h)" % (slowest * 3.6))
