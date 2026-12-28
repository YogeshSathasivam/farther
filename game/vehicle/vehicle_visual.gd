class_name VehicleVisual
extends Node3D
## What a vehicle looks like: body, wheels that follow the suspension, lamps, wipers and live
## instruments. The shapes come from assets/vehicles; the player's choices come from VehicleOptions.

const WIPER_SWEEP := 1.62 # radians
const BLINK := 0.36 # seconds on, then the same off

signal blinked(on: bool)
signal wiped

var vehicle: Vehicle
var spec: Dictionary
var options := {}
var wheel_nodes: Array[Node3D] = []
var spin_nodes: Array[Node3D] = []
var shadow: ContactShadow
var body: Node3D
var _tipped := Vector2.ZERO # how much further over than it is the body is drawn: nose up, left side down; radians
var _at_rest := Vector2.ZERO # how it stands on its springs when nothing pulls
var _knows_rest := false
var _was_going := Vector3.ZERO
var _pull := Vector3.ZERO
var paint: ShaderMaterial
var roof_paint: ShaderMaterial
var tyre: ShaderMaterial
var glass: Array[ShaderMaterial] = []
var lamps := {}
var own := {}
var lights_on := false
var _lamp_kind := -1 # whether the lamps have a shape and shadows; they are set up again when that changes
var full_beam := false ## what the driver asked for; it shows only while the lights are on
var headlights: Array[SpotLight3D] = []
var steering_wheel: Node3D
var driver: DriverArms # nobody is seen in the car until `driver.seen` says so
var wipers: Array[Node3D] = []
var cluster: MeshInstance3D
var screen: MeshInstance3D
var plate_text := ""
var ride := 0.0
var is_player := false
var driven := false ## someone sits at the wheel although it is not the player's car
var mirror: ShaderMaterial
var glow: OmniLight3D
var plate_lamp: OmniLight3D
var rear_glow: Array[OmniLight3D] = [] # left indicator, tail and brake, right indicator
var instruments: Instruments
var cabin_lamps: Array[Light3D] = []
var rain := 0.0
var doors := VehicleDoors.new()
var boards := {} # route displays, fare meter and the words on the roof sign, by name
var route := ["", ""] # number and place on the displays
var roof_sign := 1 # the taxi's: 0 off, 1 lit and for hire, 2 taken (dark, with the meter running)
var fare := ""

var _blink_time := 0.0
var _blink_on := false
var _wipe := 0.0 # 0..2: out and back
var _wipe_rest := 0.0
var _dirt := 0.0
var _wet := 0.0
var _steer_was := 0.0 # the wheel's angle at the last two physics steps, clockwise in radians
var _steer_now := 0.0
var _steer_drawn := 0.0


func setup(v: Vehicle, colour: Color = Color(-1, 0, 0)) -> void:
	for step in setup_steps(v, v.spec_id, v.spec, colour):
		step.call()


## The same in pieces, for spreading over several frames.
func setup_steps(v: Vehicle, id: String, its_spec: Dictionary, colour: Color = Color(-1, 0, 0)) -> Array[Callable]:
	vehicle = v
	var chosen := {}
	for key: String in VehicleOptions.DEFAULTS:
		chosen[key] = VehicleOptions.get_value(id, key)
	return dress_steps(id, its_spec, colour, chosen)


## Shows the player's latest choices on the vehicle already standing there.
func apply_options() -> void:
	setup(vehicle, VehicleSpecs.paint_colour(vehicle.spec_id))


## Builds the vehicle without needing a driving one, for showrooms and pictures.
func dress(id: String, its_spec: Dictionary, colour: Color, chosen: Dictionary) -> void:
	for step in dress_steps(id, its_spec, colour, chosen):
		step.call()


func dress_steps(id: String, its_spec: Dictionary, colour: Color, chosen: Dictionary) -> Array[Callable]:
	spec = its_spec
	options = chosen
	var steps: Array[Callable] = [_strip]
	steps.append_array(VehicleModel.build_steps(self, id, colour if colour.r >= 0.0 else spec["paint"]))
	steps.append_array([_light_up, _write_on, _set_wiper_glass, _hang_dials, _hang_mirrors, _show])
	return steps


