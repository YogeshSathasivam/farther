class_name MapPainter
extends Node
## Draws the country for every map in the game: the nav widget, the car's own screen and the full map.
## A camera looks down on flat meshes in a little world of its own, straight from above or tilted, so
## everything stays sharp at any zoom. The land comes in squares from coarse to fine; roads, rails and
## buildings come cell by cell. See MapStore for where they are kept and MapSource for where they are from.

const INK := Color(0.022, 0.027, 0.035)

## Line colours by day and night: [line, rim]. The order is that of MapSource and MapMesher.
const LINES := [
	[["7f9bc4", "56729e"], ["6f8fc4", "2c3f63"]], # motorway
	[["9db4d4", "6f8ab3"], ["56729e", "26375a"]], # slip road
	[["ffd97f", "d2a13f"], ["8c7440", "2d2718"]], # main road
	[["ffffff", "b9b3a4"], ["55606c", "161c23"]], # secondary
	[["ffffff", "cbc6ba"], ["3f4954", "151b22"]], # street
	[["f4f1ea", "d6d1c5"], ["323b45", "151b22"]], # yard
	[["dcc49b", "ab9068"], ["5b5142", "191a1a"]], # track
	[["f7f6f2", "8a8780"], ["2a313a", "6d7580"]], # rail: light dashes on a dark line
	[["a9d3e6", "a9d3e6"], ["10243a", "24476a"]], # river; at night with a shore, or streams would be lost
	[["56729e", "56729e"], ["2c3f63", "2c3f63"]], # middle of a motorway
	[["c9c4b6", "c9c4b6"], ["77828e", "77828e"]], # paint down the middle
	[["e4e0d6", "e4e0d6"], ["252d36", "252d36"]], # pavement
	[["e7e1d4", "e7e1d4"], ["20272f", "20272f"]], # built-up land beside roads without blocks
	[["bfc2c4", "9a9da0"], ["4a525b", "20262d"]], # runway, race track
	[["ff8a1f", "ffffff"], ["ff9430", "2a1504"]], # the route
	[["b06be0", "ffffff"], ["b777e6", "1d1030"]], # something marked along a road: a drift zone, a trial
]
const GROUNDS := [
	["e9e3d7", "20272f"], ["e4dccd", "242c35"], ["dcdadf", "232935"], ["c3dfab", "1b3023"], ["ece6da", "29313a"], ["ece1c8", "2c2c28"], ["f3dcd9", "35282b"],
	["dfdfe2", "272d36"], ["b8dba3", "1c3526"], ["d8cdb9", "2b2822"], ["d3e2bb", "1f3022"], ["e8dfc2", "28281f"], ["a9d3e6", "10243a"], ["f0dfc6", "332a1d"], ["b9b4c9", "4b4a63"]]
const HOUSES := [["d9d0c1", "333c46"], ["e2cfb4", "40403e"], ["c9ccd3", "3b4655"], ["d9bfae", "463e3c"], ["cfcfd2", "363d47"], ["e6b98a", "54432c"]]
const LAND := {
	"grass": ["e6ebd6", "1a2126"], "forest": ["bcd8a8", "15251e"], "field_a": ["efe8c9", "1f2424"], "field_b": ["dfe7bd", "1c2621"], "sand": ["f3e5c0", "2a2822"],
	"rock": ["d3cdc3", "262a2f"], "snow": ["eff3f8", "3a434e"], "water": ["a9d3e6", "10243a"], "deep": ["7fb8d8", "0a182a"], "shore": ["7aaecb", "24476a"], "line_colour": ["a58a5c", "48505a"]}

