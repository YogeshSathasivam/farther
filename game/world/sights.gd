class_name Sights
extends Landmarks
## The small places to find beside a road: viewpoints, lighthouses, chapels, castle
## ruins, stone circles, cafes, wind farms and radio masts. The generator chooses
## where each would stand (world_sites.cpp); here they are built.

# Uses of the building kit, in the order of BuildingKit.use_names(), and a layer of the roof sheet.
const HOUSE := 0
const CAFE_HOUSE := 26
const SLATE := 0
const VIEW := 10
const LIGHTHOUSE := 11
const CHAPEL := 12
const CASTLE := 13
const STONES := 14
const CAFE := 15
const WIND := 16
const MAST := 17
const KINDS := {VIEW: "Viewpoint", LIGHTHOUSE: "Lighthouse", CHAPEL: "Chapel", CASTLE: "Castle ruin", STONES: "Stone circle", CAFE: "Cafe", WIND: "Wind farm", MAST: "Radio mast"}
const TALL := [LIGHTHOUSE, WIND, MAST] # seen from far away
const WHITE := Color(0.8, 0.79, 0.76)
const RED := Color(0.5, 0.05, 0.035)
const TIMBER := Color(0.2, 0.125, 0.07)
const STEEL := Color(0.42, 0.43, 0.44)

var _spots: Dictionary = {} # road key -> the places along it
var _stone: ShaderMaterial
var _beam: StandardMaterial3D
var _beacon: StandardMaterial3D
var _rotor: Mesh
var _turning: Array = [] # [node, radians a second]
var _beams: Array = []


func _ready() -> void:
	super()
	_stone = ShaderMaterial.new()
	_stone.shader = load("res://game/shaders/tunnel.gdshader")
	for part: String in ["walls_tex", "walls_nm"]:
		_stone.set_shader_parameter(part, load("res://assets/buildings/walls_%s.jpg" % ["albedo" if part == "walls_tex" else "normal"]))
	_beam = StandardMaterial3D.new()
	_beam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam.vertex_color_use_as_albedo = true
	_beam.disable_fog = true
	_beacon = StandardMaterial3D.new()
	_beacon.albedo_color = Color(0.4, 0.02, 0.01)
	_beacon.emission_enabled = true
	_beacon.emission = Color(1.0, 0.08, 0.04)
	_rotor = _make_rotor()


## The places on the roads now loaded, nearest first, as Landmarks.near gives them, with "id",
## the number that stays the same for ever.
func near(wx: float, wz: float) -> Array:
	var out: Array = []
	for key: Vector3i in _spots:
		for s: Dictionary in _spots[key]:
			out.append({"kind": s["kind"], "name": KINDS[s["kind"]], "key": key, "id": s["salt"], "x": s["x"], "z": s["z"], "y": s["y"],
				"gate_x": float(s["x"]) + float(s["vx"]) * float(s["road_v"]), "gate_z": float(s["z"]) + float(s["vz"]) * float(s["road_v"]),
				"dist": Vector2(float(s["x"]) - wx, float(s["z"]) - wz).length()})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return out


## Whether a place is built and can be seen.
func stands(id: int) -> bool:
	return _built.get(id) != null


## The middles of the rotors of a wind farm, in the world's own metres.
func hubs(id: int) -> Array:
	var out: Array = []
	if stands(id):
		for child in (_built[id] as Node).get_children():
			if child is MeshInstance3D and (child as MeshInstance3D).mesh == _rotor:
				out.append((child as Node3D).global_position + Vector3(world.origin_x, 0.0, world.origin_z))
	return out


func inside(_wx: float, _wz: float) -> Dictionary:
	return {}


func refresh() -> void:
	for key: Vector3i in _spots.keys():
		if not world.roads.roads.has(key):
			_spots.erase(key)
	for key: Vector3i in world.roads.roads:
		if key.z < 8 and not _spots.has(key): # the rest are streets
			_spots[key] = []
			if world.sync_loading:
				_spots[key] = world.gen.get_spots(key.x, key.y, key.z)
			else:
				world.jobs.add(950.0, world.gen.get_spots.bind(key.x, key.y, key.z), _learn_spots.bind(key))
	var wanted := {}
	for key: Vector3i in _spots:
		for s: Dictionary in _spots[key]:
			var id: int = s["salt"]
			var d := Vector2(float(s["x"]) - world.focus_x, float(s["z"]) - world.focus_z).length()
			var reach := 4200.0 if int(s["kind"]) in TALL else 1500.0
			if d < reach * (1.12 if _built.has(id) else 1.0):
				wanted[id] = true
				if not _built.has(id):
					_built[id] = null
					if world.sync_loading:
						_deliver(_work(s), id)
					else:
						world.jobs.add(d * 0.5 if d >= 120.0 else 0.0, _work.bind(s), _deliver.bind(id))
	for id: int in _built.keys():
		if not wanted.has(id):
			if _built[id] != null:
				(_built[id] as Node).queue_free()
			_built.erase(id)
	_turning = _turning.filter(func(t: Array) -> bool: return is_instance_valid(t[0]))
	_beams = _beams.filter(func(b: Variant) -> bool: return is_instance_valid(b))


func _learn_spots(spots: Array, key: Vector3i) -> void:
	if _spots.has(key):
		_spots[key] = spots


func _process(dt: float) -> void:
	super(dt)
	var air: Atmosphere = world.atmosphere
	var wind := 5.0
	var dark := 0.0
	if air != null:
		wind = clampf(air.wind.length(), 0.0, 14.0)
		dark = 1.0 - clampf(air.daylight * 1.4, 0.0, 1.0)
	for t: Array in _turning:
		if is_instance_valid(t[0]):
			(t[0] as Node3D).rotate_object_local(Vector3.BACK, dt * float(t[1]) * (0.15 + 0.14 * wind))
	for b: Variant in _beams:
		if is_instance_valid(b):
			(b as Node3D).visible = dark > 0.05
			(b as Node3D).rotate_y(dt * 0.75)
	_beam.albedo_color = Color(1.0, 0.95, 0.8, 0.5 * dark)
	_beacon.emission_energy_multiplier = (6.0 if fmod(Time.get_ticks_msec() * 0.001, 2.4) < 1.3 else 0.2) * (0.15 + 0.85 * dark)


# ---------- building ----------

