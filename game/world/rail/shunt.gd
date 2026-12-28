class_name Shunt
extends RefCounted
## Clears a vehicle that a train has run into off the line. For a moment the train carries it along and it slides
## sideways, all of it at once and without turning, until no part is in the way of a train on either track. Then it
## comes to rest beside the line, upright, on its wheels and with nothing up against it, and is held there until the
## driver wants to go on, so that it cannot roll back. Where there is no good ground, or where its driver then tries in
## vain to get away, it is put back on the road. Its
## trailer goes with it, and a trailer that was left on the line is cleared the same way.

const TRAIN := 1.42 # half the width of a train
const ROOM := 0.9 # and what is left between it and the vehicle
const FAST := 11.0 # sideways, metres per second
const CREEP := 3.0 # along the line, where it would come to rest against something solid
const STOP := 25.0 # how quickly it comes to rest once it is clear
const AT_MOST := 5.0 # seconds: then it is put back on the road
const HOLD := 25.0 # seconds it is held at the most
const GONE := 3.0 # metres from where it stood: it has got away by itself
const IN_VAIN := 3.0 # seconds with the foot down and not getting anywhere
const WATCH := 40.0 # seconds its driver has for that

var parts: Array[WheeledBody] = []
var train: Trains.Train
var line: Rails.Line # kept: the train may go on to another one
var dir := 1
var world: World
var side := 1.0 # to the right of the train, or -1.0 to the left
var along := 0.0 # its speed the way the train goes
var time := 0.0
var clear := false
var held := -1.0 # seconds it has been standing since, or -1.0
var leaving := false # its driver has the vehicle again
var helped := false # it was put back on the road
var _rest := Vector3.ZERO # where it stood, in the world
var _tried := 0.0
var _was := Vector3.ZERO
var _masks: PackedInt32Array = []
var _shapes: Array[BoxShape3D] = []


func _init(the_world: World, by: Trains.Train, unit: Array[WheeledBody], speed: float) -> void:
	world = the_world
	train = by
	line = by.line
	dir = by.id[2]
	parts = unit
	var needs := [_need(1.0), _need(-1.0)]
	# The shorter way, unless there is a slope or a wall on that side.
	var steep := [_steep(1.0, needs[0]), _steep(-1.0, needs[1])]
	side = 1.0 if float(needs[0]) + 5.0 * float(steep[0]) <= float(needs[1]) + 5.0 * float(steep[1]) else -1.0
	along = speed
	for p in parts:
		_masks.append(p.collision_mask)
		p.collision_mask &= ~TownPieces.SOLID_LAYER # not into the posts and fences beside the line, nor the train
		var box := BoxShape3D.new()
		box.size = Vector3(float(p.spec["width"]), maxf(float(p.spec["height"]) - 0.6, 0.4), float(p.spec["length"]))
		_shapes.append(box)
		if not p.freeze:
			p.linear_velocity.y = clampf(speed * 0.06, 0.4, 1.4)
	if parts[0] is Vehicle:
		(parts[0] as Vehicle).impact.emit(clampf(speed * 0.4, 2.0, 9.0))


static func middle_of(p: WheeledBody) -> float:
	return VehicleSpecs.body_middle(p.spec) if p is Vehicle else 0.0


## Its four corners as a train sees them: metres to the right of its track, and ahead of the frame.
static func corners(p: WheeledBody, frame: Transform3D) -> PackedVector2Array:
	var out := PackedVector2Array()
	var back := middle_of(p)
	var half := Vector2(float(p.spec["width"]), float(p.spec["length"])) * 0.5
	for c: Vector2 in [Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(half.x, half.y), Vector2(-half.x, half.y)]:
		var to := p.global_transform * Vector3(c.x, 0.0, c.y + back) - frame.origin
		out.append(Vector2(to.dot(frame.basis.x), -to.dot(frame.basis.z)))
	return out


