class_name RoadCursor
extends RefCounted
## A position on the road network that can be moved along it, choosing a way
## through each junction. Used by autodrive, traffic and route guidance.

const STEP := 6.0 # metres between road points
const TOWN_LIMIT := 50.0

## 1 to drive on the right, -1 on the left.
static var side := 1.0

var roads: RoadStreamer
var key := Vector3i.ZERO
var forward := true
var idx := 0.0
var choices: Dictionary = {} # node id -> [key, forward]; shared with look-ahead copies
var plan: Dictionary = {} # the same, for a route being followed; wins over choices and is kept when re-seated
var wander := 0.0 # 0 always takes the straightest way on, 1 picks freely
var seed_value := 0
var turned_back := false
var long := false # something long: keep off tracks, narrow lanes and sharp corners where there is a choice
var lane := -1 # the lane kept to, counted from the middle of the road; -1 for the one nearest the edge
var beside := 0.0 # where seat() found it, metres from the middle towards its own edge
var joined := false # the last road began where lanes part or come together, not at a junction to slow down for


func valid() -> bool:
	return roads != null and roads.roads.has(key)


func copy() -> RoadCursor:
	var c := RoadCursor.new()
	c.roads = roads
	c.key = key
	c.forward = forward
	c.idx = idx
	c.choices = choices
	c.plan = plan
	c.wander = wander
	c.seed_value = seed_value
	c.long = long
	c.lane = lane
	return c


func data() -> Dictionary:
	return roads.roads[key]["data"]


func count() -> int:
	return int(roads.roads[key]["n"])


func half_width() -> float:
	return float(data()["half_width"])


func speed_limit() -> float:
	return limit_at(data(), idx, along(), length())


## Whether this point is in a village, a town or a city, or on the road out of one while houses still stand along it.
func built_up() -> bool:
	return place_at(data(), idx, along(), length())


## The limit at a point of a road, whoever asks: display, signs, traffic and autodrive all go by this.
static func limit_at(d: Dictionary, at: float, metres: float, long: float) -> float:
	var limit := float(d["speed_limit"])
	return minf(limit, TOWN_LIMIT) if place_at(d, at, metres, long) else limit


static func place_at(d: Dictionary, at: float, metres: float, long: float) -> bool:
	var b: PackedByteArray = d["built"]
	var place := b[clampi(int(at + 0.5), 0, b.size() - 1)]
	return place >= 1 and place <= 3 or metres < float(d["town_a"]) or long - metres < float(d["town_b"])


func kind() -> int:
	return int(data()["kind"])


func lanes() -> int:
	return int(data()["lanes"])


## The lane kept to, always a real one.
func lane_index() -> int:
	var n := lanes()
	return n - 1 if lane < 0 else mini(lane, n - 1)


## A lane as a distance to the right of the centre line. Lane 0 is nearest the middle;
## -1 is the one being kept to.
func lane_offset(i: int = -1) -> float:
	return lane_of(data(), lane if i < 0 else i)


## The same for the data of any road, as WorldGen.get_road() gives it.
static func lane_of(d: Dictionary, i: int = -1) -> float:
	if int(d["cls"]) == 2:
		return side * float(d["half_width"]) * 0.46
	var many := int(d["lanes"])
	if i < 0 or i >= many:
		i = many - 1
	if bool(d["one_way"]):
		return side * float(d["lane_width"]) * (i + 0.5 - many * 0.5)
	return side * (float(d["median"]) * 0.5 + float(d["lane_width"]) * (i + 0.5))


func road_class() -> int:
	return int(data()["cls"])


