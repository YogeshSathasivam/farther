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
	if world.has_method("surface_at"):
		vehicle.surface_lookup = world.surface_at
	if world.has_method("puddle_at"):
		vehicle.puddle_lookup = world.puddle_at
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
		"hud":
			hud.show_inputs = not hud.show_inputs
			hud.show_fps = hud.show_inputs


func _physics_process(dt: float) -> void:
	if vehicle == null:
		return
	if "wetness" in world:
		vehicle.wetness = world.wetness
		vehicle.snow_cover = world.snow_cover
	world.update_focus(vehicle.global_position, vehicle.linear_velocity, dt)
	if auto_lights and visual != null and "atmosphere" in world and world.atmosphere != null:
		var dark: bool = world.atmosphere.is_dark() or float(world.atmosphere.rain) > 0.35 or float(world.atmosphere.fog) > 0.45
		if dark != visual.lights_on:
			visual.set_lights(dark)
