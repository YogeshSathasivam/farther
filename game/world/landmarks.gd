class_name Landmarks
extends Node3D
## Puts the airfields, quarries and race circuits on the ground the generator
## has levelled for them. Everything is laid out in metres from the middle of
## the site: x along the road beside it, z away from the road.

const REACH := 1700.0
const AIRFIELD := 1
const QUARRY := 2
const CIRCUIT := 3
const NAMES := {AIRFIELD: "Airfield", QUARRY: "Quarry", CIRCUIT: "Race circuit"}
const RUNWAY := 0
const TRACK := 1
const APRON := 2
const KERB := 3
const TRAP := 4
const PLAIN := 5
const HALF_TRACK := 5.5

var world: World
var _known: Dictionary = {} # road key -> site, empty where there is none
var told: Dictionary = {} # a site found beforehand, so a drive that begins there need not wait for it
var _built: Dictionary = {} # road key -> Node3D, or null while on its way
var _timer := 0.0
var _texts: Array = [] # [node, what to write] of the signs that are still blank
var _paving: ShaderMaterial
var _paint: StandardMaterial3D
var _metal: StandardMaterial3D
var _glow: StandardMaterial3D
var _tyres: Mesh
var _tyre: Mesh
var _barrier: Mesh


func _ready() -> void:
	_paving = ShaderMaterial.new()
	_paving.shader = load("res://game/shaders/paving.gdshader")
	for part: String in ["asphalt_a", "asphalt_b", "gravel"]:
		for what: String in ["albedo", "normal"]:
			_paving.set_shader_parameter("%s_%s" % [part, what], load("res://assets/road/%s_%s.jpg" % [part, what]))
	_paint = StandardMaterial3D.new()
	_paint.vertex_color_use_as_albedo = true
	_paint.roughness = 0.55
	_metal = StandardMaterial3D.new()
	_metal.vertex_color_use_as_albedo = true
	_metal.metallic = 0.8
	_metal.roughness = 0.4
	_glow = StandardMaterial3D.new()
	_glow.albedo_color = Color(0.8, 0.78, 0.7)
	_glow.emission_enabled = true
	_glow.emission = Color(1.0, 0.85, 0.55)
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.025, 0.025, 0.027)
	rubber.roughness = 0.9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_ring_tyre(st, 0.12)
	st.set_material(rubber)
	_tyre = st.commit()
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 4:
		_ring_tyre(st, 0.12 + 0.235 * k)
	st.set_material(rubber)
	_tyres = st.commit()
	_barrier = (world.roadside as Roadside).barrier_mesh()
	world.shifted.append(_on_shift)


static func _ring_tyre(st: SurfaceTool, y: float) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.17
	torus.outer_radius = 0.33
	torus.rings = 14
	torus.ring_segments = 7
	st.append_from(torus, 0, Transform3D(Basis.from_scale(Vector3(1.0, 1.45, 1.0)), Vector3(0.0, y, 0.0)))


## The site of one kind (or of any, with 0) nearest a place, looking outwards ring by ring.
## Lays out roads as it goes, so it takes a moment.
static func find(gen: WorldGen, wx: float, wz: float, kind: int, reach: int = 9) -> Dictionary:
	var c := Vector2i(int(floor(wx / 3000.0)), int(floor(wz / 3000.0)))
	var best := {}
	var best_d := INF
	for ring in reach + 1:
		if best_d < (ring - 1.5) * 3000.0:
			break # nothing further out can be nearer
		for j in range(-ring, ring + 1):
			for i in range(-ring, ring + 1):
				if maxi(absi(i), absi(j)) != ring:
					continue
				for dir in 4:
					if not gen.has_road(c.x + i, c.y + j, dir):
						continue
					var s := gen.get_site(c.x + i, c.y + j, dir)
					if s.is_empty() or (kind > 0 and int(s["kind"]) != kind):
						continue
					var d := Vector2(float(s["x"]) - wx, float(s["z"]) - wz).length()
					if d < best_d:
						best_d = d
						best = s
						best["key"] = Vector3i(c.x + i, c.y + j, dir)
	return best


## Where a drive that begins at a site starts, and which way it faces: [x, z, direction]. On the
## start line of a circuit, at the end of a runway, or inside the gate of a quarry.
static func start_of(s: Dictionary) -> Array:
	var at := Vector2(0.0, 6.0 - float(s["half_v"]))
	var way := Vector2(0.0, 1.0)
	if int(s["kind"]) == AIRFIELD:
		at = Vector2(-340.0, 24.0)
		way = Vector2(1.0, 0.0)
	elif int(s["kind"]) == CIRCUIT:
		var line := WorldGen.circuit_line()
		var flip := _hand(s) * (-1.0 if bool(s["flip"]) else 1.0)
		var near := 0
		for i in line.size():
			if Vector2(line[i].x, line[i].y).distance_squared_to(Vector2(20.0, -84.0)) < Vector2(line[near].x, line[near].y).distance_squared_to(Vector2(20.0, -84.0)):
				near = i
		var a := line[posmod(near - 5, line.size())]
		var b := line[near]
		at = Vector2(a.x * flip, a.y)
		way = Vector2((b.x - a.x) * flip, b.y - a.y).normalized()
	var x := Vector2(float(s["ux"]), float(s["uz"])) * _hand(s)
	var z := Vector2(float(s["vx"]), float(s["vz"]))
	var p := Vector2(float(s["x"]), float(s["z"])) + x * at.x + z * at.y
	var d := x * way.x + z * way.y
	return [p.x, p.y, Vector3(d.x, 0.0, d.y)]


## The middle of a circuit's track, as places in the world three metres apart, the way it is raced.
static func line_of(s: Dictionary) -> PackedVector2Array:
	# As the ground is paved for it: whichever side of the road the circuit lies on, only "flip" mirrors it.
	var x := Vector2(float(s["ux"]), float(s["uz"])) * (-1.0 if bool(s["flip"]) else 1.0)
	var z := Vector2(float(s["vx"]), float(s["vz"]))
	var out := PackedVector2Array()
	for p in WorldGen.circuit_line():
		out.append(Vector2(float(s["x"]), float(s["z"])) + x * p.x + z * p.y)
	return out


## The way from the middle of an airfield or a quarry out of its gate, as places in the world.
static func way_out(s: Dictionary) -> PackedVector2Array:
	var z := Vector2(float(s["vx"]), float(s["vz"]))
	var out := PackedVector2Array()
	for v: float in [16.0 if int(s["kind"]) == AIRFIELD else -20.0, 4.0 - float(s["half_v"]), float(s["road_v"]) + 5.0]:
		out.append(Vector2(float(s["x"]), float(s["z"])) + z * v)
	return out


## The landmark a place lies inside, as get_site gives it with its key, or nothing.
func inside(wx: float, wz: float) -> Dictionary:
	if world.gen.surface_at(wx, wz)[11] >= 0.0:
		return {}
	if not told.is_empty() and Vector2(float(told["x"]) - wx, float(told["z"]) - wz).length() < 600.0:
		return told # known before its road has been laid
	for s: Dictionary in near(wx, wz):
		if float(s["dist"]) < 600.0:
			var k: Vector3i = s["key"]
			var site := world.gen.get_site(k.x, k.y, k.z)
			site["key"] = k
			return site
	return {}


