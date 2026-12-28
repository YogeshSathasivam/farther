class_name TerrainStreamer
extends Node3D
## Draws the land around the player as a quadtree of square chunks: small and
## detailed nearby, doubling in size with distance out to the horizon.

const MAX_LOD := 7
const BASE := 128.0

## Mesh detail, in the engine's own measure: near land goes over to larger squares about 120 m away.
const THIN_FROM := 0.13

const AROUND: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]

var gen: WorldGen
var world: World
var jobs: JobQueue
var material: ShaderMaterial
var lod_factor := 1.7
var _shade_material := StandardMaterial3D.new()
var chunks: Dictionary = {} # Vector3i(lod, ix, iz) -> Dictionary
var chunk_ready: Callable # called with (key, info) when a chunk appears
var chunk_gone: Callable
var _wanted: Dictionary = {}
var _last_focus := Vector2(1e12, 1e12)
var _dirty := true


func _ready() -> void:
	material = Surfaces.terrain_material()


func _select(lod: int, ix: int, iz: int, fx: float, fz: float) -> void:
	var size := BASE * float(1 << lod)
	var x0 := ix * size
	var z0 := iz * size
	var dx := maxf(maxf(x0 - fx, fx - (x0 + size)), 0.0)
	var dz := maxf(maxf(z0 - fz, fz - (z0 + size)), 0.0)
	var d := sqrt(dx * dx + dz * dz)
	if lod > 0 and d < size * lod_factor:
		for b in 2:
			for a in 2:
				_select(lod - 1, ix * 2 + a, iz * 2 + b, fx, fz)
	else:
		_wanted[Vector3i(lod, ix, iz)] = d


static func _overlaps(a: Vector3i, b: Vector3i) -> bool:
	# Two chunks overlap when the finer one sits inside the coarser one.
	if a.x > b.x:
		var t := a
		a = b
		b = t
	var shift := b.x - a.x
	return (a.y >> shift) == b.y and (a.z >> shift) == b.z


func update(fx: float, fz: float) -> void:
	if Vector2(fx, fz).distance_to(_last_focus) > 12.0:
		_last_focus = Vector2(fx, fz)
		_dirty = true
	if not _dirty:
		return
	_dirty = false
	_wanted.clear()
	var root := BASE * float(1 << MAX_LOD)
	var rx := int(floor(fx / root))
	var rz := int(floor(fz / root))
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			_select(MAX_LOD, rx + dx, rz + dz, fx, fz)
	for key: Vector3i in _wanted:
		if not chunks.has(key):
			chunks[key] = {"state": 0}
			var d: float = _wanted[key]
			jobs.add(d - (1000.0 if key.x == 0 else 0.0), _build.bind(key), _deliver.bind(key))
	_refresh()


func _refresh() -> void:
	# Old chunks stay until everything replacing them is ready, so no holes open up.
	var waiting: Array[Vector3i] = []
	for key: Vector3i in _wanted:
		if chunks[key]["state"] == 0:
			waiting.append(key)
	var kept: Array[Vector3i] = []
	var gone: Array[Vector3i] = []
	for key: Vector3i in chunks:
		if _wanted.has(key):
			continue
		var c: Dictionary = chunks[key]
		if c["state"] == 0:
			gone.append(key) # never arrived; its result will be dropped
			continue
		var needed := false
		for w in waiting:
			if _overlaps(key, w):
				needed = true
				break
		if needed:
			kept.append(key)
		else:
			gone.append(key)
	for key in gone:
		var c: Dictionary = chunks[key]
		if c.has("node"):
			if chunk_gone.is_valid():
				chunk_gone.call(key)
			c["node"].queue_free()
		chunks.erase(key)
	for key: Vector3i in _wanted:
		var c: Dictionary = chunks[key]
		if c["state"] == 0:
			continue
		var covered := false
		for k in kept:
			if _overlaps(key, k):
				covered = true
				break
		c["node"].visible = not covered


func _build(key: Vector3i) -> Dictionary:
	var d := gen.build_chunk(key.x, key.y, key.z, key.x == 0)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = d["vertices"]
	arrays[Mesh.ARRAY_NORMAL] = d["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = d["uvs"]
	arrays[Mesh.ARRAY_TEX_UV2] = d["uv2s"]
	arrays[Mesh.ARRAY_COLOR] = d["colors"]
	arrays[Mesh.ARRAY_CUSTOM0] = d["kinds"]
	# Close by every square is drawn; further off, level ground is drawn in larger ones.
	arrays[Mesh.ARRAY_INDEX] = d["indices"] if key.x == 0 else d["indices_far"]
	# Where hardly anything is level there is nothing to leave out.
	var thinner := {THIN_FROM: d["indices_far"]} if key.x == 0 and (d["indices_far"] as PackedInt32Array).size() < (d["indices"] as PackedInt32Array).size() else {}
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], thinner, Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	var out := {"mesh": mesh, "ox": d["origin_x"], "oz": d["origin_z"], "size": d["size"], "step": d["step"], "min_h": d["min_h"], "max_h": d["max_h"]}
	if d.has("shade_vertices"):
		var cast := []
		cast.resize(Mesh.ARRAY_MAX)
		cast[Mesh.ARRAY_VERTEX] = d["shade_vertices"]
		cast[Mesh.ARRAY_INDEX] = d["shade_indices"]
		var shade := ArrayMesh.new()
		shade.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, cast)
		out["shade"] = shade
	if d.has("heights"):
		var shape := HeightMapShape3D.new()
		shape.map_width = 65
		shape.map_depth = 65
		shape.map_data = d["heights"]
		out["shape"] = shape
	return out


