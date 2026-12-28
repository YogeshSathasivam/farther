class_name DriveSession
extends Node3D
## One drive: a world, the player's vehicle, cameras and the driving display.

var world: Node3D
var vehicle: Vehicle
var visual: VehicleVisual
var driver: PlayerDriver
var rig: CameraRig
var hud: Hud
var audio: DriveAudio
var nav: Navigator
var acts: Activities
var effects: VehicleEffects
var options: Dictionary = {}
var paused := false
## Headlights follow the light outside until the driver switches them by hand.
var auto_lights := true
## The wipers follow the rain until the driver sets them: -1 by themselves, 0 off, 1 slow, 2 fast.
var wiper_mode := -1
var _turned_in := false
var _coming: Array[Node] = [] # a vehicle that is made but not yet in the drive
var _tell_wait := 0.0
var _seated := 0.0 # seconds in the driver's seat


## Builds the drive at once. The menus use start_slowly() instead.
func start(opts: Dictionary) -> void:
	for step in _steps(opts):
		step.call()
	spawn_vehicle(opts.get("vehicle", Settings.v("drive/vehicle")), world.get_spawn())


## Builds the drive a little in every frame, for behind a loading screen. told is called with the share done.
func start_slowly(opts: Dictionary, told: Callable = Callable()) -> void:
	var say := func(share: float) -> void:
		if told.is_valid():
			told.call(share)
	opts["in_slices"] = true
	process_mode = Node.PROCESS_MODE_DISABLED
	VehicleModel.ask(opts.get("vehicle", Settings.v("drive/vehicle")))
	var steps := _steps(opts)
	if world is World:
		steps = steps.slice(0, 1) + (world as World).build_steps() + steps.slice(1)
	var all: Array[Callable] = []
	for i in steps.size():
		all.append(steps[i])
		all.append(say.bind(0.5 * float(i + 1) / float(steps.size())))
	await Slices.run(self, all)
	if not is_inside_tree():
		return
	var spot := Transform3D.IDENTITY
	if world is World:
		var found: Dictionary = await Slices.on_thread(get_tree(), (world as World).find_spot.bind("spawn"))
		if not is_inside_tree():
			return
		say.call(0.7)
		spot = await (world as World).arrive(found)
	else:
		spot = world.get_spawn()
	if not is_inside_tree():
		return
	say.call(0.9)
	await get_tree().process_frame
	while not VehicleModel.there():
		await get_tree().process_frame
		if not is_inside_tree():
			return
	await Slices.run(self, _spawn_steps(opts.get("vehicle", Settings.v("drive/vehicle")), spot))
	VehicleModel.let_go()
	if not is_inside_tree():
		return
	if world is World:
		await Slices.run(self, (world as World).wake_steps(spot.origin))
		if not is_inside_tree():
			return
	await Slices.wake(self, Node.PROCESS_MODE_PAUSABLE)
	if not is_inside_tree():
		return
	say.call(1.0)


func _steps(opts: Dictionary) -> Array[Callable]:
	options = opts
	var kind: String = opts.get("scene", "world")
	if kind == "track" or not ResourceLoader.exists("res://game/world/world.gd"):
		world = TestTrack.new()
	else:
		world = load("res://game/world/world.gd").new()
		world.options = opts
	world.name = "World"
	return [add_child.bind(world), _build_controls, _build_sound, _build_guides, _connect_up]


func _build_controls() -> void:
	driver = PlayerDriver.new()
	driver.name = "Driver"
	add_child(driver)
	rig = CameraRig.new()
	rig.name = "CameraRig"
	add_child(rig)
	var layer := CanvasLayer.new()
	layer.name = "HudLayer"
	layer.visible = false # until there is a vehicle to show
	add_child(layer)
	hud = Hud.new()
	layer.add_child(hud)
	hud.world = world


func _build_sound() -> void:
	if DisplayServer.get_name() != "headless":
		audio = DriveAudio.new()
		audio.name = "Audio"
		audio.session = self
		add_child(audio)


func _build_guides() -> void:
	if world is World:
		nav = Navigator.new()
		nav.name = "Navigator"
		nav.world = world
		nav.driver = driver
		add_child(nav)
		acts = Activities.new()
		acts.name = "Activities"
		acts.world = world
		acts.driver = driver
		acts.nav = nav
		add_child(acts)
		acts.duty = Duty.new()
		acts.duty.name = "Duty"
		acts.duty.session = self
		acts.duty.world = world
		acts.duty.nav = nav
		acts.duty.driver = driver
		acts.duty.acts = acts
		acts.duty.career = Career.me() if bool(options.get("career", false)) else null
		add_child(acts.duty)
		var panel := JobPanel.new()
		panel.duty = acts.duty
		hud.add_sibling(panel)
		acts.message.connect(hud.say)
		acts.chime.connect(func() -> void:
			if audio != null:
				audio.play_once("chime", 0.5, 1.0, "Ambient"))
		hud.nav = nav
		hud.acts = acts


