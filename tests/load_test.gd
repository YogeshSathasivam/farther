extends Node
## Begins a drive the way a player does, with the loading screen, and checks that it is never stuck, that
## no frame on the way is long, that everything is there when the screen lifts, and that jumps are hidden.
## On a busy computer the wall clock says little: other programs take the processor away for whole frames. So the test
## first and last asks how much of it they take. If hardly any, every long frame counts; else only those in which the
## game itself worked, or waited for its own threads, for so long, and the others are printed.
##   godot --headless --path . res://tests/load_test.tscn -- --slowly

const Pace := preload("res://tests/pace.gd")
var LONG := 50.0 * Pace.of_machine() # ms
const FEW := 4 # frames that may be longer: other programs share the computer
var NEVER := 160.0 * Pace.of_machine()
const CALM := 0.08 # share of the time that other programs may take before the wall clock is no use

var failures := 0
var main: Node
var _last := 0
var _probe := FrameProbe.new() # says what a long frame was busy with
var _gaps: Array = [] # [ms, what was being done, ms at work]
var _last_own := 0
var _taken := 0.0 # share of the time that other programs took


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	set_process(false)
	add_child(_probe)
	_probe.limit = Args.number("spikes", LONG)
	_probe.where = _doing
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _process(_dt: float) -> void:
	var now := Time.get_ticks_usec()
	var ms := (now - _last) / 1000.0
	_last = now
	var own := _own_work()
	if ms > LONG:
		_gaps.append([snappedf(ms, 1.0), _doing(), snappedf((own - _last_own) / 1000.0, 1.0)])
	_last_own = own


## Time in which the main thread worked, or waited for the threads that make the land: both are the game's own fault.
static func _own_work() -> int:
	return OwnTime.usec() + OwnTime.waited()


## Works for a third of a second and tells how much longer that took.
func _share_taken() -> float:
	var from := Time.get_ticks_usec()
	var own := _own_work()
	while Time.get_ticks_usec() - from < 330000:
		pass
	return 1.0 - float(_own_work() - own) / (Time.get_ticks_usec() - from)


## What the player sees at the moment.
func _doing() -> String:
	if not is_instance_valid(main):
		return "closing"
	if main.loading != null:
		return main.loading.stage
	var s: DriveSession = main.session
	return "in the dark" if s != null and s.fader != null and s.fader._rect.color.a > 0.95 else "in sight"


func _watch(on: bool) -> void:
	if on:
		_taken = _share_taken()
	_last = Time.get_ticks_usec()
	_last_own = _own_work()
	set_process(on)
	if on:
		_probe.reset()


func _even(what: String) -> void:
	_watch(false)
	_taken = maxf(_taken, _share_taken())
	if _taken > CALM:
		print("        other programs take %d %% of the time; by the clock on the wall: %s" % [_taken * 100.0, _gaps])
		_gaps = _gaps.filter(func(g: Array) -> bool: return g[2] > LONG)
		for g: Array in _gaps:
			g[0] = g[2]
	var worst := 0.0
	for g: Array in _gaps:
		worst = maxf(worst, g[0])
	var seen := _gaps.filter(func(g: Array) -> bool: return g[1] == "in sight")
	check(seen.is_empty() or (seen.size() == 1 and float(seen[0][0]) < 2.0 * LONG), "%s: %d of them where the player sees it" % [what, seen.size()])
	check(_gaps.size() <= FEW and worst < NEVER, "%s: %d frames over %d ms, the longest %d %s" % [what, _gaps.size(), LONG, worst, _gaps])
	for line in _probe.slow:
		print("        ", line)
	_gaps.clear()


## How much of a part of the screen is white.
func _white(part: Rect2) -> float:
	var img := get_viewport().get_texture().get_image()
	var k := Vector2(img.get_size()) / get_viewport().get_visible_rect().size
	var n := 0
	var all := 0
	for y in range(int(part.position.y * k.y), int(part.end.y * k.y), 2):
		for x in range(int(part.position.x * k.x), int(part.end.x * k.x), 2):
			var c := img.get_pixel(x, y)
			all += 1
			if minf(c.r, minf(c.g, c.b)) > 0.8:
				n += 1
	return float(n) / maxf(all, 1.0)


## The page before a drive has a photograph for every place: neither opening it nor going through them may stop it.
func _set_up() -> void:
	var longest := 0.0
	while main._moving: # the title is still coming up
		await get_tree().process_frame
	main.open_setup()
	var last := Time.get_ticks_usec()
	for i in 90:
		if i >= 30 and i % 10 == 0:
			UiNav.press("ui_right")
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		longest = maxf(longest, (now - last) / 1000.0)
		last = now
	check(main.overlay is DriveSetup and longest < 300.0 * Pace.of_machine(), "the page before a drive opens and shows place after place, the longest picture %d ms" % longest)
	if DisplayServer.get_name() != "headless":
		await get_tree().create_timer(0.5).timeout
		check(UiPictures.named(UiPictures.place_name(int(Settings.base("world/start")))).get_width() > 480, "with the large photograph behind it")


func _handed_in(_n: int, given: Array) -> void:
	given[0] = true


