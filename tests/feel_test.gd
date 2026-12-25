extends Node
## Turns every way a player on keys turns, on flat ground at a fixed frame rate, and measures how smooth it is:
## how fast the wheel is wound, how hard the view is jerked round in the chase and cockpit views, whether the
## stability control cuts in, and whether the car settles without swinging.
##   tools/godot_run.sh 120 --headless --fixed-fps 60 res://tests/feel_test.tscn -- --vehicle=coupe [--table] [--csv=dir]

const FPS := 60.0
const RUNS := ["hold", "tap", "slalom", "lane", "stop"]

var failures := 0
var session: DriveSession
var rows: Array[PackedFloat64Array] = []
var chase: CameraRig
var seat: CameraRig
var _stopped := false


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _camera(mode: int) -> CameraRig:
	var r := CameraRig.new()
	session.add_child(r)
	r.mode = mode
	r.attach(session.vehicle)
	return r


## One kind of turning, after getting up to speed. Returns the figures.
func _drive(kind: String, kmh: float) -> Dictionary:
	var v := session.vehicle
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0}
	v.place(Transform3D(Basis.IDENTITY, Vector3(1100.0, 0.05, 1300.0)))
	session.driver.steer = 0.0
	chase.snap()
	seat.snap()
	var t := 0.0
	var start := -1.0
	var lasts: float = {"hold": 9.0, "tap": 6.0, "slalom": 10.0, "lane": 5.0, "stop": 14.0}[kind]
	rows.clear()
	_stopped = false
	while start < 0.0 or t - start < lasts:
		await get_tree().process_frame
		t += 1.0 / FPS
		var now := v.speed_kmh()
		var inp := {"throttle": clampf((kmh - now) * 0.3, 0.0, 1.0), "brake": 0.0, "steer": 0.0}
		if start < 0.0 and (now > kmh - 1.0 or t > 40.0):
			start = t + 1.0
		var at := t - start
		if start > 0.0 and at > 0.0:
			match kind:
				"hold": inp["steer"] = 1.0 if at < 5.0 else 0.0
				"tap": inp["steer"] = 1.0 if at < 4.0 and fmod(at, 0.5) < 0.2 else 0.0
				"slalom": inp["steer"] = signf(sin(at * 1.6)) if at < 7.85 else 0.0
				"stop":
					_stopped = _stopped or now < 1.0
					inp["throttle"] = 0.0
					inp["brake"] = 0.0 if _stopped else 1.0
				"lane": inp["steer"] = 1.0 if at < 0.5 else (-1.0 if at < 1.0 else 0.0)
			var e := v.get_global_transform_interpolated().basis.get_euler()
			var c := chase.camera.global_transform.basis.get_euler()
			var s := seat.camera.global_transform.basis.get_euler()
			rows.append(PackedFloat64Array([at, now, v.in_steer, e.y, e.x, e.z, c.y, c.x, c.z, s.y, s.x, s.z, v.out[Vehicle.O_ESC], inp["steer"], v.out[Vehicle.O_ABS], (v.in_brake)]))
		Controls.script_input = inp
	if Args.has("csv"):
		var f := FileAccess.open(Args.text("csv").path_join("%s_%s.csv" % [v.spec_id, kind]), FileAccess.WRITE)
		f.store_line("t,kmh,steer,yaw,pitch,roll,cyaw,cpitch,croll,syaw,spitch,sroll,esc,key,abs,brake")
		for r in rows:
			f.store_line(",".join(Array(r).map(func(x: float) -> String: return "%.6f" % x)))
	return _figures(kind)


## Rate of change of an angle, in degrees a second.
func _rate(col: int) -> PackedFloat64Array:
	var a := PackedFloat64Array()
	for i in range(1, rows.size()):
		a.append(rad_to_deg(angle_difference(rows[i - 1][col], rows[i][col])) * FPS)
	return a


