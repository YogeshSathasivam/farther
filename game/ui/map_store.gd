class_name MapStore
extends Node
## Keeps what the maps of one drive are made of: squares of land as pictures, and cells of roads and
## buildings as meshes. Made on background threads as they are asked for, shared by the nav widget, the car's
## own screen and the full map, and forgotten again when nobody has looked at them for a while.

signal cell_ready(cell: Vector2i)

const STEPS := 128 # squares of land are this many steps across
const FINEST := 4.0 # metres in a step at level 0; each level doubles it
const LEVELS := 9
const REGION := 4 # cells across in the coarse view of a whole region
const DETAIL := 0 # everything, with buildings
const PLAIN := 1 # roads and blocks
const COARSE := 2 # the bigger roads of 4 by 4 cells
const LAYERS: Array[String] = ["ground", "houses", "under", "minor", "major", "over"]

var source: MapSource
var jobs := JobQueue.new()
var land: Dictionary = {} # Vector3i(level, i, j) -> Land
var pieces: Dictionary = {} # Vector4i(tier, i, j, 0) -> Piece
var labels: Dictionary = {} # Vector2i cell -> what there is to write there
var raw: Dictionary = {} # Vector2i cell -> everything about it, as the generator gave it
var most_land := 90 # squares kept; the full map raises it while open
var most_pieces := 70
var at_once := 2 # jobs handed out at a time; the full map raises it too
var made := 0 # for tests
var _wishes: Dictionary = {} # who -> Array of [priority, kind, key]
var _running: Dictionary = {}
var _frame := 0
var _sweep := 0
var _lock := Mutex.new() # raw is also read by the threads


## One square of land.
class Land:
	var ground: ImageTexture
	var cover: ImageTexture
	var base := 0.0
	var peak := PackedFloat64Array()
	var used := 0


## The meshes of one cell, or of a region.
class Piece:
	var mesh: ArrayMesh
	var layers: PackedInt32Array # which layer each surface is
	var origin := Vector2.ZERO
	var used := 0


## The store of a world, made the first time somebody asks.
static func of(world: Node) -> MapStore:
	var s: MapStore = world.get_node_or_null("MapStore")
	if s == null:
		s = MapStore.new()
		s.name = "MapStore"
		s.source = MapSource.new()
		s.source.gen = world.get("gen")
		s.source.places = world.get("places")
		world.add_child(s)
	return s


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # the map is looked at while the drive stands still


func _exit_tree() -> void:
	jobs.finish()


static func step_of(level: int) -> float:
	return FINEST * float(1 << level)


static func side_of(level: int) -> float:
	return step_of(level) * STEPS


static func land_key(level: int, x: float, z: float) -> Vector3i:
	return Vector3i(level, floori(x / side_of(level)), floori(z / side_of(level)))


## What somebody would like to have next, best first. It replaces what they asked for before.
func wish(who: Object, list: Array) -> void:
	if list.is_empty():
		_wishes.erase(who.get_instance_id())
	else:
		_wishes[who.get_instance_id()] = list


func forget(who: Object) -> void:
	_wishes.erase(who.get_instance_id())


func busy() -> bool:
	return not _wishes.is_empty() or not _running.is_empty()


func _process(_dt: float) -> void:
	_frame += 1
	_hand_out()
	jobs.pump(1.5)
	_sweep += 1
	if _sweep % 80 == 0:
		_tidy(_sweep / 80 % 3)


## Makes everything now asked for before going on. For tests and still pictures.
func settle() -> void:
	while true:
		_hand_out()
		if _running.is_empty():
			return
		jobs.drain()


func _hand_out() -> void:
	while _running.size() < at_once and not _wishes.is_empty():
		var best: Array = []
		var from := 0
		for who: int in _wishes:
			var list: Array = _wishes[who]
			while not list.is_empty() and _has((list[0] as Array)[2]):
				list.pop_front()
			if not list.is_empty() and (best.is_empty() or float((list[0] as Array)[0]) < float(best[0])):
				best = list[0]
				from = who
		for who: int in _wishes.keys():
			if (_wishes[who] as Array).is_empty():
				_wishes.erase(who)
		if best.is_empty():
			return
		(_wishes[from] as Array).pop_front()
		var key: Variant = best[2]
		_running[key] = true
		if key is Vector3i:
			jobs.add(float(best[0]), _make_land.bind(key), _take_land.bind(key))
		else:
			jobs.add(float(best[0]), _make_piece.bind(key), _take_piece.bind(key))


func _has(key: Variant) -> bool:
	return _running.has(key) or (land.has(key) if key is Vector3i else pieces.has(key))


# --- On background threads ---

func _make_land(key: Vector3i) -> Dictionary:
	var side := side_of(key.x)
	var d := source.land(key.y * side, key.z * side, step_of(key.x), STEPS)
	if not d.is_empty():
		var size := int(d["size"])
		d["ground"] = ImageTexture.create_from_image(Image.create_from_data(size, size, false, Image.FORMAT_RGBAH, d["ground"]))
		d["cover"] = ImageTexture.create_from_image(Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, d["cover"]))
	return d


