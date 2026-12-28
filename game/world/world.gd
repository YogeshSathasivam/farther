class_name World
extends Node3D
## The endless open world: terrain, roads, water and sky, generated around
## the player as they move. Positions inside the scene are kept close to zero
## by moving the scene's origin along with the player.

const SHIFT := 1024.0
const CLEAR_BEHIND := 17.0 # metres between a junction and a vehicle that is set down on a road: a lorry has its trailer behind it
const CLEAR_AHEAD := 13.0
const PARTS := [["atmosphere", "res://game/world/atmosphere.gd"], ["scatter", "res://game/world/scatter.gd"], ["traffic", "res://game/traffic/traffic.gd"], ["towns", "res://game/world/towns.gd"], ["people", "res://game/people/people.gd"], ["animals", "res://game/people/animals.gd"], ["roadside", "res://game/world/roadside.gd"], ["tunnels", "res://game/world/tunnels.gd"], ["bridges", "res://game/world/bridges.gd"], ["rails", "res://game/world/rail/rails.gd"], ["landmarks", "res://game/world/landmarks.gd"], ["sights", "res://game/world/sights.gd"]]
const BIOME_NAMES := ["Hills", "Forest", "Mountains", "Desert", "Coast", "Farmland", "Town"]

var options: Dictionary = {}
var gen: WorldGen
var jobs := JobQueue.new()
var terrain: TerrainStreamer
var roads: RoadStreamer
var places: Places # what is where, by name: settlements, fuel, stops, depots, addresses
var water: Waters
var atmosphere: Node
var scatter: Node
var traffic: Node
var towns: Node
var people: Node
var animals: Node
var roadside: Node
var tunnels: Node
var bridges: Node
var rails: Node # the railways, their crossings and trains
var landmarks: Node
var sights: Node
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
	if not bool(options.get("in_slices", false)):
		for step in build_steps():
			step.call()


## Everything that has to be made for a new world, in order. A drive started from the menus
## calls these a few at a time (options.in_slices), so that the loading screen never stands still.
func build_steps() -> Array[Callable]:
	var steps: Array[Callable] = [_build_ground, _build_roads]
	for part: Array in PARTS:
		steps.append(_build_part.bind(String(part[0]), String(part[1])))
	steps.append(_build_rest)
	return steps


## The land of the chosen world number.
static func make_gen(from: Dictionary) -> WorldGen:
	var made := WorldGen.new()
	made.set_seed(int(from.get("seed", Settings.v("world/seed"))))
	made.set_hilliness(float(from.get("hilliness", Settings.v("world/hilliness"))))
	made.set_road_twist(float(from.get("road_twist", Settings.v("world/road_twist"))))
	return made


func _build_ground() -> void:
	# Places can be chosen on the command line, for checks and screenshots.
	if not bool(options.get("own_place", false)):
		for key: String in ["start", "x", "z", "along", "seed"]:
			if Args.has(key) and not options.has(key):
				options[key] = Args.number(key, 0.0)
	jobs.hurry = bool(options.get("in_slices", false)) # until whoever hides the world shows it
	gen = options.get("gen") if options.get("gen") != null else make_gen(options)
	places = Places.new(gen)
	terrain = TerrainStreamer.new()
	terrain.name = "Terrain"
	terrain.gen = gen
	terrain.world = self
	terrain.jobs = jobs
	add_child(terrain)


func _build_roads() -> void:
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


func _build_part(part: String, path: String) -> void:
	if (options.get("without", []) as Array).has(part) or not ResourceLoader.exists(path):
		return
	var node: Node = load(path).new()
	node.name = part.capitalize()
	node.set("world", self)
	set(part, node)
	add_child(node)


func _build_rest() -> void:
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
	add_ready("land", _land_ready)
	add_ready("roads", _roads_ready)
	add_ready("the rest", _work_ready)
	if traffic != null and traffic.has_method("ready_share"):
		add_ready("traffic", traffic.ready_share)
	if people != null and people.has_method("ready_share"):
		add_ready("people", people.ready_share)
	if car_probe.enabled:
		add_ready("reflections", car_probe.ready_share)


