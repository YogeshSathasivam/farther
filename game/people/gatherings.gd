class_name Gatherings
extends RefCounted
## People who are not just passing by: they wait at bus stops, stand about and stroll in squares, parks and in front of
## stations, and go into and come out of buildings by their doors.

enum Use { STOP, OPEN, GATE }

const REACH := 210.0
const BENCH_SEEN := 70.0 # benches are known only near the car, so somebody who sits still may fade in from here
const FRONT := {9: 7.0, 24: 3.0} # station, café: only the strip before the building


class Spot:
	var use := Use.STOP
	var id := Vector3i.ZERO # of the facility, for stops
	var x := 0.0
	var y := 0.0
	var z := 0.0
	var face := Vector2(0.0, 1.0) # towards the street
	var half := Vector2(2.0, 0.7) # across, and from back to front
	var most := 4
	var seed_value := 0
	var folk: Array[Person] = []
	var gate: Rails.Crossing # for those who wait at a level crossing


var people: People
var world: World
var _cells := {} # cell -> [Spot], or null while it is sorted
var _near: Array[Spot] = []
var _next := 0.0
var _rng := RandomNumberGenerator.new()
var _shape := PhysicsShapeQueryParameters3D.new()
var _doors: Array = []
var _doors_at := Vector2.INF
var _benches: Array = []
var _benches_at := Vector2.INF
var _benches_until := 0.0
var _doors_until := 0.0
var bench := Spot.new() # stands for all benches
var _seated := {} # which place on which bench -> Person
var _gates := {} # id of a level crossing -> Spot


func _init(p: People) -> void:
	people = p
	world = p.world
	_rng.randomize()
	var body := CapsuleShape3D.new()
	body.radius = 0.32
	body.height = 1.5
	_shape.shape = body
	_shape.collision_mask = 1


## Called four times a second.
func update(clock: float, here: Vector2, cam: Camera3D, filling: bool) -> void:
	if not "owned" in world.roads:
		return
	if clock >= _next or filling:
		_next = clock + 1.5
		_find(here)
	_fill_benches(clock, here, cam, filling)
	_wait_at_gates(here, cam, filling)
	for s in _near:
		s.folk = s.folk.filter(func(p: Person) -> bool: return p.alive() and p.fading >= 0.0 and p.busy in ["stop", "about", "stroll", "talk", "sit"])
		var aim := roundi(s.most * people.busyness() * people.level() * (0.55 + 0.9 * _share(s, int(clock / 240.0))))
		if s.use == Use.STOP and float(world.towns.get("night")) > 0.05:
			for p in s.folk:
				if p.roofed and p.busy == "stop":
					people.crowd.sim.set_lit(p.id, float(world.towns.get("night")))
		if s.folk.size() >= aim:
			continue
		var d := here.distance_to(Vector2(s.x, s.z))
		if d > REACH:
			continue
		var seen := people.in_view(cam, world.to_local_pos(s.x, s.y + 1.0, s.z)) or d < maxf(s.half.x, s.half.y) + People.NEAR
		if filling or not seen or d > People.SEEN:
			_add(s, filling or not seen)


## Now and then somebody on foot stands before the closed barriers beside a station.
func _wait_at_gates(here: Vector2, cam: Camera3D, filling: bool) -> void:
	if world.rails == null:
		return
	var there := {}
	for c: Rails.Crossing in (world.rails as Rails).gates_near(here, REACH):
		there[c.id] = true
		if not _gates.has(c.id):
			var made := Spot.new()
			made.use = Use.GATE
			made.gate = c
			_gates[c.id] = made
		var s: Spot = _gates[c.id]
		s.gate = c
		s.folk = s.folk.filter(func(p: Person) -> bool: return p.alive() and p.fading >= 0.0)
		if c.state == 0 or not s.folk.is_empty() or _rng.randf() > 0.12 * people.busyness() * people.level():
			continue
		var at := _beside_gate(c, 1.0 if _rng.randf() < 0.5 else -1.0)
		var d := here.distance_to(Vector2(at[0], at[2]))
		var seen := people.in_view(cam, world.to_local_pos(at[0], at[1] + 1.0, at[2])) or d < People.NEAR
		if (seen and not filling and d <= People.SEEN) or not _free(at[0], at[1], at[2]):
			continue
		var p := people.somebody(at, atan2(c.x - at[0], c.z - at[2]) + PI, filling or not seen, true)
		if p != null:
			p.busy = "stop"
			p.spot = s
			p.until = people.clock + 1.0
			s.folk.append(p)
	for id: Vector4i in _gates.keys():
		if not there.has(id):
			for p: Person in (_gates[id] as Spot).folk:
				if p.alive():
					p.fading = -1.0
			_gates.erase(id)


