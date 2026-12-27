class_name Job
extends RefCounted
## One job: a line of steps carried out one after the other, a judgement of how it was driven, and pay.
## Taxi, truck, bus and delivery jobs are made of the same steps; each kind fills in what is its own.
##
## A step: {do, spot, line, ...}. What can be done:
##   via      pass by a place without stopping
##   stop     stand at the side of the road beside a spot
##   board    the people waiting get in
##   leave    those on board get out
##   wait     stand still for some seconds (loading), with a bar: seconds, sound
##   call     whatever the kind of job wants: it goes on when _during() returns true
##   dock     stand in a marked bay, tail first
##   hitch    pick up a trailer that waits in a bay
##   unhitch  leave it there

signal finished(summary: Dictionary)

const NEAR := 230.0 # metres from which the place to stop is shown
const STILL := 0.45 # m/s that count as standing
const LUGGAGE := {"do": "wait", "seconds": 2.6, "line": "Luggage", "sound": "load_open", "moving": "Stand still for the luggage"}
const KEPT := ["allowed", "clock_on", "bonus", "wish", "driven", "pay", "km"] # what goes on file with a job in hand

var duty: Duty
var offer := {}
var trade := "taxi"
var kind := ""
var title := ""
var icon := "taxi"
var line := ""
var profile := "car"
var pay := 0
var pay_name := "Pay"
var km := 0.0 # of the work itself, by road
var tips := false
var steps: Array[Dictionary] = []
var at := -1
var score := DriveScore.new()
var time := 0.0
var allowed := 0.0 # seconds from the start of the clock; 0 means no hurry
var clock_on := false # the time that counts has begun
var helped := false
var over := false
var bonus := 0
var bonus_name := "Extra"
var wish := 0 # -1 not kept, 1 kept, 0 none
var riders: Array[Rider] = []
var driven := 0.0 # metres with the load, on the way that is paid for
var safe := {} # how things stood at the last point from which the job can be gone on with: {at, line, job, own}

var _still := 0.0
var _asked := 0.0 # seconds until the way is asked for again
var _tries := 0
var _kerb := {}
var _room_wait := 0.0
var _yard_wait := 0.0
var _wait := 0.0
var _told := ""
var _begun := false
var _moved := Vector2.ZERO
var _leg_km := 0.0
var _safe_wait := 0.0
var dare := {} # something agreed on the way: {kind: quick or gentle, until, pay, care}
var _dare_at := -1.0 # how far along the way the question comes; below zero there is none


## Sets up from an offer. Called once by Duty before the first step.
func prepare(d: Duty, from: Dictionary) -> void:
	duty = d
	offer = from
	score.link = d.link
	score.noticed.connect(_on_noticed)
	trade = from["trade"]
	kind = from.get("kind", "")
	title = from.get("title", "Job")
	icon = (Economy.TRADES.get(trade, {}) as Dictionary).get("icon", "parking")
	pay = int(from.get("pay", 0))
	km = float(from.get("km", 1.0))
	_plan()
	_plan_dare()


# --- Something that comes up on the way ---

## Now and then the customer has another wish half way. Yes earns a little more if it is kept; if not, or for a no,
## nothing is lost.
func _plan_dare() -> void:
	if not trade in ["taxi", "delivery", "truck"] or km < 2.0 or offer.has("story") or kind in ["sights", "clinic", "errand"] or String(offer.get("wish", "")) != "":
		return
	var n := absi(hash(["dare", offer.get("seed", 0)]))
	if n % 100 < 28:
		_dare_at = 0.22 + 0.2 * float((n / 100) % 100) / 100.0


func _dare(way_left: float) -> void:
	_dare_at = -1.0
	if way_left < 900.0:
		return
	var extra := maxi(roundi(pay * 0.14 / 5.0) * 5, 15)
	var who := String(offer.get("who", "")) if trade == "taxi" else String((offer.get("contact", {}) as Dictionary).get("who", "The customer"))
	var gentle := float(offer.get("fragile", 1.0)) > 1.4 or absi(hash(offer.get("seed", 0))) % 3 == 0
	var d := {"kind": "gentle" if gentle else "quick", "pay": extra}
	var line_now := ""
	if gentle:
		d["harsh"] = _harsh()
		line_now = "“Could you drive the rest very gently?”" if trade == "taxi" else "“Between us: it breaks easily. Gently from here?”"
	else:
		var long := WorldLink.drive_time(way_left / 1000.0, trade == "truck") * (1.02 if trade != "truck" else 1.15) + 20.0
		d["long"] = long
		line_now = "“Could you make it in %d minutes?”" % ceili(long / 60.0)
		d["long"] = ceili(long / 60.0) * 60.0
	duty.ask_on_the_way({"dare": d, "id": "dare", "title": "%s asks" % who, "icon": icon, "line": line_now, "pay": extra, "km": way_left / 1000.0, "away": 0.0, "far": "Said yes and not managed? Then nothing changes.", "yes": "Gladly", "no": "Better not"})


