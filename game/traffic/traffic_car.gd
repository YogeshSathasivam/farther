class_name TrafficCar
extends RigidBody3D
## One vehicle of the traffic. It is moved along its lane rather than fully
## simulated, until something hits it: then it becomes a loose body that
## slides, stops, and later pulls itself together and drives on.

enum State { DRIVING, PARKED, WRECKED, RECOVERING }

const BRIDGE_ABOVE := 1.0 # the same below a bridge
const ROAD_ABOVE := 0.12 # how far the drawn road lies above the ground that is cut for it, metres
const JUNCTION_R := 13.0 # how far either side of a junction the turn is smoothed over while no better way is known

var traffic: Node
var spec_id := "hatchback"
var spec: Dictionary
var cursor: RoadCursor
var state := State.DRIVING
var speed := 0.0
var accel := 0.0
var lane := 0.0 # sideways from the centre line, to the right of travel
var lane_home := 0.0
var lane_target := 0.0
var cruise := 1.0 # share of the speed limit this driver likes
var headway := 1.4 # seconds kept to the vehicle in front
var push := 1.6 # acceleration when the road is clear
var ease := 2.6 # braking the driver finds comfortable
var bold := 0.3
var lawful := true
var length := 4.4
var half_w := 0.95
var allowed := 10.0
var lead: Object
var lead_gap := INF
var lead_speed := 0.0
var stop_gap := INF
var waiting := false
var unfit := {} # at the junction ahead: road -> metres of room, for ways that something long found too tight
var unfit_at := Vector3i.ZERO
var refused := "" # why the junction ahead is not its to enter, while it waits
var hold_lane := false # someone is alongside in the lane it wants to move into
var works_wait := false # held at the line at roadworks while the other direction comes through
var stopped_for := 0.0
var passing := false
var pass_obj: Object
var aside := 0.0
var aside_by := 1.1 # metres to its own edge meanwhile
var has_lock := false
var lock_node := Vector3i.ZERO
var lock_from: Vector3i # the road it came to that junction by, and its way through
var lock_way: TurnWay
var turn: TurnWay # the way through a junction that it is on
var turn_s := 0.0 # and how far along it the rear axle is
var _aside := 0.0 # metres beside that way where it came onto it, taken back over the next few
var _aside_s := 0.0 # from where on in its turn it comes back to its side
var _next: TurnWay
var _next_from := Vector3i(1 << 30, 0, 0)
var _next_asked := 0.0
var _next_forward := false
var squeezing: TrafficCar # the one it creeps past, see Traffic._look_ahead
var squeezing_hard := false
var back_off := 0.0 # metres to roll back, for somebody who cannot get round the corner otherwise
var back_wait := 0.0 # and seconds to stand still for it
var squeezing_free := false # and has stood there for so long that it goes past in any case
var squeezes_player := false
var _next_wait := 0.0
var body := {} # its size, for finding ways
var conn := {}
var conn_node := Vector3i(1 << 30, 0, 0)
var wreck_time := 0.0
var rest_time := 0.0
var hazard := false
var _turn_way := 0
var lane_time := 0.0 # seconds since it last changed lanes
var _lean := Vector2.ZERO # of the body on its springs: nose up, and to the left; radians
var _lean_speed := Vector2.ZERO
var _leant := Vector2.ZERO # what is drawn
var _signal := 0
var temporary := true # removed when far away; parked cars that belong to a town are not
var world_pos := Vector3.ZERO # for standing cars: where they are in the world
var heading := Vector3.FORWARD
var visual: Dictionary
var lamp: SpotLight3D
var trailer: TrafficTrailer
var tail := 0.0 # how far its trailer reaches back behind it
var _spin := 0.0
static var _ray: PhysicsRayQueryParameters3D
var _glow: Array[MeshInstance3D] = []
var _brake_shown := false
var _blend := 1.0
var _from := Transform3D()
var _key := Vector3i(1 << 30, 0, 0)
var _steer := 0.0
var blocked_by: Object # the player or a wreck it would otherwise drive into