## From where to where along the track it reaches into a strip so far to each side of it. INF, -INF: not at all.
static func inside(shape: PackedVector2Array, half: float) -> Vector2:
	var out := Vector2(INF, -INF)
	for i in shape.size():
		var a := shape[i]
		var b := shape[(i + 1) % shape.size()]
		if absf(a.x) <= half:
			out = Vector2(minf(out.x, a.y), maxf(out.y, a.y))
		for edge: float in [-half, half]:
			if (a.x - edge) * (b.x - edge) < 0.0:
				var y := lerpf(a.y, b.y, (edge - a.x) / (b.x - a.x))
				out = Vector2(minf(out.x, y), maxf(out.y, y))
	return out


func _spot(p: WheeledBody) -> float:
	return line.path.nearest(p.global_position.x + world.origin_x, p.global_position.z + world.origin_z)


func _frame(s: float, way: int) -> Transform3D:
	return line.path.pose(s, way, 2.0, world.origin_x, world.origin_z)


## How far it still has to go to one side to be clear of both tracks.
func _need(to: float) -> float:
	var need := -INF
	for p in parts:
		var s := _spot(p)
		var frame := _frame(s, dir)
		var other := (_frame(s, -dir).origin - frame.origin).dot(frame.basis.x)
		var edge := maxf(0.0, other * to) + TRAIN + ROOM
		for c in corners(p, frame):
			need = maxf(need, edge - c.x * to)
	return need


## How much higher or lower the ground is over there, beyond what a car drives over.
func _steep(to: float, need: float) -> float:
	var worst := 0.0
	for p in parts:
		var frame := _frame(_spot(p), dir)
		var at := p.global_position + frame.basis.x * to * maxf(need, 0.0)
		worst = maxf(worst, absf(world.ground_at(at) - frame.origin.y) - 1.0)
	return worst


## One step of physics. True once it stands clear and drives on.
func step(dt: float) -> bool:
	for p in parts:
		if not is_instance_valid(p):
			return true
	# Somebody has put it somewhere else meanwhile.
	var at := _place()
	if time > 0.0 and at.distance_to(_was) > 6.0 + along * dt:
		_let_go()
		return true
	_was = at
	if leaving:
		return _leave(dt)
	if held >= 0.0:
		if _hold(dt):
			leaving = true
			held = 0.0
			_rest = at
		return not parts[0] is Vehicle and leaving
	time += dt
	var need := _need(side)
	clear = need <= 0.02
	# As long as any of it is before the train, it goes at least as fast as that.
	var gap := INF
	for p in parts:
		if train.line != line or int(train.id[2]) != dir:
			break
		var s := _spot(p)
		var reach := inside(corners(p, _frame(s, dir)), TRAIN + 0.1)
		if reach.x < INF:
			var nose := (s - train.at) * dir - train.half
			if nose + reach.y > 0.0:
				gap = minf(gap, nose + reach.x)
	var pushed := gap < 0.8
	if pushed:
		along = maxf(along, train.speed + (0.8 - gap) * 5.0)
	else:
		along = move_toward(along, 0.0, (STOP if clear else 4.0) * dt)
	if clear and along < CREEP and _blocked():
		along = CREEP
	elif clear and along <= 0.05:
		_let_go()
		if not _good():
			_put_back()
		held = 0.0
		return false
	if time > AT_MOST:
		_let_go()
		_put_back()
		held = 0.0
		return false
	var sideways := 0.0 if clear else minf(minf(sqrt(28.0 * need) + 1.0, FAST), need / dt)
	for p in parts:
		var frame := _frame(_spot(p), dir)
		var way := -frame.basis.z * along + frame.basis.x * side * sideways
		if p.freeze:
			(p as Trailer).place(Transform3D(p.global_transform.basis, p.global_position + Vector3(way.x, 0.0, way.z) * dt))
			continue
		p.sleeping = false
		p.linear_velocity = Vector3(way.x, clampf(p.linear_velocity.y, -6.0, 2.5), way.z)
		# On its wheels, however steep the bank: tyres dragged sideways would tip a tall one over.
		p.angular_velocity = p.global_transform.basis.y.cross(_up(p)) * 6.0
	return false