## Beside the road, before the barrier. way: 1 or -1, which side of the tracks.
func _beside_gate(c: Rails.Crossing, way: float) -> PackedFloat64Array:
	var along := (c.reach + 3.4) * way
	var off := (c.half_width + 1.7) * way
	var x := c.x + c.rx * along - c.rz * off
	var z := c.z + c.rz * along + c.rx * off
	return PackedFloat64Array([x, people.ground(x, c.y, z), z])


## Over the tracks once the barriers are up, on the edge of the road, and on along it.
func _mind_gate(p: Person, s: Spot) -> void:
	p.until = people.clock + 0.5
	if p.busy == "about": # over, and out of sight or far away before they go
		var at := p.place()
		if not people.in_view(people.get_viewport().get_camera_3d(), world.to_local_pos(at[0], at[1] + 1.0, at[2])):
			p.fading = -1.0
		return
	var c := s.gate
	if c.state != 0 or c.arm > 0.0:
		people.crowd.sim.look_at(p.id, _rng.randf_range(-60.0, 60.0) if _rng.randf() < 0.1 else 0.0, 0.0)
		return
	if (world.rails as Rails).next_train(c, 40.0).x < 40.0:
		return # not enough time to walk over
	var from := p.place()
	var way := 1.0 if (from[0] - c.x) * c.rx + (from[2] - c.z) * c.rz > 0.0 else -1.0
	var line := PackedFloat64Array()
	for step: Array in [[c.reach + 1.0, c.half_width - 0.6], [-c.reach - 1.0, c.half_width - 0.6], [-c.reach - 4.0, c.half_width + 1.4], [-c.reach - 45.0, c.half_width + 1.4]]:
		var along := float(step[0]) * way
		var off := float(step[1]) * way
		var x := c.x + c.rx * along - c.rz * off
		var z := c.z + c.rz * along + c.rx * off
		line.append_array([x, people.ground(x, c.y, z), z])
	people.crowd.sim.look_at(p.id, 0.0, 0.0)
	people.walk_line(p, line, p.pace)
	p.busy = "stroll"


## Benches, as towns.benches_near(x, z, reach) gives them: [x, y, z, yaw the sitter faces]. Two may share one.
func _fill_benches(clock: float, here: Vector2, cam: Camera3D, filling: bool) -> void:
	if not world.towns.has_method("benches_near"):
		return
	if here.distance_to(_benches_at) > 25.0 or clock > _benches_until:
		_benches_at = here
		_benches_until = clock + 4.0 # more may have been built since
		_benches = world.towns.call("benches_near", here.x, here.y, 140.0)
	for key: Vector3i in _seated.keys():
		if not (_seated[key] as Person).alive() or (_seated[key] as Person).busy != "sit":
			_seated.erase(key)
	var share := people.busyness() * people.level() * (0.1 if people.wet() else 0.55)
	for b: Array in _benches:
		var at := Vector2(b[0], b[2])
		var d := here.distance_to(at)
		for side in 2:
			var key := Vector3i(roundi(at.x * 4.0), roundi(at.y * 4.0), side)
			if _seated.has(key) or float(hash(Vector4i(key.x, key.y, side, int(clock / 300.0))) % 1000) / 1000.0 > share:
				continue
			var seen := people.in_view(cam, world.to_local_pos(at.x, float(b[1]) + 1.0, at.y))
			if not filling and (d < BENCH_SEEN if seen else d < People.NEAR):
				continue
			var yaw := float(b[3])
			var right := Vector2(cos(yaw), -sin(yaw)) * (0.42 if side == 0 else -0.42)
			var p := people.somebody(PackedFloat64Array([at.x + right.x, float(b[1]), at.y + right.y]), yaw + PI, filling or not seen, true)
			if p == null:
				return
			people.sit_on(p, 0.465)
			_seated[key] = p


static func _share(s: Spot, part: int) -> float:
	return float(hash(Vector2i(s.seed_value, part)) % 1000) / 1000.0


func _find(here: Vector2) -> void:
	var owned: Dictionary = world.roads.get("owned")
	for cell: Vector2i in owned:
		if not _cells.has(cell):
			_cells[cell] = null
			world.jobs.add(400.0, _sort.bind(owned[cell]), _sorted.bind(cell))
	for cell: Vector2i in _cells.keys():
		if not owned.has(cell):
			_cells.erase(cell)
	_near.clear()
	for cell: Vector2i in _cells:
		if _cells[cell] == null:
			continue
		for s: Spot in _cells[cell]:
			if absf(s.x - here.x) < REACH + 60.0 and absf(s.z - here.y) < REACH + 60.0:
				_near.append(s)


