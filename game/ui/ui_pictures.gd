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
static var _small := {}
static var _coming: PackedStringArray = [] # being read on a thread
static var _side_views := {} # "id:look" -> Texture2D
static var _queue: Array = [] # [id, key]
static var _worker: UiPictures

var _view: SubViewport
var _cam: Camera3D
var _car: Vehicle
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


## Starts the photographer. Belongs under the menus; goes with them.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_worker = self
	_view = SubViewport.new()
	_view.size = Vector2i(560, 240)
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
			var img := _view.get_texture().get_image()
			var t := ImageTexture.create_from_image(img)
			_side_views[_now[1]] = t
			_side_views[_now[0]] = t
			_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_car.queue_free()
			_car = null
			get_tree().call_group("vehicle_pictures", "queue_redraw")
		return
	if _posing or _queue.is_empty():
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


## Nothing is being photographed at the moment. The first vehicle takes long, so the opening screen waits for it.
static func resting() -> bool:
	return _worker == null or (_queue.is_empty() and not _worker._posing and _worker._wait == 0)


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
	var h := float(_car.spec["height"])
	var l := float(_car.spec["length"])
	# Every vehicle at the same scale, so a truck looks like a truck; only the tallest is shrunk to fit.
	_cam.size = maxf(maxf(5.6 * 240.0 / 560.0, h * 1.12), l * 1.06 * 240.0 / 560.0)
	_cam.position = Vector3(12.0, _cam.size * 0.5 - 0.12, VehicleSpecs.body_middle(_car.spec))
	_cam.rotation_degrees = Vector3(0, 90, 0)
	_cam.far = 40.0
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
