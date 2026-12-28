extends Node
## Walks the guided wheel setup with the simulated wheel, then repeats it with
## the pedals wired the way SDL reports them on macOS and with the force
## direction reversed, to check that setup copes with both.
##   godot --headless --fixed-fps 30 --path . res://tests/wheel_setup_test.tscn

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func wait(seconds: float) -> void:
	for i in int(seconds * 120.0):
		await get_tree().physics_frame


func _run() -> void:
	await get_tree().process_frame
	Settings.reset_section("wheel")
	Controls.use_simulated_wheel(true)
	var w: SimWheel = Controls.sim_wheel
	var screen := WheelTest.new()
	get_tree().root.add_child(screen)
	await wait(0.3)
	screen._begin_step(0)
	await wait(0.6)
	# Steering sweep.
	w.hands_grip = 1.0
	w.hands_target_deg = -450.0
	await wait(2.5)
	w.hands_target_deg = 450.0
	await wait(4.0)
	w.hands_target_deg = 0.0
	check(screen.step == 1, "steering sweep recognised")
	await wait(2.0)
	# Pedals, one at a time.
	for pedal in ["throttle", "brake", "clutch"]:
		await wait(0.6)
		w.set(pedal, 1.0)
		await wait(0.5)
		w.set(pedal, 0.0)
		await wait(0.5)
	check(screen.step == 4, "three pedals recognised")
	check(Settings.v("wheel/throttle_axis") == 1 and Settings.v("wheel/brake_axis") == 2 and Settings.v("wheel/clutch_axis") == 3, "pedal axes assigned 1, 2, 3")
	check(Settings.v("wheel/throttle_invert") == true, "pedals read as resting high")
	# Paddles.
	await wait(0.5)
	w.press(4, true)
	await wait(0.1)
	w.press(4, false)
	await wait(0.5)
	w.press(5, true)
	await wait(0.1)
	w.press(5, false)
	await wait(0.5)
	check(Settings.v("wheel/btn_shift_up") == 4 and Settings.v("wheel/btn_shift_down") == 5, "paddles assigned")
	# Shifter.
	w.shifter_gear = 1
	await wait(0.3)
	w.shifter_gear = 0
	await wait(0.2)
	w.shifter_gear = -1
	await wait(0.3)
	w.shifter_gear = 0
	check(Settings.v("wheel/has_shifter") == "yes" and Settings.v("wheel/btn_gear_1") == 12 and Settings.v("wheel/btn_reverse") == 18, "shifter found")
	# Force direction: hands off, see which way the rim goes.
	check(screen.step == 7, "reached the force test")
	w.hands_grip = 0.0
	w.angle_deg = 0.0
	w.velocity = 0.0
	screen._pulse(0.4)
	await wait(0.7)
	check(w.angle_deg > 20.0, "a push right turns the rim right (%.0f deg)" % w.angle_deg)
	screen._force_answer("right")
	await wait(0.5)
	screen._feel_answer("both")
	await wait(0.3)
	# Half a turn, on a wheel that turns less than the game was told.
	w.really = 540.0
	w.hands_grip = 1.0
	w.hands_target_deg = 178.0
	await wait(1.5)
	w.press(3, true)
	await wait(0.1)
	w.press(3, false)
	check(int(Settings.v("wheel/range")) == 540, "held upside down: finds that it turns 540 degrees (%d)" % int(Settings.v("wheel/range")))
	w.really = 0.0
	w.hands_target_deg = 0.0
	await wait(0.3)
	w.press(9, true)
	await wait(0.1)
	w.press(9, false)
	await wait(0.2)
	check(int(Settings.v("wheel/btn_range")) == 9, "a button for the lorry's ranges")
	check(Settings.v("wheel/tested") == true, "setup marked complete")
	var report := screen.report_text()
	check(report.contains("Simulated G29") and report.contains("throttle: axis 1") and report.contains("force_right: right"), "report lists the device and results")
	screen.queue_free()

	print("A wheel whose force is wired backwards")
	Settings.put("wheel/ffb_invert", false)
	screen = WheelTest.new()
	get_tree().root.add_child(screen)
	await wait(0.3)
	screen._begin_step(7)
	await wait(1.2)
	# Pretend the wheel went left and the player says so.
	screen._force_answer("left")
	check(Settings.v("wheel/ffb_invert") == true, "answering 'left' reverses the force direction")
	screen._force_answer("right")
	check(screen.step == 8, "then moves on")
	screen.queue_free()

	Settings.reset_section("wheel")
	Controls.use_simulated_wheel(false)
	Controls.sim_wheel = null
	print("WHEEL SETUP TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
