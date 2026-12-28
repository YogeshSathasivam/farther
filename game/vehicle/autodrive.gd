class_name Autodrive
extends RefCounted
## Drives a vehicle along the road: steers for a point ahead in its lane, takes every junction by a line worked
## out beforehand for its own size (see TurnWay), and slows for bends, turns, weather and whatever is in front.

const TRIES := 3 # so often it backs out of one place and tries again
const BEHIND := 4.0 # metres that it looks behind it when it backs out
const LONG := 75.0 # seconds of trying without getting on
const AWAY := 40.0 # metres from there that count as getting on: backing out goes some way too
const SNUG := 0.05 # metres to the kerb that a trailer needs at the least
const GENTLE := 3.0 # the most it is pushed sideways only to come back to its line, m/s2

const BESIDE := 3.0 # metres from its side: whoever is on the road there is passed slowly
const OVER_KERB := 0.2 # metres its nose may reach past its place while it pulls in
const PAST_PEOPLE := 3.9 # and this fast, m/s

var world: World
var cursor := RoadCursor.new()
var style := 0.85 # how much of the comfortable limit to use
var in_the_way: Callable # optional: (vehicle, gear) -> whether something stands where it goes next while it turns forward and back
var _patience := 0.0 # seconds it has waited for that
var _dares := 0.0 # seconds left in which it goes on all the same, as long as it touches nothing
var beside_turn := 0.0 # while it turns back, on which side somebody stands in its way: 1 right, -1 left. See Traffic
var _aside := 0.0 # and how far it keeps to the other side for that
var obstacle_ahead: Callable # optional: (vehicle) -> [distance, speed] of what is in front
var target_speed := 0.0
var pass_shift := 0.0 # sideways move asked for by the traffic, to go round something standing in the lane
var _shift := 0.0
var steer_only := false # lane keeping: the driver has the pedals, so it never goes round anything by itself
var hold_lateral := false # traffic alongside: stay where it is across the road for now
var lost_time := 0.0
var circuit := PackedVector2Array() # on a race circuit: the middle of the track, to lap instead of looking for a road
var halt: Dictionary = {} # where to come to a stand at the side of the road: {key, along, shift}, or {stay} to stand still. See Duty
var way_out := PackedVector2Array() # on an airfield or in a quarry: the way to the road
var _way_at := -1
var _left := PackedVector2Array() # the way out that it has come to the end of
var _yard: YardWay # out of a yard or off open ground, while it is on the way to the road
var _yard_at := 0
var _yard_wait := 0.0
var _yard_look := 0.0
var blind_to_people := false # for a test
var _people_look := 0.0
var _people_gap := INF # to whoever is on the road ahead
var _beside_gap := INF # to whoever is on the road there, but beside its way
var _for_people := 0.0 # seconds stood for them
var _yard_clear := INF
var _lap_at := -1
var _lap_way := 1
var _was_at := Vector2.INF # where it was a moment ago, in the world, to notice that it was put somewhere else
var _was_facing := Vector3.ZERO
var _moved := true # the road has to be found: a cursor that was never seated names a road of its own
var _reseat := 0.0
var _astray := 0.0 # seconds that it has faced the wrong way for its road, or been well off it
var _lateral := 0.0 # metres to the right of the middle of its road
var _blocked := 0.0
var _queued := false # at rest behind something that stands
var _backing := 0.0
var gives_up := false # it cannot get on: the driver has to take over
var _tail := BoxShape3D.new() # the end of the vehicle, to look behind it
var _balked := 0 # how often something stood behind it while it turned back
var _stuck_dir := Vector3.ZERO # and which way it faced there
var _tries := 0 # how often it has backed out of the same place
var _stuck_at := Vector2.INF # where it last got on, in the world
var _stuck_for := 0.0 # seconds spent there trying to
var _back_steer := 0.0
var _wide := 0.0 # metres a long vehicle is held to the outside of a bend, so its tail does not cut the corner
var bend := 0.0 # one over the radius of the sharpest bend just ahead, left is positive, for anything long
var turn: TurnWay # the way through a junction that it is on now
var _turn_s := 0.0 # and how far along it
var _plans: TurnPlans # ways through the junctions coming up
var _asked := {} # [key, forward] -> [pick, lane, question], so that a junction is not looked at again every tick
var _tight := {} # junction -> what room its ways leave a trailer, where one was too tight
var _who: Array = []
var _body: Dictionary = {}
const SOON := 170.0 # metres between a crossing and a turn after it, within which its lane is taken before the crossing
var _later: Array = [] # [road, forward, the way on, the lane for the turn after it], see _lane_for_later
var _lane_no := -1 # the lane it wants: 0 nearest the middle, -1 the outer one
var _lane_at := INF # where it is on the way there
var told := "" # for tests: what it is about
var _moves := PackedFloat64Array() # turning back in several goes: the steps from plan_shunt
var _move := 0 # and the one it is at
var _ease := 0.0 # how hard it has to slow down for what is coming, m/s2


func _init(w: World) -> void:
	world = w
	cursor.roads = w.roads
	_plans = TurnPlans.new(w.gen)