func _deliver(result: Dictionary, key: Vector3i) -> void:
	if not chunks.has(key) or chunks[key]["state"] != 0:
		return
	var c: Dictionary = chunks[key]
	var node := MeshInstance3D.new()
	node.mesh = result["mesh"]
	node.material_override = material
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# The skirt hangs below the surface, and grass and trees stand above it.
	node.extra_cull_margin = 8.0
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if result.has("shade"):
		# A plainer copy of the land casts its shadow.
		var shade := MeshInstance3D.new()
		shade.mesh = result["shade"]
		shade.material_override = _shade_material
		shade.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		node.add_child(shade)
	c["ox"] = result["ox"]
	c["oz"] = result["oz"]
	c["size"] = result["size"]
	c["node"] = node
	c["state"] = 1
	node.position = Vector3(c["ox"] - world.origin_x, 0.0, c["oz"] - world.origin_z)
	if result.has("shape"):
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var col := CollisionShape3D.new()
		col.shape = result["shape"]
		var step: float = result["step"]
		body.position = Vector3(c["size"] * 0.5, 0.0, c["size"] * 0.5)
		body.scale = Vector3(step, 1.0, step)
		body.add_child(col)
		node.add_child(body)
	add_child(node)
	if chunk_ready.is_valid():
		chunk_ready.call(key, c)
	_refresh()


## Builds the ground right around a point straight away, so a car can be put there.
func prime(fx: float, fz: float) -> void:
	while not prime_step(fx, fz):
		pass


## Asks for the land under and round a place before anything else.
func ask(fx: float, fz: float) -> void:
	var at := Vector2i(int(floor(fx / BASE)), int(floor(fz / BASE)))
	for i in AROUND.size():
		var key := Vector3i(0, at.x + AROUND[i].x, at.y + AROUND[i].y)
		if chunks.has(key) and chunks[key]["state"] == 1:
			continue
		chunks[key] = {"state": 0}
		_wanted[key] = 0.0
		jobs.add(-1e8 + i, _build.bind(key), _deliver.bind(key))
	_dirty = true


## Whether the land under and round a place is there.
func has_near(fx: float, fz: float) -> bool:
	var at := Vector2i(int(floor(fx / BASE)), int(floor(fz / BASE)))
	for d: Vector2i in AROUND:
		var key := Vector3i(0, at.x + d.x, at.y + d.y)
		if not chunks.has(key) or chunks[key]["state"] != 1:
			return false
	return true


## Whether the land that is drawn within reach of a place is the final one. The pieces being there is not
## enough: an old, coarse one stays on top of them until all that replace it have come.
func finished(fx: float, fz: float, reach: float) -> bool:
	if _wanted.is_empty() or Vector2(fx, fz).distance_to(_last_focus) > 40.0:
		return false
	for key: Vector3i in chunks:
		if not _wanted.has(key):
			if int(chunks[key]["state"]) == 1 and _within(key, fx, fz, reach):
				return false
	for key: Vector3i in _wanted:
		if _within(key, fx, fz, reach):
			var c: Dictionary = chunks.get(key, {})
			if int(c.get("state", 0)) != 1 or not (c["node"] as Node3D).visible:
				return false
	return true


static func _within(key: Vector3i, fx: float, fz: float, reach: float) -> bool:
	var size := BASE * float(1 << key.x)
	return Rect2(key.y * size, key.z * size, size, size).grow(reach).has_point(Vector2(fx, fz))


## Builds one piece of the land under and round a place at once, the nearest first. True when all are there.
func prime_step(fx: float, fz: float) -> bool:
	var ix := int(floor(fx / BASE))
	var iz := int(floor(fz / BASE))
	for d: Vector2i in AROUND:
		var key := Vector3i(0, ix + d.x, iz + d.y)
		if chunks.has(key) and chunks[key]["state"] == 1:
			continue
		chunks[key] = {"state": 0}
		_wanted[key] = 0.0
		_deliver(_build(key), key)
		_dirty = true
		return false
	return true


func shift_origin() -> void:
	for key: Vector3i in chunks:
		var c: Dictionary = chunks[key]
		if c.has("node"):
			c["node"].position = Vector3(c["ox"] - world.origin_x, 0.0, c["oz"] - world.origin_z)


func ready_share() -> float:
	if _wanted.is_empty():
		return 0.0
	var n := 0
	for key: Vector3i in _wanted:
		if chunks.has(key) and chunks[key]["state"] == 1:
			n += 1
	return float(n) / _wanted.size()
