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
## A lorry's twelve gears are six in two ranges, like the places of a gear lever: which one is in, and which one has
## been chosen for the next move of the lever or press of the clutch.
var high_range := false
var range_wanted := false
var mode := "auto" # gearbox mode in effect
var recover_point: Callable # world can supply a safe transform near a position
var recovered: Callable # clears the place where it was put
var reset_by: Callable # does a reset with the jump hidden; without it the jump is seen

var _reverse_hold := 0.0
var _auto_reverse := false
var _flipped_time := 0.0
var _digs_time := 0.0 # seconds of gas without getting away
var _stands_time := 0.0 # seconds of gas without moving
var _last_shifter := UNKNOWN
var _clutch_for := 0.0 # seconds the clutch has been down
var _lever_off := 0.0 # seconds the gearbox has not been in the gear the lever is in
var _stall_told := false
var _holding := false # keeping to a straight line with nothing pressed
var _hold_yaw := 0.0
var _soft_throttle := 0.0
var _soft_brake := 0.0
var _eased := Vector2.ZERO # how much of the accelerator and the brake is being held back
var _no_abs := false # nothing in the vehicle keeps its wheels from locking
var _no_tc := false # or from spinning
var _turned := 0.0 # how fast the vehicle turned a tick ago, and how quickly that changes
var _swing := 0.0
var _waits := false # autodrive has given up, and nobody has touched the pedals yet
var _rim_rest := NAN # where a real wheel was when autodrive began to steer
var _led_for := 0.0 # seconds since then
var _against := 0.0 # seconds that it has stood away from where autodrive wants it
var _held := 0.0 # seconds a steering key has been down
var _held_way := 0.0
var _wheel_speed := 0.0 # how fast the wheel is being turned on keys, a stick or autodrive, degrees a second


const UNKNOWN := -99 # where the lever is has yet to be looked at
const A_RANGE := 6 # gears


func _ready() -> void:
	process_physics_priority = -50
	Controls.action.connect(_on_action)
	Controls.level_changed.connect(func(_l: int) -> void: apply_settings())
	Controls.wheel_changed.connect(apply_settings)
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("drive/") or key.begins_with("wheel/range"):
			apply_settings())


## Degrees the wheel turns from lock to lock in this vehicle: its own, or the player's choice,
## and never more than the wheel on the desk can turn.
static func lock_degrees(spec: Dictionary) -> float:
	var own := int(Settings.v("drive/steer_rotation"))
	var lock := float(own) if own > 0 else float(spec["lock_to_lock_deg"])
	if Controls.level >= Controls.Level.WHEEL:
		lock = minf(lock, Controls.most_range())
	return clampf(lock, 90.0, 2600.0)


## How much steering a wheel turned by a share of the lock gives. middle is how quickly the car answers round the
## centre, 0.5 to 1.5: below 1 calmer there and quicker further out, above 1 the other way. Full lock stays full lock.
static func answer(share: float, middle: float) -> float:
	var x := clampf(share, -1.0, 1.0)
	return middle * x + (1.0 - middle) * x * x * x


## The other way round: how far a wheel has to be turned, in degrees, for that much steering.
func rim_for(steering: float) -> float:
	var middle := float(Settings.v("wheel/middle"))
	var least := -1.0
	var most := 1.0
	for i in 16:
		var x := (least + most) * 0.5
		if answer(x, middle) < steering:
			least = x
		else:
			most = x
	return (least + most) * 0.5 * lock_degrees(vehicle.spec) * 0.5