func _connect_up() -> void:
	effects = VehicleEffects.new()
	effects.name = "Effects"
	effects.world = world
	add_child(effects)
	if "shifted" in world:
		world.shifted.append(effects.shift)
		world.shifted.append(func(by: Vector3) -> void: Trailer.shift_all(get_tree(), by))
	driver.message.connect(hud.say)
	driver.recover_point = world.recover
	if world is World:
		driver.recovered = func() -> void: (world as World).make_room(vehicle)
	fader = Fader.new()
	add_child(fader)
	if world is World and smooth():
		driver.reset_by = func() -> void: take(world.find_spot.bind("recover", vehicle.global_transform))
		if acts != null:
			acts.jump = take
	Controls.action.connect(_on_action)
	Controls.level_changed.connect(func(_l: int) -> void: hud.say("Controls: " + Controls.level_name()))


## Whether jumps are hidden and take a moment. Checks without a picture want them done at once.
static func smooth() -> bool:
	return DisplayServer.get_name() != "headless" or Args.has("slowly")


var fader: Fader # black for a moment, over the drive and its display
var moving := false # being taken somewhere behind the dark


## Takes the player somewhere else, or puts them in another vehicle, or both, behind a moment of black.
## find gives the place as World.find_spot() does and may take its time; it runs on a thread.
func take(find: Callable, id: String = "") -> void:
	if moving or vehicle == null:
		return
	moving = true
	await fader.close()
	Fades.watched = false
	if not is_inside_tree():
		return
	if world is World:
		(world as World).jobs.hurry = true
	var from := vehicle.global_position + Vector3(world.origin_x, 0.0, world.origin_z)
	var spot: Dictionary = await Slices.on_thread(get_tree(), find)
	if not is_inside_tree():
		return
	# A new part of the country has to be finished before it is seen; close by, it is there already.
	var far := Vector2(from.x, from.z).distance_to(Vector2(spot["x"], spot["z"])) > 250.0
	var change := id != "" and id != vehicle.spec_id
	if change:
		VehicleModel.ask(id)
	# Everything holds still behind the dark, so that the pieces of the change can be spread over frames.
	if far or change:
		process_mode = Node.PROCESS_MODE_DISABLED
	var xf: Transform3D = await world.arrive(spot)
	if not is_inside_tree():
		return
	if change:
		while not VehicleModel.there():
			await get_tree().process_frame
			if not is_inside_tree():
				return
		await Slices.run(self, _spawn_steps(id, xf))
		VehicleModel.let_go()
		if not is_inside_tree():
			return
		hud.say(vehicle.spec["name"])
	else:
		driver.put(xf)
	rig.snap()
	if far and world is World:
		await Slices.run(self, (world as World).wake_steps(vehicle.global_position))
		if not is_inside_tree():
			return
	if far or change:
		await Slices.wake(self, Node.PROCESS_MODE_PAUSABLE)
		if not is_inside_tree():
			return
	moving = false
	if world is World:
		(world as World).make_room(vehicle)
	# Until all is there and the picture runs evenly again. A slow computer gets longer for the country, but an even
	# picture is not waited for longer than a second and a half.
	var began := Time.get_ticks_msec()
	var there := began # since when all has been there
	var last := Time.get_ticks_usec()
	var quiet := 0
	while quiet < (12 if far else 5) and Time.get_ticks_msec() - began < (40000 if far else 1700) or _bare(began):
		await get_tree().process_frame
		if not is_inside_tree():
			return
		var now := Time.get_ticks_usec()
		var slow := now - last > 28000
		last = now
		if far and not world.is_ready():
			there = Time.get_ticks_msec()
			quiet = 0
			continue
		quiet = 0 if slow and Time.get_ticks_msec() - there < 1500 else quiet + 1
	if world is World:
		(world as World).jobs.hurry = false
	Fades.watched = true
	fader.open()


## The ground round the vehicle is not finished. That is waited for on any computer, for a minute at the most.
func _bare(began: int) -> bool:
	return world is World and Time.get_ticks_msec() - began < 60000 and not (world as World).ground_finished(vehicle.global_position)


func spawn_vehicle(id: String, xf: Transform3D) -> void:
	for step in _spawn_steps(id, xf):
		step.call()


