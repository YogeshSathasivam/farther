extends RefCounted
## Somebody who drives well, for tests: goes along the route in the right lane, keeps to the limits and the lights,
## takes bends and stops gently, and does it all with the keys' own inputs, not with autodrive.

const EASY := 1.5 # m/s2 on the brakes
const BEND := 1.9 # m/s2 sideways

const YardDriver := preload("res://tests/yard_driver.gd")
const THINK := 0.1 # seconds between one decision and the next, with keys
const LATE := 0.12 # seconds between seeing and pressing

var session: DriveSession
var keys := false # with key presses alone: a key is down or up, and nothing in between
var presses := 0
var path := PackedVector2Array() # world points of the lane, 2 m apart
var pace := PackedFloat32Array() # m/s at each of them
var lights: Array[Dictionary] = [] # {at (index of the path), node, key}
var gate_at := -1 # the path ends in a yard
var at := 0
var said := ""

var _gate_line := Vector2.INF # the gate it is bound for
var _route: Array = []
var _step := -2
var _opened := false # the doors, at this stop
var _lost := false
var _knows := false
var _turning := -1 # while it turns round in the road: which part of that
var _pedal := 0.0
var _stuck := 0.0
var _aside := 0.0
var _speed := 0.0
var _pull := 0.0
var _start_shift := 0.0
var _limit := PackedFloat32Array()
var _now := {"throttle": 0.0, "brake": 0.0, "steer": 0.0} # the keys that are down
var _next: Array[Dictionary] = [] # decided, but the fingers are not there yet
var _clock := 0.0
var _think := 0.0
var in_yard: YardDriver
var gave_up := false # it could not get into the bay: the game's helper has to
var tries := 0
var _waited := 0.0
var _past := 0.0
var _jammed := 0.0
var _free_for := 0.0
var _free_steer := 0.0
var _pull_out := 0.0
var _pulled_from := Vector3.ZERO
var _after := 0.0
var _known := {} # junctions whose way is in the path
var _line_p := PackedVector2Array()
var _line_way := PackedFloat64Array()


func _init(s: DriveSession) -> void:
	session = s
	keys = Args.has("keys")


func let_go() -> void:
	Controls.script_input = {}


func step(dt: float) -> void:
	var duty := session.acts.duty
	var nav := session.acts.nav
	var v := session.vehicle
	var job := duty.job
	if job == null:
		_hold()
		return
	if job.at != _step:
		_step = job.at
		in_yard = null
		gave_up = false
		tries = 0
		_pull_out = 0.0
		_opened = false
		_route = []
		# With a trailer in the gate the last way is still driven to its end, see _dock.
		if v.trailer == null or gate_at < 0 or job.step().get("do", "") != "dock":
			path.clear()
	if nav.has_route and not nav.route.is_empty() and not is_same(nav.route, _route):
		_route = nav.route
		_build(job.step())
	_buttons(duty, job)
	if session.moving:
		_hold()
		return
	if job.step().get("do", "") in ["dock", "hitch"] and not gave_up:
		_dock(dt, duty, v)
		return
	if v.trailer != null and job.step().get("do", "") in ["via", "stop"] and _leave_yard(dt, duty, v):
		return
	if _turning >= 0 and path.size() >= 4:
		_turn_round(v)
		return
	if path.size() < 4 or not (job.step().get("do", "") in ["via", "stop"]):
		_hold()
		return
	# Against something: a few metres back with the wheel the other way, then on.
	var wants: bool = Controls.script_input.get("throttle", 0.0) > 0.15
	_jammed = _jammed + dt if wants and absf(v.speed) < 0.15 else 0.0
	if _jammed > 5.0 and _free_for <= 0.0:
		print("        by hand, stands against something: ", where())
		_free_for = 5.0
		_free_steer = -signf(float(Controls.script_input.get("steer", 0.0)))
	if _free_for > 0.0:
		_free_for -= dt
		_jammed = 0.0
		Controls.script_input = {"throttle": 0.0, "brake": 0.55 if v.speed > -1.6 else 0.0, "steer": _free_steer * 0.7, "handbrake": 0.0}
		return
	_drive(dt, v, job)


## Into a bay tail first, or back under a trailer.
func _dock(dt: float, duty: Duty, v: Vehicle) -> void:
	if in_yard == null and tries == 0 and v.trailer != null and gate_at >= 0 and path.size() > 8 and at < path.size() - 4:
		_drive(dt, v, duty.job) # the trailer still hangs in the gate: on to the end of the way first
		return
	if _pull_out > 0.0: # not well enough: out of the bay again, straight on, and back in
		_pull_out -= dt
		if v.global_position.distance_to(_pulled_from) < 13.0 and _pull_out > 0.0:
			in_yard._drive(dt, v, 1.6, 0.0)
			return
		_pull_out = 0.0
		in_yard = null
	if in_yard == null:
		_hold()
		if duty.docking.is_empty() or absf(v.speed) > 0.1:
			return
		var began := Time.get_ticks_msec()
		var p := duty.where()
		in_yard = YardDriver.new(session)
		_after = 0.0
		tries += 1
		var found := in_yard.plan(duty.docking["goal"], duty.link.yard_at(p.x, p.y, 6.0), duty.waiting_trailer as Trailer if v.trailer == null else null)
		print("        by hand into the bay: %s (%d ms)" % [in_yard.said, Time.get_ticks_msec() - began])
		if not found:
			gave_up = true
		return
	if in_yard.step(dt):
		_after += dt
		if _after > 2.5: # it stands, but not well enough
			print("        by hand: not quite in place, %s" % duty.docking.get("c", {}))
			gave_up = tries >= 4
			if not gave_up and v.trailer == null and float((duty.docking.get("c", {}) as Dictionary).get("off", 99.0)) < 3.0:
				_pull_out = 14.0
				_pulled_from = v.global_position
			else:
				in_yard = null