func drive(v: Vehicle, dt: float) -> Dictionary:
	if halt.has("stay"):
		return {"steer": 0.0, "throttle": 0.0, "brake": 0.5}
	var pos := v.global_position
	var fwd := -v.global_transform.basis.z
	_ease = 0.0
	if not circuit.is_empty():
		var c := _drive_circuit(v, pos, fwd, dt)
		if not c.is_empty():
			turn = null
			return c
	if way_out.is_empty():
		_left = way_out
	elif way_out != _left:
		turn = null
		_lane_at = INF
		if not _joins_road(v, pos, fwd):
			return _leave(v, pos, dt)
	_way_at = -1
	_reseat -= dt
	_know(v)
	if _yard != null:
		var out := _out_of_yard(v, dt)
		if not out.is_empty():
			return out
	var here := Vector2(pos.x + world.origin_x, pos.z + world.origin_z)
	if not is_inf(_was_at.x) and (here.distance_to(_was_at) > 5.0 + absf(v.speed) * dt * 3.0 or _was_facing.dot(fwd) < 0.8):
		fresh()
	_was_at = here
	_was_facing = fwd
	_plans.tick(dt)
	var speed := maxf(v.speed, 0.0)
	var rear := v.global_transform * Vector3(0.0, 0.0, float(_body["rear"])) # the middle of the rear axles
	var rx := rear.x + world.origin_x
	var rz := rear.z + world.origin_z
	if turn != null and not (turn.awkward and _turn_s > turn.lead - turn.mouth_in - 1.0):
		_follow_turn(v, rx, rz, fwd, dt)
	if turn == null:
		var road := cursor.key
		var middle := cursor.lane_offset() if cursor.valid() else 0.0
		var lateral := cursor.follow(pos) if cursor.valid() else INF
		if cursor.key != road and cursor.joined and cursor.valid() and _lane_at != INF:
			_lane_at += cursor.lane_offset() - middle # the same place, measured from the middle of the road that runs on
		# Facing the wrong way or standing beside the road for a while: look for it again.
		var off := cursor.valid() and (cursor.tangent().dot(fwd) < -0.3 or absf(lateral) > cursor.half_width() + 5.0)
		_astray = _astray + dt if off else 0.0
		if _moved or ((is_inf(lateral) or absf(lateral) > 30.0 or _astray > 3.5) and _reseat <= 0.0):
			_astray = 0.0
			_reseat = 0.5
			_moved = not cursor.seat(pos, fwd) # its road may not be loaded yet
			_lane_at = INF
			lateral = cursor.follow(pos) if cursor.valid() else INF
		if is_inf(lateral):
			lost_time += dt
			return {"steer": 0.0, "throttle": 0.0, "brake": 0.4}
		_lateral = lateral
	lost_time = 0.0
	cursor.turned_back = false

	# The junction ahead, and whether its turn begins here.
	var next := _next_way(cursor) if turn == null else null
	var to_turn := INF
	if next != null:
		to_turn = cursor.to_junction() + float(_body["rear"]) - next.lead
		if to_turn <= 0.0:
			turn = next
			_turn_s = turn.seek(rx, rz, -to_turn)
			_moves.clear()
			_aside = 0.0
			to_turn = INF
			next = null

	if turn != null and turn.awkward and _turn_s > turn.lead - turn.mouth_in - 1.0:
		var gear := _moves[_move * 6 + 4] if _move * 6 + 4 < _moves.size() else 1.0
		_dares = maxf(_dares - dt, 0.0)
		if in_the_way.is_valid() and not steer_only and in_the_way.call(v, gear, _dares > 0.0):
			_patience += dt
			if _patience > 8.0 and gear < 0.0 and _facing(_moves.size() / 6 - 1).dot(Vector2(fwd.x, fwd.z).normalized()) > 0.92 and not in_the_way.call(v, 1.0):
				_out_of_turn(v) # nearly straight, and free ahead: it need not go back once more
				return {"steer": 0.0, "throttle": 0.0, "brake": 0.4}
			if _patience > 25.0: # nobody makes room: past it by a hand's breadth, if that will do
				_patience = 10.0
				_dares = 8.0
				_aside = -0.45 * beside_turn
			_blocked = 0.0
			return {"steer": 0.0, "throttle": 0.0, "brake": 0.6, "reverse": v.speed < 0.0}
		_patience = maxf(_patience - dt * 0.5, 0.0)
		return _turn_back(v, rear, fwd)

	if steer_only:
		pass_shift = 0.0
		hold_lateral = false
	_shift = move_toward(_shift, pass_shift, dt * 1.6)
	_at = pos
	var to_halt := _to_halt()
	# Pull in, and pull out again once there is nothing to stop for.
	var pull_in := to_halt < 55.0 and to_halt > -6.0 and (turn == null or not turn.inside(_turn_s))
	_kerb = move_toward(_kerb, 1.0 if pull_in else 0.0, dt * maxf(speed, 1.0) / (clampf(to_halt * 0.45, 7.0, 22.0) if pull_in else 22.0))
	_halt_shift = float(halt.get("shift", _halt_shift))
	var steer := 0.0
	if turn != null:
		steer = _steer_turn(v, rx, rz, fwd, speed)
		_wide = 0.0
		bend = 0.0
	else:
		var lane := _choose_lane(next, to_turn, speed, dt) + _shift
		lane = lerpf(lane, _halt_shift, smoothstep(0.0, 1.0, _kerb))
		if hold_lateral:
			lane = clampf(_lateral, -cursor.half_width() - 4.0, cursor.half_width() + 4.0)
		var wide := _swing_wide(v, speed, dt) * (1.0 - _kerb) * smoothstep(0.0, 20.0, to_turn)
		if v.trailer == null: # and no further than the kerb; a trailer needs what there is
			var most := maxf(cursor.half_width() - float(_body["width"]) * 0.5 - 0.5, absf(lane))
			wide = clampf(lane + wide, -most, most) - lane
		lane += wide
		var reach := clampf(speed * 0.72, 7.0, 46.0)
		if absf(_lateral - lane) > 6.0:
			reach = maxf(reach, absf(_lateral - lane) * 1.2) # come back to the road at an angle, not square to it
		# Across to its lane gently: at speed a small angle to the road is plenty.
		var across := maxf(GENTLE * reach * reach / (2.0 * maxf(speed * speed, 1.0)), 0.5)
		lane = clampf(lane, _lateral - across, _lateral + across)
		var target := pos + fwd * reach
		var room := cursor.to_junction()
		var ahead := cursor.copy()
		if next != null and reach > to_turn:
			# Straight on along the line's first metres, never a point close by: that would pull it across sharply.
			var way := next.direction(0.0)
			var along := Vector3(way.x, 0.0, way.y)
			target = next.scene_point(0.0, world.origin_x, world.origin_z) + along * (reach - to_turn)
			target.y = pos.y
			var side := Vector3(-way.y, 0.0, way.x)
			var aside := (target - pos).dot(side)
			target += side * (clampf(aside, -across, across) - aside)
		elif next == null or reach < room:
			ahead.advance(reach)
			if ahead.valid():
				target = ahead.lane_point(lane + (ahead.lane_offset() - cursor.lane_offset() if ahead.key != cursor.key and ahead.joined else 0.0))
		steer = _steer_to(v, target, speed)
		if cursor.valid() and absf(_lateral) < cursor.half_width() + 3.0:
			var on := cursor.tangent()
			var askew := Vector2(on.x, on.z).angle_to(Vector2(fwd.x, fwd.z))
			steer = _nose_in(v, _lateral - float(_body["rear"]) * sin(askew), askew, -bend, speed, steer)
		if (target - pos).dot(fwd) < 0.0:
			steer = 1.0 if (target - pos).cross(fwd).y < 0.0 else -1.0 # it is behind: turn right round

	var allowed := _speed_ahead(v, speed)
	if to_halt < 400.0 and to_halt > -6.0:
		allowed = minf(allowed, sqrt(2.0 * 1.5 * maxf(to_halt - 0.4, 0.0)))
		if to_halt < 0.5 or (to_halt < 3.0 and speed < 0.4):
			_blocked = 0.0
			return {"steer": steer, "throttle": 0.0, "brake": 0.55 if speed > 0.3 else 0.4}
	if turn == null and absf(_lateral) > cursor.half_width() + 3.0:
		allowed = minf(allowed, 5.0) # off the road: calmly back to it
	var o: Array = obstacle_ahead.call(v) if obstacle_ahead.is_valid() and not steer_only else []
	if world.rails != null and not steer_only:
		var to_rails := _to_rails(v, speed, o)
		if to_rails < 1.4 and speed < 0.4:
			_blocked = 0.0
			return {"steer": steer, "throttle": 0.0, "brake": 0.4}
		if to_rails < 1.0e5:
			allowed = minf(allowed, sqrt(2.0 * 2.0 * _grip(v) * maxf(to_rails - 1.0, 0.0)))
	if not steer_only:
		if not o.is_empty():
			var gap: float = float(o[0]) - 6.0 - speed * 0.9
			var their: float = o[1]
			allowed = minf(allowed, maxf(0.0, their + gap * 0.5))
			# Behind something that stands: come to rest and stay, not creep up for ever slower. On when it moves on.
			_queued = their < 0.3 and gap < (1.8 if _queued else 1.0) and speed < 0.9
			if _queued:
				_blocked = 0.0
				target_speed = 0.0
				return {"steer": steer, "throttle": 0.0, "brake": 0.45}
		else:
			_queued = false
	if not steer_only:
		allowed = minf(allowed, _speed_for_people(v, speed, fwd, dt))
		if allowed < 0.3 and _for_people > 0.0:
			_blocked = 0.0
			target_speed = 0.0
			return {"steer": steer, "throttle": 0.0, "brake": clampf(0.45 + speed * 0.05, 0.45, 1.0)}
	if pass_shift != 0.0 or absf(_shift) > 0.1:
		allowed = minf(allowed, 4.0 if absf(_shift - pass_shift) > 0.8 else 9.0) # carefully round whatever it is
	return _pedals(v, allowed, steer, dt)


