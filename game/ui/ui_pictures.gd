class_name UiPictures
extends Node
## Pictures the menus use: photographs of each kind of country, taken in the game itself
## (tools/art/make_ui_pictures.sh), and side views of the vehicles, taken as they are needed
## so they always show the model and paint the player has.

## Kind of start -> picture and a line about it.
const PLACES := {
	-1: ["anywhere", "ANYWHERE", "Wherever the world number puts you."],
	0: ["hills", "HILLS", "Open green country and long, easy bends."],
	1: ["forest", "FOREST", "Tall trees close to the road. Light and shade."],
	2: ["mountains", "MOUNTAINS", "Climbs, drops and hairpins. Snow on the tops."],
	3: ["desert", "DESERT", "Heat, dust and a road you can see for miles."],
	4: ["coast", "COAST", "The sea on one side and the wind off it."],
	5: ["farmland", "FARMLAND", "Fields, barns and quiet lanes."],
	8: ["village", "A VILLAGE", "A few streets and a road out of each end."],
	6: ["town", "A TOWN", "Junctions, lights and parked cars."],
	7: ["city", "A CITY", "Blocks, traffic and a way out if you can find it."],
	9: ["circuit", "A RACE CIRCUIT", "Grandstands, kerbs and nobody coming the other way."],
	10: ["airfield", "AN AIRFIELD", "Most of a kilometre of runway. See what she will do."],
	11: ["quarry", "A QUARRY", "Loose stone, steep heaps and big machines."],
}

static var _loaded := {}
static var _pool: GradientTexture2D # the light on the floor
static var _small := {}
static var _coming: PackedStringArray = [] # being read on a thread
static var _side_views := {} # "id:look" -> Texture2D
static var _queue: Array = [] # [id, key], and true for a large one
static var _asked_at := 0 # when the last large one was asked for
static var _large := {} # "id:look" -> Texture2D, the last few
static var _worker: UiPictures

const LARGE_KEPT := 5
const SMALL_SIZE := Vector2i(560, 240)
const LARGE_SIZE := Vector2i(1600, 760)
const SETTLE := 160 # ms: so running along a list does not build every vehicle on the way
const FINE := 2 # taken this much larger and then made small, so that thin edges in the paint do not glitter

var _view: SubViewport
var _cam: Camera3D
var _film: Image # the picture just taken, while a thread makes it fine
var _print := -1 # that task
var _car: Vehicle
var _floor := MeshInstance3D.new() # the soft dark under a large one
var _now: Array = []
var _wait := 0
var _posing := false # a vehicle is being put in front of the camera


## The photograph for a kind of start, or null when it has not been taken.
static func place(start: int) -> Texture2D:
	return named(place_name(start))


static func place_name(start: int) -> String:
	return PLACES.get(start, PLACES[-1])[0]


static func exists(name: String) -> bool:
	return ResourceLoader.exists("res://assets/ui/places/%s.jpg" % name)


## Reading one takes 60 ms, so that is done on a thread. Until it is there this gives the small version, and
## afterwards everything in the group "vehicle_pictures" is drawn again: ask for it in _draw().
static func named(name: String) -> Texture2D:
	if _loaded.has(name):
		return _loaded[name]
	var path := "res://assets/ui/places/%s.jpg" % name
	if not ResourceLoader.exists(path):
		_loaded[name] = null
	elif not is_instance_valid(_worker):
		_loaded[name] = load(path)
	elif not name in _coming:
		_coming.append(name)
		ResourceLoader.load_threaded_request(path)
	return _loaded[name] if _loaded.has(name) else small(name)


## The same for a small box: 480 pixels wide. They are kept, being small.
static func small(name: String) -> Texture2D:
	if not _small.has(name):
		var path := "res://assets/ui/places/small/%s.jpg" % name
		_small[name] = load(path) if ResourceLoader.exists(path) else null
	return _small[name]


## No menu shows them any more.
static func let_go() -> void:
	_loaded.clear()


## Takes in what the threads have read.
func _collect() -> void:
	for i in range(_coming.size() - 1, -1, -1):
		var path := "res://assets/ui/places/%s.jpg" % _coming[i]
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			continue
		_loaded[_coming[i]] = ResourceLoader.load_threaded_get(path)
		_coming.remove_at(i)
		get_tree().call_group("vehicle_pictures", "queue_redraw")


## Draws a picture to fill a box, cutting off what does not fit. shift moves it sideways, -1 to 1.
static func cover(ci: CanvasItem, t: Texture2D, box: Rect2, tint: Color = Color.WHITE, zoom: float = 1.0, shift: float = 0.0) -> void:
	if t == null:
		ci.draw_rect(box, Color(0.08, 0.1, 0.12) * tint)
		return
	var s := t.get_size()
	var k := minf(s.x / box.size.x, s.y / box.size.y) / zoom
	var part := box.size * k
	var from := (s - part) * 0.5 + Vector2((s.x - part.x) * 0.5 * shift, 0.0)
	ci.draw_texture_rect_region(t, box, Rect2(from, part), tint)


