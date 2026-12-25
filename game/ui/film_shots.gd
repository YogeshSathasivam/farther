class_name FilmShots
extends RefCounted
## Plans the camera moves behind the title. For every cut some eighty ideas are posed on paper: where the
## car will be, where the camera, what stands between, what is behind the name of the game, where the sun
## is. The trees and bushes come from the world generator itself, so what cannot be bumped into counts too.
## All of that runs on a thread; the best ideas are then checked against walls and signs, and one is taken.

const SAMPLES := 14
const AHEAD := 11.0 # seconds of driving that are looked at
const IDEAS := 84
const KINDS: Array[String] = ["side", "wheel", "front", "front", "ahead", "chase", "heli", "heli_side", "roadside", "roadside", "pan", "flank", "nose"]
## The closer ones are liked a little better.
const LIKED := {"front": 0.6, "side": 0.4, "wheel": 0.5, "roadside": 0.45, "pan": 0.35, "nose": 0.35, "flank": 0.2, "heli": 0.2, "heli_side": 0.1, "ahead": 0.1, "chase": -0.1}
## The places of the name of the game on the title and in the menu, as shares of the screen.
const NAME_TITLE := Rect2(0.03, 0.27, 0.43, 0.20)
const NAME_MENU := Rect2(0.03, 0.03, 0.23, 0.12)

class Shot:
	var kind := ""
	var seconds := 9.0
	var rides := false # moves with the car; otherwise it stands by the road
	var rigid := false # fixed to the car itself
	var from := Vector3.ZERO # rides: right, up, back of the car. Stands: a place in the scene
	var to := Vector3.ZERO
	var look := Vector3.ZERO # rigid: the point looked at, right, up, back of the car
	var fov := 45.0 # rigid only
	var aside := 0.16 # rigid: turned away from that point, for the words
	var wide_from := 0.3 # how much of the picture's width the car takes; the lens follows from it
	var wide_to := 0.3
	var lift := 0.0 # raised by this much to clear a rise in the ground
	var blur := 0.0 # how soft the distance is
	var score := -1000.0
	var why := "" # what it was turned down for
	var seen := 0.0
	var calm := 0.0
	var lit := 0.0


## The car, as far as the planning goes.
class Body:
	var long := 4.6
	var wide := 1.9
	var tall := 1.3