func _strip() -> void:
	body = null
	for c in get_children():
		remove_child(c)
		c.queue_free()
	wheel_nodes.clear()
	spin_nodes.clear()
	headlights.clear()
	cabin_lamps.clear()
	wipers.clear()
	glass.clear()
	doors.setup(spec)
	boards.clear()
	steering_wheel = null
	driver = null
	cluster = null
	screen = null
	instruments = null


func _light_up() -> void:
	if body == null:
		return
	shadow = ContactShadow.make(spec)
	add_child(shadow)
	_build_lights()
	glow = null
	rear_glow = []
	plate_lamp = null
	if is_player:
		_build_glow()
		_build_rear_glow()
		_build_cabin_lamps()


func _write_on() -> void:
	if body == null:
		return
	_plates()
	_roof_words()
	set_route(route[0], route[1])
	set_fare(fare)


func _hang_dials() -> void:
	if is_player and cluster != null:
		instruments = Instruments.new()
		add_child(instruments)
		instruments.setup(self)


func _hang_mirrors() -> void:
	if body != null and is_player and vehicle != null and not vehicle.freeze:
		var mirrors := Mirrors.new()
		add_child(mirrors)
		mirrors.setup(self, mirror)


func _show() -> void:
	if body == null:
		push_error("No model for this vehicle")
		return
	set_lights(lights_on)


## The faint light in the cabin for driving in the dark. It hangs in the middle by the mirror, well away
## from arms that pass over the wheel, and has no shine of its own to show in the windscreen.
func _build_glow() -> void:
	glow = OmniLight3D.new()
	var seat: Vector3 = spec["seat"]
	glow.position = Vector3(seat.x * 0.25, seat.y + 0.01, seat.z - 0.30)
	glow.omni_range = 1.5
	glow.omni_attenuation = 1.0
	glow.light_energy = 0.42 * float(spec.get("glow", 1.0)) # pale cabs need less of it
	glow.light_color = Color(0.82, 0.90, 1.0)
	glow.light_specular = 0.0
	glow.visible = false
	add_child(glow)


## What the lamps at the back throw on the road: nothing to see by day, a faint red by night, more when braking.
## Only the player's own car has these.
func _build_rear_glow() -> void:
	var back: float = float(spec["length"]) * 0.5 + VehicleSpecs.body_middle(spec)
	var up: float = float(spec["clearance"]) + minf(float(spec["height"]), 1.9) * 0.40
	rear_glow = []
	for side: float in [-1.0, 0.0, 1.0]:
		var l := OmniLight3D.new()
		l.position = Vector3(side * float(spec["width"]) * 0.46, up, back + (0.45 if side == 0.0 else 0.25))
		l.omni_range = 4.5 if side == 0.0 else 3.0
		l.omni_attenuation = 1.6
		l.light_color = Color(1.0, 0.07, 0.03) if side == 0.0 else Color(1.0, 0.45, 0.06)
		l.light_specular = 0.0 # on a wet road it would show as a dot where no lamp is
		l.light_cull_mask = 0xFFFFF & ~(1 << (CarProbe.CAR_LAYER - 1)) # lights the road, not the car itself
		l.light_energy = 0.0
		l.visible = false
		add_child(l)
		rear_glow.append(l)


## The light in a cabin for passengers. It falls on the vehicle only, never on the road through the floor.
func _build_cabin_lamps() -> void:
	for at: Vector3 in spec.get("cabin_lights", []):
		var l := OmniLight3D.new()
		l.position = at
		l.omni_range = 4.6
		l.omni_attenuation = 1.1
		l.light_color = Color(0.95, 0.97, 1.0)
		l.light_energy = 0.9
		l.light_specular = 0.15
		l.light_cull_mask = 1 << (CarProbe.CAR_LAYER - 1)
		l.visible = false
		add_child(l)
		cabin_lamps.append(l)


