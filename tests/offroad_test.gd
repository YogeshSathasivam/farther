extends Node
## Off the road by accident, and back by oneself: at place after place the vehicle drives along, runs off to one side
## and stops there, or stands beside the road from the start, and somebody with nothing but the keys tries to get back: gas and steering towards the road, backwards
## for a moment when it does not move. It must never be stuck for good.
##   godot --headless --fixed-fps 30 --path . res://tests/offroad_test.tscn -- [--vehicle=hatchback,truck] [--places=12] [--start=7] [--from=0] [--at=1621,1570: stands there, facing all ways in turn] [--verbose]

const GIVE_UP := 60.0
const STARTS := [Vector2(0, 0), Vector2(6000, 3000), Vector2(-7000, 5000), Vector2(12000, -9000), Vector2(-15000, -4000), Vector2(27000, 19000), Vector2(3000, -17000), Vector2(-3000, 15000)]

var session: DriveSession
var world: World
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _run() -> void:
	Traffic.apply_preset("empty")
	var tick := 1.0 / Engine.physics_ticks_per_second
	var stuck := 0
	var boxed := 0
	var runs := 0
	for id in Args.text("vehicle", "hatchback").replace("+", ",").split(","):
		if session != null:
			session.queue_free()
			await get_tree().process_frame
			await get_tree().process_frame
		session = DriveSession.new()
		get_tree().root.add_child(session)
		session.start({"scene": "world", "vehicle": id, "seed": int(Args.number("seed", 20261224)), "start": 7})
		world = session.world
		world.sync_loading = true
		await _frames(60)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(Args.number("dice", 5))
		var times: Array[float] = []
		var from := int(Args.number("from", 0))
		for n in from + int(Args.number("places", 12)):
			var near := STARTS[n % STARTS.size()] as Vector2 + Vector2(rng.randf_range(-2500, 2500), rng.randf_range(-2500, 2500))
			var side := 1.0 if rng.randf() < 0.5 else -1.0
			var pace := rng.randf_range(8.0, 19.0)
			var turn := rng.randf_range(0.35, 1.0)
			if n < from:
				continue
			var gen: WorldGen = world.gen
			var hit := gen.nearest_road(near.x, near.y, 2500.0)
			if not hit.get("found", false):
				continue
			var way := Vector2(float(hit["tx"]), float(hit["tz"])).normalized()
			var lane := Vector2(-way.y, way.x) * RoadCursor.side * 1.8
			var spot := {"x": float(hit["x"]) + lane.x, "z": float(hit["z"]) + lane.y, "facing": Vector3(way.x, 0.0, way.y), "lift": 0.4, "road": true}
			var beside := n % 2 == 1 or Args.has("at") # stands beside the road from the start, facing anywhere
			if beside:
				var out := Vector2(-way.y, way.x) * side * (float(hit["half_width"]) + lerpf(4.0, 14.0, (pace - 8.0) / 11.0))
				var a := (turn - 0.35) / 0.65 * TAU
				spot["x"] = float(hit["x"]) + out.x
				spot["z"] = float(hit["z"]) + out.y
				spot["facing"] = Vector3(cos(a), 0.0, sin(a))
				spot["road"] = false
				if Args.has("at"):
					var at := Args.text("at").split(",")
					spot["x"] = float(at[0])
					spot["z"] = float(at[1])
					a = n * TAU / 8.0
					spot["facing"] = Vector3(cos(a), 0.0, sin(a))
			await session.take(func() -> Dictionary: return spot)
			var v := session.vehicle
			Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 0.0}
			await _frames(10)
			if beside:
				pace = 0.0
			v.linear_velocity = -v.global_transform.basis.z * pace
			var worst := 0.0
			for i in int((1.0 if beside else 9.0) / tick):
				var t := i * tick
				Controls.script_input = {"throttle": 0.0, "brake": 0.0 if t < 1.6 else 1.0, "steer": side * turn if t < 1.0 and not beside else 0.0, "handbrake": 0.0}
				await get_tree().physics_frame
				worst = maxf(worst, _off(v)[0])
				if t > 2.0 and absf(v.speed) < 0.3:
					break
			if beside and not v.get_colliding_bodies().is_empty():
				continue # set down on a wall or in a hedge, where nobody drives to
			var start := _off(v)
			if float(start[0]) < 1.5:
				continue
			runs += 1
			var time := 0.0
			var still := 0.0
			var back := 0.0
			var tries := 0
			var against := 0.0 # seconds up against something solid, not moving
			var round_to := 0.0
			var moved := 0.0
			var place := v.global_position
			var on := false
			var said := ""
			while time < GIVE_UP:
				var o := _off(v)
				if float(o[0]) < 0.0 and v.global_transform.basis.y.y > 0.8:
					on = true
					break
				var goal: Vector3 = o[1]
				var to := v.global_transform.affine_inverse() * goal
				var aim := clampf(atan2(to.x, -to.z) * 1.6, -1.0, 1.0)
				if back > 0.0:
					back -= tick
					Controls.script_input = {"throttle": 0.0, "brake": 1.0, "steer": round_to, "handbrake": 0.0}
				else:
					Controls.script_input = {"throttle": 1.0 if v.speed < 7.0 else 0.0, "brake": 0.0, "steer": aim, "handbrake": 0.0}
					still = still + tick if absf(v.speed) < 0.5 else 0.0
					if still > 2.0:
						still = 0.0
						tries += 1
						back = 2.0 + minf(tries, 4.0) # further each time, and not always the same way round
						round_to = -signf(aim) if tries % 3 != 2 else signf(aim)
						if said == "":
							said = _state(v)
				await get_tree().physics_frame
				time += tick
				if absf(v.speed) < 0.5:
					for thing: Node in v.get_colliding_bodies():
						if not String(thing.get_parent().name).begins_with("Terrain"):
							against += tick
							break
				moved = maxf(moved, v.global_position.distance_to(place))
			# Between walls and trees R is the way out, as the display says. The ground itself may hold nobody.
			var walled := not on and against > 3.0
			if walled:
				boxed += 1
			elif not on:
				stuck += 1
				failures += 1
			times.append(time)
			if not on or Args.has("verbose") or tries > 1:
				print("  %s  %s %d: %.1f m off the road at %d km/h, at %.0f, %.0f: %s, %d times backwards, got %.1f m away%s" % ["ok  " if on else ("wall" if walled else "FAIL"), id, n, start[0], pace * 3.6, v.global_position.x + world.origin_x, v.global_position.z + world.origin_z, "back in %.0f s" % time if on else "not back in %.0f s" % GIVE_UP, tries, moved, "\n          stood first: " + said if said != "" else ""])
				if not on:
					print("          at the end:  ", _state(v))
		times.sort()
		print("%s: %d runs, half of them back in %.0f s, the slowest %.0f s" % [id, times.size(), times[times.size() / 2] if times.size() > 0 else 0.0, times[-1] if times.size() > 0 else 0.0])
	Controls.script_input = {}
	session.queue_free()
	print("OFFROAD TEST %s (%d of %d stuck, %d walled in)" % ["PASSED" if failures == 0 and runs > 0 and boxed * 5 <= runs else "FAILED", stuck, runs, boxed])
	get_tree().quit(0 if failures == 0 and runs > 0 and boxed * 5 <= runs else 1)


