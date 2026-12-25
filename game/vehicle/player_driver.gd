class_name PlayerDriver
extends Node
## Connects the player's controls to a vehicle: steering feel for each kind of
## device, gearbox handling for each control level, and force feedback.

signal message(text: String)

var vehicle: Vehicle
var ffb := ForceFeedback.new()
var active := true
var autodrive: Object = null # set by the world when autodrive is available
var autodrive_on := false
var reversing := false
var steer := 0.0
var low_range := false
var mode := "auto" # gearbox mode in effect
var recover_point: Callable # world can supply a safe transform near a position
var reset_by: Callable # does a reset with the jump hidden; without it the jump is seen

var _reverse_hold := 0.0
var _auto_reverse := false
var _flipped_time := 0.0
var _last_shifter := 0
var _stall_told := false
var _holding := false # keeping to a straight line with nothing pressed
var _hold_yaw := 0.0
var _soft_throttle := 0.0
var _soft_brake := 0.0
var _wheel_speed := 0.0 # how fast the wheel is being turned on keys, a stick or autodrive, degrees a second


func _ready() -> void:
	process_physics_priority = -50
	Controls.action.connect(_on_action)
	Controls.level_changed.connect(func(_l: int) -> void: apply_settings())
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("drive/"):
			apply_settings())


## Degrees the wheel turns from lock to lock in this vehicle: its own, or the player's choice,
## and never more than the wheel on the desk can turn.
static func lock_degrees(spec: Dictionary) -> float:
	var own := int(Settings.v("drive/steer_rotation"))
	var lock := float(own) if own > 0 else float(spec["lock_to_lock_deg"])
	var physical := SimWheel.RANGE_DEG if Controls.wheel_is_simulated else float(Settings.v("wheel/range"))
	return clampf(minf(lock, physical), 90.0, 2000.0)


func attach(v: Vehicle) -> void:
	vehicle = v
	reversing = false
	low_range = false
	steer = 0.0
	_wheel_speed = 0.0
	_holding = false
	v.impact.connect(func(strength: float) -> void: ffb.kick(strength))
	v.gear_ground.connect(func() -> void: message.emit("Gears grinding: press the clutch to change gear"))
	apply_settings()


func apply_settings() -> void:
	if vehicle == null:
		return
	var wanted: String = Settings.v("drive/gearbox")
	var level := Controls.level
	mode = wanted
	if mode == "manual_clutch" and level < Controls.Level.WHEEL:
		mode = "manual" # no clutch pedal on keys or a gamepad
	if vehicle.spec.get("electric", false):
		mode = "auto"
	var abs_level: float = Settings.v("drive/abs")
	var tc_level: float = Settings.v("drive/tc")
	var esc_level: float = Settings.v("drive/esc")
	if Settings.v("drive/assists_follow_vehicle"):
		# Each vehicle has its own factory tuning; the sliders scale it.
		var a: Dictionary = vehicle.spec["assists"]
		abs_level *= float(a["abs"])
		tc_level *= float(a["tc"])
		esc_level *= float(a["esc"])
	# While autodrive looks after the speed it also changes gear.
	if autodrive_on and auto_mode() != "lane":
		mode = "auto"
	var allow_stall: bool = Settings.v("drive/allow_stall") and mode == "manual_clutch"
	vehicle.apply_settings(abs_level, tc_level, esc_level, mode == "auto", mode != "manual_clutch", allow_stall)
	if mode == "auto":
		vehicle.sim.set_drive_mode(-1 if reversing else 1)
	if autodrive != null:
		autodrive.style = {"relaxed": 0.6, "normal": 0.85, "brisk": 1.1}.get(String(Settings.v("drive/autodrive_style")), 0.85)


const AUTO_MODES := ["full", "cruise", "lane"]
const AUTO_MODE_NAMES := {"full": "steering and speed", "cruise": "speed only, you steer", "lane": "steering only, you set the speed"}


## What autodrive is doing: "" when off, else full, cruise or lane.
func auto_mode() -> String:
	if not autodrive_on or autodrive == null:
		return ""
	var m := String(Settings.v("drive/autodrive_mode"))
	return m if AUTO_MODES.has(m) else "full"