func _run() -> void:
	main = load("res://game/main.tscn").instantiate()
	main.heedless = true
	add_child(main)
	while main.menu == null:
		await get_tree().process_frame
	for i in 30:
		await get_tree().process_frame
	await _set_up()
	Settings.put_base("world/start", int(Args.number("start", 0)))
	Settings.put_base("world/time", Args.number("hour", float(Settings.base("world/time"))))
	_watch(true)
	main.begin_drive({"scene": "world", "vehicle": "coupe"})
	var began := Time.get_ticks_msec()
	var shown := 0.0
	var back := false
	var white := -1.0
	var held := false # a picture that nobody holds any more is drawn as a white box
	var seen := DisplayServer.get_name() != "headless" # without a window there is no picture to look at
	while main.loading != null and Time.get_ticks_msec() - began < 60000 * Pace.of_machine():
		await get_tree().process_frame
		if main.loading != null:
			back = back or main.loading._shown < shown - 0.0001
			shown = main.loading._shown
			if shown > 0.97:
				var logo := main.loading.get("_logo") as Texture2D
				held = logo != null and logo.get_width() > 0 and ResourceLoader.has_cached(logo.resource_path)
				if white < 0.0 and seen:
					white = _white(main.loading.logo_rect())
	check(main.loading == null, "the loading screen lifted after %.1f s" % ((Time.get_ticks_msec() - began) / 1000.0))
	_even("loading")
	check(held, "the loading screen still holds the picture of the name at the end")
	if seen:
		check(white > 0.03 and white < 0.7, "the name is still a name at the end of loading, not a white box: %.2f of it is white" % white)
	check(not back and shown > 0.95, "the bar only went forward, to the end")
	var s: DriveSession = main.session
	check(s != null and Controls.enabled, "the drive has begun")
	# Small jobs come and go all through a drive, so what is being worked on is named, and has a moment to end.
	var report: Dictionary = s.world.ready_report()
	var busy: PackedStringArray = s.world.jobs.names()
	var from := Time.get_ticks_msec()
	while not s.world.is_ready() and Time.get_ticks_msec() - from < 500 * Pace.of_machine():
		await get_tree().process_frame
	check(s.world.is_ready(), "all is there: %s, at work on %s for %d ms" % [report, busy, Time.get_ticks_msec() - from])
	# A part of the world that says it is not finished holds the gate back.
	var waiting := [0.0]
	s.world.add_ready("test", func() -> float: return waiting[0])
	check(not s.world.is_ready(), "a part that is not ready holds the drive back")
	waiting[0] = 1.0
	check(float(s.world.ready_report()["test"]) >= 1.0, "until it is")
	# One long job is enough: all the houses of a town are one job until they are planned. Talk is not waited for.
	var jobs: JobQueue = s.world.jobs
	var given := [false]
	jobs.add(-1e9, func() -> int:
		OS.delay_msec(300)
		return 1, _handed_in.bind(given))
	check(jobs.needed() and not s.world.is_ready(), "a single job that belongs to the country holds it back too")
	while not given[0]:
		await get_tree().process_frame
	while jobs.busy():
		await get_tree().process_frame
	check(JobQueue._passes(Callable(Voices, "_speak")) and not JobQueue._passes(Callable(TerrainStreamer, "_build")), "but not talk")
	# A reset and a jump of some kilometres, both in the dark.
	for i in 60:
		await get_tree().physics_frame
	_watch(true)
	var was: Vector3 = s.vehicle.global_position
	s.driver.reset_by.call()
	check(s.moving, "a reset goes dark first")
	while s.moving or s.fader.dark():
		await get_tree().process_frame
	check(s.vehicle.global_position.distance_to(was) < 60.0, "a reset ends near by")
	var there := Vector3(s.world.origin_x + 4000.0, 0.0, s.world.origin_z)
	await s.take(s.world.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, there), Vector3.FORWARD, 3000.0), "bus" if VehicleSpecs.ORDER.has("bus") else "truck")
	var done: Dictionary = s.world.ready_report()
	check(s.world.is_ready() and s.vehicle.spec_id != "coupe", "another vehicle, kilometres away, with the country finished before it is seen %s" % done)
	while s.fader.dark():
		await get_tree().process_frame
	for i in 60:
		await get_tree().physics_frame
	var g: float = s.world.ground_at(s.vehicle.global_position)
	check(absf(s.vehicle.global_position.y - g) < 2.5, "standing on the ground there")
	_even("jumping")
	# Another window comes to the front in the middle of a jump: the pause waits until the country is finished.
	main.heedless = false
	there = Vector3(s.world.origin_x, 0.0, s.world.origin_z + 4000.0)
	s.take(s.world.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, there), Vector3.FORWARD, 3000.0))
	while s.fader._rect.color.a < 0.95:
		await get_tree().process_frame
	main.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	main.heedless = true
	from = Time.get_ticks_msec()
	check(not get_tree().paused, "a pause in the middle of a jump waits")
	while main.pause == null and Time.get_ticks_msec() - from < 20000 * Pace.of_machine():
		await get_tree().process_frame
	check(main.pause != null and get_tree().paused and float(s.world.ready_report()["land"]) >= 1.0, "and comes when the country is there: %.1f s, %s" % [(Time.get_ticks_msec() - from) / 1000.0, s.world.ready_report()])
	print("load test: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	main.queue_free()
	await get_tree().process_frame
	get_tree().quit(1 if failures > 0 else 0)