func _work(s: Dictionary) -> Dictionary:
	var kit := Kit.new(int(s["salt"]))
	var stone := Tunnels.Shell.new()
	var kind := int(s["kind"])
	var front := -float(s["half_v"])
	var y0 := float(s["road_y"]) - float(s["y"]) - 0.03
	var z0 := float(s["road_v"]) - 0.4
	if kind == VIEW or kind == CAFE:
		# Open to the road all along.
		var wide := float(s["half_u"]) - 2.0
		var level := front + 6.0 # up to here it slopes gently from the road's height to its own
		_drive(kit, s, y0, z0, level, wide, wide, 12, PLAIN)
		kit.slab(-wide, wide, level, 4.4 if kind == VIEW else front + 12.0, PLAIN)
	else:
		_drive(kit, s, y0, z0, front, 5.2, 2.6, 4, TRAP)
		kit.slab(-8.5, 8.5, front, front + 9.5, TRAP)
	var extra := {"turning": [], "beams": [], "beacons": [], "rocks": PackedFloat32Array()}
	match kind:
		VIEW:
			_view(kit, stone, front)
		LIGHTHOUSE:
			_lighthouse(kit, stone, extra, front)
		CHAPEL:
			_chapel(kit, stone, front)
		CASTLE:
			_castle(kit, stone, extra)
		STONES:
			_circle(kit, extra)
		CAFE:
			_cafe(kit, front)
		WIND:
			_wind_farm(kit, extra, s, front)
		MAST:
			_mast(kit, extra)
	var out := {"site": s, "extra": extra, "tyres": kit.tyres, "barriers": kit.barriers, "boxes": kit.boxes, "texts": kit.texts, "roofs": kit.roofs.arrays()}
	if not kit.lots.is_empty():
		var built: Array = []
		for lod in 3:
			built.append(BuildingKit.new().build_all(kit.lots, [], 0.0, 0.0, lod))
		out["built"] = built
	for part: Array in [["paving", kit.paving], ["paint", kit.paint], ["metal", kit.metal], ["glow", kit.glow]]:
		out[part[0]] = (part[1] as SurfaceTool).commit()
	if kind in [VIEW, LIGHTHOUSE, CHAPEL, CASTLE]: # the others have no masonry
		stone.st.generate_tangents()
	out["stone"] = stone.st.commit()
	for part: Array in [["faces", kit.faces], ["trap_faces", kit.trap_faces]]:
		if not (part[1] as PackedVector3Array).is_empty():
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(part[1])
			out[part[0]] = shape
	return out


func _deliver(result: Dictionary, key: Variant) -> void:
	super(result, key)
	var node: Node3D = _built.get(key)
	if node == null:
		return
	var s: Dictionary = result["site"]
	var kind := int(s["kind"])
	var far := 5200.0 if kind in TALL else 1700.0
	var mesh: ArrayMesh = result["stone"]
	if mesh != null and mesh.get_surface_count() > 0:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = _stone
		node.add_child(mi)
	for child in node.get_children():
		if child is MeshInstance3D and (child as MeshInstance3D).visibility_range_end <= 0.0:
			(child as MeshInstance3D).visibility_range_end = far
	var extra: Dictionary = result["extra"]
	for t: Transform3D in extra["turning"]:
		var mi := MeshInstance3D.new()
		mi.mesh = _rotor
		mi.material_override = _paint
		mi.transform = t
		mi.visibility_range_end = far
		mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		node.add_child(mi)
		mi.rotate_object_local(Vector3.BACK, float(int(s["salt"]) % 100) + t.origin.x)
		_turning.append([mi, 1.0])
	for p: Vector3 in extra["beams"]:
		var mi := MeshInstance3D.new()
		mi.mesh = _make_beam()
		mi.material_override = _beam
		mi.position = p
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = far
		mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		node.add_child(mi)
		_beams.append(mi)
	for p: Vector3 in extra["beacons"]:
		var mi := MeshInstance3D.new()
		var ball := SphereMesh.new()
		ball.radius = 0.35
		ball.height = 0.7
		ball.radial_segments = 8
		ball.rings = 4
		mi.mesh = ball
		mi.material_override = _beacon
		mi.position = p
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
	var rocks: PackedFloat32Array = extra["rocks"]
	if not rocks.is_empty() and world.scatter != null and not (world.scatter as Scatter).rock_meshes.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = (world.scatter as Scatter).rock_meshes[0]
		mm.instance_count = rocks.size() / 12
		mm.buffer = rocks
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.visibility_range_end = far
		node.add_child(mmi)


# ---------- parts ----------

## How high the land is drawn at a place in the world: it is made of squares of two metres, which
## stand above the true ground wherever that is hollow.
func _drawn_height(at: Vector2) -> float:
	var g := (at / 2.0).floor() * 2.0
	var f := (at - g) / 2.0
	var a := world.gen.surface_at(g.x, g.y)[6]
	var b := world.gen.surface_at(g.x + 2.0, g.y)[6]
	var c := world.gen.surface_at(g.x, g.y + 2.0)[6]
	var d := world.gen.surface_at(g.x + 2.0, g.y + 2.0)[6]
	return maxf(lerpf(a, d, minf(f.x, f.y)) + (b - a if f.x > f.y else c - a) * absf(f.x - f.y), lerpf(lerpf(a, b, f.x), lerpf(c, d, f.x), f.y))


## The way in from the road, laid on the ground as it lies: wide0 to each side where it leaves the road, wide1 at the gate.
func _drive(kit: Kit, s: Dictionary, y0: float, z0: float, z1: float, wide0: float, wide1: float, across: int, kind: int) -> void:
	var x := Vector2(float(s["ux"]), float(s["uz"])) * _hand(s)
	var z := Vector2(float(s["vx"]), float(s["vz"]))
	var rows := maxi(4, int((z1 - z0) / 1.6))
	var last: Array[Vector3] = []
	for r in range(-1, rows + 1):
		# One more in front dips under the road's edge, which may bend away from it.
		var t := maxf(float(r) / rows, 0.0)
		var row: Array[Vector3] = []
		var wide := lerpf(wide0, wide1, smoothstep(0.0, 0.3, t))
		for c in across + 3:
			# One more at each side dips into the ground.
			var u := clampf((c - 1.0) / across, 0.0, 1.0) * 2.0 - 1.0
			var rim := c == 0 or c == across + 2
			var p := Vector3(u * wide + (1.4 * signf(u) if rim else 0.0), lerpf(y0, 0.0, t), lerpf(z0, z1, t) - (1.0 if r < 0 else 0.0))
			var at := Vector2(float(s["x"]), float(s["z"])) + x * p.x + z * p.z
			if r < rows:
				var lies := _drawn_height(at) - float(s["y"])
				# At the road's edge it meets the road, which may be climbing.
				p.y = lies - 0.15 if r < 0 else (lies + 0.08 if r == 0 else maxf(p.y, lies + 0.05))
			if rim:
				p.y -= 0.3
			row.append(p)
		if r >= 0:
			for c in across + 2:
				var q := [last[c], last[c + 1], row[c + 1], row[c]]
				kit.pave(q, [last[c].x, last[c + 1].x, row[c + 1].x, row[c].x], [last[c].z, last[c].z, row[c].z, row[c].z], kind, maxf(wide, 5.0))
		last = row