## Landmarks on the roads now loaded, nearest first:
## {kind, name, key, x, z (their middle), gate_x, gate_z (where the drive meets the road), dist}.
func near(wx: float, wz: float) -> Array:
	var out: Array = []
	for key: Vector3i in _known:
		var s: Dictionary = _known[key]
		if s.is_empty():
			continue
		out.append({"kind": s["kind"], "name": NAMES[s["kind"]], "key": key, "x": s["x"], "z": s["z"],
			"gate_x": float(s["x"]) + float(s["vx"]) * float(s["road_v"]), "gate_z": float(s["z"]) + float(s["vz"]) * float(s["road_v"]),
			"dist": Vector2(float(s["x"]) - wx, float(s["z"]) - wz).length()})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return out


func _process(dt: float) -> void:
	if not _texts.is_empty():
		_write() # one a frame: setting the letters of a sign takes a few milliseconds
	_timer -= dt
	if _timer > 0.0 and not world.sync_loading:
		return
	_timer = 0.6
	refresh()
	if world.atmosphere != null:
		_glow.emission_energy_multiplier = lerpf(4.0, 0.0, clampf(float(world.atmosphere.daylight) * 1.6, 0.0, 1.0))


func refresh() -> void:
	for key: Vector3i in _known.keys():
		if not world.roads.roads.has(key):
			_known.erase(key)
	for key: Vector3i in world.roads.roads:
		if not _known.has(key):
			# Asking may mean laying out every road around, so not on the main thread.
			_known[key] = {}
			if told.get("key") == key:
				_known[key] = told
			elif world.sync_loading:
				_known[key] = world.gen.get_site(key.x, key.y, key.z)
			else:
				world.jobs.add(900.0, world.gen.get_site.bind(key.x, key.y, key.z), _learn.bind(key))
		var s: Dictionary = _known[key]
		if s.is_empty():
			continue
		var d := Vector2(float(s["x"]) - world.focus_x, float(s["z"]) - world.focus_z).length()
		if d < REACH and not _built.has(key):
			_built[key] = null
			# In one go only where the drive begins, behind the dark. On the way there it would hold the picture still.
			if world.sync_loading or told.get("key") == key and d < 500.0:
				_deliver(_work(s), key)
			else:
				world.jobs.add(d * 0.4 if d >= 500.0 else d * 0.1, _work.bind(s), _deliver.bind(key))
	for key: Vector3i in _built.keys():
		var s: Dictionary = _known.get(key, {})
		if s.is_empty() or Vector2(float(s["x"]) - world.focus_x, float(s["z"]) - world.focus_z).length() > REACH * 1.15:
			if _built[key] != null:
				(_built[key] as Node).queue_free()
			_built.erase(key)


func _learn(site: Dictionary, key: Vector3i) -> void:
	if _known.has(key):
		_known[key] = site


# Uses of the building kit, in the order of BuildingKit.use_names().
const LODGE := 29
const PITS := 30
const SHED := 31

## Everything for one site, being put together on a worker thread.
class Kit:
	var paving := SurfaceTool.new()
	var paint := SurfaceTool.new()
	var metal := SurfaceTool.new()
	var glow := SurfaceTool.new()
	var roofs := TownBuilder.Surf.new()
	var faces := PackedVector3Array() # what wheels roll on
	var trap_faces := PackedVector3Array()
	var boxes: Array = [] # solid things: [Transform3D, size]
	var tyres := PackedFloat32Array()
	var barriers := PackedFloat32Array()
	var lots: Array = [] # for the building kit
	var texts: Array = [] # [text, Transform3D, height in metres, colour]
	var rng := RandomNumberGenerator.new()

	func _init(salt: int) -> void:
		rng.seed = salt
		for st: SurfaceTool in [paving, paint, metal, glow]:
			st.begin(Mesh.PRIMITIVE_TRIANGLES)

	func pave(p: Array, lat: Array, along: Array, kind: int, half: float, solid: bool = true) -> void:
		var order := [0, 1, 2, 0, 2, 3]
		if ((p[1] as Vector3) - p[0]).cross((p[2] as Vector3) - p[0]).y > 0.0:
			order = [0, 2, 1, 0, 3, 2]
		for k: int in order:
			paving.set_normal(Vector3.UP)
			paving.set_uv(Vector2(lat[k], along[k]))
			paving.set_uv2(Vector2(kind, half))
			paving.add_vertex(p[k])
			if solid:
				(trap_faces if kind == TRAP else faces).append(p[k])

	## A level slab with a sloping rim that dips into the ground all round.
	## In a runway "along" is x; elsewhere it is laid out the same way.
	func slab(x0: float, x1: float, z0: float, z1: float, kind: int, y: float = 0.0) -> void:
		var zm := (z0 + z1) * 0.5
		var half := (z1 - z0) * 0.5
		var parts := maxi(1, int((x1 - x0) / 24.0))
		for k in parts:
			var a := lerpf(x0, x1, float(k) / parts)
			var b := lerpf(x0, x1, float(k + 1) / parts)
			pave([Vector3(a, y, z0), Vector3(b, y, z0), Vector3(b, y, z1), Vector3(a, y, z1)], [z0 - zm, z0 - zm, z1 - zm, z1 - zm], [a, b, b, a], kind, half)
			for s: float in [-1.0, 1.0]:
				var z := z0 if s < 0.0 else z1
				pave([Vector3(a, y, z), Vector3(b, y, z), Vector3(b, y - 0.25, z + 1.4 * s), Vector3(a, y - 0.25, z + 1.4 * s)], [z - zm, z - zm, z - zm + 1.4 * s, z - zm + 1.4 * s], [a, b, b, a], PLAIN if kind == RUNWAY else kind, half)
		for s: float in [-1.0, 1.0]:
			var x := x0 if s < 0.0 else x1
			pave([Vector3(x, y, z0), Vector3(x, y, z1), Vector3(x + 1.4 * s, y - 0.25, z1), Vector3(x + 1.4 * s, y - 0.25, z0)], [z0 - zm, z1 - zm, z1 - zm, z0 - zm], [x, x, x, x], PLAIN if kind == RUNWAY else kind, half)

	func block(st: SurfaceTool, at: Transform3D, size: Vector3, color: Color, solid: bool = false) -> void:
		var h := size * 0.5
		for axis in 3:
			for s: float in [-1.0, 1.0]:
				var n := Vector3.ZERO
				n[axis] = s
				var u := (axis + 1) % 3
				var v := (axis + 2) % 3
				var c: Array = []
				for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
					var p := Vector3.ZERO
					p[axis] = h[axis] * s
					p[u] = h[u] * q.x
					p[v] = h[v] * q.y
					c.append(at * p)
				face(st, c, (at.basis * n).normalized(), color)
		if solid:
			boxes.append([at.orthonormalized(), size])

	func face(st: SurfaceTool, c: Array, n: Vector3, color: Color) -> void:
		var order := [0, 1, 2, 0, 2, 3]
		if ((c[1] as Vector3) - c[0]).cross((c[2] as Vector3) - c[0]).dot(n) > 0.0:
			order = [0, 2, 1, 0, 3, 2]
		for k: int in order:
			st.set_normal(n)
			st.set_color(color)
			st.set_uv(Vector2.ZERO)
			st.add_vertex(c[k])

	## Smooth skin through a list of rings, each [centre, half width, half height, colour], across the line from first to last.
	func loft(st: SurfaceTool, rings: Array, at: Transform3D, sides: int = 14) -> void:
		var way := ((rings[-1][0] as Vector3) - (rings[0][0] as Vector3)).normalized()
		var side := way.cross(Vector3.UP).normalized() if absf(way.y) < 0.95 else Vector3.RIGHT
		var up := side.cross(way).normalized()
		for r in rings.size() - 1:
			for k in sides:
				var c: Array = []
				var ns: Array = []
				var cols: Array = []
				for q: Array in [[r, k], [r + 1, k], [r + 1, k + 1], [r, k + 1]]:
					var ring: Array = rings[q[0]]
					var a := TAU * float(q[1]) / sides
					c.append(at * ((ring[0] as Vector3) + side * (cos(a) * float(ring[1])) + up * (sin(a) * float(ring[2]))))
					ns.append((at.basis * (side * cos(a) / maxf(float(ring[1]), 0.02) + up * sin(a) / maxf(float(ring[2]), 0.02))).normalized())
					cols.append(ring[3])
				var order := [0, 1, 2, 0, 2, 3]
				if ((c[1] as Vector3) - c[0]).cross((c[2] as Vector3) - c[0]).dot((ns[0] as Vector3) + ns[2]) > 0.0:
					order = [0, 2, 1, 0, 3, 2]
				for i: int in order:
					st.set_normal(ns[i])
					st.set_color(cols[i])
					st.set_uv(Vector2.ZERO)
					st.add_vertex(c[i])

	func pole(st: SurfaceTool, a: Vector3, b: Vector3, r: float, color: Color) -> void:
		loft(st, [[a, r, r, color], [b, r, r, color]], Transform3D.IDENTITY, 8)

	## A building of the kit, its front towards +z turned by yaw. Returns the height of its roof.
	func building(at: Vector3, use: int, size: Vector2, yaw: float = 0.0) -> float:
		var lot := {"x": at.x, "y": at.y, "z": at.z, "yaw": yaw, "w": size.x, "d": size.y, "use": use, "style": 4, "seed": rng.randi(), "foot": 0.5}
		lots.append(lot)
		var made: PackedFloat32Array = BuildingKit.new().build_all([lot], [], 0.0, 0.0, 1)["boxes"]
		var top := at.y
		for i in range(0, made.size(), 7):
			boxes.append([Transform3D(Basis(Vector3.UP, made[i + 3]), Vector3(made[i], made[i + 1], made[i + 2])), Vector3(made[i + 4], made[i + 5], made[i + 6])])
			top = maxf(top, made[i + 1] + made[i + 5] * 0.5)
		return top