## What stands around the road: upright round things on a grid. Made on the thread that uses it.
class Stand:
	const CELL := 8.0
	var gen: WorldGen
	var ox := 0.0
	var oz := 0.0
	var things := PackedFloat32Array() # x, z, radius, foot, top, kind (0 trunk, 1 leaves, 2 fence)
	var grid := {}
	var heights := {}

	func add(x: float, z: float, r: float, foot: float, top: float, kind: float) -> void:
		var at := things.size()
		things.append_array(PackedFloat32Array([x, z, r, foot, top, kind]))
		for cx in range(floori((x - r) / CELL), floori((x + r) / CELL) + 1):
			for cz in range(floori((z - r) / CELL), floori((z + r) / CELL) + 1):
				var key := Vector2i(cx, cz)
				if not grid.has(key):
					grid[key] = PackedInt32Array()
				var list: PackedInt32Array = grid[key]
				list.append(at)
				grid[key] = list

	## All plants of the ground pieces within reach of a line of places.
	func plant(line: PackedVector3Array, reach: float) -> void:
		var done := {}
		var size := TerrainStreamer.BASE
		for p in line:
			for ix in range(floori((p.x + ox - reach) / size), floori((p.x + ox + reach) / size) + 1):
				for iz in range(floori((p.z + oz - reach) / size), floori((p.z + oz + reach) / size) + 1):
					var key := Vector2i(ix, iz)
					if done.has(key):
						continue
					done[key] = true
					_plant_piece(ix, iz, size)

	func _plant_piece(ix: int, iz: int, size: float) -> void:
		var raw: Dictionary = gen.build_scatter(0, ix, iz)
		if raw.is_empty():
			return
		for type in 5:
			var data: PackedFloat32Array = raw[type]
			var kind: String = Flora.TYPE_KIND[type]
			var room: Vector2 = TreeBuilder.SIZE[kind]
			for i in range(0, data.size(), 5):
				var x := data[i] + ix * size - ox
				var y := data[i + 1]
				var z := data[i + 2] + iz * size - oz
				var s := data[i + 3]
				if type == 4:
					add(x, z, 1.7 * s, y - 0.3, y + 3.0 * s, 1.0)
				else:
					add(x, z, 0.45 * s, y - 0.3, y + room.x * s * 0.5, 0.0)
					var low := 0.06 if kind == "fir" else (0.22 if kind == "broadleaf" else 0.42)
					add(x, z, room.y * s * (0.33 if kind == "fir" else 0.46), y + room.x * s * low, y + room.x * s, 1.0)

	func ground(x: float, z: float) -> float:
		var key := Vector2i(roundi(x * 0.5), roundi(z * 0.5))
		if not heights.has(key):
			heights[key] = gen.surface_at(x + ox, z + oz)[6]
		var h: float = heights[key]
		return h

	## How wide a thing is at a height; crowns and bushes are round.
	func _reach(at: int, y: float) -> float:
		var r := things[at + 2]
		if things[at + 5] != 1.0:
			return r
		var middle := (things[at + 3] + things[at + 4]) * 0.5
		var up := (y - middle) / maxf(things[at + 4] - middle, 0.1)
		return r * sqrt(maxf(1.0 - up * up, 0.0))

	func paved(x: float, z: float) -> bool:
		return gen.surface_at(x + ox, z + oz)[0] < 1.5

	## Follows a straight line and says what it meets first: [metres, kind], kind 3 for the ground, -1 for nothing.
	func meet(from: Vector3, to: Vector3, with_ground: bool = true) -> Vector2:
		var way := to - from
		var dist := way.length()
		if dist < 0.01:
			return Vector2(0.0, -1.0)
		var step := 0.8 if dist < 14.0 else (1.6 if dist < 60.0 else 3.2)
		var n := ceili(dist / step)
		for i in range(1, n):
			var d := dist * i / n
			var p := from + way * (float(i) / n)
			var list: PackedInt32Array = grid.get(Vector2i(floori(p.x / CELL), floori(p.z / CELL)), PackedInt32Array())
			for at in list:
				if p.y > things[at + 3] and p.y < things[at + 4]:
					var dx := p.x - things[at]
					var dz := p.z - things[at + 1]
					var r := maxf(_reach(at, p.y), step * 0.3)
					if dx * dx + dz * dz < r * r:
						return Vector2(d, things[at + 5])
			if with_ground and (i % 2 == 0 or dist < 30.0) and p.y < ground(p.x, p.z):
				return Vector2(d, 3.0)
		return Vector2(dist, -1.0)

	## Whether something stands within room metres of a place.
	func crowded(p: Vector3, room: float) -> bool:
		for cx in range(floori((p.x - room) / CELL), floori((p.x + room) / CELL) + 1):
			for cz in range(floori((p.z - room) / CELL), floori((p.z + room) / CELL) + 1):
				var list: PackedInt32Array = grid.get(Vector2i(cx, cz), PackedInt32Array())
				for at in list:
					if p.y > things[at + 3] - room and p.y < things[at + 4] + room:
						var dx := p.x - things[at]
						var dz := p.z - things[at + 1]
						var r := _reach(at, clampf(p.y, things[at + 3], things[at + 4])) + room
						if dx * dx + dz * dz < r * r:
							return true
		return false


var world: World
var gen: WorldGen
var vehicle: Vehicle
var cursor: RoadCursor
var body := Body.new()
var planning := false
var tally: Callable # told of every idea judged, for checks
var recent: Array[String] = []
var _rng := RandomNumberGenerator.new()
var _ray := PhysicsRayQueryParameters3D.new()
var _ball := SphereShape3D.new()
var _touch := PhysicsShapeQueryParameters3D.new()


func _init(w: World, v: Vehicle, c: RoadCursor) -> void:
	if w == null: # only judging, for checks
		return
	world = w
	gen = w.gen
	vehicle = v
	cursor = c
	measure(v.spec)
	_rng.randomize()
	if Args.has("film-seed"):
		_rng.seed = int(Args.number("film-seed"))
	_ray.collision_mask = 1 | 4
	_ray.exclude = [v.get_rid()]
	_ball.radius = 0.9
	_touch.shape = _ball
	_touch.collision_mask = 1 | 4
	_touch.exclude = [v.get_rid()]