func set_autodrive(on: bool, why: String = "") -> void:
	if on == autodrive_on:
		return
	autodrive_on = on and autodrive != null
	_auto_reverse = false
	if reversing and not autodrive_on:
		_set_reverse(false)
	apply_settings()
	if autodrive_on:
		message.emit("Autodrive on: " + AUTO_MODE_NAMES[auto_mode()])
	else:
		message.emit("Autodrive off" + ("" if why == "" else ": " + why))


func gear_label() -> String:
	if vehicle == null:
		return ""
	if vehicle.spec.get("electric", false) or mode == "auto":
		if reversing:
			return "R"
		return "D" if vehicle.spec.get("electric", false) else "D%d" % maxi(vehicle.gear, 1)
	if vehicle.gear < 0:
		return "R"
	if vehicle.gear == 0:
		return "N"
	return str(vehicle.gear)


func _on_action(name: String) -> void:
	if vehicle == null or not active:
		return
	match name:
		"shift_up":
			if mode == "auto":
				if absf(vehicle.speed) < 2.0 and reversing:
					_set_reverse(false)
			elif Controls.level != Controls.Level.WHEEL_SHIFTER:
				vehicle.sim.shift_up()
		"shift_down":
			if mode == "auto":
				if absf(vehicle.speed) < 2.0 and not reversing and Controls.level >= Controls.Level.WHEEL:
					_set_reverse(true)
			elif Controls.level != Controls.Level.WHEEL_SHIFTER:
				vehicle.sim.shift_down()
		"reset":
			if reset_by.is_valid():
				reset_by.call()
			else:
				recover()
		"low_range":
			if vehicle.spec.has("hitch") and _hitch():
				return
			if vehicle.spec.has("low_range_ratio"):
				if absf(vehicle.speed) < 3.0:
					low_range = not low_range
					vehicle.sim.set_low_range(low_range)
					message.emit("Low range on" if low_range else "Low range off")
				else:
					message.emit("Slow right down to change range")
		"autodrive":
			if autodrive != null:
				set_autodrive(not autodrive_on)
			else:
				message.emit("Autodrive needs a road")
		"autodrive_mode":
			var now := String(Settings.v("drive/autodrive_mode"))
			var next: String = AUTO_MODES[(AUTO_MODES.find(now) + 1) % AUTO_MODES.size()]
			Settings.put_base("drive/autodrive_mode", next)
			message.emit("Autodrive does " + AUTO_MODE_NAMES[next])


## The same key works the coupling on anything that can tow. False if it was not needed for that.
func _hitch() -> bool:
	if vehicle.trailer != null:
		if vehicle.unhitch():
			message.emit("Trailer down on its legs")
		else:
			message.emit("Stop to unhitch the trailer")
		return true
	var t := vehicle.can_hitch()
	if t != null:
		vehicle.hitch(t)
		message.emit("Hitched: " + String(t.spec["name"]).to_lower())
		return true
	if not vehicle.spec.has("low_range_ratio"):
		message.emit("Back up to a trailer to hitch it")
		return true
	return false


func _set_reverse(on: bool) -> void:
	reversing = on
	vehicle.sim.set_drive_mode(-1 if on else 1)


func recover() -> void:
	if vehicle == null:
		return
	var xf := vehicle.global_transform
	if recover_point.is_valid():
		xf = recover_point.call(xf)
	else:
		var fwd := -xf.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
		xf = Transform3D(Basis.looking_at(fwd, Vector3.UP), xf.origin + Vector3.UP * 1.0)
	put(xf)


## Stands the vehicle somewhere, stopped and in first gear.
func put(xf: Transform3D) -> void:
	vehicle.place(xf)
	reversing = false
	_holding = false
	steer = 0.0
	_wheel_speed = 0.0
	if mode == "auto":
		vehicle.sim.set_drive_mode(1)
	_flipped_time = 0.0


