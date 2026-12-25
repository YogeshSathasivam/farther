class_name TurnWay
extends RefCounted
## The way one vehicle takes through one junction: a line for the middle of its rear axle, from its lane on one road
## to its lane on the next, that keeps all of it off the kerbs and goes round a roundabout. WorldGen.plan_turn finds
## it; this measures it and answers where it is, which way it points and how sharply it bends.
## Places are in the world, not the scene.

var from := Vector3i.ZERO
var from_forward := true
var to := Vector3i.ZERO
var to_forward := true
var node := Vector3i.ZERO
var lead := 0.0 # metres before the end of the first road where it begins
var trail := 0.0 # metres into the next road where it ends
var mouth_in := 0.0 # the same for where the junction itself begins and ends
var mouth_out := 0.0
var clear := 0.0 # the least room to a kerb anywhere, metres
var round := false # a roundabout
var awkward := false # turning back where there is no room to do it in one go
var way := 0 # -1 left, 1 right, 0 straight on
var lane_in := 0 # which lane it is taken from
var lane_out := 0 # which lane of the next road it ends in
var length := 0.0
var ox := 0.0
var oz := 0.0
var exit := false # it leaves a motorway
var _pts := PackedVector2Array() # from the junction's middle, so that they stay exact far out
var _cum := PackedFloat32Array()
var _bend := PackedFloat32Array() # one over the radius, to the right is positive


## What plan_turn needs to know about a vehicle, and about the trailer if it pulls one: how far that reaches from the
## coupling to the middle of its axles, how far on from there, and how wide it is.
static func body_of(spec: Dictionary, reach: float = 0.0, overhang: float = 0.0, width: float = 0.0) -> Dictionary:
	var front := 0.0
	var rear := 0.0
	var steered := 0.0
	var fixed := 0.0
	for a: Dictionary in VehicleSpecs.axles(spec):
		if float(a["steer"]) > 0.0:
			front += float(a["z"])
			steered += 1.0
		else:
			rear += float(a["z"])
			fixed += 1.0
	front /= maxf(steered, 1.0)
	rear /= maxf(fixed, 1.0)
	var half := float(spec["length"]) * 0.5
	var middle := VehicleSpecs.body_middle(spec)
	var out := {"base": rear - front, "rear": rear, "front": half + rear - middle, "back": maxf(half - rear + middle, 0.3), "width": float(spec["width"]), "run": clampf((rear - front) * 3.0, 7.0, 14.0) if rear - front < 5.0 else 26.0,
		"bend": tan(deg_to_rad(float(spec["max_steer_deg"])) * 0.85) / (rear - front)}
	if reach > 0.0:
		out["hitch"] = rear - (spec["hitch"] as Vector3).z
		out["reach"] = reach
		out["tail"] = overhang
		out["width"] = maxf(float(spec["width"]), width)
		out["run"] = 26.0
	return out


## Plans it from the road a cursor is on to the one another cursor has come to. lane_in and lane_out are lanes, see
## RoadCursor.lane_offset. Null if there is no such way. Safe to call from another thread.
static func make(gen: WorldGen, a: Dictionary, body: Dictionary) -> TurnWay:
	body = body.duplicate()
	# A road that goes on narrower or wider needs longer to move across.
	body["run"] = maxf(float(body["run"]), minf(8.0 + absf(float(a["in"]) - float(a["out"])) * 6.0, 45.0) if int(a["way"]) == 0 else 0.0)
	var d := gen.plan_turn(a["from"], a["from_forward"], a["to"], a["to_forward"], a["in"], a["out"], body, a["side"])
	if d.is_empty():
		return null
	var t := TurnWay.new()
	t.from = a["from"]
	t.from_forward = a["from_forward"]
	t.to = a["to"]
	t.to_forward = a["to_forward"]
	t.node = a["node"]
	t.way = a["way"]
	t.exit = a["exit"]
	t.lane_in = a["lane_in"]
	t.lane_out = a["lane_out"]
	t.lead = d["lead"]
	t.trail = d["trail"]
	t.mouth_in = d["mouth_in"]
	t.mouth_out = d["mouth_out"]
	t.clear = d["clear"]
	t.round = d["round"]
	t.awkward = bool(d["back"]) and not body.has("hitch") and not t.round and (t.clear < 0.1 or float(d["tight"]) > float(body["bend"]) * 1.08)
	var pts: PackedFloat64Array = d["points"]
	var n := pts.size() / 2
	t.ox = pts[n - (n % 2)]
	t.oz = pts[n - (n % 2) + 1]
	t._pts.resize(n)
	t._cum.resize(n)
	t._bend.resize(n)
	for i in n:
		t._pts[i] = Vector2(pts[i * 2] - t.ox, pts[i * 2 + 1] - t.oz)
		t._cum[i] = 0.0 if i == 0 else t._cum[i - 1] + t._pts[i].distance_to(t._pts[i - 1])
	for i in range(1, n - 1):
		t._bend[i] = (t._pts[i] - t._pts[i - 1]).angle_to(t._pts[i + 1] - t._pts[i]) / maxf((t._cum[i + 1] - t._cum[i - 1]) * 0.5, 0.05)
	t.length = t._cum[n - 1]
	return t