# ---------- is it all there? ----------

var _ready_checks := {} # name -> function that gives 0..1
var _work_most := 1.0


## Another part of the game (traffic, people, ...) adds a function that says how much of it is in place,
## 0 to 1. The loading screen stays until every one of them says 1, or time runs out.
func add_ready(what: String, check: Callable) -> void:
	_ready_checks[what] = check


## How far each part has got, 0 to 1.
func ready_report() -> Dictionary:
	var out := {}
	for what: String in _ready_checks:
		var check: Callable = _ready_checks[what]
		out[what] = clampf(float(check.call()), 0.0, 1.0) if check.is_valid() else 1.0
	return out


func is_ready() -> bool:
	for share: float in ready_report().values():
		if share < 1.0:
			return false
	return true


## Whether the ground, roads and streets drawn round a place in the scene are the final ones. Without that no
## dark picture may be lifted, however long it has lasted: the car would stand in grass up to its roof.
func ground_finished(pos: Vector3, reach: float = 320.0) -> bool:
	var wx := pos.x + origin_x
	var wz := pos.z + origin_z
	return terrain.finished(wx, wz, reach) and roads.finished(wx, wz, reach)


func _land_ready() -> float:
	return terrain.ready_share()


func _roads_ready() -> float:
	return roads.ready_share()


## Houses, trees, grass, signs and the rest all come through the queue.
func _work_ready() -> float:
	if not jobs.needed():
		return 1.0
	var left := float(jobs.pending_count())
	_work_most = maxf(_work_most, left)
	return minf(1.0 - left / _work_most, 0.99)


## Cars mirror their surroundings from High upwards; below that they mirror the sky alone.
func _apply_probe() -> void:
	var on := ["low", "medium"].find(String(Settings.v("graphics/preset"))) < 0
	if car_probe.enabled != on:
		car_probe.enabled = on


func _build_water() -> void:
	water = Waters.new()
	water.name = "Waters"
	water.world = self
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


## Takes away the cars and the people that are where a vehicle has just been set down, and the cars that would run into
## it from behind. For right after a jump.
func make_room(v: Vehicle) -> void:
	var half := float(v.spec["length"]) * 0.5
	if traffic != null:
		for car: TrafficCar in (traffic.get("cars") as Array).duplicate():
			var at := v.to_local(car.global_position)
			var close := absf(at.x) < 2.4 and absf(at.z) < half + car.length * 0.5 + 3.0
			if car.temporary and absf(at.x) < 2.4 and at.z > 0.0 and at.z < 60.0 and car.is_moving_traffic() or close or _overlaps(v, car):
				traffic.call("remove", car)
	if people != null:
		for who: Person in (people.get("folk") as Dictionary).values():
			if who.job or who.vehicle != null:
				continue
			var at := who.place()
			var here := v.to_local(to_local_pos(at[0], at[1], at[2]))
			if absf(here.x) < 2.0 and absf(here.z) < half + 5.0:
				people.call("_drop", who)


## Whether any part of a vehicle, or of the trailer behind it, is where a car of the traffic or its trailer stands.
func _overlaps(v: Vehicle, car: TrafficCar) -> bool:
	var theirs: Array = [[car.global_position, car.heading, Vector2(car.half_w, car.length * 0.5)]]
	if car.trailer != null:
		theirs.append([car.trailer.global_position, car.trailer.way(), Vector2(float(car.trailer.spec["width"]), car.trailer.length) * 0.5])
	for b: WheeledBody in [v, v.trailer]:
		if b == null:
			continue
		var at := b.global_position
		var way := -b.global_transform.basis.z
		var size := Vector2(float(b.spec["width"]), float(b.spec["length"])) * 0.5 + Vector2(0.25, 1.0)
		for t: Array in theirs:
			var there: Vector3 = t[0]
			var its: Vector3 = t[1]
			if absf(there.y - at.y) < 4.0 and Traffic.boxes_touch(Vector2(at.x, at.z), Vector2(way.x, way.z).normalized(), size, Vector2(there.x, there.z), Vector2(its.x, its.z).normalized(), t[2]):
				return true
	return false