func setup(owner_traffic: Node, id: String, colour: Color, solid: bool) -> void:
	traffic = owner_traffic
	spec_id = id
	spec = VehicleSpecs.SPECS[id]
	length = spec["length"]
	half_w = float(spec["width"]) * 0.5
	body = TurnWay.body_of(spec)
	visual = VehicleModel.light(id, colour)
	add_child(visual["root"])
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var h := float(spec["height"]) - 0.25
	box.size = Vector3(float(spec["width"]) * 0.94, h, length * 0.96)
	col.shape = box
	col.position = Vector3(0.0, 0.25 + h * 0.5, VehicleSpecs.body_middle(spec))
	add_child(col)
	mass = spec["mass"]
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 0.45, 0.0)
	var mat := PhysicsMaterial.new()
	mat.friction = 0.75
	mat.bounce = 0.05
	physics_material_override = mat
	linear_damp = 0.35
	angular_damp = 1.4
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	collision_layer = 2 if solid else 0
	collision_mask = 1 | 2 | 4
	set_meta("traffic", true)
	if spec.has("hitch") and spec_id == "lorry":
		trailer = TrafficTrailer.new()
		add_child(trailer)
		trailer.setup(self, randf())
		tail = trailer.tail
		body = TurnWay.body_of(spec, trailer.reach(), trailer.overhang(), float(trailer.spec["width"]))


## The glow of its lamps, and of its trailer's.
func show_glow(on: bool) -> void:
	if on and _glow.is_empty():
		_glow.append(VehicleModel.glow(visual))
		add_child(_glow[0])
		if trailer != null:
			_glow.append(VehicleModel.glow(trailer.visual))
			trailer.add_child(_glow[1])
	for g in _glow:
		g.visible = on


func is_moving_traffic() -> bool:
	return state == State.DRIVING or state == State.RECOVERING


func tick(dt: float, near: bool) -> void:
	match state:
		State.DRIVING, State.RECOVERING:
			_drive(dt, near)
		State.WRECKED:
			wreck_time += dt
			speed = linear_velocity.length()
			heading = -global_transform.basis.z
			rest_time = rest_time + dt if speed < 0.4 else 0.0
			if trailer != null:
				trailer.follow(linear_velocity * dt, dt, near)
		State.PARKED:
			speed = 0.0
			if trailer != null:
				trailer.follow(Vector3.ZERO, dt, near)
	if near:
		_show_indicator()


## Which way it is signalling: turning at a junction, or moving out and back in again.
func _show_indicator() -> void:
	var way := 0
	if hazard:
		way = 2
	elif in_junction() and _turn_way != 0:
		way = _turn_way
	elif absf(lane_target - lane) > 0.6:
		way = 1 if lane_target > lane else -1
	if way == _signal:
		return
	_signal = way
	if trailer != null:
		trailer.signal_way(way)
	VehicleModel.show_signal(visual, way)


## Over into another lane of the same road.
func change_lane(to: int) -> void:
	cursor.lane = to
	lane_home = _lane()
	lane_target = lane_home
	lane_time = 0.0


## Onto a road that runs on from the last one: the same place in the lane, measured from its own middle.
func _run_on() -> void:
	_key = cursor.key
	var was := lane_home
	lane_home = _lane()
	lane += lane_home - was
	lane_target = lane_home
	passing = false