func measure(spec: Dictionary) -> void:
	body.long = float(spec["length"])
	body.wide = float(spec["width"])
	body.tall = float(spec["height"])


## Where the car will be from after seconds on: places and level headings, evenly over AHEAD seconds.
func path(after: float) -> Array[PackedVector3Array]:
	var at := PackedVector3Array()
	var way := PackedVector3Array()
	var c := cursor.copy()
	var speed := maxf(absf(vehicle.speed), 10.0)
	if c.valid() and (after <= 0.0 or c.advance(speed * after)):
		for i in SAMPLES + 1:
			at.append(c.lane_point(c.lane_offset()))
			way.append(c.tangent())
			if not c.advance(speed * AHEAD / SAMPLES):
				break
	return [at, way]


## Thinks up the next shot, to begin after seconds from now. Takes a good part of a second, none of it in the frame.
func plan(after: float, where: Vector2, aspect: float) -> Shot:
	planning = true
	var road := path(after)
	var fences := _fences(road[0])
	var sun: Vector3 = world.atmosphere.sun_dir
	var ox := world.origin_x
	var oz := world.origin_z
	var luck := _rng.randi()
	var only := Args.text("film") if Args.has("film") else ""
	var best: Array[Shot] = []
	if road[0].size() > SAMPLES:
		var got: Variant = await Slices.on_thread(vehicle.get_tree(), _think.bind(road[0], road[1], fences, sun, ox, oz, where, aspect, luck, only, recent.duplicate()))
		if got != null:
			best.assign(got as Array)
	planning = false
	if not is_instance_valid(vehicle) or not vehicle.is_inside_tree():
		return null
	var moved := Vector3(ox - world.origin_x, 0.0, oz - world.origin_z)
	for s in best:
		if not s.rides:
			s.from += moved
			s.to += moved
		if _clear_of_walls(s, road[0], road[1], moved):
			return s
	return null


## A place in the lane of a paved road in some kind of country, as World.stand() takes it; empty when there is none.
static func spot_near(gen: WorldGen, x: float, z: float, kind: int) -> Dictionary:
	var name: Dictionary = gen.find_spawn(x, z, kind)
	if name.is_empty():
		return {}
	var road: Dictionary = gen.get_road(int(name["ci"]), int(name["cj"]), int(name["dir"]))
	if not road.get("exists", false) or int(road.get("cls", 0)) == 2:
		return {}
	var pts: PackedFloat64Array = road["points"]
	var i := int(pts.size() / 2 * 0.3)
	var hit: Dictionary = gen.nearest_road(pts[i * 2], pts[i * 2 + 1], 50.0)
	if not hit.get("found", false):
		return {}
	var t := Vector3(hit["tx"], 0.0, hit["tz"]).normalized()
	var lane := float(hit["half_width"]) * 0.5 * RoadCursor.side
	return {"x": float(hit["x"]) - t.z * lane, "z": float(hit["z"]) + t.x * lane, "facing": t, "road": true, "lift": 0.57}


## A stretch of paved road to begin on: open to the sun, with trees here and there. Looks at tries places from a seed on,
## each in the next kind of country, and takes the best. Pure, for a thread. {"spot", "kind"}, or empty.
static func find_road(gen: WorldGen, sun: Vector3, starts: Array, luck: int, tries: int = 10) -> Dictionary:
	var found: Array[Dictionary] = []
	for i in tries:
		found.append(try_road(gen, sun, starts, luck, i))
	return best_road(found)


