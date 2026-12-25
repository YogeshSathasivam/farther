class_name Stock
extends RefCounted
## Reads and makes, on a thread of its own, everything a drive needs that takes long: pictures of
## the ground, roads, walls and plants, the models of vehicles, the shapes of trees and the pattern of the
## clouds. The first world then finds it all ready. Started with the game; a drive waits for it.

const FOLDERS := ["res://assets/terrain/", "res://assets/road/", "res://assets/rocks/", "res://assets/buildings/", "res://assets/foliage/", "res://assets/people/", "res://assets/people/shapes/", "res://assets/animals/"]

static var share := 0.0 # how much is done, 0 to 1
static var spent := {} # what took how long, in ms, for --warm-log
static var _thread: Thread
static var _keep: Array[Resource] = []
static var _stop := false
static var _told := false


## More to make ahead of time: other parts of the game add functions here before the game begins.
## They run one after the other on the thread and must not touch the scene.
static var extra: Array[Callable] = []


static func begin(vehicle: String = "") -> void:
	if _thread != null or share >= 1.0:
		return
	_stop = false
	_thread = Thread.new()
	_thread.start(_work.bind(vehicle), Thread.PRIORITY_LOW)


static func ready() -> bool:
	if _thread != null and not _thread.is_alive():
		_thread.wait_to_finish()
		_thread = null
		share = 1.0
		if Args.has("warm-log") and not _told:
			_told = true
			print("stock ready, ms: ", spent)
	return _thread == null


## Waits until all of it is there. For starts that skip the menus.
static func wait() -> void:
	if _thread != null:
		# The thread hands its pictures to the renderer, which needs this one to take them: only waiting would
		# leave both standing.
		while _thread.is_alive():
			RenderingServer.force_sync()
			OS.delay_msec(2)
		_thread.wait_to_finish()
		_thread = null
		share = 1.0


## The world holds on to what it uses; the rest can go.
static func let_go() -> void:
	if ready():
		_keep.clear()


static func stop() -> void:
	_stop = true
	wait()
	_keep.clear()


static func _work(vehicle: String) -> void:
	var paths: PackedStringArray = []
	for folder: String in FOLDERS:
		for file: String in ResourceLoader.list_directory(folder):
			if file.get_extension() in ["jpg", "png", "glb", "webp", "res", "tres", "gdshader"]:
				paths.append(folder + file)
	var models: PackedStringArray = ["rims", vehicle]
	for id: String in VehicleSpecs.ORDER:
		models.append(id + "_lod")
		models.append(id + "_near")
	for id: String in models:
		var path := "res://assets/vehicles/%s.glb" % id
		if id != "" and ResourceLoader.exists(path):
			paths.append(path)
	var from := Time.get_ticks_msec()
	for i in paths.size():
		if _stop:
			return
		var r: Resource = load(paths[i])
		if r != null:
			_keep.append(r)
		share = 0.7 * float(i + 1) / float(paths.size())
	spent["files"] = Time.get_ticks_msec() - from
	from = Time.get_ticks_msec()
	for part: Array in World.PARTS:
		if ResourceLoader.exists(String(part[1])):
			_keep.append(load(String(part[1])))
	for script: String in ["res://game/world/town_builder.gd", "res://game/ui/hud.gd", "res://game/audio/drive_audio.gd"]:
		if ResourceLoader.exists(script):
			_keep.append(load(script))
	_keep.append(Surfaces.terrain_material())
	_keep.append(Surfaces.road_material(false))
	spent["scripts and grounds"] = Time.get_ticks_msec() - from
	from = Time.get_ticks_msec()
	Flora.prepare()
	Scatter.rocks()
	spent["plants"] = Time.get_ticks_msec() - from
	share = 0.9
	if _stop:
		return
	from = Time.get_ticks_msec()
	Atmosphere.cloud_pattern()
	spent["clouds"] = Time.get_ticks_msec() - from
	for job: Callable in extra:
		if _stop:
			return
		job.call()
	share = 0.99