func _drive(dt: float, near: bool) -> void:
	lane_time += dt
	if back_wait > 0.0:
		_make_room(dt, near)
		return
	if cursor.key != _key:
		_key = cursor.key
		lane_home = _lane()
		if not passing:
			lane_target = lane_home + (RoadCursor.side * aside_by if aside > 0.0 else 0.0)
	if not is_inf(lead_gap):
		lead_gap -= (speed - lead_speed) * dt
	if not is_inf(stop_gap):
		stop_gap -= speed * dt
	var v0 := maxf(allowed * (0.75 if aside > 0.0 else 1.0), 0.1)
	var a := push * (1.0 - pow(speed / v0, 4.0))
	if speed > v0:
		a = maxf(a, -ease)
	var closing := speed - lead_speed
	var s_lead := (2.4 if half_w < 1.1 and lead != traffic.player else 3.6) + maxf(0.0, speed * headway + speed * closing / (2.0 * sqrt(push * ease)))
	var s_stop := 0.9 + maxf(0.0, speed * 0.25 + speed * speed / (2.0 * sqrt(push * ease)))
	var hold := 0.0
	if not is_inf(lead_gap):
		hold = maxf(hold, pow(s_lead / maxf(lead_gap, 0.3), 2.0))
	if not is_inf(stop_gap):
		hold = maxf(hold, pow(s_stop / maxf(stop_gap, 0.3), 2.0))
	a = maxf(a - push * hold, -8.5)
	accel = a
	speed = maxf(speed + a * dt, 0.0)
	if speed < 0.06 and a <= 0.0:
		speed = 0.0
	stopped_for = stopped_for + dt if speed < 0.3 else 0.0
	if aside > 0.0:
		aside -= dt
		if aside <= 0.0 and not passing:
			lane_target = lane_home
	var dist := speed * dt
	if near and collision_layer != 0 and (dist > 0.0 or lane != lane_target):
		# Never drive on into something the physics moves: either it becomes a real crash, or we wait.
		# At speed only a certain hit counts; at a crawl it keeps a hand's width away.
		var fast := speed > 3.0
		var hit: Object = traffic.about_to_hit(self, dist + (0.02 if fast else 0.2), -0.04 if fast else 0.12)
		if hit != null:
			if fast:
				if traffic.chatty:
					var hb: Node3D = hit
					var rel := global_transform.affine_inverse() * hb.global_position
					print("  crash at t=%.0f: %s at %.0f km/h, lane %.1f>%.1f, into %s %.1f m ahead and %.1f m to the right, turned %.2f, its speed %.0f km/h, lead %s gap %.1f, passing %s, in junction %s" % [traffic.clock, spec_id, speed * 3.6, lane, lane_target, "the player" if hit == traffic.player else "a wreck", -rel.z, rel.x, heading.dot(-hb.global_transform.basis.z), (hb as RigidBody3D).linear_velocity.length() * 3.6, "player" if lead == traffic.player else ("car" if lead != null else "none"), lead_gap, passing, in_junction()])
				wreck()
				traffic.stats["wrecks"] += 1
			else:
				speed = 0.0
				accel = 0.0
				stopped_for += dt
				blocked_by = hit
			return
		blocked_by = null
	else:
		blocked_by = null
	if turn != null:
		turn_s += dist
	elif dist > 0.0 and not cursor.advance(dist):
		traffic.remove(self)
		return
	if cursor.key != _key and cursor.joined and not in_junction():
		_run_on()
	if not hold_lane:
		lane = move_toward(lane, lane_target, dt * 1.4 * clampf(speed / 5.0, 0.15, 1.0))
	_pose(dist, dt, near)


## Rolls back at walking pace while there is room behind, and then stands until the other is by.
func _make_room(dt: float, near: bool) -> void:
	back_wait -= dt
	speed = 0.0
	accel = 0.0
	var by := minf(dt * 0.9, back_off)
	if by <= 0.0 or not traffic.room_behind(self):
		if turn == null and aside > 0.0 and lane != lane_target: # to the side, then
			aside -= dt
			lane = move_toward(lane, lane_target, dt * 0.2)
			_pose(0.0, dt, near)
		return
	if turn != null and turn_s <= by and cursor.key == turn.from:
		turn = null # back on the road it came along
		turn_s = 0.0
		conn_node = Vector3i(1 << 30, 0, 0)
	if turn != null:
		by = minf(by, turn_s)
		turn_s -= by
	else:
		var s := cursor.along()
		by = minf(by, s if cursor.forward else cursor.length() - s)
		cursor.set_along(s - by if cursor.forward else s + by)
	back_off -= by
	if by > 0.0:
		_pose(-by, dt, near)


func in_junction() -> bool:
	return turn != null or not conn.is_empty()


## The way through the junction ahead, or null while it is not known.
func next_way() -> TurnWay:
	# Whoever turns round at the end of a road is still on the same one, but goes the other way.
	if _next_from != cursor.key or _next_forward != cursor.forward:
		_next_from = cursor.key
		_next_forward = cursor.forward
		_next = null
		_next_wait = 0.0
		_next_asked = traffic.clock
	if _next == null and traffic.clock >= _next_wait:
		_next_wait = traffic.clock + 0.1
		_next = traffic.way_for(cursor, self)
	return _next