## Half width in interface points below which each line does not shrink, at chosen metres per point.
const ZOOMS: Array[float] = [0.3, 1.0, 2.5, 6.0, 14.0, 30.0, 70.0]
const LEAST := [
	[5.0, 4.6, 4.0, 3.0, 2.3, 1.9, 1.4], [3.0, 2.8, 2.4, 1.7, 1.1, 0.8, 0.4], [4.5, 4.0, 3.4, 2.5, 1.8, 1.3, 0.9], [4.0, 3.4, 2.7, 1.9, 1.2, 0.8, 0.5], [3.4, 2.6, 1.6, 0.8, 0.4, 0.2, 0.1],
	[2.4, 1.6, 0.9, 0.4, 0.2, 0.1, 0.1], [2.4, 2.0, 1.5, 1.0, 0.7, 0.4, 0.3], [1.0, 1.0, 1.0, 0.9, 0.7, 0.6, 0.5], [1.1, 1.1, 1.1, 1.0, 0.9, 0.8, 0.6], [0.5, 0.4, 0.3, 0.0, 0.0, 0.0, 0.0],
	[0.5, 0.4, 0.0, 0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0], [2.0, 1.6, 1.2, 0.9, 0.6, 0.4, 0.3], [5.5, 5.0, 4.4, 3.8, 3.2, 2.8, 2.6], [4.0, 3.6, 3.2, 2.8, 2.4, 2.2, 2.0]]
const RIM := [1.5, 1.2, 1.3, 1.1, 1.0, 0.8, 0.9, 0.8, 0.7, 0.0, 0.0, 0.0, 0.0, 1.0, 2.2, 1.2]
## How visible each is at the same zooms.
const SHOWN := [
	[1, 1, 1, 1, 1, 1, 1], [1, 1, 1, 1, 1, 0.6, 0], [1, 1, 1, 1, 1, 1, 1], [1, 1, 1, 1, 1, 1, 0.7], [1, 1, 1, 1, 0.5, 0, 0],
	[1, 1, 1, 0.6, 0, 0, 0], [1, 1, 1, 1, 0.9, 0.5, 0], [1, 1, 1, 1, 1, 0.7, 0.5], [1, 1, 1, 1, 1, 1, 1], [1, 1, 1, 0, 0, 0, 0],
	[1, 0.8, 0, 0, 0, 0, 0], [1, 1, 0.8, 0, 0, 0, 0], [1, 1, 1, 1, 1, 0.6, 0], [1, 1, 1, 1, 1, 0.7, 0], [1, 1, 1, 1, 1, 1, 1], [1, 1, 1, 1, 1, 1, 1]]
const ORDER := {"land": -120, "ground": -60, "houses": -20, "under": -50, "minor": -16, "major": -12, "over": -8, "route": 20}
const FADE := 0.28 # seconds for something new to appear

var store: MapStore
var view := SubViewport.new()
var camera := Camera3D.new()
var tilted := false
var centre_x := 0.0
var centre_z := 0.0
var mpp := 1.0 # metres in one interface point, at the middle or at the car
var heading := 0.0 # turned so that this way is up, radians clockwise from north
var pitch := 46.0 # degrees below the horizon the tilted camera looks
var low := 0.74 # how far down the frame the car is
var points := 1.0 # picture points in one interface point
var night := 0.0
var houses := true
var moved := true # something changed since the last picture
var extra_reach := 1.0
var ahead := Vector2.ZERO # metres the view will soon have moved: what is there is made and laid out in time

var _env := Environment.new()
var _fills: Dictionary = {} # layer -> material of the line itself, whose rim is drawn first
var _materials: Array[ShaderMaterial] = [] # every material that follows the zoom
var _line_materials: Array[ShaderMaterial] = []
var _area: ShaderMaterial
var _house: ShaderMaterial
var _route_material: ShaderMaterial
var _route_rim: ShaderMaterial
var _route: MeshInstance3D
var _route_at := Vector2.ZERO
var _mark: MeshInstance3D
var _mark_at := Vector2.ZERO
var _origin := Vector2.ZERO # what the little world calls zero
var _land: Dictionary = {} # key -> {node, material, shown}
var _pieces: Dictionary = {} # key -> {node, shown, materials}
var _drawn_night := -1.0
var _drawn_mpp := 0.0
var _quad := QuadMesh.new()
var _level := 3
var _tier := 1
var _land_shader: Shader
var _held := 0
var _ground := Basis()
var _drawn_points := 0.0
var _asked := Rect2() # the part of the world that was last asked for
var _asked_mpp := 0.0
var _restless := true # something is still fading in or out
var _made := -1