func _spawn_steps(id: String, xf: Transform3D) -> Array[Callable]:
	var v := Vehicle.new()
	var looks := VehicleVisual.new()
	looks.is_player = true
	_coming = [v, looks]
	var steps: Array[Callable] = [_spawn_body.bind(v, looks, id)]
	steps.append_array(looks.setup_steps(v, id, VehicleSpecs.get_spec(id), VehicleSpecs.paint_colour(id)))
	steps.append_array([_spawn_looks, _spawn_place.bind(xf), _spawn_trailer, _spawn_join.bind(id)])
	return steps


func _exit_tree() -> void:
	for n in _coming:
		n.free()
	_coming.clear()


func _spawn_body(v: Vehicle, looks: VehicleVisual, id: String) -> void:
	if vehicle != null:
		vehicle.queue_free()
	vehicle = v
	vehicle.name = "PlayerVehicle"
	add_child(vehicle)
	if acts != null and acts.duty != null:
		vehicle.fitted = acts.duty.fitted_for(id)
	vehicle.setup(id)
	visual = looks
	visual.visible = false # until it is complete
	visual.process_mode = Node.PROCESS_MODE_DISABLED
	vehicle.add_child(visual)
	_coming.clear()


func _spawn_looks() -> void:
	visual.visible = true
	visual.process_mode = Node.PROCESS_MODE_INHERIT
	visual.blinked.connect(func(on: bool) -> void: _sound("tick" if on else "tock"))
	visual.wiped.connect(func() -> void: _sound("wiper"))


func _spawn_place(xf: Transform3D) -> void:
	if world.has_method("surface_at"):
		vehicle.surface_lookup = world.surface_at
	if world.has_method("puddle_at"):
		vehicle.puddle_lookup = world.puddle_at
	if world.has_method("ground_at"):
		vehicle.ground_lookup = world.ground_at
	vehicle.place(xf)
	vehicle.linear_velocity = Vector3.ZERO


func _spawn_trailer() -> void:
	var behind := String(options.get("trailer", Args.text("trailer", "")))
	if behind != "" and vehicle.spec.has("hitch"):
		add_trailer(behind, float(options.get("cargo", Args.number("cargo", 1.0))))


## The rest of the drive gets to know the vehicle.
func _spawn_join(id: String) -> void:
	Settings.set_vehicle(id)
	driver.attach(vehicle)
	rig.attach(vehicle)
	(hud.get_parent() as CanvasLayer).visible = true
	hud.vehicle = vehicle
	hud.driver = driver
	if audio != null:
		audio.attach(vehicle)
	effects.attach(vehicle, visual)
	if nav != null:
		nav.vehicle = vehicle
		acts.attach(vehicle)
	if world.has_method("set_player"):
		world.set_player(vehicle, driver)
	if not bool(options.get("career", false)):
		Settings.put_base("drive/vehicle", id)


## Starts the vehicle off with a trailer already hitched. Kinds are in TrailerSpecs; full is 0 to 1.
func add_trailer(kind: String, full: float) -> Trailer:
	var t := Trailer.new()
	add_child(t)
	t.setup(kind, full)
	t.join(vehicle)
	return t


func _on_action(name: String) -> void:
	match name:
		"next_vehicle":
			var i := VehicleSpecs.ORDER.find(vehicle.spec_id)
			var next: String = VehicleSpecs.ORDER[(i + 1) % VehicleSpecs.ORDER.size()]
			if acts != null and (acts.duty.career != null or acts.duty.busy()):
				next = acts.duty.next_vehicle()
				if next == "":
					hud.say("Finish the job first" if acts.duty.busy() else "This is the only vehicle you have here")
					return
			var xf := vehicle.global_transform
			xf.origin += Vector3.UP * 0.6
			if world is World and smooth():
				take(world.find_spot.bind("recover", xf), next)
			else:
				spawn_vehicle(next, world.recover(xf))
				if world is World:
					(world as World).make_room(vehicle)
				hud.say(vehicle.spec["name"])
		"lights":
			auto_lights = false
			visual.full_beam = false
			visual.set_lights(not visual.lights_on)
		"full_beam":
			auto_lights = auto_lights and visual.lights_on # switched on by hand, they stay on
			visual.set_full_beam(not (visual.full_beam and visual.lights_on))
		"indicator_left":
			_indicate(-1)
		"indicator_right":
			_indicate(1)
		"hazards":
			_indicate(2)
		"wipers":
			wiper_mode = wiper_mode + 1 if wiper_mode < 2 else -1
			hud.say("Wipers: " + ["automatic", "off", "slow", "fast"][wiper_mode + 1])
		"hud":
			hud.show_inputs = not hud.show_inputs
			hud.show_fps = hud.show_inputs


