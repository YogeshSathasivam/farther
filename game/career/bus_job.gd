class_name BusJob
extends Job
## A bus line: from stop to stop by the timetable, with the doors, the bell, and people getting on and off.

const SHOWN := 5 # how many of those who wait can be seen at a stop; the others are there all the same
const RUDE := {"school": "“Again! Do that again!” Please don't", "match": "The fans cheer. The driver should not"}
const TICKET_WORDS := ["Good morning!", "A single, please.", "Is this the right bus?", "Hello!", "Thank you, driver."]

var stops: Array = []
var number := ""
var on_board := 0
var seats := 40
var carried := 0
var open := false
const PACE := 29.0 # km/h from stop to stop, with the lights and corners on the way
const AT_A_STOP := 32.0 # seconds for the doors and everybody who gets on or off
const MOST_WAIT := 40.0 # seconds at a stop, when it is much too early

var due := PackedFloat32Array() # when to leave each stop, in seconds from the start
var _seen: Array = [] # Riders who ride along
var _stepping_out: Array = [] # Riders who are on their way out of the door
var _off := 0 # still to get off here
var _on := 0
var _flow := 0.0
var _count := 0 # the stop being served
var _rang := false
var _late_at_end := 0.0
var _gaps: Array[float] = []
var _aboard_wait := 0.0


func _plan() -> void:
	profile = "bus"
	stops = offer["stops"]
	number = offer["number"]
	icon = "bus"
	pay_name = "Line %s" % number
	bonus_name = "Tickets"
	seats = int(duty.vehicle.spec.get("seats", 40)) + 20
	score.soft = 0.9 * (1.0 + 0.09 * int(duty.vehicle.spec.get("comfort", 0)))
	_free_the_line()
	var t := 40.0
	for i in stops.size():
		var s: Dictionary = stops[i]
		if i > 0:
			t += float(offer["ways"][i]) / PACE * 3600.0 + AT_A_STOP
		due.append(t)
		steps.append({"do": "stop", "spot": s, "n": i, "line": _next_line(i), "room": 3.0})
		steps.append({"do": "call", "n": i, "line": "Open the doors", "spot": s})


## Nobody parks where the bus has to get through, on the whole line.
func _free_the_line() -> void:
	var world := duty.world
	if world.towns == null:
		return
	var body := TurnWay.body_of(duty.vehicle.spec)
	world.jobs.add(3000.0, Navigator.free_for_line.bind(world.gen, world.places, stops, body), func(free: Dictionary) -> void:
		if world.towns != null and duty.job == self:
			(world.towns as Towns).free_line = free)


func _next_line(i: int) -> String:
	return ("Last stop: %s" if i == stops.size() - 1 else ("Start: %s" if i == 0 else "Next stop: %s")) % stops[i]["name"]