func _physics_process(dt: float) -> void:
	if vehicle == null:
		return
	if not active:
		vehicle.frozen_input = true
		ffb.release(Controls.wheel)
		return
	vehicle.frozen_input = false
	var level := Controls.level
	var speed := vehicle.speed
	var t := Controls.throttle
	var b := Controls.brake
	var c := Controls.clutch
	var hb := Controls.handbrake
	var on_wheel := level >= Controls.Level.WHEEL

	var auto := auto_mode()
	if auto != "":
		# A firm input on whatever autodrive is looking after takes the car back.
		var steered := (on_wheel and absf(Controls.wheel_speed_deg) > 250.0) or (not on_wheel and absf(Controls.steer_request) > 0.5)
		if (b > 0.3 and auto != "lane") or (steered and auto != "cruise"):
			set_autodrive(false)
			auto = ""
	var cmd: Dictionary = autodrive.drive(vehicle, dt) if auto != "" else {}

	# --- Steering ---
	if auto == "full" or auto == "lane":
		var aim: float = cmd["steer"]
		if vehicle.trailer != null and bool(cmd.get("reverse", false)):
			aim = _steer_trailer(aim)
		steer = _turn_wheel(dt, aim, absf(speed), 1.5, 0.3)
	elif on_wheel:
		# A real wheel is the driver's own hands: straight through, nothing added.
		var half_lock := lock_degrees(vehicle.spec) * 0.5
		steer = clampf(Controls.wheel_angle_deg / half_lock, -1.0, 1.0)
		_wheel_speed = 0.0
	else:
		steer = _assisted_steer(dt, Controls.steer_request, level == Controls.Level.GAMEPAD)
	if auto == "full" or auto == "cruise":
		t = cmd["throttle"]
		b = cmd["brake"]
		c = 0.0
		if auto == "full":
			hb = 0.0
			_auto_reverse = bool(cmd.get("reverse", false))
		else:
			_auto_reverse = false

	if level == Controls.Level.KEYBOARD:
		# A key is all or nothing; a foot is not.
		var weight := float(vehicle.spec.get("steer_feel", 0.35))
		_soft_throttle = move_toward(_soft_throttle, t, dt * (lerpf(4.5, 2.4, weight) if t > _soft_throttle else 6.0))
		if not reversing and _auto_reverse == false and mode == "auto":
			b = minf(b, lerpf(0.42, 1.0, clampf(absf(speed) / 3.0, 0.0, 1.0))) # ease off as it comes to rest, so it does not jerk
		_soft_brake = move_toward(_soft_brake, b, dt * (lerpf(4.5, 2.8, weight) if b > _soft_brake else 7.0))
		t = _soft_throttle
		b = _soft_brake

	# --- Gearbox ---
	if auto == "" or auto == "lane":
		if mode == "auto":
			if level == Controls.Level.WHEEL_SHIFTER:
				# The lever only chooses direction when the gearbox is automatic.
				if Controls.shifter_gear == -1 and not reversing and absf(speed) < 2.0:
					_set_reverse(true)
				elif Controls.shifter_gear > 0 and reversing and absf(speed) < 2.0:
					_set_reverse(false)
			elif not on_wheel:
				# Keys and gamepads: hold brake at a standstill to back up.
				if not reversing:
					if b > 0.1 and t < 0.1 and absf(speed) < 0.7:
						_reverse_hold += dt
						if _reverse_hold > 0.3:
							_set_reverse(true)
							_reverse_hold = 0.0
					else:
						_reverse_hold = 0.0
				else:
					if t > 0.1 and b < 0.1 and absf(speed) < 0.7:
						_reverse_hold += dt
						if _reverse_hold > 0.15:
							_set_reverse(false)
							_reverse_hold = 0.0
					else:
						_reverse_hold = 0.0
				if reversing:
					var swap := t
					t = b
					b = swap
		elif level == Controls.Level.WHEEL_SHIFTER:
			if Controls.shifter_gear != _last_shifter:
				_last_shifter = Controls.shifter_gear
				vehicle.sim.set_gear(Controls.shifter_gear)
		else:
			reversing = vehicle.gear < 0
	elif _auto_reverse != reversing:
		if absf(speed) < 2.5:
			_set_reverse(_auto_reverse)
		else:
			t = 0.0
			b = maxf(b, 0.6)

	if mode == "auto":
		vehicle.sim.set_drive_mode(-1 if reversing else 1) # the gearbox forgets when the vehicle is put somewhere else

	# A stalled engine restarts when the clutch goes down.
	if vehicle.out[Vehicle.O_STALLED] > 0.5:
		if not _stall_told:
			message.emit("Stalled: press the clutch to restart")
			_stall_told = true
		if c > 0.8 or vehicle.gear == 0:
			vehicle.sim.start_engine()
	else:
		_stall_told = false

	# An automatic holds itself on a hill when nothing is pressed, as modern ones do.
	if mode == "auto" and auto == "" and t < 0.02 and b < 0.02 and hb < 0.02 and absf(speed) < 1.0 and Settings.v("drive/hill_hold"):
		b = 0.35

	vehicle.in_steer = steer
	vehicle.in_throttle = t
	vehicle.in_brake = b
	vehicle.in_clutch = c if mode == "manual_clutch" else 0.0
	vehicle.in_handbrake = hb

	# Upside down or on its side for a while: offer a way out.
	if vehicle.global_transform.basis.y.y < 0.2 and vehicle.linear_velocity.length() < 2.0:
		_flipped_time += dt
		if _flipped_time > 2.0 and _flipped_time - dt <= 2.0:
			message.emit("Press R to get back on your wheels")
	else:
		_flipped_time = 0.0

	if on_wheel:
		ffb.update(dt, vehicle, Controls.wheel, Controls.wheel_angle_deg, Controls.wheel_speed_deg)
		var shift_light := clampf((vehicle.rpm / float(vehicle.spec["redline_rpm"]) - 0.7) / 0.27, 0.0, 1.0)
		Controls.wheel.set_rev_leds(int(round(shift_light * 5.0)))


