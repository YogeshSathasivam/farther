class_name PhotoMode
extends Control
## The drive stands still and the camera is free to move for a picture.

signal closed

const MAX_REACH := 80.0

var session: DriveSession
var camera := Camera3D.new()
var _yaw := 0.0
var _pitch := 0.0
var _fov := 55.0
var _blur := false
var _help := true
var _looking := false
var _label: Label
var _saved := ""
var _saved_time := 0.0
var _busy := false
var _was_camera: Camera3D
var _old_dof := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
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
	_label = UiKit.label("", false, 15)
	_label.position = Vector2(20, 16)
	_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_label.add_theme_constant_override("outline_size", 5)
	_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	add_child(_label)
	_apply_blur()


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
	_blur = false
	_apply_blur()
	session.hud.hidden_for_photo = false
	_was_camera.make_current()
	camera.queue_free()
	closed.emit()
	queue_free()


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


func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var handled := true
	match event.physical_keycode:
		KEY_ESCAPE, KEY_P:
			close()
		KEY_SPACE, KEY_ENTER:
			take()
		KEY_F:
			_blur = not _blur
		KEY_H:
			_help = not _help
		KEY_T, KEY_G:
			var a := _atmos()
			if a != null:
				a.time_hours = fposmod(float(a.time_hours) + (0.25 if event.physical_keycode == KEY_T else -0.25), 24.0)
				a._update(0.0)
		_:
			handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _process(dt: float) -> void:
	if not is_instance_valid(camera) or not camera.is_inside_tree():
		return
	var move := Vector3(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)), float(Input.is_physical_key_pressed(KEY_E)) - float(Input.is_physical_key_pressed(KEY_Q)), float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	_yaw += (float(Input.is_physical_key_pressed(KEY_LEFT)) - float(Input.is_physical_key_pressed(KEY_RIGHT))) * dt * 1.2
	_pitch = clampf(_pitch + (float(Input.is_physical_key_pressed(KEY_UP)) - float(Input.is_physical_key_pressed(KEY_DOWN))) * dt * 0.9, -1.5, 1.5)
	var basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0), EULER_ORDER_YXZ)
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
	var text := ""
	if _help and not _busy:
		text = "Photo mode\nW A S D move, Q and E down and up, Shift faster.  Drag or arrow keys to look.  Mouse wheel to zoom.\nT and G change the time of day.  F blurs the distance.  H hides this.  Space takes the picture.  Escape goes back."
	if _saved_time > 0.0 and not _busy:
		text += ("\n" if text != "" else "") + _saved
	_label.text = text


## Saves the view without any writing on it.
func take() -> void:
	if _busy:
		return
	_busy = true
	_label.text = ""
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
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
	_saved_time = 6.0
	_busy = false
