extends Node
## Does the traffic keep off a level crossing that is shut? Watches one with a busy road while trains go over it,
## and also that nobody is still waiting there long after the barriers have gone up.
##   godot --headless --fixed-fps 30 --path . res://tests/rail_traffic_test.tscn [-- --seed=7 --minutes=13]

const LAST := 7.0 # seconds until the barriers are down: who was too near to stop may still be on the way off, 17 before the train
const CLEAR := 3.6 # metres from the middle of the line to where the outside of a train goes past

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	await get_tree().process_frame
	Traffic.apply_preset("rush_hour")
	Settings.put("traffic/breakdowns", 0.0)
	Settings.put("traffic/roadworks", 0.0)
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "world", "vehicle": "coupe", "seed": int(Args.number("seed", 20261224)), "start": 0})
	var world := session.world
	world.sync_loading = true
	var c := await _crossing(session)
	check(c != null, "found a level crossing")
	if c != null:
		await _watch(session, c)
	print("RAIL TRAFFIC TEST PASSED" if failures == 0 else "RAIL TRAFFIC TEST FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _crossing(session: DriveSession) -> Rails.Crossing:
	var world := session.world
	for ring in 8:
		for cj in range(-ring, ring + 1):
			for ci in range(-ring, ring + 1):
				if maxi(absi(ci), absi(cj)) != ring:
					continue
				for dir in 4:
					if not world.gen.has_road(ci, cj, dir):
						continue
					for q: Dictionary in world.gen.get_road(ci, cj, dir).get("rail_crosses", []):
						if int(q["kind"]) != 0:
							continue
						# The player's car stands in the field beside the line, out of everybody's way.
						var t := Vector3(float(q["tx"]), 0.0, float(q["tz"]))
						var out := Vector3(-t.z, 0.0, t.x)
						session.vehicle.place(world.teleport(float(q["x"]) + t.x * 45.0 + out.x * 20.0, float(q["z"]) + t.z * 45.0 + out.z * 20.0, out))
						session.vehicle.in_handbrake = 1.0
						world.settle()
						# (A jump always ends on a road, so it is put there by hand.)
						var spot := Vector2(float(q["x"]) + t.x * 45.0 + out.x * 25.0, float(q["z"]) + t.z * 45.0 + out.z * 25.0)
						session.vehicle.place(Transform3D(Basis.looking_at(out, Vector3.UP), world.to_local_pos(spot.x, float(world.gen.height(spot.x, spot.y)) + 0.8, spot.y)))
						for i in 30:
							await get_tree().physics_frame
						for c: Rails.Crossing in world.rails._roads.get(Vector3i(ci, cj, dir), []):
							if Vector2(c.x - float(q["x"]), c.z - float(q["z"])).length() < 1.0:
								return c
	return null


func _watch(session: DriveSession, c: Rails.Crossing) -> void:
	var world := session.world
	var normal := Vector3(-c.tz, 0.0, c.tx)
	var on_it := {} # who was on the rails of a shut crossing, for how long
	var queued := {}
	var over := {}
	var side := {}
	var longest := 0.0 # that somebody stood at an open crossing
	var stood := {}
	var shut := 0.0
	var closed := 0.0 # seconds since the barriers began to come down, a good 20 before the train
	var until: float = world.rails.clock + Args.number("minutes", 13.0) * 60.0
	while world.rails.clock < until:
		await get_tree().physics_frame
		var dt := 1.0 / Engine.physics_ticks_per_second
		session.vehicle.in_handbrake = 1.0
		var mid: Vector3 = world.to_local_pos(c.x, c.y, c.z)
		shut += dt if c.state == 2 else 0.0
		closed = closed + dt if c.state == 2 else 0.0
		if Args.has("trace") and Engine.get_physics_frames() % 1200 == 0:
			print("      %.0f s: state %d arm %.2f next %s, trains %s, the player's car %.0f m from the line" % [world.rails.clock, c.state, c.arm, world.rails.next_train(c, 720.0), world.rails.trains.live.values().map(func(t: Trains.Train) -> String: return "%s %.0f m %.1f m/s share %.2f" % [t.id, t.at - c.rail_s, t.speed, t.share]), world.rails.lines[c.line].path.gap(session.vehicle.global_position.x + world.origin_x, session.vehicle.global_position.z + world.origin_z)])
			for car: TrafficCar in world.traffic.get("cars"):
				var there: Vector3 = car.global_position - mid
				if there.length() < 40.0:
					print("        %s at %.1f m, %.1f m/s, stood %.0f s, gap %.1f to %s, stop %.1f, refused %s" % [car.spec_id, there.dot(normal), car.speed, float(stood.get(car.get_instance_id(), 0.0)), car.lead_gap, car.lead, car.stop_gap, car.refused])
		for car: TrafficCar in world.traffic.get("cars"):
			var id: int = car.get_instance_id()
			var to: Vector3 = car.global_position - mid
			if to.length() > 60.0:
				stood.erase(id)
				continue
			var off: float = to.dot(normal)
			var reach: float = absf(car.global_transform.basis.z.dot(normal)) * car.length * 0.5
			if side.has(id) and signf(off) != float(side[id]):
				over[id] = true
			side[id] = signf(off)
			if closed > LAST and absf(off) - reach < CLEAR:
				on_it[id] = float(on_it.get(id, 0.0)) + dt
			if car.speed < 0.3 and c.state == 2 and absf(off) < 40.0:
				queued[id] = true
			if car.speed < 0.3 and c.state == 0 and absf(off) < 30.0:
				stood[id] = float(stood.get(id, 0.0)) + dt
				longest = maxf(longest, stood[id])
			else:
				stood.erase(id)
	print("        shut for %.0f s; %d vehicles went over, %d waited; on the rails while it was shut: %s" % [shut, over.size(), queued.size(), on_it.values()])
	check(over.size() > 3 and shut > 20.0, "there was traffic, and there were trains")
	check(not queued.is_empty(), "somebody waited at the barriers")
	check(on_it.is_empty(), "nobody was on the rails while they were down")
	check(longest < 20.0, "all go on when it opens again: the longest anybody stood at an open one is %.0f s" % longest)