## Position in scene coordinates, on the centre line. The road runs in a smooth
## curve through its points, the same curve the ground under the wheels is made from.
func point() -> Vector3:
	var d := data()
	var pts: PackedFloat64Array = d["points"]
	var ys: PackedFloat32Array = d["y"]
	var n := ys.size()
	var i := clampi(int(floor(idx)), 0, n - 2)
	var t := clampf(idx - i, 0.0, 1.0)
	var h := maxi(i - 1, 0)
	var k := mini(i + 2, n - 1)
	var x: float = cubic_interpolate(pts[i * 2], pts[i * 2 + 2], pts[h * 2], pts[k * 2], t)
	var z: float = cubic_interpolate(pts[i * 2 + 1], pts[i * 2 + 3], pts[h * 2 + 1], pts[k * 2 + 1], t)
	return Vector3(x - roads.world.origin_x, cubic_interpolate(ys[i], ys[i + 1], ys[h], ys[k], t), z - roads.world.origin_z)


## Direction of travel, level with the ground (not following the slope).
func tangent() -> Vector3:
	var d := data()
	var pts: PackedFloat64Array = d["points"]
	var n := pts.size() / 2
	var i := clampi(int(floor(idx)), 0, n - 2)
	var t := clampf(idx - i, 0.0, 1.0)
	var h := maxi(i - 1, 0)
	var k := mini(i + 2, n - 1)
	var w0 := -0.5 + 2.0 * t - 1.5 * t * t
	var w1 := -5.0 * t + 4.5 * t * t
	var w2 := 0.5 + 4.0 * t - 4.5 * t * t
	var w3 := -t + 1.5 * t * t
	var v := Vector3(pts[h * 2] * w0 + pts[i * 2] * w1 + pts[i * 2 + 2] * w2 + pts[k * 2] * w3, 0.0, pts[h * 2 + 1] * w0 + pts[i * 2 + 1] * w1 + pts[i * 2 + 3] * w2 + pts[k * 2 + 1] * w3).normalized()
	return v if forward else -v


func grade() -> float:
	var ys: PackedFloat32Array = data()["y"]
	var cum := lengths()
	var i := clampi(int(floor(idx)), 0, ys.size() - 2)
	var g := (ys[i + 1] - ys[i]) / maxf(cum[i + 1] - cum[i], 0.5)
	return g if forward else -g


## Metres along the road to each of its points. Points are about STEP apart on the
## open road but closer on tight bends, so real distances are measured, not counted.
func lengths() -> PackedFloat32Array:
	if not valid():
		return PackedFloat32Array([0.0, 0.0]) # the road has just been unloaded
	var r: Dictionary = roads.roads[key]
	if r.has("cum"):
		return r["cum"]
	var pts: PackedFloat64Array = r["data"]["points"]
	var n := pts.size() / 2
	var cum := PackedFloat32Array()
	cum.resize(n)
	var total := 0.0
	for i in range(1, n):
		total += Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1]).length()
		cum[i] = total
	r["cum"] = cum
	return cum


## Metres from the start of the road.
func along() -> float:
	var cum := lengths()
	var i := clampi(int(floor(idx)), 0, cum.size() - 2)
	return lerpf(cum[i], cum[i + 1], clampf(idx - i, 0.0, 1.0))


func set_along(metres: float) -> void:
	var cum := lengths()
	var n := cum.size()
	var i := clampi(int(floor(idx)), 0, n - 2)
	while i < n - 2 and cum[i + 1] < metres:
		i += 1
	while i > 0 and cum[i] > metres:
		i -= 1
	idx = clampf(i + (metres - cum[i]) / maxf(cum[i + 1] - cum[i], 0.001), 0.0, float(n - 1))


func length() -> float:
	var cum := lengths()
	return cum[cum.size() - 1]


func bank() -> float:
	var b: PackedFloat32Array = data()["bank"]
	var i := clampi(int(floor(idx)), 0, b.size() - 2)
	var here := lerpf(b[i], b[i + 1], clampf(idx - i, 0.0, 1.0))
	return here if forward else -here


func on_bridge() -> bool:
	var b: PackedByteArray = data()["bridge"]
	return b[clampi(int(round(idx)), 0, b.size() - 1)] == 1


## Point in the lane: offset to the right of the direction of travel.
func lane_point(offset: float) -> Vector3:
	var t := tangent()
	var p := point()
	var right := Vector3(-t.z, 0.0, t.x)
	p += right * offset
	p.y += bank() * offset
	return p