## One of those places: {"spot", "kind", "score"}, or empty. They can be tried side by side.
static func try_road(gen: WorldGen, sun: Vector3, starts: Array, luck: int, i: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = luck
	var first := rng.randi() % starts.size()
	var far := rng.randi() % 40
	rng.seed = luck + 7919 * (i + 1)
	var kind := int(starts[(first + i) % starts.size()])
	var spot := spot_near(gen, (i + far) * 4700.0 + rng.randf() * 900.0, (i - far) * -3100.0 + rng.randf() * 900.0, kind)
	if spot.is_empty():
		return {}
	# Along the road for the first minute.
	var line := road_line(gen, spot, 45.0, 28)[0]
	if line.size() < 16:
		return {}
	var stand := Stand.new()
	stand.gen = gen
	stand.ox = spot["x"]
	stand.oz = spot["z"]
	stand.plant(line, 70.0)
	var light := 0.0
	for n in line.size():
		light += sunlit(stand, line[n], sun) * (1.6 if n < line.size() / 2 else 0.4)
	# All sun is best; an empty plain is duller than one with some trees about.
	var score := light / line.size() + 0.25 * smoothstep(0.0, 1500.0, float(stand.things.size() / 6)) + 0.2 * smoothstep(0.0, 25.0, absf(line[-1].y - line[0].y))
	return {"spot": spot, "kind": kind, "score": score}


static func best_road(found: Array[Dictionary]) -> Dictionary:
	var best := {}
	for one in found:
		if not one.is_empty() and float(one["score"]) > float(best.get("score", -INF)):
			best = one
	return best


## A line of places along the road from a spot, a step apart, in the lane, with the way it goes: as path() gives,
## for a road that need not be there yet.
static func road_line(gen: WorldGen, spot: Dictionary, step: float, count: int, lane: float = 1.8) -> Array[PackedVector3Array]:
	var at := PackedVector3Array()
	var way := PackedVector3Array()
	var ox := float(spot["x"])
	var oz := float(spot["z"])
	var p := Vector2(ox, oz)
	var facing: Vector3 = spot["facing"]
	var dir := Vector2(facing.x, facing.z).normalized()
	for i in count:
		var next: Dictionary = gen.nearest_road(p.x + dir.x * step, p.y + dir.y * step, 40.0)
		if not next.get("found", false):
			break
		var q := Vector2(next["x"], next["z"])
		if q.distance_to(p) < step * 0.3:
			break
		dir = (q - p).normalized()
		var t := Vector3(dir.x, 0.0, dir.y)
		var here := p + Vector2(-dir.y, dir.x) * lane
		at.append(Vector3(here.x - ox, gen.surface_at(here.x, here.y)[6], here.y - oz))
		way.append(t)
		p = q
	return [at, way]


## Runs on a thread: every idea, posed and judged; the best few in order.
func _think(at: PackedVector3Array, way: PackedVector3Array, fences: PackedVector4Array, sun: Vector3, ox: float, oz: float, where: Vector2, aspect: float, luck: int, only: String, before: Array) -> Array:
	var stand := Stand.new()
	stand.gen = gen
	stand.ox = ox
	stand.oz = oz
	stand.plant(at, 90.0)
	for f in fences: # a place and how high it reaches there
		stand.add(f.x, f.z, 0.8, f.y - 0.3, f.y + f.w, 2.0)
	var lit := PackedFloat32Array()
	for p in at:
		lit.append(sunlit(stand, p, sun))
	var rng := RandomNumberGenerator.new()
	rng.seed = luck
	var out: Array[Shot] = []
	var turned_down := {}
	for i in IDEAS:
		var kind: String = only if only != "" else KINDS[i % KINDS.size()]
		var s := _draft(kind, at, way, rng, stand)
		_judge(s, at, way, lit, sun, stand, where, aspect)
		if s.score > -100.0:
			var ago := before.rfind(kind)
			if ago >= 0:
				s.score -= 1.8 / float(before.size() - ago)
			s.score += rng.randf() * 0.5
			out.append(s)
		else:
			turned_down[s.why] = int(turned_down.get(s.why, 0)) + 1
		if tally.is_valid():
			tally.call(s)
	out.sort_custom(func(a: Shot, b: Shot) -> bool: return a.score > b.score)
	if Args.has("warm-log"):
		print("film: %d of %d ideas good, turned down %s" % [out.size(), IDEAS, turned_down])
	return out.slice(0, 8)


## How much sun falls on a place on the road: 1 in full light, 0 in the shade of trees or a hill.
static func sunlit(stand: Stand, p: Vector3, sun: Vector3) -> float:
	var got := 0.0
	for h: float in [0.5, 1.3]:
		var hit := stand.meet(p + Vector3.UP * h, p + Vector3.UP * h + sun * 130.0)
		got += 0.5 if hit.y < 0.0 else 0.0
	return got


func _draft(kind: String, at: PackedVector3Array, way: PackedVector3Array, rng: RandomNumberGenerator, stand: Stand) -> Shot:
	var s := Shot.new()
	s.kind = kind
	var tall := body.tall
	var k := clampf(body.long / 4.6, 0.9, 3.2)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	if rng.randf() < 0.85 and kind in ["side", "wheel", "front", "ahead", "chase"]:
		side = -RoadCursor.side # over the other lane, not in the grass
	var loose := rng.randf_range(0.9, 1.15)
	s.seconds = rng.randf_range(7.5, 10.0)
	s.rides = true
	s.blur = 0.05
	match kind:
		"side":
			s.from = Vector3(side * 7.6 * k * loose, 1.0 + tall * 0.25, 4.6 * k)
			s.to = Vector3(side * 7.0 * k * loose, 0.9 + tall * 0.2, -4.8 * k)
			s.wide_from = 0.38
			s.wide_to = 0.43
		"wheel":
			s.from = Vector3(side * 6.0 * k, 0.55, 3.4 * k)
			s.to = Vector3(side * 5.6 * k, 0.5, -3.0 * k)
			s.wide_from = 0.41
			s.wide_to = 0.45
			s.blur = 0.08
		"front":
			s.from = Vector3(side * 3.6 * loose * k, 0.62 + tall * 0.1, -8.4 * k)
			s.to = Vector3(side * 2.7 * loose * k, 0.75 + tall * 0.1, -6.0 * k)
			s.wide_from = 0.30
			s.wide_to = 0.38
			s.blur = 0.07
		"ahead":
			s.from = Vector3(side * 1.9, 0.9 + tall * 0.3, -13.0 * k)
			s.to = Vector3(side * 3.0, 1.4 + tall * 0.4, -8.5 * k)
			s.wide_from = 0.18
			s.wide_to = 0.25
			s.blur = 0.07
		"chase":
			s.from = Vector3(side * 3.4 * k, 1.1 + tall * 0.4, 7.5 * k)
			s.to = Vector3(side * 5.0 * k * loose, 3.2 + tall, 10.5 * k)
			s.wide_from = 0.28
			s.wide_to = 0.21
		"heli":
			# Low enough for the horizon to stay in the picture.
			s.from = Vector3(side * 15.0 * loose, 5.5 + 1.6 * k, 30.0 + 7.0 * k)
			s.to = Vector3(side * 6.0, 8.5 + 1.8 * k, 26.0 + 7.0 * k)
			s.wide_from = 0.15
			s.wide_to = 0.16
			s.seconds += 1.0
			s.blur = 0.0
		"heli_side":
			s.from = Vector3(side * 34.0 * loose, 7.0 + 1.5 * k, 16.0)
			s.to = Vector3(side * 28.0 * loose, 5.0 + 1.5 * k, -14.0)
			s.wide_from = 0.17
			s.wide_to = 0.21
			s.seconds += 1.0
			s.blur = 0.0
		"flank": # along the side of the car to the road ahead
			s.rigid = true
			s.from = Vector3(-(body.wide * 0.5 + 0.62), tall * 0.62, body.long * 0.47)
			s.to = s.from + Vector3(-0.12, 0.05, -0.35)
			s.look = Vector3(-body.wide * 0.5 + 0.2, tall * 0.55, -body.long * 0.5)
			s.fov = 44.0
			s.blur = 0.0
		"nose": # past the lamp and the front wheel, back along the car
			s.rigid = true
			var far := clampf(tall / 1.3, 1.0, 2.4)
			s.from = Vector3(body.wide * 0.5 + 1.15 * far, 0.55 + tall * 0.12, -body.long * 0.5 - 1.7 * far)
			s.to = s.from + Vector3(0.15, 0.06, -0.35)
			s.look = Vector3(body.wide * 0.32, 0.36 + tall * 0.16, -body.long * 0.30)
			s.fov = 40.0
			s.aside = 0.21
			s.blur = 0.0
		_:
			s.rides = false
			var near := kind == "roadside"
			# It comes up the road towards the camera; or it goes by, with the camera turning after it.
			s.seconds = rng.randf_range(5.5, 7.0)
			var ends := s.seconds / AHEAD * SAMPLES
			var by := clampi(roundi(ends * (rng.randf_range(1.12, 1.3) if near else rng.randf_range(0.45, 0.6))), 0, at.size() - 1)
			var p := at[by]
			var t := way[by]
			var right := Vector3(-t.z, 0.0, t.x)
			var off := rng.randf_range(4.5, 9.0) if near else rng.randf_range(16.0, 30.0) * sqrt(k)
			var slide := t * rng.randf_range(1.0, 2.6) * (1.0 if rng.randf() < 0.5 else -1.0)
			s.from = p + right * side * off - slide
			s.to = p + right * side * off + slide
			var up := rng.randf_range(1.4, 2.4) if near else rng.randf_range(2.4, 5.5)
			s.from.y = stand.ground(s.from.x, s.from.z) + up
			s.to.y = stand.ground(s.to.x, s.to.z) + up
			s.wide_from = rng.randf_range(0.17, 0.24)
			s.wide_to = rng.randf_range(0.34, 0.44) if near else rng.randf_range(0.26, 0.34)
			s.blur = 0.08
	return s


static func _eased(u: float) -> float:
	return smoothstep(-0.12, 1.12, u)


## The camera at a moment of a shot (u from 0 to 1) with the car there: where it stands, how it looks, and its lens.
## The car goes to where on the screen. [Transform3D, angle of the lens]
static func pose(s: Shot, u: float, car: Transform3D, heading: Vector3, b: Body, where: Vector2, aspect: float) -> Array:
	var e := _eased(u)
	var offset := s.from.lerp(s.to, e)
	if s.rigid:
		var eye := car * Vector3(offset.x, offset.y, offset.z)
		var aim := car * s.look
		return [Transform3D(Basis.looking_at(aim - eye, car.basis.y.lerp(Vector3.UP, 0.5)) * Basis(Vector3.UP, s.aside), eye), s.fov]
	var at := offset
	if s.rides:
		var right := Vector3(-heading.z, 0.0, heading.x)
		at = car.origin + right * offset.x + Vector3.UP * offset.y - heading * offset.z
	at.y += s.lift
	var middle := car.origin + Vector3.UP * b.tall * 0.5
	var basis := Basis.looking_at(middle - at, Vector3.UP)
	# The lens that makes the car as wide on the picture as is wanted.
	var least := INF
	var most := -INF
	var low := INF
	var high := -INF
	for c in corners(car, heading, b):
		var d := (c - at) * basis
		var x := d.x / maxf(-d.z, 0.3)
		var y := d.y / maxf(-d.z, 0.3)
		least = minf(least, x)
		most = maxf(most, x)
		low = minf(low, y)
		high = maxf(high, y)
	var half := (most - least) / (2.0 * maxf(lerpf(s.wide_from, s.wide_to, e), 0.05)) # half the picture's width at one metre
	var tall := clampf(half / aspect, tan(deg_to_rad(2.6)), tan(deg_to_rad(27.0)))
	half = tall * aspect
	# Turned a little away, so that the car, by its outline, stands where the words leave room for it.
	var turn := atan((where.x - 0.5) * 2.0 * half) - atan((least + most) * 0.5)
	var tip := atan((where.y - 0.5) * 2.0 * tall) + atan((low + high) * 0.5)
	basis = basis * Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, tip)
	return [Transform3D(Basis.looking_at(-basis.z, Vector3.UP), at), rad_to_deg(atan(tall)) * 2.0]