## Somebody on the road ahead is given time to cross, as the traffic does. After half a minute it goes on at a
## crawl, so that one who never moves cannot hold it for ever.
func _speed_for_people(v: Vehicle, speed: float, fwd: Vector3, dt: float) -> float:
	if world.people == null or blind_to_people:
		return INF
	var grip := _grip(v)
	_people_look -= dt
	if _people_look <= 0.0:
		_people_look = 0.1
		var nose := float(v.spec["length"]) * 0.5
		var reach := nose + clampf(speed * 1.0 + speed * speed / (5.5 * grip) + 6.0, 10.0, 90.0)
		var half := float(_body["width"]) * 0.5
		var way_there := _way_there(v, fwd, reach)
		_people_gap = _people_along(way_there, half + 0.95, nose - 0.2) - nose - 2.5
		_beside_gap = _people_along(way_there, half + BESIDE, -nose - 0.5) - nose - 2.5 # until its tail is past them
	var beside := INF
	if not is_inf(_beside_gap):
		# Past somebody who stands or walks close by: slowly, they may turn round.
		beside = sqrt(PAST_PEOPLE * PAST_PEOPLE + 2.0 * 2.2 * grip * maxf(_beside_gap - speed * 0.5, 0.0))
	if is_inf(_people_gap):
		_for_people = maxf(_for_people - dt * 5.0, 0.0)
		return beside
	if speed < 0.5:
		_for_people += dt
	else:
		_for_people = maxf(_for_people, 0.01)
	var way := maxf(_people_gap - speed * 0.3, 0.0)
	return minf(maxf(sqrt(2.0 * 3.5 * grip * way) if way > 0.3 else 0.0, 1.0 if _for_people > 30.0 else 0.0), beside)


## The line it is going to drive, as points: along its lane, and straight on where that is not known.
func _way_there(v: Vehicle, fwd: Vector3, reach: float) -> PackedVector3Array:
	var out := PackedVector3Array([v.global_position])
	if turn == null and cursor.valid():
		var c := cursor.copy()
		var gone := 0.0
		while gone < reach:
			var step := minf(12.0, reach - gone)
			if c.to_junction() < step + 1.0:
				break
			c.advance(step)
			if not c.valid():
				break
			gone += step
			var p := c.lane_point(c.lane_offset())
			if gone < 13.0 and (p - v.global_position).dot(fwd) < step * 0.5:
				break # not on its way along the lane at the moment
			out.append(p)
	if out.size() == 1:
		out.append(v.global_position + fwd * reach)
	else:
		var last := out[out.size() - 1]
		var left := reach - 12.0 * (out.size() - 1)
		if left > 1.0:
			out.append(last + (last - out[out.size() - 2]).normalized() * left)
	return out


## Metres along that line to the first person within half of it, INF if there is nobody. from: nearer ones are beside it.
func _people_along(line: PackedVector3Array, half: float, from: float) -> float:
	var gone := 0.0
	for i in line.size() - 1:
		var on := line[i + 1] - line[i]
		on.y = 0.0
		var long := on.length()
		if long < 0.1:
			continue
		var there: float = world.people.on_road_ahead(line[i], on / long, long, half, from if i == 0 else 0.0)
		if not is_inf(there):
			return gone + there
		gone += long
	return INF


# --- Junctions ---------------------------------------------------------------

## It has been put somewhere else: nothing from before counts.
func fresh() -> void:
	turn = null
	_lane_at = INF
	_lane_no = -1
	_astray = 0.0
	_backing = 0.0
	_blocked = 0.0
	_tries = 0
	_stuck_for = 0.0
	_stuck_at = Vector2.INF
	gives_up = false
	_queued = false
	_kerb = 0.0
	_moved = true


## Notices when it is another vehicle, or has another trailer.
func _know(v: Vehicle) -> void:
	var trailer: Trailer = v.trailer if is_instance_valid(v.trailer) else null
	var who := [v.get_instance_id(), trailer.get_instance_id() if trailer != null else 0]
	if who == _who:
		return
	_who = who
	_asked.clear()
	_later = []
	_tight.clear()
	turn = null
	_lane_at = INF
	_body = TurnWay.body_of(v.spec) if trailer == null else TurnWay.body_of(v.spec, trailer.reach(), trailer.overhang(), float(trailer.spec["width"]))
	cursor.long = trailer != null or float(v.spec["length"]) > 8.0


