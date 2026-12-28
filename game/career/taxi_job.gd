class_name TaxiJob
extends Job
## A taxi trip: to somebody who waits, on to where they are going, with the wishes and words of passengers.

const NAMES := ["Lena", "Marco", "Aisha", "Tom", "Yuki", "Pavel", "Ines", "Samuel", "Greta", "Omar", "Nadia", "Felix", "Rosa", "Jonas", "Priya", "Viktor", "Clara", "Mateo", "Ruth", "Emil", "Sofia", "Hugo", "Amara", "Leo", "Mina", "Oskar", "Elif", "Noah", "Ida", "Karim", "Zoe", "Anton", "Maya", "Bruno", "Freya", "Tariq", "Alma", "Pietro", "Hanna", "Kofi"]
const WISHES := {
	"hurry": ["I'm in a hurry, if you can!", "Please be quick, I'm late already."],
	"gentle": ["No rush. Gently, please.", "Could you take it easy? I get carsick."],
	"scenic": ["Let's go the pretty way round.", "I have time. Take the scenic way!"],
	"quiet": ["Just some peace and quiet, please.", "No horn today, please. Long night."],
}
const CHAT := ["Lovely light today, isn't it?", "My sister just moved out here.", "I always forget how green it is.", "Do you drive all day?", "I could look out of the window for hours.", "They say it might rain tomorrow.", "There's a very good bakery round here.", "I used to drive one of these myself.", "This is the best part of the day.", "Have you been driving long?"]
const SEEN := ["Oh, look at that!", "Could you go a little slower here? How lovely.", "I must send my sister a picture of this.", "So this is it! It looked smaller in the book.", "We would never have found this on our own."]
const BACK := ["That was quick, wasn't it? On we go.", "Got it! Thank you for waiting.", "There was a queue. Sorry! We can go."]
const NIGHT_CHAT := ["So quiet at this hour.", "Look at all the lights.", "What a night!", "I'm glad you're still working."]

var who := ""
var want := ""
var people := 1
var _figures := 0
var _meter_wait := 0.0
var _chat_at := 0.4
var _horn := 0.0
var _near_told := false


func _plan() -> void:
	who = offer["who"]
	want = offer.get("wish", "")
	people = int(offer.get("people", 1))
	pay_name = "Fare"
	tips = true
	profile = "car"
	score.soft = (0.86 if want == "gentle" else 1.0) * (1.0 + 0.09 * int(duty.vehicle.spec.get("comfort", 0)))
	var from: Dictionary = offer["from"]
	var to: Dictionary = offer["to"]
	steps = []
	if not bool(offer.get("hailed", false)):
		steps.append({"do": "stop", "spot": from, "line": "Pick up %s at %s" % [who, from["name"]]})
	else:
		steps.append({"do": "stop", "spot": from, "line": "Somebody is waving. Pull over"})
	if offer.get("luggage", false):
		steps.append(LUGGAGE.duplicate())
	steps.append({"do": "board", "line": "%s is getting in" % who})
	if offer.has("stop"):
		var shop: Dictionary = offer["stop"]
		steps.append({"do": "stop", "spot": shop, "line": "First to %s" % shop["name"], "errand": true})
		steps.append({"do": "leave", "line": "%s is getting out" % who})
		steps.append({"do": "wait", "seconds": 7.0, "line": "%s will be back in a moment" % who, "moving": "Wait here for %s" % who})
		steps.append({"do": "board", "line": "%s is getting in" % who, "again": true})
	for v: Dictionary in offer.get("vias", []):
		steps.append({"do": "via", "spot": v, "line": "Past %s" % v["name"], "reach": 130.0, "sight": true})
	if offer.has("via"):
		steps.append({"do": "via", "spot": offer["via"], "line": "The pretty way, by %s" % offer["via"]["name"], "reach": 130.0})
	steps.append({"do": "stop", "spot": to, "line": "To %s" % to["name"], "drop": true})
	steps.append({"do": "leave", "line": "%s is getting out" % who})
	if offer.get("luggage", false):
		var out := LUGGAGE.duplicate()
		steps.insert(steps.size() - 1, out)


func own() -> Dictionary:
	return {"figures": _figures, "chat": _chat_at, "aboard": riders.size() if score.loaded else 0}


func take_own(d: Dictionary) -> void:
	_figures = int(Career._num(d.get("figures"), 0.0))
	_chat_at = Career._num(d.get("chat"), 0.4)
	for i in clampi(int(Career._num(d.get("aboard"), 0.0)), 0, 4):
		var r := Rider.new()
		duty.add_child(r)
		r.ride(duty.world, int(offer["seed"]) + i * 7)
		riders.append(r)
	if not riders.is_empty():
		duty.board_lamp(1)


func _started(s: Dictionary) -> void:
	if s["do"] == "board":
		if riders.is_empty():
			_wait_there(duty.vehicle.global_transform)
		duty.board_lamp(1)
	elif s["do"] == "stop" and (s.get("drop", false) or s.get("errand", false)):
		duty.meter("%d" % (int(_fare() / 10.0) * 10))


func _kerb_known(s: Dictionary, k: Dictionary) -> void:
	if not s.get("drop", false) and not s.get("errand", false) and riders.is_empty():
		_wait_there(_standing(k), k["edge"])