## A side view of a vehicle in its present paint, or null while it is being taken.
static func vehicle(id: String) -> Texture2D:
	var key := "%s:%s" % [id, VehicleSpecs.paint_colour(id).to_html(false)]
	if _side_views.has(key):
		return _side_views[key]
	for q: Array in _queue:
		if q[1] == key:
			return _side_views.get(id)
	_queue.append([id, key])
	var path := "res://assets/vehicles/%s.glb" % id
	if ResourceLoader.exists(path):
		ResourceLoader.load_threaded_request(path)
	return _side_views.get(id) # the last one taken, in whatever paint


## The same vehicle large, from the front corner, for a page that is about it. Null while it is being taken; then
## everything in the group "vehicle_pictures" is drawn again. Only the last one asked for is waited for.
static func portrait(id: String) -> Texture2D:
	var key := "%s:%s" % [id, VehicleSpecs.paint_colour(id).to_html(false)]
	if _large.has(key):
		var t: Texture2D = _large[key]
		_large.erase(key) # the ones looked at last stay longest
		_large[key] = t
		return t
	if is_instance_valid(_worker) and (_worker._posing or _worker._wait > 0 or _worker._print >= 0) and _worker._now.size() > 2 and _worker._now[1] == key:
		return null
	if _queue.any(func(q: Array) -> bool: return q.size() > 2 and q[1] == key):
		return null
	_queue = _queue.filter(func(q: Array) -> bool: return q.size() < 3)
	_queue.push_front([id, key, true])
	_asked_at = Time.get_ticks_msec()
	var path := "res://assets/vehicles/%s.glb" % id
	if ResourceLoader.exists(path):
		ResourceLoader.load_threaded_request(path)
	return null


## Starts the photographer. Belongs under the menus; goes with them.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_worker = self
	_view = SubViewport.new()
	_view.size = SMALL_SIZE
	_view.transparent_bg = true
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_4X
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://game/ui/shaders/studio_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.sky = sky
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	_cam = Camera3D.new()
	_cam.environment = env
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_view.add_child(_cam)
	var plane := PlaneMesh.new()
	var dark := ShaderMaterial.new()
	dark.shader = load("res://game/ui/shaders/stage_shadow.gdshader")
	plane.material = dark
	_floor.mesh = plane
	_floor.visible = false
	_view.add_child(_floor)
	for a: Vector3 in [Vector3(-50, 60, 0), Vector3(-20, 130, 0)]:
		var l := DirectionalLight3D.new()
		l.rotation_degrees = a
		l.light_energy = 0.85
		_view.add_child(l)


func _process(_dt: float) -> void:
	_collect()
	if DisplayServer.get_name() == "headless":
		return
	if _wait > 0:
		_wait -= 1
		if _wait == 0:
			if not DisplayServer.window_can_draw():
				RenderingServer.force_draw(false) # a covered window draws nothing: this would be the last vehicle again
			_film = _view.get_texture().get_image()
			_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_view.size = Vector2i(2, 2) # gives its memory back
			_car.queue_free()
			_car = null
			if _film != null and not _film.is_empty():
				_print = WorkerThreadPool.add_task(_make_fine.bind(_film, _now.size() > 2), false, "vehicle picture")
		return
	if _print >= 0:
		if WorkerThreadPool.is_task_completed(_print):
			_hang_up()
		return
	if _posing or _queue.is_empty():
		return
	if _queue[0].size() > 2 and Time.get_ticks_msec() - _asked_at < SETTLE:
		return
	var id: String = _queue[0][0]
	var path := "res://assets/vehicles/%s.glb" % id
	if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return
	_now = _queue.pop_front()
	_posing = true
	# In pieces: a whole vehicle in one frame would hold up the menu.
	await Slices.run(self, [_bring.bind(id), _dress.bind(id), _aim], 1.0)
	_posing = false
	_wait = 5


func _exit_tree() -> void:
	if _print >= 0:
		WorkerThreadPool.wait_for_task_completion(_print)
		_print = -1


## Nothing is being photographed at the moment. The first vehicle takes long, so the opening screen waits for it.
static func resting() -> bool:
	return _worker == null or (_queue.is_empty() and not _worker._posing and _worker._wait == 0 and _worker._print < 0)


## Half the size, and a large one without the empty rim. On a thread.
static func _make_fine(img: Image, cut: bool) -> void:
	img.convert(Image.FORMAT_RGBA8)
	img.fix_alpha_edges() # what is clear has no colour, and would darken the outline
	img.shrink_x2()
	if cut:
		var full := img.get_used_rect()
		if full.has_area():
			img.copy_from(img.get_region(full))


func _hang_up() -> void:
	WorkerThreadPool.wait_for_task_completion(_print)
	_print = -1
	var t := ImageTexture.create_from_image(_film)
	_film = null
	if _now.size() > 2:
		_large[_now[1]] = t
		while _large.size() > LARGE_KEPT:
			_large.erase(_large.keys()[0])
	else:
		_side_views[_now[1]] = t
		_side_views[_now[0]] = t
	get_tree().call_group("vehicle_pictures", "queue_redraw")