func attach(v: Vehicle) -> void:
	vehicle = v
	reversing = false
	low_range = false
	high_range = false
	range_wanted = false
	_last_shifter = UNKNOWN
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
	_no_abs = abs_level <= 0.0
	_no_tc = tc_level <= 0.0
	# While autodrive looks after the speed it also changes gear.
	if autodrive_on and auto_mode() != "lane":
		mode = "auto"
	var allow_stall: bool = Settings.v("drive/allow_stall") and mode == "manual_clutch"
	vehicle.apply_settings(abs_level, tc_level, esc_level, mode == "auto", mode != "manual_clutch", allow_stall)
	if mode == "auto":
		vehicle.sim.set_drive_mode(-1 if reversing else 1)
	else:
		_last_shifter = UNKNOWN
	Controls.match_range(lock_degrees(vehicle.spec))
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
	if on and autodrive != null and vehicle != null and String(Settings.v("drive/autodrive_mode")) != "cruise":
		var wrong: String = autodrive.begin(vehicle)
		if wrong != "":
			message.emit("Autodrive cannot start here: %s. Drive to the road first" % wrong)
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
	if two_ranges() and Controls.level == Controls.Level.WHEEL_SHIFTER:
		return "%d%s" % [(vehicle.gear - 1) % A_RANGE + 1, "H" if vehicle.gear > A_RANGE else "L"]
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
				if not _jump_range():
					vehicle.sim.shift_up()
			elif two_ranges():
				choose_range(true) # the lever has the gears, so the paddles have the ranges
		"shift_down":
			if mode == "auto":
				if absf(vehicle.speed) < 2.0 and not reversing and Controls.level >= Controls.Level.WHEEL:
					_set_reverse(true)
			elif Controls.level != Controls.Level.WHEEL_SHIFTER:
				if not _jump_range():
					vehicle.sim.shift_down()
			elif two_ranges():
				choose_range(false)
		"reset":
			if reset_by.is_valid():
				reset_by.call()
			else:
				recover()
		"range":
			# Shift is easily touched, for a screenshot for example: it says and does nothing where it has no use.
			if two_ranges() and (mode != "auto" or Controls.level == Controls.Level.WHEEL_SHIFTER):
				choose_range(not range_wanted)
			elif vehicle.spec.has("low_range_ratio") and Controls.level == Controls.Level.WHEEL_SHIFTER:
				_on_action("low_range")
		"low_range":
			if two_ranges() and mode != "auto" and absf(vehicle.speed) > 1.2:
				choose_range(not range_wanted) # on the move there is nothing to hitch
				return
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


## Whether the gears are twice six, as in a lorry.
func two_ranges() -> bool:
	return vehicle != null and int(vehicle.spec.get("ranges", 1)) == 2


## Chooses the high or the low range. Like the switch on a real gear lever it only says what is wanted: the change is
## made with the next move of the lever or the next press of the clutch, or without a lever at the next gear change.
func choose_range(high: bool) -> void:
	if mode == "auto":
		message.emit("The automatic gearbox changes range by itself")
		return
	range_wanted = high
	var name := "High range" if high else "Low range"
	if high == high_range:
		message.emit(name)
	elif Controls.level != Controls.Level.WHEEL_SHIFTER:
		message.emit(name + " at the next gear change")
	elif mode == "manual_clutch":
		message.emit(name + ": press the clutch or move the lever")
	else:
		message.emit(name + ": move the lever")


## What the range is doing, for the display: "" when there is nothing to say.
func range_text() -> String:
	if low_range:
		return "LOW RANGE"
	if not two_ranges() or mode == "auto":
		return ""
	if range_wanted != high_range:
		return "HIGH RANGE NEXT" if range_wanted else "LOW RANGE NEXT"
	if Controls.level == Controls.Level.WHEEL_SHIFTER:
		return "HIGH RANGE" if high_range else "LOW RANGE"
	return ""


## Without a lever: the first gear change after a range was chosen goes to the same gear of the other six.
func _jump_range() -> bool:
	if not two_ranges() or range_wanted == high_range or vehicle.gear < 1:
		return false
	if mode == "manual_clutch" and Controls.clutch < 0.55:
		message.emit("Press the clutch to change range")
		return true
	var to := vehicle.gear + (A_RANGE if range_wanted else -A_RANGE)
	if _too_fast(to):
		return true
	high_range = range_wanted
	vehicle.sim.set_gear(to)
	return true


