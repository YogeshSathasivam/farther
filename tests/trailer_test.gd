extends Node
## Lorry and trailer: standing, pulling away, lane changes, braking dry, wet and in a bend, reversing, hitching and
## moving about, for every trailer, empty and full.
##   tools/godot_run.sh 200 --headless --fixed-fps 30 res://tests/trailer_test.tscn -- [--trailer=box|none] [--full=1] [--yard] [--trace=lane] [--stand-in]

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


## The game's own lorry, or the plain one the solver was first tried on.
func _spec() -> Dictionary:
	return HeavySpecs.get_spec("lorry") if Args.has("stand-in") else VehicleSpecs.get_spec("lorry")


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


## How far the coupling lies behind the lorry's middle.
func _coupling() -> float:
	return (_spec()["hitch"] as Vector3).z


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
	var kinds: Array = [Args.text("trailer")] if Args.has("trailer") else TrailerSpecs.ORDER
	if Args.text("trailer") == "none":
		kinds = []
	for id: String in kinds:
		for full: float in ([Args.number("full", 1.0)] if Args.has("full") else [1.0, 0.0]):
			await _one(id, full)
	if not Args.has("trailer") or Args.has("yard"):
		await _yard()
	print("TRAILER TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)


func _one(id: String, full: float) -> void:
	lorry = Vehicle.new()
	add_child(lorry)
	lorry.setup_from("lorry", _spec())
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
	check(crept < 0.03 and most_gap < 0.005 and most_lean < 0.1, "stands still (crept %.3f m, pin within %.1f mm)" % [crept, most_gap * 1000.0])
	var n := 0
	var t60 := 0.0
	while lorry.speed * 3.6 < 80.0 and n < 120 * 90:
		await _tick({"throttle": 1.0})
		n += 1
		if t60 == 0.0 and lorry.speed * 3.6 >= 60.0:
			t60 = n / TICKS
		if trace == "go" and n % 60 == 0:
			_show(n / TICKS)
	check(n / TICKS < 60.0 and most_gap < 0.01, "pulls away: 60 km/h in %.1f s, 80 in %.1f s, pin within %.1f mm" % [t60, n / TICKS, most_gap * 1000.0])
	_fresh()
	for part: Array in [[0.7, 1.0], [1.4, -1.0], [0.7, 1.0], [6.0, 0.0]]:
		await _hold(part[0], {"steer": part[1], "throttle": 0.4}, "lane")
	check(least_up > 0.98 and most_fold < 8.0 and most_lean < 5.0 and esc_time == 0.0, "a lane change at 80 km/h: folds %.1f degrees, leans %.1f, stability control %.1f s" % [most_fold, most_lean, esc_time])
	check(absf(trailer.fold_angle()) < 0.01 and trailer.angular_velocity.length() < 0.02, "and runs straight again without swinging (%.2f degrees)" % rad_to_deg(trailer.fold_angle()))
	await _reset(80.0)
	await _hold(8.0, {"steer": 1.0, "throttle": 0.4}, "bend")
	check(least_up > 0.98 and most_fold < 12.0 and most_lean < 6.0, "the key held for 8 s from 80 km/h: folds %.1f degrees, leans %.1f, %.0f km/h at the end" % [most_fold, most_lean, lorry.speed_kmh()])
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
			var far := from.distance_to(lorry.global_position)
			check(far < (62.0 if wet > 0.0 else 50.0) and least_up > 0.97 and (most_fold < 1.0 if bend == 0.0 else most_fold < 40.0),
				"stops from %.0f km/h in %.1f m, %s%s: folds %.1f degrees" % [v0 * 3.6, far, "wet" if wet > 0.0 else "dry", ", in a bend" if bend > 0.0 else "", most_fold])
	lorry.wetness = 0.0
	await _reset(0.0)
	await _hold(14.0, {"brake": 0.5}, "back")
	check(lorry.speed < -1.0 and most_fold < 2.0, "backs up straight for 14 s (%.1f km/h, folds %.1f degrees)" % [lorry.speed * 3.6, most_fold])
	lorry.queue_free()
	trailer.queue_free()
	await get_tree().physics_frame


## Hitching, backing round with and without help, letting go, being moved about, wind and loading.
func _yard() -> void:
	print("In the yard")
	lorry = Vehicle.new()
	add_child(lorry)
	lorry.setup_from("lorry", _spec())
	trailer = Trailer.new()
	add_child(trailer)
	trailer.setup("box", 0.6)
	trailer.place(Transform3D(Basis.IDENTITY, Vector3(1100.0, 0.0, 1000.0)))
	driver.attach(lorry)
	var at := trailer.pin_point()
	check(absf(at.y - 1.15) < 0.02, "parked, its pin is at coupling height (%.2f m)" % at.y)
	lorry.place(Transform3D(Basis.IDENTITY, Vector3(1100.0, 0.0, at.z - _coupling() - 2.5)))
	await _hold(1.0, {})
	check(lorry.can_hitch() == null, "2.5 m away it is too far to hitch")
	lorry.place(Transform3D(Basis(Vector3.UP, 1.0), Vector3(1100.0, 0.0, at.z - _coupling())))
	await _hold(0.5, {})
	check(lorry.can_hitch() == null, "57 degrees out of line it cannot hitch either")
	lorry.place(Transform3D(Basis(Vector3.UP, 0.12), Vector3(1100.35, 0.0, at.z - _coupling() - 0.6)))
	await _hold(1.0, {})
	check(lorry.can_hitch() == trailer, "within reach it can")
	_fresh()
	check(lorry.hitch(), "and does")
	var top := lorry.global_position.y
	var worst := 0.0
	for i in 360:
		await _tick({})
		worst = maxf(worst, absf(lorry.global_position.y - top))
	check(lorry.trailer == trailer and most_gap < 0.005 and worst < 0.06, "drawn in smoothly: pin within %.1f mm, the lorry moved %.0f mm up or down" % [most_gap * 1000.0, worst * 1000.0])

	# Backing round.
	for way: float in [1.0, -1.0]:
		lorry.place(Transform3D(Basis.IDENTITY, Vector3(1100.0, 0.0, 1000.0)))
		await _hold(2.0, {"brake": 0.5})
		var start := trailer.global_transform
		_fresh()
		await _hold(10.0, {"brake": 0.5, "steer": way}, "round")
		var local := start.affine_inverse() * (trailer.global_transform * Vector3(0.0, 0.0, 6.8))
		check(local.x * way > 1.0 and most_fold < 50.0, "backing with %s held brings the rear %.1f m to that side, folds %.0f degrees" % ["right" if way > 0.0 else "left", local.x * way, most_fold])
		await _hold(12.0, {"brake": 0.5}, "round")
		check(absf(rad_to_deg(trailer.fold_angle())) < 4.0, "let go, it lines up again (%.1f degrees)" % rad_to_deg(trailer.fold_angle()))
	Settings.put_base("drive/trailer_help", false)
	await _hold(9.0, {"brake": 0.5, "steer": 1.0})
	check(trailer.fold_angle() > 0.3 and least_up > 0.97, "without help it folds the other way, as a real one does (%.0f degrees)" % rad_to_deg(trailer.fold_angle()))
	await _hold(25.0, {"brake": 0.5, "steer": 1.0}, "fold")
	check(absf(rad_to_deg(trailer.fold_angle())) < 100.0 and least_up > 0.95 and most_gap < 0.03, "and stops at %.0f degrees, before the cab goes through it" % rad_to_deg(trailer.fold_angle()))
	Settings.put_base("drive/trailer_help", true)

	# Moved by the game: put back on the road, and the world shifting under both at speed.
	lorry.place(Transform3D(Basis(Vector3.UP, 0.7), Vector3(1100.0, 0.0, 900.0)))
	await _hold(1.0, {})
	check(trailer.pin_point().distance_to(lorry.hitch_point()) < 0.005 and absf(trailer.fold_angle()) < 0.02, "put back on the road, the trailer comes along")
	await _reset(60.0)
	for k in 4:
		var by := Vector3(-130.0 if k % 2 == 0 else 130.0, 0.0, 90.0)
		lorry.global_position += by
		Trailer.shift_all(get_tree(), by)
		await _hold(0.5, {"throttle": 0.5})
	check(most_gap < 0.005 and most_fold < 0.3 and lorry.speed_kmh() > 58.0, "the world can move under both at 60 km/h (folds %.2f degrees)" % most_fold)

	# Wind from the side, with an empty box.
	trailer.load_up(0.0)
	await _reset(80.0)
	var line := lorry.global_position.x
	lorry.wind = Vector3(17.0, 0.0, 0.0)
	await _hold(6.0, {"throttle": 0.6}, "wind")
	lorry.wind = Vector3.ZERO
	check(least_up > 0.98 and most_fold < 4.0 and absf(lorry.global_position.x - line) < 4.0, "a 60 km/h side wind on an empty box: leans %.1f degrees, folds %.1f, pushed %.1f m" % [most_lean, most_fold, lorry.global_position.x - line])

	# A climb of 8 %, as a steady push back on both, and a run downhill past what the limiter allows.
	trailer.load_up(1.0)
	await _reset(0.0)
	await _hold(0.5, {"throttle": 1.0})
	await _hold(1.0, {"brake": 1.0}) # stops, and lets go before it would select reverse
	await _hold(0.5, {})
	lorry.constant_force = Vector3(0.0, 0.0, lorry.mass * 9.81 * 0.08)
	trailer.constant_force = Vector3(0.0, 0.0, trailer.mass * 9.81 * 0.08)
	await _hold(2.0, {}, "climb")
	var held := lorry.global_position.z
	var back := 0.0
	Controls.script_input = {"throttle": 1.0}
	for i in 1800:
		await _tick(Controls.script_input)
		if trace == "climb" and i % 24 == 0 and i < 480:
			print("    %.1f s %.2f km/h gear %d, brake %.2f hill %.2f clutch %.2f throttle %.2f, back %.2f m" % [i / TICKS, lorry.speed_kmh(), lorry.gear, lorry.in_brake, lorry._hill, lorry.out[Vehicle.O_CLUTCH], lorry.in_throttle, lorry.global_position.z - held])
		back = maxf(back, lorry.global_position.z - held)
	check(back < 0.6 and lorry.speed_kmh() > 12.0, "pulls %.0f t away up an 8 %% climb: rolls back %.2f m, %.0f km/h after 15 s" % [lorry.train_mass() / 1000.0, back, lorry.speed_kmh()])
	lorry.constant_force = Vector3.ZERO
	trailer.constant_force = Vector3.ZERO
	await _reset(110.0)
	var fast := lorry.speed_kmh()
	await _hold(0.7, {"steer": 1.0}, "fast")
	await _hold(1.4, {"steer": -1.0}, "fast")
	await _hold(0.7, {"steer": 1.0}, "fast")
	await _hold(4.0, {}, "fast")
	check(least_up > 0.98 and most_fold < 10.0 and trailer.angular_velocity.length() < 0.02, "a lane change at %.0f km/h: folds %.1f degrees, leans %.1f, then runs straight" % [fast, most_fold, most_lean])

	# Letting go.
	check(not lorry.unhitch(), "it cannot be unhitched on the move")
	trailer.load_up(1.0)
	await _hold(8.0, {"brake": 1.0} if lorry.speed > 1.0 else {})
	lorry.place(Transform3D(Basis.IDENTITY, Vector3(1100.0, 0.0, 1000.0)))
	await _hold(2.0, {})
	top = lorry.global_position.y
	worst = 0.0
	trailer.join(lorry) # asked for once more while it hangs there: one coupling is still all there is
	await _hold(0.5, {})
	var stood := trailer.global_transform
	check(lorry.unhitch() and lorry.trailer == null, "standing, it can")
	for i in 240:
		await _tick({})
		worst = maxf(worst, absf(lorry.global_position.y - top))
	check(worst < 0.06, "the lorry hardly rises when the weight goes (%.0f mm)" % (worst * 1000.0))
	await _hold(6.0, {"throttle": 0.6})
	check(lorry.global_position.z < 985.0 and trailer.global_transform.is_equal_approx(stood), "it drives out from under, and the trailer stays put")