## A block of masonry; uv in metres so that the stones keep their size.
static func _masonry(stone: Tunnels.Shell, at: Transform3D, size: Vector3) -> void:
	var h := size * 0.5
	var tone := Color(1.0, 0.0, 0.0)
	for axis in 3:
		for way: float in [-1.0, 1.0]:
			if axis == 1 and way < 0.0:
				continue
			var n := Vector3.ZERO
			n[axis] = way
			var u := 2 if axis == 0 else 0
			var v := 2 if axis == 1 else 1
			var p: Array = []
			var uv: Array = []
			for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var c := Vector3.ZERO
				c[axis] = h[axis] * way
				c[u] = h[u] * q.x
				c[v] = h[v] * q.y
				p.append(at * c)
				uv.append(Vector2(c[u] + at.origin.x + at.origin.z, c[v] + at.origin.y))
			var turned := (at.basis * n).normalized()
			stone.quad(p, [turned, turned, turned, turned], uv, [tone, tone, tone, tone], false)


## A round wall with a top of any shape: tops has a height for each corner. from..to in corners of `sides`.
static func _round_wall(stone: Tunnels.Shell, at: Vector3, r_foot: float, r_top: float, thick: float, tops: PackedFloat32Array, hollow: bool) -> void:
	var sides := tops.size()
	var tone := Color(1.0, 0.0, 0.0)
	for k in sides:
		var a := TAU * k / sides
		var b := TAU * (k + 1) / sides
		var da := Vector3(cos(a), 0.0, sin(a))
		var db := Vector3(cos(b), 0.0, sin(b))
		var ta := tops[k]
		var tb := tops[(k + 1) % sides]
		var all := [tone, tone, tone, tone]
		var reach := TAU * r_foot / sides
		stone.quad([at + da * r_foot - Vector3.UP, at + db * r_foot - Vector3.UP, at + db * r_top + Vector3.UP * tb, at + da * r_top + Vector3.UP * ta], [da, db, db, da], [Vector2(k * reach, -1.0), Vector2((k + 1) * reach, -1.0), Vector2((k + 1) * reach, tb), Vector2(k * reach, ta)], all, false)
		if hollow:
			var ia := r_top - thick
			stone.quad([at + da * ia, at + db * ia, at + db * ia + Vector3.UP * tb, at + da * ia + Vector3.UP * ta], [-da, -db, -db, -da], [Vector2(k * reach, 0.0), Vector2((k + 1) * reach, 0.0), Vector2((k + 1) * reach, tb), Vector2(k * reach, ta)], all, false)
			stone.quad([at + da * r_top + Vector3.UP * ta, at + db * r_top + Vector3.UP * tb, at + db * ia + Vector3.UP * tb, at + da * ia + Vector3.UP * ta], [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP], [Vector2(k * reach, 0.0), Vector2((k + 1) * reach, 0.0), Vector2((k + 1) * reach, thick), Vector2(k * reach, thick)], all, false)


static func _bench(kit: Kit, at: Transform3D) -> void:
	for z: float in [-0.17, 0.0, 0.17]:
		kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.46, z)), Vector3(1.7, 0.05, 0.14), TIMBER)
	for y: float in [0.66, 0.84]:
		kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(0.0, y, -0.27)), Vector3(1.7, 0.12, 0.04), TIMBER)
	for x: float in [-0.7, 0.7]:
		kit.block(kit.metal, at * Transform3D(Basis.IDENTITY, Vector3(x, 0.22, 0.0)), Vector3(0.06, 0.44, 0.42), Color(0.06, 0.06, 0.065))
		kit.block(kit.metal, at * Transform3D(Basis.IDENTITY, Vector3(x, 0.66, -0.25)), Vector3(0.06, 0.5, 0.05), Color(0.06, 0.06, 0.065))
	kit.boxes.append([at * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.45, 0.0)), Vector3(1.7, 0.9, 0.6)])


static func _board(kit: Kit, at: Transform3D) -> void:
	for x: float in [-0.5, 0.5]:
		kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(x, 0.45, 0.0)), Vector3(0.09, 0.95, 0.09), TIMBER)
	var tilt := at * Transform3D(Basis(Vector3.RIGHT, -0.75), Vector3(0.0, 0.98, 0.0))
	kit.block(kit.paint, tilt, Vector3(1.3, 0.8, 0.05), Color(0.13, 0.2, 0.16))
	kit.block(kit.paint, tilt * Transform3D(Basis.IDENTITY, Vector3(-0.28, 0.06, 0.03)), Vector3(0.6, 0.55, 0.01), Color(0.5, 0.6, 0.62))
	for k in 5:
		kit.block(kit.paint, tilt * Transform3D(Basis.IDENTITY, Vector3(0.33, 0.24 - k * 0.11, 0.03)), Vector3(0.46, 0.035, 0.01), Color(0.7, 0.7, 0.64))


static func _telescope(kit: Kit, at: Transform3D) -> void:
	var grey := Color(0.16, 0.2, 0.24)
	kit.loft(kit.metal, [[Vector3(0, 0, 0), 0.2, 0.2, grey], [Vector3(0, 0.06, 0), 0.2, 0.2, grey], [Vector3(0, 0.1, 0), 0.07, 0.07, grey], [Vector3(0, 1.2, 0), 0.06, 0.06, grey]], at, 12)
	kit.block(kit.metal, at * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.22, 0.0)), Vector3(0.2, 0.16, 0.16), Color(0.3, 0.32, 0.33))
	for x: float in [-0.085, 0.085]:
		kit.loft(kit.metal, [[Vector3(x, 1.42, -0.3), 0.04, 0.04, Color(0.03, 0.03, 0.03)], [Vector3(x, 1.42, -0.18), 0.055, 0.055, grey], [Vector3(x, 1.42, 0.16), 0.08, 0.08, grey], [Vector3(x, 1.42, 0.3), 0.095, 0.095, grey]], at, 12)
	kit.block(kit.metal, at * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.42, 0.0)), Vector3(0.14, 0.09, 0.26), grey)
	kit.boxes.append([at * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.7, 0.0)), Vector3(0.3, 1.4, 0.3)])


static func _bays(kit: Kit, x0: float, x1: float, z0: float, z1: float) -> void:
	var count := int((x1 - x0) / 2.7)
	for k in count + 1:
		kit.block(kit.paint, Transform3D(Basis.IDENTITY, Vector3(x0 + k * 2.7, 0.006, (z0 + z1) * 0.5)), Vector3(0.1, 0.01, z1 - z0), Color(0.62, 0.62, 0.6))


# ---------- the places ----------