## Refuses a range the engine could not follow. The one that is in stays.
func _too_fast(to: int) -> bool:
	var ratio := float(vehicle.spec["gears"][to - 1]) * float(vehicle.spec["final_drive"])
	if absf(vehicle.speed) / float(vehicle.spec["wheel_radius"]) * ratio * 60.0 / TAU < float(vehicle.spec["redline_rpm"]) * 1.05:
		return false
	range_wanted = high_range
	message.emit("Too fast for the low range")
	return true


## The gear the lever's place stands for. Places this gearbox does not have, and reverse while rolling forwards, are neutral.
func lever_gear(place: int) -> int:
	if place < 0:
		return -1 if vehicle.speed < 2.0 else 0
	var g := place + (A_RANGE if place > 0 and two_ranges() and high_range else 0)
	return g if g <= (vehicle.spec["gears"] as Array).size() else 0


## Follows a lever with a place for each gear.
func _use_lever(dt: float, clutch: float) -> void:
	var place := Controls.shifter_gear
	var moved := place != _last_shifter
	var first := _last_shifter == UNKNOWN
	var before := _clutch_for
	_clutch_for = _clutch_for + dt if clutch > 0.55 else 0.0
	var pressed := _clutch_for > 0.02 and before <= 0.02 # a moment late, so that the gearbox knows of it too
	_last_shifter = place
	var range_changed := false
	if two_ranges():
		if range_wanted != high_range and (moved or place == 0 or (clutch > 0.6 and mode == "manual_clutch")):
			if place < 1 or not _too_fast(place + (A_RANGE if range_wanted else 0)):
				high_range = range_wanted
				range_changed = true
	var want := lever_gear(place)
	if moved and not first and want == 0 and place != 0:
		message.emit("Stop before you put it in reverse" if place < 0 else "This gearbox has %d gears" % (vehicle.spec["gears"] as Array).size())
	if want == vehicle.gear:
		_lever_off = 0.0
		if want > 0 and two_ranges() and not Settings.v("ui/told_range"):
			Settings.put_base("ui/told_range", true)
			message.emit("Twelve gears: six low, six high. The paddles or %s choose which, for the next change" % Controls.key_text("range"))
		return
	_lever_off += dt
	if first and mode == "manual_clutch" and _clutch_for == 0.0 and want != 0:
		vehicle.sim.set_gear(0)
		message.emit("Press the clutch to put it in gear")
	elif moved or pressed or range_changed or (_lever_off > 1.0 and (_clutch_for > 0.02 or mode != "manual_clutch")):
		_lever_off = 0.0 # asked again now and then: it may not have gone in the first time
		vehicle.sim.set_gear(want)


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
	if recovered.is_valid():
		recovered.call()


## Stands the vehicle somewhere, stopped and in first gear.
func put(xf: Transform3D) -> void:
	vehicle.place(xf)
	_last_shifter = UNKNOWN
	reversing = false
	_holding = false
	steer = 0.0
	_wheel_speed = 0.0
	if mode == "auto":
		vehicle.sim.set_drive_mode(1)
	_flipped_time = 0.0


## Whether the motor of a real wheel turns it along with autodrive.
func _leads_wheel() -> bool:
	return Controls.wheel != null and Controls.wheel.ffb_available() and float(Settings.v("wheel/ffb_gain")) > 0.05