func _harsh() -> int:
	var n := 0
	for what: String in score.harsh:
		n += int(score.harsh[what])
	return n


func dare_taken(d: Dictionary) -> void:
	dare = d
	if d["kind"] == "quick":
		dare["until"] = time + float(d["long"])


func _dare_kept() -> bool:
	return float(dare.get("there", time)) <= float(dare.get("until", 0.0)) if dare["kind"] == "quick" else _harsh() <= int(dare.get("harsh", 0)) and score.knocks <= 0.0


## For each kind of job: puts the steps together.
func _plan() -> void:
	pass


func begin() -> void:
	next()


func step() -> Dictionary:
	return steps[at] if at >= 0 and at < steps.size() else {}


func next() -> void:
	var done := step()
	if not done.is_empty():
		if done["do"] == "stop" and dare.get("kind", "") == "quick" and not dare.has("there"):
			dare["there"] = time
		_ended(done)
	at += 1
	_enter()


## Begins the step it is at.
func _enter() -> void:
	_still = 0.0
	_tries = 0
	_asked = 0.0
	_kerb = {}
	_wait = 0.0
	_told = ""
	_begun = false
	duty.guide.clear()
	if at < steps.size():
		duty.halt({} if steps[at]["do"] in ["via", "stop"] else {"stay": true})
	if at >= steps.size():
		complete()
		return
	var s := step()
	line = String(s.get("line", ""))
	_started(s)
	if s["do"] in ["via", "stop"] and s.has("spot"):
		_go(s["spot"])
		_note()


## What there is to say when the job is taken: whoever gives it, or what is special about this kind the first time.
func opening() -> String:
	var hint := Kinds.text(kind, "hint")
	if hint != "" and duty.career != null and duty.career.first("hint_" + kind):
		return hint
	return String(offer.get("says", ""))


# --- Going on after a break ---

## Remembers how things stand. Only on the way somewhere: whoever stops half way through loading loads again.
func _note() -> void:
	_safe_wait = 4.0
	var now := {"at": at}
	for k: String in KEPT:
		now[k] = get(k)
	now["dare"] = dare.duplicate()
	safe = {"line": line, "job": now, "own": own()}


## For each kind of job: what else has to go on file, and taking it back.
func own() -> Dictionary:
	return {}


func take_own(_d: Dictionary) -> void:
	pass


## Goes on where HeldJob says that it was left. Called after prepare(), in place of begin().
func go_on(kept: Dictionary) -> void:
	var was: Dictionary = kept["job"]
	for k: String in KEPT + ["time", "helped"]:
		var v: Variant = was.get(k)
		match typeof(get(k)):
			TYPE_BOOL:
				set(k, v if v is bool else false)
			TYPE_INT:
				set(k, int(Career._num(v, float(get(k)))))
			TYPE_FLOAT:
				set(k, Career._num(v, float(get(k))))
	score.take(kept["score"])
	_dare_at = -1.0
	if was.get("dare") is Dictionary and (was["dare"] as Dictionary).get("kind", "") in ["quick", "gentle"]:
		dare = {"kind": was["dare"]["kind"], "pay": clampi(int(Career._num(was["dare"].get("pay"), 0.0)), 0, pay), "until": Career._num(was["dare"].get("until"), 0.0), "harsh": int(Career._num(was["dare"].get("harsh"), 0.0))}
		if was["dare"].has("there"):
			dare["there"] = Career._num(was["dare"]["there"], 0.0)
	at = clampi(int(Career._num(was.get("at"), 0.0)), 0, steps.size() - 1)
	while at > 0 and not steps[at]["do"] in ["via", "stop"]:
		at -= 1
	var mine: Variant = JSON.to_native(kept.get("own"))
	take_own(mine if mine is Dictionary else {})
	_enter()