func _view(kit: Kit, stone: Tunnels.Shell, _front: float) -> void:
	_bays(kit, -20.0, 20.0, -0.9, 4.1)
	# A railing over a low wall, along the drop and round both ends.
	var line := [Vector3(-23.0, 0.0, -1.0), Vector3(-23.0, 0.0, 7.0), Vector3(23.0, 0.0, 7.0), Vector3(23.0, 0.0, -1.0)]
	for k in 3:
		var a: Vector3 = line[k]
		var b: Vector3 = line[k + 1]
		var way := (b - a).normalized()
		var long := a.distance_to(b)
		var turn := Basis(way, Vector3.UP, way.cross(Vector3.UP))
		_masonry(stone, Transform3D(turn, (a + b) * 0.5 + Vector3.UP * 0.05), Vector3(long + 0.4, 0.8, 0.42))
		kit.boxes.append([Transform3D(turn, (a + b) * 0.5 + Vector3.UP * 0.5), Vector3(long, 1.2, 0.4)])
		var posts := int(long / 2.0)
		for q in posts + 1:
			kit.pole(kit.metal, a + way * (long * q / posts) + Vector3.UP * 0.4, a + way * (long * q / posts) + Vector3.UP * 1.1, 0.025, STEEL)
		for y: float in [0.78, 1.1]:
			kit.pole(kit.metal, a + Vector3.UP * y, b + Vector3.UP * y, 0.028, STEEL)
	_telescope(kit, Transform3D(Basis.IDENTITY, Vector3(-4.0, 0.0, 6.2)))
	if kit.rng.randf() < 0.6:
		_telescope(kit, Transform3D(Basis(Vector3.UP, 0.4), Vector3(9.0, 0.0, 6.2)))
	_board(kit, Transform3D(Basis(Vector3.UP, PI), Vector3(2.5, 0.0, 6.1)))
	for x: float in [-13.0, -9.5, 14.5]:
		_bench(kit, Transform3D(Basis.IDENTITY, Vector3(x, 0.0, 5.6)))
	kit.loft(kit.metal, [[Vector3(18.5, 0.0, 5.9), 0.24, 0.24, Color(0.05, 0.12, 0.07)], [Vector3(18.5, 0.85, 5.9), 0.27, 0.27, Color(0.05, 0.12, 0.07)], [Vector3(18.5, 0.95, 5.9), 0.1, 0.1, Color(0.04, 0.09, 0.05)]], Transform3D.IDENTITY, 14)


func _lighthouse(kit: Kit, stone: Tunnels.Shell, extra: Dictionary, front: float) -> void:
	var high := kit.rng.randf_range(19.0, 29.0)
	var at := Transform3D(Basis.IDENTITY, Vector3(kit.rng.randf_range(-3.0, 3.0), 0.0, 6.5))
	var bands := kit.rng.randi() % 3 # all white, broad rings, or a red top
	var tone := RED if kit.rng.randf() < 0.7 else Color(0.04, 0.05, 0.07)
	_round_wall(stone, at.origin, 4.3, 4.1, 0.5, PackedFloat32Array([1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1, 1.1]), false)
	kit.loft(kit.paint, [[Vector3(0, 1.08, 0), 4.1, 4.1, Color(0.4, 0.39, 0.36)], [Vector3(0, 1.1, 0), 3.0, 3.0, Color(0.4, 0.39, 0.36)]], at, 24)
	var steps := 5
	for k in steps:
		var ya := lerpf(1.1, high, float(k) / steps)
		var yb := lerpf(1.1, high, float(k + 1) / steps)
		var ra := lerpf(3.0, 1.9, pow(float(k) / steps, 0.8))
		var rb := lerpf(3.0, 1.9, pow(float(k + 1) / steps, 0.8))
		var c := tone if (bands == 1 and k % 2 == 1) or (bands == 2 and k == steps - 1) else WHITE
		kit.loft(kit.paint, [[Vector3(0, ya, 0), ra, ra, c], [Vector3(0, yb, 0), rb, rb, c]], at, 28)
		if k > 0:
			kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(0.0, ya + 1.2, -(ra + rb) * 0.5 + 0.06)), Vector3(0.6, 1.1, 0.3), Color(0.03, 0.04, 0.05))
	kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(0.0, 2.2, -2.95)), Vector3(1.1, 2.2, 0.3), tone)
	# The gallery, the lamp behind its glass, and the cap.
	var top := Vector3(0, high, 0)
	kit.loft(kit.paint, [[top, 1.9, 1.9, WHITE], [top + Vector3(0, 0.5, 0), 2.7, 2.7, WHITE], [top + Vector3(0, 0.7, 0), 2.7, 2.7, tone], [top + Vector3(0, 0.71, 0), 1.4, 1.4, tone]], at, 28)
	for k in 14:
		var d := Vector3(cos(TAU * k / 14.0), 0.0, sin(TAU * k / 14.0)) * 2.6
		var e := Vector3(cos(TAU * (k + 1) / 14.0), 0.0, sin(TAU * (k + 1) / 14.0)) * 2.6
		kit.pole(kit.metal, at * (top + d + Vector3(0, 0.7, 0)), at * (top + d + Vector3(0, 1.75, 0)), 0.025, STEEL)
		for y: float in [1.25, 1.75]:
			kit.pole(kit.metal, at * (top + d + Vector3(0, y, 0)), at * (top + e + Vector3(0, y, 0)), 0.02, STEEL)
	kit.loft(kit.glow, [[top + Vector3(0, 1.2, 0), 0.55, 0.55, Color.WHITE], [top + Vector3(0, 2.4, 0), 0.55, 0.55, Color.WHITE]], at, 14)
	for k in 10:
		var d := Vector3(cos(TAU * k / 10.0), 0.0, sin(TAU * k / 10.0)) * 1.35
		kit.pole(kit.metal, at * (top + d + Vector3(0, 0.7, 0)), at * (top + d + Vector3(0, 2.9, 0)), 0.04, tone)
	kit.loft(kit.paint, [[top + Vector3(0, 2.88, 0), 1.6, 1.6, tone], [top + Vector3(0, 3.05, 0), 1.6, 1.6, tone], [top + Vector3(0, 3.7, 0), 1.0, 1.0, tone], [top + Vector3(0, 4.1, 0), 0.2, 0.2, tone], [top + Vector3(0, 5.2, 0), 0.03, 0.03, tone]], at, 24)
	(extra["beams"] as Array).append(at * (top + Vector3(0, 1.8, 0)))
	kit.boxes.append([Transform3D(Basis.IDENTITY, at.origin + Vector3.UP * high * 0.5), Vector3(5.6, high, 5.6)])
	# The keeper's house.
	kit.building(Vector3(-12.0, 0.02, 2.0), HOUSE, Vector2(10.0, 8.0), PI)
	_wall_round(kit, stone, float(18.0), front, 15.5)


## A low field wall round a yard, with a gap at the drive.
func _wall_round(kit: Kit, stone: Tunnels.Shell, wide: float, z0: float, z1: float) -> void:
	for run: Array in [[Vector3(-wide, 0, z0), Vector3(-4.5, 0, z0)], [Vector3(4.5, 0, z0), Vector3(wide, 0, z0)], [Vector3(-wide, 0, z0), Vector3(-wide, 0, z1)], [Vector3(wide, 0, z0), Vector3(wide, 0, z1)], [Vector3(-wide, 0, z1), Vector3(wide, 0, z1)]]:
		var a: Vector3 = run[0]
		var b: Vector3 = run[1]
		var way := (b - a).normalized()
		var turn := Basis(way, Vector3.UP, way.cross(Vector3.UP))
		_masonry(stone, Transform3D(turn, (a + b) * 0.5 + Vector3.UP * 0.2), Vector3(a.distance_to(b) + 0.4, 1.5, 0.45))
		kit.boxes.append([Transform3D(turn, (a + b) * 0.5 + Vector3.UP * 0.4), Vector3(a.distance_to(b), 1.2, 0.45)])