func _work(s: Dictionary) -> Dictionary:
	var kit := Kit.new(int(s["salt"]))
	# The drive, from the edge of the road down to the site.
	var z0 := float(s["road_v"]) - 0.4
	var z1 := -float(s["half_v"]) + (4.0 if int(s["kind"]) == AIRFIELD else (0.0 if int(s["kind"]) == CIRCUIT else 2.0))
	var y0 := float(s["road_y"]) - float(s["y"]) - 0.03
	var climb := float(s["road_slope"]) * _hand(s) # the road runs up or down past the gate
	var kind := TRAP if int(s["kind"]) == QUARRY else PLAIN
	var foot := -float(s["half_v"])
	for k in 5:
		var a := lerpf(z0, foot, k / 4.0) if k < 4 else foot
		var b := lerpf(z0, foot, (k + 1) / 4.0) if k < 4 else z1
		if b <= a:
			break
		var ta := minf(k / 4.0, 1.0)
		var tb := minf((k + 1) / 4.0, 1.0)
		# Wider where it meets the road.
		var wa := 5.0 + (3.0 if k == 0 else 0.0)
		var at := func(x: float, t: float, down: float, z: float) -> Vector3: return Vector3(x, lerpf(y0 + climb * x, 0.0, t) - down, z)
		kit.pave([at.call(-wa, ta, 0.0, a), at.call(wa, ta, 0.0, a), at.call(5.0, tb, 0.0, b), at.call(-5.0, tb, 0.0, b)], [-wa, wa, 5.0, -5.0], [a, a, b, b], kind, 5.0)
		for side: float in [-1.0, 1.0]:
			kit.pave([at.call(wa * side, ta, 0.0, a), at.call(5.0 * side, tb, 0.0, b), at.call(6.4 * side, tb, 0.25, b), at.call((wa + 1.4) * side, ta, 0.25, a)], [wa, 5.0, 6.4, wa + 1.4], [a, b, b, a], kind, 5.0)
	match int(s["kind"]):
		AIRFIELD:
			_airfield(kit, s)
		QUARRY:
			_quarry(kit, s)
		CIRCUIT:
			_circuit(kit, s)
	var out := {"site": s, "tyres": kit.tyres, "barriers": kit.barriers, "boxes": kit.boxes, "texts": kit.texts, "roofs": kit.roofs.arrays()}
	if not kit.lots.is_empty():
		var built: Array = []
		for lod in 3:
			built.append(BuildingKit.new().build_all(kit.lots, [], 0.0, 0.0, lod))
		out["built"] = built
	for part: Array in [["paving", kit.paving], ["paint", kit.paint], ["metal", kit.metal], ["glow", kit.glow]]:
		out[part[0]] = (part[1] as SurfaceTool).commit()
	for part: Array in [["faces", kit.faces], ["trap_faces", kit.trap_faces]]:
		if not (part[1] as PackedVector3Array).is_empty():
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(part[1])
			out[part[0]] = shape
	return out


# ---------- airfield ----------

