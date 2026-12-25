extends Node
## How fast a drive is there, and whether the land keeps ahead of a car at 250 km/h over country
## that nobody has seen yet: ground, roads and trees must be there long before the car is.
##   godot --headless --path . res://tests/stream_test.tscn [-- --seeds=7,42 --seconds=20]

const SPEED := 250.0 / 3.6

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	Engine.max_fps = 60
	var seconds := Args.number("seconds", 20.0)
	for text: String in (Args.text("seeds") if Args.has("seeds") else "7,42").split(","):
		await _one(int(text), seconds)
	print("streaming test: %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(0 if failures == 0 else 1)


func _one(sd: int, seconds: float) -> void:
	var from := Time.get_ticks_usec()
	var world := World.new()
	world.options = {"seed": sd, "start": 1, "own_place": true, "without": ["traffic"]}
	add_child(world)
	var at := world.get_spawn().origin
	var stood := (Time.get_ticks_usec() - from) / 1e6
	var quiet := 0
	while quiet < 10 and Time.get_ticks_usec() - from < 60e6:
		world.update_focus(at, Vector3.ZERO, 1.0 / 60.0)
		await get_tree().process_frame
		quiet = quiet + 1 if world.jobs.pending_count() == 0 and not world.jobs.busy() else 0
	print("world %d: ground to stand on after %.2f s, everything there after %.2f s" % [sd, stood, (Time.get_ticks_usec() - from) / 1e6])
	# Straight across country, away from the start, by the clock.
	var way := Vector2(1.0, -0.45).normalized()
	var x := at.x + world.origin_x
	var z := at.z + world.origin_z
	var last := Time.get_ticks_usec()
	var gone := 0.0
	var ground := INF
	var trees := INF
	var road := INF
	var longest := 0.0
	var slow := 0
	var frames := 0
	var ground_sum := 0.0
	while gone < seconds:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var dt := (now - last) / 1e6
		last = now
		gone += dt
		if frames > 5:
			longest = maxf(longest, dt)
			slow += int(dt > 0.03)
		frames += 1
		x += way.x * SPEED * dt
		z += way.y * SPEED * dt
		world.update_focus(Vector3(x - world.origin_x, 100.0, z - world.origin_z), Vector3(way.x, 0.0, way.y) * SPEED, dt)
		# How near is the nearest piece of close-by land that is not there yet, or has no plants yet?
		var near := 435.0
		var bare := 435.0
		for b in range(-4, 5):
			for a in range(-4, 5):
				var key := Vector3i(0, int(floor(x / 128.0)) + a, int(floor(z / 128.0)) + b)
				var d := Vector2(maxf(maxf(key.y * 128.0 - x, x - key.y * 128.0 - 128.0), 0.0), maxf(maxf(key.z * 128.0 - z, z - key.z * 128.0 - 128.0), 0.0)).length()
				var c: Dictionary = world.terrain.chunks.get(key, {})
				if c.get("state", 0) != 1:
					near = minf(near, d)
				elif not (c["node"] as Node).has_node("Plants"):
					bare = minf(bare, d)
		ground = minf(ground, near)
		trees = minf(trees, minf(near, bare))
		ground_sum += near
		var cell := Vector2i(int(floor(x / 3000.0)), int(floor(z / 3000.0)))
		for b in range(-2, 3):
			for a in range(-2, 3):
				if world.roads.cells.get(cell + Vector2i(a, b), 0) != 1:
					var lo := Vector2(cell + Vector2i(a, b)) * 3000.0
					road = minf(road, Vector2(maxf(maxf(lo.x - x, x - lo.x - 3000.0), 0.0), maxf(maxf(lo.y - z, z - lo.y - 3000.0), 0.0)).length())
	print("  %.1f km in %.0f s: nearest missing ground %.0f m (usually %.0f), trees %.0f m, roads %s m; longest frame %.0f ms, %d of %d over 30 ms; still waiting %d" % [gone * SPEED / 1000.0, gone, ground, ground_sum / frames, trees, "%.0f" % road if road < INF else "none missing within 6000", longest * 1000.0, slow, frames, world.jobs.pending_count()])
	check(ground > 150.0, "the ground is there at least 150 m ahead")
	check(trees > 100.0, "and its trees 100 m ahead")
	check(road > 1000.0, "and the roads a kilometre ahead")
	world.queue_free()
	for i in 4:
		await get_tree().process_frame
