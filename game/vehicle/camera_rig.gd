class_name CameraRig
extends Node3D
## The player's cameras: chase, far chase, bonnet, cockpit, bumper and a free
## orbit. Follows the car smoothly between physics ticks.

const MODES := ["Chase", "Far chase", "Bonnet", "Cockpit", "Bumper", "Orbit"]

var vehicle: Vehicle
var mode := 0
var camera := Camera3D.new()
var base_fov := 62.0
var orbit_angle := 0.6
var orbit_pitch := 0.25
var orbit_distance := 7.5
var shake := 0.0
var blur: SpeedBlur

var _pos := Vector3.ZERO
var _look_dir := Vector3.FORWARD
var _look_side := 0.0
var _g_offset := Vector3.ZERO
var _last_vel := Vector3.ZERO
var _noise_t := 0.0
var _snap := true
var _dragging := false


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.near = 0.08
	camera.far = 24000.0
	add_child(camera)
	camera.make_current()
	Controls.action.connect(func(name: String) -> void:
		if name == "camera":
			set_mode((mode + 1) % MODES.size()))
	base_fov = Settings.v("graphics/fov")
	mode = clampi(int(Settings.v("drive/camera")), 0, MODES.size() - 1)
	Settings.changed.connect(func(key: String) -> void:
		if key == "graphics/fov":
			base_fov = Settings.v("graphics/fov")
		elif key == "drive/camera":
			var want := clampi(int(Settings.v("drive/camera")), 0, MODES.size() - 1)
			if want != mode:
				mode = want
				_snap = true)


func set_mode(m: int) -> void:
	mode = m
	_snap = true
	Settings.put("drive/camera", m)


func attach(v: Vehicle) -> void:
	vehicle = v
	_snap = true


func snap() -> void:
	_snap = true


func _unhandled_input(event: InputEvent) -> void:
	if mode != 5:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_distance = maxf(2.5, orbit_distance * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_distance = minf(60.0, orbit_distance * 1.1)
	elif event is InputEventMouseMotion and _dragging:
		orbit_angle -= event.relative.x * 0.006
		orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.004, -0.05, 1.4)