static func _sort(d: Dictionary) -> Array:
	var out: Array = []
	for list: Array in [d.get("facilities", []), d.get("lots", [])]:
		for l: Dictionary in list:
			var use := int(l["use"])
			if not use in [LotUse.BUS_STOP, LotUse.SQUARE, LotUse.PARK, LotUse.STATION, LotUse.CAFE]:
				continue
			var s := Spot.new()
			s.x = float(l["x"])
			s.y = float(l["y"])
			s.z = float(l["z"])
			s.face = Vector2(sin(float(l["yaw"])), cos(float(l["yaw"])))
			s.seed_value = int(l["seed"])
			s.id = l.get("id", Vector3i.ZERO)
			var w := float(l["w"])
			var deep := float(l["d"])
			if use == LotUse.BUS_STOP:
				s.half = Vector2(1.7, 0.35)
				s.most = 5 if int(l["district"]) in [2, 3, 4, 5] else 2
			else:
				s.use = Use.OPEN
				if FRONT.has(use):
					var strip := minf(float(FRONT[use]), deep * 0.3)
					s.x += s.face.x * (deep * 0.5 - strip * 0.5)
					s.z += s.face.y * (deep * 0.5 - strip * 0.5)
					deep = strip
				s.half = Vector2(maxf(w * 0.5 - 1.5, 1.0), maxf(deep * 0.5 - 1.2, 0.8))
				s.most = clampi(roundi(w * deep / (36.0 if use == LotUse.SQUARE else 140.0)), 2, 30)
			out.append(s)
			for q: Dictionary in l.get("platforms", []):
				# Under the roof, some way back from the edge, looking at the tracks.
				var back := Vector2(sin(float(q["yaw"])), cos(float(q["yaw"])))
				for u: float in [-12.0, 0.0, 12.0]:
					var wait := Spot.new()
					wait.x = float(q["x"]) - back.y * u + back.x * 0.4
					wait.z = float(q["z"]) + back.x * u + back.y * 0.4
					wait.y = float(q["y"])
					wait.face = -back
					wait.half = Vector2(1.7, 0.35)
					wait.most = 3 if bool(l.get("big", false)) else 1
					wait.seed_value = int(l["seed"]) + roundi(u) + roundi(back.x * 100.0)
					out.append(wait)
	return out


func _sorted(found: Array, cell: Vector2i) -> void:
	if _cells.has(cell):
		_cells[cell] = found


func _add(s: Spot, instant: bool) -> void:
	if s.use == Use.STOP:
		_wait_at(s, instant)
		return
	var at := _free_place(s)
	if at.is_empty():
		return
	if _rng.randf() < 0.45:
		var pair := people.talkers(at, _rng.randf() * TAU, instant)
		for p in pair:
			p.spot = s
			s.folk.append(p)
		return
	var p := people.somebody(at, _rng.randf() * TAU, instant, true)
	if p == null:
		return
	p.busy = "about"
	p.spot = s
	p.until = people.clock + _rng.randf_range(2.0, 25.0)
	s.folk.append(p)


## In the shelter or beside it, a step back from the kerb, looking at the road.
func _wait_at(s: Spot, instant: bool) -> void:
	var right := Vector2(-s.face.y, s.face.x)
	for tries in 8:
		var u := _rng.randf_range(-1.5, 1.5) if tries < 5 else _rng.randf_range(2.3, 4.2) * (1.0 if _rng.randf() < 0.5 else -1.0)
		var v := _rng.randf_range(-0.3, 0.3)
		var x := s.x + right.x * u + s.face.x * v
		var z := s.z + right.y * u + s.face.y * v
		var near := false
		for p in s.folk:
			var q := p.place()
			near = near or Vector2(q[0] - x, q[2] - z).length() < 0.62
		if near:
			continue
		var y := people.ground(x, s.y + 0.1, z)
		if not _free(x, y, z):
			continue
		var p := people.somebody(PackedFloat64Array([x, y, z]), atan2(-s.face.x, -s.face.y) + _rng.randfn(0.0, 0.25), instant, true, tries < 5, s.folk)
		if p != null:
			p.busy = "stop"
			p.roofed = tries < 5
			p.spot = s
			p.until = people.clock + _rng.randf_range(1.0, 9.0)
			s.folk.append(p)
		return