func _glow(i: int, energy: float) -> void:
	if vehicle != null:
		# Against daylight they are nothing, and snow throws back many times what asphalt does.
		energy = snappedf(energy * Headlamps.strength * (1.0 - 0.7 * vehicle.snow_cover), 0.002)
		energy = 0.0 if energy < 0.008 else energy
	if i < rear_glow.size() and rear_glow[i].light_energy != energy:
		rear_glow[i].light_energy = energy
		rear_glow[i].visible = energy > 0.0


func _build_lights() -> void:
	var length: float = spec["length"]
	var width: float = spec["width"]
	var nose := VehicleSpecs.body_middle(spec) - length * 0.5
	var y: float = float(spec["clearance"]) + (float(spec["height"]) - float(spec["clearance"])) * (0.4 if float(spec["height"]) < 2.2 else 0.18)
	for i in 2: # both dipped lamps in one, and what full beam adds
		var l := SpotLight3D.new()
		# A flat upright front would have them behind its own panel, and in its shadow.
		l.position = Vector3(0.0, y, nose + (0.12 if float(spec["height"]) < 2.2 else -0.05))
		l.visible = false
		l.shadow_blur = 1.5
		add_child(l)
		headlights.append(l)
	_lamp_kind = -1
	_adapt_lamps()