## Whether its way through the junction ahead is still being worked out. Some have none: those are not waited for.
func way_pending() -> bool:
	return next_way() == null and traffic.clock - _next_asked < 3.0 and not cursor.joins_ahead()


## How many metres of a way through a junction lie behind the middle of its rear axle.
func way_gone(b: TurnWay) -> float:
	if turn != null and turn.node == b.node: # it may still be coming out of the junction before
		return turn_s
	if cursor.key == b.to and cursor.forward == b.to_forward:
		return b.length + cursor.length() - cursor.to_junction() - b.trail
	return 0.0


## It has chosen another road at the junction ahead.
func change_way() -> void:
	_next_from = Vector3i(1 << 30, 0, 0)
	if turn != null: # at the line it has begun to turn already, and would go where there is no room after all
		turn = null
		turn_s = 0.0
		conn_node = Vector3i(1 << 30, 0, 0)


## Whether it can still choose: once it is round the corner a little, it cannot. Something long begins its turn sooner,
## and would move sideways a little: only where nobody sees it.
func may_change_way() -> bool:
	var most := 1.5 if global_position.distance_to(traffic.player.global_position) < 90.0 else 3.5
	return conn.is_empty() and (turn == null or (turn_s < most and turn.from == cursor.key))


## Forgets where it was going.
func lose_way() -> void:
	turn = null
	conn = {}
	_next = null
	_next_from = Vector3i(1 << 30, 0, 0)