var _leaving := -1 # the step for which the way to the gate was looked for


## With a trailer out of a yard: to the gate first, then swinging wide round its post, as the career shows autodrive.
func _leave_yard(dt: float, duty: Duty, v: Vehicle) -> bool:
	var p := duty.where()
	var yard := duty.link.yard_at(p.x, p.y)
	if not yard.is_empty() and _leaving != _step:
		_leaving = _step
		var g := WorldLink.gate(yard)
		var out := (g[2] - g[1]).normalized()
		if (g[1] - p).dot(out) > 24.0:
			in_yard = YardDriver.new(session)
			# As if the trailer had to stand in line with the gate, well inside it.
			var half := float(v.trailer.spec["length"]) * 0.5
			var mid := g[1] - out * (half + float(v.spec["length"]) * 0.7) - Vector2(-out.y, out.x) * 1.0
			var there := Transform3D(Basis.looking_at(Vector3(out.x, 0.0, out.y), Vector3.UP), Vector3(mid.x - session.world.origin_x, v.global_position.y, mid.y - session.world.origin_z))
			var found := in_yard.plan(there, yard, null, true)
			print("        by hand to the gate: ", in_yard.said)
			if not found:
				in_yard = null
	if in_yard != null:
		if not in_yard.step(dt):
			return true
		in_yard = null
	var way := duty.link.way_out(p.x, p.y, v)
	if way.is_empty():
		return false
	var target := v.global_transform.affine_inverse() * Vector3(way[1].x - session.world.origin_x, v.global_position.y, way[1].y - session.world.origin_z)
	var bend := atan(2.0 * float(v.spec["wheelbase"]) * sin(atan2(target.x, -target.z)) / maxf(Vector2(target.x, target.z).length(), 1.0))
	Controls.script_input = {"throttle": clampf((2.4 - v.speed) * 0.5, 0.0, 0.5), "brake": clampf((v.speed - 3.0) * 0.4, 0.0, 0.6), "steer": clampf(bend / deg_to_rad(float(v.spec["max_steer_deg"])) / maxf(session.driver._useful_lock(absf(v.speed)), 0.02), -1.0, 1.0), "handbrake": 0.0}
	return true


## Nothing that drives is near ahead, and what is parked there leaves room to go by.
func _only_parked(v: Vehicle) -> bool:
	for o: TrafficCar in (session.world as World).traffic.cars:
		var rel := v.to_local(o.global_position)
		if rel.z > 0.0 or rel.z < -(float(v.spec["length"]) + o.length) * 0.5 - 8.0:
			continue
		if o.state == TrafficCar.State.DRIVING and absf(rel.x) < 8.0:
			return false
		if absf(rel.x) < float(v.spec["width"]) * 0.5 + o.half_w + 0.35:
			return false
	return true


## Where it is on its way, for the log.
func where() -> String:
	if _turning >= 0:
		return "turning round, part %d, %s" % [_turning, Controls.script_input]
	if in_yard != null:
		return "in a yard, " + in_yard.where()
	if path.is_empty():
		return "no way"
	var way := PackedStringArray()
	for i in range(maxi(at - 24, 0), mini(at + 16, path.size()), 3):
		way.append("%.0f,%.0f" % [path[i].x, path[i].y])
	var next := lights.filter(func(l: Dictionary) -> bool: return absi(int(l["at"]) - at) < 40).map(func(l: Dictionary) -> String: return "%s from %s in %d points, lamp %d" % [l["node"], l["key"], int(l["at"]) - at, session.acts.duty.link.light(l["node"], l["key"])])
	return "by hand at %.0f, %.0f, point %d of %d, the way: %s; junctions %s" % [session.vehicle.global_position.x + session.world.origin_x, session.vehicle.global_position.z + session.world.origin_z, at, path.size(), " ".join(way), next]


func _hold() -> void:
	_pedal = 0.0
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0, "handbrake": 1.0}


func _buttons(duty: Duty, job: Job) -> void:
	if job.step().get("do", "") != "call" or absf(duty.vehicle.speed) > 0.3:
		return
	if job.use_label() == "Open the doors" and not _opened:
		_opened = true
		duty.use()
	elif job.use_label() == "Close the doors" and job.line == "Close the doors":
		duty.use()