func _bring(id: String) -> void:
	_car = Vehicle.new()
	_view.add_child(_car)
	_car.setup(id)
	_car.freeze = true
	_car.set_physics_process(false)
	_car.rest_pose()


func _dress(id: String) -> void:
	var look := VehicleVisual.new()
	_car.add_child(look)
	look.setup(_car, VehicleSpecs.paint_colour(id))


func _aim() -> void:
	if _now.size() > 2:
		_aim_large()
		return
	_view.size = SMALL_SIZE * FINE
	_view.msaa_3d = Viewport.MSAA_4X
	_floor.visible = false
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var h := float(_car.spec["height"])
	var l := float(_car.spec["length"])
	# Every vehicle at the same scale, so a truck looks like a truck; only the tallest is shrunk to fit.
	_cam.size = maxf(maxf(5.6 * 240.0 / 560.0, h * 1.12), l * 1.06 * 240.0 / 560.0)
	_cam.position = Vector3(12.0, _cam.size * 0.5 - 0.12, VehicleSpecs.body_middle(_car.spec))
	_cam.rotation_degrees = Vector3(0, 90, 0)
	_cam.far = 40.0
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS


## From the front corner, a little above the bonnet, as near as the whole vehicle allows.
func _aim_large() -> void:
	_view.size = LARGE_SIZE * FINE
	_view.msaa_3d = Viewport.MSAA_2X
	var half := Vector3(float(_car.spec["width"]) * 0.5 + 0.08, float(_car.spec["height"]) * 0.5, float(_car.spec["length"]) * 0.5)
	var middle := Vector3(0.0, half.y, VehicleSpecs.body_middle(_car.spec))
	var ground := _floor.mesh as PlaneMesh
	ground.size = Vector2(half.x + 0.9, half.z + 0.9) * 2.0
	var list := VehicleSpecs.axles(_car.spec)
	var z := Vector4.ZERO
	var track := 0.0
	for i in mini(list.size(), 4):
		z[i] = float(list[i]["z"])
		track += float(list[i]["track"]) / list.size()
	var twin := list.any(func(a: Dictionary) -> bool: return bool(a.get("dual", false)))
	var dark := ground.material as ShaderMaterial
	dark.set_shader_parameter("body", Vector4((half.x - 0.08) * 0.97, half.z * 0.97, float(_car.spec["clearance"]), float(_car.spec["height"])))
	dark.set_shader_parameter("tyre", Vector4(track * 0.5, float(_car.spec["wheel_width"]) * (0.8 if twin else 0.5), float(_car.spec["wheel_radius"]), mini(list.size(), 4)))
	dark.set_shader_parameter("axles", z)
	dark.set_shader_parameter("middle", middle.z)
	_floor.position = Vector3(0.0, 0.01, middle.z)
	_floor.visible = true
	_cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	_cam.fov = 20.0
	_cam.far = 120.0
	var way := Vector3(-0.78, 0.17, -0.62).normalized() # where the camera stands, seen from the vehicle
	var basis := Basis.looking_at(-way, Vector3.UP)
	var ty := tan(deg_to_rad(_cam.fov * 0.5)) * 0.9 # room for the shadow to end in
	var tx := ty * LARGE_SIZE.x / LARGE_SIZE.y
	var far := 0.0
	for i in 8:
		var corner := Vector3(half.x * (1.0 if i & 1 else -1.0), half.y * (1.0 if i & 2 else -1.0), half.z * (1.0 if i & 4 else -1.0))
		var p := corner * basis # as the camera sees it
		far = maxf(far, maxf(absf(p.x) / tx, absf(p.y) / ty) + p.z)
	_cam.transform = Transform3D(basis, middle + way * far)
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS


## A large picture on a page: the vehicle stands in a faint pool of light, or its shadow would not be seen on the dark.
static func draw_standing(on: CanvasItem, t: Texture2D, box: Rect2, shown: float) -> void:
	if _pool == null:
		var fall := Gradient.new()
		fall.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
		fall.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		fall.colors = PackedColorArray([Color(1.0, 0.95, 0.86, 0.34), Color(1.0, 0.95, 0.86, 0.17), Color(1.0, 0.95, 0.86, 0.0)])
		_pool = GradientTexture2D.new()
		_pool.width = 256
		_pool.height = 256
		_pool.gradient = fall
		_pool.fill = GradientTexture2D.FILL_RADIAL
		_pool.fill_from = Vector2(0.5, 0.5)
		_pool.fill_to = Vector2(1.0, 0.5)
	var wide := Vector2(box.size.x * 1.24, box.size.y * 0.66)
	on.draw_texture_rect(_pool, Rect2(Vector2(box.get_center().x, box.end.y - box.size.y * 0.21) - wide * 0.5, wide), false, Color(1, 1, 1, shown))
	on.draw_texture_rect(t, box, false, Color(1, 1, 1, shown))