## Keys and sticks cannot hold a precise angle, so shape the request: the most lock offered is what the front
## tyres can use at this speed, the wheel is turned as a pair of arms would turn it, slides are caught with some
## opposite lock, and with nothing pressed the car keeps to the line it is on.
func _assisted_steer(dt: float, request: float, analogue: bool) -> float:
	var spec := vehicle.spec
	var v := absf(vehicle.speed)
	var helped: bool = Settings.v("drive/steer_assist")
	var max_steer := deg_to_rad(float(spec["max_steer_deg"]))
	if vehicle.trailer != null and reversing and vehicle.speed < 1.0 and Settings.v("drive/trailer_help"):
		_holding = false
		return _turn_wheel(dt, _steer_trailer(request), v, float(Settings.v("controls/key_steer_speed")) * 1.3, 0.3)
	var target := request * _useful_lock(v)
	var basis := vehicle.global_transform.basis
	var yaw := atan2(basis.z.x, basis.z.z) # grows to the left
	var turning := vehicle.angular_velocity.dot(basis.y)
	var hurry := 0.0 # how badly the wheel is needed elsewhere, to catch a slide
	if helped and vehicle.speed > 1.0:
		var local_v := basis.inverse() * vehicle.linear_velocity
		var slide := atan2(local_v.x, maxf(absf(local_v.z), 1.0))
		if v > 4.0:
			# The tail is out: steer where the car is going, and ease off as the swing dies.
			var tail := smoothstep(1.0, 1.9, absf(vehicle.out[Vehicle.O_REAR_SLIDE])) * smoothstep(0.03, 0.10, absf(slide))
			if tail > 0.0:
				var catching := clampf((slide * 0.9 + turning * 0.06) / max_steer, -0.9, 0.9)
				target = lerpf(target, target * 0.35 + catching, tail)
				hurry = tail
		if absf(request) < 0.02 and vehicle.wheels_on_ground() >= 2 and hurry < 0.3:
			var reach := float(spec["wheelbase"]) / maxf(v, 3.0) # wheel needed for a given turning rate
			if not _holding and absf(turning) < 0.03 and absf(steer) < 0.03 and absf(_wheel_speed) < 40.0:
				_holding = true
				_hold_yaw = yaw + turning * 0.25 # where it will have come to rest
			if _holding:
				var off := angle_difference(_hold_yaw, yaw)
				if absf(off) > 0.12:
					_holding = false # knocked off line: do not fight it
				else:
					target += clampf((off * 3.2 + turning * 1.1) * reach / max_steer, -0.2, 0.2) * smoothstep(1.0, 5.0, v)
		else:
			_holding = false
	else:
		_holding = false
	target = clampf(target, -1.0, 1.0)
	var quick := float(Settings.v("controls/key_steer_speed")) * (1.2 if analogue else 1.0)
	if absf(target) < absf(steer) and absf(request) < 0.02 and hurry < 0.1:
		# Let go: the wheel runs back through the hands, hardly at all when the car stands still.
		quick *= lerpf(0.35, 0.9, smoothstep(0.0, 6.0, v))
	return _turn_wheel(dt, target, v, quick, hurry)


