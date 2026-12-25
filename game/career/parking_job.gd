class_name ParkingJob
extends Job
## A parking challenge: a place to stand in, a clock, and as few touches as can be. Tried again as often as one likes.

const KINDS := {
	"bay": {"name": "Bay parking", "par": 22.0, "about": "Drive into the space, nose first."},
	"reverse": {"name": "Reverse into a bay", "par": 32.0, "about": "Back into the space."},
	"parallel": {"name": "Parallel parking", "par": 38.0, "about": "Between two cars at the side of the road."},
	"dock": {"name": "Loading dock", "par": 55.0, "about": "Back up to the door, straight and close."},
}

var goal := Transform3D.IDENTITY
var room := Vector2.ZERO
var from := Transform3D.IDENTITY
var touches := 0
var best := 0.0
var eased := false # the view from above or the guide helped
var _anchor := Vector2.ZERO
var _count_down := 0.0
var _last_touch := -9.0
var _cars: Array = []
var _shown_score := {}
var _ran := 0.0


## Places for a challenge near here, on a thread: {trade, kind, title, line, x, z, away, goal (yaw), ...}.
static func find(link: WorldLink, x: float, z: float, long: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var docks := long > 6.5
	for f: Dictionary in link.places.facilities_near(x, z, 6000.0, ["depot"] if docks else ["parking", "services"]):
		var list: Array = f.get("bays" if docks else "spaces", [])
		if list.is_empty():
			continue
		var pick: Dictionary = list[absi(hash(f["id"])) % list.size()]
		for kind: String in (["dock"] if docks else ["bay", "reverse"]):
			out.append({"trade": "parking", "kind": kind, "title": KINDS[kind]["name"], "line": f["name"], "about": KINDS[kind]["about"], "place": pick, "x": f["x"], "z": f["z"], "away": f["dist"], "facility": f["id"], "seed": hash([f["id"], kind]), "icon": "parking", "km": 0.0, "pay": 0})
		if out.size() >= 4:
			break
	return out


func _plan() -> void:
	trade = "parking"
	icon = "parking"
	steps.append({"do": "call", "line": KINDS[kind]["about"]})


func begin() -> void:
	at = 0
	line = String(KINDS[kind]["about"])
	_set_out()
	again()
	duty.vehicle.body_entered.connect(_touched)


func _set_out() -> void:
	var v := duty.vehicle
	var long := float(v.spec["length"])
	var wide := float(v.spec["width"])
	if kind == "parallel":
		_beside_the_road(long, wide)
		return
	var p: Dictionary = offer["place"]
	var yaw := float(p["yaw"])
	var nose := Vector3(sin(yaw), 0.0, cos(yaw))
	var across := Vector3(-nose.z, 0.0, nose.x)
	var mid := duty.link.scene(float(p["x"]), float(p["z"]))
	if kind == "dock":
		var b := bay_place(p, long, wide)
		goal = b["xform"]
		room = b["room"]
		var out_at := goal.origin + nose * (long + 9.0) + across * 7.0
		from = _on_ground(out_at, (nose + across * 0.9).normalized())
		return
	room = Vector2(float(p["w"]), float(p["d"]))
	# Spaces are entered from behind: that is where the lane is.
	goal = _on_ground(mid, nose if kind == "bay" else -nose)
	var lane := mid - nose * (room.y * 0.5 + 3.0)
	from = _on_ground(lane - across * 10.0, across)
	for side: float in [-1.0, 1.0]:
		_stand_car(mid + across * side * room.x, nose if absi(hash([offer["seed"], side])) % 2 == 0 else -nose)


## Cars that the town parked where the challenge needs room go away. The town comes in bit by bit, so this looks again.
func _make_room() -> void:
	var t: Traffic = duty.world.traffic
	if t == null:
		return
	var way := from.origin - goal.origin
	for car: TrafficCar in t.cars.duplicate():
		if car.temporary or _cars.has(car) or not is_instance_valid(car):
			continue
		var p := car.global_position - goal.origin
		var along := clampf(p.dot(way) / maxf(way.length_squared(), 1.0), 0.0, 1.0)
		var free := room.y * 0.5 + 2.6 if kind == "parallel" else room.x * 1.5 + 0.4
		if p.length() < free or along > 0.0 and (p - way * along).length() < 2.6:
			t.remove(car)
			if duty.world.towns != null:
				duty.world.towns.set("parked_count", int(duty.world.towns.get("parked_count")) - 1)


var _look_wait := 0.0


func _beside_the_road(long: float, wide: float) -> void:
	var c := duty.nav.cursor.copy()
	c.advance(30.0)
	var fwd := c.tangent()
	var shift := RoadCursor.side * WorldLink.kerb_shift(c, wide)
	var gap := long * 1.5 + 0.4
	goal = _on_ground(c.lane_point(shift), fwd)
	room = Vector2(wide + 0.55, gap)
	var back := c.copy()
	back.advance(-0.0)
	from = _on_ground(c.lane_point(shift - RoadCursor.side * (wide + 0.9)) - fwd * (gap + 7.0), fwd)
	_stand_car(goal.origin + fwd * (gap * 0.5 + 2.35), fwd)
	_stand_car(goal.origin - fwd * (gap * 0.5 + 2.35), fwd)


func _on_ground(p: Vector3, fwd: Vector3) -> Transform3D:
	p.y = duty.world.ground_at(p) + 0.1
	return Transform3D(Basis.looking_at(fwd, Vector3.UP), p)


func _stand_car(p: Vector3, fwd: Vector3) -> void:
	var t: Traffic = duty.world.traffic
	if t == null:
		return
	var w := duty.link.world_xz(p)
	_cars.append(t.add_parked(Vector3(w.x, duty.world.ground_at(p), w.y), fwd, fposmod(float(hash([offer["seed"], _cars.size()])) * 0.000131, 0.94)))


## Back to the beginning for another go.
func again() -> void:
	time = 0.0
	touches = 0
	eased = false
	_shown_score = {}
	_count_down = 0.8
	_wait = 0.0
	_ran = 0.0
	_anchor = duty.link.world_xz(goal.origin)
	duty.put(from)


func _touched(_body: Node) -> void:
	if _ran > 0.6 and _ran - _last_touch > 0.8:
		_last_touch = _ran
		touches += 1
		duty.say("Touched! %s" % DriveScore.times(touches).capitalize(), 2.0)


func _during(_s: Dictionary, dt: float) -> bool:
	# The world may have moved under it.
	goal.origin.x = _anchor.x - duty.world.origin_x
	goal.origin.z = _anchor.y - duty.world.origin_z
	_look_wait -= dt
	if _look_wait <= 0.0 and _shown_score.is_empty():
		_look_wait = 0.5
		_make_room()
	var v := duty.vehicle
	duty.guide.mark(goal, room, kind != "parallel")
	var c := ParkingJudge.compare(v.global_transform, goal)
	var far := v.global_position.distance_to(goal.origin)
	duty.docking = {"c": c, "far": far, "body": v, "goal": goal, "room": room, "wall": kind == "dock"}
	if duty._on_top():
		eased = true
	if not _shown_score.is_empty():
		duty.offer_help("again", "Try again")
		if far > 14.0:
			_away_now()
		return false
	_ran += dt
	if _count_down > 0.0:
		_count_down -= dt
	elif absf(v.speed) > 0.2 or time > 0.0:
		time += dt
	if far > 60.0:
		call_off("Parking challenge ended", false)
		return false
	duty.offer_help("park", "Give up")
	var size := Vector2(float(v.spec["width"]), float(v.spec["length"]))
	var good := ParkingJudge.inside(c, size, room, 0.15) and absf(float(c["angle"])) < 12.0
	duty.guide.set_good(good)
	_wait = _wait + dt if good and _still > 0.0 else 0.0
	if _wait > 1.1:
		_scored(c)
	return false


func park_for_me() -> void:
	call_off("Parking challenge ended", false)


func _scored(c: Dictionary) -> void:
	var exact := ParkingJudge.accuracy(c, 1.1 if kind != "parallel" else 1.6)
	var points := ParkingJudge.points(exact, time, float(KINDS[kind]["par"]), touches, eased)
	var m := ParkingJudge.medal(points)
	var id := "%s:%s" % [kind, Economy.category_of(duty.vehicle.spec_id)]
	var record := duty.acts.parking_best("%s:%s" % [str(offer.get("facility", "road")), id], points)
	var worth := duty.career.medal(id, m, points) if duty.career != null else 0
	if worth > 0:
		duty.career.earn(worth, "%s: %s" % [title, ParkingJudge.MEDALS[m].to_lower()])
		duty.career.save()
	_shown_score = {"trade": "parking", "title": title, "stars": points / 20.0, "points": points, "medal": m, "level": 0, "paid": worth > 0, "xp": 0, "total": worth, "time": time, "km": 0.0,
		"words": [["%d of 100 points" % roundi(points), m > 0], ["%.1f s" % time, time < float(KINDS[kind]["par"]) * 1.4], ["%.2f m off, %.1f° out of line" % [float(c["off"]), absf(float(c["angle"]))], exact > 70.0], ["Not touched" if touches == 0 else "Touched %s" % DriveScore.times(touches), touches == 0]] + ([["Best so far", true]] if record else []),
		"lines": [["Medal", worth]] if worth > 0 else []}
	duty.result = _shown_score
	duty.result_left = 20.0
	duty.sound("cash" if worth > 0 else "chime", 0.7)
	duty.say("%s: %d points" % [ParkingJudge.MEDALS[m], roundi(points)], 4.0)


func _away_now() -> void:
	over = true
	finished.emit({})


func tidy() -> void:
	super()
	if duty.vehicle != null and is_instance_valid(duty.vehicle) and duty.vehicle.body_entered.is_connected(_touched):
		duty.vehicle.body_entered.disconnect(_touched)
	for car: Variant in _cars:
		if is_instance_valid(car):
			# Left standing: the traffic takes it away once it is far behind.
			(car as TrafficCar).temporary = true
	_cars.clear()


func time_left() -> Variant:
	return "%.1f s" % time


func card() -> Dictionary:
	var c := super()
	if not c.is_empty():
		c["share"] = -1.0
	return c