func _chapel(kit: Kit, stone: Tunnels.Shell, front: float) -> void:
	var w := 6.4
	var long := 11.5
	var eaves := 4.4
	var ridge := eaves + 3.4
	var mid := Vector3(1.0, 0.0, 5.0)
	var tone := Color(1.0, 0.0, 0.0)
	var glass := Color(0.035, 0.05, 0.07)
	# Nave: side walls and gables, its door towards the road.
	for e: float in [-1.0, 1.0]:
		_masonry(stone, Transform3D(Basis.IDENTITY, mid + Vector3(e * w * 0.5, eaves * 0.5 - 0.3, 0.0)), Vector3(0.6, eaves + 0.6, long))
		var z := mid.z + e * long * 0.5
		var n := Vector3(0.0, 0.0, e)
		var hw := w * 0.5 + 0.3
		stone.quad([Vector3(mid.x - hw, -0.6, z), Vector3(mid.x + hw, -0.6, z), Vector3(mid.x + hw, eaves, z), Vector3(mid.x - hw, eaves, z)], [n, n, n, n], [Vector2(-hw, -0.6), Vector2(hw, -0.6), Vector2(hw, eaves), Vector2(-hw, eaves)], [tone, tone, tone, tone], false)
		stone.quad([Vector3(mid.x - hw, eaves, z), Vector3(mid.x + hw, eaves, z), Vector3(mid.x + 0.3, ridge + 0.3, z), Vector3(mid.x - 0.3, ridge + 0.3, z)], [n, n, n, n], [Vector2(-hw, eaves), Vector2(hw, eaves), Vector2(0.3, ridge), Vector2(-0.3, ridge)], [tone, tone, tone, tone], false)
		# The roof.
		var out := w * 0.5 + 0.75
		var drop := eaves - 0.25
		var slope := Vector3(ridge - drop, out, 0.0).normalized() * Vector3(e, 1.0, 1.0)
		var run := Vector2(out, ridge - drop).length()
		kit.roofs.quad(mid + Vector3(e * out, drop, -long * 0.5 - 0.35), mid + Vector3(e * out, drop, long * 0.5 + 0.35), mid + Vector3(0.0, ridge + 0.05, long * 0.5 + 0.35), mid + Vector3(0.0, ridge + 0.05, -long * 0.5 - 0.35), slope, Vector2(0.0, 0.0), Vector2(long + 0.7, 0.0), Vector2(long + 0.7, run), Vector2(0.0, run), Color(1.0, 1.0, 1.05), Vector4(SLATE, 0.0, 0.0, 0.0))
		# Narrow windows with pale surrounds and round heads.
		for k in 3:
			var p := mid + Vector3(e * (w * 0.5 + 0.31), 2.5, lerpf(-3.7, 3.7, k / 2.0))
			kit.block(kit.paint, Transform3D(Basis.IDENTITY, p), Vector3(0.06, 1.9, 0.95), Color(0.5, 0.47, 0.41))
			kit.block(kit.paint, Transform3D(Basis.IDENTITY, p + Vector3(e * 0.03, 0.0, 0.0)), Vector3(0.05, 1.65, 0.62), glass)
			_disc(kit, p + Vector3(e * 0.055, 0.82, 0.0), Vector3(e, 0.0, 0.0), 0.31, glass)
	# Door, round window, and the bell in its own small gable.
	var face := mid.z - long * 0.5
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, Vector3(mid.x, 1.15, face - 0.02)), Vector3(1.75, 2.6, 0.12), Color(0.5, 0.47, 0.41))
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, Vector3(mid.x, 1.05, face - 0.08)), Vector3(1.25, 2.2, 0.1), Color(0.12, 0.05, 0.03))
	_disc(kit, Vector3(mid.x, 2.15, face - 0.135), Vector3(0, 0, -1), 0.62, Color(0.12, 0.05, 0.03))
	_disc(kit, Vector3(mid.x, 4.9, face - 0.03), Vector3(0, 0, -1), 0.78, Color(0.5, 0.47, 0.41))
	_disc(kit, Vector3(mid.x, 4.9, face - 0.05), Vector3(0, 0, -1), 0.58, glass)
	for x: float in [-0.75, 0.75]:
		_masonry(stone, Transform3D(Basis.IDENTITY, Vector3(mid.x + x, ridge + 1.0, face + 0.3)), Vector3(0.45, 2.3, 0.6))
	_masonry(stone, Transform3D(Basis.IDENTITY, Vector3(mid.x, ridge + 2.3, face + 0.3)), Vector3(2.2, 0.35, 0.75))
	kit.loft(kit.metal, [[Vector3(mid.x, ridge + 0.75, face + 0.3), 0.42, 0.42, Color(0.3, 0.2, 0.08)], [Vector3(mid.x, ridge + 1.05, face + 0.3), 0.3, 0.3, Color(0.3, 0.2, 0.08)], [Vector3(mid.x, ridge + 1.55, face + 0.3), 0.2, 0.2, Color(0.3, 0.2, 0.08)], [Vector3(mid.x, ridge + 2.1, face + 0.3), 0.03, 0.03, Color(0.1, 0.1, 0.1)]], Transform3D.IDENTITY, 14)
	kit.block(kit.metal, Transform3D(Basis.IDENTITY, Vector3(mid.x, ridge + 3.1, face + 0.3)), Vector3(0.09, 1.3, 0.09), Color(0.08, 0.08, 0.08))
	kit.block(kit.metal, Transform3D(Basis.IDENTITY, Vector3(mid.x, ridge + 3.3, face + 0.3)), Vector3(0.7, 0.09, 0.09), Color(0.08, 0.08, 0.08))
	kit.boxes.append([Transform3D(Basis.IDENTITY, mid + Vector3.UP * eaves * 0.5), Vector3(w + 0.6, eaves, long)])
	# Old headstones in the grass, none quite straight.
	for k in 13:
		var side := -1.0 if k % 2 == 0 else 1.0
		var p := Vector3(mid.x + side * kit.rng.randf_range(5.2, 11.5), 0.35, kit.rng.randf_range(0.0, 11.0))
		var turn := Basis.from_euler(Vector3(kit.rng.randf_range(-0.14, 0.14), PI * 0.5 + kit.rng.randf_range(-0.15, 0.15), kit.rng.randf_range(-0.1, 0.1)))
		var tall := kit.rng.randf_range(0.8, 1.25)
		var grey := Color(0.27, 0.27, 0.25) * kit.rng.randf_range(0.75, 1.15)
		kit.block(kit.paint, Transform3D(turn, p), Vector3(0.62, tall, 0.13), grey)
	_wall_round(kit, stone, 13.6, front, 13.0)


static func _disc(kit: Kit, at: Vector3, n: Vector3, r: float, tone: Color) -> void:
	var u := n.cross(Vector3.UP).normalized()
	for k in 9:
		var a := TAU * k / 18.0 * 2.0
		var b := TAU * (k + 0.5) / 18.0 * 2.0
		var c := TAU * (k + 1.0) / 18.0 * 2.0
		kit.face(kit.paint, [at, at + (u * cos(a) + Vector3.UP * sin(a)) * r, at + (u * cos(b) + Vector3.UP * sin(b)) * r, at + (u * cos(c) + Vector3.UP * sin(c)) * r], n, tone)