## How many want to get on and off at a stop. Always the same for the same line and day.
func _crowd(i: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([offer["seed"], i])
	var busy: float = {"city": 1.25, "suburb": 0.9, "country": 0.6, "night_bus": 1.1, "school": 1.7, "express": 1.4, "match": 2.6}.get(kind, 1.0)
	var last := i == stops.size() - 1
	var on := 0 if last else roundi(rng.randf_range(1.0, 6.5) * busy * duty.busy_hour())
	var off := on_board if last else (0 if i == 0 else rng.randi_range(0, mini(on_board, roundi(4.0 * busy))))
	if kind == "match" or (kind == "school" and stops[-1].get("name", "") == "School"):
		off = on_board if last else 0 # all of them want to the same place
	elif kind == "school":
		on = roundi(rng.randf_range(14.0, 24.0)) if i == 0 else 0
		off = on_board if last else (0 if i == 0 else mini(on_board, ceili(on_board / float(stops.size() - i))))
	if i == 0:
		on = maxi(on, 3) # nobody sends a bus for one
	if on + off == 0 and not (kind == "school" and i > 0):
		on = 1
	return [mini(on, seats - on_board + off), off]


func own() -> Dictionary:
	return {"on_board": on_board, "carried": carried, "late": _late_at_end, "gaps": _gaps}


func take_own(d: Dictionary) -> void:
	on_board = clampi(int(Career._num(d.get("on_board"), 0.0)), 0, seats)
	carried = maxi(int(Career._num(d.get("carried"), 0.0)), 0)
	_late_at_end = maxf(Career._num(d.get("late"), 0.0), 0.0)
	for g: Variant in Career._list(d.get("gaps")):
		_gaps.append(Career._num(g, 1.0))
	duty.route_text(number, stops[-1]["name"])


func _started(s: Dictionary) -> void:
	if s["do"] == "stop":
		_rang = false
		_count = int(s["n"])
		if _count == 0:
			duty.route_text(number, stops[-1]["name"])
	else:
		_flow = 0.0
		open = false


func _kerb_known(s: Dictionary, k: Dictionary) -> void:
	if not riders.is_empty():
		return
	var crowd := _crowd(int(s["n"]))
	_on = crowd[0]
	_off = crowd[1]
	var xf := _standing(k)
	var door := WorldLink.door(duty.vehicle)
	var at: Vector3 = xf * (door["step"] as Vector3)
	for i in mini(_on, SHOWN):
		var p := at + (k["right"] as Vector3) * (1.0 + 0.7 * (i % 2)) - (k["fwd"] as Vector3) * (0.9 * i)
		p.y = duty.world.ground_at(p)
		riders.append(duty.link.person(duty, p, -(k["right"] as Vector3), int(offer["seed"]) + int(s["n"]) * 31 + i))


func tick(dt: float) -> void:
	super(dt)
	if over:
		return
	var s := step()
	if s.get("do", "") == "stop" and _count > 0 and not _rang and _far(s["spot"]) < 210.0:
		_rang = true
		if _off > 0 or _count == stops.size() - 1:
			duty.sound("bell", 0.7)


func use() -> bool:
	var s := step()
	if s.get("do", "") != "call":
		return false
	if _aboard_wait > 0.0:
		return true # the doors are closing
	if not open:
		_doors(true)
	elif not _at_the_doors():
		_doors(false)
	else:
		duty.say("People are still getting on and off", 2.5)
	return true


func use_label() -> String:
	if step().get("do", "") != "call" or _aboard_wait > 0.0:
		return ""
	return "Open the doors" if not open else ("Close the doors" if not _at_the_doors() else "")


func _doors(on: bool) -> void:
	open = on
	WorldLink.doors(duty.visual(), "", on)
	duty.door_sound(on)
	if not on:
		_aboard_wait = 1.2
	elif step().has("n") and int(step()["n"]) < stops.size() - 1: # no long waits for the timetable
		due[int(step()["n"])] = minf(due[int(step()["n"])], time + MOST_WAIT)


func _during(s: Dictionary, dt: float) -> bool:
	var n := int(s["n"])
	var early := due[n] - time
	if _aboard_wait > 0.0:
		_aboard_wait -= dt
		if _aboard_wait <= 0.0:
			_leave_stop(n)
			return true
		return false
	if not open:
		line = "Open the doors"
		if duty.on_auto_hands() and _still > 0.8:
			_doors(true)
		if absf(duty.vehicle.speed) > 3.0:
			duty.say("Stop at the marked place and open the doors", 3.0)
			at -= 1 # not served yet
			_begun = false
			_kerb = {}
		return false
	if not _begun:
		_begun = true
		if n == 0:
			clock_on = true
		var i := 0
		for r in riders:
			if is_instance_valid(r):
				r.board(duty.vehicle, WorldLink.door(duty.vehicle))
				i += 1
	_flow -= dt
	if _flow <= 0.0 and _off + _on > 0:
		_flow = 0.75
		if _off > 0:
			_off -= 1
			on_board -= 1
			_out()
		elif _on > 0 and _coming_in():
			_on -= 1
			on_board += 1
			carried += 1
			bonus += roundi(Economy.PER_RIDER)
			duty.sound("ticket", 0.4)
	if _off + _on > 0:
		line = "%d getting off, %d getting on" % [_off, _on] if _off > 0 and _on > 0 else ("%d getting off" % _off if _off > 0 else "%d getting on" % _on)
	elif _at_the_doors():
		line = "The last ones are getting off"
	else:
		line = "Close the doors" if early < 20.0 or n == stops.size() - 1 else "Leave in %d s" % ceili(early)
		if duty.on_auto_hands() and (early < 5.0 or n == 0 or n == stops.size() - 1):
			_doors(false)
	if absf(duty.vehicle.speed) > 1.4:
		duty.say("Doors open! Stop and close them first", 3.0)
		score.rough += dt * 0.8
		if absf(duty.vehicle.speed) > 4.0:
			_doors(false)
			_off = 0
			_on = 0
	return false


## Those who can be seen take their time to the door; the counting waits for them.
func _coming_in() -> bool:
	var seen := 0
	for r in riders:
		if is_instance_valid(r) and r.riding():
			seen += 1
	var left_to_see := riders.size() - seen
	return _on > left_to_see or left_to_see == 0


func _out() -> void:
	if _seen.is_empty():
		return
	var r: Rider = _seen.pop_front()
	if is_instance_valid(r):
		r.leave(duty.vehicle, WorldLink.door(duty.vehicle, 1), _away(1))
		_stepping_out.append(r)


## Whether somebody is still getting on or off.
func _at_the_doors() -> bool:
	_stepping_out = _stepping_out.filter(func(r: Variant) -> bool: return is_instance_valid(r) and not (r as Rider).outside())
	return _off + _on > 0 or not _stepping_out.is_empty()


func _leave_stop(n: int) -> void:
	for r in riders:
		if is_instance_valid(r) and r.riding() and _seen.size() < 8:
			_seen.append(r)
		elif is_instance_valid(r):
			r.dismiss()
	if _on > 0:
		duty.say("Somebody did not get on. They will take the next one", 3.0)
	riders.clear()
	_gaps.append(float(steps[at - 1].get("gap", 1.0)))
	score.loaded = on_board > 0 or n == 0
	_late_at_end = maxf(time - due[n], 0.0)
	if n < stops.size() - 1:
		if time > due[n] + 45.0:
			duty.say("%d min late" % ceili((time - due[n]) / 60.0), 3.0)
		elif time < due[n] - 45.0:
			duty.say("Off a little early. The timetable says %d s more" % roundi(due[n] - time), 3.0)


func _complain(what: String, _text: String) -> void:
	if RUDE.has(kind):
		duty.say(RUDE[kind], 3.0)
		return
	duty.say({"brake": "“Hold tight!” Somebody nearly fell over", "side": "“Mind the bends, driver!”", "throttle": "“Easy! We're standing back here!”"}.get(what, "“What was that?”"), 3.0)


func late() -> float:
	return clampf((_late_at_end - 75.0) / 240.0, 0.0, 1.0)


func time_left() -> Variant:
	if not clock_on or _count >= due.size():
		return null
	var early := due[_count] - time
	return "On time" if early > -40.0 else "%d min late" % ceili(-early / 60.0)


func share() -> float:
	return clampf(float(_count) / maxf(stops.size() - 1, 1.0), 0.0, 1.0)


func card() -> Dictionary:
	var c := super()
	if not c.is_empty() and clock_on:
		c["sub"] = "%d on board" % on_board
	return c


func _words() -> Array:
	var w := score.words()
	w.push_front(["%d passengers" % carried, true])
	var close := 0.0
	for g in _gaps:
		close += g / maxf(_gaps.size(), 1.0)
	w.append(["Close to the kerb" if close < 0.7 else "A long step down to the kerb", close < 0.7])
	w.append(["On time" if _late_at_end < 75.0 else "%d min late at the end" % ceili(_late_at_end / 60.0), _late_at_end < 75.0])
	return w


func _goodbye(_out: Dictionary) -> void:
	_clear_seen()
	duty.route_text("", "")
	duty.say("End of line %s. Everybody is out" % number, 4.0)


func _clear_seen() -> void:
	for r: Variant in _seen:
		if is_instance_valid(r):
			(r as Rider).dismiss()
	_seen.clear()


func tidy() -> void:
	super()
	if duty.world != null and duty.world.towns != null:
		(duty.world.towns as Towns).free_line = {}
	_clear_seen()
	duty.route_text("", "")
	if open:
		WorldLink.doors(duty.visual(), "", false)
