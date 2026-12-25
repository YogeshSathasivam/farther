class_name Autodrive
extends RefCounted
## Drives a vehicle along the road: steers for a point ahead in its lane and
## slows for bends, junctions, weather and whatever is in front.

var world: World
var cursor := RoadCursor.new()
var style := 0.85 # how much of the comfortable limit to use
var obstacle_ahead: Callable # optional: (vehicle) -> [distance, speed] of what is in front
var target_speed := 0.0
var pass_shift := 0.0 # sideways move asked for by the traffic, to go round something standing in the lane
var _shift := 0.0
var hold_lateral := false # traffic alongside: stay where it is across the road for now
var lost_time := 0.0
var circuit := PackedVector2Array() # on a race circuit: the middle of the track, to lap instead of looking for a road
var way_out := PackedVector2Array() # on an airfield or in a quarry: the way to the road
var _way_at := -1
var _lap_at := -1
var _lap_way := 1
var _reseat := 0.0
var _blocked := 0.0
var _backing := 0.0
var _back_steer := 0.0
var _wide := 0.0 # metres a long vehicle is held to the outside of a bend, so its tail does not cut the corner
var bend := 0.0 # one over the radius of the sharpest bend just ahead, left is positive, for anything long


func _init(w: World) -> void:
	world = w
	cursor.roads = w.roads


func drive(v: Vehicle, dt: float) -> Dictionary:
	var pos := v.global_position
	var fwd := -v.global_transform.basis.z
	if not circuit.is_empty():
		var c := _drive_circuit(v, pos, fwd, dt)
		if not c.is_empty():
			return c
	if not way_out.is_empty():
		return _leave(v, pos, dt)
	_way_at = -1
	_reseat -= dt
	var lateral := cursor.follow(pos) if cursor.valid() else INF
	if (is_inf(lateral) or absf(lateral) > 30.0 or cursor.tangent().dot(fwd) < -0.3) and _reseat <= 0.0:
		_reseat = 0.5
		cursor.seat(pos, fwd)
		lateral = cursor.follow(pos) if cursor.valid() else INF
	if is_inf(lateral):
		lost_time += dt
		return {"steer": 0.0, "throttle": 0.0, "brake": 0.4}
	lost_time = 0.0
	cursor.turned_back = false
	var speed := maxf(v.speed, 0.0)
	var spec := v.spec
	var snow := float(world.snow_cover)
	var grip := (1.0 - 0.3 * float(world.wetness) * (1.0 - snow) - 0.66 * snow) * float(spec.get("tyre_mu", 1.0))
	var a_lat := minf(4.2 * grip * style, v.safe_g() * 9.81 * 0.55)
	var a_dec := 3.2 * grip

	# Steering: aim for a point ahead in the right-hand lane.
	_shift = move_toward(_shift, pass_shift, dt * 1.6)
	var lane := cursor.lane_offset() + _shift
	if hold_lateral:
		lane = clampf(lateral, -cursor.half_width() - 4.0, cursor.half_width() + 4.0)
	lane += _swing_wide(v, speed, dt)
	var ahead := cursor.copy()
	var reach := clampf(speed * 0.72, 7.0, 46.0)
	ahead.advance(reach)
	var target := ahead.lane_point(lane) if ahead.valid() else pos + fwd * reach
	var steer := _steer_to(v, target, speed)

	# Speed: the limit, eased for the bends and junctions coming up.
	# Slower in the wet, much slower on snow, as a careful driver would be.
	var limit := cursor.speed_limit() / 3.6 * lerpf(0.8, 1.05, style) * (1.0 - 0.1 * float(world.wetness) * (1.0 - snow) - 0.38 * snow)
	limit *= 1.0 - 0.4 * _fog() # no faster than one can see
	if cursor.road_class() == 2:
		limit = minf(limit, 14.0 * style + 3.0)
	var allowed := limit
	var scan := cursor.copy()
	var step := clampf(speed * 0.3, 6.0, 18.0)
	var prev := scan.tangent()
	var travelled := 0.0
	for i in 14:
		var before_key := scan.key
		if not scan.advance(step):
			break
		travelled += step
		var t := scan.tangent()
		var turn := prev.angle_to(t)
		prev = t
		var v_here := limit
		if turn > 0.002:
			v_here = minf(v_here, sqrt(a_lat * step / turn))
		if scan.key != before_key:
			v_here = minf(v_here, 11.0 * style + 2.0) # through a junction
		allowed = minf(allowed, sqrt(v_here * v_here + 2.0 * a_dec * maxf(travelled - step, 0.0)))
	if obstacle_ahead.is_valid():
		var o: Array = obstacle_ahead.call(v)
		if not o.is_empty():
			var gap: float = float(o[0]) - 6.0 - speed * 0.9
			var their: float = o[1]
			allowed = minf(allowed, maxf(0.0, their + gap * 0.5))
	if pass_shift != 0.0 or absf(_shift) > 0.1:
		allowed = minf(allowed, 4.0 if absf(_shift - pass_shift) > 0.8 else 9.0) # carefully round whatever it is
	return _pedals(v, allowed, steer, dt)