static func corners(car: Transform3D, heading: Vector3, b: Body) -> PackedVector3Array:
	var right := Vector3(-heading.z, 0.0, heading.x) * b.wide * 0.5
	var fwd := heading * b.long * 0.5
	var out := PackedVector3Array()
	for y: float in [0.0, b.tall]:
		var o := car.origin + Vector3.UP * y
		out.append_array(PackedVector3Array([o + right + fwd, o + right - fwd, o - right + fwd, o - right - fwd]))
	return out


func _judge(s: Shot, at: PackedVector3Array, way: PackedVector3Array, lit: PackedFloat32Array, sun: Vector3, stand: Stand, where: Vector2, aspect: float) -> void:
	var last := clampi(roundi(s.seconds / AHEAD * SAMPLES), 4, at.size() - 1)
	s.score = -1000.0
	var car := Transform3D.IDENTITY
	if not s.rigid:
		# Up over rises in the ground, a little.
		var need := 0.0
		var heli := s.kind.begins_with("heli")
		for i in last + 1:
			car.origin = at[i]
			var eye: Transform3D = pose(s, float(i) / last, car, way[i], body, where, aspect)[0]
			var keep := 4.0 if heli else (0.42 if stand.paved(eye.origin.x, eye.origin.z) else 1.35)
			need = maxf(need, stand.ground(eye.origin.x, eye.origin.z) + keep - eye.origin.y)
		if need > (7.0 if heli else 1.5):
			s.why = "ground"
			return
		s.lift = need
	var name := NAME_TITLE if where.y > 0.5 else NAME_MENU
	var foot := 0.93 if where.y > 0.5 else 0.70
	var visible := 0.0
	var worst := 0
	var calm := 0.0
	var light := 0.0
	var facing := 0.0
	var width := 0.0
	var sky := 0.0
	var grassy := 0.0
	for i in last + 1:
		car = Transform3D(Basis.looking_at(way[i], Vector3.UP), at[i])
		var got := pose(s, float(i) / last, car, way[i], body, where, aspect)
		var cam: Transform3D = got[0]
		var tall := tan(deg_to_rad(float(got[1]) * 0.5))
		var half := tall * aspect
		var eye := cam.origin
		if stand.crowded(eye, 1.1 if s.rides else 1.8):
			s.why = "plants at the lens"
			return
		# Grass across the whole foot of the picture is dull: better the road.
		if not s.rigid and i % 4 == 0:
			for gx in 3:
				var line := cam.basis * Vector3((gx * 0.5 - 0.5) * 2.0 * half, -0.75 * tall, -1.0).normalized()
				if line.y < -0.01:
					var down := (eye.y - at[i].y) / -line.y
					var spot := eye + line * down
					if down < 14.0 and not stand.paved(spot.x, spot.z):
						grassy += 1.0 / 3.0 / (last / 4 + 1)
		light += lit[i]
		# What is behind the name: a net of lines through it.
		for gx in 4:
			for gy in 3:
				var q := name.position + name.size * Vector2((gx + 0.5) / 4.0, (gy + 0.5) / 3.0)
				var line := cam.basis * Vector3((q.x - 0.5) * 2.0 * half, -(q.y - 0.5) * 2.0 * tall, -1.0).normalized()
				var hit := stand.meet(eye, eye + line * 95.0, false)
				if hit.y < 0.0:
					calm += 1.0
				elif hit.y == 1.0:
					calm += 0.3 + 0.5 * smoothstep(15.0, 70.0, hit.x)
				elif hit.y == 0.0:
					calm -= 0.7 * (1.0 - smoothstep(30.0, 90.0, hit.x))
		# Some sky, so that there is somewhere to drive to.
		if i % 3 == 0:
			for gx in 3:
				var line := cam.basis * Vector3((gx * 0.3 - 0.3) * 2.0 * half, 0.8 * tall, -1.0).normalized()
				if line.y > -0.01 and stand.meet(eye, eye + line * 160.0).y < 0.0:
					sky += 1.0 / 3.0 / (last / 3 + 1)
		# Nothing close across the foot of the picture either.
		for gx in 4:
			var line := cam.basis * Vector3((gx * 0.2 - 0.16) * 2.0 * half, -0.62 * tall, -1.0).normalized()
			var hit := stand.meet(eye, eye + line * minf(9.0, eye.distance_to(car.origin) * 0.8), false)
			if hit.y >= 0.0 and not s.rigid:
				s.why = "something in front"
				return
		if s.rigid:
			visible += 1.0
			continue
		var box := Rect2()
		var some := false
		for c in corners(car, way[i], body):
			var d := (c - eye) * cam.basis
			var q := Vector2(0.5 + d.x / maxf(-d.z, 0.2) / half * 0.5, 0.5 - d.y / maxf(-d.z, 0.2) / tall * 0.5)
			box = box.expand(q) if some else Rect2(q, Vector2.ZERO)
			some = true
		width += box.size.x
		if box.size.x < 0.11 or box.size.x > 0.55:
			s.why = "size"
			return
		if box.position.x < 0.3 or box.end.x > 0.99 or box.end.y > foot or box.grow(0.008).intersects(name):
			s.why = "off its place"
			return
		# Five places on the car, all of which should be seen.
		var seen := 0
		var right := Vector3(-way[i].z, 0.0, way[i].x)
		for point: Vector3 in [Vector3(0, 0.75, 0), Vector3(0, 0.45, 0.42), Vector3(0, 0.45, -0.42), Vector3(0, 0.25, 0.3), Vector3(0, 0.25, -0.3)]:
			var target := at[i] + Vector3.UP * point.y * body.tall - way[i] * point.z * body.long + right * point.x
			target += (eye - target).normalized() * body.wide * 0.6
			if stand.meet(eye, target).y < 0.0:
				seen += 1
		visible += seen / 5.0
		if seen < 4:
			worst += 1
		var flat := car.origin - eye
		flat.y = 0.0
		facing += flat.normalized().dot(Vector3(sun.x, 0.0, sun.z).normalized())
	var n := float(last + 1)
	s.seen = visible / n
	s.calm = calm / n / 12.0
	s.lit = light / n
	if s.seen < 0.9 or worst > 1:
		s.why = "car hidden"
		return
	# These two only cost points: a road through a forest has nothing better to give.
	var poor := 0.0
	if s.calm < 0.42:
		s.why = "busy behind the name"
		poor += 1.5 + (0.42 - s.calm) * 4.0
	if s.lit < 0.45:
		s.why = "in the shade"
		poor += 1.5 + (0.45 - s.lit) * 2.0
	if s.calm < 0.0:
		return
	facing /= n
	if sky < 0.2:
		s.why = "no sky"
		return
	s.score = 0.8 * minf(sky, 0.8) + 1.2 * s.lit + 1.0 * s.calm + 0.8 * (s.seen - 0.9) * 10.0
	if s.rigid:
		s.score -= 0.15
	else:
		# Best with the low sun to one side, a little beyond the car: light along it, and an edge that glows.
		s.score += 0.9 * (1.0 - absf(facing - 0.1) / 0.8)
		s.score += 0.5 * smoothstep(0.15, 0.34, width / n)
	s.score += float(LIKED.get(s.kind, 0.0)) - 0.2 * s.lift - 0.7 * grassy - poor


