class_name YardWay
extends RefCounted
## The way for autodrive from a yard, a car park or open ground to its lane on the road. It drives the vehicle
## through in its head, trailer and all, and gives only a way on which nothing is touched.

const OFF := 8.0 # metres beside a road from which there may be something in between
const REACH := 80.0 # and how far away a road may be
const STEP := 0.8 # metres from one look to the next
const LOOKS := 2600 # how often it may look in all: this is worked out at one press of a key
const SOLID := 2 | 4 | 8 # vehicles, things to bump into, things to knock over
const GATE := 5.0 # half of the narrowest way in

var world: World
var body: Dictionary # see TurnWay.body_of
var path := PackedVector2Array() # places in the world for the middle of its rear axles, about STEP apart
var edge := 0 # the point on it at which the nose comes to the road
var why := "" # why there is no way
var tried := {} # for tests: what stopped it, and how often
var _space: PhysicsDirectSpaceState3D
var _query := PhysicsShapeQueryParameters3D.new()
var _own := BoxShape3D.new()
var _towed := BoxShape3D.new()
var _level := 0.0 # the height of the ground that it is on
var _ray := PhysicsRayQueryParameters3D.new()
var _left := LOOKS
var _yard: Dictionary = {}


func _init(w: World, its_body: Dictionary) -> void:
	world = w
	body = its_body


## Whether a vehicle stands where it has to find a way out first.
func needed(v: Vehicle) -> bool:
	var x := v.global_position.x + world.origin_x
	var z := v.global_position.z + world.origin_z
	var hit := world.gen.nearest_road(x, z, REACH)
	if not hit.get("found", false):
		return true
	_yard = _yard_at(x, z)
	if not _yard.is_empty():
		return true
	var s := world.gen.surface_at(x, z)
	return absf(float(s[2])) - float(s[3]) > OFF if s[0] != 0.0 else false


## The yard that a place is on, with the middle of its way in: {gate, out}, or {}.
func _yard_at(x: float, z: float) -> Dictionary:
	if world.places == null or not world.places.ready_around(x, z, 90.0): # looking it up would hold up the drive
		return {}
	for d in world.places._around(x, z, 90.0):
		for group: String in ["facilities", "lots"]:
			for l: Dictionary in d[group]:
				var rel := Vector2(x - float(l["x"]), z - float(l["z"]))
				if rel.length_squared() > 14400.0:
					continue
				var use := int(l["use"])
				if use < 0 or use >= TownPlan.NAMES.size():
					continue
				var name: String = "parking" if use == LotUse.CAR_PARK and l.has("spaces") else TownPlan.NAMES[use]
				if name not in TownPlan.GATES:
					continue
				var out := Vector2(sin(float(l["yaw"])), cos(float(l["yaw"])))
				var right := Vector2(-out.y, out.x)
				if absf(rel.dot(out)) > float(l["d"]) * 0.5 or absf(rel.dot(right)) > float(l["w"]) * 0.5:
					continue
				var u: float = float(l["w"]) * 0.5 - float(TownPlan.END_GATES[name]) if name in TownPlan.END_GATES else 0.0
				return {"gate": Vector2(float(l["x"]), float(l["z"])) + out * float(l["d"]) * 0.5 + right * u, "out": out}
	return {}


## Looks for a way. True if there is one, now in path; if not, why says what is wrong.
func find(v: Vehicle) -> bool:
	var origin := Vector2(world.origin_x, world.origin_z)
	var here := Vector2(v.global_position.x, v.global_position.z)
	var fwd := -v.global_transform.basis.z
	var facing := Vector2(fwd.x, fwd.z).normalized()
	var out := Vector2.ZERO
	var gate := Vector2.ZERO
	if _yard.is_empty():
		var hit := world.gen.nearest_road(here.x + origin.x, here.y + origin.y, REACH)
		if not hit.get("found", false):
			why = "no road near enough"
			return false
		var road := Vector2(float(hit["x"]) - origin.x, float(hit["z"]) - origin.y)
		out = (road - here).normalized()
		gate = road
	else:
		out = _yard["out"]
		gate = (_yard["gate"] as Vector2) - origin
	var start := Vector3(gate.x, v.global_position.y, gate.y)
	var own := Vector3(out.x, 0.0, out.y).rotated(Vector3.UP, -PI * 0.5 * RoadCursor.side)
	if _yard.is_empty():
		# On open ground it goes the way it faces already, if it faces along the road at all.
		var c := RoadCursor.new()
		c.roads = world.roads
		if c.seat(start, own) and fwd.dot(c.tangent()) < -0.5:
			own = -own
	_ready_to_look(v)
	_level = v.global_position.y
	why = "it comes out at a junction"
	# To its own side if it can, which crosses nobody's way, otherwise to the other.
	for way: Vector3 in [own, -own]:
		if _to_lane(v, here, facing, start, way, gate, out):
			return true
	return false


