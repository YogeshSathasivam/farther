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
var _held := false # a mouse button is down
# Smoothed motion of the car, gathered on physics ticks so it does not depend on the frame rate.
var _accel := Vector3.ZERO # in the car's own axes, m/s2
var _last_vel := Vector3.ZERO
var _last_id := 0
# Chase state
var _yaw := 0.0
var _yaw_speed := 0.0
var _pitch := 0.0
var _pitch_speed := 0.0
var _give_speed := Vector2.ZERO # of _pull and _sway
var _height := 0.0 # smoothed height of the car
var _pull := 0.0 # how far the camera has been left behind by acceleration
var _sway := 0.0
var _short := 0.0 # how much a wall behind takes off the camera's arm, and how fast that is changing
var _short_speed := 0.0
var _tail := 0.0 # metres of trailer to keep in the picture
var _lift := 0.0 # raised this much to stay above the ground
# Looking round with the mouse, radians. The goal goes round and round without end; the view follows it.
var _look_yaw := 0.0
var _look_pitch := 0.0 # down is positive
var _peek := 0.0
var _peek_pitch := 0.0
var _rest := 0.0 # seconds since the mouse last moved
var _home_speed := Vector2.ZERO
var _look_side := 0.0
var _behind := 0.0
# The head in the cockpit: where it is and how it is turned against the cabin. Worked out on physics ticks and
# drawn between the last two, exactly as the car itself is.
var _head := Vector3.ZERO
var _head_speed := Vector3.ZERO
var _turn := Vector3.ZERO # pitch, yaw and roll left behind by the neck, radians
var _turn_speed := Vector3.ZERO # how fast the view turns, radians a second
var _car_turn := Vector3.ZERO # the car's own pitch, yaw and roll at the last tick
var _car_rate := Vector3.ZERO
var _head_was := Vector3.ZERO
var _turn_was := Vector3.ZERO
var _fresh := true # the next tick starts the head off at rest
var _lead := 0.0 # eyes leading into a bend
var _lead_speed := 0.0
var _lead_was := 0.0
var _noise := FastNoiseLite.new()
var _time := 0.0

## Seconds the mouse has to rest before the view glides home.
const REST := 1.4
## How quickly the neck brings pitch, yaw and roll back in line with the cabin, per second.
const NECK := Vector3(7.0, 3.2, 5.0)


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
	look_ahead()
	_snap = true
	Settings.put("drive/camera", m)


## Shows a view for a moment without making it the player's choice: the loading screen draws each once.
func preview(m: int, turn: float) -> void:
	mode = m
	look_ahead()
	_look_yaw = turn
	_peek = turn
	_rest = 0.0
	snap()


func attach(v: Vehicle) -> void:
	vehicle = v
	snap()


func snap() -> void:
	_snap = true
	_fresh = true


## Puts the view straight ahead again at once.
func look_ahead() -> void:
	_look_yaw = 0.0
	_look_pitch = 0.0
	_peek = 0.0
	_peek_pitch = 0.0
	_home_speed = Vector2.ZERO


## True when the camera sits inside the car, for sound and for hiding things.
func inside() -> bool:
	return mode == COCKPIT


