class_name CameraRig
extends Node3D
## The player's cameras: chase, far chase, bonnet, cockpit, bumper and a free orbit.
## Everything is worked out relative to the car as it is drawn this very frame, and only
## the offsets are smoothed. Nothing chases the car through the world, so nothing can judder.

const MODES := ["Chase", "Far chase", "Bonnet", "Cockpit", "Bumper", "Orbit"]
const COCKPIT := 3
const ORBIT := 5

var vehicle: Vehicle
var mode := 0
var camera := Camera3D.new()
var base_fov := 62.0
var orbit_angle := 0.6
var orbit_pitch := 0.25
var orbit_distance := 7.5
var shake := 0.0
var blur: SpeedBlur

var _snap := true
var _dragging := false
# Smoothed motion of the car, gathered on physics ticks so it does not depend on the frame rate.
var _accel := Vector3.ZERO # in the car's own axes, m/s2
var _last_vel := Vector3.ZERO
var _last_id := 0
# Chase state
var _yaw := 0.0
var _yaw_speed := 0.0
var _pitch := 0.0
var _height := 0.0 # smoothed height of the car
var _pull := 0.0 # how far the camera has been left behind by acceleration
var _sway := 0.0
var _arm := 6.0
var _peek := 0.0 # looking round with the mouse, radians
var _peek_pitch := 0.0
var _peek_wait := 0.0
var _look_side := 0.0
var _behind := 0.0
# Head in the cockpit
var _head := Vector3.ZERO
var _head_speed := Vector3.ZERO
var _glance := 0.0
var _noise := FastNoiseLite.new()
var _time := 0.0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.near = 0.06
	camera.far = 24000.0
	add_child(camera)
	camera.make_current()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.frequency = 1.0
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