func set_player(v: Vehicle, d: PlayerDriver) -> void:
	knock.vehicle = v
	player = v
	driver = d
	car_probe.target = v
	if d != null:
		d.autodrive = Autodrive.new(self)
	for part in [atmosphere, scatter, traffic, towns, people, animals]:
		if part != null and part.has_method("set_player"):
			part.set_player(v, d)


## A place in a driving lane near a point on a road, facing as asked or as the road allows, and clear of junctions:
## a roundabout's island or the middle of a crossing is no place to set a vehicle down.
func _road_spot(hit: Dictionary, facing: Vector3) -> Dictionary:
	var spot := _lane_spot(hit, facing)
	if float(spot["short"]) <= 0.0:
		return spot
	# This road is too short to stand clear of both its ends: take the nearest one that is not.
	var tried := {hit["key"]: true}
	for reach: float in [50.0, 100.0, 170.0, 260.0, 400.0]:
		var best := {}
		var nearest := INF
		for i in 12:
			var way := Vector2.from_angle(TAU * i / 12.0) * reach
			var other := gen.nearest_road(float(hit["x"]) + way.x, float(hit["z"]) + way.y, reach * 0.6)
			if not other.get("found", false) or tried.has(other["key"]):
				continue
			tried[other["key"]] = true
			var there := _lane_spot(other, facing)
			var far := Vector2(float(there["x"]) - float(hit["x"]), float(there["z"]) - float(hit["z"])).length()
			if float(there["short"]) <= 0.0 and far < nearest:
				nearest = far
				best = there
		if not best.is_empty():
			return best
	return spot


## The same on one road only. "short" says by how many metres the road is too short to stand clear of its ends.
func _lane_spot(hit: Dictionary, facing: Vector3) -> Dictionary:
	var road := gen.get_road(int(hit["ci"]), int(hit["cj"]), int(hit["dir"]))
	var pts: PackedFloat64Array = road["points"]
	var along := PackedFloat64Array([0.0])
	for i in range(1, pts.size() / 2):
		along.append(along[i - 1] + Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1]).length())
	var at := lerpf(along[int(hit["index"])], along[int(hit["index"]) + 1], float(hit["t"]))
	var forward := not Args.has("reverse")
	if bool(road["one_way"]):
		forward = RoadCursor.side > 0.0
	elif facing.length() > 0.01:
		forward = facing.dot(Vector3(float(hit["tx"]), 0.0, float(hit["tz"]))) >= 0.0
	var from: float = float(road["a_radius"]) + (CLEAR_BEHIND if forward else CLEAR_AHEAD)
	var to: float = along[-1] - float(road["b_radius"]) - (CLEAR_AHEAD if forward else CLEAR_BEHIND)
	at = clampf(at, from, to) if from <= to else (from + to) * 0.5
	var k := clampi(along.bsearch(at) - 1, 0, along.size() - 2)
	var a := Vector2(pts[k * 2], pts[k * 2 + 1])
	var b := Vector2(pts[k * 2 + 2], pts[k * 2 + 3])
	var t := clampf((at - along[k]) / maxf(along[k + 1] - along[k], 0.01), 0.0, 1.0)
	# Round a bend the way turns from one piece of the road to the next.
	var next := clampi(k + (1 if t > 0.5 else -1), 0, along.size() - 2)
	var other := Vector2(pts[next * 2 + 2] - pts[next * 2], pts[next * 2 + 3] - pts[next * 2 + 1]).normalized()
	var way := other.lerp((b - a).normalized(), 0.5 + minf(t, 1.0 - t)).normalized() * (1.0 if forward else -1.0)
	var lane := RoadCursor.lane_of(road)
	var spot := {"x": lerpf(pts[k * 2], pts[k * 2 + 2], t) - way.y * lane, "z": lerpf(pts[k * 2 + 1], pts[k * 2 + 3], t) + way.x * lane, "facing": Vector3(way.x, 0.0, way.y), "road": true, "lift": 0.57, "short": from - to}
	if road["bridge"][k] or road["bridge"][k + 1]:
		# On a bridge it is the deck that carries the car, not the ground far below.
		var lean := lerpf(road["bank"][k], road["bank"][k + 1], t) * (lane if forward else -lane)
		spot["y"] = lerpf(road["y"][k], road["y"][k + 1], t) + lean - 0.12
	return spot