## Whether somebody steers against autodrive. A wheel that moves the way it is pushed is not a driver: it has to stand
## away from where autodrive wants it for a while. One without a motor stays where it is, unless a hand turns it.
func _hand_on_wheel(dt: float) -> bool:
	var angle := Controls.wheel_angle_deg
	_led_for += dt
	if is_nan(_rim_rest):
		_rim_rest = angle
		_led_for = 0.0
		_against = 0.0
	var off := angle - _rim_rest
	var most := 15.0
	var follows := false
	if _leads_wheel():
		var wanted := rim_for(steer)
		off = angle - wanted
		most = maxf(15.0, absf(wanted) * 0.2)
		follows = -signf(off) * Controls.wheel_speed_deg > 25.0 or _led_for < 1.5 # on its way there, or only just begun
	_against = _against + dt if absf(off) > most and not follows else 0.0
	return _against > 0.3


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
		var steered := _hand_on_wheel(dt) if on_wheel and auto != "cruise" else (not on_wheel and absf(Controls.steer_request) > 0.5)
		if (b > 0.3 and auto != "lane") or (steered and auto != "cruise"):
			set_autodrive(false)
			auto = ""
	if auto == "" or auto == "cruise":
		_rim_rest = NAN
	if autodrive != null:
		autodrive.steer_only = auto == "lane"
	var cmd: Dictionary = autodrive.drive(vehicle, dt) if auto != "" else {}
	if auto == "full":
		autodrive.watch_progress(vehicle, cmd, dt)
	if auto == "full" and autodrive.gives_up:
		autodrive.fresh()
		set_autodrive(false, "the way is blocked, please drive on yourself")
		auto = ""
		_waits = true
	if _waits:
		# Stands still until the driver does something.
		_waits = auto == "" and t < 0.05 and b < 0.05 and hb < 0.05
		if _waits:
			hb = 1.0

	# --- Steering ---
	if auto == "full" or auto == "lane":
		var aim: float = cmd["steer"]
		if vehicle.trailer != null and bool(cmd.get("reverse", false)):
			aim = _steer_trailer(aim)
		steer = _turn_wheel(dt, aim, absf(speed), 1.5, 0.3)
	elif on_wheel:
		# A real wheel is the driver's own hands: straight through, nothing added.
		steer = answer(Controls.wheel_angle_deg / (lock_degrees(vehicle.spec) * 0.5), float(Settings.v("wheel/middle")))
		_wheel_speed = 0.0
	else:
		steer = _assisted_steer(dt, Controls.steer_request, level == Controls.Level.GAMEPAD)
	if auto == "lane" and not reversing:
		# The driver sets the speed, but a bend that cannot be taken at it has to be slowed for.
		var over: float = speed - autodrive.fastest(vehicle)
		if over > 0.0:
			t = 0.0
			b = maxf(b, clampf(0.1 + over * 0.2, 0.0, 0.8))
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
	if level <= Controls.Level.GAMEPAD and Settings.v("drive/steer_assist"):
		var ease := _ease_off(dt, t, b)
		t *= 1.0 - ease.x
		b *= 1.0 - ease.y

	# --- Gearbox ---
	if auto == "" or auto == "lane":
		if mode == "auto":
			if level == Controls.Level.WHEEL_SHIFTER:
				# The lever only chooses direction when the gearbox is automatic.
				if Controls.shifter_gear > 1 and not vehicle.spec.get("electric", false) and not Settings.v("ui/told_lever"):
					Settings.put_base("ui/told_lever", true)
					message.emit("To use the gear lever, set the gearbox to Manual + clutch in Settings, Driving")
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
			_use_lever(dt, c if mode == "manual_clutch" else 0.0)
			reversing = vehicle.gear < 0
		else:
			reversing = vehicle.gear < 0
			if two_ranges() and vehicle.gear > 0 and vehicle.gear > A_RANGE != high_range and range_wanted == high_range:
				high_range = not high_range # changed gear past the middle
				range_wanted = high_range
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

	vehicle.rim_angle = deg_to_rad(Controls.wheel_angle_deg) if on_wheel and auto != "full" and auto != "lane" else NAN
	vehicle.gear_name = gear_label() if two_ranges() and mode != "auto" else ""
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
	# Gas, and it does not move: something solid is in the way.
	if auto == "" and vehicle.gear != 0 and t > 0.5 and b < 0.1 and hb < 0.1 and vehicle.linear_velocity.length() < 0.5 and _flipped_time == 0.0:
		_stands_time += dt
		if _stands_time > 5.0 and _stands_time - dt <= 5.0:
			message.emit("Something is in the way. Try the other direction, or press R")
	elif vehicle.linear_velocity.length() > 1.5:
		_stands_time = 0.0

	if on_wheel:
		var led := (auto == "full" or auto == "lane") and _leads_wheel()
		ffb.update(dt, vehicle, Controls.wheel, Controls.wheel_angle_deg, Controls.wheel_speed_deg, rim_for(steer) if led else NAN)
		var shift_light := clampf((vehicle.rpm / float(vehicle.spec["redline_rpm"]) - 0.7) / 0.27, 0.0, 1.0)
		Controls.wheel.set_rev_leds(int(round(shift_light * 5.0)))