func _indicate(way: int) -> void:
	vehicle.indicator = 0 if vehicle.indicator == way else way
	_turned_in = false


func _sound(what: String) -> void:
	if audio != null and rig != null and rig.inside():
		audio.play_once(what)


var enclosed := 0.0 # 0 in the open, 1 inside a tunnel


## Indicators that cancel themselves, wipers that follow the rain, and what the centre screen shows.
func _cabin(dt: float) -> void:
	if visual != null and visual.driver != null:
		visual.driver.seen = _driver_seen()
		visual.driver.by_hand = driver.mode != "auto" and not driver.autodrive_on
	_look_for_screen(dt)
	var way := vehicle.indicator
	if driver.autodrive_on and nav != null and nav.has_route and way != 2:
		vehicle.indicator = nav.turn_way if absi(nav.turn_way) == 1 and nav.turn_dist < 70.0 else 0
	elif absi(way) == 1:
		if vehicle.in_steer * way > 0.22:
			_turned_in = true
		elif _turned_in and vehicle.in_steer * way < 0.05:
			_indicate(way)
	var wet := float(world.atmosphere.rain) * (1.0 - enclosed) if "atmosphere" in world and world.atmosphere != null else 0.0
	vehicle.wipers = wiper_mode if wiper_mode >= 0 else (2 if wet > 0.6 else (1 if wet > 0.04 else 0))
	_tell_wait -= dt
	if _tell_wait > 0.0:
		return
	_tell_wait = 0.25
	if world.has_method("space_at"):
		enclosed = world.space_at(vehicle.global_position)
		if audio != null:
			audio.set_space(enclosed)
	if visual.instruments == null:
		return
	var tell := visual.instruments
	tell.night = visual.lights_on
	if "atmosphere" in world and world.atmosphere != null:
		tell.info["clock"] = world.atmosphere.clock()
		tell.info["outside"] = roundi(world.atmosphere.temperature)
	if nav == null:
		return
	var fwd := -vehicle.global_transform.basis.z
	tell.info["heading"] = atan2(fwd.x, -fwd.z)
	tell.info["limit"] = nav.cursor.speed_limit() if nav.on_road and nav.cursor.valid() else 0.0
	tell.info["road"] = nav.dest_name if nav.has_route else (world.describe(vehicle.global_position) if world.has_method("describe") else "")
	tell.info["next"] = ("%s  %s" % [Activities.distance_text(nav.turn_dist), nav.turn]) if nav.has_route else ""
	tell.navigate(world, nav, acts)


## How much of the driver can be seen: all but the head from their own eyes, and nothing from
## the bonnet or the bumper unless the camera looks back.
func _driver_seen() -> DriverArms.Seen:
	if rig == null:
		return DriverArms.Seen.WHOLE
	if rig.inside():
		return DriverArms.Seen.OWN_EYES
	if (rig.mode == 2 or rig.mode == 4) and rig.camera.global_transform.basis.z.dot(vehicle.global_transform.basis.z) > 0.2:
		return DriverArms.Seen.NOTHING
	return DriverArms.Seen.WHOLE


## In the driver's seat the car's own sat-nav takes over from the one in the corner, if it can be seen from there.
## Looked at once, a moment after sitting down, so that turning the head changes nothing.
func _look_for_screen(dt: float) -> void:
	if rig == null or not rig.inside() or visual == null or visual.instruments == null:
		_seated = 0.0
		hud.nav_in_car = false
		return
	var before := _seated
	_seated += dt
	if before < 0.4 and _seated >= 0.4:
		hud.nav_in_car = visual.instruments.in_sight(get_viewport().get_camera_3d())


func _physics_process(dt: float) -> void:
	if vehicle == null:
		return
	if "wetness" in world:
		vehicle.wetness = world.wetness
		vehicle.snow_cover = world.snow_cover
	_cabin(dt)
	if not moving:
		world.update_focus(vehicle.global_position, vehicle.linear_velocity, dt)
	if "atmosphere" in world and world.atmosphere != null:
		Headlamps.adapt(world.atmosphere.daylight, enclosed, vehicle.snow_cover)
		ContactShadow.set_sun(world.atmosphere.light.light_energy / 3.4 * (1.0 - enclosed))
	if auto_lights and visual != null and "atmosphere" in world and world.atmosphere != null:
		var dark: bool = world.atmosphere.is_dark() or float(world.atmosphere.rain) > 0.35 or float(world.atmosphere.fog) > 0.45 or enclosed > 0.7
		if dark != visual.lights_on:
			visual.full_beam = false
			visual.set_lights(dark)