## The way through the junction ahead of c, or null if there is none or it is not ready yet.
func _next_way(c: RoadCursor, urgent: bool = true) -> TurnWay:
	if c == cursor and turn == null and c.valid():
		_lane_for_later()
	if _body.is_empty() or not c.valid() or c.joins_ahead():
		return null # where lanes only part or come together one just drives on: a slip road begins on the outer lane
	var node := c.junction_ahead()
	var pick: Array = c.plan.get(node, c.choices.get(node, []))
	var question: Dictionary = {}
	var asked: Array = _asked.get([c.key, c.forward], [])
	if not asked.is_empty() and asked[0] == pick and asked[1] == _lane_no:
		question = asked[2]
	else:
		question = TurnWay.ask(c, _lane_no)
		if question.is_empty():
			return null
		if c.plan.has(node) and c.plan[node][0] != question["to"]:
			return null # the road the route takes is not there yet
		pick = c.plan.get(node, c.choices.get(node, []))
		if _asked.size() > 40:
			_asked.clear()
		_asked[[c.key, c.forward]] = [pick, _lane_no, question]
	var way: TurnWay = _plans.find(question, _body, _who, urgent and c.to_junction() < 45.0)
	if way != null and c == cursor and _body.has("hitch") and way.clear < SNUG and not c.plan.has(node) and _other_way(c, node, way):
		return null # asked again with the other one
	return way


## Its size, as TurnWay counts it.
func body() -> Dictionary:
	return _body


## Straight over a crossing with a turn soon after it: into the lane for that turn before the crossing, as there is no
## room for it between the two.
func _lane_for_later() -> void:
	if int(cursor.data()["lanes"]) < 2 or cursor.joins_ahead():
		return
	var node := cursor.junction_ahead()
	if not cursor.plan.has(node) or cursor.to_junction() < 50.0 or cursor.to_junction() > 160.0:
		return
	if _later.is_empty() or _later[0] != cursor.key or _later[1] != cursor.forward or _later[2] != cursor.plan[node]:
		_later = [cursor.key, cursor.forward, cursor.plan[node], _lane_after(cursor.copy())]
	if _later[3] != null:
		_lane_no = _later[3]


## The lane for the first turn after one or two crossings, or null when there is none soon.
static func _lane_after(c: RoadCursor) -> Variant:
	var gone := 0.0
	for i in 3:
		var node := c.junction_ahead()
		if not c.plan.has(node) or c.joins_ahead():
			return null
		var question := TurnWay.ask(c)
		if question.is_empty() or c.plan[node][0] != question["to"]:
			return null
		if int(question["way"]) != 0:
			return question["lane_in"] if i > 0 else null
		c.set_along(c.length() if c.forward else 0.0)
		if not c._take_junction() or not c.valid():
			return null
		gone += c.length()
		if gone > SOON:
			return null
	return null


## The way it will take through the junction ahead, for the traffic to go by. Null while it is not known, or on it.
func way_ahead() -> TurnWay:
	return _next_way(cursor, false) if turn == null else null


## With a trailer and no route to keep to: takes another road at a junction where it would scrape along the kerb.
func _other_way(c: RoadCursor, node: Vector3i, way: TurnWay) -> bool:
	if _tight.size() > 40:
		_tight.clear()
	var tried: Dictionary = _tight.get_or_add(node, {})
	if tried.has("settled") or tried.has(way.to):
		return false
	tried[way.to] = way.clear
	var pick: Array = []
	var best := -INF
	var coming := c.tangent()
	for o: Array in world.roads.roads_at(node):
		var k: Vector3i = o[0]
		if k == c.key or tried.has(k):
			continue
		var probe := RoadCursor.new()
		probe.roads = world.roads
		probe.key = k
		probe.forward = o[1]
		probe.idx = 0.0 if o[1] else float(probe.count() - 1)
		var d: Dictionary = world.roads.roads[k]["data"]
		var score := probe.tangent().dot(coming) - (1.2 if int(d["cls"]) == 2 or int(d["rank"]) == 4 or float(d["half_width"]) < 2.9 else 0.0)
		if (bool(d["one_way"]) and not o[1]) or score < -1.0:
			continue
		if score > best:
			best = score
			pick = [k, o[1]]
	if pick.is_empty():
		# None fits well: the one with the most room.
		tried["settled"] = true
		var most := way.clear
		for o: Array in world.roads.roads_at(node):
			if float(tried.get(o[0], -INF)) > most:
				most = tried[o[0]]
				pick = [o[0], o[1]]
		if pick.is_empty():
			return false
	c.choices[node] = pick
	return true


## Whether it may still keep to the edge: on the road, or on the way up to a turn, but not in the junction itself.
func on_the_way_to_turn() -> bool:
	return turn == null or (not turn.awkward and _turn_s < turn.lead - turn.mouth_in - 1.0)


## The line it is going to take, for looking out along it.
func line(aside: float = 0.0) -> RoadLine:
	var out := RoadLine.new(cursor, turn, 0.0 if turn == null else minf(_turn_s + float(_body["rear"]), turn.length), lane_wanted(), func(c: RoadCursor) -> TurnWay: return _next_way(c, false))
	out.start_aside(_shift) # it begins where the vehicle is, not in the lane it has left
	out.aside = aside
	return out


## Keeps its place in the turn, and ends it.
func _follow_turn(v: Vehicle, rx: float, rz: float, fwd: Vector3, _dt: float) -> void:
	_turn_s = turn.seek(rx, rz, _turn_s)
	# The route has changed and it is not in the junction yet: ask again.
	var pick: Array = cursor.plan.get(turn.node, [])
	if not pick.is_empty() and pick[0] != turn.to and _turn_s < turn.lead * 0.3 and cursor.key == turn.from:
		turn = null
		return
	var beside := turn.beside(rx, rz, _turn_s)
	var t := turn.direction(_turn_s)
	if absf(beside) > 9.0 or (absf(beside) > 3.5 and t.dot(Vector2(fwd.x, fwd.z)) < -0.3):
		turn = null # nowhere near it: find the road again
		_astray = 3.0
		return
	turn.place(cursor, minf(_turn_s + float(_body["rear"]), turn.length))
	if _turn_s >= turn.length - 0.3:
		_lane_no = turn.lane_out
		_lane_at = cursor.lane_offset(_lane_no) if cursor.valid() else INF
		_lateral = cursor.follow(v.global_position) if cursor.valid() else INF
		turn = null
		_astray = 0.0


