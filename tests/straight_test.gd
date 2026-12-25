extends Node
## Starts in the real world and drives off with nobody steering. The car must sit still where it is
## put, go where it points, and be drawn without judder.
##   tools/godot_run.sh 60 --headless --fixed-fps 60 res://tests/straight_test.tscn -- --start=3 --vehicle=coupe

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _heading(v: Vehicle) -> float:
	return atan2(v.global_transform.basis.z.x, v.global_transform.basis.z.z)


## The nearest place with LONG metres of road ahead that keep their direction and their slope to the side:
## [x, z, facing], or nothing.
func _even_stretch(world: World) -> Array:
	const LONG := 200.0
	var best: Array = []
	var nearest := INF
	for key: Vector3i in world.roads.roads:
		if not world.roads.roads[key].has("data") or float(world.roads.roads[key]["data"]["half_width"]) < 2.7:
			continue
		var c := RoadCursor.new()
		c.roads = world.roads
		c.key = key
		for at in range(10, int(c.length() - LONG) - 10, 20):
			c.idx = 0.0
			c.set_along(at)
			var way := c.tangent()
			var start := c.point()
			var bank := c.bank()
			var rise := c.grade()
			var even := true
			for metres in range(10, int(LONG) + 1, 10):
				c.set_along(at + metres)
				var off := c.point() - start
				var aside := absf(off.x * way.z - off.z * way.x)
				if aside > 1.2 or absf(c.bank() - bank) > 0.004 or absf(bank) > 0.03 or absf(c.grade() - rise) > 0.03 or c.on_bridge():
					even = false
					break
			var away := start.length()
			if even and away < nearest:
				nearest = away
				best = [start.x + world.origin_x, start.z + world.origin_z, way]
	return best


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("empty")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": Args.text("vehicle", "coupe"), "seed": 20261224, "start": int(Args.number("start", 0))})
	session.world.sync_loading = true
	var v := session.vehicle
	var at := v.global_position
	var high := at.y
	var low := at.y
	for i in 240:
		await get_tree().physics_frame
		high = maxf(high, v.global_position.y)
		low = minf(low, v.global_position.y)
	check(high - low < 0.05, "does not drop or bounce when placed (moved %.3f m up and down)" % (high - low))
	check(at.distance_to(v.global_position) < 0.08, "stays where it is put (%.3f m)" % at.distance_to(v.global_position))
	# Leaning into or out of a banked bend turns any car a little, so this part needs an even road.
	var even := _even_stretch(session.world)
	check(not even.is_empty(), "there is a straight, evenly sloped stretch of road near the start")
	if not even.is_empty():
		v.place(session.world.teleport(even[0], even[1], even[2]))
		var put := v.global_position.y
		for i in 120:
			await get_tree().physics_frame
		check(absf(v.global_position.y - put) < 0.1, "is on the ground at once after a jump (fell %.2f m)" % (put - v.global_position.y))
	var from := _heading(v)
	var worst := 0.0
	Controls.script_input = {"throttle": 0.6, "brake": 0.0, "steer": 0.0}
	for i in 540:
		await get_tree().physics_frame
		worst = maxf(worst, absf(rad_to_deg(angle_difference(from, _heading(v)))))
	check(worst < 0.2, "goes where it points with nobody steering (turned %.2f degrees by %.0f km/h)" % [worst, v.speed_kmh()])
	print("STRAIGHT TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