func _airfield(kit: Kit, s: Dictionary) -> void:
	kit.slab(-385.0, 385.0, 9.0, 39.0, RUNWAY)
	kit.slab(-8.0, 8.0, -18.0, 9.0, PLAIN, -0.004)
	kit.slab(-70.0, 70.0, -58.0, -18.0, APRON)
	# Runway numbers from the way it points.
	var heading := fposmod(rad_to_deg(atan2(float(s["ux"]), -float(s["uz"]))) * signf(_hand(s)), 360.0)
	if _hand(s) < 0.0:
		heading = fposmod(rad_to_deg(atan2(-float(s["ux"]), float(s["uz"]))), 360.0)
	for end: float in [-1.0, 1.0]:
		var number := int(round((heading if end < 0.0 else fposmod(heading + 180.0, 360.0)) / 10.0))
		var flat := Basis(Vector3(0.0, 0.0, -end), Vector3(-end, 0.0, 0.0), Vector3.UP)
		kit.texts.append(["%02d" % (36 if number == 0 else number), Transform3D(flat, Vector3(end * 331.0, 0.012, 24.0)), 9.0, Color(0.68, 0.68, 0.68)])
	# Lights along both edges and the taxiway.
	for k in range(-9, 10):
		for z: float in [7.6, 40.4]:
			var p := Vector3(k * 42.0, 0.0, z)
			if absf(p.x) < 10.0 and z < 10.0:
				continue
			kit.pole(kit.paint, p - Vector3.UP * 0.2, p + Vector3.UP * 0.22, 0.03, Color(0.85, 0.5, 0.05))
			kit.block(kit.glow, Transform3D(Basis.IDENTITY, p + Vector3.UP * 0.28), Vector3(0.13, 0.12, 0.13), Color.WHITE)
	# Two hangars, with an office and lookout between them and the drive.
	for x: float in [-50.0, 50.0]:
		_hangar(kit, Vector3(x, 0.0, -51.0), Color(0.3, 0.36, 0.38) if x < 0.0 else Color(0.42, 0.4, 0.36))
	var office := Vector3(19.0, 0.02, -51.5)
	var top := kit.building(office, LODGE, Vector2(12.0, 8.0))
	var cab := Vector3(office.x + 2.0, top - 0.2, office.z)
	kit.block(kit.metal, Transform3D(Basis.IDENTITY, cab + Vector3.UP * 1.25), Vector3(4.6, 1.7, 4.6), Color(0.05, 0.075, 0.085))
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, cab + Vector3.UP * 0.2), Vector3(4.9, 0.6, 4.9), Color(0.75, 0.74, 0.7))
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, cab + Vector3.UP * 2.2), Vector3(5.5, 0.22, 5.5), Color(0.7, 0.69, 0.66))
	for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		kit.block(kit.paint, Transform3D(Basis.IDENTITY, cab + Vector3(2.28 * q.x, 1.25, 2.28 * q.y)), Vector3(0.14, 1.75, 0.14), Color(0.75, 0.74, 0.7))
	kit.pole(kit.metal, cab + Vector3(0.0, 2.2, 0.0), cab + Vector3(0.0, 6.0, 0.0), 0.04, Color(0.6, 0.6, 0.6))
	# Windsock.
	var mast := Vector3(-24.0, 0.0, -6.0)
	kit.pole(kit.paint, mast - Vector3.UP * 0.3, mast + Vector3.UP * 6.0, 0.06, Color(0.8, 0.8, 0.8))
	for k in 5:
		var tone := Color(0.85, 0.2, 0.02) if k % 2 == 0 else Color(0.8, 0.8, 0.78)
		var a := mast + Vector3(0.1 + k * 0.62, 5.85 - 0.02 * k * k, 0.0)
		var b := mast + Vector3(0.1 + (k + 1) * 0.62, 5.85 - 0.02 * (k + 1) * (k + 1), 0.0)
		kit.loft(kit.paint, [[a, 0.42 - 0.05 * k, 0.42 - 0.05 * k, tone], [b, 0.42 - 0.05 * (k + 1), 0.42 - 0.05 * (k + 1), tone]], Transform3D.IDENTITY, 12)
	# Light aircraft on the apron.
	var stripes := [Color(0.45, 0.03, 0.03), Color(0.03, 0.09, 0.32), Color(0.05, 0.22, 0.1), Color(0.55, 0.25, 0.02)]
	var places := [Vector2(-56.0, -30.0), Vector2(-41.0, -29.0), Vector2(34.0, -30.0), Vector2(49.0, -29.5), Vector2(63.0, -30.0)]
	for k in places.size():
		if kit.rng.randf() < 0.8:
			var p: Vector2 = places[k]
			_aircraft(kit, Transform3D(Basis(Vector3.UP, PI + kit.rng.randf_range(-0.12, 0.12)), Vector3(p.x, 0.0, p.y)), stripes[kit.rng.randi() % 4])


## Whether x runs the same way as the site's own u axis: +1 or -1.
static func _hand(s: Dictionary) -> float:
	return signf(float(s["ux"]) * float(s["vz"]) - float(s["uz"]) * float(s["vx"]))


## An arched corrugated hangar with its doors half open, facing the runway.
func _hangar(kit: Kit, at: Vector3, tone: Color) -> void:
	var half := 12.0
	var deep := 9.0
	var wall := 2.6
	var rise := 5.0
	var last := Vector2(half, 0.0)
	var outline: Array[Vector2] = [last, Vector2(half, wall)]
	for k in range(1, 13):
		var a := PI * k / 12.0
		outline.append(Vector2(half * cos(a), wall + rise * sin(a)))
	outline.append(Vector2(-half, 0.0))
	var iron := Vector4(TownBuilder.IRON, 0.0, 0.0, 0.0)
	var tint := Color(tone.r * 2.0, tone.g * 2.0, tone.b * 2.0)
	var gone := 0.0
	for k in outline.size() - 1:
		var p := outline[k]
		var q := outline[k + 1]
		var len := p.distance_to(q)
		var n := Vector3(q.y - p.y, p.x - q.x, 0.0).normalized()
		if n.dot(Vector3((p.x + q.x) * 0.5, 3.0, 0.0)) < 0.0:
			n = -n
		for inside in 2:
			var r := 1.0 if inside == 0 else 0.985
			var c := [at + Vector3(p.x * r, p.y * r, -deep), at + Vector3(p.x * r, p.y * r, deep), at + Vector3(q.x * r, q.y * r, deep), at + Vector3(q.x * r, q.y * r, -deep)]
			kit.roofs.quad(c[0], c[1], c[2], c[3], n if inside == 0 else -n, Vector2(gone, 0.0), Vector2(gone, deep * 2.0), Vector2(gone + len, deep * 2.0), Vector2(gone + len, 0.0), tint if inside == 0 else tint * 0.5, iron)
		gone += len
	# End walls: the back whole, the front with the doors slid aside.
	for k in range(0, outline.size() - 1):
		var p := outline[k]
		var q := outline[k + 1]
		if absf(p.x - q.x) < 0.01:
			continue
		for end: float in [-1.0, 1.0]:
			var foot := 0.0 if end < 0.0 else 5.2
			for facing: float in [-1.0, 1.0]:
				var z := deep * end + 0.02 * facing
				kit.roofs.quad(at + Vector3(p.x, minf(foot, p.y), z), at + Vector3(q.x, minf(foot, q.y), z), at + Vector3(q.x, q.y, z), at + Vector3(p.x, p.y, z), Vector3(0.0, 0.0, facing), Vector2(p.x, minf(foot, p.y)), Vector2(q.x, minf(foot, q.y)), Vector2(q.x, q.y), Vector2(p.x, p.y), tint * 0.92, iron)
	for side: float in [-1.0, 1.0]:
		for leaf in 2:
			var x := side * (8.9 - leaf * 0.9)
			kit.block(kit.paint, Transform3D(Basis.IDENTITY, at + Vector3(x, 2.6, deep + 0.12 + 0.14 * leaf)), Vector3(4.4, 5.2, 0.1), Color(0.5, 0.5, 0.47) if leaf == 0 else Color(0.44, 0.44, 0.42))
			for rib in 3:
				kit.block(kit.paint, Transform3D(Basis.IDENTITY, at + Vector3(x, 0.9 + rib * 1.7, deep + 0.19 + 0.14 * leaf)), Vector3(4.4, 0.08, 0.06), Color(0.36, 0.36, 0.34))
		kit.boxes.append([Transform3D(Basis.IDENTITY, at + Vector3(side * half, 2.5, 0.0)), Vector3(0.4, 5.0, deep * 2.0)])
		kit.boxes.append([Transform3D(Basis.IDENTITY, at + Vector3(side * 8.6, 2.6, deep + 0.15)), Vector3(5.6, 5.2, 0.4)])
	kit.boxes.append([Transform3D(Basis.IDENTITY, at + Vector3(0.0, 2.5, -deep)), Vector3(half * 2.0, 5.0, 0.4)])