## For each kind of job: something of its own at the beginning and the end of a step.
func _started(_s: Dictionary) -> void:
	pass


func _ended(_s: Dictionary) -> void:
	pass


func _go(spot: Dictionary) -> void:
	_asked = 3.0
	duty.link.go(spot, profile)


# --- Every tick ---

func tick(dt: float) -> void:
	if over:
		return
	var v := duty.vehicle
	time += dt if clock_on else 0.0
	var before := score.metres
	score.tick(dt, v, duty.nav, duty.on_auto())
	if clock_on:
		driven += score.metres - before
	var s := step()
	if s.is_empty():
		return
	_still = _still + dt if absf(v.speed) < STILL and v.linear_velocity.length() < 0.9 else 0.0
	if _dare_at >= 0.0 and clock_on and s["do"] == "stop" and driven > km * 1000.0 * _dare_at and duty.nav.has_route and absf(v.speed) > 4.0:
		_dare(duty.nav.remaining)
	if s["do"] in ["via", "stop"]:
		_safe_wait -= dt
		if _safe_wait <= 0.0:
			_note()
	match String(s["do"]):
		"via":
			_via(s, dt)
		"stop":
			_stop(s, dt)
		"board":
			_board(s)
		"leave":
			_leave(s)
		"wait":
			_waiting(s, dt)
		"call":
			if _during(s, dt):
				next()
		"dock":
			_dock(s, dt)
		"hitch":
			_hitch(s, dt)
		"unhitch":
			_unhitch(s, dt)


## For "call" steps: true when it is done.
func _during(_s: Dictionary, _dt: float) -> bool:
	return true


func _far(spot: Dictionary) -> float:
	return duty.where().distance_to(Vector2(float(spot["x"]), float(spot["z"])))


## Keeps a way to the spot in the navigator, and gives up when there is none.
func _guide(spot: Dictionary, dt: float) -> bool:
	var nav := duty.nav
	if nav.has_route or nav.planning:
		if nav.has_route and _leg_km <= 0.0:
			_leg_km = (nav.remaining if nav.remaining > 0.0 else nav.route_length()) / 1000.0
			_way_known(_leg_km)
		return true
	_asked -= dt
	if _asked <= 0.0 and not nav.on_road:
		_asked = 1.0
		var w := duty.where()
		if duty.link.yard_at(w.x, w.y).is_empty(): # or not known yet, then it is asked again in a second
			return true
	elif _asked > 0.0:
		return true
	if _far(spot) > 90.0:
		if nav.failed != "":
			_tries += 1
		if _tries >= 4:
			return false
		_leg_km = 0.0
		_go(spot)
	return true


## For each kind of job: the way of this step has been worked out.
func _way_known(_km: float) -> void:
	pass


func _via(s: Dictionary, dt: float) -> void:
	if not _guide(s["spot"], dt):
		next() # it was only the scenery
	elif _far(s["spot"]) < float(s.get("reach", 90.0)):
		duty.nav.clear_route()
		next()


## Which way along the road of a spot the vehicle comes.
func _coming(spot: Dictionary) -> int:
	var nav := duty.nav
	if profile == "bus":
		# Its stop is on one side of the street, even if the way there first leads past it on the other.
		return 1 if int(spot["side"]) * RoadCursor.side > 0.0 else 0
	if nav.on_road and nav.cursor.key == spot["road"]:
		return 1 if nav.cursor.forward else 0
	if nav.has_route and not nav.route.is_empty() and nav.route[-1]["key"] == spot["road"]:
		return 1 if nav.route[-1]["forward"] else 0
	if not nav.has_route and _far(spot) < 60.0:
		# Close by, but the navigator takes the street next to it for its own: then the way the vehicle faces tells.
		var k := duty.link.kerb(spot, true, float(duty.vehicle.spec["width"]))
		if k["ready"]:
			return 1 if (k["fwd"] as Vector3).dot(-duty.vehicle.global_transform.basis.z) > 0.0 else 0
	return -1