## True when the camera sits inside the car, for sound and for hiding things.
func inside() -> bool:
	return mode == COCKPIT


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_distance = maxf(2.5, orbit_distance * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_distance = minf(60.0, orbit_distance * 1.1)
	elif event is InputEventMouseMotion and _dragging:
		if mode == ORBIT:
			orbit_angle -= event.relative.x * 0.006
			orbit_pitch = clampf(orbit_pitch + event.relative.y * 0.004, -0.05, 1.4)
		else:
			_peek = clampf(_peek - event.relative.x * 0.005, -PI, PI)
			_peek_pitch = clampf(_peek_pitch + event.relative.y * 0.003, -0.35, 0.7)
			_peek_wait = 1.2


func _physics_process(dt: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	var vel := vehicle.linear_velocity
	if _last_id != vehicle.get_instance_id() or (vel - _last_vel).length() > 12.0:
		_last_id = vehicle.get_instance_id()
		_last_vel = vel
	var raw := vehicle.global_transform.basis.inverse() * ((vel - _last_vel) / dt)
	_last_vel = vel
	_accel = _accel.lerp(raw.limit_length(30.0), 1.0 - exp(-7.0 * dt))


static func _ease(rate: float, dt: float) -> float:
	return 1.0 - exp(-rate * dt)


func _process(dt: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	dt = clampf(dt, 0.0001, 0.05)
	_time += dt
	var xf := vehicle.get_global_transform_interpolated()
	var speed := absf(vehicle.speed)
	_look_side = lerpf(_look_side, Controls.look, _ease(8.0, dt))
	_behind = lerpf(_behind, 1.0 if Controls.look_back else 0.0, _ease(16.0, dt))
	if not _dragging:
		_peek_wait -= dt
		if _peek_wait <= 0.0:
			_peek = lerpf(_peek, 0.0, _ease(4.0, dt))
			_peek_pitch = lerpf(_peek_pitch, 0.0, _ease(4.0, dt))
	var fov := base_fov
	match mode:
		0, 1:
			fov = _chase(xf, speed, dt)
		ORBIT:
			fov = _orbit(xf)
		_:
			fov = _on_board(xf, speed, dt)
	if mode != ORBIT:
		_add_shake(speed)
	shake = maxf(0.0, shake - dt * 3.0)
	_update_blur(speed)
	camera.fov = fov if _snap else lerpf(camera.fov, fov, _ease(5.0, dt))
	_snap = false


func _chase(xf: Transform3D, speed: float, dt: float) -> float:
	var spec := vehicle.spec
	var length: float = spec["length"]
	var height: float = spec["height"]
	var far := mode == 1
	var fwd := -xf.basis.z
	var vel := vehicle.linear_velocity
	var car_yaw := atan2(-fwd.x, -fwd.z)
	# In a slide, look part of the way towards where the car is really going.
	var want := car_yaw
	if speed > 4.0 and vehicle.speed > 0.0:
		var drift := angle_difference(car_yaw, atan2(-vel.x, -vel.z))
		want = car_yaw + clampf(drift, -0.7, 0.7) * 0.5 * smoothstep(4.0, 12.0, speed)
	var slope := asin(clampf(fwd.y, -0.7, 0.7))
	if _snap:
		_yaw = want
		_yaw_speed = 0.0
		_pitch = slope
		_height = xf.origin.y
		_pull = 0.0
		_sway = 0.0
		_behind = 1.0 if Controls.look_back else 0.0
	# A critically damped spring turns the camera: it swings behind the car without ever overshooting.
	var stiff := lerpf(4.2, 7.5, clampf(speed / 40.0, 0.0, 1.0))
	var off := angle_difference(_yaw, want)
	_yaw_speed += (off * stiff * stiff - 2.0 * stiff * _yaw_speed) * dt
	_yaw = wrapf(_yaw + _yaw_speed * dt, -PI, PI)
	_pitch = lerpf(_pitch, slope, _ease(3.2, dt))
	# Take the bounce of the springs out of the picture but never fall far behind on a hill.
	_height = lerpf(_height, xf.origin.y, _ease(16.0, dt))
	_height = clampf(_height, xf.origin.y - 0.35, xf.origin.y + 0.35)
	_pull = lerpf(_pull, clampf(-_accel.z * 0.055, -0.45, 0.6), _ease(3.0, dt))
	_sway = lerpf(_sway, clampf(_accel.x * 0.022, -0.28, 0.28), _ease(3.0, dt))

	var dist := (length * (1.75 if far else 1.02) + (2.0 if far else 1.05)) + maxf(height - 1.9, 0.0) * 1.5 + _pull + clampf(speed * 0.010, 0.0, 0.9)
	var rise := height * (0.95 if far else 0.50) + (0.65 if far else 0.34)
	var turn := _yaw + _peek - _look_side * 1.35 + _behind * PI
	var dir := Vector3(-sin(turn), 0.0, -cos(turn))
	var focus := Vector3(xf.origin.x, _height + height * 0.62, xf.origin.z)
	var tilt := _pitch * (0.85 - 1.7 * _behind) + 0.0
	var back := (-dir * cos(tilt) - Vector3.UP * sin(tilt)).normalized()
	var place := focus + back * dist + Vector3.UP * (rise + sin(_peek_pitch) * dist)
	place += Vector3(-dir.z, 0.0, dir.x) * _sway
	# Slide the camera in if a wall, a bank or a tree trunk is in the way.
	var arm := (place - focus)
	var full := arm.length()
	var clear := full
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(focus, focus + arm * ((full + 0.4) / full), 1 | 4)
	q.exclude = [vehicle.get_rid()]
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		clear = maxf(focus.distance_to(hit["position"]) - 0.4, 1.6)
	_arm = clear if _snap or clear < _arm else lerpf(_arm, clear, _ease(3.0, dt))
	place = focus + arm / full * minf(_arm, full)
	var floor_y := _ground_height(place) + 0.4
	if place.y < floor_y:
		place.y = floor_y
	var ahead := focus + dir * (length * 1.1) + Vector3.UP * (height * 0.12 + sin(_pitch) * length * 0.9 * (1.0 - 2.0 * _behind))
	camera.global_position = place
	camera.look_at(ahead, Vector3.UP)
	# Lean a touch into bends.
	camera.rotate_object_local(Vector3.FORWARD, clampf(_accel.x * 0.0011, -0.014, 0.014))
	return base_fov - (4.0 if far else 0.0) + 15.0 * smoothstep(8.0, 75.0, speed)


func _on_board(xf: Transform3D, speed: float, dt: float) -> float:
	var spec := vehicle.spec
	var length: float = spec["length"]
	var height: float = spec["height"]
	var up := xf.basis.y
	var fwd := -xf.basis.z
	var place: Vector3
	var fov := base_fov
	var pitch := 0.0
	match mode:
		2:
			var at: Vector3 = spec.get("bonnet_cam", Vector3(0.0, height * 0.87, -length * 0.06))
			place = xf * at
			pitch = -0.045
			fov += 9.0 * smoothstep(10.0, 75.0, speed)
		COCKPIT:
			# The head is on a neck: a soft spring pushed about by the car's acceleration.
			var push := Vector3(-_accel.x * 0.0042, -_accel.y * 0.0022, -_accel.z * 0.0040).limit_length(0.06)
			if _snap:
				_head = Vector3.ZERO
				_head_speed = Vector3.ZERO
			# In short steps, so a slow frame cannot throw the head about.
			var left := minf(dt, 0.1)
			while left > 0.0:
				var h := minf(left, 0.008)
				_head_speed += ((push - _head) * 95.0 - _head_speed * 17.0) * h
				_head += _head_speed * h
				left -= h
			place = xf * ((spec["seat"] as Vector3) + Vector3(0.0, 0.03, 0.04) + _head)
			pitch = float(spec.get("eye_pitch", -0.055)) + clampf(_accel.z * 0.0014, -0.012, 0.018)
			fov += 4.0 + 5.0 * smoothstep(10.0, 75.0, speed)
		_:
			place = xf * Vector3(0.0, float(spec["clearance"]) + 0.38, -length * 0.5 - 0.02)
			fov += 4.0 + 11.0 * smoothstep(10.0, 75.0, speed)
	# Eyes lead the car into a bend.
	var lead := 0.0
	if mode == COCKPIT:
		lead = clampf(-vehicle.in_steer * 0.10 + vehicle.angular_velocity.dot(up) * 0.13, -0.22, 0.22) * smoothstep(3.0, 14.0, speed)
	_glance = lead if _snap else lerpf(_glance, lead, _ease(3.5, dt))
	var yaw := _glance + _peek * 0.8 - _look_side * 1.25 + _behind * PI
	var dir := fwd.rotated(up, yaw)
	var side := dir.cross(up).normalized()
	dir = dir.rotated(side, pitch - _peek_pitch * 0.7)
	# Keep the horizon a little steadier than the car, as a real neck does.
	var level := up.lerp(Vector3.UP, 0.35 if mode == COCKPIT else 0.15).normalized()
	camera.global_transform = Transform3D(Basis.looking_at(dir, level), place)
	return fov


func _orbit(xf: Transform3D) -> float:
	var focus := xf.origin + Vector3.UP * (float(vehicle.spec["height"]) * 0.5)
	var dir := Vector3(sin(orbit_angle) * cos(orbit_pitch), sin(orbit_pitch), cos(orbit_angle) * cos(orbit_pitch))
	var place := focus + dir * orbit_distance
	place.y = maxf(place.y, _ground_height(place) + 0.25)
	camera.global_position = place
	camera.look_at(focus, Vector3.UP)
	return base_fov - 14.0


## Life in the picture: a fine tremble that grows with speed and rough ground, and a jolt on a knock.
func _add_shake(speed: float) -> void:
	var rough := 0.0
	for i in 4:
		if vehicle.contacts[i * 10] > 0.5 and int(vehicle.wheel_surface[i]) not in [0, 6]:
			rough += 0.25
	var amount := (0.20 * smoothstep(22.0, 85.0, speed) + rough * 0.55 * smoothstep(3.0, 22.0, speed) + shake * 1.6) * float(Settings.v("ui/camera_shake"))
	if amount < 0.01:
		return
	var a := amount * 0.0026
	camera.rotate_object_local(Vector3.RIGHT, _noise.get_noise_2d(_time * 9.0, 0.0) * a)
	camera.rotate_object_local(Vector3.UP, _noise.get_noise_2d(_time * 8.0, 40.0) * a * 0.7)
	camera.rotate_object_local(Vector3.FORWARD, _noise.get_noise_2d(_time * 6.0, 80.0) * a * 0.6)


func _ground_height(p: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	# Look from a little above, but never from above the roof of a tunnel: that would find the hill over it.
	var over := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.UP * 4.0, 1))
	var top: float = 4.0 if over.is_empty() else maxf(over["position"].y - p.y - 0.1, 0.0)
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * top, p - Vector3.UP * 30.0, 1)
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
	if mode == 2 or mode == COCKPIT:
		amount *= 0.45
	if not want or get_tree().paused or not camera.current:
		amount = 0.0
	blur.strength = amount
