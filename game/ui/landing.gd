class_name Landing
extends Control
## Behind the title and the main menu: the player's own vehicle on the road at sunrise, in the
## game's real world, filmed by slow cameras that fade into one another. It has its own view, so it can be
## stopped while another screen is on top and put away without touching the rest.

signal is_ready

const FADE := 1.3 # seconds from one shot to the next
const SUN_HEIGHT := 0.115 # how high the sun stands: a hand above the horizon
## Kinds of country that look their best at sunrise.
const STARTS := [0, 2, 4, 5]

var graphics: GraphicsControl # measures the computer on this scene, the first time
var measuring := false
var ready_to_show := false
var share := 0.0 # of the preparing
var world: World
var vehicle: Vehicle
var visual: VehicleVisual
var camera := Camera3D.new()
var shot: FilmShots.Shot
var where := Vector2(0.67, 0.56) # where on the screen the car is wanted
var shots_shown := 0

var _view := SubViewport.new()
var _live := TextureRect.new()
var _still_view := SubViewport.new() # the last picture of the shot before
var _still := TextureRect.new()
var _drive: Autodrive
var _film: FilmShots
var _time := 0.0
var _where := Vector2(0.67, 0.56)
var _best: FilmShots.Shot
var _cutting := false
var _fade := 0.0
var _heading := Vector3.FORWARD
var _blocked := 0.0
var _lens := CameraAttributesPractical.new()
var _focus := 10.0
var _tyres: AudioStreamPlayer3D
var _engine: AudioStreamPlayer3D
var _birds: AudioStreamPlayer
var _loud := 0.0
var _running := true
var _way: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.own_world_3d = true
	_view.handle_input_locally = false
	_view.gui_disable_input = true
	_view.audio_listener_enable_3d = true
	_view.positional_shadow_atlas_size = 2048
	add_child(_view)
	_still_view.disable_3d = true
	_still_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_still_view)
	var copy := TextureRect.new()
	copy.texture = _view.get_texture()
	copy.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_still_view.add_child(copy)
	for item: Array in [[_live, _view], [_still, _still_view]]:
		var r: TextureRect = item[0]
		r.texture = (item[1] as SubViewport).get_texture()
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(r)
	_still.modulate.a = 0.0
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.near = 0.15
	camera.far = 24000.0
	_view.add_child(camera)
	camera.make_current()
	get_window().size_changed.connect(match_window)
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("graphics/"):
			match_window.call_deferred())
	match_window()
	_prepare()


## Takes the size and the scaling of the window's own picture.
func match_window() -> void:
	if not is_inside_tree():
		return
	var root := get_window()
	var full := Vector2i(root.size)
	_view.size = full
	_still_view.size = full
	_view.scaling_3d_mode = root.scaling_3d_mode
	_view.scaling_3d_scale = root.scaling_3d_scale
	_view.use_taa = root.use_taa
	_view.screen_space_aa = root.screen_space_aa
	_view.use_debanding = root.use_debanding
	_view.fsr_sharpness = root.fsr_sharpness
	_view.texture_mipmap_bias = root.texture_mipmap_bias
	_view.mesh_lod_threshold = 2.0 if GraphicsControl.level() == 0 else 1.0


func view_rid() -> RID:
	return _view.get_viewport_rid()