func _castle(kit: Kit, stone: Tunnels.Shell, extra: Dictionary) -> void:
	# Broken walls between five corners; towers on two of them, one still tall.
	var corners := [Vector3(-7.0, 0, -14.0), Vector3(-22.0, 0, -4.0), Vector3(-16.0, 0, 18.0), Vector3(12.0, 0, 21.0), Vector3(23.0, 0, 3.0), Vector3(7.0, 0, -14.0)]
	for k in corners.size() - 1:
		var a: Vector3 = corners[k]
		var b: Vector3 = corners[k + 1]
		var long := a.distance_to(b)
		var way := (b - a) / long
		var turn := Basis(way, Vector3.UP, way.cross(Vector3.UP))
		var parts := int(long / 1.7)
		var fallen := kit.rng.randf_range(0.2, 0.8)
		for q in parts:
			var t := (q + 0.5) / parts
			var hole := smoothstep(0.05, 0.2, absf(t - fallen))
			var tall := lerpf(0.6, 6.2, hole) + kit.rng.randf_range(-0.9, 0.7)
			if hole > 0.95 and q % 2 == 0 and tall > 5.6:
				tall += 0.9 # a merlon that has stayed up
			var at := Transform3D(turn, a.lerp(b, t) + Vector3.UP * (tall * 0.5 - 0.5))
			_masonry(stone, at, Vector3(long / parts + 0.02, tall + 1.0, 1.5))
			if tall > 1.0:
				kit.boxes.append([at, Vector3(long / parts, tall, 1.5)])
		for r in 9:
			_rock(extra, a.lerp(b, fallen) + Vector3(kit.rng.randf_range(-3.5, 3.5), 0.0, kit.rng.randf_range(-3.5, 3.5)), Vector3(1.0, 0.7, 0.8) * kit.rng.randf_range(0.5, 1.3), kit.rng)
	for tower: Array in [[corners[2], 15.0, 4.6], [corners[4], 7.5, 3.8], [corners[0], 6.0, 2.4], [corners[5], 7.4, 2.4]]:
		var tops := PackedFloat32Array()
		var from := kit.rng.randf() * TAU
		for q in 26:
			var gone := 0.5 + 0.5 * cos(TAU * q / 26.0 + from)
			tops.append(float(tower[1]) * lerpf(1.0, 0.5, gone * gone) + kit.rng.randf_range(-0.5, 0.5))
		_round_wall(stone, tower[0], float(tower[2]) + 0.35, tower[2], 1.1, tops, true)
		kit.boxes.append([Transform3D(Basis.IDENTITY, (tower[0] as Vector3) + Vector3.UP * float(tower[1]) * 0.4), Vector3(float(tower[2]) * 1.7, float(tower[1]) * 0.8, float(tower[2]) * 1.7)])
	# What is left of the hall, with its tall empty windows.
	for q in 5:
		var tall := 7.5 - absf(q - 1.5) * 1.3
		_masonry(stone, Transform3D(Basis.IDENTITY, Vector3(-6.0 + q * 3.2, tall * 0.5 - 0.3, 9.0)), Vector3(1.9, tall + 0.6, 1.0))
		kit.boxes.append([Transform3D(Basis.IDENTITY, Vector3(-6.0 + q * 3.2, tall * 0.5, 9.0)), Vector3(1.9, tall, 1.0)])
		if q < 4:
			_masonry(stone, Transform3D(Basis.IDENTITY, Vector3(-4.4 + q * 3.2, 0.7, 9.0)), Vector3(1.4, 2.2, 0.9))
			if q < 3:
				_masonry(stone, Transform3D(Basis.IDENTITY, Vector3(-4.4 + q * 3.2, 5.0, 9.0)), Vector3(1.5, 0.9, 0.95))
	_board(kit, Transform3D(Basis(Vector3.UP, PI), Vector3(5.6, 0.0, -18.5)))


static func _rock(extra: Dictionary, at: Vector3, size: Vector3, rng: RandomNumberGenerator, lean: float = 0.5) -> void:
	var b := Basis.from_euler(Vector3(rng.randf_range(-lean, lean), rng.randf() * TAU, rng.randf_range(-lean, lean))) * Basis.from_scale(size)
	var rows: PackedFloat32Array = extra["rocks"]
	rows.append_array(PackedFloat32Array([b.x.x, b.y.x, b.z.x, at.x, b.x.y, b.y.y, b.z.y, at.y, b.x.z, b.y.z, b.z.z, at.z]))
	extra["rocks"] = rows


## A standing stone: a rough slab that narrows towards a slanting top, with lichen on it.
static func _menhir(kit: Kit, at: Transform3D, tall: float) -> void:
	var wide := kit.rng.randf_range(0.65, 0.95)
	var thick := kit.rng.randf_range(0.28, 0.42)
	var slant := kit.rng.randf_range(-0.35, 0.35)
	var seed_ := kit.rng.randf() * 50.0
	var rings: Array = []
	for r in 9:
		var t := r / 8.0
		var ring: Array[Vector3] = []
		var narrow := (1.0 - 0.3 * t) * (1.0 if r < 8 else 0.55)
		for q in 12:
			var a := TAU * q / 12.0
			var rough := 1.0 + 0.09 * sin(a * 3.0 + seed_ + t * 4.0) + 0.06 * sin(a * 5.0 - seed_ * 2.0 + t * 9.0)
			# Squarer than an oval, as split rock is.
			var e := Vector2(signf(cos(a)) * pow(absf(cos(a)), 0.6), signf(sin(a)) * pow(absf(sin(a)), 0.6)) * rough * narrow
			ring.append(at * Vector3(e.x * wide, t * tall - 0.5 + slant * e.x * t, e.y * thick))
		rings.append(ring)
	for r in 8:
		var low: Array[Vector3] = rings[r]
		var high: Array[Vector3] = rings[r + 1]
		for q in 12:
			var k := (q + 1) % 12
			var n := (high[q] - low[q]).cross(low[k] - low[q]).normalized()
			if n.dot(low[q] - at * Vector3(0.0, r / 8.0 * tall, 0.0)) < 0.0:
				n = -n
			var lichen := 0.5 + 0.5 * sin(q * 2.3 + r * 1.7 + seed_)
			kit.face(kit.paint, [low[q], low[k], high[k], high[q]], n, Color(0.27, 0.26, 0.24).lerp(Color(0.34, 0.33, 0.22), lichen * 0.6) * (0.8 + 0.3 * absf(sin(q * 5.1 + r * 3.3 + seed_))))
	var top: Array[Vector3] = rings[8]
	for q in range(1, 10, 2):
		kit.face(kit.paint, [top[0], top[q], top[q + 1], top[q + 2]], Vector3.UP, Color(0.31, 0.3, 0.25))


