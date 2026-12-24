class_name World
extends Node3D
## The endless open world: terrain, roads, water and sky, generated around
## the player as they move. Positions inside the scene are kept close to zero
## by moving the scene's origin along with the player.

const SHIFT := 1024.0
const BIOME_NAMES := ["Hills", "Forest", "Mountains", "Desert", "Coast", "Farmland", "Town"]

var options: Dictionary = {}
var gen: WorldGen
var jobs := JobQueue.new()
var terrain: TerrainStreamer
var roads: RoadStreamer
var water: MeshInstance3D
var atmosphere: Node
var scatter: Node
var traffic: Node
var towns: Node
var roadside: Node
var tunnels: Node
var landmarks: Node
var knock: Knockables
var origin_x := 0.0
var origin_z := 0.0
var wetness := 0.0
var snow_cover := 0.0
var car_probe: CarProbe # what the player's car mirrors; hidden below High
var player: Vehicle
var driver: PlayerDriver
var focus_x := 0.0
var focus_z := 0.0
var shifted: Array[Callable] = [] # called with the offset when the origin moves
var sync_loading := false # finish all loading every tick; for runs faster than real time
var falls := 0
var shifts := 0
var _shift_pending := Vector3.ZERO
var _evict_timer := 90.0
var _verbose := Args.has("verbose")
var _verbose_timer := 1.0


func _ready() -> void:
	# Places can be chosen on the command line, for checks and screenshots.
	for key: String in ["start", "x", "z", "along", "seed"]:
		if Args.has(key) and not options.has(key):
			options[key] = Args.number(key, 0.0)
	gen = WorldGen.new()
	gen.set_seed(int(options.get("seed", Settings.v("world/seed"))))
	gen.set_hilliness(float(Settings.v("world/hilliness")))
	gen.set_road_twist(float(Settings.v("world/road_twist")))
	terrain = TerrainStreamer.new()
	terrain.name = "Terrain"
	terrain.gen = gen
	terrain.world = self
	terrain.jobs = jobs
	add_child(terrain)
	roads = RoadStreamer.new()
	roads.name = "Roads"
	roads.gen = gen
	roads.world = self
	roads.jobs = jobs
	add_child(roads)
	_build_water()
	knock = Knockables.new()
	knock.name = "Knockables"
	knock.world = self
	add_child(knock)
	shifted.append(knock.shift)
	for part: Array in [["atmosphere", "res://game/world/atmosphere.gd"], ["scatter", "res://game/world/scatter.gd"], ["traffic", "res://game/traffic/traffic.gd"], ["towns", "res://game/world/towns.gd"], ["roadside", "res://game/world/roadside.gd"], ["tunnels", "res://game/world/tunnels.gd"], ["landmarks", "res://game/world/landmarks.gd"]]:
		if ResourceLoader.exists(part[1]):
			var node: Node = load(part[1]).new()
			node.name = String(part[0]).capitalize()
			node.set("world", self)
			set(part[0], node)
			add_child(node)
	if atmosphere == null:
		_build_plain_sky()
	car_probe = CarProbe.new()
	car_probe.name = "CarProbe"
	add_child(car_probe)
	if atmosphere != null:
		car_probe.set_sky(atmosphere.env, atmosphere.light)
	_apply_probe()
	Settings.changed.connect(func(key: String) -> void:
		if key == "" or key.begins_with("graphics/"):
			_apply_probe())


## Cars mirror their surroundings from High upwards; below that they mirror the sky alone.
func _apply_probe() -> void:
	var on := ["low", "medium"].find(String(Settings.v("graphics/preset"))) < 0
	if car_probe.enabled != on:
		car_probe.enabled = on


func _build_water() -> void:
	water = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(60000.0, 60000.0)
	plane.subdivide_width = 0
	water.mesh = plane
	var m := ShaderMaterial.new()
	m.shader = load("res://game/shaders/water.gdshader")
	water.material_override = m
	water.position.y = -0.15
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(water)