## Turning round where there is no room for a circle: forward and back on arcs that were worked out from where it
## stood, see WorldGen.plan_shunt.
func _turn_back(v: Vehicle, rear: Vector3, fwd: Vector3) -> Dictionary:
	var here := Vector2(rear.x + world.origin_x, rear.z + world.origin_z)
	var faces := Vector2(fwd.x, fwd.z).normalized()
	var speed := v.speed
	_blocked = 0.0
	target_speed = 1.7
	if _moves.is_empty():
		if absf(speed) > 0.15:
			return {"steer": 0.0, "throttle": 0.0, "brake": 0.5, "reverse": speed < 0.0}
		if _balked < TRIES:
			_plan_shunt(here, faces)
		_move = 0
		if _moves.is_empty():
			_balked = 0
			turn.awkward = false # no way to be found: then round as well as it goes
			return {"steer": 0.0, "throttle": 0.0, "brake": 0.5}
	# How far along it is: the nearest step of this stretch, up to where the gear changes.
	var n := _moves.size() / 6
	var gear := _moves[_move * 6 + 4]
	var end := _move
	while end + 1 < n and _moves[(end + 1) * 6 + 4] == gear:
		end += 1
	while _move < end and (here - _spot(_move)).dot(_facing(_move)) * gear > 0.0:
		_move += 1
	var t := _facing(_move)
	var off := (here - _spot(_move)).dot(Vector2(-t.y, t.x)) # to the right is positive
	var askew := t.angle_to(faces)
	var left := (_spot(end) - here).dot(_facing(end)) * gear
	if _move < end:
		left = maxf(left, 0.0) + (end - _move) * 0.3
	if absf(off) > 0.9 or absf(askew) > 0.6:
		_moves.clear() # not where it should be: think again
		return {"steer": 0.0, "throttle": 0.0, "brake": 0.5, "reverse": gear < 0.0}
	var want := _moves[_move * 6 + 5] - clampf(1.1 * askew * gear, -0.3, 0.3) - clampf(0.35 * (off - (_aside if gear > 0.0 else 0.0)), -0.2, 0.2)
	var steer := clampf(atan(float(_body["base"]) * want) / deg_to_rad(float(v.spec["max_steer_deg"])), -1.0, 1.0)
	told = "step %d of %d, off %.2f, askew %.2f" % [_move, n, off, askew]
	if end == n - 1 and (left < 0.4 or (gear > 0.0 and _move >= end)):
		# Out of it, and in line with the road.
		_out_of_turn(v)
		return {"steer": steer, "throttle": 0.1, "brake": 0.0}
	if left < 0.12 and end < n - 1:
		if speed * gear > 0.12:
			return {"steer": steer, "throttle": 0.0, "brake": 0.6, "reverse": gear < 0.0}
		_move = end + 1
		return {"steer": steer, "throttle": 0.0, "brake": 0.6, "reverse": gear > 0.0}
	if speed * gear < -0.15 or (absf(speed) < 0.2 and absf(v.in_steer - steer) > 0.25):
		return {"steer": steer, "throttle": 0.0, "brake": 0.6, "reverse": gear < 0.0} # first turn the wheels
	if gear < 0.0 and _free_behind(v) < 0.35:
		# The plan knows the kerbs, not what stands behind them: think again from here.
		_balked += 1
		_moves.clear()
		return {"steer": steer, "throttle": 0.0, "brake": 0.8, "reverse": true}
	var most := minf(1.7, sqrt(2.0 * 0.8 * maxf(left, 0.0)) + 0.35)
	return {"steer": steer, "throttle": clampf((most - speed * gear) * 0.35 + 0.08, 0.0, 0.45), "brake": clampf((speed * gear - most - 0.3) * 0.4, 0.0, 0.6), "reverse": gear < 0.0}


## The turn in several goes is done: from here on along the road it leads into.
func _out_of_turn(v: Vehicle) -> void:
	_moves.clear()
	_balked = 0
	cursor.key = turn.to
	cursor.forward = turn.to_forward
	cursor.idx = 0.0
	cursor.set_along(turn.mouth_out if cursor.forward else cursor.length() - turn.mouth_out)
	_lateral = cursor.follow(v.global_position)
	_lane_no = turn.lane_out
	_lane_at = cursor.lane_offset(_lane_no)
	turn = null


func _spot(i: int) -> Vector2:
	return Vector2(_moves[i * 6], _moves[i * 6 + 1])


func _facing(i: int) -> Vector2:
	return Vector2(_moves[i * 6 + 2], _moves[i * 6 + 3])


## Looks for a way round, first well clear of the kerbs, then with less and less room.
func _plan_shunt(here: Vector2, faces: Vector2) -> void:
	var gate := turn.point(turn.length - turn.trail + turn.mouth_out) + Vector2(turn.ox, turn.oz)
	var out := turn.direction(turn.length - turn.trail + turn.mouth_out)
	world.gen.plan_turn(turn.from, turn.from_forward, turn.to, turn.to_forward, 0.0, 0.0, _body, RoadCursor.side) # so that its kerbs are known
	for room: float in [0.35, 0.2, 0.05, -0.3]:
		_moves = world.gen.plan_shunt(turn.node, here, faces, gate, out, _body, room)
		if not _moves.is_empty():
			if Args.has("trace"):
				print("         a way to turn back with %.2f m to spare" % room)
			return


## The wheel for keeping the rear axle on the planned line: its own bend a moment ahead, and what it is off by.
func _steer_turn(v: Vehicle, rx: float, rz: float, fwd: Vector3, speed: float) -> float:
	var base := float(_body["base"])
	var t := turn.direction(_turn_s)
	var off := turn.beside(rx, rz, _turn_s) - clampf(_shift, -2.5, 2.5)
	if _kerb > 0.0 and cursor.valid():
		off -= (_halt_shift - cursor.lane_offset(turn.lane_in if cursor.key == turn.from else turn.lane_out)) * smoothstep(0.0, 1.0, _kerb)
	var askew := t.angle_to(Vector2(fwd.x, fwd.z)) # to the right is positive
	var ease_in := maxf(maxf(base * 0.6, 2.4), speed * 0.4) # metres in which to put it right
	var want := turn.bend(_turn_s + speed * 0.2 + 0.4)
	want -= 1.9 / ease_in * askew
	var back := minf(GENTLE / maxf(speed * speed, 1.0), 1.9 * 0.7 / ease_in)
	want -= clampf(1.9 * off / (ease_in * ease_in), -back, back)
	var angle := atan(base * want)
	if speed > 3.0:
		var turning := -v.angular_velocity.dot(v.global_transform.basis.y)
		angle += clampf((want * speed - turning) * base / speed * 0.6, -0.12, 0.12)
	var steer := _with_grip(v, angle, base, speed)
	if cursor.valid() and not turn.awkward and not turn.inside(_turn_s): # in the turn itself its line is what counts
		if cursor.key == turn.from:
			steer = _nose_in(v, turn.beside(rx, rz, _turn_s) + cursor.lane_offset(turn.lane_in), askew, turn.bend(_turn_s), speed, steer)
		else:
			# Coming out of it, by the road itself: the line may still bend while the nose is at the kerb.
			var on := cursor.copy()
			var middle := on.follow(v.global_position)
			var along := on.tangent()
			var to_road := Vector2(along.x, along.z).angle_to(Vector2(fwd.x, fwd.z))
			if not is_inf(middle) and on.key == cursor.key and absf(to_road) < 0.45:
				steer = _nose_in(v, middle - float(_body["rear"]) * sin(to_road), to_road, turn.bend(_turn_s), speed, steer)
	return steer