## A small high-winged aeroplane, nose towards -z.
func _aircraft(kit: Kit, at: Transform3D, stripe: Color) -> void:
	var white := Color(0.78, 0.78, 0.76)
	var glass := Color(0.03, 0.04, 0.05)
	kit.loft(kit.paint, [
		[Vector3(0.0, 1.22, -2.65), 0.1, 0.1, stripe], [Vector3(0.0, 1.2, -2.5), 0.36, 0.34, stripe], [Vector3(0.0, 1.2, -1.9), 0.5, 0.46, white],
		[Vector3(0.0, 1.24, -1.2), 0.55, 0.54, white], [Vector3(0.0, 1.3, -0.4), 0.56, 0.62, white], [Vector3(0.0, 1.3, 0.9), 0.54, 0.6, white],
		[Vector3(0.0, 1.34, 1.9), 0.4, 0.42, white], [Vector3(0.0, 1.45, 3.6), 0.2, 0.22, stripe], [Vector3(0.0, 1.55, 5.2), 0.07, 0.12, stripe]], at, 16)
	# Cabin glass and roof.
	kit.loft(kit.metal, [[Vector3(0.0, 1.62, -1.35), 0.3, 0.1, glass], [Vector3(0.0, 1.78, -0.7), 0.5, 0.36, glass], [Vector3(0.0, 1.8, 0.7), 0.5, 0.36, glass], [Vector3(0.0, 1.68, 1.7), 0.25, 0.12, glass]], at, 14)
	for side: float in [-1.0, 1.0]:
		# Wing, in two tapering lengths, with a coloured tip.
		var tone := white
		for part: Array in [[0.0, 2.6, 0.72, 0.72], [2.6, 4.9, 0.72, 0.5], [4.9, 5.4, 0.5, 0.34]]:
			tone = white if float(part[0]) < 4.0 else stripe
			kit.loft(kit.paint, [[Vector3(side * float(part[0]), 2.2 + 0.02 * float(part[0]), -0.15), float(part[2]), 0.1, tone], [Vector3(side * float(part[1]), 2.2 + 0.02 * float(part[1]), -0.15), float(part[3]), 0.07, tone]], at, 12)
		kit.pole(kit.paint, at * Vector3(side * 0.52, 0.95, -0.2), at * Vector3(side * 2.5, 2.18, -0.2), 0.035, white)
		kit.loft(kit.paint, [[Vector3(0.0, 1.62, 4.75), 0.42, 0.05, white], [Vector3(side * 1.65, 1.62, 4.85), 0.27, 0.03, stripe]], at, 10)
		# Undercarriage.
		kit.pole(kit.metal, at * Vector3(side * 0.4, 0.85, 0.35), at * Vector3(side * 1.15, 0.3, 0.45), 0.04, Color(0.6, 0.6, 0.6))
		kit.loft(kit.paint, [[Vector3(side * 1.08, 0.24, 0.45), 0.24, 0.24, Color(0.03, 0.03, 0.03)], [Vector3(side * 1.24, 0.24, 0.45), 0.24, 0.24, Color(0.03, 0.03, 0.03)]], at, 12)
	kit.loft(kit.paint, [[Vector3(0.0, 1.55, 4.75), 0.05, 0.62, white], [Vector3(0.0, 2.95, 5.15), 0.03, 0.34, stripe]], at, 10)
	kit.pole(kit.metal, at * Vector3(0.0, 0.9, -1.9), at * Vector3(0.0, 0.25, -2.0), 0.04, Color(0.6, 0.6, 0.6))
	kit.loft(kit.paint, [[Vector3(-0.07, 0.2, -2.0), 0.2, 0.2, Color(0.03, 0.03, 0.03)], [Vector3(0.07, 0.2, -2.0), 0.2, 0.2, Color(0.03, 0.03, 0.03)]], at, 12)
	kit.block(kit.metal, at * Transform3D(Basis(Vector3.FORWARD, 0.5), Vector3(0.0, 1.22, -2.68)), Vector3(1.9, 0.13, 0.03), Color(0.12, 0.12, 0.12))
	kit.boxes.append([at * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.2, 1.0)), Vector3(1.1, 1.6, 7.4)])
	kit.boxes.append([at * Transform3D(Basis.IDENTITY, Vector3(0.0, 2.25, -0.15)), Vector3(10.6, 0.25, 1.4)])


# ---------- race circuit ----------