## The rear of anything long runs inside the front in a bend, by about its length squared over twice the radius.
## Half of that is taken up by keeping the front to the outside.
func _swing_wide(v: Vehicle, speed: float, dt: float) -> float:
	var base := float(v.spec["wheelbase"])
	var tail := v.trailer.reach() if v.trailer != null else 0.0
	if tail == 0.0 and base < 4.5:
		_wide = 0.0
		return 0.0
	# The sharpest bend from here to a trailer's length ahead: it has to be out there before the bend begins.
	var on := cursor.copy()
	var from := on.tangent()
	bend = 0.0
	for i in (3 if tail > 0.0 else 2):
		if not on.advance(9.0):
			break
		var to := on.tangent()
		var here := from.signed_angle_to(to, Vector3.UP) / 9.0 # to the left is positive
		if absf(here) > absf(bend) + 0.01 * i:
			bend = here
		from = to
	var spare := maxf(cursor.half_width() * 0.5 - float(v.spec["width"]) * 0.5, 0.0) + 0.7
	var want := clampf(bend * (base * base + tail * tail) * 0.25, -spare, spare)
	_wide = lerpf(_wide, want, 1.0 - exp(-speed * dt / (3.0 if absf(want) > absf(_wide) else 7.0)))
	return _wide


## Laps of a race circuit, briskly but well within what the car can do. Empty if the track is not near.
func _drive_circuit(v: Vehicle, pos: Vector3, fwd: Vector3, dt: float) -> Dictionary:
	var n := circuit.size()
	var p := Vector2(pos.x + world.origin_x, pos.z + world.origin_z)
	var best := INF
	var at := 0
	for k in (range(-10, 11) if _lap_at >= 0 else range(n)):
		var j := posmod(_lap_at + k, n) if _lap_at >= 0 else int(k)
		var d := circuit[j].distance_squared_to(p)
		if d < best:
			best = d
			at = j
	if best > 45.0 * 45.0:
		_lap_at = -1
		return {}
	if _lap_at < 0:
		_lap_way = 1 if (circuit[(at + 1) % n] - circuit[at]).dot(Vector2(fwd.x, fwd.z)) >= -0.5 else -1
	_lap_at = at
	var speed := maxf(v.speed, 0.0)
	var reach := clampf(speed * 0.6, 8.0, 32.0)
	var aim := circuit[posmod(at + _lap_way * int(ceil(reach / 3.0)), n)]
	var steer := _steer_to(v, Vector3(aim.x - world.origin_x, pos.y, aim.y - world.origin_z), speed)
	var snow := float(world.snow_cover)
	var grip := (1.0 - 0.3 * float(world.wetness) * (1.0 - snow) - 0.66 * snow) * float(v.spec.get("tyre_mu", 1.0))
	var allowed := 55.0 * (1.0 - 0.5 * _fog())
	var old := circuit[posmod(at + _lap_way * 3, n)] - circuit[at]
	for k in range(1, 24):
		var a := circuit[posmod(at + _lap_way * k * 3, n)]
		var now := circuit[posmod(at + _lap_way * (k + 1) * 3, n)] - a
		var turn := absf(old.angle_to(now))
		old = now
		if turn > 0.004:
			var most := 5.6 * grip * 9.0 / turn
			allowed = minf(allowed, sqrt(most + 2.0 * 3.6 * grip * maxf(k * 9.0 - 14.0, 0.0)))
	return _pedals(v, allowed, steer, dt)


func _fog() -> float:
	return clampf(float(world.atmosphere.fog), 0.0, 1.0) if world.atmosphere != null else 0.0