func _build_plain_sky() -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = PhysicalSkyMaterial.new()
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.fog_enabled = true
	env.fog_density = 0.00012
	env.fog_aerial_perspective = 0.7
	env.fog_sky_affect = 0.0
	world_env.environment = env
	add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -40.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 400.0
	add_child(sun)


func to_local_pos(wx: float, wy: float, wz: float) -> Vector3:
	return Vector3(wx - origin_x, wy, wz - origin_z)


func set_player(v: Vehicle, d: PlayerDriver) -> void:
	knock.vehicle = v
	player = v
	driver = d
	car_probe.target = v
	if d != null:
		d.autodrive = Autodrive.new(self)
	for part in [atmosphere, scatter, traffic, towns]:
		if part != null and part.has_method("set_player"):
			part.set_player(v, d)


func _road_transform(hit: Dictionary, facing: Vector3) -> Transform3D:
	var tangent := Vector3(float(hit["tx"]), 0.0, float(hit["tz"]))
	if facing.length() > 0.01 and facing.dot(tangent) < 0.0:
		tangent = -tangent
	elif facing.length() <= 0.01 and Args.has("reverse"):
		tangent = -tangent # start facing the other way along the road
	var right := Vector3(-tangent.z, 0.0, tangent.x)
	# Sit in the right-hand lane for the direction faced.
	var lane := float(hit["half_width"]) * 0.5 * RoadCursor.side
	var wx := float(hit["x"]) + right.x * lane
	var wz := float(hit["z"]) + right.z * lane
	_prime(wx, wz)
	var y := gen.surface_at(wx, wz)[6] + 0.12
	return Transform3D(Basis.looking_at(tangent, Vector3.UP), to_local_pos(wx, y + 0.45, wz))


func _prime(wx: float, wz: float) -> void:
	focus_x = wx
	focus_z = wz
	_recentre(wx, wz)
	_apply_shift()
	roads.prime(wx, wz)
	terrain.prime(wx, wz)
	for part in [tunnels, landmarks]:
		if part != null:
			part.refresh()


func get_spawn() -> Transform3D:
	var want := int(options.get("start", Settings.v("world/start")))
	var near_x := float(options.get("x", 0.0))
	var near_z := float(options.get("z", 0.0))
	if want >= 9 and want <= 11:
		# 9 a race circuit, 10 an airfield, 11 a quarry: start inside it.
		var site := Landmarks.find(gen, near_x, near_z, {9: Landmarks.CIRCUIT, 10: Landmarks.AIRFIELD, 11: Landmarks.QUARRY}[want])
		if not site.is_empty():
			var from := Landmarks.start_of(site)
			if landmarks != null:
				landmarks.told = site
			_prime(from[0], from[1])
			return Transform3D(Basis.looking_at(from[2], Vector3.UP), to_local_pos(from[0], float(site["y"]) + 0.6, from[1]))
		want = -1
	var s := gen.find_spawn(near_x, near_z, want)
	var hit: Dictionary = {}
	if not s.is_empty():
		var road := gen.get_road(int(s["ci"]), int(s["cj"]), int(s["dir"]))
		if road.get("exists", false):
			var pts: PackedFloat64Array = road["points"]
			var bridge: PackedByteArray = road["bridge"]
			var n := pts.size() / 2
			var i := int(n * float(options.get("along", 0.45)))
			# Asked for a village, town or city: start on its edge, facing in.
			var place_type: int = {6: 2, 7: 3, 8: 1}.get(want, 0)
			var facing := Vector3.ZERO
			if place_type > 0 and not options.has("along") and n > 8:
				var at_b := int(road.get("b_type", 0)) == place_type and int(road.get("a_type", 0)) != place_type
				var end := n - 1 if at_b else 0
				var step := -1 if at_b else 1
				var gone := 0.0
				i = end
				while gone < 170.0 and i + step > 0 and i + step < n - 1:
					gone += Vector2(pts[(i + step) * 2] - pts[i * 2], pts[(i + step) * 2 + 1] - pts[i * 2 + 1]).length()
					i += step
				facing = Vector3(pts[end * 2] - pts[i * 2], 0.0, pts[end * 2 + 1] - pts[i * 2 + 1])
			while i < n - 2 and bridge[i] == 1:
				i += 1
			hit = gen.nearest_road(pts[i * 2], pts[i * 2 + 1], 50.0)
			if hit.get("found", false) and facing != Vector3.ZERO:
				return _road_transform(hit, facing)
	if hit.is_empty() or not hit.get("found", false):
		hit = gen.nearest_road(near_x, near_z, 4000.0)
	if not hit.get("found", false):
		_prime(near_x, near_z)
		return Transform3D(Basis.IDENTITY, to_local_pos(near_x, gen.height(near_x, near_z) + 1.0, near_z))
	return _road_transform(hit, Vector3.ZERO)