## Signs and lamps stand close behind the kerb, and a long nose swings out over it on the way to the edge of the road.
## This keeps the wheel from turning further that way than leaves the nose on the road, or where it will stand.
## rear: metres its rear axle is to the right of the middle of the road; askew: its angle to the road, right positive.
func _nose_in(v: Vehicle, rear: float, askew: float, bend_here: float, speed: float, steer: float) -> float:
	var long := float(_body["front"]) # from the rear axle to the nose
	if _kerb == 0.0 and (long < 6.5 or v.trailer != null): # with a trailer it has to swing out wide
		return steer
	var hand := RoadCursor.side
	var place := _halt_shift * hand
	if _kerb == 0.0:
		place = maxf(cursor.half_width() - float(_body["width"]) * 0.5, absf(cursor.lane_offset() + _shift))
	var base := float(_body["base"])
	var most := asin(clampf((place + OVER_KERB - rear * hand) / (long + speed * 0.5), -0.35, 0.5)) # the faster, the longer it takes to straighten
	# What it is turning now it goes on turning for a moment.
	var turning := -v.angular_velocity.dot(v.global_transform.basis.y)
	var soon := (askew + clampf(turning - bend_here * speed, -0.5, 0.5) * 0.5) * hand
	var ease_in := maxf(maxf(base * 0.6, 2.4), speed * 0.5)
	var limit := _with_grip(v, atan(base * (bend_here * hand + 1.9 / ease_in * (most - soon))), base, speed)
	return minf(steer * hand, limit) * hand


## The wheel for an angle of the front wheels, but never more than the tyres can hold at this speed: asking for more
## only makes them slide, and then it swings from side to side.
func _with_grip(v: Vehicle, angle: float, base: float, speed: float) -> float:
	var most := minf(6.5 * _grip(v), v.safe_g() * 9.81 * 0.8)
	var hold := atan(base * most / maxf(speed * speed, 1.0)) + 0.015
	return clampf(clampf(angle, -hold, hold) / deg_to_rad(float(v.spec["max_steer_deg"])), -1.0, 1.0)


## How the road holds compared with a dry one.
func _grip(v: Vehicle) -> float:
	var snow := float(world.snow_cover)
	return (1.0 - 0.3 * float(world.wetness) * (1.0 - snow) - 0.66 * snow) * float(v.spec.get("tyre_mu", 1.0))


## The most at which the bends and turns ahead can still be taken at all, whatever the limit says: for lane keeping,
## where the driver has the pedals.
func fastest(v: Vehicle) -> float:
	return _speed_ahead(v, maxf(v.speed, 0.0), true) if cursor.valid() else INF


## Where on its road it means to be, metres to the right of the middle.
func lane_wanted() -> float:
	return cursor.lane_offset(_lane_no) if _lane_at == INF else _lane_at


## Which lane to be in, as metres from the middle of the road: the one the next turn is taken from in good time
## for it, otherwise the outer one. Moves across gently.
func _choose_lane(next: TurnWay, to_turn: float, speed: float, dt: float) -> float:
	var outer := cursor.lane_offset()
	if _lane_at == INF:
		_lane_at = _lateral if absf(_lateral - outer) < 4.0 else outer
		_lane_no = -1
	if next != null and to_turn < maxf(110.0, speed * 8.0):
		if next.way != 0 or next.lane_in >= 0 or next.exit:
			_lane_no = next.lane_in
	elif to_turn > 160.0:
		_lane_no = -1
	var want := cursor.lane_offset(_lane_no)
	var quick := clampf(speed * 0.09, 0.3, 1.5)
	if next != null and to_turn < 60.0:
		quick = maxf(quick, absf(want - _lane_at) * speed / maxf(to_turn, 4.0) * 1.3)
	_lane_at = move_toward(_lane_at, want, dt * quick)
	return _lane_at


## The most it may do now: the limit, and slow enough for every bend, junction and turn coming up.
## Slower in the wet, much slower on snow, as a careful driver would be. With hard: only what can be done at all.
func _speed_ahead(v: Vehicle, speed: float, hard: bool = false) -> float:
	var snow := float(world.snow_cover)
	var wet := float(world.wetness) * (1.0 - snow)
	var grip := _grip(v)
	var a_lat := minf(4.2 * grip * style, v.safe_g() * 9.81 * 0.55)
	var a_turn := minf(a_lat, 2.9 * grip * (0.35 + 0.65 * style)) # in a junction one goes gently
	var a_dec := 2.6 * grip
	if hard:
		a_lat = minf(4.8 * grip, v.safe_g() * 9.81 * 0.65)
		a_turn = a_lat
		a_dec = 3.2 * grip # with grip left for steering
	var limit := 100.0 if hard else _limit(cursor, snow, wet)
	var allowed := limit
	var far := maxf(speed * speed / (2.0 * a_dec) * 1.3 + 25.0, 60.0)
	var done := 0.0
	var on := cursor.copy()
	var slow := 100.0 if hard else (5.5 if cursor.long else 9.0)
	if turn != null:
		allowed = minf(allowed, _through(turn, _turn_s, 0.0, a_turn, a_dec, slow, speed))
		done = maxf(turn.length - _turn_s, 0.0)
		turn.place(on, turn.length)
	for leg in 5:
		if done > far or not on.valid():
			break
		var way := _next_way(on, false) if leg > 0 or turn != null else _next_way(on)
		var room := on.to_junction() - (way.lead if way != null else 0.0)
		if done == 0.0 and way != null:
			room += float(_body["rear"])
		var here := limit if hard else _limit(on, snow, wet)
		var prev := on.tangent()
		while room > 0.5 and done < far:
			var step := minf(clampf(speed * 0.3, 6.0, 18.0), room)
			if not on.advance(step):
				break
			done += step
			room -= step
			var t := on.tangent()
			var angle := prev.angle_to(t)
			prev = t
			here = limit if hard else _limit(on, snow, wet)
			var most := here
			if angle > 0.002:
				most = minf(most, sqrt(a_lat * step / angle))
			allowed = minf(allowed, _by(most, done - step, a_dec, speed))
		if done >= far:
			break
		if way != null:
			allowed = minf(allowed, _through(way, 0.0, done, a_turn, a_dec, slow, speed))
			done += way.length
			way.place(on, way.length)
		else:
			# No way through it known: carefully.
			if not hard and not on.joins_ahead():
				allowed = minf(allowed, _by(minf(9.0 * style + 1.0, here), done, a_dec, speed))
			if not on._take_junction():
				break
	return allowed