## [metres beyond the edge of the road, a point to steer for: on the road, some way on in the direction it faces more]
func _off(v: Vehicle) -> Array:
	var x := v.global_position.x + world.origin_x
	var z := v.global_position.z + world.origin_z
	var hit := world.gen.nearest_road(x, z, 200.0)
	if not hit.get("found", false):
		return [200.0, v.global_position - v.global_transform.basis.z * 10.0]
	var on := Vector2(float(hit["x"]), float(hit["z"]))
	var way := Vector2(float(hit["tx"]), float(hit["tz"])).normalized()
	var f := Vector2(-v.global_transform.basis.z.x, -v.global_transform.basis.z.z)
	way *= 1.0 if way.dot(f) > 0.0 else -1.0
	var to := on + way * 9.0
	return [Vector2(x, z).distance_to(on) - float(hit["half_width"]), Vector3(to.x - world.origin_x, float(hit["y"]), to.y - world.origin_z)]


func _state(v: Vehicle) -> String:
	var b := v.global_transform.basis
	var touching := PackedStringArray()
	for o: Node3D in v.get_colliding_bodies():
		touching.append("%s of %s" % [o.name, o.get_parent().name if not String(o.get_parent().name).begins_with("@") else o.get_parent().get_parent().name])
	var tele: Dictionary = v.sim.get_telemetry()
	var wheels := ["on %s, spinning %s, traction control %s, out of the engine %.2f" % [v.sim.get_surfaces(), Array(v.sim.get_spins()).map(func(w: float) -> float: return snappedf(w, 0.1)), tele["tc"], tele["throttle"]]]
	wheels[0] += ", help %.2f" % float(tele.get("bog", 0.0))
	var ahead := world.ground_at(v.global_position - b.z * 4.0) - world.ground_at(v.global_position)
	return "nose %.0f deg up, leans %.0f, %.2f over the ground, ground 4 m ahead %.2f, throttle %.2f gear %d rpm %.0f, touches [%s] %s" % [rad_to_deg(asin(-b.z.y)), rad_to_deg(asin(b.x.y)), v.global_position.y - world.ground_at(v.global_position), ahead, v.in_throttle, v.gear, v.rpm, ", ".join(touching), " ".join(wheels)]