func recover(xf: Transform3D) -> Transform3D:
	var wx := xf.origin.x + origin_x
	var wz := xf.origin.z + origin_z
	var hit := gen.nearest_road(wx, wz, 1500.0)
	var facing := -xf.basis.z
	# On a race circuit: back onto the track, facing the way it is raced.
	var site: Dictionary = landmarks.inside(wx, wz) if landmarks != null else {}
	if not site.is_empty() and int(site["kind"]) == Landmarks.CIRCUIT:
		var line := Landmarks.line_of(site)
		var best := 0
		for i in line.size():
			if line[i].distance_squared_to(Vector2(wx, wz)) < line[best].distance_squared_to(Vector2(wx, wz)):
				best = i
		var at := line[best]
		var way := (line[(best + 1) % line.size()] - at).normalized()
		_prime(at.x, at.y)
		return Transform3D(Basis.looking_at(Vector3(way.x, 0.0, way.y), Vector3.UP), to_local_pos(at.x, float(site["y"]) + 0.6, at.y))
	if not hit.get("found", false):
		_prime(wx, wz)
		facing.y = 0.0
		facing = facing.normalized() if facing.length() > 0.01 else Vector3.FORWARD
		return Transform3D(Basis.looking_at(facing, Vector3.UP), to_local_pos(wx, gen.height(wx, wz) + 1.0, wz))
	return _road_transform(hit, facing)


## A place to put a vehicle near a world position: on the nearest road if
## there is one close by, otherwise on the ground. Faces the given way.
func teleport(wx: float, wz: float, facing: Vector3 = Vector3.ZERO, road_reach: float = 300.0) -> Transform3D:
	var hit := gen.nearest_road(wx, wz, road_reach) if road_reach > 0.0 else {}
	if hit.get("found", false):
		return _road_transform(hit, facing)
	_prime(wx, wz)
	if facing.length() < 0.01:
		facing = Vector3.FORWARD
	return Transform3D(Basis.looking_at(facing.normalized(), Vector3.UP), to_local_pos(wx, gen.height(wx, wz) + 0.8, wz))


## Height of the ground or road at a point in the scene.
func ground_at(pos: Vector3) -> float:
	return gen.surface_at(pos.x + origin_x, pos.z + origin_z)[6]


func surface_at(pos: Vector3) -> int:
	return int(gen.surface_at(pos.x + origin_x, pos.z + origin_z)[0])


## How enclosed a place is: 0 in the open, 1 well inside a tunnel.
func space_at(pos: Vector3) -> float:
	var s := gen.surface_at(pos.x + origin_x, pos.z + origin_z)
	if s[10] < 0.0 or pos.y > s[6] + 7.0 or pos.y < s[6] - 3.0:
		return 0.0
	return smoothstep(-2.0, 16.0, s[10])


func puddle_at(pos: Vector3) -> float:
	if wetness < 0.4:
		return 0.0
	var wx := pos.x + origin_x
	var wz := pos.z + origin_z
	var n := sin(wx * 0.071) * sin(wz * 0.063) + sin(wx * 0.23 + wz * 0.17) * 0.4
	return clampf((n - 0.75) * 3.0, 0.0, 1.0) * clampf((wetness - 0.4) * 2.5, 0.0, 1.0)