func _pose(dist: float, dt: float, near: bool) -> void:
	var jd := cursor.to_junction()
	if not in_junction() and cursor.junction_ahead() != conn_node and jd < 60.0 and not cursor.joins_ahead():
		var next := next_way()
		if next != null:
			var begun := next.lead - jd - float(body["rear"])
			if begun >= 0.0 and begun < 12.0:
				turn = next
				turn_s = begun
				_aside_s = 0.0
				_aside = lane - cursor.lane_offset()
				_turn_way = turn.way
				conn_node = turn.node
		if turn == null and jd < JUNCTION_R:
			_begin_turn(jd)
	var p: Vector3
	var fwd: Vector3
	var bank := 0.0
	if turn != null:
		var world: World = traffic.world
		var way := turn.direction(turn_s)
		fwd = Vector3(way.x, 0.0, way.y)
		if passing and is_instance_valid(pass_obj) and ((pass_obj as Node3D).global_position - global_position).dot(heading) > -(length * 0.5 + 2.5):
			_aside_s = turn_s # not back to its side before it is past
		var axle := turn.scene_point(turn_s, world.origin_x, world.origin_z) + Vector3(-fwd.z, 0.0, fwd.x) * _aside * (1.0 - smoothstep(0.0, 14.0, turn_s - _aside_s))
		var nose := axle + fwd * float(body["base"])
		turn.place(cursor, minf(turn_s + float(body["rear"]), turn.length))
		var about := cursor.point().y
		var climb := cursor.grade()
		axle.y = road_below(axle.x + world.origin_x, axle.z + world.origin_z, about - climb * float(body["rear"]), near)
		nose.y = road_below(nose.x + world.origin_x, nose.z + world.origin_z, about + climb * (float(body["base"]) - float(body["rear"])), near)
		if near:
			bank = clampf(road_below(axle.x - fwd.z + world.origin_x, axle.z + fwd.x + world.origin_z, axle.y, near) - axle.y, -0.12, 0.12)
		fwd = (nose - axle).normalized()
		p = axle + fwd * float(body["rear"])
		if turn_s >= turn.length:
			cursor.advance(float(body["rear"]))
			turn = null
			_key = cursor.key
			lane_home = _lane()
			lane = cursor.lane_offset()
			lane_target = lane_home
			passing = false
	elif not conn.is_empty():
		conn["s"] = float(conn["s"]) + dist
		var u := clampf(float(conn["s"]) / float(conn["len"]), 0.0, 1.0)
		var p0: Vector3 = conn["p0"]
		var p1: Vector3 = conn["p1"]
		var p2: Vector3 = conn["p2"]
		var w := 1.0 - u
		p = p0 * (w * w) + p1 * (2.0 * w * u) + p2 * (u * u)
		fwd = (p1 - p0) * w + (p2 - p1) * u
		bank = lerpf(conn["b0"], conn["b2"], u)
		# The line runs straight between the heights of two roads, but the ground of a junction has its own shape.
		var axles := _axles_on_road(p, fwd, near)
		p = axles[0]
		fwd = axles[1]
		if u >= 1.0:
			conn = {}
			lane_home = _lane()
			lane = lane_home
			lane_target = lane_home
			passing = false
	else:
		p = cursor.lane_point(lane)
		fwd = cursor.tangent()
		fwd.y = cursor.grade()
		bank = cursor.bank()
		if near and float(spec["wheelbase"]) > 4.0:
			# Something this long does not lie along the slope at its middle.
			var axles := _axles_on_road(p, fwd, true)
			p = axles[0]
			fwd = axles[1]
	if fwd.length_squared() < 0.0001:
		fwd = heading
	fwd = fwd.normalized()
	var flat := Vector3(fwd.x, 0.0, fwd.z).normalized()
	# From lane to turn and back its middle and its rear axle do not lie quite in line: no more than its wheels could do.
	var jump := Vector3(heading.x, 0.0, heading.z).normalized().signed_angle_to(flat, Vector3.UP)
	# The further it has fallen behind, the faster it catches up, but never in one step, unless it was put somewhere else.
	var most := (0.002 + dist * 0.24) * (1.0 + maxf(absf(jump) - 0.15, 0.0) * 5.0)
	if absf(jump) > most and dist > 0.0 and p.distance_squared_to(global_position) < (dist + 2.0) * (dist + 2.0):
		fwd = fwd.rotated(Vector3.UP, signf(jump) * most - jump)
		flat = Vector3(fwd.x, 0.0, fwd.z).normalized()
	var swing := 0.0
	if dist > 0.001:
		swing = Vector3(heading.x, 0.0, heading.z).normalized().signed_angle_to(flat, Vector3.UP)
		_steer = lerpf(_steer, clampf(atan(float(spec["wheelbase"]) * swing / dist), -0.6, 0.6), minf(dt * 8.0, 1.0))
	heading = fwd
	var xf := Transform3D(lying(fwd, bank), p)
	if state == State.RECOVERING:
		_blend += dt / 2.5
		if _blend >= 1.0:
			state = State.DRIVING
		else:
			xf = _from.interpolate_with(xf, smoothstep(0.0, 1.0, _blend))
	var was := global_position
	global_transform = xf
	if trailer != null:
		var step := xf.origin - was
		trailer.follow(step if step.length() < dist + 1.0 else fwd * dist, dt, near)
	if near:
		_spin += dist / float(spec["wheel_radius"])
		var wheels: Array[Node3D] = visual["wheels"]
		for i in wheels.size():
			wheels[i].rotation = Vector3(-_spin, _steer if i < 2 else 0.0, 0.0)
		_show_brake(accel < -0.9 or speed < 0.2)
		_ride(speed * swing / dt if dt > 0.0 else 0.0, dt)


## The body on its springs: the nose goes down when it brakes and comes back when it stands, and it leans out of a bend.
## side is the pull to the left, m/s2.
func _ride(side: float, dt: float) -> void:
	var tall := 0.55 if float(spec["height"]) > 2.9 else 1.0 # stiff springs under the heavy ones
	var aim := Vector2(clampf(accel if speed > 0.05 else 0.0, -7.0, 4.0) * 0.0052, -clampf(side, -6.0, 6.0) * 0.0070) * tall
	var step := minf(dt, 0.04)
	_lean_speed += ((aim - _lean) * 62.0 - _lean_speed * 7.0) * step
	_lean += _lean_speed * step
	if _lean.distance_squared_to(_leant) > 1e-8:
		_leant = _lean
		(visual["sprung"] as Node3D).rotation = Vector3(_lean.x, 0.0, _lean.y)


