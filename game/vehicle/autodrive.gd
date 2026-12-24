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
var _reseat := 0.0
var _blocked := 0.0
var _backing := 0.0
var _back_steer := 0.0


func _init(w: World) -> void:
	world = w
	cursor.roads = w.roads


func drive(v: Vehicle, dt: float) -> Dictionary:
	var pos := v.global_position
	var fwd := -v.global_transform.basis.z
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
	var a_lat := 4.2 * grip * style
	var a_dec := 3.2 * grip

	# Steering: aim for a point ahead in the right-hand lane.
	_shift = move_toward(_shift, pass_shift, dt * 1.6)
	var lane := cursor.lane_offset() + _shift
	if hold_lateral:
		lane = clampf(lateral, -cursor.half_width() - 4.0, cursor.half_width() + 4.0)
	var ahead := cursor.copy()
	var reach := clampf(speed * 0.85, 7.0, 55.0)
	ahead.advance(reach)
	var target := ahead.lane_point(lane) if ahead.valid() else pos + fwd * reach
	var local := v.global_transform.affine_inverse() * target
	var dist := maxf(Vector2(local.x, local.z).length(), 1.0)
	var alpha := atan2(local.x, -local.z)
	var steer_angle := atan(2.0 * float(spec["wheelbase"]) * sin(alpha) / dist)
	var steer := clampf(steer_angle / deg_to_rad(float(spec["max_steer_deg"])), -1.0, 1.0)

	# Speed: the limit, eased for the bends and junctions coming up.
	# Slower in the wet, much slower on snow, as a careful driver would be.
	var limit := cursor.speed_limit() / 3.6 * lerpf(0.8, 1.05, style) * (1.0 - 0.1 * float(world.wetness) * (1.0 - snow) - 0.38 * snow)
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
	target_speed = allowed
	var err := allowed - speed
	var throttle := 0.0
	var brake := 0.0
	if err > 0.0:
		throttle = clampf(err * 0.35 + 0.12, 0.0, 1.0)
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
	if throttle > 0.2 and absf(v.speed) < 0.5:
		_blocked += dt
		if _blocked > 2.5:
			_blocked = 0.0
			_backing = 2.4
			_back_steer = 0.85 * (1.0 if steer >= 0.0 else -1.0)
	else:
		_blocked = 0.0
	return {"steer": steer, "throttle": throttle, "brake": brake}