func _drive(dt: float, v: Vehicle, job: Job) -> void:
	var world := session.world
	var me := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
	var best := INF
	for i in range(maxi(at - 4, 0), mini(at + 15, path.size())):
		var d := path[i].distance_squared_to(me)
		if d < best:
			best = d
			at = i
	if best > 225.0: # put somewhere else: look along the whole way
		for i in path.size():
			var d := path[i].distance_squared_to(me)
			if d < best:
				best = d
				at = i
	var beside := absf((me - path[at]).dot(_right(at)))
	if beside > 2.5 and not _lost:
		_lost = true
		var way := PackedStringArray()
		for i in range(maxi(at - 24, 0), mini(at + 16, path.size()), 3):
			way.append("%.0f,%.0f" % [path[i].x, path[i].y])
		print("        by hand: %.1f m beside the way at %.0f, %.0f, %d km/h, point %d of %d, the way: %s" % [beside, me.x, me.y, int(v.speed_kmh()), at, path.size(), " ".join(way)])
	elif beside < 2.0:
		_lost = false
	var want := pace[at]
	for i in range(at, mini(at + 6, path.size())):
		want = minf(want, pace[i])
	# Others on the road: the same eyes as autodrive has, but driven by hand.
	var auto := session.driver.autodrive
	var aside := 0.0
	if session.acts.nav.cursor.valid():
		auto.cursor = session.acts.nav.cursor.copy()
		auto.cursor.plan = session.acts.nav._plan_for_autodrive
		auto._know(v)
		auto._plans.tick(dt)
		_look_at_junction(auto)
	if auto.obstacle_ahead.is_valid() and session.acts.nav.cursor.valid():
		var o: Array = auto.obstacle_ahead.call(v)
		var heed := 0.0 if o.is_empty() else maxf(0.0, float(o[1]) + (float(o[0]) - 6.0 - v.speed * 0.9) * 0.5)
		# Only a car parked at the kerb, with room beside it: slowly past, as anybody would.
		_waited = _waited + dt if not o.is_empty() and heed < 0.3 and absf(v.speed) < 0.3 and _only_parked(v) else (_waited if _past > 0.0 else 0.0)
		if _waited > 3.0:
			_waited = 0.0
			_past = 12.0
		_past -= dt
		if _past > 0.0 and _only_parked(v):
			want = minf(want, 1.8)
		elif not o.is_empty():
			want = minf(want, heed)
		aside = auto.pass_shift
	_aside = move_toward(_aside, aside, dt * 1.6)
	if aside != 0.0 or absf(_aside) > 0.1:
		want = minf(want, 4.0 if absf(_aside - aside) > 0.8 else 9.0)
	var half := float(v.spec["length"]) * 0.5
	var hold := INF # metres to where it has to stand
	for l: Dictionary in lights:
		var room := (int(l["at"]) - at) * 2.0 - half - 3.5
		if room < -6.0 or room > 90.0:
			continue
		var lamp := session.acts.duty.link.light(l["node"], l["key"])
		if lamp == 0 or (lamp == 1 and room > v.speed * v.speed / 4.5):
			want = minf(want, sqrt(2.0 * EASY * maxf(room, 0.0)))
			hold = minf(hold, room)
	# A level crossing that is shut, or about to be.
	if session.acts.nav.cursor.valid():
		var line: float = auto._to_rails(v, v.speed, [])
		if line < 200.0:
			want = minf(want, sqrt(2.0 * EASY * maxf(line - 0.5, 0.0)))
			hold = minf(hold, line)
	# The place at the kerb, once it is known; before that, the end of the way.
	var stop := path.size() - 1
	var shift := 0.0
	var kerb: Dictionary = job._kerb
	if not kerb.is_empty() and gate_at < 0:
		var k: Vector2 = kerb["world"]
		var near := INF
		for i in range(maxi(at - 10, 0), path.size()):
			var d := path[i].distance_squared_to(k)
			if d < near:
				near = d
				stop = i
		shift = (k - path[stop]).dot(_right(stop))
		if not _knows:
			_knows = true
			print("        by hand: sees the place, %d points ahead, %.1f m beside the lane, %d km/h" % [stop - at, shift, int(v.speed_kmh())])
	else:
		_knows = false
	var left := (path[stop] - me).dot(_way(stop)) if stop - at < 6 else (stop - at) * 2.0
	want = minf(want, sqrt(2.0 * (EASY - 0.3) * maxf(left - 0.3, 0.0)))
	# The wheel: at a point some way along the lane, moved over to the kerb at both ends.
	var reach := clampf(v.speed * 0.55 + 3.5, 4.5, 24.0) + maxf(float(v.spec["wheelbase"]) - 3.0, 0.0) * 0.7
	var aim := mini(at + int(ceil(reach / 2.0)), path.size() - 1)
	var over := shift * smoothstep(42.0, 14.0, (stop - aim) * 2.0) if gate_at < 0 else 0.0
	over += _start_shift * (1.0 - smoothstep(0.0, 16.0, aim * 2.0))
	over += _aside
	var spot := path[aim] + _right(aim) * over + _way(aim) * maxf(reach - (aim - at) * 2.0, 0.0)
	var target := v.global_transform.affine_inverse() * Vector3(spot.x - world.origin_x, v.global_position.y, spot.y - world.origin_z)
	if target.z > 0.5 and at < 20 and absf(v.speed) < 4.0:
		_turning = 0 # it is behind: turn round first
		return
	var bend := atan(2.0 * float(v.spec["wheelbase"]) * sin(atan2(target.x, -target.z)) / maxf(Vector2(target.x, target.z).length(), 1.0))
	var steer := clampf(bend / deg_to_rad(float(v.spec["max_steer_deg"])) / maxf(session.driver._useful_lock(absf(v.speed)), 0.02), -1.0, 1.0)
	# The pedals: towards the pull that is wanted, never all at once.
	_pull = lerpf(_pull, (v.speed - _speed) / dt, clampf(dt / 0.12, 0.0, 1.0))
	_speed = v.speed
	if want < 0.35 and absf(v.speed) < 0.5:
		_hold()
		return
	var pull := clampf((want - v.speed) * 0.9, -2.1, 1.4)
	hold = minf(hold, left)
	if keys:
		_with_keys(dt, v, me, want, hold, stop, shift)
		return
	if v.speed > 1.0 and hold < 90.0:
		# What it takes to stand still at the place, whatever the plan was.
		var need := v.speed * v.speed / (2.0 * maxf(hold, 0.5))
		if need > EASY - 0.4:
			pull = minf(pull, -minf(need, 2.8))
	_pedal = clampf(_pedal + (pull - _pull) * dt * (0.55 if pull > _pull else 0.9), -0.8, 1.0)
	if v.speed < 0.6 and want > 0.5:
		_pedal = maxf(_pedal, 0.2)
	Controls.script_input = {"throttle": maxf(_pedal, 0.0), "brake": maxf(-_pedal, 0.0), "steer": steer, "handbrake": 0.0}