func _plates() -> void:
	var text := plate_text.strip_edges().to_upper()
	if text == "":
		text = String(spec.get("make", "FAR")).left(3).to_upper() + " " + str(100 + absi(String(spec.get("model", "")).hash()) % 900)
	for node: Node in body.find_children("extras", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			if src == null or src.resource_name != "plate":
				continue
			var a := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var n: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
			for sheet: float in [-1.0, 1.0]:
				var mid := Vector3.ZERO
				var face := Vector3.ZERO
				var k := 0
				for i in v.size():
					if signf(v[i].z) == sheet:
						mid += v[i]
						face += n[i]
						k += 1
				if k == 0:
					continue
				var label := Label3D.new()
				label.text = text
				label.font_size = 96
				label.pixel_size = 0.00088
				label.outline_size = 0
				label.modulate = Color(0.015, 0.02, 0.05)
				label.shaded = true
				label.double_sided = false
				label.alpha_cut = Label3D.ALPHA_CUT_DISCARD
				label.visibility_range_end = 45.0
				label.width = 520.0
				body.add_child(label)
				var out := (mi.basis * face).normalized()
				var up := (Vector3.UP - out * out.y).normalized()
				label.transform = Transform3D(Basis(up.cross(out), up, out), mi.transform * (mid / k) + out * 0.0015)
				if is_player and sheet > 0.0:
					plate_lamp = OmniLight3D.new()
					plate_lamp.position = label.position + out * 0.10 + up * 0.10
					plate_lamp.omni_range = 0.55
					plate_lamp.light_energy = 0.12
					plate_lamp.light_color = Color(1.0, 0.97, 0.9)
					plate_lamp.light_specular = 0.0
					plate_lamp.visible = lights_on
					body.add_child(plate_lamp)


## Tells the windscreen where its wipers are, so they really clear the rain.
func _set_wiper_glass() -> void:
	if glass.is_empty() or wipers.is_empty():
		return
	var at: Array[Vector3] = []
	var xs: Array[Vector3] = []
	var ys: Array[Vector3] = []
	var lens: Array[float] = []
	for w: Node3D in wipers:
		var t := (w.get_parent() as Node3D).transform
		at.append(t.origin)
		# The wiper's frame: x to the car's left, y up the glass, z out of it.
		var x := -t.basis.x
		var up := t.basis.y
		xs.append(x)
		ys.append(up)
		lens.append((w as MeshInstance3D).mesh.get_aabb().size.length() * 0.98)
	while at.size() < 2:
		at.append(at[0]); xs.append(xs[0]); ys.append(ys[0]); lens.append(lens[0])
	var g := glass[0]
	g.set_shader_parameter("wiped", true)
	g.set_shader_parameter("wiper_at", at)
	g.set_shader_parameter("wiper_x", xs)
	g.set_shader_parameter("wiper_y", ys)
	g.set_shader_parameter("wiper_len", lens)
	g.set_shader_parameter("wiper_max", WIPER_SWEEP)


func set_lights(on: bool) -> void:
	lights_on = on
	if glow != null:
		glow.visible = on and vehicle != null and not vehicle.freeze
	if plate_lamp != null:
		plate_lamp.visible = on
	headlights[0].visible = on
	headlights[1].visible = on and full_beam
	_adapt_lamps()
	_lamp("headlight", 9.0 if on else 0.0)
	_lamp("drl", 3.0 if on else 1.6)
	set_roof_sign(roof_sign)
	set_cabin_lamps(on)


## Dims the lamps by day, and saves their shadow when nobody could see it. On Low nothing is drawn into the shadow,
## which is there only because the picture of the beam needs one.
func _adapt_lamps() -> void:
	var shaped := lights_on and is_player and Headlamps.strength > 0.15
	var casters := GraphicsControl.level() > 0
	var kind := int(shaped) + 2 * int(casters)
	if kind != _lamp_kind:
		_lamp_kind = kind
		Headlamps.dip(headlights[0], 1.0, shaped, casters)
		Headlamps.reach(headlights[1], shaped and casters)
	for l in headlights:
		Headlamps.refresh(l)
	if is_player and is_inside_tree():
		var car := get_global_transform_interpolated()
		Headlamps.shine_from(car * Transform3D(Basis.IDENTITY, headlights[0].position), Headlamps.strength if lights_on else 0.0, full_beam)


func set_full_beam(on: bool) -> void:
	full_beam = on
	set_lights(lights_on or on)


func _lamp(n: String, energy: float) -> void:
	var m: StandardMaterial3D = lamps.get(n)
	if m != null and m.emission_energy_multiplier != energy:
		m.emission_energy_multiplier = energy


## What the route displays say, on the front, the side and the back.
func set_route(number: String, place: String) -> void:
	route = [number, place]
	if String(spec.get("category", "")) == "bus" and number == "" and place == "":
		place = "Not in service"
	_board("display_front", LedBoard.route.bind(number, place), Vector2i(128, 16))
	_board("display_side", LedBoard.route.bind(number, place), Vector2i(96, 10))
	_board("display_rear", LedBoard.route.bind(number, "" if number != "" else place), Vector2i(48, 16))


## What the taxi's meter shows, such as "12.40". Empty leaves it saying it is free.
func set_fare(figures: String) -> void:
	fare = figures
	_board("meter", (func(size: Vector2i) -> Material: return LedBoard.meter(size, "" if figures == "" else "", figures if figures != "" else "FREE", LedBoard.RED if figures != "" else Color(0.15, 1.0, 0.3))), Vector2i(34, 9))


## The sign on a taxi's roof: 0 off, 1 lit and for hire, 2 taken.
func set_roof_sign(state: int) -> void:
	roof_sign = state
	var m: StandardMaterial3D = own.get("taxi_sign")
	if m != null:
		m.emission_energy_multiplier = (3.2 if lights_on else 1.3) if state == 1 else 0.0


## The lamps along the ceiling of a bus, or in a camper.
func set_cabin_lamps(on: bool) -> void:
	var m: StandardMaterial3D = own.get("tube_light")
	if m != null:
		m.emission_energy_multiplier = 2.6 if on else 0.0
	for l in cabin_lamps:
		l.visible = on


func _board(n: String, make: Callable, size: Vector2i) -> void:
	if boards.has(n):
		(boards[n] as MeshInstance3D).set_surface_override_material(0, make.call(size))


func _roof_words() -> void:
	for n: String in ["taxi_word_f", "taxi_word_r"]:
		if not boards.has(n):
			continue
		var sheet: MeshInstance3D = boards[n]
		var a := sheet.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var out: Vector3 = (sheet.basis * (a[Mesh.ARRAY_NORMAL] as PackedVector3Array)[0]).normalized()
		var mid := Vector3.ZERO
		for p in v:
			mid += p / v.size()
		sheet.visible = false
		var label := Label3D.new()
		label.text = "TAXI"
		label.font_size = 96
		label.pixel_size = 0.00105
		label.outline_size = 10
		label.outline_modulate = Color(0.02, 0.02, 0.02)
		label.modulate = Color(0.02, 0.02, 0.02)
		label.double_sided = false
		label.alpha_cut = Label3D.ALPHA_CUT_DISCARD
		label.visibility_range_end = 60.0
		body.add_child(label)
		var up := (Vector3.UP - out * out.y).normalized()
		label.transform = Transform3D(Basis(up.cross(out), up, out), sheet.transform * mid + out * 0.002)


## How dirty and how wet the car is, 0 to 1.
func set_grime(dirt: float, wet: float) -> void:
	if absf(dirt - _dirt) < 0.01 and absf(wet - _wet) < 0.02:
		return
	_dirt = dirt
	_wet = wet
	for m: ShaderMaterial in [paint, roof_paint, tyre]:
		if m != null:
			m.set_shader_parameter("dirt", dirt)
			m.set_shader_parameter("wet", wet)
	for m: ShaderMaterial in glass:
		m.set_shader_parameter("dirt", dirt * 0.5)


func set_rain(amount: float) -> void:
	if absf(amount - rain) < 0.01 and not (amount == 0.0 and rain != 0.0):
		return
	rain = amount
	for m: ShaderMaterial in [paint, roof_paint] + glass:
		if m != null:
			m.set_shader_parameter("rain", amount)


## Turns the steering wheel, and the driver's hands with it, smoothly between physics steps.
func _turn_wheel(dt: float) -> void:
	if steering_wheel == null or vehicle == null:
		return
	var to := lerpf(_steer_was, _steer_now, Engine.get_physics_interpolation_fraction())
	_steer_drawn = move_toward(_steer_drawn, to, dt * 45.0) # never faster than anything but a reset
	steering_wheel.rotation.z = -_steer_drawn
	if driver != null:
		driver.follow(_steer_drawn, dt)


func _process(dt: float) -> void:
	_turn_wheel(dt)
	if lights_on:
		_adapt_lamps()
	doors.process(dt)
	var indicator := vehicle.indicator if vehicle != null else 0
	var wiper_speed := vehicle.wipers if vehicle != null else 0
	# Indicators.
	if indicator != 0:
		_blink_time += dt
		var on := fmod(_blink_time, BLINK * 2.0) < BLINK
		if on != _blink_on:
			_blink_on = on
			blinked.emit(on)
	elif _blink_on or _blink_time > 0.0:
		_blink_on = false
		_blink_time = 0.0
	if vehicle != null:
		vehicle.indicator_lit = _blink_on
	_lamp("ind_l", 16.0 if _blink_on and (indicator == -1 or indicator == 2) else 0.0)
	_lamp("ind_r", 16.0 if _blink_on and (indicator == 1 or indicator == 2) else 0.0)
	# Wipers: one sweep out and back, then a rest that depends on the setting.
	if wiper_speed > 0 or _wipe > 0.0:
		if _wipe_rest > 0.0:
			_wipe_rest -= dt
		else:
			if _wipe == 0.0:
				wiped.emit()
			_wipe += dt * (1.9 if wiper_speed >= 2 else 1.35)
			if _wipe >= 2.0:
				_wipe = 0.0
				_wipe_rest = 0.0 if wiper_speed >= 2 else 1.1
	var out := _wipe if _wipe <= 1.0 else 2.0 - _wipe
	var a := (0.5 - 0.5 * cos(out * PI)) * WIPER_SWEEP
	for w: Node3D in wipers:
		w.rotation.z = -a
	if rain > 0.0 and not glass.is_empty():
		glass[0].set_shader_parameter("wiper_angle", a)
		glass[0].set_shader_parameter("wiper_going", 1.0 if _wipe <= 1.0 else -1.0)
		for m: ShaderMaterial in glass:
			m.set_shader_parameter("speed", absf(vehicle.speed) if vehicle != null else 0.0)


## From outside the body is drawn a little further over on its springs than it is, because a true dive of one degree can
## hardly be seen from behind. Slow enough to leave bumps as they are, and nothing at all from the seat, where the view
## moves with the body. Only a picture: the vehicle itself knows nothing of it.
func _tip(dt: float) -> void:
	var last := vehicle.wheel_count - 1
	var a := vehicle.wheel_local_position(0)
	var b := vehicle.wheel_local_position(1)
	var c := vehicle.wheel_local_position(last - 1)
	var d := vehicle.wheel_local_position(last)
	var now := Vector2((c.y + d.y - a.y - b.y) * 0.5 / (c.z - a.z), (a.y + c.y - b.y - d.y) * 0.5 / (b.x - a.x))
	var pull := (vehicle.linear_velocity - _was_going) / maxf(dt, 0.001)
	_was_going = vehicle.linear_velocity
	var grounded := vehicle.wheels_on_ground() == vehicle.wheel_count
	_pull = _pull.lerp(pull, minf(dt * 6.0, 1.0))
	if grounded and (not _knows_rest or _pull.length() < 0.7): # how it stands when nothing pulls, whatever it carries
		_at_rest = _at_rest.lerp(now, minf(dt * 2.0, 1.0)) if _knows_rest else now
		_knows_rest = true
	var much: float = spec.get("show_springs", 0.45)
	var most := deg_to_rad(1.4) * much
	var aim := ((now - _at_rest) * much).clampf(-most, most) if grounded and _knows_rest else Vector2.ZERO
	if _on_board():
		aim = Vector2.ZERO
		_tipped = Vector2.ZERO
	_tipped = _tipped.lerp(aim, minf(dt * 7.0, 1.0))
	if aim == Vector2.ZERO and _tipped.length() < 0.0001:
		_tipped = Vector2.ZERO
	var over := Basis.from_euler(Vector3(_tipped.x, 0.0, _tipped.y))
	# The arches have little room left over loaded wheels: rather than sink on to them, the body rises at the other end.
	var sinks := 0.0
	for p: Vector3 in [a, b, c, d]:
		sinks = maxf(sinks, p.y - (over * p).y)
	transform = Transform3D(over, Vector3.UP * sinks)


## Is the picture taken from inside this vehicle? The game's own camera is asked for its view: after a long frame it is
## metres behind the car for a moment, and by its place alone the driver would seem to be outside.
func _on_board() -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return false
	var rig := camera.get_parent() as CameraRig
	if rig != null and rig.vehicle == vehicle:
		return not rig.mode in [0, 1, CameraRig.ORBIT]
	var eye := vehicle.global_transform.affine_inverse() * camera.global_position
	return absf(eye.x) < float(spec["width"]) * 0.5 + 0.3 and absf(eye.z - VehicleSpecs.body_middle(spec)) < float(spec["length"]) * 0.5 + 0.6 and eye.y < float(spec["height"]) + 0.3


func _physics_process(dt: float) -> void:
	if vehicle == null or wheel_nodes.is_empty():
		return
	_tip(dt)
	var level := transform.affine_inverse() # wheels and shadow stay on the road, however the body tips
	for i in wheel_nodes.size():
		wheel_nodes[i].transform = level * Transform3D(Basis(Vector3.UP, -vehicle.wheel_steer_angle(i)), vehicle.wheel_drawn_position(i))
		spin_nodes[i].rotation.x = -vehicle.wheel_spin[i]
	shadow.follow(vehicle)
	shadow.transform = level * shadow.transform
	var braking := vehicle.in_brake > 0.04
	_lamp("brake", 8.0 if braking else 0.0)
	_glow(0, 0.16 if _blink_on and (vehicle.indicator == -1 or vehicle.indicator == 2) else 0.0)
	_glow(1, 0.15 if braking else (0.022 if lights_on else 0.0))
	_glow(2, 0.16 if _blink_on and (vehicle.indicator == 1 or vehicle.indicator == 2) else 0.0)
	_lamp("taillight", 2.2 if lights_on else 0.35)
	_lamp("reverse", 5.0 if vehicle.gear < 0 or (vehicle.speed < -0.3 and vehicle.in_throttle > 0.0) else 0.0)
	if steering_wheel != null:
		_steer_was = _steer_now
		_steer_now = vehicle.rim_angle if is_finite(vehicle.rim_angle) else vehicle.in_steer * deg_to_rad((PlayerDriver.lock_degrees(spec) if is_player else float(spec["lock_to_lock_deg"])) * 0.5)