## Pointing that way on a road that rises to the right by "bank" for each metre.
static func lying(fwd: Vector3, bank: float) -> Basis:
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized() + Vector3.UP * bank
	return Basis.looking_at(fwd, right.cross(fwd).normalized())


## Height of what is drawn at a place in the world: WorldGen gives the ground, which is cut a little below the road.
## The ground only knows the edge of the nearest road, and the wide middle and round corners of a junction lie past it:
## whoever knows that it is on tarmac there says so.
func road_height(x: float, z: float, tarmac: bool = false) -> float:
	var s: PackedFloat32Array = traffic.world.gen.surface_at(x, z)
	var paved := tarmac or s[1] >= 0.0 and (s[4] <= s[3] or int(s[0]) == 0)
	return s[6] + ((BRIDGE_ABOVE if s[7] > 0.5 else ROAD_ABOVE) if paved else 0.0)


## The same in a junction, where the road should be at about this height. Close by it feels for the solid road, because
## where roads join, that is not quite the shape the ground was cut to. On a bridge the ground is far below the road.
func road_below(x: float, z: float, about: float, near: bool) -> float:
	var ground: PackedFloat32Array = traffic.world.gen.surface_at(x, z)
	var y := ground[6] + ROAD_ABOVE
	if ground[7] > 0.5 or absf(y - about) > 1.0:
		y = about
	if not near:
		return y
	var world: World = traffic.world
	if _ray == null:
		_ray = PhysicsRayQueryParameters3D.new()
		_ray.collision_mask = 1
	_ray.from = Vector3(x - world.origin_x, maxf(y, about) + 0.4, z - world.origin_z)
	_ray.to = Vector3(_ray.from.x, minf(y, about) - 0.35, _ray.from.z)
	var hit := world.get_world_3d().direct_space_state.intersect_ray(_ray)
	return (hit["position"] as Vector3).y if not hit.is_empty() and (hit["normal"] as Vector3).y > 0.9 else y


## Its middle and the way it points, with both axles on the road that is there. As they were where that is far off, as
## on another floor of something.
func _axles_on_road(p: Vector3, fwd: Vector3, near: bool) -> Array[Vector3]:
	var base := float(spec["wheelbase"])
	var on := Vector3(fwd.x, 0.0, fwd.z).normalized() * base * 0.5
	var climb := fwd.y / maxf(Vector2(fwd.x, fwd.z).length(), 0.001) * base * 0.5
	var back := road_below(p.x - on.x + traffic.world.origin_x, p.z - on.z + traffic.world.origin_z, p.y - climb, near)
	var front := road_below(p.x + on.x + traffic.world.origin_x, p.z + on.z + traffic.world.origin_z, p.y + climb, near)
	if on == Vector3.ZERO or absf((back + front) * 0.5 - p.y) > 0.6 or absf(front - back) > base * 0.25:
		return [p, fwd]
	return [Vector3(p.x, (back + front) * 0.5, p.z), on * 2.0 + Vector3.UP * (front - back)]


## Lies on the ground that is there, not level: front to back and side to side. Stays level where the
## ground is far off, as on the upper floor of something.
func _lie_down(to_ground: bool) -> void:
	if traffic == null or traffic.world == null or not "gen" in traffic.world:
		return
	var fwd := Vector3(heading.x, 0.0, heading.z).normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var ahead := float(spec["wheelbase"]) * 0.5
	var aside_by := float(spec["track"]) * 0.5
	var h: Array[float] = []
	for k: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, -1)]:
		var q := world_pos + right * k.x * aside_by + fwd * k.y * ahead
		h.append(road_height(q.x, q.z))
	var middle := (h[0] + h[1] + h[2] + h[3]) * 0.25
	if absf(middle - world_pos.y) > 0.6 or h.max() - h.min() > float(spec["wheelbase"]) * 0.25:
		return
	fwd.y = clampf((h[0] + h[1] - h[2] - h[3]) * 0.25 / ahead, -0.25, 0.25)
	global_transform.basis = lying(fwd.normalized(), clampf((h[1] + h[3] - h[0] - h[2]) * 0.25 / aside_by, -0.2, 0.2))
	heading = -global_transform.basis.z
	if to_ground:
		world_pos.y = middle
		global_position.y = middle