func _wait_there(xf: Transform3D, edge: Vector3 = Vector3.INF) -> void:
	if edge == Vector3.INF:
		edge = xf * Vector3(RoadCursor.side * 2.6, 0.0, 1.0)
	edge.y = duty.world.ground_at(edge)
	var to_road := xf.origin - edge
	for i in people:
		var r := duty.link.person(duty, edge - xf.basis.z * (1.0 + i * 0.9) * -1.0, to_road, int(offer["seed"]) + i * 7)
		riders.append(r)
	if not riders.is_empty():
		riders[0].wave()


func _ended(s: Dictionary) -> void:
	if s["do"] == "board" and s.get("again", false):
		score.loaded = true
		_says(BACK[int(offer["seed"]) % BACK.size()])
	elif s["do"] == "board":
		clock_on = true
		score.loaded = true
		if offer.has("story"):
			_says(String(offer["story"]), 7.0)
		elif offer.has("stop"):
			_says("To %s, please. But first I need to stop at %s." % [offer["to"]["name"], offer["stop"]["name"]], 6.0)
		elif kind == "sights":
			_says("Show us the best of it, please. We are in no hurry.", 5.0)
		elif kind == "clinic":
			_says("To the hospital, please. Only a check, but drive gently, will you?", 5.0)
		elif want != "":
			_says(WISHES[want][int(offer["seed"]) % 2], 5.0)
		else:
			_says("To %s, please." % offer["to"]["name"], 4.0)
	elif s["do"] == "stop" and (s.get("drop", false) or s.get("errand", false)):
		score.loaded = false
	elif s["do"] == "via" and s.get("sight", false):
		_says(SEEN[(int(offer["seed"]) + at) % SEEN.size()])


func _says(text: String, seconds: float = 4.0) -> void:
	duty.say("%s: “%s”" % [who, text], seconds)


func _complain(_what: String, text: String) -> void:
	_says(text, 3.0)


func _way_known(way_km: float) -> void:
	var s := step()
	if s["do"] in ["via", "stop"] and clock_on and allowed <= 0.0 and want == "hurry":
		allowed = time + WorldLink.drive_time(way_km) * 0.92 + 20.0
	# The fare is for the way there is, never less than was agreed.
	if s.get("drop", false) and not (offer.has("via") or offer.has("vias") or offer.has("stop")):
		var fair := Economy.pay_for("taxi", way_km, float(offer.get("factor", 1.0)))
		pay = maxi(pay, mini(fair, roundi(pay * 1.6)))
		km = maxf(km, way_km)


## What the meter shows on the way.
func _fare() -> float:
	return clampf(driven / maxf(km * 1000.0, 1.0), 0.0, 1.0) * (pay - float(Economy.RATES["taxi"][0])) + float(Economy.RATES["taxi"][0])


func tick(dt: float) -> void:
	super(dt)
	if over or not clock_on:
		return
	_meter_wait -= dt
	if _meter_wait <= 0.0:
		_meter_wait = 1.0
		var figures := int(_fare() / 10.0) * 10 # it goes up in steps, each with a tick
		if figures > _figures:
			if _figures > 0:
				duty.sound("meter", 0.3)
			_figures = figures
			duty.meter("%d" % figures)
	if want == "quiet" and Controls.horn:
		_horn += dt
		if _horn > 0.25 and wish >= 0:
			wish = -1
			_says("So much for peace and quiet …")
	var gone := driven / maxf(km * 1000.0, 1.0)
	if want != "quiet" and not offer.has("story") and kind != "sights" and score.loaded and gone > _chat_at and gone < 0.85 and km > 1.5 and absf(duty.vehicle.speed) > 5.0:
		_chat_at += 0.45
		var lines := NIGHT_CHAT if duty.dark() else CHAT
		_says(lines[(int(offer["seed"]) / 3 + int(_chat_at * 10.0)) % lines.size()])


func complete() -> void:
	if wish == 0 and want != "":
		match want:
			"hurry":
				wish = 1 if time <= allowed or allowed <= 0.0 else -1
			"gentle":
				wish = 1 if score.comfort() > 0.88 else -1
			"scenic", "quiet":
				wish = 1
	if want == "hurry":
		allowed = 0.0 # being late counts once, as the wish
	super()


func _words() -> Array:
	var w := super()
	if want != "":
		var names := {"hurry": ["Got there in a hurry", "Took too long"], "gentle": ["Gentle, as asked", "Not as gentle as asked"], "scenic": ["Took the pretty way", "Missed the pretty way"], "quiet": ["Peace and quiet", "Too loud"]}
		w.push_front([names[want][0 if wish > 0 else 1], wish > 0])
	return w


func _goodbye(out: Dictionary) -> void:
	var stars_now := float(out["stars"])
	if offer.has("story"):
		_says("Thank you! Until next time." if stars_now >= 3.4 else "Thank you. A little gentler next time, yes?", 4.0)
	else:
		_says("Perfect, thank you!" if stars_now >= 4.6 else ("Thank you, goodbye." if stars_now >= 3.4 else "Well … we got here."), 4.0)
	duty.meter("")
	duty.board_lamp(0)


func tidy() -> void:
	super()
	duty.meter("")
	duty.board_lamp(0)