## Where the player is looking with the mouse, radians: x round to the left (any number of turns), y down.
func looking() -> Vector2:
	return Vector2(_peek, _peek_pitch)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT or event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			_held = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			orbit_distance = maxf(2.5, orbit_distance * 0.9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			orbit_distance = minf(60.0, orbit_distance * 1.1)
	elif event is InputEventMouseMotion and Pointer.looking():
		if _held or String(Settings.v("mouse/look")) == "free":
			look_by((event as InputEventMouseMotion).screen_relative)


## Turns the view by a movement of the mouse in pixels. Nothing stops it going round.
func look_by(pixels: Vector2) -> void:
	var by := pixels * 0.0024 * float(Settings.v("mouse/speed"))
	if Settings.v("mouse/invert"):
		by.y = -by.y
	_rest = 0.0
	_home_speed = Vector2.ZERO
	if mode == ORBIT:
		orbit_angle = wrapf(orbit_angle - by.x, -PI, PI)
		orbit_pitch = clampf(orbit_pitch + by.y * 0.7, -0.05, 1.4)
		return
	_look_yaw -= by.x
	var most := Vector2(-1.0, 1.0) if mode != 0 and mode != 1 else Vector2(-0.45, 1.15)
	_look_pitch = clampf(_look_pitch + by.y * 0.8, most.x, most.y)


## The view follows the mouse, and glides back to the road the short way round once the mouse has been left
## alone for a moment on the move.
func _follow_mouse(dt: float) -> void:
	_rest += dt
	var holding := _held and String(Settings.v("mouse/look")) != "free"
	if _rest > REST and not holding and absf(vehicle.speed) > 1.5 and Settings.v("mouse/return"):
		var turns := roundf(_look_yaw / TAU) * TAU
		_look_yaw -= turns
		_peek -= turns
		const PULL := 2.4
		_home_speed += (-Vector2(_look_yaw, _look_pitch) * PULL * PULL - _home_speed * 2.0 * PULL) * dt
		_look_yaw += _home_speed.x * dt
		_look_pitch += _home_speed.y * dt
	_peek = lerpf(_peek, _look_yaw, _ease(26.0, dt))
	_peek_pitch = lerpf(_peek_pitch, _look_pitch, _ease(26.0, dt))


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
	_move_head(dt)


## The head sits on a neck: when the cabin turns, tips or is shoved it is left behind for a moment and
## follows smoothly. A jolt in the car reaches the eyes as a sway.
func _move_head(dt: float) -> void:
	var basis := vehicle.global_transform.basis
	var now := Vector3(asin(clampf(-basis.z.y, -1.0, 1.0)), atan2(basis.z.x, basis.z.z), atan2(basis.x.y, maxf(basis.y.y, 0.05)))
	var weight := float(vehicle.spec.get("steer_feel", 0.35))
	var yaw_rate := vehicle.angular_velocity.dot(basis.y)
	_head_was = _head
	_turn_was = _turn
	_lead_was = _lead
	var step := Vector3(angle_difference(_car_turn.x, now.x), angle_difference(_car_turn.y, now.y), angle_difference(_car_turn.z, now.z))
	if _fresh or step.length() > 0.4:
		_fresh = false
		_head = Vector3.ZERO
		_head_speed = Vector3.ZERO
		_turn = Vector3.ZERO
		_turn_speed = Vector3.ZERO
		_car_rate = Vector3.ZERO
		_car_turn = now
		_lead = 0.0
		_lead_speed = 0.0
		_head_was = _head
		_turn_was = _turn
		_lead_was = _lead
		return
	_car_turn = now
	_car_rate = _car_rate.lerp(step / dt, 1.0 - exp(-20.0 * dt))
	_turn -= step # the view stays as it was while the cabin turns
	for i in 3:
		var pull := NECK[i]
		_turn_speed[i] += (2.0 * pull * (_car_rate[i] - _turn_speed[i]) - pull * pull * _turn[i]) * dt
		_turn[i] = clampf(_turn[i] + _turn_speed[i] * dt, -0.16, 0.16)
	# Shoved about by braking, cornering and bumps; more so on the sprung seat of something heavy.
	var push := (Vector3(-_accel.x * 0.0044, -_accel.y * 0.0020, -_accel.z * 0.0042) * (1.0 + 0.5 * weight)).limit_length(0.07)
	var stiff := lerpf(8.5, 6.0, weight)
	_head_speed += ((push - _head) * stiff * stiff - _head_speed * 2.0 * stiff * 0.95) * dt
	_head += _head_speed * dt
	# Eyes lead the car into a bend.
	var lead := clampf(yaw_rate * 0.16, -0.16, 0.16) * smoothstep(3.0, 14.0, absf(vehicle.speed))
	_lead_speed += ((lead - _lead) * 2.2 * 2.2 - _lead_speed * 2.0 * 2.2) * dt
	_lead += _lead_speed * dt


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
	_follow_mouse(dt)
	var fov := base_fov
	match mode:
		0, 1:
			fov = _chase(xf, speed, dt)
		ORBIT:
			fov = _orbit(xf)
		_:
			fov = _on_board(xf, speed)
	if mode != ORBIT:
		_add_shake(speed)
	shake = maxf(0.0, shake - dt * 3.0)
	_update_blur(speed)
	camera.fov = fov if _snap else lerpf(camera.fov, fov, _ease(5.0, dt))
	_snap = false


## The slope of the road, from one axle to the other, not of the body on its springs: a camera that nodded with the body
## would hide how its nose goes down under the brakes.
func _road_slope(xf: Transform3D) -> float:
	var last := vehicle.wheel_count - 1
	var c := vehicle.contacts
	if c[0] + c[10] < 0.5 or c[(last - 1) * 10] + c[last * 10] < 0.5: # an axle in the air hangs down: it says nothing of the road
		return asin(clampf(-xf.basis.z.y, -0.7, 0.7))
	var front := (vehicle.wheel_local_position(0) + vehicle.wheel_local_position(1)) * 0.5
	var rear := (vehicle.wheel_local_position(last - 1) + vehicle.wheel_local_position(last)) * 0.5
	return asin(clampf((xf.basis * (front - rear)).normalized().y, -0.7, 0.7))


func _chase(xf: Transform3D, speed: float, dt: float) -> float:
	var spec := vehicle.spec
	var length: float = spec["length"]
	var height: float = spec["height"]
	var far := mode == 1
	var fwd := -xf.basis.z
	var vel := vehicle.linear_velocity
	var tail := 0.0
	if vehicle.trailer != null:
		tail = maxf(float(vehicle.trailer.spec["length"]) - 1.5, 0.0)
	_tail = tail if _snap else lerpf(_tail, tail, _ease(1.6, dt))
	var car_yaw := atan2(-fwd.x, -fwd.z)
	# In a slide, look part of the way towards where the car is really going.
	var want := car_yaw
	if speed > 4.0 and vehicle.speed > 0.0:
		var drift := angle_difference(car_yaw, atan2(-vel.x, -vel.z))
		want = car_yaw + clampf(drift, -0.7, 0.7) * 0.5 * smoothstep(4.0, 12.0, speed)
	var slope := _road_slope(xf)
	if _snap:
		_yaw = want
		_yaw_speed = 0.0
		_pitch = slope
		_pitch_speed = 0.0
		_height = xf.origin.y
		_pull = 0.0
		_sway = 0.0
		_give_speed = Vector2.ZERO
		_lift = 0.0
		_behind = 1.0 if Controls.look_back else 0.0
	# A critically damped spring turns the camera: it swings behind the car without ever overshooting.
	var stiff := lerpf(2.05, 2.8, clampf(speed / 40.0, 0.0, 1.0))
	var off := angle_difference(_yaw, want)
	_yaw_speed += (off * stiff * stiff - 2.0 * stiff * _yaw_speed) * dt
	_yaw = wrapf(_yaw + _yaw_speed * dt, -PI, PI)
	# The same kind of spring for the slope: a kink in the road must not jerk the picture. Slower behind long vehicles.
	var follow := 6.4 * sqrt(minf(3.0 / float(spec["wheelbase"]), 1.0))
	_pitch_speed += ((slope - _pitch) * follow * follow - 2.0 * follow * _pitch_speed) * dt
	_pitch += _pitch_speed * dt
	# Take the bounce of the springs out of the picture but never fall far behind on a hill.
	_height = lerpf(_height, xf.origin.y, _ease(16.0, dt))
	_height = clampf(_height, xf.origin.y - 0.35, xf.origin.y + 0.35)
	# Springs here too: with a plain lag the camera set off with a jerk in the very picture in which the brakes bit.
	var given := Vector2(clampf(-_accel.z * 0.055, -0.45, 0.6), clampf(_accel.x * 0.022, -0.28, 0.28))
	_give_speed += ((given - Vector2(_pull, _sway)) * 5.0 * 5.0 - 2.0 * 5.0 * _give_speed) * dt
	_pull += _give_speed.x * dt
	_sway += _give_speed.y * dt

	var dist := (length * (1.75 if far else 1.02) + (2.0 if far else 1.05)) + maxf(height - 1.9, 0.0) * 1.5 + _pull + clampf(speed * 0.010, 0.0, 0.9) + _tail * (1.05 if far else 0.85)
	var rise := height * (0.95 if far else 0.50) + (0.65 if far else 0.34) + _tail * 0.16
	var turn := _yaw + _peek - _look_side * 1.35 + _behind * PI
	var dir := Vector3(-sin(turn), 0.0, -cos(turn))
	dist += VehicleSpecs.body_middle(spec)
	var focus := Vector3(xf.origin.x, _height + height * 0.62, xf.origin.z)
	var tilt := _pitch * (0.85 - 1.7 * _behind) * cos(_peek)
	# How far out and how high the camera stands; the mouse swings it over the car on the same arm.
	var out := dist * cos(tilt)
	var up := rise - dist * sin(tilt)
	var full := Vector2(out, up).length()
	var high := clampf(atan2(up, out) + _peek_pitch, -0.2, 1.35)
	var arm := (-dir * cos(high) + Vector3.UP * sin(high)) * full
	arm += Vector3(-dir.z, 0.0, dir.x) * _sway
	# Draw the camera in if a wall, a bank or a tree is in the way. Feelers to each side see it coming, so the
	# camera is already on the move and never jumps.
	var clear := _room(focus, arm)
	for side: float in [-0.2, 0.2]:
		clear = minf(clear, lerpf(full, _room(focus, arm.rotated(Vector3.UP, side)), 0.65))
	# Only what a wall takes off the arm is on this spring, so that the arm itself may grow and shrink freely.
	var short := full - clear
	if _snap:
		_short = short
		_short_speed = 0.0
	var pace := 11.0 if short > _short else 2.4
	_short_speed += ((short - _short) * pace * pace - 2.0 * pace * _short_speed) * dt
	_short = maxf(_short + _short_speed * dt, 0.0)
	if _short == 0.0:
		_short_speed = 0.0
	var place := focus + arm / full * maxf(full - _short, 1.2)
	var need := maxf(_ground_height(place) + 0.4 - place.y, 0.0)
	_lift = need if _snap else lerpf(_lift, need, _ease(16.0 if need > _lift else 4.0, dt))
	place.y += maxf(_lift, need - 0.3) # never into the ground, however fast it comes
	var ahead := focus + dir * length * 1.1 * cos(clampf(_peek_pitch, 0.0, 1.35)) + Vector3.UP * (height * 0.12 + sin(_pitch) * cos(_peek) * length * 0.9 * (1.0 - 2.0 * _behind))
	camera.global_position = place
	camera.look_at(ahead, Vector3.UP)
	# Lean a touch into bends.
	camera.rotate_object_local(Vector3.FORWARD, clampf(_accel.x * 0.0011, -0.014, 0.014))
	return base_fov - (4.0 if far else 0.0) + 15.0 * smoothstep(8.0, 75.0, speed)


func _on_board(xf: Transform3D, speed: float) -> float:
	var spec := vehicle.spec
	var length: float = spec["length"]
	var height: float = spec["height"]
	var up := xf.basis.y
	var fwd := -xf.basis.z
	var place: Vector3
	var fov := base_fov
	var pitch := 0.0
	var lead := 0.0
	var left_behind := Vector3.ZERO
	var between := Engine.get_physics_interpolation_fraction()
	match mode:
		2:
			var at: Vector3 = spec.get("bonnet_cam", Vector3(0.0, height * 0.87, -length * 0.06))
			place = xf * at
			pitch = -0.045
			fov += 9.0 * smoothstep(10.0, 75.0, speed)
		COCKPIT:
			place = xf * ((spec["seat"] as Vector3) + Vector3(0.0, 0.03, 0.04) + _head_was.lerp(_head, between))
			left_behind = _turn_was.lerp(_turn, between)
			lead = lerpf(_lead_was, _lead, between)
			pitch = float(spec.get("eye_pitch", -0.055))
			fov += 4.0 + 5.0 * smoothstep(10.0, 75.0, speed)
		_:
			place = xf * Vector3(0.0, float(spec["clearance"]) + 0.38, VehicleSpecs.body_middle(spec) - length * 0.5 - float(spec.get("nose_cam", 0.02)))
			fov += 4.0 + 11.0 * smoothstep(10.0, 75.0, speed)
	var yaw := lead + left_behind.y + _peek - _look_side * 1.25 + _behind * PI
	var dir := fwd.rotated(up, yaw)
	var side := dir.cross(up).normalized()
	dir = dir.rotated(side, clampf(pitch + left_behind.x * cos(yaw) - _peek_pitch, -1.2, 1.2))
	# Keep the horizon a little steadier than the car, as a real neck does.
	var level := up.lerp(Vector3.UP, 0.35 if mode == COCKPIT else 0.15).normalized().rotated(fwd, -left_behind.z * 0.65)
	camera.global_transform = Transform3D(Basis.looking_at(dir, level), place)
	return fov


func _orbit(xf: Transform3D) -> float:
	var focus := xf.origin + Vector3.UP * (float(vehicle.spec["height"]) * 0.5)
	if vehicle.trailer != null:
		focus = focus.lerp(vehicle.trailer.get_global_transform_interpolated().origin + Vector3.UP * 2.0, 0.5)
	var dir := Vector3(sin(orbit_angle) * cos(orbit_pitch), sin(orbit_pitch), cos(orbit_angle) * cos(orbit_pitch))
	# The same turn of the mouse wheel frames a small car and a lorry with its trailer.
	var reach := float(vehicle.spec["length"]) + (float(vehicle.trailer.spec["length"]) if vehicle.trailer != null else 0.0)
	var place := focus + dir * minf(orbit_distance * maxf(reach / 5.0, 1.0), 120.0)
	place.y = maxf(place.y, _ground_height(place) + 0.25)
	camera.global_position = place
	camera.look_at(focus, Vector3.UP)
	return base_fov - 14.0


## Life in the picture: a fine tremble that grows with speed and rough ground, and a jolt on a knock.
func _add_shake(speed: float) -> void:
	var rough := 0.0
	for i in vehicle.wheel_count:
		if vehicle.contacts[i * 10] > 0.5 and int(vehicle.wheel_surface[i]) not in [0, 6]:
			rough += 1.0 / vehicle.wheel_count
	var amount := (0.20 * smoothstep(22.0, 85.0, speed) + rough * 0.55 * smoothstep(3.0, 22.0, speed) + shake * 1.6) * float(Settings.v("ui/camera_shake"))
	if amount < 0.01:
		return
	var a := amount * 0.0026
	camera.rotate_object_local(Vector3.RIGHT, _noise.get_noise_2d(_time * 9.0, 0.0) * a)
	camera.rotate_object_local(Vector3.UP, _noise.get_noise_2d(_time * 8.0, 40.0) * a * 0.7)
	camera.rotate_object_local(Vector3.FORWARD, _noise.get_noise_2d(_time * 6.0, 80.0) * a * 0.6)


## How far the camera can stand off along an arm before something is in the way.
func _room(from: Vector3, arm: Vector3) -> float:
	var full := arm.length()
	var q := PhysicsRayQueryParameters3D.create(from, from + arm * ((full + 0.4) / full), 1 | 4)
	q.exclude = _own_bodies()
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return full if hit.is_empty() else clampf(from.distance_to(hit["position"]) - 0.4, 1.6, full)


func _own_bodies() -> Array[RID]:
	return [vehicle.get_rid()] if vehicle.trailer == null else [vehicle.get_rid(), vehicle.trailer.get_rid()]


func _ground_height(p: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	# Look from a little above, but never from above the roof of a tunnel: that would find the hill over it.
	var over := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p + Vector3.UP * 4.0, 1))
	var top: float = 4.0 if over.is_empty() else maxf(over["position"].y - p.y - 0.1, 0.0)
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * top, p - Vector3.UP * 30.0, 1)
	var hit := space.intersect_ray(q)
	return hit["position"].y if not hit.is_empty() else -1e9