func _stop(s: Dictionary, dt: float) -> void:
	var spot: Dictionary = s["spot"]
	if not _guide(spot, dt):
		call_off("There is no way there by road. Sorry!", false)
		return
	var v := duty.vehicle
	var far := _far(spot)
	if (s.get("yard", false) or WorldLink.GATED.has(spot.get("kind", ""))) and far < 130.0:
		# Whoever drives in through the gate has arrived, without a stop at the kerb.
		_yard_wait -= dt
		if _yard_wait <= 0.0:
			_yard_wait = 0.4
			var w := duty.where()
			if not duty.link.yard_at(w.x, w.y, -3.0).is_empty(): # well inside, not just along its fence on the way to the gate
				duty.nav.clear_route()
				next()
				return
	if far > NEAR + 60.0:
		if not _kerb.is_empty() and riders.is_empty():
			_kerb = {}
			duty.guide.clear()
		return
	var way := _coming(spot)
	if way < 0 and not _kerb.is_empty():
		way = int(_kerb.get("way", -1)) # beside a corner the navigator may take the next street for its own: the marked place stays
	if way < 0:
		return
	if _kerb.is_empty() or int(_kerb.get("way", -1)) != way:
		var k := duty.link.kerb(spot, way == 1, float(v.spec["width"]))
		if not k["ready"]:
			return
		k["way"] = way
		k["world"] = duty.link.world_xz(k["at"])
		_kerb = k
		var room := Vector2(float(v.spec["width"]) + 0.9, float(v.spec["length"]) + float(s.get("room", 5.0)))
		duty.guide.mark(_standing(k), room)
		_kerb_known(s, k)
	else:
		# The world may have moved under it.
		var w: Vector2 = _kerb["world"]
		_kerb["at"] = Vector3(w.x - duty.world.origin_x, (_kerb["at"] as Vector3).y, w.y - duty.world.origin_z)
	duty.halt({"key": spot["road"], "along": float(_kerb["along"]), "shift": float(_kerb["shift"])})
	_room_wait -= dt
	if _room_wait <= 0.0 and far > 6.0:
		# Room to pull in, too: cars appear along the street as one comes near.
		_room_wait = 0.5
		var half := (float(v.spec["length"]) + float(s.get("room", 5.0))) * 0.5
		var fwd: Vector3 = _kerb["fwd"]
		var at_kerb: Vector3 = _kerb["at"]
		# And room to pull out again, which takes a bus more than a taxi.
		duty.link.clear_parked(at_kerb - fwd * (half + 12.0), at_kerb + fwd * (half + maxf(3.0, float(v.spec["length"]) - 2.0)), float(v.spec["width"]) * 0.5 + 2.1)
	var c := ParkingJudge.compare(v.global_transform, _standing(_kerb), true)
	var long := float(s.get("room", 5.0)) * 0.5 + 3.0
	# Close behind a corner there may be no room to get right up to the kerb: autodrive would stand there for ever.
	var aside := 4.5 if _still > 4.0 and duty.on_auto() else 2.4
	var there := absf(float(c["ahead"])) < long and absf(float(c["side"])) < aside and absf(float(c["angle"])) < 40.0
	duty.guide.set_good(there)
	if there and _still > 0.5:
		s["gap"] = absf(float(c["side"]))
		s["ahead"] = float(c["ahead"])
		duty.nav.clear_route()
		next()
	elif _still > 2.5 and far < 22.0 and not there and _told != "closer":
		_told = "closer"
		duty.say("Stop inside the marked place" + (", a little further on" if float(c["ahead"]) < -long else (", a little further back" if float(c["ahead"]) > long else "")), 4.0)
	elif float(c["ahead"]) > 45.0 and absf(float(c["side"])) < 30.0 and duty.nav.cursor.key == spot["road"] and _told != "past" and v.speed > 3.0:
		_told = "past"
		duty.say("You have gone past. Turn round when you can.", 4.0)


## For each kind of job: the place to stop is in sight.
func _kerb_known(_s: Dictionary, _k: Dictionary) -> void:
	pass


static func _standing(k: Dictionary) -> Transform3D:
	return Transform3D(Basis.looking_at(k["fwd"], Vector3.UP), k["at"])


