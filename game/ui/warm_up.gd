class_name WarmUp
extends Control
## The first start on a computer has to translate every shader for its graphics chip, which
## can take a minute or two. This does it one shader at a time, out of sight, so
## the window shows how far it has got instead of standing still. The results are kept by the
## system: on later starts each step takes next to no time and nothing of this is seen.

signal finished

const DRAWN := 1.4 # seconds in which the name draws itself
const STUDIO := 24 # steps in which the garage's studio is prepared
const FIRST := 8.0 # seconds the shaders take at least when nothing of them is kept from an earlier start
const SLOW := 3.6 # seconds after which it is worth explaining

## Only the dark picture with the name and the line: for when a drive is put away.
var only_cover := false
## The menu draws the name itself from here on.
var name_taken := false:
	set(on):
		name_taken = on
		_logo.visible = not on
var saying := "" # a line of words while something out of the ordinary is done
var progress := -1.0 # of what comes after the shaders
var _shown := 0.0

var _logo := LogoDraw.new()
var _line := UiHorizon.new()
var _view := SubViewport.new()
var _camera := Camera3D.new()
var _thing := MeshInstance3D.new()
var _cover := ColorRect.new()
var _dust := GPUParticles3D.new()
var _steps: Array[Callable] = []
var _began := 0
var _done := 0
var _count := 0
var _seen := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 60
	add_child(_logo)
	if only_cover:
		_logo.t = 0.0 # it draws itself; when the game starts it is whole, as in the picture before
	_line.spread = 1.6
	add_child(_line)
	_began = Time.get_ticks_msec()
	Stages.mark("dark picture")
	if only_cover:
		return
	_build_view()
	_run.call_deferred()


## The name has drawn itself, so the menu can take it over without a jump.
func name_whole() -> bool:
	return _logo.t >= 1.0


## Where the name stands in the middle of a dark screen: the same in the picture shown while the game starts
## (tools/art/make_logo.py, splash), here, and in the menu before it slides to the side.
static func logo_box(screen: Vector2) -> Rect2:
	var u := minf(screen.x / 1600.0, screen.y / 900.0)
	var s := UiKit.logo_size(Vector2(720.0, 200.0) * u)
	return Rect2(Vector2(screen.x * 0.5, screen.y * 400.0 / 900.0) - s * 0.5, s)


## A tiny scene lit as the game is: a sun with shadows, a lamp, and one thing in it at a time.
func _build_view() -> void:
	_view.size = Vector2i(96, 64)
	_view.own_world_3d = true
	_view.msaa_3d = get_viewport().msaa_3d
	_view.screen_space_aa = get_viewport().screen_space_aa
	_view.scaling_3d_mode = get_viewport().scaling_3d_mode
	_view.scaling_3d_scale = get_viewport().scaling_3d_scale
	_view.use_taa = get_viewport().use_taa
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_view)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.fog_enabled = true
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	# Effects that need more from every shader have to be on from the beginning. Reflections
	# only come with rain, and must not stop the car for a minute when the first drops fall.
	var level := GraphicsControl.level()
	env.ssao_enabled = level >= 1
	env.glow_enabled = true
	env.adjustment_enabled = true
	env.ssr_enabled = level >= 2
	env.ssil_enabled = level >= 3
	env.volumetric_fog_enabled = level >= 3
	var we := WorldEnvironment.new()
	we.environment = env
	_view.add_child(we)
	_camera.position = Vector3(0.0, 0.0, 3.0)
	_view.add_child(_camera)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40.0, 30.0, 0.0)
	sun.shadow_enabled = true
	_view.add_child(sun)
	var lamp := SpotLight3D.new()
	lamp.position = Vector3(0.0, 0.0, 3.0)
	lamp.shadow_enabled = true
	_view.add_child(lamp)
	_thing.mesh = BoxMesh.new()
	_view.add_child(_thing)
	_cover.size = Vector2(96, 64)
	_cover.visible = false
	_view.add_child(_cover)
	_dust.amount = 4
	_dust.draw_pass_1 = QuadMesh.new()
	_view.add_child(_dust)
	_steps.append(SpeedBlur.shared)
	for kind: Dictionary in MaterialKinds.read():
		_steps.append(func() -> void:
			var m := MaterialKinds.make(kind)
			if m is ParticleProcessMaterial:
				_dust.process_material = m
			else:
				_thing.material_override = m)
	# Houses that are fading in or out have shaders of their own. Without this the first house beside a country road, or
	# the first chapel, held the picture still.
	for part: String in ["solid", "cut", "glass"]:
		_steps.append(func() -> void:
			KitLook.ready_up()
			_thing.material_override = KitLook.of(part, true))
	for dir: String in ["res://game/shaders/", "res://game/track/"]:
		for file: String in ResourceLoader.list_directory(dir):
			if file.ends_with(".gdshader"):
				_steps.append(_show.bind(dir + file))