## Distance to the junction ahead, in metres.
func to_junction() -> float:
	var s := along()
	return (length() - s) if forward else s


## The node this position is heading for.
func junction_ahead() -> Vector3i:
	return data()["b_node" if forward else "a_node"]


## Moves along the road. Returns false if the road data ran out.
func advance(metres: float) -> bool:
	var guard := 0
	while metres > 0.0 and guard < 8:
		guard += 1
		if not valid():
			return false
		var s := along()
		var room := (length() - s) if forward else s
		if metres <= room:
			set_along(s + metres if forward else s - metres)
			return true
		metres -= room
		if not _take_junction():
			return false
	return true


## Whether all the roads that meet at a node are on hand.
func knows(node: Vector3i) -> bool:
	return roads.nodes.has(node) and roads.roads_at(node).size() == (roads.nodes[node].get("arms", []) as Array).size()


## The way on from the junction ahead, as [key, forward], or [] where the road data runs out.
func next_road() -> Array:
	var c := copy()
	return [c.key, c.forward] if c._take_junction() else []


## Whether lanes only part or come together ahead, with no junction to stop at.
func joins_ahead() -> bool:
	return int((roads.nodes.get(junction_ahead(), {}) as Dictionary).get("control", 0)) == RoadStreamer.MERGE


## The lane that leads the right way on a motorway, or -1 when any will do.
func wanted_lane() -> int:
	if kind() != 2 or to_junction() > 70.0 + speed_limit() * 2.4:
		return -1
	var next := next_road()
	return lanes() - 1 if not next.is_empty() and int(roads.roads[next[0]]["data"]["kind"]) != 2 else -1


## Whether a road is wide enough for lorries and buses: not the lanes of a village, nor its narrow streets, nor
## a bend that none of them gets round.
static func fits_long(d: Dictionary) -> bool:
	if float(d.get("tightest", 1000.0)) < 14.0:
		return false
	match int(d["kind"]):
		0:
			return int(d["cls"]) < 2
		1:
			return int(d["rank"]) < 4 and float(d["lane_width"]) >= 2.95
	return int(d["kind"]) != 4


## Whether a road may be entered at one of its ends by those who keep to this side.
static func may_enter(d: Dictionary, starts: bool) -> bool:
	return not bool(d["one_way"]) or starts == (side > 0.0)


func _take_junction() -> bool:
	var node := junction_ahead()
	var join := joins_ahead()
	var pick: Array = plan.get(node, choices.get(node, []))
	if not pick.is_empty() and pick[0] == key and plan.has(node):
		# The route turns back here.
		idx = float(count() - 1) if forward else 0.0
		forward = not forward
		turned_back = true
		joined = false
		return true
	if pick.is_empty() or pick[0] == key or not roads.roads.has(pick[0]):
		var dir_in := tangent()
		var options := roads.roads_at(node)
		var best_score := -9.0
		pick = []
		var h := hash(Vector4i(node.x, node.y, node.z, seed_value))
		for o: Array in options:
			var k: Vector3i = o[0]
			var d: Dictionary = roads.roads[k]["data"]
			if k == key or not may_enter(d, o[1]):
				continue
			var probe := RoadCursor.new()
			probe.roads = roads
			probe.key = k
			probe.forward = o[1]
			probe.idx = minf(3.0, float(roads.roads[k]["n"]) - 1.0) if o[1] else maxf(float(roads.roads[k]["n"]) - 4.0, 0.0)
			var straight := probe.tangent().dot(dir_in)
			if join and straight < 0.3:
				continue # the other carriageway
			var score := straight
			if wander > 0.0:
				score = lerpf(straight, float(hash(Vector2i(h, k.x * 7 + k.y * 13 + k.z)) % 1000) / 500.0 - 1.0, wander)
				# Most of the traffic in a town keeps to its main streets.
				score -= 0.12 * maxf(0.0, float(int(roads.roads[k]["data"]["rank"]) - int(data()["rank"])))
			# Prefer not to leave a main road for a track.
			score -= 0.25 * maxf(0.0, float(int(d["cls"]) - road_class()))
			# Nor to go where the only way is back.
			var end: Dictionary = roads.nodes.get(d["b_node" if o[1] else "a_node"], {})
			if bool(end.get("dead_end", false)):
				score -= 0.7
			if join and int(d["kind"]) == 3:
				score -= 0.55 if float(d["speed_limit"]) > 60.0 else 0.8 # most stay on the motorway, and few stop at services
			if long and int(d["kind"]) != 3:
				score -= (0.0 if fits_long(d) else 4.0) + (0.6 if straight < -0.35 else 0.0)
			if score > best_score:
				best_score = score
				pick = [k, o[1]]
		var whole := knows(node)
		if pick.is_empty() and (not whole or join or bool(data()["one_way"])):
			return false # its roads are not there yet: that does not make it a dead end
		if pick.is_empty():
			# Dead end: go to the very end, then turn round.
			idx = float(count() - 1) if forward else 0.0
			forward = not forward
			turned_back = true
			return true
		if whole:
			choices[node] = pick # with roads still missing it could be another one a moment later
	var was := kind()
	key = pick[0]
	forward = pick[1]
	idx = 0.0 if forward else float(count() - 1)
	joined = join
	if not (join and was == 2 and kind() == 2):
		lane = -1
	return true