## Which way is up for something as long as this on the ground below it.
func _up(p: WheeledBody) -> Vector3:
	var xf := p.global_transform
	var back := xf.basis.z * float(p.spec["length"]) * 0.35
	var right := xf.basis.x * float(p.spec["width"]) * 0.5
	var along_it := back * 2.0
	along_it.y = world.ground_at(xf.origin + back) - world.ground_at(xf.origin - back)
	var across := right * 2.0
	across.y = world.ground_at(xf.origin + right) - world.ground_at(xf.origin - right)
	var up := along_it.cross(across).normalized()
	return up if up.y > 0.85 else (Vector3.UP * 0.85 + Vector3(up.x, 0.0, up.z)).normalized()


## It stands still until its driver sets off, and nobody else gets to move it.
func _hold(dt: float) -> bool:
	held += dt
	var car := parts[0] as Vehicle
	if car == null or held > HOLD or car.in_throttle > 0.05:
		return true
	for p in parts:
		p.linear_velocity = Vector3(0.0, minf(p.linear_velocity.y, 0.0), 0.0)
		p.angular_velocity = Vector3(p.angular_velocity.x, 0.0, p.angular_velocity.z)
	return false


## Where it is, wherever the origin has been moved to.
func _place() -> Vector3:
	var at := parts[0].global_position
	return Vector3(at.x + world.origin_x, at.y, at.z + world.origin_z)


## Beside a line there are ditches, posts and fences. Nobody has to stay there.
func _leave(dt: float) -> bool:
	held += dt
	if held > WATCH or helped or _place().distance_to(_rest) > GONE:
		return true
	if (parts[0] as Vehicle).in_throttle > 0.3:
		_tried += dt
	if _tried > IN_VAIN:
		_put_back()
		return true
	return false


## Whether it can stand here and drive off: upright, and not down a bank or below a bridge.
func _good() -> bool:
	for p in parts:
		var frame := _frame(_spot(p), dir)
		if p.global_transform.basis.y.y < 0.92 or absf(world.ground_at(p.global_position) - frame.origin.y) > 2.2 or absf(p.global_position.y - world.ground_at(p.global_position)) > 1.5:
			return false
	return true


## Whether something solid is where it stands. The train beside it is not.
func _blocked() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = TownPieces.SOLID_LAYER
	var own: Array[RID] = []
	for p in parts:
		own.append(p.get_rid())
	query.exclude = own
	for i in parts.size():
		query.shape = _shapes[i]
		query.transform = parts[i].global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, _shapes[i].size.y * 0.5 + 0.45, middle_of(parts[i])))
		var found := world.get_world_3d().direct_space_state.intersect_shape(query, 1)
		if not found.is_empty():
			return true
	return false


func _let_go() -> void:
	for i in parts.size():
		parts[i].collision_mask = _masks[i]
		if not parts[i].freeze:
			parts[i].linear_velocity = Vector3(0.0, minf(parts[i].linear_velocity.y, 0.0), 0.0)
			parts[i].angular_velocity = Vector3.ZERO


## It did not get free. The nearest road well away from the line will do.
func _put_back() -> void:
	if not parts[0] is Vehicle:
		return
	helped = true
	var frame := _frame(_spot(parts[0]), dir)
	var xf := parts[0].global_transform
	for far: float in [45.0, 120.0, 300.0, 0.0]:
		xf = parts[0].global_transform
		xf.origin += frame.basis.x * side * far
		xf = world.recover(xf)
		if line.path.gap(xf.origin.x + world.origin_x, xf.origin.z + world.origin_z) > 25.0:
			break
	(parts[0] as Vehicle).place(xf)
	_was = _place()
