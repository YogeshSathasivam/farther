class_name PhotoMode
extends UiScreen
## The drive stands still and the camera is free to move for a picture. A panel with the
## lens, the light and the time of day opens beside it.

const MAX_REACH := 80.0

var session: DriveSession
var camera := Camera3D.new()
var _yaw := 0.0
var _pitch := 0.0
var _roll := 0.0
var _fov := 55.0
var _blur := false
var _clean := false # nothing on the screen but the picture
var _looking := false
var _panel: PanelContainer
var _saved := ""
var _saved_time := 0.0
var _flash := 0.0
var _busy := false
var _was_camera: Camera3D


func _build() -> void:
	_slide = Vector2.ZERO
	_was_camera = session.rig.camera
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	session.add_child(camera)
	camera.process_mode = Node.PROCESS_MODE_ALWAYS
	camera.global_transform = _was_camera.global_transform
	camera.near = 0.05
	camera.far = _was_camera.far
	camera.attributes = _was_camera.attributes
	_fov = _was_camera.fov
	var e := camera.global_transform.basis.get_euler(EULER_ORDER_YXZ)
	_pitch = e.x
	_yaw = e.y
	camera.make_current()
	session.hud.hidden_for_photo = true
	var rows := UiKit.vbox(3)
	rows.custom_minimum_size.x = UiKit.px(440.0)
	rows.add_child(UiRow.span("Lens", "", func() -> Variant: return _fov, func(v: float) -> void: _fov = v, 12.0, 100.0, 2.0, func(v: float) -> String: return "%d mm" % int(round(12.0 / tan(deg_to_rad(v * 0.5))))))
	rows.add_child(UiRow.choice("Blur the distance", "", func() -> Variant: return _blur, func(v: Variant) -> void: _blur = v, [[false, "Off"], [true, "On"]]))
	rows.add_child(UiRow.span("Tilt", "", func() -> Variant: return _roll, func(v: float) -> void: _roll = v, -45.0, 45.0, 1.0, func(v: float) -> String: return "%.0f°" % v))
	if _atmos() != null:
		rows.add_child(UiRow.span("Time of day", "", func() -> Variant: return float(_atmos().time_hours), _set_time, 0.0, 23.75, 0.25, UiKit.clock_text))
	_panel = UiKit.panel(rows)
	_panel.visible = false
	add_child(_panel)
	if UiNav.me != null:
		UiNav.me.device_changed.connect(_hints)
	_hints()
	_apply_blur()


func _hints() -> void:
	if _panel.visible:
		hints.show_items([["sides", "CHANGE"], ["y", "CLOSE PANEL"], ["back", "CLOSE PANEL"]])
	elif UiNav.device == "pad":
		hints.show_items([["key:L", "MOVE"], ["key:R", "LOOK"], ["key:LT key:RT", "DOWN AND UP"], ["accept", "TAKE PICTURE"], ["y", "LENS AND LIGHT"], ["x", "HIDE THIS"], ["back", "DRIVE ON"]])
	else:
		hints.show_items([["key:W key:A key:S key:D", "MOVE"], ["key:Q key:E", "DOWN AND UP"], ["arrows", "LOOK"], ["accept", "TAKE PICTURE"], ["key:F", "LENS AND LIGHT"], ["key:H", "HIDE THIS"], ["back", "DRIVE ON"]])


func _place() -> void:
	if _panel != null:
		_panel.position = Vector2(size.x - edge() - _panel.size.x, size.y - 90.0 - _panel.size.y)


func _set_time(hours: float) -> void:
	var a := _atmos()
	if a != null:
		a.time_hours = fposmod(hours, 24.0)
		a._update(0.0)


func _atmos() -> Node:
	var w := session.world
	return w.atmosphere if "atmosphere" in w and w.atmosphere != null else null


func _apply_blur() -> void:
	var a := _atmos()
	if a == null:
		return
	var attr: CameraAttributesPractical = a.attributes
	attr.dof_blur_far_enabled = _blur
	attr.dof_blur_near_enabled = false
	if _blur:
		var d := camera.global_position.distance_to(session.vehicle.global_position)
		attr.dof_blur_far_distance = d + 6.0
		attr.dof_blur_far_transition = maxf(d * 1.5, 12.0)
		attr.dof_blur_amount = 0.09


func close() -> void:
	if leaving:
		return
	_blur = false
	_apply_blur()
	session.hud.hidden_for_photo = false
	_was_camera.make_current()
	camera.queue_free()
	super.close()


func _open_panel(open: bool) -> void:
	UiKit.sound("select" if open else "back")
	_panel.visible = open
	_hints()
	if open:
		_panel.reset_size()
		_place()
		(_panel.get_child(0).get_child(0) as Control).grab_focus()