func _circuit(kit: Kit, s: Dictionary) -> void:
	var line := WorldGen.circuit_line()
	var n := line.size()
	var mirror := _hand(s) * (-1.0 if bool(s["flip"]) else 1.0)
	var pts := PackedVector3Array()
	for p in line:
		pts.append(Vector3(p.x * mirror, 0.0, p.y))
	# Distances are counted from the start line, on the main straight.
	var start := 0
	for i in n:
		if pts[i].distance_squared_to(Vector3(20.0 * mirror, 0.0, -84.0)) < pts[start].distance_squared_to(Vector3(20.0 * mirror, 0.0, -84.0)):
			start = i
	var out_dirs := PackedVector3Array()
	for i in n:
		var t := (pts[(i + 1) % n] - pts[(i + n - 1) % n]).normalized()
		out_dirs.append(Vector3(-t.z, 0.0, t.x))
	for i in n:
		var j := (i + 1) % n
		var along0 := fposmod((i - start) * 3.0 + n * 1.5, n * 3.0) - n * 1.5
		var along1 := along0 + 3.0
		var a := pts[i]
		var b := pts[j]
		var ra := out_dirs[i]
		var rb := out_dirs[j]
		for k in 4:
			var l0 := lerpf(-HALF_TRACK, HALF_TRACK, k / 4.0)
			var l1 := lerpf(-HALF_TRACK, HALF_TRACK, (k + 1) / 4.0)
			kit.pave([a + ra * l0, a + ra * l1, b + rb * l1, b + rb * l0], [l0, l1, l1, l0], [along0, along0, along1, along1], TRACK, HALF_TRACK)
		# Which way the bend goes, in this mirrored picture.
		var bend: float = line[i].z * mirror
		for side: float in [-1.0, 1.0]:
			var kerbed := absf(bend) > 1.0 / 95.0
			var w := 1.0 if kerbed else 0.7
			var up := 0.05 if kerbed else -0.02
			var kind := KERB if kerbed else TRACK
			# Flat paint, then a raised lip, then down into the ground.
			var steps := [[HALF_TRACK, 0.0], [HALF_TRACK + w * 0.8, up], [HALF_TRACK + w, up - 0.02], [HALF_TRACK + w + 0.35, -0.25]]
			for k in 3:
				var p: Array = steps[k]
				var q: Array = steps[k + 1]
				kit.pave([a + ra * (side * float(p[0])) + Vector3.UP * float(p[1]), a + ra * (side * float(q[0])) + Vector3.UP * float(q[1]), b + rb * (side * float(q[0])) + Vector3.UP * float(q[1]), b + rb * (side * float(p[0])) + Vector3.UP * float(p[1])], [6.0, 6.5, 6.5, 6.0], [along0, along0, along1, along1], kind, HALF_TRACK)
		# Gravel outside the tight bends, and tyres behind it.
		if absf(line[i].z) > 1.0 / 58.0:
			var side := -signf(bend)
			var far := a + ra * (side * 17.0)
			if _clear_of(pts, i, far, 11.0) and _clear_of(pts, i, b + rb * (side * 17.0), 11.0):
				kit.pave([a + ra * (side * 6.8) - Vector3.UP * 0.05, far - Vector3.UP * 0.05, b + rb * (side * 17.0) - Vector3.UP * 0.05, b + rb * (side * 6.8) - Vector3.UP * 0.05], [7.0, 17.0, 17.0, 7.0], [along0, along0, along1, along1], TRAP, HALF_TRACK)
				var room := absf(far.x) < 242.0 and far.z < 136.0
				if room and _clear_of(pts, i, a + ra * (side * 18.2), 9.5):
					for k in 4:
						var at := (a + ra * (side * 18.2)).lerp(b + rb * (side * 18.2), k / 4.0)
						var turn := kit.rng.randf() * TAU
						kit.tyres.append_array([cos(turn), 0.0, sin(turn), at.x, 0.0, 1.0, 0.0, -0.12, -sin(turn), 0.0, cos(turn), at.z])
	# Paddock and pit lane, joined to the main straight at both ends.
	kit.slab(-120.0, 120.0, -138.0, -98.0, APRON)
	kit.slab(-134.0, 134.0, -98.0, -91.0, PLAIN)
	for side: float in [-1.0, 1.0]:
		kit.slab(minf(side * 104.0, side * 134.0), maxf(side * 104.0, side * 134.0), -91.0, -89.0, PLAIN, -0.012)
	# The pit wall.
	for k in 24:
		var x := -84.0 + k * 7.0
		if absf(x) < 97.0:
			kit.block(kit.paint, Transform3D(Basis.IDENTITY, Vector3(x, 0.45, -90.9)), Vector3(6.9, 1.15, 0.28), Color(0.62, 0.61, 0.58) if k % 2 == 0 else Color(0.55, 0.54, 0.52), true)
			kit.block(kit.paint, Transform3D(Basis.IDENTITY, Vector3(x, 0.97, -90.9)), Vector3(6.92, 0.12, 0.3), Color(0.5, 0.04, 0.03) if k % 2 == 0 else Color(0.75, 0.75, 0.73))
	# Pit garages.
	var pits := Vector3(48.0, 0.02, -112.0)
	kit.building(pits, PITS, Vector2(66.0, 10.0))
	_stand(kit, Vector3(-6.0 * mirror, 0.0, -66.0))
	_gantry(kit, Vector3(20.0 * mirror, 0.0, -84.0))
	# Barriers along the outside of the straight's far side, before the stand.
	for k in 26:
		var x := -52.0 + k * 4.0
		kit.barriers.append_array([1.0, 0.0, 0.0, x, 0.0, 1.0, 0.0, -0.12, 0.0, 0.0, -1.0, -76.4])
	kit.boxes.append([Transform3D(Basis.IDENTITY, Vector3(-2.0, 0.4, -76.4)), Vector3(104.0, 1.0, 0.2)])
	# Flags by the way in.
	for k in 6:
		var p := Vector3(-14.0 - k * 5.0, 0.0, -134.0)
		kit.pole(kit.metal, p, p + Vector3.UP * 7.0, 0.05, Color(0.75, 0.75, 0.75))
		var tone: Color = [Color(0.6, 0.05, 0.04), Color(0.75, 0.75, 0.73), Color(0.05, 0.14, 0.42), Color(0.75, 0.5, 0.03), Color(0.05, 0.3, 0.14), Color(0.05, 0.05, 0.05)][k]
		for w in 5:
			var z := func(x: float) -> float: return 0.16 * sin(x * 4.2 + k) * x
			var x0 := 0.05 + w * 0.34
			var c := [p + Vector3(x0, 6.9, z.call(x0)), p + Vector3(x0 + 0.34, 6.9, z.call(x0 + 0.34)), p + Vector3(x0 + 0.34, 5.8, z.call(x0 + 0.34)), p + Vector3(x0, 5.8, z.call(x0))]
			var nrm: Vector3 = ((c[1] as Vector3) - c[0]).cross((c[2] as Vector3) - c[0]).normalized()
			kit.face(kit.paint, c, nrm, tone)
			kit.face(kit.paint, c, -nrm, tone)


## Whether a place keeps its distance from every part of the track but the nearby one.
static func _clear_of(pts: PackedVector3Array, i: int, at: Vector3, room: float) -> bool:
	var n := pts.size()
	for k in range(0, n, 2):
		var apart := absi(k - i)
		if mini(apart, n - apart) > 14 and pts[k].distance_squared_to(at) < room * room:
			return false
	return true


## A covered stand looking at the main straight (towards -z).
func _stand(kit: Kit, at: Vector3) -> void:
	const ROWS := 9
	const WIDE := 46.0
	var tones := [Color(0.42, 0.04, 0.035), Color(0.6, 0.6, 0.58), Color(0.04, 0.1, 0.28)]
	for r in ROWS:
		var y := 0.9 + r * 0.42
		var z := -4.0 + r * 0.85
		kit.block(kit.paint, Transform3D(Basis.IDENTITY, at + Vector3(0.0, y * 0.5 - 0.1, z)), Vector3(WIDE, y + 0.2, 0.86), Color(0.36, 0.355, 0.34))
		for k in 72:
			var x := -WIDE * 0.5 + 0.6 + k * 0.63
			if k % 24 > 21:
				continue # gangways
			kit.block(kit.paint, Transform3D(Basis.IDENTITY, at + Vector3(x, y + 0.2, z + 0.05)), Vector3(0.46, 0.08, 0.42), tones[(k / 24) % 3])
			kit.block(kit.paint, Transform3D(Basis(Vector3.RIGHT, 0.18), at + Vector3(x, y + 0.45, z + 0.29)), Vector3(0.46, 0.46, 0.06), tones[(k / 24) % 3])
	kit.boxes.append([Transform3D(Basis.IDENTITY, at + Vector3(0.0, 2.2, -0.4)), Vector3(WIDE, 4.6, 8.0)])
	for k in 6:
		var x := -WIDE * 0.5 + 0.8 + k * (WIDE - 1.6) / 5.0
		kit.block(kit.metal, Transform3D(Basis.IDENTITY, at + Vector3(x, 4.0, 4.0)), Vector3(0.26, 8.6, 0.26), Color(0.4, 0.41, 0.42))
		kit.block(kit.metal, Transform3D(Basis(Vector3.RIGHT, 0.1), at + Vector3(x, 8.0, -0.2)), Vector3(0.18, 0.4, 9.6), Color(0.4, 0.41, 0.42))
	kit.block(kit.paint, Transform3D(Basis(Vector3.RIGHT, 0.1), at + Vector3(0.0, 8.3, -0.3)), Vector3(WIDE + 1.0, 0.16, 10.2), Color(0.7, 0.7, 0.69))
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, at + Vector3(0.0, 4.6, 4.2)), Vector3(WIDE, 6.6, 0.12), Color(0.45, 0.45, 0.44))