func _show(path: String) -> void:
	var shader: Shader = load(path)
	if shader == null:
		return
	var m := ShaderMaterial.new()
	m.shader = shader
	_cover.visible = shader.get_mode() == Shader.MODE_CANVAS_ITEM
	match shader.get_mode():
		Shader.MODE_SPATIAL:
			_thing.material_override = m
		Shader.MODE_CANVAS_ITEM:
			_cover.material = m
		Shader.MODE_SKY:
			var sky := Sky.new()
			sky.sky_material = m
			var we: WorldEnvironment = _view.find_children("*", "WorldEnvironment", true, false)[0]
			we.environment.sky = sky
			we.environment.background_mode = Environment.BG_SKY


func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_count = _steps.size() + STUDIO
	for step: Callable in _steps:
		var from := Time.get_ticks_msec()
		step.call()
		await get_tree().process_frame
		await get_tree().process_frame
		_done += 1
		if Args.has("warm-log"):
			print("warm %2d of %d: %5d ms" % [_done, _count, Time.get_ticks_msec() - from])
		if not _seen and Time.get_ticks_msec() - _began > SLOW * 1000.0:
			_seen = true
	await _prepare_studio()
	if Args.has("warm-log"):
		print("warm up took %d ms, from %d ms after the start" % [Time.get_ticks_msec() - _began, _began])
	_steps.clear()
	_dust.process_material = null
	_thing.material_override = null
	_cover.material = null
	await get_tree().process_frame
	_view.queue_free()
	finished.emit()


## The garage has a sky, a floor, lamps and a vehicle of its own. All of it at once, when the garage is opened for the
## first time, would hold the picture still: so it is put up here, out of sight, and shown a few pieces at a time.
func _prepare_studio() -> void:
	var from := Time.get_ticks_msec()
	var view := SubViewport.new()
	view.size = _view.size
	view.own_world_3d = true
	view.msaa_3d = _view.msaa_3d
	view.screen_space_aa = _view.screen_space_aa
	view.scaling_3d_mode = _view.scaling_3d_mode
	view.scaling_3d_scale = _view.scaling_3d_scale
	view.use_taa = _view.use_taa
	view.use_debanding = get_viewport().use_debanding
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	var room := Showroom.new()
	view.add_child(room)
	room.frame("garage", true)
	var things := room.find_children("*", "GeometryInstance3D", true, false).filter(func(g: Node) -> bool: return (g as GeometryInstance3D).visible)
	for g: GeometryInstance3D in things:
		g.visible = false
	for i in STUDIO:
		var began := Time.get_ticks_msec()
		for k in range(things.size() * i / STUDIO, things.size() * (i + 1) / STUDIO):
			if is_instance_valid(things[k]):
				(things[k] as GeometryInstance3D).visible = true
		await get_tree().process_frame
		await get_tree().process_frame
		_done += 1
		if Args.has("warm-log") and Time.get_ticks_msec() - began > 50:
			print("warm %2d of %d: %5d ms, the studio" % [_done, _count, Time.get_ticks_msec() - began])
	# On the first start every vehicle is shown once, and its picture taken: their shapes are made up differently, and
	# each new make-up holds the picture still for a moment.
	var id := String(Settings.base("drive/vehicle"))
	var ids: Array = [id]
	if Time.get_ticks_msec() - _began > FIRST * 1000.0:
		ids = VehicleSpecs.ORDER.duplicate()
		_count += ids.size() * 2
		for each: String in ids:
			room.show_vehicle(each)
			await get_tree().process_frame
			await get_tree().process_frame
			_done += 1
	view.queue_free()
	var pictures := UiPictures.new()
	add_child(pictures)
	for each: String in ids:
		UiPictures.vehicle(each)
		await _pictures_taken()
		_done += int(ids.size() > 1)
	UiPictures.portrait(id)
	await _pictures_taken()
	pictures.queue_free()
	if Args.has("warm-log"):
		print("the studio was prepared in %d ms" % (Time.get_ticks_msec() - from))