## A foot feels the wheels spin, lock or run wide and gives a little; a key or a trigger cannot. Returns the share of the
## accelerator and of the brake to hold back, for vehicles whose own aids do not see to it.
func _ease_off(dt: float, gas: float, braking: float) -> Vector2:
	var want := Vector2.ZERO
	if absf(vehicle.speed) > 1.5 and (gas > 0.05 or braking > 0.05):
		var spin := PackedFloat64Array()
		var lock := PackedFloat64Array()
		for w in vehicle.wheel_count:
			var slip := vehicle.wheel_value(w, Vehicle.W_SLIP_RATIO) * signf(vehicle.speed)
			spin.append(slip)
			lock.append(-slip)
		spin.sort()
		lock.sort()
		# The second worst counts: a wheel with no weight on it says nothing.
		if gas > 0.05 and not _no_tc:
			want.x = 0.6 * smoothstep(0.22, 0.5, spin[-2])
		if braking > 0.05 and not _no_abs:
			want.y = 0.85 * smoothstep(0.15, 0.35, lock[-2])
		if braking > 0.05 and Controls.steer_request != 0.0 and vehicle.speed > 3.0:
			# Tyres that have to turn the car as well cannot take all the braking.
			want.y = maxf(want.y, WIDE_BRAKE * smoothstep(1.0, 1.8, absf(vehicle.out[Vehicle.O_FRONT_SLIDE])))
		if gas > 0.05 and Controls.steer_request != 0.0 and vehicle.speed > 3.0 and Controls.level == Controls.Level.KEYBOARD:
			want.x = maxf(want.x, EASE_GAS * smoothstep(0.75, 1.3, absf(vehicle.out[Vehicle.O_FRONT_SLIDE])))
		if gas > 0.05 and vehicle.speed > 3.0 and Controls.level == Controls.Level.KEYBOARD:
			# A key gives all the gas or none, and a strong car needs its rear tyres to hold the bend.
			want.x = maxf(want.x, EASE_REAR * smoothstep(REAR_FROM, REAR_FROM + 0.45, absf(vehicle.out[Vehicle.O_REAR_SLIDE])))
		if gas > 0.05 and vehicle.speed > 3.0 and float(vehicle.spec["assists"]["esc"]) == 0.0:
			# Built without anything that would do it: a foot also lifts when the tail comes round.
			want.x = maxf(want.x, 0.9 * smoothstep(0.9, 1.5, absf(vehicle.out[Vehicle.O_REAR_SLIDE])))
	if _no_tc and gas > 0.05 and absf(vehicle.speed) > 0.3 and want.x <= _eased.x:
		_eased.x = clampf(_eased.x + dt * _feel_for_spin(), want.x, 0.95)
	else:
		_eased.x = move_toward(_eased.x, want.x, dt * (8.0 if want.x > _eased.x else 2.0))
	# Whoever does not get away keeps the foot down: the wheels have to dig their way out.
	var away := vehicle.speed * (-1.0 if vehicle.gear < 0 else 1.0)
	if gas < 0.5 or away > 3.0:
		_digs_time = 0.0
	elif away < 1.5:
		_digs_time += dt
	if _digs_time > 0.6:
		_eased.x = minf(_eased.x, 0.5)
	if _no_abs and braking > 0.05 and absf(vehicle.speed) > 1.5:
		_eased.y = clampf(_eased.y + dt * _feel_for_lock(), 0.0, 0.95)
	else:
		_eased.y = move_toward(_eased.y, want.y, dt * (12.0 if want.y > _eased.y else 3.0))
	return _eased


## Brakes just short of locking, for a vehicle without anti-lock: off quickly when a wheel begins to lag behind the
## road, on again gently. Returns how fast to let the brake go, a second; below zero is pressing it again.
func _feel_for_lock() -> float:
	# With the wheel turned the tyres slip a little more anyway.
	var over := _slipping(-1.0) / (LOCKS_AT + 0.02 * absf(Controls.steer_request)) - 1.0
	return minf(over * 8.0, 25.0) if over > 0.0 else over * PRESS_AGAIN