## Builds the country and sets the car off, all out of sight, in pieces small enough not to hold up the picture.
func _prepare() -> void:
	var tree := get_tree()
	while not Stock.ready():
		share = Stock.share * 0.35
		await tree.process_frame
		if not is_inside_tree():
			return
	var start: int = int(Args.number("landing", STARTS[randi() % STARTS.size()]))
	world = World.new()
	world.name = "World"
	world.options = {"in_slices": true, "own_place": true, "start": start, "time": _sunrise(), "time_speed": 0.0, "weather": "fair", "season": "summer", "without": ["traffic"]}
	_view.add_child(world)
	await Slices.run(self, world.build_steps())
	if not is_inside_tree():
		return
	share = 0.45
	var spot: Dictionary = await Slices.on_thread(tree, _find_road)
	if not is_inside_tree():
		return
	var at: Transform3D = await world.arrive(spot)
	if not is_inside_tree():
		return
	share = 0.55
	_put_car(String(Settings.base("drive/vehicle")), at)
	world.shifted.append(_on_shift)
	await tree.process_frame
	vehicle.linear_velocity = -at.basis.z * 14.0
	var quiet := 0
	var began := Time.get_ticks_msec()
	while quiet < 20 and Time.get_ticks_msec() - began < 25000:
		await tree.process_frame
		if not is_inside_tree():
			return
		var done := 0.0
		var report := world.ready_report()
		for part: float in report.values():
			done += part
		share = maxf(share, 0.55 + 0.4 * done / maxf(report.size(), 1.0))
		quiet = quiet + 1 if world.is_ready() else 0
	if graphics != null and graphics.unmeasured():
		measuring = true
		shot = FilmShots.Shot.new()
		shot.rides = true
		shot.from = Vector3(2.0, 3.0, 11.0)
		shot.to = shot.from
		shot.seconds = 60.0
		await graphics.measure(view_rid())
		# The level decides what grows where, so the country is finished once more.
		began = Time.get_ticks_msec()
		quiet = 0
		while quiet < 30 and Time.get_ticks_msec() - began < 15000:
			await tree.process_frame
			if not is_inside_tree():
				return
			quiet = quiet + 1 if world.is_ready() else 0
		shot = null
		measuring = false
		began = Time.get_ticks_msec()
	# The first shot, from the road that is there now; a few tries are made in every frame.
	while _best == null or _best.score < 0.9:
		_consider(4)
		await tree.process_frame
		if not is_inside_tree():
			return
		if Time.get_ticks_msec() - began > 28000 or (_best != null and Time.get_ticks_msec() - began > 9000):
			break
	_cut()
	# Even frames before anybody looks.
	for i in 24:
		await tree.process_frame
	if not is_inside_tree():
		return
	share = 1.0
	ready_to_show = true
	if Args.has("warm-log"):
		print("landing ready %.1f s after the start, country %d" % [Time.get_ticks_msec() / 1000.0, start])
	is_ready.emit()


## The morning hour at which the sun has come up to SUN_HEIGHT.
static func _sunrise() -> float:
	var tilt := float(Atmosphere.SEASONS["summer"]["declination"])
	for i in 200:
		var h := 3.0 + i * 0.03
		if Atmosphere.sun_direction(h, tilt).y >= SUN_HEIGHT:
			return h
	return 6.0


## A stretch of proper road to begin on: not a gravel track. Runs on a thread.
func _find_road() -> Dictionary:
	var spot := {}
	for i in 6:
		world.options["x"] = i * 5200.0
		world.options["z"] = i * -3100.0
		spot = world.find_spot("spawn")
		var road := world.gen.nearest_road(spot["x"], spot["z"], 40.0)
		if road.get("found", false) and int(road.get("cls", 0)) != 2:
			break
	return spot


## Lamps that glow but throw no beam: in this light a beam would only be a white patch on the road.
func _lamps_on() -> void:
	visual.set_lights(true)
	for l in visual.headlights:
		l.visible = false


func _put_car(id: String, at: Transform3D) -> void:
	vehicle = Vehicle.new()
	vehicle.name = "FilmCar"
	_view.add_child(vehicle)
	vehicle.setup(id)
	visual = VehicleVisual.new()
	vehicle.add_child(visual)
	visual.setup(vehicle, VehicleSpecs.paint_colour(id))
	vehicle.surface_lookup = world.surface_at
	vehicle.ground_lookup = world.ground_at
	vehicle.apply_settings(1.0, 1.0, 1.0, true, true, false)
	vehicle.sim.set_drive_mode(1)
	vehicle.place(at)
	world.set_player(vehicle, null)
	_drive = Autodrive.new(world)
	_drive.style = 0.72
	_film = FilmShots.new(world, vehicle, _drive.cursor)
	_heading = -at.basis.z
	_lamps_on()
	_lens.auto_exposure_enabled = false
	if world.atmosphere != null:
		_lens = world.atmosphere.attributes.duplicate()
	camera.attributes = _lens
	for item: Array in [["traffic_tyres", 8.0], ["traffic_petrol", 5.0]]:
		var p := AudioStreamPlayer3D.new()
		p.bus = "Traffic" if AudioServer.get_bus_index("Traffic") >= 0 else "Master"
		p.unit_size = item[1]
		p.max_distance = 220.0
		p.volume_db = -80.0
		p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		vehicle.add_child(p)
		if _tyres == null:
			_tyres = p
		else:
			_engine = p
	_birds = AudioStreamPlayer.new()
	_birds.bus = "Ambient" if AudioServer.get_bus_index("Ambient") >= 0 else "Master"
	_birds.volume_db = -80.0
	add_child(_birds)