## Looks for a way into the lane that leads in one direction along the road.
func _to_lane(v: Vehicle, here: Vector2, facing: Vector2, start: Vector3, way: Vector3, gate: Vector2, out: Vector2) -> bool:
	var c := RoadCursor.new()
	c.roads = world.roads
	if not c.seat(start, way):
		why = "no road near enough"
		return false
	c.follow(start)
	if _yard.is_empty():
		gate -= out * (c.half_width() + 1.0)
	var lane: Array[Vector2] = []
	for i in 14:
		var p := c.lane_point(c.lane_offset())
		lane.append(Vector2(p.x, p.z))
		if c.to_junction() < 5.0 or not c.advance(4.0):
			break
	if lane.size() < 4:
		return false
	why = "no clear way from here to the road"
	var small := float(body["width"]) < 2.2
	for first: Array in [[0.0, 0.0], [1.0, 4.0], [-1.0, 4.0], [1.0, 9.0], [-1.0, 9.0], [1.0, 14.0], [-1.0, 14.0], [0.0, 5.0], [0.0, 10.0]]:
		for inside: float in ([0.0] if _yard.is_empty() else [8.0, 14.0, 0.0]):
			for skip: int in ([2, 3, 4] if small else [3, 4, 5]):
				var line := PackedVector2Array()
				if inside > 0.0:
					line.append(gate - out * inside)
				line.append(gate + out * (1.0 if small else 3.0))
				for i in range(mini(skip, lane.size() - 2), lane.size()):
					line.append(lane[i])
				if _try(v, here, facing, first, line, gate, out):
					return true
				if _left <= 0:
					return false
	return false


func _ready_to_look(v: Vehicle) -> void:
	_space = v.get_world_3d().direct_space_state
	var own: Array[RID] = [v.get_rid()]
	if is_instance_valid(v.trailer):
		own.append(v.trailer.get_rid())
	_query.exclude = own
	_query.collision_mask = SOLID
	_ray.collision_mask = 1
	_ray.exclude = own
	var width := float(v.spec["width"]) + 0.3
	_own.size = Vector3(width, 1.1, float(body["front"]) + float(body["back"]) + 0.3)
	if body.has("reach"):
		_towed.size = Vector3(float(body["width"]) + 0.3, 2.4, float(body["reach"]) + float(body["tail"]) - 1.0)


## Drives it along a line in the head, beginning with the wheel turned for a stretch.
func _try(v: Vehicle, here: Vector2, facing: Vector2, first: Array, line: PackedVector2Array, gate: Vector2, out: Vector2) -> bool:
	var origin := Vector2(world.origin_x, world.origin_z)
	var right := Vector2(-out.y, out.x)
	var p := here - facing * float(body["rear"])
	var d := facing
	var towed := body.has("reach")
	var td := d
	if towed and is_instance_valid(v.trailer):
		var f: Vector3 = -v.trailer.global_transform.basis.z
		td = Vector2(f.x, f.z).normalized()
	var y := v.global_position.y
	var most := float(body["bend"])
	var look := maxf(float(body["base"]) * 1.2, 4.0)
	var at := 0 # the piece of the line it is on
	var bend := 0.0
	var gone := 0.0
	var made := PackedVector2Array([p + origin])
	var crossed := -1
	while gone < 130.0:
		var want := float(first[0]) * most
		if gone >= float(first[1]):
			# On to the next piece once level with its end.
			while at < line.size() - 1 and ((p - line[at]).dot(line[at] - (line[at - 1] if at > 0 else here)) > 0.0 or p.distance_to(line[at]) < look):
				at += 1
			var aim := line[at]
			if at > 0:
				var leg := line[at] - line[at - 1]
				var on := clampf((p - line[at - 1]).dot(leg.normalized()) + look, 0.0, leg.length())
				aim = line[at - 1] + leg.normalized() * on
			var to := aim - p
			if to.dot(d) < 0.0:
				want = most * (1.0 if d.cross(to) > 0.0 else -1.0)
			else:
				want = clampf(2.0 * d.cross(to) / maxf(to.length_squared(), 1.0), -most, most)
		# The wheel takes a moment to turn.
		bend = move_toward(bend, want, most * STEP / 2.2)
		var pin := p + d * float(body.get("hitch", 0.0))
		d = d.rotated(bend * STEP * 0.5)
		p += d * STEP
		d = d.rotated(bend * STEP * 0.5)
		if towed:
			var axle := pin - td * float(body["reach"])
			pin = p + d * float(body["hitch"])
			td = (pin - axle).normalized()
			if td.dot(d) < 0.25:
				return _no("folds up", p)
		gone += STEP
		made.append(p + origin)
		var nose := p + d * float(body["front"])
		if crossed < 0 and (nose - gate).dot(out) > -0.5:
			crossed = made.size() - 1
			# Out through the way in and nowhere else.
			if not _yard.is_empty() and absf((nose - gate).dot(right)) + _own.size.x * 0.5 > GATE:
				return _no("nose beside the way in", p)
		if not _yard.is_empty() and crossed >= 0 and (p - gate).dot(out) < 0.0 and absf((p - gate).dot(right)) + _own.size.x * 0.5 > GATE:
			return _no("beside the way in", p)
		var g := _ground(p, y)
		if absf(g - y) > 1.2:
			return _no("a step in the ground", p) # over a wall or into a hole
		y = g
		if _touches(_own, p + d * (float(body["front"]) - float(body["back"])) * 0.5, d, y + 0.45 + _own.size.y * 0.5):
			return _no("touches", p)
		if towed:
			var middle := pin - td * (_towed.size.z * 0.5 + 1.0)
			if _touches(_towed, middle, td, y + 0.75 + _towed.size.y * 0.5):
				return _no("trailer touches", p)
		if _left <= 0:
			return false
		if at >= line.size() - 1 and crossed >= 0 and (p - line[at]).dot(line[at] - line[at - 1]) > 0.0 or at > 1 and crossed >= 0 and _in_lane(p, d, line, at):
			path = made
			edge = crossed
			return not towed or td.dot(d) > 0.9
	return _no("never gets there", p)