func _board(s: Dictionary) -> void:
	if not _begun:
		_begun = true
		WorldLink.doors(duty.visual(), String(WorldLink.door(duty.vehicle)["name"]), true)
		duty.door_sound(true)
		var i := 0
		for r in riders:
			r.board(duty.vehicle, WorldLink.door(duty.vehicle, i))
			i += 1
	var all := true
	for i in riders.size():
		var r := riders[i]
		if not is_instance_valid(r):
			continue
		all = all and r.riding()
		if r.state == Rider.WAITING:
			# The vehicle drove off without them. Back beside them, they try again.
			if _told != "behind":
				_told = "behind"
				duty.say("Somebody is still outside. Go back for them", 4.0)
			elif _still > 0.5 and r.global_position.distance_to(duty.vehicle.global_position) < 16.0:
				_told = ""
				r.board(duty.vehicle, WorldLink.door(duty.vehicle, i))
	line = String(s.get("line", ""))
	if _still <= 0.0 and duty.vehicle.speed > 1.5 and _told != "wait":
		_told = "wait"
		duty.say("Wait until everyone is in", 3.0)
	if all:
		_shut()
		next()


func _shut() -> void:
	WorldLink.doors(duty.visual(), "", false)
	duty.door_sound(false)


func _leave(_s: Dictionary) -> void:
	if not _begun:
		_begun = true
		WorldLink.doors(duty.visual(), String(WorldLink.door(duty.vehicle)["name"]), true)
		duty.door_sound(true)
		_wait = 1.6
		var i := 0
		for r in riders:
			if is_instance_valid(r):
				r.leave(duty.vehicle, WorldLink.door(duty.vehicle, i), _away(i))
			i += 1
	if duty.vehicle.linear_velocity.length() < 0.9:
		_wait -= duty.dt
	var out := true
	for r in riders:
		out = out and (not is_instance_valid(r) or r.outside())
	if _wait <= 0.0 and (out or _wait < -25.0):
		_shut()
		riders.clear()
		next()


## Off the road and along it for a bit.
func _away(i: int) -> Array[Vector3]:
	var v := duty.vehicle
	var side := RoadCursor.side
	var right := v.global_transform.basis.x * side
	var back := v.global_transform.basis.z
	var door: Vector3 = v.global_transform * (WorldLink.door(v, i)["step"] as Vector3)
	return [door + right * 1.6 + back * 0.4, door + right * (2.0 + i * 0.7) + back * (9.0 + i * 1.5)]


func _waiting(s: Dictionary, dt: float) -> void:
	if not _begun:
		_begun = true
		duty.sound(String(s.get("sound", "")), 0.6)
	if absf(duty.vehicle.speed) < 0.8:
		_wait += dt
	elif _told != "wait":
		_told = "wait"
		duty.say(String(s.get("moving", "Stand still for a moment")), 3.0)
	if _wait >= float(s["seconds"]):
		next()


# --- Yards: bays and trailers ---

## The place of a bay in the scene for something of a given length: {xform (the middle of it), room}.
func bay_place(bay: Dictionary, long: float, wide: float) -> Dictionary:
	return bay_at(duty, bay, long, wide)


static func bay_at(duty: Duty, bay: Dictionary, long: float, wide: float) -> Dictionary:
	var yaw := float(bay["yaw"])
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var tail := duty.link.scene(float(bay["x"]), float(bay["z"]))
	var mid := tail + fwd * (long * 0.5 + 0.35)
	mid.y = duty.world.ground_at(mid)
	return {"xform": Transform3D(Basis.looking_at(fwd, Vector3.UP), mid), "room": Vector2(maxf(wide + 0.9, 3.4), long + 1.0)}


func _dock(s: Dictionary, dt: float) -> void:
	var v := duty.vehicle
	var t: Node3D = duty.trailer()
	var body: Node3D = t if t != null else v
	var spec: Dictionary = t.get("spec") if t != null else v.spec
	var place := bay_place(s["bay"], float(spec["length"]), float(spec["width"]))
	var goal: Transform3D = place["xform"]
	var far := body.global_position.distance_to(goal.origin)
	if far > 160.0:
		duty.guide.clear()
		line = "Go back to %s" % String(s.get("name", "the yard"))
		return
	line = String(s.get("line", "Back into the marked bay"))
	duty.guide.mark(goal, place["room"])
	var c := ParkingJudge.compare(body.global_transform, goal)
	duty.docking = {"c": c, "far": far, "body": body, "goal": goal, "room": place["room"]}
	var right := absf(float(c["side"])) < 0.95 and absf(float(c["angle"])) < 7.0 and float(c["ahead"]) < 1.3 and float(c["ahead"]) > -0.9
	duty.guide.set_good(right)
	duty.offer_help("park", "Park it for me")
	_wait = _wait + dt if right and _still > 0.0 else 0.0
	if _wait > 0.9:
		s["exact"] = ParkingJudge.accuracy(c, 1.6)
		duty.docking = {}
		if not helped and float(s["exact"]) > 80.0:
			duty.say("Beautifully parked", 3.0)
		next()