## The question for make(), from a cursor on the way to a junction. Empty if the road beyond is not known yet.
## Lanes: the way across the traffic is taken from the inner lane, any other from the outer one; keep is the lane
## it is in and will stay in if it goes straight on, or -1. With outer it keeps to the outer lane whatever it does.
static func ask(cursor: RoadCursor, keep: int = -1, outer: bool = false) -> Dictionary:
	var node_id := cursor.junction_ahead()
	if not cursor.knows(node_id):
		return {}
	var beyond := cursor.copy()
	beyond.set_along(beyond.length() if beyond.forward else 0.0)
	var coming := beyond.tangent()
	if not beyond._take_junction() or not beyond.valid():
		return {}
	var going := beyond.copy()
	going.set_along(minf(12.0, going.length()) if going.forward else maxf(going.length() - 12.0, 0.0))
	var before := cursor.copy()
	before.set_along(maxf(before.length() - 12.0, 0.0) if before.forward else minf(12.0, before.length()))
	var a := before.tangent()
	var b := going.tangent()
	var turn := -a.signed_angle_to(b, Vector3.UP) # to the right is positive
	var which := 0 if absf(turn) < 0.45 else (1 if turn > 0.0 else -1)
	if beyond.turned_back or coming.dot(b) < -0.93:
		which = -1 if RoadCursor.side > 0.0 else 1
	var info: Dictionary = cursor.roads.nodes.get(node_id, {})
	var ring := int(info.get("control", 0)) == 3
	var merge := int(info.get("control", 0)) == 4 # the road simply runs on, or lanes part or come together
	var slip_in := int(cursor.data().get("kind", 0)) == 3
	var slip_out := int(beyond.data().get("kind", 0)) == 3
	var lane_in := keep
	var lane_out := keep
	if merge and slip_in != slip_out:
		lane_in = -1
		lane_out = -1 # off a motorway and onto it: by the outer lane
	elif (outer and not merge) or ring or which == (1 if RoadCursor.side > 0.0 else -1):
		lane_in = -1
		lane_out = -1
	elif which != 0:
		lane_in = 0
		lane_out = 0
	else:
		# Straight on, and one road has more lanes than the other: by the two that lie most nearly in line.
		var least := INF
		var many := 1 if cursor.road_class() == 2 else int(cursor.data()["lanes"])
		var many_out := 1 if beyond.road_class() == 2 else int(beyond.data()["lanes"])
		for i in (range(many - 1, -1, -1) if keep < 0 or keep >= many else [keep]):
			for o in range(many_out - 1, -1, -1):
				var apart := absf(cursor.lane_offset(i) - beyond.lane_offset(o))
				if apart < least - 0.5:
					least = apart
					lane_in = i if i < many - 1 else -1
					lane_out = o if o < many_out - 1 else -1
	return {
		"from": cursor.key, "from_forward": cursor.forward, "to": beyond.key, "to_forward": beyond.forward, "node": node_id,
		"in": cursor.lane_offset(lane_in), "out": beyond.lane_offset(lane_out), "lane_in": lane_in, "lane_out": lane_out,
		"way": which, "side": RoadCursor.side, "exit": merge and slip_out and not slip_in,
	}


func _at(s: float) -> int:
	return clampi(_cum.bsearch(s) - 1, 0, _cum.size() - 2)


## Where it is after some metres, from (ox, oz). Before its beginning and past its end it goes straight on.
func point(s: float) -> Vector2:
	var i := _at(s)
	return _pts[i] + (_pts[i + 1] - _pts[i]) * ((s - _cum[i]) / maxf(_cum[i + 1] - _cum[i], 0.001))