## The way through the junction ahead for a vehicle of this size, as it is worked out for autodrive, in place of the
## simple curve that the path had there: a long one has to swing out, or its back goes over the corner.
func _look_at_junction(auto: Autodrive) -> void:
	var c := auto.cursor
	var node := c.junction_ahead()
	if _known.has(node) or not c.plan.has(node) or c.to_junction() > 140.0:
		return
	if gate_at >= 0 and not _route.is_empty() and c.key == _route[-1]["key"]:
		return # the gate comes before it
	var way := auto._next_way(c)
	if way == null:
		return
	_known[node] = true
	if way.awkward:
		return
	var behind := float(auto._body["rear"]) # the way is that of the rear axle, the path that of the middle
	var n := maxi(int(way.length / 2.0), 2)
	var fresh := PackedVector2Array()
	var quick := PackedFloat32Array()
	for i in n + 1:
		var s := way.length * i / n
		fresh.append(way.point(s) + way.direction(s) * behind + Vector2(way.ox, way.oz))
		quick.append(clampf(sqrt(BEND / maxf(absf(way.bend(s)), 0.0005)), 2.2, 30.0))
	for i in range(1, fresh.size()):
		if fresh[i].distance_to(fresh[i - 1]) > 5.0: # it turns on the spot there: no line for the middle of a vehicle
			print("        by hand: no use for the way through %s: %.0f m, bends up to 1/%.1f m, %.1f m behind" % [node, way.length, 1.0 / maxf(absf(way.bend(way.length * i / n)), 0.001), behind])
			return
	var over := 30 # points until it is back on the path that was there
	if gate_at >= 0 and _gate_line != Vector2.INF:
		# A gate soon after the corner: over to the way in at it while there is room, not when the way through is done.
		for i in range(1, fresh.size()):
			if fresh[i].distance_to(_gate_line) < 30.0:
				var on := path[_nearest(fresh[i], at, path.size())]
				if i * 2 > fresh.size() or fresh[i].distance_to(on) < 2.5:
					fresh = fresh.slice(0, i + 1)
					quick = quick.slice(0, i + 1)
					n = i
					over = 7
					break
	var a := _nearest(fresh[0], at, at + 130)
	var b := _nearest(fresh[n], a, a + n * 2 + 30)
	if a < at + 2 and at + 1 < path.size() and b > a:
		# It sets off, from a stop, where that way has begun already: over to it from where it stands.
		var k := 0
		for i in fresh.size():
			if fresh[i].distance_to(path[at]) < fresh[k].distance_to(path[at]):
				k = i
		if k + 4 < fresh.size():
			var aside := path[at] - fresh[k]
			fresh = fresh.slice(k + 1)
			quick = quick.slice(k + 1)
			for i in mini(fresh.size(), 9):
				fresh[i] += aside * (1.0 - smoothstep(0.0, 9.0, i + 1.0))
			n = fresh.size() - 1
			a = at + 1
	if a < at + 1 or b <= a or b >= path.size() - 1:
		print("        by hand: the way through %s does not fit: at %d, from %d (%.1f m off) to %d of %d" % [node, at, a, path[a].distance_to(fresh[0]), b, path.size()])
		return
	# Over to the lane it begins in, and back from the one it ends in.
	var off_a := (fresh[0] - path[a]).dot(_right(a))
	var off_b := (fresh[n] - path[b]).dot(_right(b))
	var moved := path.duplicate()
	for i in range(maxi(at, a - 30), a):
		moved[i] = path[i] + _right(i) * off_a * smoothstep(float(maxi(at, a - 30)), float(a), float(i))
	for i in range(b, mini(b + over, path.size())):
		moved[i] = path[i] + _right(i) * off_b * smoothstep(float(b + over), float(b), float(i))
	var top := minf(pace[a], pace[b]) if b < pace.size() else pace[a]
	for i in quick.size():
		quick[i] = minf(quick[i], maxf(top, 6.0))
	path = moved.slice(0, a) + fresh + moved.slice(b + 1)
	pace = pace.slice(0, a) + quick + pace.slice(b + 1)
	var more := fresh.size() - (b - a + 1)
	for i in range(mini(a + n, pace.size() - 2), at, -1):
		pace[i] = minf(pace[i], sqrt(pace[i + 1] * pace[i + 1] + 2.0 * EASY * 2.0))
	for l: Dictionary in lights:
		if int(l["at"]) > b:
			l["at"] = int(l["at"]) + more
		elif int(l["at"]) >= a - 3:
			l["at"] = _nearest(l["near"], maxi(a - 3, 0), a + n)
	if gate_at >= 0:
		gate_at = path.size() - 1