## Makes the ground and roads round a place at once.
func _prime(wx: float, wz: float) -> void:
	for step in _prime_steps(wx, wz):
		step.call()


func _prime_steps(wx: float, wz: float) -> Array[Callable]:
	var steps: Array[Callable] = [func() -> void:
		focus_x = wx
		focus_z = wz
		_recentre(wx, wz)
		_apply_shift(),
		roads.prime.bind(wx, wz)]
	for i in TerrainStreamer.AROUND.size():
		steps.append(terrain.prime_step.bind(wx, wz))
	for part: Node in [tunnels, bridges, rails, landmarks, sights]:
		if part != null:
			steps.append(part.refresh)
	return steps


## The same without holding up a frame, for behind a loading screen or a black picture.
## The heavy part is worked out on threads; what is left for the steps is only to put it in place.
func prime_slowly(wx: float, wz: float) -> void:
	var steps := _prime_steps(wx, wz)
	steps.pop_front().call()
	for part: Node in [roads, terrain, rails] if rails != null else [roads, terrain]:
		part.ask(wx, wz)
		while not part.has_near(wx, wz):
			jobs.pump(6.0)
			await get_tree().process_frame
			if not is_inside_tree():
				return
	await Slices.run(self, steps)


## Finds a place without making it: work that can be done on a thread. what is "spawn", "recover" or "teleport".
## The place is a dictionary for stand(), which wants the ground there to have been made.
func find_spot(what: String, at: Transform3D = Transform3D.IDENTITY, facing: Vector3 = Vector3.ZERO, reach: float = 300.0) -> Dictionary:
	match what:
		"spawn":
			return _spawn_spot()
		"recover":
			return _recover_spot(at)
	return _teleport_spot(at.origin.x, at.origin.z, facing, reach)


## Goes to a place found by find_spot() with the work spread over frames.
func arrive(spot: Dictionary) -> Transform3D:
	await prime_slowly(spot["x"], spot["z"])
	return stand(spot)


func get_spawn() -> Transform3D:
	return _go(_spawn_spot())


func _go(spot: Dictionary) -> Transform3D:
	var before := shifts
	_prime(spot["x"], spot["z"])
	if shifts != before:
		# Physics hears of moved things only at the end of a frame, and whoever asked will feel for the ground at once.
		for body: CollisionObject3D in find_children("*", "CollisionObject3D", true, false):
			body.force_update_transform()
	return stand(spot)


## Where a vehicle goes at a place whose ground is there.
func stand(spot: Dictionary) -> Transform3D:
	if spot.has("site"):
		landmarks.told = spot["site"]
	var x: float = spot["x"]
	var z: float = spot["z"]
	var y: float = spot["y"] if spot.has("y") else (gen.surface_at(x, z)[6] if bool(spot.get("road", false)) else gen.height(x, z))
	return Transform3D(Basis.looking_at(spot["facing"], Vector3.UP), to_local_pos(x, y + float(spot["lift"]), z))