func _gantry(kit: Kit, at: Vector3) -> void:
	for z: float in [-7.8, 7.8]:
		kit.block(kit.metal, Transform3D(Basis.IDENTITY, at + Vector3(0.0, 3.1, z)), Vector3(0.45, 6.6, 0.45), Color(0.35, 0.36, 0.37), true)
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, at + Vector3(0.0, 6.6, 0.0)), Vector3(0.7, 1.5, 16.2), Color(0.04, 0.045, 0.055))
	for face: float in [-1.0, 1.0]:
		for k in 5:
			kit.block(kit.paint, Transform3D(Basis.IDENTITY, at + Vector3(face * 0.37, 5.65, -1.6 + k * 0.8)), Vector3(0.1, 0.42, 0.42), Color(0.3, 0.015, 0.01))
		for k in 32:
			for r in 2:
				if (k + r) % 2 == 0:
					kit.block(kit.paint, Transform3D(Basis.IDENTITY, at + Vector3(face * 0.355, 7.05 + r * 0.25, -7.75 + k * 0.5)), Vector3(0.02, 0.25, 0.5), Color(0.8, 0.8, 0.78))
		kit.texts.append(["FARTHER RING", Transform3D(Basis(Vector3(0.0, 0.0, -face), Vector3.UP, Vector3(face, 0.0, 0.0)), at + Vector3(face * 0.37, 6.4, 0.0)), 0.8, Color(0.8, 0.8, 0.78)])


# ---------- quarry ----------

func _quarry(kit: Kit, _s: Dictionary) -> void:
	# Heaps of crushed stone.
	for h: Array in [[Vector3(42.0, -0.12, 24.0), 12.0, 7.6], [Vector3(-46.0, -0.12, 14.0), 10.0, 5.2], [Vector3(-26.0, -0.12, 30.0), 8.0, 4.2], [Vector3(56.0, -0.12, -14.0), 7.0, 3.6]]:
		_heap(kit, h[0], h[1], h[2])
	var steel := Color(0.4, 0.4, 0.39)
	var yellow := Color(0.72, 0.42, 0.03)
	# The crusher: a hopper on legs beside a tall iron shed.
	var base := Vector3(8.0, -0.12, 8.0)
	kit.building(base + Vector3(-6.5, 0.0, 6.0), SHED, Vector2(9.0, 8.0), PI)
	for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		kit.block(kit.paint, Transform3D(Basis.IDENTITY, base + Vector3(3.0 + q.x * 1.4, 2.5, q.y * 1.4)), Vector3(0.3, 5.4, 0.3), yellow, true)
	kit.loft(kit.paint, [[base + Vector3(3.0, 2.6, 0.0), 0.8, 0.8, yellow], [base + Vector3(3.0, 5.4, 0.0), 2.8, 2.8, yellow]], Transform3D.IDENTITY, 4)
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, base + Vector3(3.0, 5.3, 0.0)), Vector3(3.9, 0.1, 3.9), Color(0.05, 0.045, 0.04))
	# A belt carries the stone up to the biggest heap.
	var foot := base + Vector3(5.0, 1.2, 1.5)
	var head := Vector3(40.5, 9.4, 23.0)
	var way := (head - foot).normalized()
	var mid := (foot + head) * 0.5
	var turn := Basis.looking_at(way, Vector3.UP)
	var length := foot.distance_to(head)
	kit.block(kit.paint, Transform3D(turn, mid), Vector3(1.0, 0.08, length), Color(0.03, 0.03, 0.03))
	for side: float in [-1.0, 1.0]:
		for up: float in [-0.75, 0.12]:
			kit.block(kit.paint, Transform3D(turn, mid + turn * Vector3(side * 0.62, up, 0.0)), Vector3(0.1, 0.12, length), yellow)
		var bays := 16
		for k in bays:
			var z0 := -length * 0.5 + length * k / bays
			var z1 := z0 + length / bays
			var a := mid + turn * Vector3(side * 0.62, -0.75 if k % 2 == 0 else 0.12, z0)
			var b := mid + turn * Vector3(side * 0.62, 0.12 if k % 2 == 0 else -0.75, z1)
			kit.pole(kit.paint, a, b, 0.035, yellow)
	for t: float in [0.45, 0.8]:
		var p := foot.lerp(head, t)
		var out := turn * Vector3.RIGHT
		for side: float in [-1.0, 1.0]:
			kit.pole(kit.paint, p + out * (side * 0.6) - Vector3.UP * 0.7, Vector3(p.x, -0.3, p.z) + out * (side * 1.7), 0.09, steel)
	# A site office, and the digger.
	var hut := Vector3(-22.0, 0.35, -46.0)
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, hut + Vector3.UP * 1.3), Vector3(7.2, 2.5, 2.6), Color(0.5, 0.52, 0.5), true)
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, hut + Vector3.UP * 2.6), Vector3(7.4, 0.14, 2.8), Color(0.3, 0.31, 0.31))
	for x: float in [-2.2, 1.8]:
		kit.block(kit.metal, Transform3D(Basis.IDENTITY, hut + Vector3(x, 1.6, 1.3)), Vector3(1.6, 0.9, 0.06), Color(0.04, 0.05, 0.06))
	kit.block(kit.paint, Transform3D(Basis.IDENTITY, hut + Vector3(0.0, 1.1, 1.3)), Vector3(0.85, 2.0, 0.07), Color(0.12, 0.2, 0.3))
	for x: float in [-3.0, 0.0, 3.0]:
		kit.block(kit.paint, Transform3D(Basis.IDENTITY, hut + Vector3(x, -0.2, 0.0)), Vector3(0.5, 0.6, 2.4), Color(0.3, 0.3, 0.29))
	_digger(kit, Transform3D(Basis(Vector3.UP, 2.4), Vector3(-34.0, -0.12, 2.0)), yellow)


## A cone of loose stone, lumpy and with a rounded top.
func _heap(kit: Kit, at: Vector3, radius: float, height: float) -> void:
	const SIDES := 28
	const RINGS := 9
	var salt := kit.rng.randf() * 100.0
	var spot := func(r: int, k: int) -> Vector3:
		var a := TAU * float(k % SIDES) / SIDES
		var t := float(r) / RINGS
		var wide := radius * t * (1.0 + 0.09 * sin(a * 3.0 + salt) + 0.05 * sin(a * 7.0 + salt * 2.0))
		var up := height * (1.0 - sqrt(t * t + 0.012) + 0.05) * (1.0 + 0.05 * sin(a * 5.0 + salt + t * 6.0))
		return at + Vector3(cos(a) * wide, up if r < RINGS else -0.3, sin(a) * wide)
	for r in RINGS:
		for k in SIDES:
			var c := [spot.call(r, k), spot.call(r + 1, k), spot.call(r + 1, k + 1), spot.call(r, k + 1)]
			var order := [0, 1, 2, 0, 2, 3]
			if r > 0 and ((c[1] as Vector3) - c[0]).cross((c[2] as Vector3) - c[0]).y > 0.0 or r == 0 and ((c[1] as Vector3) - c[0]).cross((c[2] as Vector3) - c[0]).y > 0.0:
				order = [0, 2, 1, 0, 3, 2]
			for i: int in order:
				var p: Vector3 = c[i]
				var from := p - at
				kit.paving.set_normal(Vector3(from.x, radius * 0.9 * radius / height * 0.5 + 0.01, from.z).normalized() if r > 0 else Vector3(from.x * 0.4, radius * 0.5, from.z * 0.4).normalized())
				kit.paving.set_uv(Vector2(p.x, p.z))
				kit.paving.set_uv2(Vector2(TRAP, 5.0))
				kit.paving.add_vertex(p)
				kit.trap_faces.append(p)