func _nearest(p: Vector2, from: int, to: int) -> int:
	var hit := from
	var best := INF
	for i in range(from, mini(to, path.size())):
		var d := path[i].distance_squared_to(p)
		if d < best:
			best = d
			hit = i
	return hit


## The same with keys: somebody who knows the car pictures where it goes with left, right or nothing, and taps the brake.
func _with_keys(dt: float, v: Vehicle, me: Vector2, want: float, hold: float, stop: int, shift: float) -> void:
	_clock += dt
	_think -= dt
	if _think <= 0.0:
		_think = THINK
		var k := {"at": _clock + LATE, "throttle": 0.0, "brake": 0.0, "steer": _key_for(v, me, stop, shift)}
		var need := v.speed * v.speed / (2.0 * maxf(hold - 0.3, 0.4)) if hold < 90.0 and v.speed > 0.4 else 0.0
		var slow := maxf(need if need > EASY - 0.5 else 0.0, clampf((v.speed - want) * 0.9, 0.0, 2.1) if v.speed > want + 0.5 else 0.0)
		if slow > 0.0:
			k["brake"] = 1.0 if -_pull < slow else 0.0
		elif v.speed < want - 0.5 and need < EASY - 0.6:
			k["throttle"] = 1.0
		_next.append(k)
	while not _next.is_empty() and float(_next[0]["at"]) <= _clock:
		var k: Dictionary = _next.pop_front()
		if k["steer"] != _now["steer"] and k["steer"] != 0.0:
			presses += 1
		_now = k
	# Held down at a standstill, the brake is reverse.
	Controls.script_input = {"throttle": _now["throttle"], "brake": _now["brake"] if v.speed > 0.35 else 0.0, "steer": _now["steer"], "handbrake": 0.0}


func _key_for(v: Vehicle, me: Vector2, stop: int, shift: float) -> float:
	_line_p.clear()
	_line_way.clear()
	for i in range(maxi(at - 2, 0), mini(at + 24, path.size())):
		var over := shift * smoothstep(42.0, 14.0, (stop - i) * 2.0) if gate_at < 0 else 0.0
		over += _start_shift * (1.0 - smoothstep(0.0, 16.0, i * 2.0))
		_line_p.append(path[i] + _right(i) * over)
	for i in _line_p.size():
		var w := _line_p[mini(i + 1, _line_p.size() - 1)] - _line_p[maxi(i - 1, 0)]
		_line_way.append(atan2(w.x, -w.y))
	var least := INF
	var best := 0.0
	var held := float(_now["steer"])
	for first: float in [-1.0, 0.0, 1.0]:
		for then: float in [-1.0, 0.0, 1.0]:
			var cost := _picture(v, me, held, first, then) + (0.005 if first != held else 0.0) + (0.0025 if first != then else 0.0) + 0.004 * (absf(first) + absf(then))
			if cost < least:
				least = cost
				best = first
	return best


## How far off the line the next second would be, as in keys_test.
func _picture(v: Vehicle, here: Vector2, held: float, first: float, then: float) -> float:
	const STEP := 0.08
	const STEPS := 14
	var d := session.driver
	var speed := maxf(v.speed, 0.5)
	var spec := v.spec
	var b := v.global_transform.basis
	var heading := -atan2(b.z.x, b.z.z)
	var yaw := -v.angular_velocity.dot(b.y)
	var wheel := v.in_steer
	var lock := d._useful_lock(speed)
	var rate := 0.8 * lerpf(PlayerDriver._along(PlayerDriver.wind[0], speed), PlayerDriver._along(PlayerDriver.wind[1], speed), float(spec.get("steer_feel", 0.35))) / (float(spec["lock_to_lock_deg"]) * 0.5)
	var most := 0.9 * 9.81 * float(spec.get("tyre_mu", 1.0)) / speed
	var max_steer := deg_to_rad(float(spec["max_steer_deg"]))
	var follow := STEP / ((0.15 if float(spec["mass"]) > 5000.0 else 0.10) + speed * 0.003)
	var tap := PlayerDriver._along(PlayerDriver.TAP, speed)
	var grow := PlayerDriver.grow_time(spec, speed)
	var down := d._held
	var way := d._held_way
	var i := 0
	var cost := 0.0
	for n in STEPS:
		var time := n * STEP
		var key := held if time < LATE else (first if time < LATE + 0.24 else then)
		if signf(key) != way:
			way = signf(key)
			down = 0.0
		down += STEP
		wheel += clampf(key * lock * lerpf(tap, 1.0, smoothstep(0.0, grow, down)) - wheel, -rate * STEP, rate * STEP)
		var turn := speed * tan(wheel * max_steer) / float(spec["wheelbase"]) / (1.0 + speed * speed * 0.0006)
		yaw += (clampf(turn, -most, most) - yaw) * follow
		heading += yaw * STEP
		here += Vector2(sin(heading), -cos(heading)) * speed * STEP
		if n < 2:
			continue
		while i < _line_p.size() - 1 and here.distance_squared_to(_line_p[i + 1]) < here.distance_squared_to(_line_p[i]):
			i += 1
		var off := (here - _line_p[i]).dot(Vector2(cos(_line_way[i]), sin(_line_way[i])))
		var askew := angle_difference(_line_way[i], heading) * 2.5
		cost += off * off + askew * askew
	return cost / STEPS