## Motion blur is an option. It grows with speed, stays gentle, and leaves the player's own car alone: so there is
## none where the car is all around, from the driver's seat and from the bonnet.
func _update_blur(speed: float) -> void:
	var want: bool = Settings.v("graphics/motion_blur") and String(Settings.v("graphics/preset")) != "low" and not Args.has("no-blur")
	if want and blur == null and RenderingServer.get_rendering_device() != null:
		blur = SpeedBlur.shared()
		var comp := Compositor.new()
		comp.compositor_effects = [blur]
		camera.compositor = comp
	if blur == null:
		return
	var amount := clampf((speed * 3.6 - 90.0) / 220.0, 0.0, 1.0) * 0.045
	if mode == 2 or mode == COCKPIT:
		amount = 0.0
	if not want or get_tree().paused or not camera.current:
		amount = 0.0
	blur.strength = amount
	if amount > 0.0:
		blur.car = _car_on_screen()


## The part of the screen that the player's own vehicle takes up, in shares of it.
func _car_on_screen() -> Rect2:
	var spec: Dictionary = vehicle.spec
	var half := Vector3(float(spec["width"]) * 0.5 + 0.15, 0.0, float(spec["length"]) * 0.5)
	var middle := VehicleSpecs.body_middle(spec)
	var view := camera.get_viewport().get_visible_rect().size
	var out := Rect2(2.0, 2.0, 0.0, 0.0)
	var first := true
	for i in 8:
		var p := vehicle.global_transform * Vector3(half.x * (1.0 if i & 1 else -1.0), float(spec["height"]) if i & 2 else 0.0, middle + half.z * (1.0 if i & 4 else -1.0))
		if camera.is_position_behind(p):
			continue
		var at := camera.unproject_position(p) / view
		out = Rect2(at, Vector2.ZERO) if first else out.expand(at)
		first = false
	return out