func _limit(c: RoadCursor, snow: float, wet: float) -> float:
	var limit := c.speed_limit() / 3.6 * lerpf(0.8, 1.05, style) * (1.0 - 0.1 * wet - 0.38 * snow)
	limit *= 1.0 - 0.4 * _fog() # no faster than one can see
	if c.road_class() == 2:
		limit = minf(limit, 14.0 * style + 3.0)
	return limit


## The speed now from which it can still be down to `most` after some metres. Notes how hard that needs the brakes.
func _by(most: float, metres: float, a_dec: float, speed: float) -> float:
	var room := maxf(metres - speed * 0.35, 0.0)
	if speed > most:
		_ease = maxf(_ease, (speed * speed - most * most) / (2.0 * maxf(room, 2.0 + speed * 0.7)))
	return sqrt(most * most + 2.0 * a_dec * room)


## The same for a way through a junction, from s on, which is so many metres off.
func _through(w: TurnWay, s: float, off: float, a_turn: float, a_dec: float, slow: float, speed: float) -> float:
	var out := INF
	var info: Dictionary = world.roads.nodes.get(w.node, {})
	var control := int(info.get("control", 1))
	if w.way == 0 and control != 1 and control != 4 and not w.round and slow < 50.0:
		out = _by(11.0 * style + 2.0, off, a_dec, speed) # somebody may come from the side
	if w.awkward:
		return minf(out, _by(1.7, off + maxf(w.lead - w.mouth_in - 1.0 - s, 0.0), a_dec, speed))
	var at := s
	while at < w.length:
		var k := absf(w.bend(at))
		if k > 0.004:
			var most := maxf(sqrt(a_turn / k), 2.2)
			if k > 0.03:
				most = minf(most, slow)
			out = minf(out, _by(most, off + at - s, a_dec, speed))
		at += 1.0
	return out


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


var _kerb := 0.0
var _halt_shift := 0.0
var _at := Vector3.ZERO # where it is at the moment


## Metres from its nose to the line before a level crossing where it has to wait; far away if it need not. It waits
## when the lights are on, unless it is too close to stop calmly, and when what is ahead leaves no room beyond the tracks.
func _to_rails(v: Vehicle, speed: float, ahead: Array) -> float:
	if not cursor.valid() or (turn != null and turn.inside(_turn_s)):
		return 1.0e6
	var nose := float(_body["front"]) - float(_body["rear"])
	var calm := speed * speed / (2.0 * 2.0 * _grip(v))
	var found: Array = world.rails.crossing_ahead(cursor, nose + maxf(calm * 1.3 + speed * 0.5, 12.0) + 8.0)
	if found.is_empty():
		return 1.0e6
	var room := float(found[0]) - nose
	if room < -1.5:
		return 1.0e6 # its nose is past the line: on, and off the tracks
	if int(found[2]) == 0:
		var tail := float(v.spec["length"]) + (v.trailer.reach() + v.trailer.overhang() if is_instance_valid(v.trailer) else 0.0)
		var stuck: bool = not ahead.is_empty() and float(ahead[1]) < 1.5 and float(ahead[0]) < float(found[1]) - nose + tail + 2.0
		return room if stuck and room > calm * 0.7 else 1.0e6
	return room if int(found[2]) == 2 or room > calm * 0.9 else 1.0e6


static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


## Metres along the road to the place to stop at; far away if there is none on this road.
func _to_halt() -> float:
	if not halt.has("key") or halt["key"] != cursor.key or not cursor.valid():
		return 1.0e6
	var d := float(halt["along"]) - cursor.along()
	d = d if cursor.forward else -d
	if absf(d) > 25.0:
		return d
	# Close by, to the place itself: in a bend the way along the kerb is not as long as the middle of the road.
	var there := cursor.copy()
	there.set_along(float(halt["along"]))
	var on := there.tangent()
	return Vector2(on.x, on.z).normalized().dot(_flat(there.lane_point(float(halt.get("shift", 0.0))) - _at))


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


## Asked when a driver switches it on: whether it can get to the road from here. "" if so, otherwise what is wrong.
func begin(v: Vehicle) -> String:
	_yard = null
	if not circuit.is_empty() or not way_out.is_empty():
		return ""
	_know(v)
	var way := YardWay.new(world, _body)
	if not way.needed(v):
		return ""
	if not way.find(v):
		return way.why
	_yard = way
	_yard_at = 0
	_yard_wait = 0.0
	_yard_look = 0.0
	_yard_clear = INF
	return ""


## Along the way out of a yard, at a walking pace, and onto the road when nobody comes. {} when it is there.
func _out_of_yard(v: Vehicle, dt: float) -> Dictionary:
	var rear := v.global_transform * Vector3(0.0, 0.0, float(_body["rear"]))
	var p := Vector2(rear.x + world.origin_x, rear.z + world.origin_z)
	var path := _yard.path
	while _yard_at < path.size() - 1 and p.distance_squared_to(path[_yard_at + 1]) <= p.distance_squared_to(path[_yard_at]):
		_yard_at += 1
	var far := p.distance_to(path[_yard_at])
	if _yard_at >= path.size() - 3 or far > 4.0:
		_yard = null
		_moved = true # there, or put somewhere else
		return {}
	turn = null
	_lane_at = INF
	var speed := maxf(v.speed, 0.0)
	var on := mini(_yard_at + int(ceilf(maxf(float(_body["base"]) * 0.8, 2.6) / YardWay.STEP)), path.size() - 1)
	var to := path[on] - p
	var fwd := -v.global_transform.basis.z
	var d := Vector2(fwd.x, fwd.z).normalized()
	var want := 2.0 * d.cross(to) / maxf(to.length_squared(), 1.0)
	var steer := clampf(atan(float(_body["base"]) * want) / deg_to_rad(float(v.spec["max_steer_deg"])), -1.0, 1.0)
	var allowed := 3.4
	_yard_look -= dt
	if _yard_look <= 0.0:
		_yard_look = 0.1
		_yard_clear = _yard.clear_ahead(_yard_at, 5.0)
		if world.people != null:
			_yard_clear = minf(_yard_clear, float(world.people.on_road_ahead(v.global_position, fwd, 14.0, float(_body["width"]) * 0.5 + 0.5, float(v.spec["length"]) * 0.5 - 0.2)) - float(v.spec["length"]) * 0.5 - 1.0)
		# At the edge of the road it lets others by, but not for ever.
		var left := (_yard.edge - _yard_at) * YardWay.STEP
		if left > -0.5 and left < 3.0 and _yard_wait < 60.0 and (_yard.taken(_yard_at, 0.0) or _yard.someone_comes()):
			_yard_wait += 0.1
			_yard_clear = minf(_yard_clear, maxf(left, 0.0))
		elif left <= -0.5 and _yard.taken(_yard_at, 0.5):
			_yard_clear = 0.0 # out already, and somebody is right in front
	if _yard_clear < 5.0:
		allowed = minf(allowed, maxf(_yard_clear - 1.0, 0.0))
	if allowed < 0.3:
		_blocked = 0.0
		target_speed = 0.0
		return {"steer": steer, "throttle": 0.0, "brake": 0.5 if speed > 0.2 else 0.3}
	return _pedals(v, allowed, steer, dt)