## The way leads back where it came from: forwards to the left, back to the right, and off.
func _turn_round(v: Vehicle) -> void:
	var fwd := Vector2(-v.global_transform.basis.z.x, -v.global_transform.basis.z.z).normalized()
	var near := 0
	var best := INF
	var me := Vector2(v.global_position.x + session.world.origin_x, v.global_position.z + session.world.origin_z)
	for i in mini(path.size(), 30):
		if path[i].distance_squared_to(me) < best:
			best = path[i].distance_squared_to(me)
			near = i
	at = near
	var facing := fwd.dot(_way(near)) # -1 at first, 1 when it is round
	var side := (me - path[near]).dot(_right(near)) # to the right of the new lane
	_pedal = 0.0
	# On a slope a gentle foot is not enough: press more the longer it does not move.
	_stuck = _stuck + 1.0 / Engine.physics_ticks_per_second if absf(v.speed) < 0.25 else 0.0
	var more := clampf((_stuck - 1.0) * 0.25, 0.0, 0.6)
	match _turning:
		0:
			Controls.script_input = {"throttle": (1.0 if keys else 0.22 + more) if v.speed < 2.2 else 0.0, "brake": 0.0, "steer": -1.0, "handbrake": 0.0}
			if facing > -0.25 or side > 1.0:
				_turning = 1
		1:
			# Holding the brake at a standstill is reverse, as with the keys.
			var back := v.speed < -0.3
			Controls.script_input = {"throttle": 0.0, "brake": (1.0 if keys else 0.35 + more) if v.speed > -1.8 else 0.0, "steer": 1.0 if back or v.speed < 0.8 else 0.0, "handbrake": 0.0}
			if facing > 0.75 or side < -3.6 and back:
				_turning = 2
		2:
			Controls.script_input = {"throttle": 1.0 if keys else 0.35 + more, "brake": 0.0, "steer": -1.0 if v.speed > 0.0 else 0.0, "handbrake": 0.0}
			if v.speed > 0.8:
				_start_shift = clampf(side, -6.0, 6.0)
				_turning = -1 if facing > 0.3 else 0


func _way(i: int) -> Vector2:
	var a := path[maxi(i - 1, 0)]
	var b := path[mini(i + 1, path.size() - 1)]
	return (b - a).normalized()


func _right(i: int) -> Vector2:
	var w := _way(i)
	return Vector2(-w.y, w.x)


# --- The way, worked out from the route ---

