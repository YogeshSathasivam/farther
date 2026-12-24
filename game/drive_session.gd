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
var _tell_wait := 0.0


func start(opts: Dictionary) -> void:
	options = opts
	var kind: String = opts.get("scene", "world")
	if kind == "track" or not ResourceLoader.exists("res://game/world/world.gd"):
		world = TestTrack.new()
	else:
		world = load("res://game/world/world.gd").new()
		world.options = opts
	world.name = "World"
	add_child(world)

	driver = PlayerDriver.new()
	driver.name = "Driver"
	add_child(driver)
	rig = CameraRig.new()
	rig.name = "CameraRig"
	add_child(rig)
	var layer := CanvasLayer.new()
	layer.name = "HudLayer"
	add_child(layer)
	hud = Hud.new()
	layer.add_child(hud)
	if DisplayServer.get_name() != "headless":
		audio = DriveAudio.new()
		audio.name = "Audio"
		audio.session = self
		add_child(audio)
	hud.world = world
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
		acts.message.connect(hud.say)
		acts.chime.connect(func() -> void:
			if audio != null:
				audio.play_once("chime", 0.5, 1.0, "Ambient"))
		hud.nav = nav
		hud.acts = acts
	effects = VehicleEffects.new()
	effects.name = "Effects"
	effects.world = world
	add_child(effects)
	if "shifted" in world:
		world.shifted.append(effects.shift)
	driver.message.connect(hud.say)
	driver.recover_point = world.recover
	Controls.action.connect(_on_action)
	Controls.level_changed.connect(func(_l: int) -> void: hud.say("Controls: " + Controls.level_name()))
	spawn_vehicle(opts.get("vehicle", Settings.v("drive/vehicle")), world.get_spawn())


func spawn_vehicle(id: String, xf: Transform3D) -> void:
	var carry_speed := Vector3.ZERO
	if vehicle != null:
		vehicle.queue_free()
	vehicle = Vehicle.new()
	vehicle.name = "PlayerVehicle"
	add_child(vehicle)
	vehicle.setup(id)
	visual = VehicleVisual.new()
	visual.is_player = true
	vehicle.add_child(visual)
	visual.setup(vehicle, VehicleSpecs.paint_colour(id))
	visual.blinked.connect(func(on: bool) -> void: _sound("tick" if on else "tock"))
	visual.wiped.connect(func() -> void: _sound("wiper"))
	if world.has_method("surface_at"):
		vehicle.surface_lookup = world.surface_at
	if world.has_method("puddle_at"):
		vehicle.puddle_lookup = world.puddle_at
	if world.has_method("ground_at"):
		vehicle.ground_lookup = world.ground_at
	vehicle.place(xf)
	vehicle.linear_velocity = carry_speed
	Settings.set_vehicle(id)
	driver.attach(vehicle)
	rig.attach(vehicle)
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
	Settings.put_base("drive/vehicle", id)


func _on_action(name: String) -> void:
	match name:
		"next_vehicle":
			var i := VehicleSpecs.ORDER.find(vehicle.spec_id)
			var next: String = VehicleSpecs.ORDER[(i + 1) % VehicleSpecs.ORDER.size()]
			var xf := vehicle.global_transform
			xf.origin += Vector3.UP * 0.6
			spawn_vehicle(next, world.recover(xf))
			hud.say(vehicle.spec["name"])
		"lights":
			auto_lights = false
			visual.set_lights(not visual.lights_on)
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
		visual.driver.visible = rig == null or not rig.inside()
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
	tell.info["roads"] = _roads_near(230.0)


## The roads around the car, seen from above with the car pointing up, in metres.
func _roads_near(reach: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var xf := vehicle.global_transform
	var fwd := Vector2(-xf.basis.z.x, -xf.basis.z.z).normalized()
	var right := Vector2(-fwd.y, fwd.x)
	var here := Vector2(xf.origin.x + world.origin_x, xf.origin.z + world.origin_z)
	for key: Vector3i in world.roads.roads:
		var pts: PackedFloat64Array = world.roads.roads[key]["data"]["points"]
		var line := PackedVector2Array()
		for i in range(0, int(world.roads.roads[key]["n"]), 3):
			var rel := Vector2(pts[i * 2] - here.x, pts[i * 2 + 1] - here.y)
			if rel.length_squared() < reach * reach:
				line.append(Vector2(rel.dot(right), -rel.dot(fwd)))
			elif line.size() > 1:
				out.append(line)
				line = PackedVector2Array()
			else:
				line.clear()
		if line.size() > 1:
			out.append(line)
	return out


func _physics_process(dt: float) -> void:
	if vehicle == null:
		return
	if "wetness" in world:
		vehicle.wetness = world.wetness
		vehicle.snow_cover = world.snow_cover
	_cabin(dt)
	world.update_focus(vehicle.global_position, vehicle.linear_velocity, dt)
	if auto_lights and visual != null and "atmosphere" in world and world.atmosphere != null:
		var dark: bool = world.atmosphere.is_dark() or float(world.atmosphere.rain) > 0.35 or float(world.atmosphere.fog) > 0.45 or enclosed > 0.7
		if dark != visual.lights_on:
			visual.set_lights(dark)