func _free(x: float, y: float, z: float) -> bool:
	_shape.transform = Transform3D(Basis.IDENTITY, world.to_local_pos(x, y + 1.02, z))
	return people.get_world_3d().direct_space_state.intersect_shape(_shape, 1).is_empty()


## Whether somebody can walk straight from one place to another without running into anything.
func _free_way(a: PackedFloat64Array, b: PackedFloat64Array) -> bool:
	var from := world.to_local_pos(a[0], a[1] + 1.05, a[2])
	_shape.transform = Transform3D(Basis.IDENTITY, from)
	_shape.motion = world.to_local_pos(b[0], b[1] + 1.05, b[2]) - from
	var hit := people.get_world_3d().direct_space_state.cast_motion(_shape)
	_shape.motion = Vector3.ZERO
	return hit.is_empty() or hit[0] > 0.999


func _on_road(x: float, z: float) -> bool:
	var at := world.gen.surface_at(x, z)
	return at[1] >= 0.0 and at[10] < 0.0 and at[4] < at[3] + 0.3


func _free_place(s: Spot) -> PackedFloat64Array:
	for tries in 4:
		var u := _rng.randf_range(-s.half.x, s.half.x)
		var v := _rng.randf_range(-s.half.y, s.half.y)
		var x := s.x - s.face.y * u + s.face.x * v
		var z := s.z + s.face.x * u + s.face.y * v
		var y := people.ground(x, s.y + 0.1, z)
		if absf(y - s.y) < 0.5 and not _on_road(x, z) and _free(x, y, z):
			return PackedFloat64Array([x, y, z])
	return PackedFloat64Array()


## The next thing for somebody who stands or strolls about.
func mind(p: Person) -> void:
	var s: Spot = p.spot
	var sim := people.crowd.sim
	if p.busy == "stroll":
		if sim.doing(p.id) == 3:
			p.busy = "about"
			p.until = people.clock + _rng.randf_range(4.0, 40.0)
			sim.play(p.id, p.idle, 0.3)
		return
	if people.clock < p.until or sim.doing(p.id) >= 4:
		return
	if s != null and s.use == Use.GATE:
		_mind_gate(p, s)
		return
	if p.busy == "stop":
		# A look along the road for the bus, then straight ahead again.
		p.until = people.clock + _rng.randf_range(1.5, 9.0)
		sim.look_at(p.id, _rng.randf_range(35.0, 70.0) * (1.0 if _rng.randf() < 0.5 else -1.0) if _rng.randf() < 0.45 else _rng.randf_range(-15.0, 15.0), 0.0)
		return
	if s == null:
		p.fading = -1.0
		return
	if s == bench: # frightened off it: there is nowhere to stroll about, so on along the nearest pavement
		sim.look_at(p.id, 0.0, 0.0)
		p.spot = null
		p.busy = ""
		p.way = 0
		return
	p.until = people.clock + 2.0
	sim.look_at(p.id, _rng.randf_range(-40.0, 40.0), 0.0)
	var to := _free_place(s)
	if to.is_empty() or not _free_way(p.place(), to):
		return
	sim.look_at(p.id, 0.0, 0.0)
	people.walk_line(p, to, p.pace * 0.85)
	p.busy = "stroll"


## Those who wait at a bus stop, by the id of the facility. A bus job may call board() on each; set job first.
func waiting_at(id: Vector3i) -> Array[Person]:
	for s in _near:
		if s.use == Use.STOP and s.id == id:
			return s.folk.filter(func(p: Person) -> bool: return p.alive() and p.busy == "stop")
	return []


## A door that somebody on the pavement could go in by, as [x, y, z, yaw it faces], or [].
func door_near(x: float, z: float, reach: float) -> Array:
	if not world.towns.has_method("doors_near"):
		return []
	var here := Vector2(x, z)
	if here.distance_to(_doors_at) > 25.0 or people.clock > _doors_until:
		_doors_at = here
		_doors_until = people.clock + 4.0
		_doors = world.towns.call("doors_near", x, z, 45.0)
	var good: Array = []
	for d: Array in _doors:
		if here.distance_to(Vector2(d[0], d[2])) < reach:
			good.append(d)
	return good[_rng.randi() % good.size()] if not good.is_empty() else []


## Whether the way between the pavement and a door is open.
func way_to_door(x: float, y: float, z: float, door: Array) -> bool:
	var out := Vector2(sin(float(door[3])), cos(float(door[3])))
	return absf(float(door[1]) - y) < 0.9 and _free_way(PackedFloat64Array([x, y + 0.15, z]), PackedFloat64Array([float(door[0]) + out.x * 0.6, float(door[1]) + 0.15, float(door[2]) + out.y * 0.6]))