func _build(s: Dictionary) -> void:
	var spot: Dictionary = s.get("spot", {})
	var world := session.world
	var gen: WorldGen = world.gen
	var v := session.vehicle
	var link := session.acts.duty.link
	var me := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
	var pts := PackedVector2Array()
	_limit = PackedFloat32Array()
	lights.clear()
	gate_at = -1
	_gate_line = Vector2.INF
	var yard := link.yard_at(me.x, me.y)
	if not yard.is_empty():
		# Straight out of the bay first, then to the gate.
		var nose := Vector2(-v.global_transform.basis.z.x, -v.global_transform.basis.z.z).normalized()
		var g := link.gate(yard)
		var long := float(v.spec["length"])
		var out := (g[2] - g[1]).normalized()
		_put(pts, me, 3.0)
		var clear := me + nose * (long * 0.5 + 4.0)
		var inside := g[1] - out * (17.0 if float(yard["d"]) > 61.0 else 9.0)
		if (g[1] - me).dot(out) > long:
			_line(pts, clear, 3.0)
			_line(pts, inside, 3.0)
		_line(pts, g[1], 3.0)
		_line(pts, g[2], 3.5)
		_round(pts, 7.0)
	var last_road := 0
	for i in _route.size():
		var leg: Dictionary = _route[i]
		var k: Vector3i = leg["key"]
		var d: Dictionary = gen.get_road(k.x, k.y, k.z)
		var lane := _lane(d, leg["forward"], v)
		var p: PackedVector2Array = lane["points"]
		var lim: PackedFloat32Array = lane["pace"]
		var first := 0
		if i == 0:
			var near := INF
			for j in p.size():
				var far := p[j].distance_squared_to(me)
				if far < near:
					near = far
					first = j
			if yard.is_empty():
				first += 1
			else:
				# Out of the gate the lane is met far enough on to get round the corner, not beside the bay it stood in.
				var from := WorldLink.gate(yard)[2]
				first = 0
				while first < p.size() - 2 and (p[first] - from).dot(p[first + 1] - p[first]) < 9.0 * p[first].distance_to(p[first + 1]):
					first += 1
			first = maxi(mini(first, p.size() - 2), 0) # two at least, to know which way it comes to the junction
		else:
			_join(pts, gen.get_node(_route[i - 1]["to"].x, _route[i - 1]["to"].y, _route[i - 1]["to"].z), p[0], p[mini(1, p.size() - 1)] - p[0])
		if i == 0 and not yard.is_empty():
			_join(pts, {}, p[first], p[mini(first + 1, p.size() - 1)] - p[maxi(first - 1, 0)])
			_slow(pts, 4.0)
		last_road = pts.size() # not the junction before it, which may be nearer to a house on the corner
		for j in range(first, p.size()):
			_put(pts, p[j], lim[j])
		if i < _route.size() - 1:
			lights.append({"near": pts[pts.size() - 1], "node": leg["to"], "key": k})
	# Up to the place itself, and in at the gate of a yard.
	if not spot.is_empty():
		var goal := Vector2(float(spot["x"]), float(spot["z"]))
		var end := pts.size() - 1
		var near := INF
		for j in range(mini(last_road, pts.size() - 1), pts.size()):
			var far := pts[j].distance_squared_to(goal)
			if far < near:
				near = far
				end = j
		if s.get("yard", false) and WorldLink.GATED.has(spot.get("kind", "")):
			var f: Dictionary = {}
			for g: Dictionary in link.places.facilities_near(goal.x, goal.y, 130.0, WorldLink.GATED.keys()):
				if WorldLink.gate(g)[1].distance_to(goal) < 3.0:
					f = g
			while end > 2 and pts[end].distance_to(goal) < 17.0:
				end -= 1
			pts.resize(end + 1)
			_limit.resize(end + 1)
			if not f.is_empty():
				var g := WorldLink.gate(f)
				# Along the lane until level with the gate, then round into it.
				var out := (g[2] - g[1]).normalized()
				var last := pts.size() - 1
				var way := (pts[last] - pts[maxi(last - 3, 0)]).normalized()
				var t := (g[1] - pts[last]).cross(out) / way.cross(out) if absf(way.cross(out)) > 0.3 else 0.0
				if v.trailer != null:
					# It cuts the corner, so it swings out first.
					var turn := link.way_in(f, way)
					while last > 2 and (pts[last] - turn[0]).dot((turn[1] - turn[0]).normalized()) > -3.0:
						last -= 1
					pts.resize(last + 1)
					_limit.resize(last + 1)
					for p in turn:
						_put(pts, p, 3.0)
				else:
					_line(pts, pts[last] + way * maxf(t, 0.0), 5.0)
					_line(pts, g[0] - out * 3.0, 3.0)
					_round(pts, 9.0, last)
				_slow(pts, 3.5)
				gate_at = pts.size() - 1
				_gate_line = g[1]
		else:
			var more := 0.0
			while end < pts.size() - 1 and more < 45.0:
				end += 1
				more += pts[end].distance_to(pts[end - 1])
			pts.resize(end + 1)
			_limit.resize(end + 1)
	_even(pts)
	_known.clear()
	at = 0
	var best := INF
	for i in mini(path.size(), 60):
		var far := path[i].distance_squared_to(me)
		if far < best:
			best = far
			at = i
	_start_shift = clampf((me - path[at]).dot(_right(at)), -6.0, 6.0) if yard.is_empty() else 0.0
	_pedal = 0.0
	var fwd := Vector2(-v.global_transform.basis.z.x, -v.global_transform.basis.z.z).normalized()
	_turning = 0 if yard.is_empty() and fwd.dot(_way(at)) < -0.4 else -1
	if Args.has("verbose"):
		print("        legs: ", _route.slice(0, 6).map(func(l: Dictionary) -> String: return "%s %s %d m" % [l["key"], "on" if l["forward"] else "back", int(l["length"])]))
		var job := session.acts.duty.job
		if job.at > 0 and job.steps[job.at - 1].has("spot") and not spot.is_empty():
			print("        measured for the offer: %.2f km" % link.road_km(job.steps[job.at - 1]["spot"], spot, job.profile))
		print("        by hand: a way of %d points from %.0f, %.0f, %s, it starts %.2f with the nose%s" % [path.size(), me.x, me.y, "out of " + String(yard["name"]) if not yard.is_empty() else "from the road", fwd.dot(_way(at)), ", turning round" if _turning == 0 else ""])


## Straight on to a point, a point every metre.
func _line(pts: PackedVector2Array, to: Vector2, fast: float) -> void:
	var from := pts[pts.size() - 1]
	var n := maxi(int(from.distance_to(to)), 1)
	for i in range(1, n + 1):
		_put(pts, from.lerp(to, float(i) / n), fast)


## Takes the corners off a line of points a metre apart, cut metres before and after each.
func _round(pts: PackedVector2Array, cut: float, from: int = 0) -> void:
	var old := pts.duplicate()
	var r := int(cut * 0.5)
	for again in 2:
		for i in range(maxi(from, 1), pts.size() - 1):
			var sum := Vector2.ZERO
			var reach := mini(r, mini(i - from, pts.size() - 1 - i))
			for k in range(-reach, reach + 1):
				sum += old[i + k]
			pts[i] = sum / (reach * 2 + 1)
		old = pts.duplicate()


## The last dozen points no faster than this.
func _slow(pts: PackedVector2Array, fast: float) -> void:
	for i in range(maxi(pts.size() - 12, 0), pts.size()):
		_limit[i] = minf(_limit[i], fast)


func _put(pts: PackedVector2Array, p: Vector2, fast: float) -> void:
	pts.append(p)
	_limit.append(fast)