## The player has been to the garage: the same place and pace, in whatever they chose there.
func dress_again() -> void:
	var id := String(Settings.base("drive/vehicle"))
	if vehicle == null:
		return
	if vehicle.spec_id == id:
		visual.apply_options()
		_lamps_on()
		return
	var at := vehicle.global_transform
	var pace := vehicle.linear_velocity
	for p: Node in [_tyres, _engine]:
		p.queue_free()
	_birds.queue_free()
	_tyres = null
	_engine = null
	vehicle.queue_free()
	var cursor := _drive.cursor
	_put_car(id, at)
	_drive.cursor.key = cursor.key
	vehicle.linear_velocity = pace
	_best = null
	_cut()


func _on_shift(delta: Vector3) -> void:
	camera.global_position += delta
	for s: FilmShots.Shot in [shot, _best]:
		if s != null and not s.rides:
			s.from += delta
			s.to += delta


## Stops and starts the whole scene; while stopped it costs nothing.
func set_running(on: bool) -> void:
	if on == _running:
		return
	_running = on
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_view.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	visible = on


func _physics_process(dt: float) -> void:
	if vehicle == null or not _running or _drive == null:
		return
	var cmd := _drive.drive(vehicle, dt)
	vehicle.in_steer = move_toward(vehicle.in_steer, float(cmd["steer"]), dt * 2.5)
	vehicle.in_throttle = cmd["throttle"]
	vehicle.in_brake = cmd["brake"]
	vehicle.in_clutch = 0.0
	vehicle.in_handbrake = 0.0
	vehicle.wetness = world.wetness
	vehicle.snow_cover = world.snow_cover
	world.update_focus(vehicle.global_position, vehicle.linear_velocity, dt)


func _process(dt: float) -> void:
	_sound(dt)
	if vehicle == null or shot == null or not _running:
		return
	dt = minf(dt, 0.05)
	_time += dt
	_where = _where.lerp(where, 1.0 - exp(-dt * 2.2))
	if _fade > 0.0:
		_fade = maxf(0.0, _fade - dt / FADE)
		_still.modulate.a = smoothstep(0.0, 1.0, _fade)
		_still.visible = _fade > 0.0
	var left := shot.seconds - _time
	if left < 3.0 and not _cutting:
		_consider(1)
	if (left <= 0.0 or _blocked > 0.7) and not _cutting:
		_change()
	_film_it(dt)


## Tries a few more ideas for the next shot and keeps the best.
func _consider(tries: int) -> void:
	if _way.is_empty() or Engine.get_process_frames() % 20 == 0 or not ready_to_show:
		_way = _film.path(10.0)
	for i in tries:
		var s := _film.draft(_film.pick_kind(shot.kind if shot != null else ""), _way)
		if Args.has("film"):
			s = _film.draft(Args.text("film"), _way)
		if _film.judge(s, _way) > 0.0 and (_best == null or s.score > _best.score):
			_best = s


## Keeps the last picture, then goes to the next shot while that picture fades.
func _change() -> void:
	_cutting = true
	_still_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_fade = 1.0
	_still.modulate.a = 1.0
	_still.visible = true
	_cut()
	_cutting = false


func _cut() -> void:
	# The ideas were for a car a little further back; make sure the one chosen still holds.
	var way := _film.path(10.0)
	if _best != null and (way.is_empty() or _film.judge(_best, way) <= 0.0):
		_best = null
	for i in 10:
		if _best != null:
			break
		var s := _film.draft(_film.pick_kind(shot.kind if shot != null else ""), way)
		if _film.judge(s, way) > 0.0:
			_best = s
	shot = _best if _best != null else _film.fallback(way)
	_best = null
	_way = []
	_time = 0.0
	_blocked = 0.0
	shots_shown += 1
	_heading = _level(-vehicle.global_transform.basis.z)
	if Args.has("warm-log"):
		print("shot %d: %s, score %.2f, raised %.1f m, %.0f km/h" % [shots_shown, shot.kind, shot.score, shot.lift, vehicle.speed_kmh()])
	_film_it(0.0)