func _spawn_spot() -> Dictionary:
	if options.has("at"):
		# Exactly here, on the road that is nearest: {x, z, fx, fz}.
		var at: Dictionary = options["at"]
		# A job that begins here begins facing the way to it.
		var off: Dictionary = (options.get("job", {}) as Dictionary).get("off", {})
		if not off.is_empty():
			at = {"x": at["x"], "z": at["z"], "fx": off["fx"], "fz": off["fz"]}
		return _teleport_spot(float(at["x"]), float(at["z"]), Vector3(float(at.get("fx", 0.0)), 0.0, float(at.get("fz", -1.0))), 400.0)
	var want := int(options.get("start", Settings.v("world/start")))
	var near_x := float(options.get("x", 0.0))
	var near_z := float(options.get("z", 0.0))
	if want >= 9 and want <= 11: # and 12 is a motorway
		# 9 a race circuit, 10 an airfield, 11 a quarry: start inside it.
		var site := Landmarks.find(gen, near_x, near_z, {9: Landmarks.CIRCUIT, 10: Landmarks.AIRFIELD, 11: Landmarks.QUARRY}[want])
		if not site.is_empty():
			var from := Landmarks.start_of(site)
			var spot := {"x": float(from[0]), "z": float(from[1]), "facing": from[2], "y": float(site["y"]), "lift": 0.6}
			if landmarks != null:
				spot["site"] = site
			return spot
		want = -1
	if want == 4 and not options.has("along"):
		var shore := shore_of(gen, near_x, near_z)
		if not shore.is_empty():
			var by_it := gen.nearest_road(shore["x"], shore["z"], 50.0)
			if by_it.get("found", false):
				return _road_spot(by_it, shore["facing"])
	var s := gen.find_spawn(near_x, near_z, want)
	if String(options.get("vehicle", "")) in ["bus", "lorry"] and not options.has("along"):
		# Something long begins where it can pass whoever comes the other way: the same kind of country, on a wider road.
		for k in 13:
			var out := Vector2.ZERO if k == 0 else Vector2.from_angle(k * TAU / 6.0 + k / 7 * 0.5) * (3000.0 if k < 7 else 7000.0)
			var other := gen.find_spawn(near_x + out.x, near_z + out.y, want)
			if other.is_empty():
				continue
			var d := gen.get_road(int(other["ci"]), int(other["cj"]), int(other["dir"]))
			if d.get("exists", false) and RoadCursor.fits_long(d):
				s = other
				break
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
			if want >= 0 and want <= 5 and not options.has("along"):
				i = stretch_of(gen, pts, i, want)
			while i < n - 2 and bridge[i] == 1:
				i += 1
			hit = gen.nearest_road(pts[i * 2], pts[i * 2 + 1], 50.0)
			if hit.get("found", false) and facing != Vector3.ZERO:
				return _road_spot(hit, facing)
	if hit.is_empty() or not hit.get("found", false):
		hit = gen.nearest_road(near_x, near_z, 4000.0)
	if not hit.get("found", false):
		return {"x": near_x, "z": near_z, "facing": Vector3.FORWARD, "lift": 1.0}
	return _road_spot(hit, Vector3.ZERO)


## The point of a road nearest to number i where the country is what was asked for, and still is a little further
## on both sides. A road through the hills may well run through a wood at number i.
static func stretch_of(from: WorldGen, pts: PackedFloat64Array, i: int, want: int) -> int:
	var n := pts.size() / 2
	var kept := {}
	var fits := func(k: int) -> bool:
		if not kept.has(k):
			kept[k] = country(from, pts[k * 2], pts[k * 2 + 1]) == BIOME_NAMES[want]
		return kept[k]
	var step := maxi(n / 40, 1)
	for wide: int in [2, 1, 0]:
		for off in range(0, n, step):
			for k: int in [i + off, i - off]:
				if k < n / 8 or k >= n - n / 8:
					continue
				if fits.call(k) and fits.call(clampi(k + wide * step, 0, n - 1)) and fits.call(clampi(k - wide * step, 0, n - 1)):
					return k
	return i


## A place on a road from which the sea can be seen, and the way to it: {x, z, facing, away}. The coast is a broad
## strip, and most roads in it never come near the water, so a few of them are tried.
static func shore_of(from: WorldGen, near_x: float, near_z: float) -> Dictionary:
	var best := {}
	var tried := {}
	for q in 13:
		var o := Vector2.ZERO if q == 0 else Vector2.from_angle(q * TAU / 6.0 + q / 7 * 0.5) * (4000.0 if q < 7 else 8000.0)
		var s := from.find_spawn(near_x + o.x, near_z + o.y, 4)
		if s.is_empty():
			continue
		var name := "%d,%d,%d" % [int(s["ci"]), int(s["cj"]), int(s["dir"])]
		if tried.has(name):
			continue
		tried[name] = true
		var road := from.get_road(int(s["ci"]), int(s["cj"]), int(s["dir"]))
		if not road.get("exists", false):
			continue
		var pts: PackedFloat64Array = road["points"]
		var bridge: PackedByteArray = road["bridge"]
		var n := pts.size() / 2
		for k in range(n / 8, n - n / 8, maxi(n / 24, 1)):
			if bridge[k] == 1:
				continue
			for reach: float in [70.0, 110.0, 160.0, 240.0, 350.0]:
				if not best.is_empty() and reach >= float(best["away"]):
					break
				for d in 12:
					var way := Vector2.from_angle(d * TAU / 12.0)
					if from.height(pts[k * 2] + way.x * reach, pts[k * 2 + 1] + way.y * reach) < -1.0:
						best = {"x": pts[k * 2], "z": pts[k * 2 + 1], "facing": Vector3(way.x, 0.0, way.y), "away": reach}
						break
		if not best.is_empty() and float(best["away"]) <= 110.0:
			break
	return best