func back() -> void:
	if _panel.visible:
		_open_panel(false)
	else:
		super.back()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			_looking = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_fov = maxf(12.0, _fov - 3.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_fov = minf(100.0, _fov + 3.0)
	elif event is InputEventMouseMotion and _looking:
		_yaw -= event.relative.x * 0.004
		_pitch = clampf(_pitch - event.relative.y * 0.004, -1.5, 1.5)


func _button(event: InputEvent) -> bool:
	if event.is_action_pressed("menu_y"):
		_open_panel(not _panel.visible)
	elif _panel.visible:
		return false
	elif event.is_action_pressed("ui_accept"):
		take()
	elif event.is_action_pressed("menu_x") or (event is InputEventKey and event.pressed and event.physical_keycode == KEY_H):
		_clean = not _clean
		hints.visible = not _clean
	elif event is InputEventKey and event.pressed and not event.echo and event.is_action("photo"):
		back()
	else:
		return false
	return true


func _key(code: Key) -> float:
	return float(Input.is_physical_key_pressed(code))


func _process(dt: float) -> void:
	if leaving or not is_instance_valid(camera) or not camera.is_inside_tree():
		return
	if session.visual != null and session.visual.driver != null:
		# Nobody wants a picture of the inside of the driver's head.
		var head := session.visual.global_transform * (session.visual.spec["seat"] as Vector3)
		session.visual.driver.seen = DriverArms.Seen.WHOLE if head.distance_to(camera.global_position) > 0.75 else DriverArms.Seen.OWN_EYES
	var move := Vector3.ZERO
	var look := Vector2.ZERO
	if not _panel.visible:
		move = Vector3(_key(KEY_D) - _key(KEY_A), _key(KEY_E) - _key(KEY_Q), _key(KEY_S) - _key(KEY_W))
		look = Vector2(_key(KEY_LEFT) - _key(KEY_RIGHT), _key(KEY_UP) - _key(KEY_DOWN))
		var pad := Controls.gamepad
		if pad >= 0:
			var l := Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y))
			var r := Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y))
			if l.length() > 0.15:
				move += Vector3(l.x, 0.0, l.y)
			if r.length() > 0.15:
				look -= r
			move.y += Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(pad, JOY_AXIS_TRIGGER_LEFT)
	_yaw += look.x * dt * 1.2
	_pitch = clampf(_pitch + look.y * dt * 0.9, -1.5, 1.5)
	var basis := Basis.from_euler(Vector3(_pitch, _yaw, deg_to_rad(_roll)), EULER_ORDER_YXZ)
	var speed := 14.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 4.0
	var pos := camera.global_position + basis * move * speed * dt
	var car := session.vehicle.global_position
	if pos.distance_to(car) > MAX_REACH:
		pos = car + (pos - car).normalized() * MAX_REACH
	var ground := session.rig._ground_height(pos) + 0.2
	pos.y = maxf(pos.y, ground)
	camera.global_transform = Transform3D(basis, pos)
	camera.fov = _fov
	_apply_blur()
	_saved_time = maxf(0.0, _saved_time - dt)
	_flash = maxf(0.0, _flash - dt * 3.0)
	queue_redraw()


func _draw() -> void:
	if _busy:
		return
	if not _clean:
		draw_polygon(PackedVector2Array([Vector2(0, size.y - 120), Vector2(size.x, size.y - 120), size, Vector2(0, size.y)]), PackedColorArray([Color(UiKit.INK, 0.0), Color(UiKit.INK, 0.0), Color(UiKit.INK, 0.8), Color(UiKit.INK, 0.8)]))
		# Corners and thirds, to compose with.
		var m := 44.0
		for c: Array in [[Vector2(m, m), 1, 1], [Vector2(size.x - m, m), -1, 1], [Vector2(m, size.y - m - 46.0), 1, -1], [Vector2(size.x - m, size.y - m - 46.0), -1, -1]]:
			draw_polyline(PackedVector2Array([(c[0] as Vector2) + Vector2(34.0 * c[1], 0), c[0], (c[0] as Vector2) + Vector2(0, 34.0 * c[2])]), Color(UiKit.TEXT, 0.8), 2.0)
		for i: float in [1.0 / 3.0, 2.0 / 3.0]:
			draw_line(Vector2(size.x * i, m), Vector2(size.x * i, size.y - m - 46.0), Color(1, 1, 1, 0.13), 1.0)
			draw_line(Vector2(m, size.y * i), Vector2(size.x - m, size.y * i), Color(1, 1, 1, 0.13), 1.0)
		UiIcons.draw(self, "camera", Vector2(m + 34.0, m + 32.0), 28.0, UiKit.ACCENT)
		UiKit.write_mid(self, "bold", m + 60.0, m + 32.0, "PHOTO MODE", UiKit.fs(18), UiKit.TEXT)
	if _saved_time > 0.0:
		var w := UiKit.text_width("strong", _saved, UiKit.fs(16)) + 40.0
		draw_rect(Rect2((size.x - w) * 0.5, 52.0, w, 40.0), Color(UiKit.INK, 0.8))
		draw_rect(Rect2((size.x - w) * 0.5, 90.0, w, 2.0), UiKit.ACCENT)
		UiKit.write_mid(self, "strong", 0.0, 72.0, _saved, UiKit.fs(16), UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, size.x)
	if _flash > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, _flash * 0.7))


## Saves the view without any writing on it.
func take() -> void:
	if _busy:
		return
	_busy = true
	visible = false
	if DisplayServer.window_can_draw():
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
	else:
		RenderingServer.force_draw(false)
		RenderingServer.force_draw(false)
	var img := get_viewport().get_texture().get_image()
	var dir := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if dir == "" or Settings.sandbox:
		dir = ProjectSettings.globalize_path("user://photos") if not Args.has("out") else ProjectSettings.globalize_path("res://").path_join(Args.text("out", "tests/output"))
	else:
		dir = dir.path_join("Farther")
	DirAccess.make_dir_recursive_absolute(dir)
	var stamp := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	var path := dir.path_join("farther_%s.png" % stamp)
	var err := img.save_png(path)
	_saved = ("Saved to " + path) if err == OK else "The picture could not be saved to " + dir
	if Album.current != null and session.world != null:
		var page := Album.current.offer(img, camera.global_position.x + Album.current.world.origin_x, camera.global_position.z + Album.current.world.origin_z)
		if page != "":
			_saved = "On the page of %s in the album. %s" % [page, _saved]
	_saved_time = 6.0
	_flash = 1.0
	visible = true
	_busy = false