## Fences and guard rails near the road ahead: places along them, with how high they reach.
func _fences(line: PackedVector3Array) -> PackedVector4Array:
	var out := PackedVector4Array()
	if world.roadside == null or line.is_empty():
		return out
	for node: Node in world.roadside.get_children():
		for c: Node in node.get_children():
			if not c.has_meta("row"):
				continue
			var row: PackedFloat32Array = c.get_meta("row")
			var base := (node as Node3D).position
			var size: Vector2 = c.get_meta("size")
			for i in range(0, row.size(), 12):
				var p := base + Vector3(row[i + 3], row[i + 7], row[i + 11])
				for k in range(0, line.size(), 2):
					if absf(line[k].x - p.x) < 55.0 and absf(line[k].z - p.z) < 55.0:
						var along := Vector3(row[i], row[i + 4], row[i + 8]) * size.x * 0.5
						for q: Vector3 in [p - along, p + along]:
							out.append(Vector4(q.x, q.y, q.z, size.y))
						break
	return out


## Walls, signs, lamp posts and whatever else is solid: asked of the physics, in the frame, so only for the few best.
func _clear_of_walls(s: Shot, at: PackedVector3Array, way: PackedVector3Array, moved: Vector3) -> bool:
	if s.rigid:
		return true
	var space := vehicle.get_world_3d().direct_space_state
	var last := clampi(roundi(s.seconds / AHEAD * SAMPLES), 4, at.size() - 1)
	var hidden := 0
	for i in range(0, last + 1, 2):
		var car := Transform3D(Basis.IDENTITY, at[i] + moved)
		var eye: Transform3D = pose(s, float(i) / last, car, way[i], body, Vector2(0.5, 0.5), 1.78)[0]
		_touch.transform = Transform3D(Basis.IDENTITY, eye.origin + Vector3.UP * 0.7)
		if not space.intersect_shape(_touch, 1).is_empty():
			return false
		_ray.from = eye.origin
		_ray.to = car.origin + Vector3.UP * body.tall * 0.6
		if not space.intersect_ray(_ray).is_empty():
			hidden += 1
	return hidden == 0


## A shot that is hardly ever wrong, for when nothing better was found: fixed to the car, one side and then the other.
func fallback() -> Shot:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var s := _draft("nose" if not recent.is_empty() and recent[-1] == "flank" else "flank", PackedVector3Array(), PackedVector3Array(), rng, null)
	s.score = 0.0
	s.seconds = 6.0
	return s