## Puts everything where it belongs, for a part of the pay.
func park_for_me() -> void:
	var s := step()
	if s.is_empty() or helped and duty.moving:
		return
	helped = true
	if s["do"] == "dock":
		var t: Node3D = duty.trailer()
		var spec: Dictionary = t.get("spec") if t != null else duty.vehicle.spec
		var goal: Transform3D = bay_place(s["bay"], float(spec["length"]), float(spec["width"]))["xform"]
		if t != null:
			# The lorry stands straight in front of its trailer.
			var pin: Vector3 = t.call("pin_point") - t.global_position
			var ahead := -t.global_transform.basis.z.dot(pin)
			var fwd := -goal.basis.z
			goal.origin += fwd * (ahead + (duty.vehicle.spec["hitch"] as Vector3).z)
		duty.put(goal)
	elif s["do"] == "hitch" and duty.waiting_trailer != null:
		duty.hitch_now()


func _hitch(s: Dictionary, _dt: float) -> void:
	if not _begun:
		_begun = true
		duty.bring_trailer(String(s["trailer"]), float(s["full"]), bay_place(s["bay"], 13.6, 2.55)["xform"])
	if duty.trailer() != null:
		duty.docking = {}
		next()
		return
	var t := duty.waiting_trailer
	if t == null:
		next() # trailers are not there in this version of the game: the load counts as picked up
		return
	line = String(s.get("line", "Back up to the trailer"))
	var pin: Vector3 = t.call("pin_point")
	var fwd := ParkingJudge._flat(-t.global_transform.basis.z)
	var v := duty.vehicle
	var goal := Transform3D(Basis.looking_at(fwd, Vector3.UP), pin + fwd * (v.spec["hitch"] as Vector3).z)
	goal.origin.y = duty.world.ground_at(goal.origin)
	duty.guide.mark(goal, Vector2(float(v.spec["width"]) + 0.7, float(v.spec["length"]) + 0.4))
	var c := ParkingJudge.compare(v.global_transform, goal)
	duty.docking = {"c": c, "far": v.global_position.distance_to(goal.origin), "body": v, "goal": goal, "room": Vector2(3.2, 7.2)}
	var ready: bool = v.call("can_hitch") != null
	duty.guide.set_good(ready)
	if ready:
		duty.offer_help("hitch", "Hitch the trailer")
	else:
		duty.offer_help("park", "Hitch it for me")


func _unhitch(_s: Dictionary, _dt: float) -> void:
	if duty.trailer() == null:
		next()
		return
	duty.offer_help("unhitch", "Unhitch the trailer")
	if _still > 2.5 and duty.on_auto_hands():
		duty.unhitch()


# --- What people say ---

func _on_noticed(what: String, text: String) -> void:
	if what == "speed" or what == "red":
		duty.say(text, 3.5)
	elif score.loaded:
		_complain(what, text)


## For each kind of job: who says it.
func _complain(_what: String, text: String) -> void:
	duty.say(text, 3.0)


# --- The end ---

func late() -> float:
	if allowed <= 0.0:
		return 0.0
	return clampf((time - allowed) / maxf(allowed * 0.4, 60.0), 0.0, 1.0)


func stars() -> float:
	var f := score.facts()
	f["late"] = late()
	f["wish"] = wish
	return Economy.stars_for(f)