func describe(pos: Vector3) -> String:
	var b := gen.biome_at(pos.x + origin_x, pos.z + origin_z)
	if b[2] > 0.5:
		return "Mountains"
	if b[6] > 0.5:
		return "Desert"
	if b[8] > 0.5:
		return "Farmland"
	if b[7] > 0.5:
		return "Forest"
	if b[1] < 0.5:
		return "Coast"
	return "Hills"


func _recentre(wx: float, wz: float) -> bool:
	var nx: float = snappedf(wx, SHIFT)
	var nz: float = snappedf(wz, SHIFT)
	if absf(wx - origin_x) < SHIFT * 1.5 and absf(wz - origin_z) < SHIFT * 1.5:
		return false
	var delta := Vector3(origin_x - nx, 0.0, origin_z - nz)
	origin_x = nx
	origin_z = nz
	RenderingServer.global_shader_parameter_set("world_origin", Vector3(origin_x, 0.0, origin_z))
	terrain.shift_origin()
	roads.shift_origin()
	_shift_pending += delta
	shifts += 1
	return true


## Moves everything that moves on its own after the origin has changed.
func _apply_shift() -> Vector3:
	var delta := _shift_pending
	if delta == Vector3.ZERO:
		return delta
	_shift_pending = Vector3.ZERO
	if player != null and is_instance_valid(player):
		player.global_position += delta
		player.reset_physics_interpolation()
	for cb in shifted:
		cb.call(delta)
	return delta


func update_focus(pos: Vector3, vel: Vector3, dt: float) -> void:
	var wx := pos.x + origin_x
	var wz := pos.z + origin_z
	_recentre(wx, wz)
	pos += _apply_shift()
	# Look a little ahead of the car, so the land is ready before it arrives.
	focus_x = wx + vel.x * 1.2
	focus_z = wz + vel.z * 1.2
	terrain.update(focus_x, focus_z)
	roads.update(focus_x, focus_z, dt)
	water.position = Vector3(snappedf(pos.x, 64.0), -0.15, snappedf(pos.z, 64.0))
	# Safety net: never let the car fall through the world.
	if player != null:
		var ground := gen.surface_at(wx, wz)[6]
		if pos.y < ground - 4.0:
			falls += 1
			if OS.is_debug_build() or Args.has("verbose"):
				var info := gen.surface_at(wx, wz)
				print("fell through at (%.0f, %.0f): y %.1f, ground %.1f, road class %.0f, lateral %.1f, bridge %.0f, speed %.0f km/h" % [wx, wz, pos.y, ground, info[1], info[2], info[7], player.speed_kmh()])
			player.place(recover(player.global_transform))
	if sync_loading:
		jobs.drain()


func _exit_tree() -> void:
	jobs.finish()


func _process(dt: float) -> void:
	jobs.pump(2.5)
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		RenderingServer.global_shader_parameter_set("eye_pos", cam.global_position)
	if _verbose:
		_verbose_timer -= dt
		if _verbose_timer <= 0.0:
			_verbose_timer = 2.0
			print("world: %d fps, %d draw calls, %.1f M triangles, at (%.0f, %.0f) %s, chunks %d, jobs waiting %d, trees %d, grass squares %d" % [Engine.get_frames_per_second(), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1e6, focus_x, focus_z, describe(player.global_position) if player != null else "", terrain.chunks.size(), jobs.pending_count(), scatter.get("tree_count") if scatter != null else 0, (scatter.get("grass_cells") as Dictionary).size() if scatter != null else 0])
	_evict_timer -= dt
	if _evict_timer <= 0.0:
		_evict_timer = 90.0
		# Runs on a worker so the pause for re-indexing is never felt.
		jobs.add(1e9, func() -> int: return gen.evict_far(focus_x, focus_z, 42000.0), func(_n: int) -> void: pass)


## Finishes all loading in progress. Used by loading screens and tests.
func settle() -> void:
	terrain.update(focus_x, focus_z)
	roads.update(focus_x, focus_z, 1.0)
	for part in [tunnels, landmarks]:
		if part != null:
			part.refresh()
	jobs.drain()