static func _level(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length() > 0.01 else Vector3.FORWARD


func _film_it(dt: float) -> void:
	var xf := vehicle.get_global_transform_interpolated()
	# The camera car follows the road, not every twitch of the wheel.
	_heading = _level(_heading.lerp(_level(-xf.basis.z), 1.0 - exp(-dt * 2.4)))
	var u := clampf(_time / shot.seconds, 0.0, 1.15)
	var at := FilmShots.place(shot, u, xf.origin, _heading)
	at.y = maxf(at.y, world.ground_at(at) + 0.35)
	var car := xf.origin + Vector3.UP * float(vehicle.spec["height"]) * 0.5
	var fov := FilmShots.lens(shot, u, at.distance_to(car), float(vehicle.spec["length"]))
	var dir := (car - at).normalized()
	# Turned a little away, so that the car stands where the menu leaves room for it.
	var tall := tan(deg_to_rad(fov) * 0.5)
	var wide := tall * size.x / maxf(size.y, 1.0)
	var look := Basis.looking_at(dir, Vector3.UP)
	look = look * Basis(Vector3.UP, atan((_where.x - 0.5) * 2.0 * wide)) * Basis(Vector3.RIGHT, atan((_where.y - 0.5) * 2.0 * tall))
	var level := -look.z
	camera.global_transform = Transform3D(Basis.looking_at(level, Vector3.UP), at)
	camera.fov = fov
	_focus = at.distance_to(car)
	var soft := GraphicsControl.level() >= 1 and shot.blur > 0.0
	_lens.dof_blur_far_enabled = soft
	_lens.dof_blur_far_distance = _focus + float(vehicle.spec["length"]) * 1.2
	_lens.dof_blur_far_transition = maxf(_focus * 2.2, 18.0)
	_lens.dof_blur_near_enabled = soft and shot.near_blur
	_lens.dof_blur_near_distance = maxf(_focus * 0.62, 1.0)
	_lens.dof_blur_near_transition = maxf(_focus * 0.35, 1.0)
	_lens.dof_blur_amount = shot.blur
	# Something in the way after all: go on to the next shot.
	var q := PhysicsRayQueryParameters3D.create(at, car, 1)
	q.exclude = [vehicle.get_rid()]
	_blocked = _blocked + dt if not vehicle.get_world_3d().direct_space_state.intersect_ray(q).is_empty() else 0.0


func _sound(dt: float) -> void:
	if _tyres == null:
		return
	var on := _running and ready_to_show and is_visible_in_tree()
	_loud = move_toward(_loud, 1.0 if on else 0.0, dt * 0.6)
	for item: Array in [[_tyres, "traffic_tyres", 0.55], [_engine, "traffic_diesel" if vehicle.mass > 3500.0 else "traffic_petrol", 0.0 if vehicle.spec.get("electric", false) else 0.4]]:
		var p: AudioStreamPlayer3D = item[0]
		if p.stream == null:
			p.stream = SoundBank.find(item[1])
		if p.stream == null:
			continue
		var pace := clampf(absf(vehicle.speed) / 22.0, 0.0, 1.4)
		p.volume_db = linear_to_db(maxf(_loud * float(item[2]) * pace, 0.0001))
		p.pitch_scale = 0.75 + 0.35 * pace
		if not p.playing and _loud > 0.01:
			p.play(randf() * p.stream.get_length() * 0.9)
	if _birds.stream == null:
		_birds.stream = SoundBank.find("birds")
	elif not _birds.playing and _loud > 0.01:
		_birds.play()
	_birds.volume_db = linear_to_db(maxf(_loud * 0.16, 0.0001))


## Lets go of the country a little at a time.
func put_away() -> void:
	_running = false
	set_process(false)
	set_physics_process(false)
	_drive = null
	_film = null
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if world != null and is_instance_valid(world):
		await Slices.clear(world)
	queue_free()