func complete() -> void:
	if over:
		return
	over = true
	duty.guide.clear()
	duty.halt({})
	var career := duty.career
	var rated := stars()
	# Being set down close to the end does not count as driving there.
	var share := clampf(driven / maxf(km * 1000.0 * 0.6, 1.0), 0.0, 1.0)
	var lent := career != null and duty.lent
	if career != null and duty.rested:
		duty.rested = false
		pay = roundi(pay * (1.0 + Economy.RESTED))
	if not dare.is_empty() and _dare_kept():
		bonus += int(dare["pay"])
		bonus_name = "As agreed on the way" if bonus == int(dare["pay"]) else bonus_name
	var facts := {"pay": roundi(pay * share), "pay_name": pay_name, "stars": rated, "tip": tips, "bonus": roundi(bonus * share), "bonus_name": bonus_name, "lent": lent, "helped": helped, "auto": score.auto_share(),
		"fines": score.speeding * int(Economy.FINES["speed"]) + score.reds * int(Economy.FINES["red"]),
		"repairs": Economy.repair_cost(duty.vehicle.spec_id, score.knocks) if score.knocks > 0.0 else 0}
	var sum := Economy.settle(facts)
	var xp := Economy.xp_for_job(driven / 1000.0, rated, score.auto_share())
	var out := {"trade": trade, "title": title, "stars": rated, "words": _words(), "lines": sum["lines"], "total": sum["total"], "xp": xp, "km": driven / 1000.0, "time": time, "level": 0, "paid": career != null}
	if career != null:
		var back := career.back_from(sum["total"])
		if back > 0:
			(out["lines"] as Array).append(["Paid back of %s owed" % Economy.money(career.owed), -back])
			out["total"] = int(sum["total"]) - back
		if duty.lent:
			career.bill = 0.0
		var by := String(offer.get("by", ""))
		if by != "":
			out["thanks"] = Folk.thanks(offer.get("contact", {}), rated, career.times(by))
			career.remember(by, rated)
		if offer.get("special", false):
			career.special_day = career.day
		var stood := career.standing(trade)
		out["level"] = career.finish_job({"trade": trade, "stars": rated, "total": sum["total"], "xp": xp, "km": driven / 1000.0, "title": title})
		if career.standing(trade) > stood:
			out["standing"] = career.standing(trade)
	_goodbye(out)
	finished.emit(out)


func _words() -> Array:
	var w := score.words()
	if not dare.is_empty():
		var kept := _dare_kept()
		w.append([("In time, as agreed" if kept else "Not in the time agreed") if dare["kind"] == "quick" else ("Gently, as agreed" if kept else "Not as gently as agreed"), kept])
	if allowed > 0.0:
		w.append(["On time" if time <= allowed else "%d min late" % ceili((time - allowed) / 60.0), time <= allowed])
	return w


## For each kind of job: a last word, and anything to add to the summary.
func _goodbye(_out: Dictionary) -> void:
	pass


## Ends it without pay. mark: whether it counts against the driver.
func call_off(why: String, mark: bool = true) -> void:
	if over:
		return
	over = true
	tidy()
	if mark and duty.career != null:
		duty.career.drop_job(trade)
	duty.say(why, 5.0)
	finished.emit({})


## Takes everything of this job out of the world.
func tidy() -> void:
	duty.guide.clear()
	duty.halt({})
	duty.docking = {}
	for r in riders:
		if is_instance_valid(r):
			r.dismiss()
	riders.clear()


# --- For the display and the map ---

func target() -> Dictionary:
	for i in range(maxi(at, 0), steps.size()):
		if steps[i].has("spot"):
			return steps[i]["spot"]
	return {}


func time_left() -> Variant:
	if dare.get("kind", "") == "quick" and not dare.has("there") and time <= float(dare["until"]):
		return float(dare["until"]) - time
	if allowed <= 0.0:
		return null
	return maxf(allowed - time, 0.0)


func share() -> float:
	var s := step()
	if s.get("do", "") == "wait":
		return clampf(_wait / float(s["seconds"]), 0.0, 1.0)
	return clampf(driven / maxf(km * 1000.0, 1.0), 0.0, 1.0) if clock_on else 0.0


func card() -> Dictionary:
	if over:
		return {}
	var out := {"title": title, "line": line, "icon": icon, "pay": pay, "pay_text": Economy.money(pay) if duty.career != null and pay > 0 else "", "sub": "", "share": snappedf(share(), 0.01), "trade": trade}
	var left: Variant = time_left()
	if left != null:
		out["time_left"] = left if left is String else ceilf(float(left)) # whole seconds, so that the sat-nav draws no more than it must
	var t := target()
	if not t.is_empty():
		out["target"] = {"x": t["x"], "z": t["z"], "name": t["name"]}
	return out