func recover(xf: Transform3D) -> Transform3D:
	return _go(_recover_spot(xf))


func _recover_spot(xf: Transform3D) -> Dictionary:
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
		return {"x": at.x, "z": at.y, "facing": Vector3(way.x, 0.0, way.y), "y": float(site["y"]), "lift": 0.6}
	if not hit.get("found", false):
		facing.y = 0.0
		facing = facing.normalized() if facing.length() > 0.01 else Vector3.FORWARD
		return {"x": wx, "z": wz, "facing": facing, "lift": 1.0}
	return _road_spot(hit, facing)


## A place to put a vehicle near a world position: on the nearest road if
## there is one close by, otherwise on the ground. Faces the given way.
func teleport(wx: float, wz: float, facing: Vector3 = Vector3.ZERO, road_reach: float = 300.0) -> Transform3D:
	return _go(_teleport_spot(wx, wz, facing, road_reach))


func _teleport_spot(wx: float, wz: float, facing: Vector3, road_reach: float) -> Dictionary:
	var hit := gen.nearest_road(wx, wz, road_reach) if road_reach > 0.0 else {}
	if hit.get("found", false):
		return _road_spot(hit, facing)
	if facing.length() < 0.01:
		facing = Vector3.FORWARD
	return {"x": wx, "z": wz, "facing": facing.normalized(), "lift": 0.8}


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
	return country(gen, pos.x + origin_x, pos.z + origin_z)


## What kind of country lies at a place in the world, one of BIOME_NAMES.
static func country(from: WorldGen, wx: float, wz: float) -> String:
	var b := from.biome_at(wx, wz)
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


## What was worked out ahead of need is kept by the generator. Nobody waits for it, see JobQueue.PASSING.
func laid_ahead(_nothing: Variant) -> void:
	pass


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
	water.shift_origin()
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


## The first look around of every part, one after the other: for Slices, before the world is woken, because in one
## frame together they would hold up the picture.
func wake_steps(pos: Vector3) -> Array[Callable]:
	focus_x = pos.x + origin_x
	focus_z = pos.z + origin_z
	var steps: Array[Callable] = [terrain.update.bind(focus_x, focus_z), roads.update.bind(focus_x, focus_z, 1.0), water.update.bind(focus_x, focus_z)]
	for part: Node in [towns, scatter, roadside, tunnels, bridges, landmarks, sights, animals, people]:
		if part != null:
			steps.append(Callable(part, "_process").bind(1.0 / 60.0))
	return steps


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
	water.update(focus_x, focus_z)
	# Safety net: never let the car fall through the world.
	if player != null:
		var ground := gen.surface_at(wx, wz)[6]
		if pos.y < ground - 4.0:
			falls += 1
			if OS.is_debug_build() or Args.has("verbose"):
				var info := gen.surface_at(wx, wz)
				print("fell through at (%.0f, %.0f): y %.1f, ground %.1f, road class %.0f, lateral %.1f, bridge %.0f, speed %.0f km/h" % [wx, wz, pos.y, ground, info[1], info[2], info[7], player.speed_kmh()])
			player.place(recover(player.global_transform))
			make_room(player)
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
	water.update(focus_x, focus_z)
	for part in [tunnels, bridges, landmarks, sights]:
		if part != null:
			part.refresh()
	jobs.drain()