## Backing up with a trailer: the wheel that brings the trailer's rear round to the side asked for (right is
## positive), and lines everything up again when nothing is asked.
func _steer_trailer(request: float) -> float:
	var t := vehicle.trailer
	var fold := t.fold_angle()
	# Hands need a moment to wind the wheel across, so go by where the fold will be by then.
	var soon := fold + (vehicle.angular_velocity - t.angular_velocity).dot(t.global_transform.basis.y) * 0.8
	var want := -request * 0.62
	var bend := clampf(want - soon, -0.5, 0.5) * 0.42 - sin(fold) / t.reach()
	return clampf(atan(float(vehicle.spec["wheelbase"]) * bend) / deg_to_rad(float(vehicle.spec["max_steer_deg"])), -1.0, 1.0)


## The most lock that is any use at a speed, 0 to 1: a little short of where the front tyres give way, and
## never so much that a tall vehicle would go over.
func _useful_lock(v: float) -> float:
	var spec := vehicle.spec
	var max_steer := deg_to_rad(float(spec["max_steer_deg"]))
	var peak := deg_to_rad(float(spec.get("tyre_peak_slip_angle_deg", 8.0)))
	var slick := clampf(maxf(vehicle.wetness * 0.28, vehicle.snow_cover * 0.55), 0.0, 0.6)
	var grip := 9.81 * float(spec.get("tyre_mu", 1.0)) * (1.0 - slick) * KEY_GRIP
	var tip := 9.81 * vehicle.safe_g() * (0.66 if vehicle.trailer != null else 1.0)
	var calm := lerpf(1.0, 0.66, smoothstep(0.6, 1.0, float(spec.get("steer_feel", 0.35)))) # nobody throws a lorry about
	var share := clampf(minf(tip / grip, calm), 0.2, 1.0)
	return clampf((peak * KEY_SLIP * share * share + atan(float(spec["wheelbase"]) * grip * share / maxf(v * v, 1.0))) / max_steer, 0.03, 1.0)


## Share of the best slip angle, and of the grip, that a held key asks for in a steady bend. The rest is kept
## back: right at the limit the front tyres go vague, and the car would answer late and then all at once.
const KEY_SLIP := 0.36
const KEY_GRIP := 0.93


## Moves the wheel towards an angle the way arms do: it gathers speed, has a top speed and slows before it gets
## there. Heavy vehicles are slower to wind. quick scales it all; hurry (0 to 1) is for catching a slide.
func _turn_wheel(dt: float, target: float, v: float, quick: float, hurry: float) -> float:
	var half := lock_degrees(vehicle.spec) * 0.5
	var weight := float(vehicle.spec.get("steer_feel", 0.35)) # 0 a sports car, 1 a heavy lorry
	var parking := lerpf(640.0, 560.0, weight)
	var town := lerpf(340.0, 285.0, weight)
	var fast := lerpf(218.0, 185.0, weight)
	var top := lerpf(lerpf(parking, town, smoothstep(1.0, 9.0, v)), fast, smoothstep(9.0, 30.0, v)) * quick
	var gather := lerpf(0.28, 0.36, weight) / clampf(quick, 0.6, 1.6) # seconds to reach that speed
	top *= 1.0 + hurry
	gather *= 1.0 - 0.6 * hurry
	if _holding:
		gather = minf(gather, 0.10)
	var hardest := top / gather
	var want := clampf((target - steer) * half / gather, -top, top)
	_wheel_speed = move_toward(_wheel_speed, want, hardest * dt)
	var next := steer + _wheel_speed * dt / half
	if absf(next) > 1.0:
		next = signf(next)
		_wheel_speed = 0.0
	return next