func _init() -> void:
	name = "MapPainter"


func setup(from: MapStore, size: Vector2i, with_tilt: bool) -> void:
	store = from
	tilted = with_tilt
	view.size = size
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.positional_shadow_atlas_size = 0
	view.gui_disable_input = true
	view.handle_input_locally = false
	add_child(view)
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	camera.environment = _env
	camera.near = 1.0
	camera.far = 60000.0
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE if tilted else Camera3D.PROJECTION_ORTHOGONAL
	camera.fov = 38.0
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	view.add_child(camera)
	_quad.orientation = PlaneMesh.FACE_Y
	_quad.size = Vector2.ONE
	_land_shader = load("res://game/ui/shaders/map_land.gdshader")
	_area = _material("map_area", "ground")
	_house = _material("map_house", "houses")
	for layer: String in ["under", "minor", "major", "over"]:
		_fills[layer] = _line_pair(layer)
	_route_rim = _line_pair("route")
	_route_material = _route_rim.next_pass
	_route = MeshInstance3D.new()
	_mark = MeshInstance3D.new()
	for node: MeshInstance3D in [_route, _mark]:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = 16384.0
		view.add_child(node)
	_recolour()


func _material(shader: String, layer: String, later: int = 0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://game/ui/shaders/%s.gdshader" % shader)
	m.render_priority = int(ORDER[layer]) + later
	_materials.append(m)
	return m


func _line_pair(layer: String) -> ShaderMaterial:
	# All rims of small and big roads come before any road, so that junctions join up.
	var kind := "map_route" if layer == "route" else "map_line"
	var rim := _material(kind, layer)
	if layer == "major":
		rim.render_priority = int(ORDER["minor"]) + 1
	rim.set_shader_parameter("casing", true)
	var fill := _material(kind, layer, 2)
	rim.next_pass = fill
	_line_materials.append(rim)
	_line_materials.append(fill)
	return rim


# --- What it looks at ---

## Puts a place in the middle of the view, or under the car in a tilted one.
func look(x: float, z: float, metres_per_point: float, way: float = 0.0) -> void:
	if x == centre_x and z == centre_z and metres_per_point == mpp and way == heading:
		return
	centre_x = x
	centre_z = z
	mpp = metres_per_point
	heading = way
	moved = true


func resize(size: Vector2i, points_per_unit: float) -> void:
	if view.size == size and is_equal_approx(points, points_per_unit):
		return
	view.size = size
	points = points_per_unit
	_drawn_mpp = 0.0
	moved = true


func set_night(amount: float) -> void:
	if absf(amount - night) > 0.001:
		night = amount
		moved = true


const ROUTE_HALF := 3.4
const ROUTE_CLASS := 14
const MARK_HALF := 2.6
const MARK_CLASS := 15


## The way to draw, as x, z pairs in the world. Empty for none. ready: ribbon_of the same, made on a thread.
func set_route(line: PackedFloat64Array, ready: Array = []) -> void:
	_route_at = _lay_line(_route, line, ready if not ready.is_empty() else ribbon_of(line, ROUTE_HALF, ROUTE_CLASS), _route_rim)


## A stretch of road to pick out in purple. Empty for none.
func set_mark(line: PackedFloat64Array, ready: Array = []) -> void:
	_mark_at = _lay_line(_mark, line, ready if not ready.is_empty() else ribbon_of(line, MARK_HALF, MARK_CLASS), _fills["over"])


## What a line is drawn from. On any thread.
static func ribbon_of(line: PackedFloat64Array, half: float, line_class: int) -> Array:
	return MapMesher.ribbon(line, line[0], line[1], 0.3, half, line_class) if line.size() >= 4 else []


func _lay_line(node: MeshInstance3D, line: PackedFloat64Array, a: Array, material: Material) -> Vector2:
	if line.size() < 4 and node.mesh == null:
		return Vector2.ZERO
	moved = true
	node.mesh = null
	if line.size() < 4:
		return Vector2.ZERO
	var at := Vector2(line[0], line[1])
	if a.is_empty():
		return at
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.surface_set_material(0, material)
	node.mesh = mesh
	_place(node, at)
	return at


## How much of the route lies behind, in metres.
func set_progress(metres: float) -> void:
	_route_material.set_shader_parameter("gone", metres)
	_route_rim.set_shader_parameter("gone", metres)
	if _route.mesh != null:
		moved = true


func size_in_points() -> Vector2:
	return Vector2(view.size) / points


# --- Every frame ---

## Follows the view: which squares and cells it needs, how they fade, how wide lines are. Then draws
## one picture if anything changed.
func step(dt: float) -> void:
	if absf(centre_x - _origin.x) > 6000.0 or absf(centre_z - _origin.y) > 6000.0:
		_origin = Vector2(snappedf(centre_x, 1024.0), snappedf(centre_z, 1024.0))
		for key: Vector3i in _land:
			_place_land(_land[key]["node"], key)
		for key: Vector4i in _pieces:
			_place(_pieces[key]["node"], (store.pieces[key] as MapStore.Piece).origin if store.pieces.has(key) else _pieces[key]["origin"])
		_place(_route, _route_at)
		_place(_mark, _mark_at)
	_aim()
	# Which squares and cells are needed is asked again only when the view has left what was asked for,
	# something new has come, or something is still fading.
	var box := seen()
	if _restless or store.made != _made or not _asked.encloses(box) or absf(mpp - _asked_mpp) > _asked_mpp * 0.04:
		_made = store.made
		_asked = box.grow(minf(box.size.x, box.size.y) * 0.06)
		if ahead != Vector2.ZERO:
			_asked = _asked.merge(Rect2(_asked.position + ahead, _asked.size))
		_asked_mpp = mpp
		_restless = false
		var wishes: Array = []
		var from := Time.get_ticks_usec()
		_choose_land(_asked, dt, wishes)
		FrameProbe.note("map land", from)
		from = Time.get_ticks_usec()
		_choose_pieces(_asked, dt, wishes)
		FrameProbe.note("map roads", from)
		wishes.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		store.wish(self, wishes)
	elif Engine.get_process_frames() % 32 == 0:
		_touch_all()
	if night != _drawn_night:
		_recolour()
	if absf(mpp - _drawn_mpp) > mpp * (0.01 if tilted else 0.003): # a hundredth more or less cannot be seen
		var from := Time.get_ticks_usec()
		_rescale()
		FrameProbe.note("map widths", from)
	if moved or _held > 0:
		_held = 2 if moved else _held - 1
		moved = false
		view.render_target_update_mode = SubViewport.UPDATE_ONCE


func _exit_tree() -> void:
	if store != null and is_instance_valid(store):
		store.forget(self)


func _place(node: Node3D, at: Vector2) -> void:
	node.position = Vector3(at.x - _origin.x, 0.0, at.y - _origin.y)


func _aim() -> void:
	var here := Vector3(centre_x - _origin.x, 0.0, centre_z - _origin.y)
	var s := size_in_points()
	var turn := Basis(Vector3.UP, -heading)
	if not tilted:
		camera.size = maxf(mpp * s.y, 0.1)
		camera.near = 1.0
		camera.far = 4000.0
		camera.transform = Transform3D(turn * Basis(Vector3.RIGHT, -PI * 0.5), here + Vector3.UP * 2000.0)
		return
	var half := tan(deg_to_rad(camera.fov * 0.5))
	var down := atan((low * 2.0 - 1.0) * half) # of the ray to the car below the middle
	var depth := mpp * s.y / (2.0 * half)
	var ray := depth / cos(down)
	var angle := deg_to_rad(pitch) + down
	camera.far = depth * 14.0
	camera.near = maxf(depth * 0.05, 0.5)
	camera.transform = Transform3D(turn * Basis(Vector3.RIGHT, -deg_to_rad(pitch)), here + turn * Vector3(0.0, ray * sin(angle), ray * cos(angle)))
	# The same as one matrix from the ground to the picture, for the many points that names need.
	var into := camera.transform.affine_inverse()
	var zoom := s.y * 0.5 / half
	var sides: Array[Vector3] = []
	for v: Vector3 in [into.basis.x, into.basis.z, into.origin]:
		sides.append(Vector3(v.x * zoom - v.z * s.x * 0.5, -v.y * zoom - v.z * s.y * 0.5, -v.z))
	_ground = Basis(sides[0], sides[1], sides[2])


## From the ground to the picture: times (x - origin.x, z - origin.y, 1) it gives the point in the picture
## times how far off it is, and how far off it is, which is below nearest() behind the camera.
func ground() -> Basis:
	if tilted:
		return _ground
	var across := Vector2(1.0 / mpp, 0.0).rotated(-heading)
	var down := Vector2(0.0, 1.0 / mpp).rotated(-heading)
	var at := to_screen(_origin.x, _origin.y)
	return Basis(Vector3(across.x, across.y, 0.0), Vector3(down.x, down.y, 0.0), Vector3(at.x, at.y, 1.0))


func nearest() -> float:
	return camera.near if tilted else 0.0


func origin() -> Vector2:
	return _origin


## The part of the world in view, as a box.
func seen() -> Rect2:
	var s := size_in_points()
	var box := Rect2(to_world(Vector2.ZERO), Vector2.ZERO)
	for p: Vector2 in [Vector2(s.x, 0.0), Vector2(0.0, s.y), s]:
		box = box.expand(to_world(p))
	return box


## Where a place in the world is in the picture, in interface points from its top left corner.
func to_screen(wx: float, wz: float, y: float = 0.0) -> Vector2:
	if not tilted:
		var rel := Vector2(wx - centre_x, wz - centre_z).rotated(-heading) / mpp
		return size_in_points() * 0.5 + rel
	if y != 0.0:
		return camera.unproject_position(Vector3(wx - _origin.x, y, wz - _origin.y)) / points
	var p := _ground * Vector3(wx - _origin.x, wz - _origin.y, 1.0)
	return Vector2(p.x, p.y) / (p.z if absf(p.z) > 0.0001 else 0.0001)


func in_front(wx: float, wz: float) -> bool:
	return not tilted or (_ground * Vector3(wx - _origin.x, wz - _origin.y, 1.0)).z >= camera.near


## The place in the world under a point of the picture.
func to_world(at: Vector2) -> Vector2:
	if not tilted:
		return Vector2(centre_x, centre_z) + ((at - size_in_points() * 0.5) * mpp).rotated(heading)
	var from := camera.project_ray_origin(at * points)
	var way := camera.project_ray_normal(at * points)
	var t := minf(from.y / maxf(-way.y, 0.02), camera.far)
	return Vector2(from.x + way.x * t + _origin.x, from.z + way.z * t + _origin.y)


# --- The land, in squares ---

func _choose_land(box: Rect2, dt: float, wishes: Array) -> void:
	# A step of the land to every three or four points.
	var want := clampf(log(mpp * 3.2 / MapStore.FINEST) / log(2.0), 0.0, MapStore.LEVELS - 1)
	if absf(want - _level) > 0.65:
		_level = roundi(want)
	var needed := {}
	var covered := true
	var middle := Vector2(centre_x, centre_z)
	var a := MapStore.land_key(_level, box.position.x, box.position.y)
	var b := MapStore.land_key(_level, box.end.x, box.end.y)
	var side := MapStore.side_of(_level)
	if (b.y - a.y + 1) * (b.z - a.z + 1) > 400:
		return
	for j in range(a.z, b.z + 1):
		for i in range(a.y, b.y + 1):
			var key := Vector3i(_level, i, j)
			needed[key] = true
			var far := maxf(maxf(absf((i + 0.5) * side - middle.x), absf((j + 0.5) * side - middle.y)) / (mpp * 1000.0), 0.0)
			if store.land.has(key):
				_show_land(key)
				if float(_land[key]["shown"]) < 1.0:
					covered = false
				else:
					continue
			else:
				covered = false
				wishes.append([1.0 + far, 0, key])
			# Until it is there, whatever there is that covers the same ground.
			var up := key
			for k in 4:
				up = Vector3i(up.x + 1, up.y >> 1, up.z >> 1)
				if up.x >= MapStore.LEVELS:
					break
				needed[up] = true
				if store.land.has(up):
					_show_land(up)
					if float(_land[up]["shown"]) >= 1.0:
						break
				elif k == 1:
					wishes.append([0.2 + far * 0.5, 0, up]) # a coarse one first: it covers sixteen at once
	for key: Vector3i in _land.keys():
		var l: Dictionary = _land[key]
		if not needed.has(key) and (covered or key.x > _level + 4 or key.x < _level - 2 or not _touches(key, box)):
			(l["node"] as Node3D).queue_free()
			_land.erase(key)
			moved = true
			continue
		if float(l["shown"]) < 1.0:
			_restless = true
			l["shown"] = minf(float(l["shown"]) + dt / FADE, 1.0)
			(l["material"] as ShaderMaterial).set_shader_parameter("shown", l["shown"])
			moved = true


static func _touches(key: Vector3i, box: Rect2) -> bool:
	var side := MapStore.side_of(key.x)
	return box.intersects(Rect2(key.y * side, key.z * side, side, side))


func _show_land(key: Vector3i) -> void:
	var tile: MapStore.Land = store.land[key]
	store.touch(tile)
	if _land.has(key):
		return
	var m := ShaderMaterial.new()
	m.shader = _land_shader
	m.render_priority = clampi(int(ORDER["land"]) + (MapStore.LEVELS - key.x) * 2, -128, 0)
	m.set_shader_parameter("ground", tile.ground)
	m.set_shader_parameter("cover", tile.cover)
	m.set_shader_parameter("base", tile.base)
	m.set_shader_parameter("steps", float(MapStore.STEPS))
	_paint_land(m)
	_scale_land(m)
	var node := MeshInstance3D.new()
	node.mesh = _quad
	node.material_override = m
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_place_land(node, key)
	view.add_child(node)
	# The first picture of all is there at once; what comes later fades in over it.
	var first := _land.is_empty()
	m.set_shader_parameter("shown", 1.0 if first else 0.0)
	_land[key] = {"node": node, "material": m, "shown": 1.0 if first else 0.0}
	moved = true


func _place_land(node: Node3D, key: Vector3i) -> void:
	var side := MapStore.side_of(key.x)
	node.transform = Transform3D(Basis.from_scale(Vector3(side, 1.0, side)), Vector3((key.y + 0.5) * side - _origin.x, 0.0, (key.z + 0.5) * side - _origin.y))


# --- Roads, blocks and buildings, in cells ---

func _choose_pieces(box: Rect2, dt: float, wishes: Array) -> void:
	# Each view stays a little past its limit, so that it does not flicker between two.
	if _tier != MapStore.DETAIL and mpp < 3.4 or _tier == MapStore.COARSE and mpp < 13.0:
		_tier = MapStore.DETAIL if mpp < 3.4 else MapStore.PLAIN
	elif _tier != MapStore.COARSE and mpp > 16.0 or _tier == MapStore.DETAIL and mpp > 4.0:
		_tier = MapStore.COARSE if mpp > 16.0 else MapStore.PLAIN
	var size := MapSource.CELL * (MapStore.REGION if _tier == MapStore.COARSE else 1)
	# A road belongs to one cell but may run through the next.
	var reach := box.grow(MapSource.CELL)
	var needed := {}
	var all_there := true
	for j in range(floori(reach.position.y / size), floori(reach.end.y / size) + 1):
		for i in range(floori(reach.position.x / size), floori(reach.end.x / size) + 1):
			var key := Vector4i(_tier, i, j, 0)
			needed[key] = true
			if store.pieces.has(key):
				_show_piece(key)
				if float(_pieces[key]["shown"]) < 1.0:
					all_there = false
			else:
				all_there = false
				var far := Vector2((i + 0.5) * size - centre_x, (j + 0.5) * size - centre_z).length() / (mpp * 1000.0)
				var beside := not box.intersects(Rect2(i * size, j * size, size, size))
				wishes.append([0.4 + far + (0.5 if beside else 0.0), 1, key])
	for key: Vector4i in _pieces.keys():
		var p: Dictionary = _pieces[key]
		var leaving := not needed.has(key) and (all_there or key.x == _tier)
		var shown := float(p["shown"])
		if leaving and key.x == _tier:
			shown = 0.0 # out of view
		elif leaving:
			shown -= dt / FADE
		elif shown < 1.0:
			shown = minf(shown + dt / FADE, 1.0)
		if shown < 1.0:
			_restless = true
		if shown <= 0.0:
			(p["node"] as Node3D).queue_free()
			_pieces.erase(key)
			moved = true
		elif shown != float(p["shown"]):
			p["shown"] = shown
			(p["node"] as GeometryInstance3D).transparency = 1.0 - shown
			moved = true


func _show_piece(key: Vector4i) -> void:
	var piece: MapStore.Piece = store.pieces[key]
	store.touch(piece)
	if _pieces.has(key):
		return
	var node := MeshInstance3D.new()
	node.mesh = piece.mesh
	for i in piece.layers.size():
		var layer := MapStore.LAYERS[piece.layers[i]]
		node.set_surface_override_material(i, _area if layer == "ground" else (_house if layer == "houses" else _fills[layer]))
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 400.0
	node.transparency = 1.0
	_place(node, piece.origin)
	view.add_child(node)
	_pieces[key] = {"node": node, "shown": 0.02, "origin": piece.origin}
	moved = true


## Says to the store that what is shown is still being looked at.
func _touch_all() -> void:
	for key: Vector3i in _land:
		if store.land.has(key):
			store.touch(store.land[key])
	for key: Vector4i in _pieces:
		if store.pieces.has(key):
			store.touch(store.pieces[key])


# --- Colours and widths ---

static func _mix(pair: Array, t: float) -> Color:
	return Color(String(pair[0])).lerp(Color(String(pair[1])), t)


func _recolour() -> void:
	_drawn_night = night
	var fill := PackedColorArray()
	var rim := PackedColorArray()
	for l: Array in LINES:
		fill.append(Color(String(l[0][0])).lerp(Color(String(l[1][0])), night))
		rim.append(Color(String(l[0][1])).lerp(Color(String(l[1][1])), night))
	for i in range(0, _line_materials.size(), 2):
		_line_materials[i].set_shader_parameter("colours", rim)
		_line_materials[i + 1].set_shader_parameter("colours", fill)
	_route_material.set_shader_parameter("gone_colour", Color("b9b4aa").lerp(Color("59606a"), night))
	_route_rim.set_shader_parameter("gone_colour", Color("ffffff").lerp(Color("1a1f26"), night))
	var grounds := PackedColorArray()
	for g: Array in GROUNDS:
		grounds.append(_mix(g, night))
	_area.set_shader_parameter("colours", grounds)
	var blocks := PackedColorArray()
	for g: Array in HOUSES:
		blocks.append(_mix(g, night))
	_house.set_shader_parameter("colours", blocks)
	_house.set_shader_parameter("edge_colour", Color("a89c88").lerp(Color("5a6673"), night))
	_env.background_color = _mix(LAND["grass"], night)
	for key: Vector3i in _land:
		_paint_land(_land[key]["material"])
	for m in _materials:
		m.set_shader_parameter("haze", _haze())
	moved = true


func _haze() -> Color:
	return Color("dfe8ec").lerp(Color("141a21"), night)


func _paint_land(m: ShaderMaterial) -> void:
	for name: String in LAND:
		m.set_shader_parameter(name, _mix(LAND[name], night))
	m.set_shader_parameter("shade", Color("6f7a86", 0.5).lerp(Color("05080c", 0.62), night))
	m.set_shader_parameter("glow", Color("fffdf2", 0.55).lerp(Color("5a6b7c", 0.26), night))
	m.set_shader_parameter("haze", _haze())


## A value from one of the tables above at the present zoom.
static func at_zoom(row: Array, metres: float) -> float:
	for i in range(1, ZOOMS.size()):
		if metres < ZOOMS[i]:
			var t := clampf(log(metres / ZOOMS[i - 1]) / log(ZOOMS[i] / ZOOMS[i - 1]), 0.0, 1.0)
			return lerpf(float(row[i - 1]), float(row[i]), t)
	return float(row[ZOOMS.size() - 1])


func _rescale() -> void:
	_drawn_mpp = mpp
	var least := PackedFloat32Array()
	var shown := PackedFloat32Array()
	var rim := PackedFloat32Array()
	for i in LEAST.size():
		least.append(at_zoom(LEAST[i], mpp))
		shown.append(at_zoom(SHOWN[i], mpp))
		rim.append(float(RIM[i]) * clampf(1.25 - log(maxf(mpp, 1.0)) * 0.16, 0.55, 1.2))
	for m in _line_materials:
		m.set_shader_parameter("least", least)
		m.set_shader_parameter("shown", shown)
		m.set_shader_parameter("rim", rim)
		m.set_shader_parameter("dash", pow(2.0, roundf(log(mpp * 12.0) / log(2.0))))
	_house.set_shader_parameter("shown", (1.0 - smoothstep(2.6, 3.6, mpp)) if houses else 0.0)
	_house.set_shader_parameter("tall", 0.3)
	for m in _materials:
		_scale_common(m, points != _drawn_points)
	for key: Vector3i in _land:
		_scale_land(_land[key]["material"], points != _drawn_points)
	_drawn_points = points


func _scale_common(m: ShaderMaterial, all: bool) -> void:
	m.set_shader_parameter("mpp", mpp / points)
	if all:
		m.set_shader_parameter("unit", points)
		m.set_shader_parameter("flat_view", not tilted)
	if not tilted:
		return # no haze from above
	var depth := mpp * size_in_points().y / (2.0 * tan(deg_to_rad(camera.fov * 0.5)))
	m.set_shader_parameter("haze_from", depth * 1.55)
	m.set_shader_parameter("haze_to", depth * 3.1)


## Metres between contour lines at a zoom, and how strongly they show.
static func contours(metres: float) -> Vector2:
	for pair: Array in [[1.6, 5.0], [4.0, 10.0], [9.0, 20.0], [20.0, 50.0], [45.0, 100.0]]:
		if metres < float(pair[0]):
			return Vector2(float(pair[1]), 0.55)
	return Vector2(200.0, 0.0)


func _scale_land(m: ShaderMaterial, all: bool = true) -> void:
	_scale_common(m, all)
	if tilted and not all:
		return
	var c := contours(mpp)
	m.set_shader_parameter("contour", 0.0 if tilted else c.x)
	m.set_shader_parameter("contour_strength", c.y)
	m.set_shader_parameter("relief", 1.0)