## The same for the gas, for a vehicle without traction control. Getting away from a stand needs more slip.
func _feel_for_spin() -> float:
	var over := _slipping(1.0) / lerpf(0.8, SPINS_AT, smoothstep(0.5, 5.0, absf(vehicle.speed))) - 1.0
	return minf(over * 6.0, 12.0) if over > 0.0 else over * GAS_AGAIN


## How far the wheels of the worst axle run ahead of the road (1) or lag behind it (-1), as a share of the speed.
func _slipping(way: float) -> float:
	var worst := 0.0
	for axle in vehicle.wheel_count / 2:
		# Both wheels by the weight on them: in a bend the light one inside may lag without harm.
		var lag := 0.0
		var weight := 1.0
		for w: int in [axle * 2, axle * 2 + 1]:
			var load_ := maxf(vehicle.wheel_value(w, Vehicle.W_LOAD), 0.0)
			lag += vehicle.wheel_value(w, Vehicle.W_SLIP_RATIO) * signf(vehicle.speed) * way * load_
			weight += load_
		worst = maxf(worst, lag / weight)
	return worst


## Keys and sticks cannot hold a precise angle, so shape the request: the most lock offered is what the front
## tyres can use at this speed, the wheel is wound quickly but softly, slides are caught with some opposite lock,
## and with nothing pressed the car keeps to the line it is on.
func _assisted_steer(dt: float, request: float, analogue: bool) -> float:
	var spec := vehicle.spec
	var v := absf(vehicle.speed)
	var helped: bool = Settings.v("drive/steer_assist")
	var max_steer := deg_to_rad(float(spec["max_steer_deg"]))
	var quick := float(Settings.v("controls/key_steer_speed"))
	if vehicle.trailer != null and reversing and vehicle.speed < 1.0 and Settings.v("drive/trailer_help"):
		_holding = false
		return _turn_wheel(dt, _steer_trailer(request), v, quick * 1.3, 0.3)
	if signf(request) != _held_way:
		_held_way = signf(request)
		_held = 0.0
	_held += dt
	var target := request * _useful_lock(v, analogue)
	if not analogue:
		# A tap asks for a little; only a key that stays down asks for everything.
		target *= lerpf(_along(TAP, v), 1.0, smoothstep(0.0, grow_time(vehicle.spec, v) / clampf(quick, 0.5, 1.5), _held))
	var let_go := absf(request) < 0.02
	var basis := vehicle.global_transform.basis
	var yaw := atan2(basis.z.x, basis.z.z) # grows to the left
	var turning := vehicle.angular_velocity.dot(basis.y)
	_swing = lerpf(_swing, (turning - _turned) / dt, 1.0 - exp(-40.0 * dt))
	_turned = turning
	var hurry := 0.0 # how badly the wheel is needed elsewhere, to catch a slide
	if helped and v > 4.0 and not let_go:
		# The front runs wide: more wheel would only make it worse.
		target *= 1.0 - WIDE_WHEEL * smoothstep(1.05, 1.8, absf(vehicle.out[Vehicle.O_FRONT_SLIDE]))
	if helped and vehicle.speed > 1.0:
		var local_v := basis.inverse() * vehicle.linear_velocity
		var slide := atan2(local_v.x, maxf(absf(local_v.z), 1.0))
		if v > 4.0:
			# The tail is out: steer where the car is going, and ease off as the swing dies.
			var tail := smoothstep(1.0, 1.9, absf(vehicle.out[Vehicle.O_REAR_SLIDE])) * smoothstep(0.03, 0.10, absf(slide)) * smoothstep(4.0, 7.0, v)
			if tail > 0.0:
				var catching := clampf((slide * 0.9 + turning * 0.06) / max_steer, -0.9, 0.9)
				target = lerpf(target, target * 0.35 + catching, tail)
				hurry = tail
		if let_go and vehicle.wheels_on_ground() >= 2 and hurry < 0.3:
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
				# Stop the swing before the wheels point straight again, or the car runs on for a second.
				# Looks a moment ahead, for wheel and tyres answer late: else it would swing back the other way.
				var soon := turning + _swing * SWING_AHEAD
				if soon * turning > 0.0:
					target += clampf(soon * reach / max_steer * SWING_STOP, -0.25, 0.25) * smoothstep(10.0, 24.0, v)
		else:
			_holding = false
	else:
		_holding = false
	return _wind_wheel(dt, clampf(target, -1.0, 1.0), v, quick * (1.25 if analogue else 1.0), hurry, let_go)


