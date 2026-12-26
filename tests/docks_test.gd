extends Node
## Whether bays can really be reached: at depot after depot somebody who knows how works out a line from the gate into
## a bay, tail first, with a truck and with a lorry and its trailer, and out again. Now and then it is driven, too.
##   godot --headless --fixed-fps 30 --path . res://tests/docks_test.tscn -- [--yards=6] [--drive=2] [--only=truck,lorry]

const YardDriver := preload("res://tests/yard_driver.gd")

var failures := 0
var session: DriveSession


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _run() -> void:
	Traffic.apply_preset("empty")
	for ride in Args.text("only", "truck,lorry").replace("+", ",").split(","):
		print(ride)
		if session != null:
			session.queue_free()
			await get_tree().process_frame
			await get_tree().process_frame
		session = DriveSession.new()
		get_tree().root.add_child(session)
		session.start({"scene": "world", "vehicle": ride, "seed": int(Args.number("seed", 20261224)), "start": 7, "career": true})
		(session.world as World).sync_loading = true
		await _wait(1.5)
		var duty := session.acts.duty
		duty.taking = false
		var from := duty.where()
		var to_drive := int(Args.number("drive", 2))
		for f: Dictionary in duty.link.places.facilities_near(from.x, from.y, 14000.0, ["depot"]).slice(0, int(Args.number("yards", 6))):
			await _yard(duty, f, to_drive > 0)
			to_drive -= 1
	session.queue_free()
	Career.tidy_up()
	print("DOCKS TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _yard(duty: Duty, f: Dictionary, drive: bool) -> void:
	var v := session.vehicle
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 1.0}
	var bays: Array = f.get("bays", [])
	if bays.is_empty():
		check(false, "%s has bays" % f["name"])
		return
	var g := WorldLink.gate(f)
	var out := (g[2] - g[1]).normalized()
	if v.trailer != null:
		duty.take_trailer_away()
		await _wait(0.2)
	# In at the gate, all of it inside.
	var long := 20.0 if v.spec_id == "lorry" else float(v.spec["length"]) + 1.0
	var at := g[1] - out * (long - float(v.spec["length"]) * 0.5)
	await session.take(func() -> Dictionary: return {"x": at.x, "z": at.y, "facing": Vector3(-out.x, 0.0, -out.y), "lift": 0.3})
	await _wait(1.0)
	if v.spec_id == "lorry":
		duty.trailer_again("box", 0.6, INF)
		await _wait(1.0)
	var bad: Array[String] = []
	var worst := 0.0
	var driver := YardDriver.new(session)
	var picks: Array = [0, bays.size() / 2, bays.size() - 1]
	for n: int in picks:
		var body: Node3D = v.trailer if v.trailer != null else v
		var spec: Dictionary = body.get("spec")
		var there: Transform3D = Job.bay_at(duty, bays[n], float(spec["length"]), float(spec["width"]))["xform"]
		var t := Time.get_ticks_msec()
		if not driver.plan(there, f):
			bad.append("bay %d: %s" % [n + 1, driver.said])
		worst = maxf(worst, (Time.get_ticks_msec() - t) / 1000.0)
	check(bad.is_empty(), "%s, %.0f x %.0f m, %d bays at %.0f, %.0f: %s" % [f["name"], f["w"], f["d"], bays.size(), f["x"], f["z"], "a line into the first, the middle and the last (the longest took %.1f s)" % worst if bad.is_empty() else "; ".join(bad)])
	if not drive or not bad.is_empty():
		return
	var n: int = picks[1]
	var body: Node3D = v.trailer if v.trailer != null else v
	var spec: Dictionary = body.get("spec")
	var there: Transform3D = Job.bay_at(duty, bays[n], float(spec["length"]), float(spec["width"]))["xform"]
	var c := {}
	var time := 0.0
	for go in 4:
		if go > 0: # as anybody would: out again, straight on, and back in
			print("        try %d ended %.2f m to the side, %.1f degrees, %.2f m off the door: out again" % [go, c["side"], c["angle"], c["ahead"]])
			var from := v.global_position
			var since := 0.0
			while v.global_position.distance_to(from) < 13.0 and since < 14.0:
				driver._drive(1.0 / Engine.physics_ticks_per_second, v, 1.6, 0.0)
				await get_tree().physics_frame
				since += 1.0 / Engine.physics_ticks_per_second
			driver._hold()
			await _wait(1.0)
			time += since + 1.0
		if not driver.plan(there, f):
			break
		while not driver.step(1.0 / Engine.physics_ticks_per_second):
			await get_tree().physics_frame
			time += 1.0 / Engine.physics_ticks_per_second
			if Args.has("verbose") and fmod(time, 15.0) < 1.0 / Engine.physics_ticks_per_second:
				print("        %d s: %s" % [int(time), driver.where()])
		await _wait(0.8)
		c = ParkingJudge.compare(body.global_transform, there)
		if absf(float(c["side"])) < 0.95 and absf(float(c["angle"])) < 7.0 and float(c["ahead"]) < 1.3 and float(c["ahead"]) > -0.9:
			break
	check(not c.is_empty() and absf(float(c["side"])) < 0.95 and absf(float(c["angle"])) < 7.0 and float(c["ahead"]) < 1.3, "driven into bay %d in %d s: %.2f m to the side, %.1f degrees, %.2f m off the door" % [n + 1, int(time), c.get("side", INF), c.get("angle", INF), c.get("ahead", INF)])