func _peak_change(rate: PackedFloat64Array) -> float:
	var most := 0.0
	for i in range(1, rate.size()):
		most = maxf(most, absf(rate[i] - rate[i - 1]) * FPS)
	return most


func _peak(a: PackedFloat64Array, from: float = 0.0, to: float = 1e9) -> float:
	var most := 0.0
	for i in a.size():
		if rows[i + 1][0] >= from and rows[i + 1][0] < to:
			most = maxf(most, absf(a[i]))
	return most


func _figures(kind: String) -> Dictionary:
	var half := float(session.vehicle.spec["lock_to_lock_deg"]) * 0.5
	var wheel := PackedFloat64Array()
	var esc := 0
	var switches := 0
	for i in range(1, rows.size()):
		wheel.append((rows[i][2] - rows[i - 1][2]) * half * FPS)
		esc += 1 if rows[i][12] > 0.5 else 0
		switches += 1 if (rows[i][12] > 0.5) != (rows[i - 1][12] > 0.5) else 0
	var yaw := _rate(3)
	var roll := _rate(5)
	var r := {
		"kind": kind, "wheel": _peak(wheel), "wheel_acc": _peak_change(wheel), "esc": 100.0 * esc / rows.size(), "switches": switches,
		"car": _peak_change(yaw), "chase": _peak_change(_rate(6)), "seat": _peak_change(_rate(9)), "roll": _peak(roll),
		"seat_roll": _peak_change(_rate(11)), "yaw": _peak(yaw), "seat_pitch": _peak_change(_rate(10)),
	}
	if kind == "stop":
		# How often the nose bobs up and down after coming to rest, and how far.
		var rest: float = rows[-1][4]
		var bobs := 0
		var last := 0.0
		var most := 0.0
		var at_rest := -1.0
		for q in rows:
			if at_rest < 0.0 and q[1] < 1.0:
				at_rest = q[0]
			if at_rest >= 0.0:
				var off := rad_to_deg(q[4] - rest)
				most = maxf(most, absf(off))
				if absf(off) > 0.12 and signf(off) != last:
					bobs += 1 if last != 0.0 else 0
					last = signf(off)
		r["bobs"] = bobs
		r["nod"] = most
		r["took"] = at_rest
		r["abs"] = rows.filter(func(q: PackedFloat64Array) -> bool: return q[14] > 0.5).size() / FPS
		r["back"] = 0.0
		r["swings"] = 0
		return r
	if kind == "hold":
		# Steady part of the turn: the spread of the turning rate once speed is taken out of it.
		var least := INF
		var most := -INF
		for i in yaw.size():
			var at := rows[i + 1][0]
			if at > 2.5 and at < 5.0:
				least = minf(least, absf(yaw[i]))
				most = maxf(most, absf(yaw[i]))
		r["spread"] = most - least
	# After the keys are let go: how far the car swings back the other way, in degrees a second.
	var let_go: float = {"hold": 5.0, "tap": 4.0, "slalom": 8.7, "lane": 2.0}[kind]
	var way := 0.0
	var back := 0.0
	var last_side := 0.0
	var swings := 0
	for i in yaw.size():
		if rows[i + 1][0] < let_go:
			way = signf(yaw[i]) if absf(yaw[i]) > 1.0 else way
			continue
		if yaw[i] * way < 0.0:
			back = maxf(back, absf(yaw[i]))
		if absf(yaw[i]) > 1.0 and signf(yaw[i]) != last_side:
			if last_side != 0.0:
				swings += 1
			last_side = signf(yaw[i])
	r["back"] = back
	r["swings"] = swings
	return r