func _pictures_taken() -> void:
	var asked := Time.get_ticks_msec()
	while not UiPictures.resting() and Time.get_ticks_msec() - asked < 10000:
		await get_tree().process_frame


## Clears away, showing what is behind.
func vanish(seconds: float = 0.5) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := create_tween()
	t.tween_property(self, "modulate:a", 0.0, seconds).set_trans(Tween.TRANS_SINE)
	t.tween_callback(queue_free)


func _process(dt: float) -> void:
	var box := logo_box(size)
	_logo.size = box.size
	_logo.position = box.position
	_logo.visible = not name_taken
	if only_cover and _logo.t < 1.0:
		_logo.t = ease(minf((Time.get_ticks_msec() - _began) / 1000.0 / DRAWN, 1.0), 0.6)
	var wide := size.x # right across, as on the loading screen
	_line.position = Vector2(0.0, size.y * 0.64 - 20.0)
	_line.size = Vector2(wide, 40.0)
	# The shaders are the first part of the way, whatever is made afterwards the rest.
	var warm := float(_done) / maxf(_count, 1.0)
	var want := warm * 0.8 if progress < 0.0 else lerpf(0.8, 1.0, progress)
	_shown = maxf(_shown, lerpf(_shown, want, 1.0 - exp(-minf(dt, 0.05) * 5.0)))
	_line.go(wide * lerpf(0.02, 0.98, _shown), true)
	queue_redraw()


## From the first picture on it says what is going on, how far it is, and something moves.
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.022, 0.027, 0.035))
	var y := size.y * 0.64 + 46.0
	var say := saying
	if say == "":
		say = "Starting the engine" if _count == 0 else ("Getting the graphics ready, %d of %d" % [mini(_done + 1, _count), _count] if progress < 0.0 else "Nearly there")
	UiKit.write_mid(self, "strong", 0.0, y, say, UiKit.fs(20), UiKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER, size.x)
	if _seen and progress < 0.0 and not only_cover:
		UiKit.write_mid(self, "body", 0.0, y + UiKit.px(30.0), "The first start on a computer can take a couple of minutes. Later ones take seconds.", UiKit.fs(16), UiKit.DIM, HORIZONTAL_ALIGNMENT_CENTER, size.x)
	UiKit.write_mid(self, "strong", 0.0, size.y - UiKit.px(46.0), UiKit.MAKER, UiKit.fs(16), UiKit.DIM, HORIZONTAL_ALIGNMENT_CENTER, size.x)
	# Three dots that take turns, for as long as it lasts.
	var t := (Time.get_ticks_msec() - _began) / 1000.0
	for i in 3:
		var glow := pow(maxf(sin(t * 4.2 - i * 0.8), 0.0), 2.0)
		draw_circle(Vector2(size.x * 0.5 + (i - 1) * 18.0, y + UiKit.px(66.0)), 3.6 + glow * 1.6, Color(UiKit.ACCENT, 0.25 + 0.75 * glow))