## The lane of one road between its junctions: {points, pace}.
func _lane(d: Dictionary, forward: bool, v: Vehicle) -> Dictionary:
	var raw: PackedFloat64Array = d["points"]
	var n := raw.size() / 2
	var side := RoadCursor.side
	var lanes := int(d["lanes"])
	var off := float(d["half_width"]) * 0.46 if int(d["cls"]) == 2 else (float(d["lane_width"]) * (lanes * 0.5 - 0.5) if bool(d["one_way"]) else float(d["median"]) * 0.5 + float(d["lane_width"]) * (lanes - 0.5))
	var from := float(d["a_radius" if forward else "b_radius"]) + 1.0
	var to := float(d["length"]) - float(d["b_radius" if forward else "a_radius"]) - 1.0
	var points := PackedVector2Array()
	var quick := PackedFloat32Array()
	var gone := 0.0
	var heavy := 0.94 if float(v.spec["mass"]) < 3500.0 else 0.88
	for j in n:
		var q := j if forward else n - 1 - j
		var p := Vector2(raw[q * 2], raw[q * 2 + 1])
		var q0 := clampi(q - (1 if forward else -1), 0, n - 1)
		var q1 := clampi(q + (1 if forward else -1), 0, n - 1)
		var before := Vector2(raw[q0 * 2], raw[q0 * 2 + 1])
		var way := (Vector2(raw[q1 * 2], raw[q1 * 2 + 1]) - before).normalized()
		if j > 0:
			gone += p.distance_to(before)
		if gone < from or gone > to:
			continue
		var fast := RoadCursor.limit_at(d, q, gone if forward else float(d["length"]) - gone, float(d["length"])) # as the signs say
		points.append(p + Vector2(-way.y, way.x) * off * side)
		quick.append(fast * heavy / 3.6)
	if points.is_empty():
		var m := n / 2
		points.append(Vector2(raw[m * 2], raw[m * 2 + 1]))
		quick.append(5.0)
	return {"points": points, "pace": quick}


## Through a junction: round the island of a roundabout, otherwise in one curve.
func _join(pts: PackedVector2Array, node: Dictionary, to: Vector2, way: Vector2) -> void:
	if pts.size() < 2:
		return
	var a := pts[pts.size() - 1]
	var into := (a - pts[pts.size() - 2]).normalized()
	way = way.normalized()
	var ring := float(node.get("ring", 0.0))
	if int(node.get("control", 0)) == 3 and ring > 0.0:
		var c := Vector2(float(node["x"]), float(node["z"]))
		# Straight on until the lane meets the ring, round it, and out where the next lane begins; no corner is cut by much.
		var meets := _on_ring(a, into, c, ring)
		var leaves := _on_ring(to, -way, c, ring)
		var from := (meets - c).angle()
		var turn := fposmod((from - (leaves - c).angle()) * RoadCursor.side, TAU)
		if turn < 0.12:
			turn += TAU
		var first := pts.size() - 1
		_line(pts, meets, 9.0)
		var n := maxi(int(turn * ring), 2)
		for i in range(1, n + 1):
			_put(pts, c + Vector2.from_angle(from - RoadCursor.side * turn * i / n) * ring, 7.0)
		_line(pts, to, 9.0)
		_round(pts, 7.0, first)
		return
	var far := a.distance_to(to)
	if far < 3.0:
		return
	var b := a + into * far * 0.5
	var cross := into.cross(way)
	if absf(cross) > 0.25:
		var t := (to - a).cross(way) / cross
		if t > 0.0 and t < far * 2.0:
			b = a + into * t
	var n := maxi(int(far / 1.5), 4)
	for i in range(1, n):
		var t := float(i) / n
		_put(pts, a.lerp(b, t).lerp(b.lerp(to, t), t), 9.0 if absf(cross) > 0.25 else 14.0)


## Where a line from a point comes to the ring of a roundabout.
static func _on_ring(p: Vector2, way: Vector2, c: Vector2, ring: float) -> Vector2:
	var rel := p - c
	var b := rel.dot(way)
	var q := b * b - rel.length_squared() + ring * ring
	return p + way * (-b - sqrt(q)) if q > 0.0 and -b - sqrt(q) > 0.0 else c + rel.normalized() * ring


## Points two metres apart, smoothed a little, and how fast each may be taken.
func _even(pts: PackedVector2Array) -> void:
	path = PackedVector2Array()
	pace = PackedFloat32Array()
	var marks := lights.duplicate()
	var rest := 0.0
	for i in range(1, pts.size()):
		var long := pts[i - 1].distance_to(pts[i])
		while rest < long:
			path.append(pts[i - 1].lerp(pts[i], rest / long))
			pace.append(minf(_limit[i - 1], _limit[i]))
			rest += 2.0
		rest -= long
	for again in 3:
		var old := path.duplicate()
		for i in range(1, path.size() - 1):
			if _gate_line.distance_squared_to(old[i]) > 900.0: # the way in at a gate leaves no room to cut its corner
				path[i] = (old[i - 1] + old[i] * 2.0 + old[i + 1]) * 0.25
	for i in range(2, path.size() - 2):
		var turn := absf((path[i] - path[i - 2]).angle_to(path[i + 2] - path[i]))
		if turn > 0.004:
			pace[i] = minf(pace[i], maxf(sqrt(BEND * 4.0 / turn), 2.2))
	for i in range(path.size() - 2, -1, -1):
		pace[i] = minf(pace[i], sqrt(pace[i + 1] * pace[i + 1] + 2.0 * EASY * 2.0))
	var from := 0
	for l: Dictionary in marks:
		var best := INF
		var hit := from
		for i in range(from, path.size()):
			var d := path[i].distance_squared_to(l["near"])
			if d < best:
				best = d
				hit = i
			elif d > best + 40000.0:
				break
		l["at"] = hit
		from = hit