func _run() -> void:
	await get_tree().process_frame
	var ids := VehicleSpecs.ORDER.duplicate()
	if Args.has("vehicle"):
		ids.assign([Args.text("vehicle")])
	print("vehicle      turn    km/h | wheel deg/s, deg/s2 | ESC on, switches | yaw rate, accel | chase  cockpit | cockpit pitch  roll | roll/s | spread back swings")
	for id: String in ids:
		if session != null:
			session.queue_free()
			await get_tree().process_frame
		session = DriveSession.new()
		get_tree().root.add_child(session)
		session.start({"scene": "track", "vehicle": id})
		chase = _camera(0)
		seat = _camera(CameraRig.COCKPIT)
		var fast := float(Args.number("kmh", 80.0))
		for kind: String in RUNS:
			var r := await _drive(kind, fast)
			print("%-12s %-7s %4.0f | %5.0f %7.0f | %4.0f%% %3d | %5.1f %5.0f | %5.0f %5.0f | %5.0f %5.0f | %5.1f | %s %5.1f %d" % [id, kind, fast, r["wheel"], r["wheel_acc"], r["esc"], r["switches"], r["yaw"], r["car"], r["chase"], r["seat"], r["seat_pitch"], r["seat_roll"], r["roll"], ("%5.1f" % r["spread"]) if r.has("spread") else "     ", r["back"], r["swings"]])
			if kind == "stop":
				print("    stops in %.1f s, nods %.2f degrees and bobs %d times after, anti-lock on for %.1f s" % [r["took"], r["nod"], r["bobs"], r["abs"]])
			if not Args.has("table"):
				_judge(id, kind, r)
	if Args.has("table"):
		print("TABLE ONLY, NOTHING CHECKED")
		get_tree().quit(2)
		return
	print("FEEL TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


## Peak turning acceleration of the view in version 1.0.0 on the same keys: chase, then cockpit, degrees/s2.
const BEFORE := {
	"hatchback": {"hold": [59, 292], "tap": [57, 292], "slalom": [148, 592], "lane": [116, 503]},
	"coupe": {"hold": [57, 310], "tap": [60, 319], "slalom": [116, 515], "lane": [111, 514]},
	"muscle": {"hold": [55, 247], "tap": [50, 248], "slalom": [106, 431], "lane": [98, 438]},
	"supercar": {"hold": [67, 344], "tap": [65, 390], "slalom": [126, 646], "lane": [113, 640]},
	"sedan_ev": {"hold": [61, 302], "tap": [57, 303], "slalom": [117, 485], "lane": [115, 512]},
	"suv": {"hold": [54, 264], "tap": [52, 264], "slalom": [100, 408], "lane": [108, 431]},
	"pickup": {"hold": [48, 202], "tap": [42, 202], "slalom": [86, 321], "lane": [96, 359]},
	"truck": {"hold": [39, 171], "tap": [35, 171], "slalom": [114, 307], "lane": [78, 285]},
}


func _judge(id: String, kind: String, r: Dictionary) -> void:
	if kind == "stop":
		check(r["bobs"] <= 1, "%s, stopping: the nose settles without bobbing (%d times)" % [id, r["bobs"]])
		return
	var name := "%s, %s: " % [id, {"hold": "a long bend", "tap": "taps", "slalom": "side to side", "lane": "a lane change"}[kind]]
	check(r["wheel"] < 450.0, name + "the wheel is turned at a human speed (%.0f degrees a second)" % r["wheel"])
	check(r["switches"] <= 0, name + "stability control stays out of it (%d changes)" % r["switches"])
	check(r["back"] < 1.5 and r["swings"] == 0, name + "straightens up without swinging back (%.1f degrees a second)" % r["back"])
	if kind == "hold":
		check(r["spread"] < 2.5, name + "turns steadily (within %.1f degrees a second)" % r["spread"])
	var old: Array = BEFORE.get(id, {}).get(kind, [])
	if not old.is_empty():
		var c := float(old[0]) / maxf(r["chase"], 1.0)
		var s := float(old[1]) / maxf(r["seat"], 1.0)
		check(c > 1.9 and s > 2.85, name + "the view is %.1f times smoother from behind and %.1f times from the seat" % [c, s])
	else:
		check(r["chase"] < 60.0 and r["seat"] < 180.0, name + "the view turns smoothly (%.0f and %.0f degrees/s2)" % [r["chase"], r["seat"]])