func _process(dt: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	dt = minf(dt, 0.1)
	var xf := vehicle.get_global_transform_interpolated()
	var spec := vehicle.spec
	var vel := vehicle.linear_velocity
	var speed := vel.length()
	var fwd := -xf.basis.z
	var up := xf.basis.y
	var length: float = spec["length"]
	var height: float = spec["height"]
	var look_target := Controls.look
	_look_side = lerpf(_look_side, look_target, clampf(dt * 8.0, 0.0, 1.0))
	var back := Controls.look_back
	var fov := base_fov
	_noise_t += dt

	# Acceleration leans the view a little, like a head on a neck.
	var accel := (vel - _last_vel) / maxf(dt, 0.001)
	_last_vel = vel
	var local_accel := xf.basis.inverse() * accel
	local_accel = local_accel.limit_length(25.0)
	_g_offset = _g_offset.lerp(Vector3(-local_accel.x * 0.004, -local_accel.y * 0.002, -local_accel.z * 0.004), clampf(dt * 5.0, 0.0, 1.0))

	match mode:
		0, 1:
			var dist := length * (1.25 if mode == 0 else 2.0) + 1.6
			var rise := height * (0.72 if mode == 0 else 1.05) + 0.55
			# Follow where the car is going more than where it points, so slides show.
			var flat_vel := Vector3(vel.x, 0.0, vel.z)
			var flat_fwd := Vector3(fwd.x, 0.0, fwd.z).normalized()
			var dir := flat_fwd
			if flat_vel.length() > 3.0 and flat_vel.dot(flat_fwd) > 0.0:
				dir = flat_fwd.lerp(flat_vel.normalized(), 0.45).normalized()
			if back:
				dir = -dir
			elif absf(_look_side) > 0.01:
				dir = dir.rotated(Vector3.UP, -_look_side * 1.35)
			_look_dir = dir if _snap else _look_dir.slerp(dir, clampf(dt * (4.5 if not back else 14.0), 0.0, 1.0)).normalized()
			var focus := xf.origin + Vector3.UP * (height * 0.62)
			var want := focus - _look_dir * dist + Vector3.UP * rise
			# Pull back slightly under acceleration and with speed.
			want -= _look_dir * clampf(speed * 0.012, 0.0, 1.1)
			_pos = want if _snap else _pos.lerp(want, clampf(dt * 14.0, 0.0, 1.0))
			var ground_clear := _ground_height(_pos) + 0.35
			if _pos.y < ground_clear:
				_pos.y = ground_clear
			camera.global_position = _pos
			camera.look_at(focus + _look_dir * (length * 0.9) + Vector3.UP * 0.15, Vector3.UP)
			fov = base_fov + clampf(speed * 0.14, 0.0, 14.0)
		2:
			var p := xf * Vector3(0.0, height * 0.86, -length * 0.08)
			_place_fixed(xf, p, fwd, up, back, 0.0)
			fov = base_fov + clampf(speed * 0.08, 0.0, 8.0)
		3:
			var seat: Vector3 = spec["seat"]
			var p := xf * (seat + _g_offset)
			_place_fixed(xf, p, fwd, up, back, 1.0)
			fov = base_fov + 6.0 + clampf(speed * 0.05, 0.0, 5.0)
		4:
			var p := xf * Vector3(0.0, float(spec["clearance"]) + 0.32, -length * 0.5 + 0.15)
			_place_fixed(xf, p, fwd, up, back, 0.0)
			fov = base_fov + 4.0 + clampf(speed * 0.1, 0.0, 10.0)
		5:
			var focus := xf.origin + Vector3.UP * (height * 0.5)
			var dir := Vector3(sin(orbit_angle) * cos(orbit_pitch), sin(orbit_pitch), cos(orbit_angle) * cos(orbit_pitch))
			var p := focus + dir * orbit_distance
			var ground_clear := _ground_height(p) + 0.25
			if p.y < ground_clear:
				p.y = ground_clear
			camera.global_position = p
			camera.look_at(focus, Vector3.UP)
			fov = base_fov - 14.0

	# A little life: vibration that grows with speed and rough ground.
	if mode != 5:
		var rough := (shake + clampf(speed / 90.0, 0.0, 1.0) * 0.25) * float(Settings.v("ui/camera_shake"))
		if rough > 0.01:
			var n := Vector3(sin(_noise_t * 37.0) + sin(_noise_t * 61.3), sin(_noise_t * 43.7) + sin(_noise_t * 71.1), 0.0) * 0.0009 * rough
			camera.rotate_object_local(Vector3.RIGHT, n.y)
			camera.rotate_object_local(Vector3.UP, n.x)
	shake = maxf(0.0, shake - dt * 3.0)
	_update_blur(speed)
	camera.fov = lerpf(camera.fov, fov, clampf(dt * 4.0, 0.0, 1.0)) if not _snap else fov
	_snap = false


func _place_fixed(xf: Transform3D, p: Vector3, fwd: Vector3, up: Vector3, back: bool, steer_look: float) -> void:
	var dir := fwd
	var yaw := -_look_side * 1.25
	if steer_look > 0.0:
		# Glance into the corner a little.
		yaw -= vehicle.in_steer * 0.16 * clampf(absf(vehicle.speed) / 15.0, 0.0, 1.0)
	if back:
		yaw = PI
	dir = dir.rotated(up, yaw)
	camera.global_transform = Transform3D(Basis.looking_at(dir, up), p)


func _ground_height(p: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 30.0, p - Vector3.UP * 30.0, 1)
	var hit := space.intersect_ray(q)
	return hit["position"].y if not hit.is_empty() else -1e9


## Motion blur grows with speed, and is gentler from inside the car where the dashboard fills the edges.
func _update_blur(speed: float) -> void:
	var want: bool = Settings.v("graphics/motion_blur") and String(Settings.v("graphics/preset")) != "low" and not Args.has("no-blur")
	if want and blur == null and RenderingServer.get_rendering_device() != null:
		blur = SpeedBlur.new()
		var comp := Compositor.new()
		comp.compositor_effects = [blur]
		camera.compositor = comp
	if blur == null:
		return
	var amount := clampf((speed * 3.6 - 90.0) / 220.0, 0.0, 1.0) * 0.075
	if mode == 2 or mode == 3:
		amount *= 0.45
	if not want or get_tree().paused or not camera.current:
		amount = 0.0
	blur.strength = amount