## Off an airfield or out of a quarry, by way of its gate.
func _leave(v: Vehicle, pos: Vector3, dt: float) -> Dictionary:
	var p := Vector2(pos.x + world.origin_x, pos.z + world.origin_z)
	var speed := maxf(v.speed, 0.0)
	var out := (way_out[1] - way_out[0]).normalized()
	if _way_at < 0:
		# Already in line with the gate and facing it? Then straight for it, otherwise come round by the middle.
		var fwd := -v.global_transform.basis.z
		var lined := absf((p - way_out[0]).dot(Vector2(-out.y, out.x))) < 6.0 and Vector2(fwd.x, fwd.z).dot(out) > 0.7
		_way_at = 1 if lined and (p - way_out[0]).dot(out) > 0.0 else 0
	if _way_at < way_out.size() - 1 and p.distance_to(way_out[_way_at]) < 11.0:
		_way_at += 1
	var aim := way_out[_way_at]
	var far := p.distance_to(aim)
	if _way_at > 0:
		# Keep to the line between the points, not just to its end.
		var from := way_out[_way_at - 1]
		var leg := aim - from
		var gone := clampf((p - from).dot(leg.normalized()) + clampf(speed * 0.8, 7.0, 14.0), 0.0, leg.length())
		aim = from + leg.normalized() * gone
	var target := Vector3(aim.x - world.origin_x, pos.y, aim.y - world.origin_z)
	var local := v.global_transform.affine_inverse() * target
	var steer := _steer_to(v, target, speed)
	if local.z > 0.0:
		steer = 1.0 if local.x > 2.0 else -1.0 # it is behind: turn right round
	return _pedals(v, clampf(far * 0.12, 5.0, 13.0) if absf(steer) < 0.4 else 4.5, steer, dt)


## How far to turn the wheel to pass through a point ahead.
func _steer_to(v: Vehicle, target: Vector3, speed: float) -> float:
	var spec := v.spec
	var local := v.global_transform.affine_inverse() * target
	var dist := maxf(Vector2(local.x, local.z).length(), 1.0)
	var alpha := atan2(local.x, -local.z)
	var steer_angle := atan(2.0 * float(spec["wheelbase"]) * sin(alpha) / dist)
	# Tyres need extra lock the harder the bend is taken; add what the car is not yet turning.
	if speed > 6.0:
		var wanted := 2.0 * speed * sin(alpha) / dist
		var turning := -v.angular_velocity.dot(v.global_transform.basis.y)
		steer_angle += clampf((wanted - turning) * float(spec["wheelbase"]) / speed * 0.9, -0.12, 0.12)
	return clampf(steer_angle / deg_to_rad(float(spec["max_steer_deg"])), -1.0, 1.0)


## The pedals for a wanted speed, and what to do when wedged.
func _pedals(v: Vehicle, allowed: float, steer: float, dt: float) -> Dictionary:
	var speed := maxf(v.speed, 0.0)
	var snow := float(world.snow_cover)
	target_speed = allowed
	var err := allowed - speed
	var throttle := 0.0
	var brake := 0.0
	if err > 0.0:
		throttle = clampf(err * 0.35 * sqrt(v.train_mass() / v.mass) + 0.12, 0.0, 1.0)
		# Feed the power in gently on a slippery road or while turning hard.
		throttle = minf(throttle, lerpf(1.0, 0.45, clampf(absf(steer) * 2.0, 0.0, 1.0)))
		throttle = minf(throttle, lerpf(1.0, 0.55, snow))
	elif err < -0.8:
		brake = clampf(-err * 0.18, 0.0, 0.9)

	# Wedged against a bank, a tree or another car: back out, swing the nose
	# towards the road, and try again.
	if _backing > 0.0:
		_backing -= dt
		return {"steer": -_back_steer, "throttle": 0.55, "brake": 0.0, "reverse": true}
	if v.speed < -0.8:
		return {"steer": steer, "throttle": 0.0, "brake": 0.7}
	if throttle > 0.2 and v.in_throttle > 0.2 and absf(v.speed) < 0.5: # really pushing, not just waiting
		_blocked += dt
		if _blocked > 2.5:
			_blocked = 0.0
			_backing = 2.4
			_back_steer = 0.85 * (1.0 if steer >= 0.0 else -1.0)
	else:
		_blocked = 0.0
	return {"steer": steer, "throttle": throttle, "brake": brake}