## Figures for keys and sticks at rest, then at 3, 8, 14, 22 and 33 m/s; a pair is for a sports car and a heavy
## lorry. Quick in a town, where a corner is over in two seconds; calm on the open road, where little wheel does much.
const SPEEDS := [0.0, 3.0, 8.0, 14.0, 22.0, 33.0]
## How fast the wheel is wound, degrees a second at the rim.
static var wind := [[900.0, 860.0, 720.0, 560.0, 380.0, 300.0], [700.0, 680.0, 560.0, 420.0, 280.0, 230.0]]
## Seconds to get going and to settle, with a key down and after letting go.
static var settle := [[0.08, 0.08, 0.08, 0.09, 0.11, 0.13], [0.13, 0.13, 0.13, 0.15, 0.20, 0.23]]
static var settle_back := [[0.07, 0.07, 0.06, 0.06, 0.07, 0.08], [0.11, 0.11, 0.10, 0.10, 0.14, 0.15]]
## How much of its extra speed a slow rack keeps on its way back in a town.
static var SLOW_BACK := 0.25
## Share of the lock a key asks for the moment it goes down, and the seconds until it asks for all of it.
static var TAP := [1.0, 1.0, 0.70, 0.35, 0.28, 0.30]
static var GROW := [[0.10, 0.15, 0.30, 0.60, 0.54, 0.68], [0.10, 0.15, 0.30, 0.60, 0.34, 0.42]]


## Seconds until a held key asks for all of it: a car's nose follows at once, so it gets longer than a heavy vehicle's.
static func grow_time(spec: Dictionary, speed: float) -> float:
	return lerpf(_along(GROW[0], speed), _along(GROW[1], speed), float(spec.get("steer_feel", 0.35)))


static func _along(list: Array, v: float) -> float:
	for i in range(1, SPEEDS.size()):
		if v < SPEEDS[i]:
			return lerpf(list[i - 1], list[i], (v - SPEEDS[i - 1]) / (SPEEDS[i] - SPEEDS[i - 1]))
	return list[-1]