## Where this vehicle keeps to on its road. On a narrow track, wide vehicles run a wheel on the verge.
func _lane() -> float:
	var off := cursor.lane_offset()
	if cursor.road_class() == 2:
		off = RoadCursor.side * maxf(absf(off), float(spec["width"]) * 0.5 + 0.22)
	return off


func _begin_turn(jd: float) -> void:
	conn_node = cursor.junction_ahead()
	var ahead := cursor.copy()
	if not ahead.advance(jd + JUNCTION_R):
		return
	var p0 := cursor.lane_point(lane)
	var t0 := cursor.tangent()
	var p2 := ahead.lane_point(ahead.lane_offset())
	var t2 := ahead.tangent()
	# The corner of the turn: where the way in and the way out would meet.
	var p1 := (p0 + p2) * 0.5
	var cross := t0.x * t2.z - t0.z * t2.x
	if absf(cross) > 0.12:
		var dx := p2.x - p0.x
		var dz := p2.z - p0.z
		var a := (dx * t2.z - dz * t2.x) / cross
		if a > 1.0 and a < 60.0:
			p1 = p0 + t0 * a
	elif t0.dot(t2) < 0.0:
		p1 += t0 * 9.0 # turning back at a dead end
	p1.y = (p0.y + p2.y) * 0.5
	conn = {"p0": p0, "p1": p1, "p2": p2, "len": jd + JUNCTION_R, "s": 0.0, "b0": cursor.bank(), "b2": ahead.bank()}
	_turn_way = 0 if absf(cross) < 0.35 else (1 if cross > 0.0 else -1)


func _show_brake(on: bool) -> void:
	if on == _brake_shown:
		return
	_brake_shown = on
	VehicleModel.show_brake(visual, on)


## Puts the car where its cursor says, with no easing from where it was.
func snap() -> void:
	if state == State.DRIVING:
		lose_way()
		_pose(0.0, 0.01, true)
	if trailer != null:
		trailer.snap()
	reset_physics_interpolation()


## Leaves it standing still at a place in the world, at that height or on the ground below.
func park(world_position: Vector3, basis: Basis, origin: Vector3, to_ground: bool = false) -> void:
	state = State.PARKED
	VehicleModel.lamps_out(visual)
	world_pos = world_position
	freeze = true
	global_transform = Transform3D(basis, world_position - origin)
	heading = -basis.z
	_lie_down(to_ground)
	speed = 0.0
	if trailer != null:
		trailer.snap()
	reset_physics_interpolation()


## Something hit it: let the physics take over.
func wreck() -> void:
	if state == State.WRECKED:
		return
	var vel := heading * speed
	traffic.release(self)
	state = State.WRECKED
	if not traffic.wrecks.has(self):
		traffic.wrecks.append(self)
	wreck_time = 0.0
	rest_time = 0.0
	hazard = true
	passing = false
	freeze = false
	sleeping = false
	linear_velocity = vel
	angular_velocity = Vector3.ZERO
	speed = vel.length()


## Back onto the road after a knock, if it is still on its wheels near one.
func try_recover() -> bool:
	if global_transform.basis.y.y < 0.85 or cursor == null:
		return false
	if not cursor.seat(global_position, -global_transform.basis.z, 9.0):
		return false
	if not traffic.spot_free(self, cursor.lane_point(_lane()), length * 0.5 + 2.0):
		return false
	cursor.choices = {}
	lose_way()
	_key = Vector3i(1 << 30, 0, 0)
	lane_home = _lane()
	lane = lane_home
	lane_target = lane_home
	conn = {}
	conn_node = Vector3i(1 << 30, 0, 0)
	_from = global_transform
	_blend = 0.0
	freeze = true
	traffic.wrecks.erase(self)
	state = State.RECOVERING
	hazard = false
	speed = 0.0
	lead_gap = INF
	stop_gap = INF
	allowed = 3.0
	_show_brake(false)
	return true