## The same in the scene, for a world whose middle has been moved to origin_x, origin_z. The height is not known here.
func scene_point(s: float, origin_x: float, origin_z: float) -> Vector3:
	var p := point(s)
	return Vector3(p.x + (ox - origin_x), 0.0, p.y + (oz - origin_z))


func direction(s: float) -> Vector2:
	var i := _at(s)
	var here := _pts[i + 1] - _pts[i]
	var f := clampf((s - _cum[i]) / maxf(_cum[i + 1] - _cum[i], 0.001), 0.0, 1.0)
	var other := here
	if f > 0.5 and i + 2 < _pts.size():
		other = _pts[i + 2] - _pts[i + 1]
		return here.normalized().lerp(other.normalized(), f - 0.5).normalized()
	if f < 0.5 and i > 0:
		other = _pts[i] - _pts[i - 1]
		return here.normalized().lerp(other.normalized(), 0.5 - f).normalized()
	return here.normalized()


## One over the radius, to the right is positive.
func bend(s: float) -> float:
	if s <= 0.0 or s >= length:
		return 0.0
	var i := _at(s)
	return lerpf(_bend[i], _bend[i + 1], clampf((s - _cum[i]) / maxf(_cum[i + 1] - _cum[i], 0.001), 0.0, 1.0))


## The metres along it nearest to a place, not further than a little way on from where it was.
func seek(x: float, z: float, was: float) -> float:
	var p := Vector2(x - ox, z - oz)
	var best := INF
	var at := was
	for i in range(_at(was - 2.0), _pts.size() - 1):
		if _cum[i] > was + 8.0:
			break
		var a := _pts[i]
		var ab := _pts[i + 1] - a
		var f := (p - a).dot(ab) / maxf(ab.length_squared(), 1e-6)
		if i > 0:
			f = maxf(f, 0.0)
		if i < _pts.size() - 2:
			f = minf(f, 1.0)
		var d := p.distance_squared_to(a + ab * f)
		if d < best:
			best = d
			at = _cum[i] + ab.length() * f
	return at


## Metres that a place lies to the right of it, at s.
func beside(x: float, z: float, s: float) -> float:
	var t := direction(s)
	return (Vector2(x - ox, z - oz) - point(s)).dot(Vector2(-t.y, t.x))


## Whether s is in the junction itself, not on the road before or after it.
func inside(s: float) -> bool:
	return s > lead - mouth_in and s < length - (trail - mouth_out)


## Puts a road cursor where s is, so that whoever asks about the road gets an answer that makes sense: exact on the
## roads, and somewhere on the way to or from the node inside the junction.
func place(cursor: RoadCursor, s: float) -> void:
	var enters := lead - mouth_in
	var leaves := length - (trail - mouth_out)
	var middle := (enters + leaves) * 0.5
	if s < middle:
		if cursor.roads.roads.has(from):
			cursor.key = from
			cursor.forward = from_forward
			var back := lead - s if s < enters else mouth_in * (middle - s) / maxf(middle - enters, 0.1)
			cursor.idx = 0.0
			cursor.set_along(maxf(cursor.length() - back, 0.0) if from_forward else minf(back, cursor.length()))
	elif cursor.roads.roads.has(to):
		cursor.key = to
		cursor.forward = to_forward
		var on := trail - (length - s) if s > leaves else mouth_out * (s - middle) / maxf(leaves - middle, 0.1)
		cursor.idx = 0.0
		cursor.set_along(on if to_forward else maxf(cursor.length() - on, 0.0))


## How far along another way whoever takes it has to be, tail and all, until it is no longer in the way of somebody who
## takes this one, when their middles must stay so many metres apart: 0 if the two never meet.
func clear_of(other: TurnWay, apart: float) -> float:
	var off := Vector2(ox - other.ox, oz - other.oz)
	var mine := PackedVector2Array()
	for k in ceili(length / 1.5) + 1:
		mine.append(point(minf(k * 1.5, length)) + off)
	var from_s := -1.0
	var to_s := 0.0
	for k in ceili(other.length / 1.5) + 1:
		var s := minf(k * 1.5, other.length)
		var p := other.point(s)
		for i in mine.size() - 1:
			if Geometry2D.get_closest_point_to_segment(p, mine[i], mine[i + 1]).distance_to(p) < apart:
				if from_s < 0.0:
					from_s = s
					if other.direction(s).dot((mine[i + 1] - mine[i]).normalized()) > 0.7:
						return s + 4.0 # from here on they go the same way, one behind the other
				to_s = s + 1.5
				break
	return to_s
