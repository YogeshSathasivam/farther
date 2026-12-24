extends Node
## Looking round with the mouse, and who has the mouse when: free turns without end in every view, the glide
## back to the road, and the pointer handed back in every menu. Runs without a window and never touches the
## real mouse.
##   tools/godot_run.sh 90 --headless --fixed-fps 60 res://tests/look_test.tscn

var failures := 0
var main: Node


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	for i in int(seconds * 60.0):
		await get_tree().process_frame


func _move(pixels: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.relative = pixels
	e.screen_relative = pixels
	get_viewport().push_input(e)


func _button(index: MouseButton, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = index
	e.pressed = down
	get_viewport().push_input(e)


func _use(want: Pointer.Use, when: String) -> void:
	await _wait(0.1)
	check(Pointer.me.use == want, "%s the mouse is %s" % [when, ["free, with an arrow", "hidden", "hidden and looks round"][want]])


func _run() -> void:
	await get_tree().process_frame
	check(not Pointer.may_touch(), "an automated run never takes the mouse")
	main = load("res://game/main.tscn").instantiate()
	get_tree().root.add_child(main)
	await _wait(0.3)
	await _use(Pointer.Use.SHOWN, "in the menus")
	main.start_drive({"scene": "track", "vehicle": "coupe"})
	await _use(Pointer.Use.LOOK, "driving,")
	main._pause()
	await _use(Pointer.Use.SHOWN, "on the pause screen")
	main.open_settings()
	await _use(Pointer.Use.SHOWN, "in the settings over a drive")
	main.overlay.vanish()
	main.overlay.closed.emit()
	await _use(Pointer.Use.SHOWN, "back on the pause screen")
	main._resume()
	await _use(Pointer.Use.LOOK, "driving on,")
	check(Pointer.wanted(true, false, false) == Pointer.Use.SHOWN, "with another program in front the mouse is let go")
	check(Pointer.wanted(false, true, true) == Pointer.Use.HIDDEN, "in a menu worked with keys the arrow can be put away")

	var rig: CameraRig = main.session.rig
	var car: Vehicle = main.session.vehicle
	for mode in [0, 1, 2, CameraRig.COCKPIT, 4]:
		rig.set_mode(mode)
		await _wait(0.2)
		for way: float in [1.0, -1.0]:
			rig.look_ahead()
			await _wait(0.1)
			var gone := 0.0
			var last := rig.camera.global_transform.basis.get_euler().y
			var last_yaw := 0.0
			var worst := 0.0
			for i in 300:
				_move(Vector2(40.0 * way, 0.0))
				await get_tree().process_frame
				var now := rig.camera.global_transform.basis.get_euler().y
				var step := angle_difference(last, now)
				gone += step
				worst = maxf(worst, absf(step))
				last = now
			check(gone * -way > TAU * 3.0 and worst < 0.35, "%s: %.1f full turns to the %s with nothing in the way" % [CameraRig.MODES[mode], absf(gone) / TAU, "right" if way > 0.0 else "left"])
			await _wait(0.5)
			last_yaw = rig.camera.global_transform.basis.get_euler().y
			await _wait(3.0)
			check(absf(angle_difference(last_yaw, rig.camera.global_transform.basis.get_euler().y)) < 0.01, "%s: standing still, it stays where it was left" % CameraRig.MODES[mode])
	for i in 200:
		_move(Vector2(0.0, 60.0))
	await _wait(0.5)
	check(rig.looking().y < 1.3, "looking down stops at a sensible angle")

	# On the move it goes home, the short way.
	rig.set_mode(CameraRig.COCKPIT)
	Controls.script_input = {"throttle": 0.6, "brake": 0.0, "steer": 0.0}
	await _wait(3.0)
	rig.look_ahead()
	for i in 100:
		_move(Vector2(-16.0, 0.0)) # a bit more than half a turn to the left
		await get_tree().process_frame
	var left_at := rig.looking().x
	check(left_at > PI and left_at < TAU, "looking %.0f degrees to the left" % rad_to_deg(left_at))
	await _wait(1.0)
	check(absf(rig.looking().x - left_at) < 0.4, "it waits a moment before it goes home")
	var before := rig.looking().x
	var total := 0.0
	var quickest := 0.0
	for i in 260:
		await get_tree().process_frame
		var step := angle_difference(before, rig.looking().x)
		total += step
		quickest = maxf(quickest, absf(step) * 60.0)
		before = rig.looking().x
	check(absf(rig.looking().x) < 0.03, "then it glides back to the road (%.1f degrees off)" % rad_to_deg(rig.looking().x))
	check(total > 0.0 and total < PI, "by the short way round (%.0f degrees), at %.0f degrees a second at most" % [rad_to_deg(total), rad_to_deg(quickest)])
	Settings.put_base("mouse/return", false)
	_move(Vector2(300.0, 0.0))
	await _wait(4.0)
	check(absf(rig.looking().x) > 0.5, "with the return switched off it stays")
	Settings.put_base("mouse/look", "hold")
	rig.look_ahead()
	_move(Vector2(300.0, 0.0))
	await _wait(0.3)
	check(absf(rig.looking().x) < 0.01, "set to look with a button, moving alone does nothing")
	_button(MOUSE_BUTTON_RIGHT, true)
	_move(Vector2(300.0, 0.0))
	await _wait(0.3)
	_button(MOUSE_BUTTON_RIGHT, false)
	check(absf(rig.looking().x) > 0.5, "with the button held it looks round")
	rig.set_mode(CameraRig.ORBIT)
	var far := rig.orbit_distance
	_button(MOUSE_BUTTON_WHEEL_UP, true)
	check(rig.orbit_distance < far, "the wheel still brings the free view closer")
	print("LOOK TEST ", "PASSED" if failures == 0 else "FAILED (%d)" % failures)
	get_tree().quit(1 if failures > 0 else 0)