func _circle(kit: Kit, extra: Dictionary) -> void:
	var count := kit.rng.randi_range(11, 17)
	var r := kit.rng.randf_range(11.0, 14.5)
	var mid := Vector3(0.0, 0.0, 6.5)
	for k in count:
		var a := TAU * (k + kit.rng.randf_range(-0.12, 0.12)) / count
		var p := mid + Vector3(cos(a), 0.0, sin(a)) * r
		if p.z < -11.0:
			continue
		var tall := kit.rng.randf_range(2.4, 4.4)
		if kit.rng.randf() < 0.16:
			_rock(extra, p + Vector3.UP * 0.2, Vector3(tall, 0.9, 1.3), kit.rng, 0.1) # one that has fallen
			continue
		_menhir(kit, Transform3D(Basis(Vector3.UP, -a + PI * 0.5) * Basis.from_euler(Vector3(kit.rng.randf_range(-0.09, 0.09), 0.0, kit.rng.randf_range(-0.07, 0.07))), p), tall)
		kit.boxes.append([Transform3D(Basis(Vector3.UP, -a + PI * 0.5), p + Vector3.UP * tall * 0.5), Vector3(1.2, tall, 0.7)])
	_rock(extra, mid + Vector3.UP * 0.1, Vector3(2.6, 0.9, 1.5), kit.rng, 0.05)
	_board(kit, Transform3D(Basis(Vector3.UP, PI), Vector3(5.5, 0.0, -12.0)))


func _cafe(kit: Kit, front: float) -> void:
	_bays(kit, -21.0, 21.0, front + 6.6, front + 11.6)
	var at := Vector3(-6.0, 0.02, 7.6)
	kit.building(at, CAFE_HOUSE, Vector2(16.0, 11.0), PI)
	# Tables under parasols on a terrace.
	var cloth: Color = [Color(0.55, 0.06, 0.04), Color(0.05, 0.2, 0.32), Color(0.62, 0.5, 0.2), Color(0.06, 0.26, 0.13)][kit.rng.randi() % 4]
	kit.slab(4.0, 23.0, 1.0, 13.0, APRON, 0.03)
	for k in 6:
		var p := Vector3(7.0 + (k % 3) * 5.6, 0.03, 4.0 + (k / 3) * 5.4)
		kit.pole(kit.metal, p, p + Vector3.UP * 0.74, 0.04, STEEL)
		kit.loft(kit.paint, [[p + Vector3.UP * 0.72, 0.5, 0.5, WHITE], [p + Vector3.UP * 0.76, 0.5, 0.5, WHITE], [p + Vector3.UP * 0.765, 0.01, 0.01, WHITE]], Transform3D.IDENTITY, 16)
		kit.pole(kit.paint, p + Vector3.UP * 0.7, p + Vector3.UP * 2.5, 0.025, WHITE)
		for seg in 8:
			var a := TAU * seg / 8.0
			var b := TAU * (seg + 1) / 8.0
			var ea := p + Vector3(cos(a) * 1.5, 2.12, sin(a) * 1.5)
			var eb := p + Vector3(cos(b) * 1.5, 2.12, sin(b) * 1.5)
			var c := cloth if seg % 2 == 0 else WHITE
			var peak := p + Vector3.UP * 2.6
			var n := (ea - peak).cross(eb - peak).normalized()
			for facing: float in [-1.0, 1.0]:
				kit.face(kit.paint, [peak + n * 0.004 * facing, ea + n * 0.004 * facing, (ea + eb) * 0.5 + n * 0.004 * facing, eb + n * 0.004 * facing], n * facing, c)
		for seat in 4:
			var turn := Basis(Vector3.UP, TAU * seat / 4.0 + kit.rng.randf_range(-0.3, 0.3))
			var q := Transform3D(turn, p + turn * Vector3(0.0, 0.0, 0.85))
			kit.block(kit.paint, q * Transform3D(Basis.IDENTITY, Vector3(0, 0.44, 0)), Vector3(0.42, 0.04, 0.42), TIMBER)
			kit.block(kit.paint, q * Transform3D(Basis.IDENTITY, Vector3(0, 0.7, 0.2)), Vector3(0.42, 0.4, 0.03), TIMBER)
			for leg: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				kit.pole(kit.metal, q * Vector3(0.18 * leg.x, 0.0, 0.18 * leg.y), q * Vector3(0.18 * leg.x, 0.43, 0.18 * leg.y), 0.012, STEEL)
	# A sign by the road, lit at night.
	var post := Vector3(21.5, 0.0, front + 1.5)
	kit.pole(kit.metal, post, post + Vector3.UP * 5.2, 0.09, STEEL)
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, post + Vector3.UP * 5.6), Vector3(0.24, 1.3, 2.9), cloth)
	for e: float in [-1.0, 1.0]:
		kit.texts.append(["CAFE", Transform3D(Basis(Vector3.UP, PI * 0.5 * e), post + Vector3(0.13 * e, 5.6, 0.0)), 0.8, Color(0.95, 0.93, 0.86)])


func _wind_farm(kit: Kit, extra: Dictionary, s: Dictionary, front: float) -> void:
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, Vector3(-9.5, 1.1, front + 5.0)), Vector3(3.2, 2.4, 2.4), Color(0.16, 0.22, 0.17), true)
	_board(kit, Transform3D(Basis(Vector3.UP, PI), Vector3(6.0, 0.0, front + 10.5)))
	var x := Vector2(float(s["ux"]), float(s["uz"])) * _hand(s)
	var z := Vector2(float(s["vx"]), float(s["vz"]))
	# They all face the wind, which mostly comes from one side.
	var facing := Vector3(0.78, 0.0, 0.62)
	var here := Vector3(facing.x * x.x + facing.z * x.y, 0.0, facing.x * z.x + facing.z * z.y).normalized()
	var turn := Basis.looking_at(here, Vector3.UP)
	for k in 6:
		var p := Vector2((k - 2.5) * 270.0 + kit.rng.randf_range(-50.0, 50.0), kit.rng.randf_range(90.0, 330.0) if k != 2 else 95.0)
		var w := Vector2(float(s["x"]), float(s["z"])) + x * p.x + z * p.y
		var ground := world.gen.surface_at(w.x, w.y)
		if (ground[4] < 90.0 and ground[1] >= 0.0) or not is_nan(world.gen.water_level_at(w.x, w.y)) or ground[11] < 40.0:
			continue
		var at := Vector3(p.x, ground[6] - float(s["y"]) - 0.4, p.y)
		var high := 78.0
		kit.loft(kit.paint, [[Vector3.ZERO, 3.6, 3.6, Color(0.4, 0.4, 0.38)], [Vector3(0, 0.7, 0), 3.6, 3.6, Color(0.4, 0.4, 0.38)], [Vector3(0, 0.71, 0), 2.1, 2.1, WHITE], [Vector3(0, high * 0.5, 0), 1.65, 1.65, WHITE], [Vector3(0, high, 0), 1.2, 1.2, WHITE]], Transform3D(Basis.IDENTITY, at), 20)
		var head := Transform3D(turn, at + Vector3.UP * (high + 1.2))
		kit.loft(kit.paint, [[Vector3(0, 0, 6.0), 0.9, 1.0, WHITE], [Vector3(0, 0, 5.2), 1.6, 1.7, WHITE], [Vector3(0, 0, -2.0), 1.7, 1.8, WHITE], [Vector3(0, 0, -2.6), 1.2, 1.2, WHITE]], head, 14)
		(extra["turning"] as Array).append(head * Transform3D(Basis.IDENTITY, Vector3(0, 0, -3.2)))
		(extra["beacons"] as Array).append(head * Vector3(0, 2.2, 3.5))
		kit.boxes.append([Transform3D(Basis.IDENTITY, at + Vector3.UP * 20.0), Vector3(4.4, 40.0, 4.4)])