## Winds the wheel towards an angle for keys and sticks: it starts softly, has a top speed and settles without
## going past. quick scales it all; hurry (0 to 1) is for catching a slide.
func _wind_wheel(dt: float, target: float, v: float, quick: float, hurry: float, let_go: bool) -> float:
	var half := float(vehicle.spec["lock_to_lock_deg"]) * 0.5 # as built: the rotation chosen for a real wheel is not for keys
	var weight := float(vehicle.spec.get("steer_feel", 0.35))
	var top := lerpf(_along(wind[0], v), _along(wind[1], v), weight) * quick * (1.0 + hurry)
	var soft: Array = settle_back if let_go else settle
	# A slow rack is work for arms, not for a key: every car's wheel gets to the same place in about the same time.
	var rack := clampf(half * 2.0 / RACK, 0.8, 2.0)
	# At walking pace only the heaviest run back slowly, for a bus swung past straight; a camper must not lose its line.
	var big := lerpf(smoothstep(0.6, 1.0, weight), weight, smoothstep(8.0, 14.0, v)) if let_go else weight
	var share := lerpf(1.0, lerpf(SLOW_BACK, 1.0, smoothstep(6.0, 9.0, v)), big) if let_go and rack > 1.0 else 1.0
	top *= lerpf(1.0, rack, RACK_SHARE * share)
	if not let_go and target * steer < 0.0:
		top *= ACROSS # the other way is asked for: no time to lose getting out of this one
	top = minf(top, lerpf(1400.0, 445.0, smoothstep(8.0, 16.0, v)) * maxf(quick, 1.0) * (1.0 + hurry)) # on the open road no faster than hands
	if let_go:
		top *= lerpf(1.25, 1.0, smoothstep(8.0, 20.0, v)) # by itself it runs back faster than arms wind it
	var gather := lerpf(_along(soft[0], v), _along(soft[1], v), big) / clampf(quick, 0.6, 1.6) * (1.0 - 0.6 * hurry)
	if _holding:
		gather = minf(gather, 0.10)
	var want := clampf((target - steer) * half / gather, -top, top)
	_wheel_speed = move_toward(_wheel_speed, want, top / gather * dt)
	var next := steer + _wheel_speed * dt / half
	if absf(next) > 1.0:
		next = signf(next)
		_wheel_speed = 0.0
	return next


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
func _useful_lock(v: float, analogue := false) -> float:
	var spec := vehicle.spec
	var max_steer := deg_to_rad(float(spec["max_steer_deg"]))
	var peak := deg_to_rad(float(spec.get("tyre_peak_slip_angle_deg", 8.0)))
	var slick := clampf(maxf(vehicle.wetness * 0.28, vehicle.snow_cover * 0.55), 0.0, 0.6)
	var calm_grip := _along(KEY_GRIP, v)
	if analogue:
		calm_grip = lerpf(calm_grip, 0.95, 0.25) # a thumb can hold back by itself
	var grip := 9.81 * float(spec.get("tyre_mu", 1.0)) * (1.0 - slick) * calm_grip
	var tip := 9.81 * vehicle.safe_g() * (0.66 if vehicle.trailer != null else 1.0)
	var calm := lerpf(1.0, 0.66, smoothstep(0.6, 1.0, float(spec.get("steer_feel", 0.35)))) # nobody throws a lorry about
	var share := clampf(minf(tip / grip, calm), 0.2, 1.0)
	return clampf((peak * KEY_SLIP * pow(share * calm_grip / 0.95, 2.0) + atan(float(spec["wheelbase"]) * grip * share / maxf(v * v, 1.0))) / max_steer, 0.03, 1.0)


## Share of the best slip angle, and of the grip, that a held key asks for in a steady bend. The rest is kept
## back: right at the limit the front tyres go vague, and the car would answer late and then all at once. The
## faster, the more is kept back: nobody can judge the limit at 120 km/h with a key.
static var KEY_SLIP := 0.36
static var KEY_GRIP := [0.95, 0.95, 0.95, 0.80, 0.60, 0.50]
static var EASE_GAS := 0.7
static var EASE_REAR := 0.85
static var REAR_FROM := 0.35
## Degrees from lock to lock that the winding speeds below are for, how far other racks are evened out, and how much
## faster the wheel goes when the other way is asked for.
static var RACK := 860.0
static var RACK_SHARE := 1.0
static var ACROSS := 1.6
## Share of the brake and of the wheel given back while the front runs wide.
static var WIDE_BRAKE := 0.8
static var WIDE_WHEEL := 0.2
## After letting go: how hard the swing is stopped, and how many seconds ahead that looks.
static var SWING_STOP := 0.8
static var SWING_AHEAD := 0.12
## How far a wheel may lag behind the road under braking without anti-lock.
static var LOCKS_AT := 0.10
## How quickly that brake is pressed again, a second.
static var PRESS_AGAIN := 4.0
## The same for spinning under gas.
static var SPINS_AT := 0.10
static var GAS_AGAIN := 1.5


## For autodrive, and for backing up with a trailer: moves the wheel towards an angle the way arms do. It gathers
## speed, has a top speed and slows before it gets there. Heavy vehicles are slower to wind. quick scales it all; hurry (0 to 1) is for
## catching a slide.
func _turn_wheel(dt: float, target: float, v: float, quick: float, hurry: float) -> float:
	var half := minf(lock_degrees(vehicle.spec), 900.0) * 0.5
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