func _no(what: String, at: Vector2) -> bool:
	what += " at (%.0f, %.0f)" % [at.x + world.origin_x, at.y + world.origin_z]
	tried[what] = int(tried.get(what, 0)) + 1
	return false


func _in_lane(p: Vector2, d: Vector2, line: PackedVector2Array, at: int) -> bool:
	var leg := (line[at] - line[at - 1]).normalized()
	return d.dot(leg) > 0.985 and absf(leg.cross(p - line[at - 1])) < 0.5


func _ground(p: Vector2, y: float) -> float:
	_ray.from = Vector3(p.x, y + 1.6, p.y)
	_ray.to = Vector3(p.x, y - 4.0, p.y)
	var hit := _space.intersect_ray(_ray)
	return float((hit["position"] as Vector3).y) if not hit.is_empty() else world.ground_at(_ray.from)


func _touches(shape: BoxShape3D, middle: Vector2, d: Vector2, y: float) -> bool:
	_left -= 1
	_query.shape = shape
	_query.transform = Transform3D(Basis.looking_at(Vector3(d.x, 0.0, d.y), Vector3.UP), Vector3(middle.x, y, middle.y))
	return not _space.intersect_shape(_query, 1).is_empty()


## Metres to the first thing standing on the way now, up to a few ahead of the nose, or INF.
func clear_ahead(from: int, reach: float) -> float:
	_query.collision_mask = 2
	var y := _level
	for i in range(from + 1, mini(from + 2 + int(reach / STEP), path.size() - 1)):
		var p := path[i] - Vector2(world.origin_x, world.origin_z)
		var d := (path[i + 1] - path[i]).normalized()
		if i == from + 1:
			y = _ground(p, y)
			_level = y
		if _touches(_own, p + d * (float(body["front"]) - float(body["back"])) * 0.5, d, y + 0.45 + _own.size.y * 0.5):
			return (i - from - 1) * STEP
	return INF


## Whether someone is coming along the road to where this comes out.
func someone_comes() -> bool:
	if world.traffic == null:
		return false
	var at := path[mini(edge + 6, path.size() - 1)] - Vector2(world.origin_x, world.origin_z)
	for car: TrafficCar in world.traffic.cars:
		var to := at - Vector2(car.global_position.x, car.global_position.z)
		var far := to.length()
		if car.speed > 1.5 and far < 12.0 + car.speed * 5.0 and to.dot(Vector2(car.heading.x, car.heading.z)) > far * 0.7:
			return true
	return false


## Whether a car stands or drives on the way out in front of the nose, or will be there within a second. at: where the
## vehicle is on that way. Only cars that go at least so fast count.
func taken(at: int, least: float) -> bool:
	if world.traffic == null:
		return false
	var half := float(body["width"]) * 0.5 + 0.4
	var end := path[path.size() - 1]
	# Where the rear axle will go, and on from there as far as the nose reaches.
	var reach := int(float(body["front"]) / STEP)
	var way: Array[Vector2] = []
	var on := (end - path[path.size() - 2]).normalized()
	for i in range(maxi(at, edge) + reach + 1, path.size() + reach + 5, 2):
		way.append(path[i] if i < path.size() else end + on * STEP * (i - path.size() + 1))
	for car: TrafficCar in world.traffic.cars:
		var p := Vector2(car.global_position.x + world.origin_x, car.global_position.z + world.origin_z)
		if car.speed < least or p.distance_squared_to(end) > 3600.0:
			continue
		var ahead := Vector2(car.heading.x, car.heading.z).normalized()
		var a := p - ahead * (car.length * 0.5)
		var b := p + ahead * (car.length * 0.5 + car.speed)
		for q in way:
			if Geometry2D.get_closest_point_to_segment(q, a, b).distance_to(q) < half + car.half_w:
				return true
	return false