func _mast(kit: Kit, extra: Dictionary) -> void:
	var high := kit.rng.randf_range(48.0, 74.0)
	var at := Vector3(0.0, 0.0, 4.0)
	var bay := 3.0
	var parts := int(high / bay)
	for k in parts:
		var tone := RED if (k / 3) % 2 == 0 else WHITE
		for leg in 3:
			var a := TAU * leg / 3.0
			var b := TAU * (leg + 1) / 3.0
			var pa := at + Vector3(cos(a), 0.0, sin(a)) * 0.75
			var pb := at + Vector3(cos(b), 0.0, sin(b)) * 0.75
			var lift := Vector3.UP * k * bay
			_strut(kit, pa + lift, pa + lift + Vector3.UP * bay, 0.09, tone)
			_strut(kit, pa + lift, pb + lift + Vector3.UP * bay, 0.045, tone)
			_strut(kit, pa + lift, pb + lift, 0.045, tone)
	var top := at + Vector3.UP * parts * bay
	kit.pole(kit.metal, top, top + Vector3.UP * 5.0, 0.05, STEEL)
	(extra["beacons"] as Array).append_array([top + Vector3.UP * 0.6, at + Vector3.UP * parts * bay * 0.5 + Vector3(1.0, 0.0, 0.0)])
	for level: float in [0.5, 0.94]:
		for leg in 3:
			var a := TAU * leg / 3.0 + 0.3
			var foot := at + Vector3(cos(a), 0.0, sin(a)) * (9.0 if level < 0.9 else 12.0)
			foot.z = maxf(foot.z, -11.0)
			_strut(kit, at + Vector3.UP * parts * bay * level, foot, 0.025, Color(0.2, 0.2, 0.2))
			if level > 0.9:
				kit.block(kit.paint, Transform3D(Basis.IDENTITY, foot), Vector3(1.0, 0.9, 1.0), Color(0.35, 0.34, 0.32), true)
	for k in 4:
		var a := kit.rng.randf() * TAU
		var out := Vector3(cos(a), 0.0, sin(a))
		var p := at + Vector3.UP * parts * bay * lerpf(0.55, 0.85, k / 3.0) + out * 1.0
		kit.loft(kit.paint, [[p, 0.15, 0.15, WHITE], [p + out * 0.25, 0.75, 0.75, WHITE], [p + out * 0.4, 0.8, 0.8, WHITE], [p + out * 0.41, 0.02, 0.02, Color(0.6, 0.6, 0.6)]], Transform3D.IDENTITY, 14)
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, Vector3(-6.5, 1.35, 1.0)), Vector3(4.6, 2.8, 3.2), Color(0.42, 0.44, 0.4), true)
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, Vector3(-6.5, 2.85, 1.0)), Vector3(5.0, 0.2, 3.6), Color(0.2, 0.21, 0.21))
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, Vector3(-5.6, 1.05, -0.62)), Vector3(0.95, 2.1, 0.06), Color(0.1, 0.17, 0.12))
	kit.boxes.append([Transform3D(Basis.IDENTITY, at + Vector3.UP * 6.0), Vector3(1.5, 12.0, 1.5)])


## A thin bar with three sides: masts have hundreds of them.
static func _strut(kit: Kit, a: Vector3, b: Vector3, r: float, tone: Color) -> void:
	kit.loft(kit.paint, [[a, r, r, tone], [b, r, r, tone]], Transform3D.IDENTITY, 3)


## Three blades, turning about z, the hub towards -z.
static func _make_rotor() -> ArrayMesh:
	var kit := Kit.new(1)
	kit.loft(kit.paint, [[Vector3(0, 0, 0.6), 1.35, 1.35, WHITE], [Vector3(0, 0, -0.6), 1.3, 1.3, WHITE], [Vector3(0, 0, -1.7), 0.7, 0.7, WHITE], [Vector3(0, 0, -2.0), 0.05, 0.05, WHITE]], Transform3D.IDENTITY, 16)
	for blade in 3:
		var turn := Basis(Vector3.BACK, TAU * blade / 3.0)
		var last: Array = []
		for k in 11:
			var t := k / 10.0
			var chord := lerpf(1.1, 2.6, smoothstep(0.0, 0.2, t)) * lerpf(1.0, 0.26, smoothstep(0.2, 1.0, t))
			var thick := lerpf(1.0, 0.09, pow(t, 0.55))
			var twist := lerpf(0.55, 0.06, pow(t, 0.6))
			var ring: Array = []
			for q in 8:
				var a := TAU * q / 8.0
				var p := Vector3(cos(a) * chord * 0.5 + chord * 0.12, 0.0, sin(a) * thick * 0.5)
				ring.append(turn * (Basis(Vector3.UP, twist) * p + Vector3(0.0, 0.9 + t * 39.0, 0.0)))
			if not last.is_empty():
				var mid: Vector3 = turn * Vector3(0.0, 0.9 + (t - 0.05) * 39.0, 0.0)
				for q in 8:
					var c := [last[q], last[(q + 1) % 8], ring[(q + 1) % 8], ring[q]]
					var n: Vector3 = ((c[1] as Vector3) - (c[0] as Vector3)).cross((c[3] as Vector3) - (c[0] as Vector3)).normalized()
					if n.dot((c[0] as Vector3) - mid) < 0.0:
						n = -n
					kit.face(kit.paint, c, n, WHITE if k != 10 else RED)
			last = ring
	return kit.paint.commit()


## Two long shafts of light, brightest at the lamp.
static func _make_beam() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for way: float in [-1.0, 1.0]:
		for k in 10:
			var a := TAU * k / 10.0
			var b := TAU * (k + 1) / 10.0
			var near_ := Color(1, 1, 1, 0.5)
			var far := Color(1, 1, 1, 0.0)
			var p := [Vector3(way * 0.8, sin(a) * 0.5, cos(a) * 0.5), Vector3(way * 0.8, sin(b) * 0.5, cos(b) * 0.5), Vector3(way * 420.0, sin(b) * 9.0, cos(b) * 13.0), Vector3(way * 420.0, sin(a) * 9.0, cos(a) * 13.0)]
			var c := [near_, near_, far, far]
			for i: int in [0, 1, 2, 0, 2, 3]:
				st.set_color(c[i])
				st.add_vertex(p[i])
	return st.commit()