## Pulls the cursor to the point on its road nearest a scene position.
## Returns the sideways distance (positive to the right of travel), or INF when lost.
func follow(pos: Vector3) -> float:
	if not valid():
		return INF
	var d := data()
	var pts: PackedFloat64Array = d["points"]
	var n := pts.size() / 2
	var wx := pos.x + roads.world.origin_x
	var wz := pos.z + roads.world.origin_z
	var i0 := clampi(int(floor(idx)) - 3, 0, n - 2)
	var i1 := clampi(int(floor(idx)) + 8, 0, n - 2)
	var best := INF
	var best_idx := idx
	var best_lat := 0.0
	for i in range(i0, i1 + 1):
		var ax := pts[i * 2]
		var az := pts[i * 2 + 1]
		var dx := pts[i * 2 + 2] - ax
		var dz := pts[i * 2 + 3] - az
		var t := clampf(((wx - ax) * dx + (wz - az) * dz) / (dx * dx + dz * dz + 0.000001), 0.0, 1.0)
		var px := ax + dx * t - wx
		var pz := az + dz * t - wz
		var d2 := px * px + pz * pz
		if d2 < best:
			best = d2
			best_idx = i + t
			var l := sqrt(dx * dx + dz * dz) + 0.000001
			best_lat = (-px) * (-dz / l) + (-pz) * (dx / l)
	idx = best_idx
	# Passed the end of this road: carry on into the next.
	if (forward and idx >= n - 1.001) or (not forward and idx <= 0.001):
		if best > 9.0:
			if not _take_junction():
				return best_lat if forward else -best_lat
			return follow(pos) if valid() and best < 2500.0 and not turned_back else 0.0
	return best_lat if forward else -best_lat


## Places the cursor on the road nearest a scene position, facing the given way.
func seat(pos: Vector3, facing: Vector3, max_dist: float = 80.0) -> bool:
	var hit := roads.gen.road_under(pos, facing, roads.world.origin_x, roads.world.origin_z, max_dist)
	if not hit.get("found", false):
		return false
	var k: Vector3i = hit["key"]
	if not roads.roads.has(k):
		return false
	key = k
	idx = float(hit["index"]) + float(hit["t"])
	forward = facing.dot(Vector3(float(hit["tx"]), 0.0, float(hit["tz"]))) >= 0.0
	if bool(data()["one_way"]):
		forward = side > 0.0
	choices.clear()
	turned_back = false
	joined = false
	lane = -1
	beside = float(hit["lateral"]) * (1.0 if forward else -1.0) * side
	return true


## After seat(): on a motorway keeps to the lane it was found in.
func take_lane() -> void:
	if kind() == 2:
		lane = clampi(int(floor((beside - float(data()["median"]) * 0.5) / float(data()["lane_width"]))), 0, lanes() - 1)