func _raw_cell(cell: Vector2i, keep: bool) -> Dictionary:
	_lock.lock()
	var d: Dictionary = raw.get(cell, {})
	_lock.unlock()
	if d.is_empty():
		d = source.cell(cell.x, cell.y)
		if keep:
			_lock.lock()
			raw[cell] = d
			_lock.unlock()
	return d


func _make_piece(key: Vector4i) -> Dictionary:
	var out := {}
	var coarse := key.x == COARSE
	var size := MapSource.CELL * (REGION if coarse else 1)
	var origin := Vector2((key.y + 0.5) * size, (key.z + 0.5) * size)
	out["origin"] = origin
	if not coarse:
		var cell := Vector2i(key.y, key.z)
		var shape := MapSource.shape(_raw_cell(cell, key.x == DETAIL))
		out["labels"] = {cell: shape["labels"]}
		_mesh(out, MapMesher.build(shape, origin.x, origin.y, 0.25 if key.x == DETAIL else 2.5, key.x == DETAIL))
		return out
	var all := {"roads": [], "rails": [], "rivers": []}
	var words := {}
	for j in REGION:
		for i in REGION:
			var cell := Vector2i(key.y * REGION + i, key.z * REGION + j)
			var shape := MapSource.shape(_raw_cell(cell, false), true)
			words[cell] = shape["labels"]
			for part: String in all:
				(all[part] as Array).append_array(shape.get(part, []))
	out["labels"] = words
	_mesh(out, MapMesher.build(all, origin.x, origin.y, 12.0, false))
	return out


static func _mesh(out: Dictionary, parts: Dictionary) -> void:
	var mesh := ArrayMesh.new()
	var layers := PackedInt32Array()
	for i in LAYERS.size():
		var a: Array = parts.get(LAYERS[i], [])
		if a.is_empty():
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, 0 if i < 2 else Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
		layers.append(i)
	out["mesh"] = mesh
	out["layers"] = layers


# --- Back on the main thread ---

func _take_land(d: Dictionary, key: Vector3i) -> void:
	_running.erase(key)
	if d.is_empty():
		return
	var l := Land.new()
	l.ground = d["ground"]
	l.cover = d["cover"]
	l.base = float(d["base"])
	l.peak = d.get("peak", PackedFloat64Array())
	l.used = _frame
	land[key] = l
	made += 1


func _take_piece(d: Dictionary, key: Vector4i) -> void:
	_running.erase(key)
	var p := Piece.new()
	p.mesh = d["mesh"]
	p.layers = d["layers"]
	p.origin = d["origin"]
	p.used = _frame
	pieces[key] = p
	made += 1
	var words: Dictionary = d["labels"]
	for cell: Vector2i in words:
		# What came with a coarse view knows only the bigger roads: never put it over the full list.
		if key.x != COARSE or not labels.has(cell):
			labels[cell] = words[cell]
			cell_ready.emit(cell)


func touch(thing: RefCounted) -> void:
	thing.set("used", _frame)


## Lets go of what has not been looked at for longest. Taking apart a town's worth of data takes tens of
## milliseconds, so a thread does it, and what to let go of is looked for in three turns.
func _tidy(turn: int) -> void:
	var from := Time.get_ticks_usec()
	var gone: Array = []
	match turn:
		0:
			_drop(land, most_land, gone)
		1:
			_drop(pieces, most_pieces, gone)
		2:
			_drop_words(gone)
	if not gone.is_empty():
		jobs.add(0.0, gone.clear, _cleared)
	FrameProbe.note("map tidied", from)


func _cleared(_nothing: Variant) -> void:
	pass


## Names and raw data of cells that are no longer kept.
func _drop_words(gone: Array) -> void:
	var near := {}
	for key: Vector4i in pieces:
		if key.x == COARSE:
			for j in REGION:
				for i in REGION:
					near[Vector2i(key.y * REGION + i, key.z * REGION + j)] = true
		else:
			near[Vector2i(key.y, key.z)] = true
	for cell: Vector2i in labels.keys():
		if not near.has(cell):
			gone.append(labels[cell])
			labels.erase(cell)
	_lock.lock()
	for cell: Vector2i in raw.keys():
		if not pieces.has(Vector4i(DETAIL, cell.x, cell.y, 0)):
			gone.append(raw[cell])
			raw.erase(cell)
	_lock.unlock()


func _drop(from: Dictionary, most: int, gone: Array) -> void:
	if from.size() <= most:
		return
	var keys := from.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return from[a].used < from[b].used)
	for i in from.size() - most:
		if from[keys[i]].used < _frame - 60:
			gone.append(from[keys[i]])
			from.erase(keys[i])