## Whether it has come out of an airfield or a quarry far enough to turn onto the road. It turns to its own side,
## which crosses nobody's way.
func _joins_road(v: Vehicle, pos: Vector3, fwd: Vector3) -> bool:
	if way_out.size() < 3 or _way_at < way_out.size() - 1:
		return false
	var hit := world.gen.nearest_road(pos.x + world.origin_x, pos.z + world.origin_z, 30.0)
	if not hit.get("found", false):
		return false
	var off := Vector2(float(hit["x"]) - pos.x - world.origin_x, float(hit["z"]) - pos.z - world.origin_z).length()
	var swing := float(v.spec["wheelbase"]) / tan(deg_to_rad(float(v.spec["max_steer_deg"])) * 0.85)
	if off > clampf(swing + 4.0, 9.0, 16.0) or not cursor.seat(pos, fwd.rotated(Vector3.UP, -PI * 0.5 * RoadCursor.side)):
		return false
	fresh()
	_moved = false
	_was_at = Vector2(pos.x + world.origin_x, pos.z + world.origin_z)
	_was_facing = fwd
	_left = way_out.duplicate()
	return true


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
	var allowed := clampf(far * 0.12, 5.0, 13.0) if absf(steer) < 0.4 else 4.5
	if is_instance_valid(v.trailer) and far < 60.0:
		allowed = 3.0 # a yard is tight for a trailer
	return _pedals(v, allowed, steer, dt)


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
	return _with_grip(v, steer_angle, float(spec["wheelbase"]), speed)


## Whether it has been trying for long without getting on. Waiting for others or at a stop does not count.
func watch_progress(v: Vehicle, cmd: Dictionary, dt: float) -> void:
	var here := Vector2(v.global_position.x + world.origin_x, v.global_position.z + world.origin_z)
	var fwd := -v.global_transform.basis.z
	# Coming round is getting on as well.
	if here.distance_to(_stuck_at) > AWAY or fwd.dot(_stuck_dir) < 0.6:
		_stuck_at = here
		_stuck_dir = fwd
		_stuck_for = 0.0
		_tries = 0
	elif target_speed > 0.8 and (float(cmd.get("throttle", 0.0)) > 0.05 or bool(cmd.get("reverse", false))):
		_stuck_for += dt
		if _stuck_for > LONG:
			gives_up = true


## Metres that are free behind the tail, up to BEHIND: posts, walls, vehicles and all else that is solid.
func _free_behind(v: Vehicle) -> float:
	var last: WheeledBody = v
	var tail := float(_body["rear"]) + float(_body["back"])
	if is_instance_valid(v.trailer):
		last = v.trailer
		tail = float(v.trailer.spec["length"]) * 0.5
	var high := clampf(float(last.spec.get("height", 2.6)), 1.2, 4.0)
	_tail.size = Vector3(float(last.spec["width"]) + 0.1, high - 0.6, 0.8)
	var look := PhysicsShapeQueryParameters3D.new()
	look.shape = _tail
	look.collision_mask = YardWay.SOLID
	look.exclude = [v.get_rid()] if last == v else [v.get_rid(), last.get_rid()]
	look.transform = last.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.6 + _tail.size.y * 0.5, tail - 0.4))
	look.motion = last.global_transform.basis.z * BEHIND
	return v.get_world_3d().direct_space_state.cast_motion(look)[0] * BEHIND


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
		throttle = minf(throttle, lerpf(1.0, 0.3, clampf(absf(steer) * 2.0, 0.0, 1.0)))
		throttle = minf(throttle, lerpf(1.0, 0.55, snow))
		# Uphill it takes more than that to get away at all.
		if speed < 3.0:
			throttle = minf(throttle + clampf(-v.global_transform.basis.z.y * 3.0, 0.0, 0.5), 1.0)
			# Something heavy with its wheels turned hardly gets away on that little: more, the longer it only creeps.
			throttle = minf(throttle + clampf((_blocked - 0.3) * 0.5, 0.0, 0.5), 1.0)
	elif err < -0.3:
		brake = clampf((-err - 0.3) * 0.2 + (_ease * 0.07 if _ease > 1.2 else 0.0), 0.0, 0.9)

	# Wedged against a bank, a tree or another car: back out, swing the nose
	# towards the road, and try again.
	if _backing > 0.0:
		_backing -= dt
		var free := _free_behind(v)
		if free < 0.4:
			_backing = 0.0
			return {"steer": -_back_steer, "throttle": 0.0, "brake": 0.8, "reverse": true}
		# At a walking pace, and slower the nearer it comes to something.
		var most := minf(2.0, sqrt(2.0 * 1.2 * (free - 0.35)))
		return {"steer": -_back_steer, "throttle": clampf((most + v.speed) * 0.5, 0.0, 0.55), "brake": clampf((-v.speed - most - 0.2) * 0.5, 0.0, 0.8), "reverse": true}
	if v.speed < -0.3:
		return {"steer": steer, "throttle": 0.0, "brake": 0.7}
	if throttle > 0.2 and v.in_throttle > 0.2 and absf(v.speed) < 0.5 and allowed > 1.2: # really pushing, not just creeping
		_blocked += dt * (1.0 if v.speed < 0.12 else 0.4) # on the move, if only just: that is not stuck yet
		if _blocked > 2.5:
			_blocked = 0.0
			_tries += 1
			if _tries > TRIES:
				gives_up = true
				return {"steer": steer, "throttle": 0.0, "brake": 0.6}
			_backing = 2.4
			_back_steer = 0.85 * (1.0 if steer >= 0.0 else -1.0)
	else:
		_blocked = 0.0
	return {"steer": steer, "throttle": throttle, "brake": brake}
