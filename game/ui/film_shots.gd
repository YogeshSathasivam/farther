class_name FilmShots
extends RefCounted
## Plans the camera moves behind the title. Each shot is tried out beforehand against the ground, the trees
## and the walls along the whole of its length, with the car where it will be by then; only shots that
## see the car all the way through and touch nothing are used, and the best looking of those is taken.

const SAMPLES := 12
const KINDS := ["beside", "beside_low", "ahead", "above", "chase_high", "roadside", "trees", "roadside"]

class Shot:
	var kind := ""
	var seconds := 9.0
	var rides := false # moves with the car; otherwise it stands by the road
	var from := Vector3.ZERO # rides: right, up, back of the car. Stands: a place in the scene
	var to := Vector3.ZERO
	var fov_from := 40.0
	var fov_to := 40.0
	var fill_from := 0.0 # instead of a fixed lens: how much of the picture's height the car's length would take
	var fill_to := 0.0
	var lift := 0.0 # raised by this much to clear a rise in the ground
	var blur := 0.0 # how soft the distance is
	var near_blur := false
	var score := -INF
	var height := 1.0 # the least room to the ground


var world: World
var vehicle: Vehicle
var cursor: RoadCursor
var _rng := RandomNumberGenerator.new()
var _query := PhysicsRayQueryParameters3D.new()
var _ball := SphereShape3D.new()
var _touch := PhysicsShapeQueryParameters3D.new()


func _init(w: World, v: Vehicle, c: RoadCursor) -> void:
	world = w
	vehicle = v
	cursor = c
	_rng.randomize()
	if Args.has("film-seed"):
		_rng.seed = int(Args.number("film-seed"))
	_query.collision_mask = 1 | 4
	_query.exclude = [v.get_rid()]
	_touch.shape = _ball
	_touch.collision_mask = 1 | 4
	_touch.exclude = [v.get_rid()]


## Where the car will be: [place, level heading] every so many seconds, from the lane it is in.
func path(seconds: float) -> Array:
	var out: Array = []
	var c := cursor.copy()
	var speed := maxf(vehicle.speed, 8.0)
	for i in SAMPLES + 1:
		if not c.valid():
			break
		out.append([c.lane_point(c.lane_offset()), c.tangent()])
		if not c.advance(speed * seconds / SAMPLES):
			break
	return out


## A shot of a kind with its particulars drawn by lot. Sizes follow the vehicle, so a bus fits as a car does.
func draft(kind: String, way: Array) -> Shot:
	var s := Shot.new()
	s.kind = kind
	var long := float(vehicle.spec["length"])
	var tall := float(vehicle.spec["height"])
	var k := clampf(long / 4.6, 0.9, 3.0)
	# The side the open country is on is as good as the other; both are tried by lot.
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	s.seconds = _rng.randf_range(8.5, 11.0)
	s.rides = true
	match kind:
		"beside":
			s.from = Vector3(side * 8.0 * k, 1.25 + tall * 0.1, 5.5 * k)
			s.to = Vector3(side * 7.4 * k, 1.0 + tall * 0.1, -5.0 * k)
			s.fill_from = 0.62
			s.fill_to = 0.68
			s.blur = 0.05
		"beside_low":
			s.from = Vector3(side * 5.0 * k, 0.55, -8.5 * k)
			s.to = Vector3(side * 6.6 * k, 0.8, -4.0 * k)
			s.fill_from = 0.74
			s.fill_to = 0.70
			s.blur = 0.05
		"ahead":
			s.from = Vector3(side * 1.9, 1.0 + tall * 0.2, -11.0 * k)
			s.to = Vector3(side * 2.8, 1.5 + tall * 0.2, -7.0 * k)
			s.fov_from = 30.0
			s.fov_to = 33.0
			s.blur = 0.06
		"above":
			# From well behind, high enough to clear the trees and low enough to see where the road goes.
			s.from = Vector3(side * 26.0, 17.0 + 3.0 * k, 34.0 + 10.0 * k)
			s.to = Vector3(side * 9.0, 21.0 + 3.0 * k, 26.0 + 8.0 * k)
			s.fov_from = 36.0
			s.fov_to = 38.0
			s.seconds += 2.5
			s.height = 15.0
		"chase_high":
			s.from = Vector3(side * 1.5, 2.2 + tall * 0.4, 8.0 * k)
			s.to = Vector3(side * 5.0, 11.0 + tall, 19.0 * k)
			s.fov_from = 44.0
			s.fov_to = 48.0
			s.seconds += 1.0
			s.height = 1.5
		"roadside", "trees":
			s.rides = false
			var at := clampi(int(SAMPLES * _rng.randf_range(0.5, 0.72)), 0, way.size() - 1)
			var p: Vector3 = way[at][0]
			var t: Vector3 = way[at][1]
			var right := Vector3(-t.z, 0.0, t.x)
			var off := _rng.randf_range(7.0, 10.0) * k if kind == "roadside" else _rng.randf_range(15.0, 24.0)
			var slide := t * _rng.randf_range(1.5, 3.5) * (1.0 if _rng.randf() < 0.5 else -1.0)
			s.from = p + right * side * off - slide
			s.to = p + right * side * off + slide
			var up := _rng.randf_range(0.7, 1.5) if kind == "roadside" else _rng.randf_range(1.3, 2.2)
			s.from.y = _ground(s.from) + up
			s.to.y = _ground(s.to) + up
			s.fill_from = _rng.randf_range(0.30, 0.40)
			s.fill_to = _rng.randf_range(0.52, 0.66) if kind == "roadside" else _rng.randf_range(0.46, 0.56)
			s.blur = 0.09
			s.near_blur = kind == "trees"
			s.height = 0.5
	return s


