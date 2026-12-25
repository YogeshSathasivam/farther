extends Node
## Lorry and trailer: standing, pulling away, lane changes, braking dry, wet and in a bend, reversing, hitching and
## moving about, for every trailer, empty and full.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/trailer_test.tscn -- [--trailer=box] [--full=1] [--trace=lane]

const TICKS := 120.0

var failures := 0
var track: TestTrack
var lorry: Vehicle
var trailer: Trailer
var driver: PlayerDriver
var most_fold := 0.0 # degrees
var most_lean := 0.0
var most_gap := 0.0 # metres the pin came out of the coupling
var least_up := 1.0
var esc_time := 0.0
var trace := ""


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _tick(input: Dictionary) -> void:
	Controls.script_input = input
	await get_tree().physics_frame
	if trailer.tow == null or trailer._drawing >= 0.0:
		return
	most_fold = maxf(most_fold, absf(rad_to_deg(trailer.fold_angle())))
	most_lean = maxf(most_lean, absf(rad_to_deg(asin(clampf(trailer.global_transform.basis.x.y, -1.0, 1.0)))))
	most_gap = maxf(most_gap, trailer.pin_point().distance_to(lorry.hitch_point()))
	esc_time += lorry.out[Vehicle.O_ESC] / TICKS
	least_up = minf(least_up, minf(lorry.global_transform.basis.y.y, trailer.global_transform.basis.y.y))


func _hold(seconds: float, input: Dictionary, name: String = "") -> void:
	for i in int(seconds * TICKS):
		await _tick(input)
		if trace == name and name != "" and i % 30 == 0:
			_show(i / TICKS)


func _show(t: float) -> void:
	var l := ""
	for i in lorry.wheel_count:
		l += "%5.0f" % (lorry.wheel_value(i, 3) / 9.81)
	l += " |"
	for i in trailer.wheel_count:
		l += "%5.0f" % (trailer.wheel_value(i, 3) / 9.81)
	print("   %5.2f s %6.1f km/h g%2d %4.0f rpm steer %5.2f fold %6.2f lean %5.2f / %5.2f pitch %5.2f / %5.2f yaw %5.1f loads %s" % [t, lorry.speed * 3.6, lorry.gear, lorry.rpm, lorry.in_steer,
		rad_to_deg(trailer.fold_angle()), rad_to_deg(asin(lorry.global_transform.basis.x.y)), rad_to_deg(asin(trailer.global_transform.basis.x.y)),
		rad_to_deg(asin(-lorry.global_transform.basis.z.y)), rad_to_deg(asin(-trailer.global_transform.basis.z.y)), rad_to_deg(lorry.angular_velocity.y), l])


func _fresh() -> void:
	most_fold = 0.0
	most_lean = 0.0
	most_gap = 0.0
	least_up = 1.0
	esc_time = 0.0


func _reset(kmh: float) -> void:
	lorry.place(Transform3D(Basis.IDENTITY, Vector3(1100.0, 0.05, 1350.0)))
	driver.steer = 0.0
	driver._holding = false
	await _hold(1.0, {})
	var n := 0
	while lorry.speed * 3.6 < kmh and n < 120 * 90:
		await _tick({"throttle": 1.0})
		n += 1
	_fresh()


func _run() -> void:
	await get_tree().process_frame
	trace = Args.text("trace", "")
	Settings.put_base("drive/camera", 0)
	track = TestTrack.new()
	add_child(track)
	driver = PlayerDriver.new()
	add_child(driver)
	Controls.level = Controls.Level.KEYBOARD
	for id: String in ([Args.text("trailer")] if Args.has("trailer") else TrailerSpecs.ORDER):
		for full: float in ([Args.number("full", 1.0)] if Args.has("full") else [1.0, 0.0]):
			await _one(id, full)
	print("TRAILER TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _one(id: String, full: float) -> void:
	lorry = Vehicle.new()
	add_child(lorry)
	lorry.setup_from("lorry", HeavySpecs.get_spec("lorry"))
	lorry.place(Transform3D(Basis.IDENTITY, Vector3(1100.0, 0.05, 1350.0)))
	trailer = Trailer.new()
	add_child(trailer)
	trailer.setup(id, full)
	trailer.join(lorry)
	driver.attach(lorry)
	print("%s, %s: %.1f t in all, %.1f t on the pin" % [id, "full" if full > 0.5 else "empty", lorry.train_mass() / 1000.0, trailer.on_pin / 1000.0])
	_fresh()
	var was := trailer.global_position
	await _hold(4.0, {}, "rest")
	var crept := trailer.global_position.distance_to(was)
	print("  rest: moved %.3f m, pin gap %.4f, lean %.2f" % [crept, most_gap, most_lean])
	var n := 0
	var t60 := 0.0
	while lorry.speed * 3.6 < 80.0 and n < 120 * 90:
		await _tick({"throttle": 1.0})
		n += 1
		if t60 == 0.0 and lorry.speed * 3.6 >= 60.0:
			t60 = n / TICKS
		if trace == "go" and n % 60 == 0:
			_show(n / TICKS)
	print("  0-60 in %.1f s, 0-80 in %.1f s, pin gap %.4f" % [t60, n / TICKS, most_gap])
	_fresh()
	for part: Array in [[0.7, 1.0], [1.4, -1.0], [0.7, 1.0], [6.0, 0.0]]:
		await _hold(part[0], {"steer": part[1], "throttle": 0.4}, "lane")
	print("  lane change at 80: fold %.1f, lean %.1f, up %.2f, esc %.1f s, now %.0f km/h, still turning %.2f deg/s, fold %.2f" % [most_fold, most_lean, least_up, esc_time, lorry.speed_kmh(), rad_to_deg(trailer.angular_velocity.y), rad_to_deg(trailer.fold_angle())])
	await _reset(80.0)
	await _hold(8.0, {"steer": 1.0, "throttle": 0.4}, "bend")
	print("  held bend: fold %.1f, lean %.1f, up %.2f, esc %.1f s, %.0f km/h, turning %.1f deg/s" % [most_fold, most_lean, least_up, esc_time, lorry.speed_kmh(), rad_to_deg(lorry.angular_velocity.y)])
	for wet: float in [0.0, 1.0]:
		lorry.wetness = wet
		for bend: float in [0.0, 1.0]:
			await _reset(80.0)
			await _hold(1.5 if bend > 0.0 else 0.0, {"steer": bend})
			var from := lorry.global_position
			var v0 := lorry.speed
			n = 0
			while lorry.speed > 0.3 and n < 120 * 20:
				await _tick({"brake": 1.0, "steer": bend})
				n += 1
				if trace == "brake" and n % 30 == 0:
					_show(n / TICKS)
			print("  brake wet %.0f bend %.0f: %.1f m from %.0f km/h in %.1f s, fold %.1f, lean %.1f, up %.2f" % [wet, bend, from.distance_to(lorry.global_position), v0 * 3.6, n / TICKS, most_fold, most_lean, least_up])
	lorry.wetness = 0.0
	await _reset(0.0)
	await _hold(14.0, {"brake": 0.5}, "back")
	print("  reversing straight for 14 s: %.1f km/h, fold %.1f" % [lorry.speed * 3.6, rad_to_deg(trailer.fold_angle())])
	lorry.queue_free()
	trailer.queue_free()
	await get_tree().physics_frame