func _digger(kit: Kit, at: Transform3D, yellow: Color) -> void:
	var dark := Color(0.05, 0.05, 0.05)
	for side: float in [-1.0, 1.0]:
		var ring: Array = []
		for part: Array in [[-2.0, 0.28], [-1.7, 0.46], [1.7, 0.46], [2.0, 0.28]]:
			ring.append([Vector3(side * 1.2, 0.48, part[0]), 0.3, part[1], dark])
		kit.loft(kit.paint, ring, at, 8)
		kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(side * 1.2, 0.48, 0.0)), Vector3(0.5, 0.5, 3.4), Color(0.12, 0.11, 0.1))
	kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.05, 0.0)), Vector3(1.5, 0.35, 1.8), dark)
	kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.85, 0.9)), Vector3(2.6, 1.3, 2.4), yellow)
	kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.7, 2.25)), Vector3(2.5, 1.0, 0.5), Color(0.1, 0.1, 0.1))
	kit.block(kit.metal, at * Transform3D(Basis.IDENTITY, Vector3(-0.8, 2.25, -0.95)), Vector3(1.0, 1.9, 1.5), Color(0.04, 0.05, 0.06))
	kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(-0.8, 3.24, -0.95)), Vector3(1.1, 0.1, 1.6), yellow)
	for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		kit.block(kit.paint, at * Transform3D(Basis.IDENTITY, Vector3(-0.8 + q.x * 0.5, 2.25, -0.95 + q.y * 0.75)), Vector3(0.08, 1.95, 0.08), yellow)
	# Boom, arm and bucket.
	var joints := [Vector3(0.35, 1.7, -0.6), Vector3(0.35, 4.6, -3.0), Vector3(0.35, 4.2, -4.6), Vector3(0.35, 1.5, -6.0)]
	for k in 3:
		var a: Vector3 = joints[k]
		var b: Vector3 = joints[k + 1]
		kit.block(kit.paint, at * Transform3D(Basis.looking_at((b - a).normalized(), Vector3.UP), (a + b) * 0.5), Vector3(0.36, 0.5 - 0.06 * k, a.distance_to(b) + 0.35), yellow)
	kit.pole(kit.metal, at * Vector3(0.35, 2.0, -1.6), at * Vector3(0.35, 3.8, -2.7), 0.08, Color(0.7, 0.7, 0.7))
	kit.pole(kit.metal, at * Vector3(0.35, 4.95, -3.4), at * Vector3(0.35, 4.6, -4.7), 0.07, Color(0.7, 0.7, 0.7))
	kit.loft(kit.paint, [[Vector3(-0.25, 1.05, -5.7), 0.55, 0.55, Color(0.16, 0.15, 0.14)], [Vector3(0.95, 1.05, -5.7), 0.55, 0.55, Color(0.16, 0.15, 0.14)]], at, 7)
	kit.boxes.append([at * Transform3D(Basis.IDENTITY, Vector3(0.0, 1.5, 0.3)), Vector3(3.0, 3.0, 4.4)])


# ---------- putting it in the scene ----------

func _deliver(result: Dictionary, key: Variant) -> void:
	if not _built.has(key):
		return
	var s: Dictionary = result["site"]
	var node := Node3D.new()
	var x := Vector3(float(s["ux"]), 0.0, float(s["uz"])) * _hand(s)
	var z := Vector3(float(s["vx"]), 0.0, float(s["vz"]))
	node.transform = Transform3D(Basis(x, Vector3.UP, z), Vector3(float(s["x"]) - world.origin_x, float(s["y"]), float(s["z"]) - world.origin_z))
	node.set_meta("wx", s["x"])
	node.set_meta("wz", s["z"])
	add_child(node)
	_built[key] = node
	var towns: Node = world.towns
	for part: Array in [["paving", _paving], ["paint", _paint], ["metal", _metal], ["glow", _glow]]:
		var mesh: ArrayMesh = result[part[0]]
		if mesh == null or mesh.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = part[1]
		if part[0] == "paving" or part[0] == "glow":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	for part: Array in [["roofs", "roof_material"]]:
		if (result[part[0]] as Array).is_empty() or towns == null:
			continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, result[part[0]], [], {}, flags)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = towns.get(part[1])
		node.add_child(mi)
	if result.has("built"):
		KitLook.ready_up()
		var from := [0.0, 160.0, 620.0]
		for lod in 3:
			for part: String in ["solid", "loose", "cut", "glass"]:
				var mesh: ArrayMesh = result["built"][lod][part]
				if mesh == null:
					continue
				var mi := MeshInstance3D.new()
				mi.mesh = mesh
				mi.material_override = KitLook.of(part, false)
				mi.visibility_range_begin = from[lod]
				mi.visibility_range_end = from[lod + 1] if lod < 2 else 0.0
				if lod == 2 or part == "glass":
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				node.add_child(mi)
	for part: Array in [["faces", 0], ["trap_faces", 1]]:
		if result.has(part[0]):
			var body := StaticBody3D.new()
			body.collision_layer = 1
			body.collision_mask = 0
			body.set_meta("surface", part[1])
			var col := CollisionShape3D.new()
			col.shape = result[part[0]]
			body.add_child(col)
			node.add_child(body)
	var solid := StaticBody3D.new()
	solid.collision_layer = 4
	solid.collision_mask = 0
	for b: Array in result["boxes"]:
		var shape := BoxShape3D.new()
		shape.size = b[1]
		var owner_id := solid.create_shape_owner(solid)
		solid.shape_owner_add_shape(owner_id, shape)
		solid.shape_owner_set_transform(owner_id, b[0])
	node.add_child(solid)
	for t: Array in result["texts"]:
		_texts.append([node, t])
	for part: Array in [["tyres", _tyres], ["barriers", _barrier]]:
		var buffer: PackedFloat32Array = result[part[0]]
		if buffer.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = part[1]
		mm.instance_count = buffer.size() / 12
		mm.buffer = buffer
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		Fades.far(mmi, 600.0)
		node.add_child(mmi)
		if part[0] == "tyres":
			world.knock.add_panels(mmi, buffer, 0.3, 0.9, 30.0, [_tyre, _tyre, _tyre])
	for c in node.find_children("*", "GeometryInstance3D", true, false):
		(c as Node).physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


## Puts up the lettering of one sign.
func _write() -> void:
	var one: Array = _texts.pop_front()
	if not is_instance_valid(one[0]) or (one[0] as Node).is_queued_for_deletion():
		return
	var t: Array = one[1]
	var text := TextMesh.new()
	text.text = t[0]
	text.font_size = 64
	text.pixel_size = float(t[2]) / 46.0
	text.depth = 0.0
	var look := StandardMaterial3D.new()
	look.albedo_color = t[3]
	look.roughness = 0.7
	look.cull_mode = BaseMaterial3D.CULL_DISABLED
	text.material = look
	var mi := MeshInstance3D.new()
	mi.mesh = text
	mi.transform = t[1]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	Fades.far(mi, 700.0)
	(one[0] as Node3D).add_child(mi)


func _on_shift(_delta: Vector3) -> void:
	for key: Variant in _built:
		var node: Node3D = _built[key]
		if node != null:
			node.position = Vector3(float(node.get_meta("wx")) - world.origin_x, node.position.y, float(node.get_meta("wz")) - world.origin_z)