## Where the camera is at a moment of a shot (u from 0 to 1), for a car there.
static func place(s: Shot, u: float, car: Vector3, heading: Vector3) -> Vector3:
	var e := smoothstep(-0.12, 1.12, u)
	var at := s.from.lerp(s.to, e)
	if s.rides:
		var right := Vector3(-heading.z, 0.0, heading.x)
		at = car + right * at.x + Vector3.UP * at.y - heading * at.z
	return at + Vector3.UP * s.lift


## The angle of the lens at a moment of a shot: fixed, or zoomed to keep the car as big as wanted.
static func lens(s: Shot, u: float, dist: float, long: float) -> float:
	var e := smoothstep(0.0, 1.0, u)
	if s.fill_to <= 0.0:
		return lerpf(s.fov_from, s.fov_to, e)
	return clampf(rad_to_deg(2.0 * atan(long / (2.0 * maxf(dist, 1.0) * lerpf(s.fill_from, s.fill_to, e)))), 7.0, 52.0)


## Tries a shot out. A score above zero is a usable shot.
func judge(s: Shot, way: Array) -> float:
	s.score = -INF
	if way.size() < SAMPLES:
		return s.score
	var space := vehicle.get_world_3d().direct_space_state
	var tall := float(vehicle.spec["height"])
	# How far the ground makes it go up.
	var need := 0.0
	for i in way.size():
		var at := place(s, float(i) / (way.size() - 1), way[i][0], way[i][1])
		need = maxf(need, _ground(at) + s.height - at.y)
	if need > (18.0 if s.kind == "above" else 1.6):
		return s.score
	s.lift = maxf(need, 0.0)
	var hidden := 0
	var sun: Vector3 = world.atmosphere.sun_dir if world.atmosphere != null else Vector3.UP
	var light := 0.0
	for i in way.size():
		var u := float(i) / (way.size() - 1)
		var car: Vector3 = way[i][0] + Vector3.UP * tall * 0.6
		var at := place(s, u, way[i][0], way[i][1])
		# Nothing may be near the lens: trunks, rocks, walls.
		_ball.radius = 1.0 if at.y - _ground(at) < 4.0 else 2.0
		_touch.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * 0.7)
		if not space.intersect_shape(_touch, 1).is_empty():
			return s.score
		if at.y - _ground(at) < 22.0 and _in_leaves(space, at):
			return s.score
		_query.from = at
		_query.to = car
		if not space.intersect_ray(_query).is_empty() or _leaves_between(space, at, car):
			hidden += 1
		light += (car - at).normalized().dot(sun)
	# A trunk going by is what makes the shot through the trees; more than that hides the car.
	if hidden > {"trees": 4, "above": 3}.get(s.kind, 0 if s.rides else 1):
		return s.score
	light /= way.size()
	s.score = 1.0 + _rng.randf() * 0.7 - 0.12 * hidden - 0.1 * s.lift
	# Best with the low sun ahead of the camera or beside it; flat with it right behind.
	s.score += 0.5 * smoothstep(-0.7, 0.35, light) - 0.7 * smoothstep(0.72, 0.95, light)
	if s.kind == "trees" and hidden > 0:
		s.score += 0.4
	return s.score


func _ground(at: Vector3) -> float:
	return world.gen.surface_at(at.x + world.origin_x, at.z + world.origin_z)[6]


## Whether a place is inside the crown of a tree. Crowns are not solid, so look for a trunk near enough under it.
func _in_leaves(space: PhysicsDirectSpaceState3D, at: Vector3) -> bool:
	var up := at.y - _ground(at)
	if up < 2.6:
		return false
	_ball.radius = 4.2
	_touch.transform = Transform3D(Basis.IDENTITY, Vector3(at.x, at.y - up + 2.5, at.z))
	_touch.collision_mask = 4
	var hit := not space.intersect_shape(_touch, 1).is_empty()
	_touch.collision_mask = 1 | 4
	return hit


func _leaves_between(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	var dist := from.distance_to(to)
	var steps := clampi(int(dist / 6.0), 1, 8)
	for i in range(1, steps):
		var p := from.lerp(to, float(i) / steps)
		var up := p.y - _ground(p)
		if up > 2.8 and up < 15.0 and _in_leaves(space, p):
			return true
	return false


## The high shot, which clears everything, for when nothing else will do.
func fallback(way: Array) -> Shot:
	var s := draft("above", way)
	s.score = 0.1
	var need := 0.0
	for i in way.size():
		var at := place(s, float(i) / maxf(way.size() - 1, 1.0), way[i][0], way[i][1])
		need = maxf(need, _ground(at) + s.height - at.y)
	s.lift = maxf(need, 0.0)
	return s


func pick_kind(not_this: String) -> String:
	var kind: String = KINDS[_rng.randi() % KINDS.size()]
	return kind if kind != not_this else KINDS[(KINDS.find(kind) + 1 + _rng.randi() % (KINDS.size() - 1)) % KINDS.size()]
