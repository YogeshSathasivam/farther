class_name TruckJob
extends Job
## A load from yard to yard: in the back of a box truck, or on a trailer that is hitched at one end and left at the other.

var tail := false # with a trailer
var _left := 1.0 # how much of the load is still in the box


func _plan() -> void:
	profile = "truck"
	tail = String(offer.get("trailer", "")) != ""
	icon = "truck"
	score.fragile = float(offer.get("fragile", 1.0)) / (1.0 + 0.12 * int(duty.vehicle.spec.get("comfort", 0)))
	score.soft = 0.9
	var from: Dictionary = offer["from"]
	var to: Dictionary = offer["to"]
	var what: String = offer["what"]
	steps.append({"do": "stop", "spot": from, "line": "Fetch %s from %s" % [what, from["name"]], "room": 14.0, "yard": true})
	if tail:
		duty.trailer_ahead(offer["trailer"])
		if offer.has("bay_from"):
			steps.append({"do": "hitch", "spot": from, "bay": offer["bay_from"], "trailer": offer["trailer"], "full": float(offer["weight"]) / Cargo.FULL, "line": "Back up to the trailer with %s" % what})
		steps.append({"do": "wait", "seconds": 3.0, "line": "Checking the load", "sound": "air", "load": true})
	else:
		if offer.has("bay_from"):
			steps.append({"do": "dock", "spot": from, "bay": offer["bay_from"], "name": from["name"], "line": "Back into the marked bay to load"})
		steps.append({"do": "wait", "seconds": 7.0, "line": "Loading %s, %s t" % [what, _tonnes()], "sound": "load_open", "moving": "Stand still while it is loaded", "load": true})
	if offer.has("drops"):
		var drops: Array = offer["drops"]
		for i in drops.size():
			steps.append({"do": "stop", "spot": drops[i], "line": "Bring %s to %s" % [what, drops[i]["name"]], "room": 14.0, "yard": true, "drop": true})
			steps.append({"do": "wait", "seconds": 5.0, "line": "Unloading", "sound": "load_open", "moving": "Stand still while it is unloaded", "left": 1.0 - (i + 1.0) / drops.size(), "end": i == drops.size() - 1})
		return
	steps.append({"do": "stop", "spot": to, "line": "Bring %s to %s" % [what, WorldLink.full_name(to) if to["name"] == from["name"] else to["name"]], "room": 14.0, "yard": true, "drop": true})
	if offer.has("bay_to"):
		steps.append({"do": "dock", "spot": to, "bay": offer["bay_to"], "name": to["name"], "line": "Back %s into the marked bay" % ("the trailer" if tail else "in, up to the door,") if tail else "Back into the marked bay", "end": true})
	if tail:
		steps.append({"do": "unhitch", "spot": to, "line": "Leave the trailer here", "end": true})
	else:
		steps.append({"do": "wait", "seconds": 6.0, "line": "Unloading", "sound": "load_open", "moving": "Stand still while it is unloaded", "left": 0.0, "end": true})
	if offer.get("back", false):
		steps[-1]["line"] = "Full crates out, empty crates in"
		steps[-1]["end"] = false
		steps[-1]["left"] = 0.12
		steps.append({"do": "stop", "spot": from, "line": "Bring the empties back to %s" % from["name"], "room": 14.0, "yard": true, "drop": true})
		steps.append({"do": "wait", "seconds": 4.0, "line": "Unloading the empties", "sound": "load_open", "moving": "Stand still while it is unloaded", "left": 0.0, "end": true})


func _tonnes() -> String:
	return String.num(float(offer["weight"]), 1).trim_suffix(".0")


func own() -> Dictionary:
	var t := duty.trailer()
	if not tail:
		return {"left": _left}
	return {"yaw": t.global_transform.basis.get_euler().y} if tail and score.loaded and t != null else {}


func take_own(d: Dictionary) -> void:
	_left = clampf(Career._num(d.get("left"), 1.0), 0.0, 1.0)
	if not score.loaded:
		return
	if not tail:
		duty.load_vehicle(float(offer["weight"]) * _left)
	elif offer.has("bay_from"):
		duty.trailer_again(String(offer["trailer"]), float(offer["weight"]) / Cargo.FULL, Career._num(d.get("yaw"), INF))


func _started(s: Dictionary) -> void:
	if s["do"] in ["dock", "hitch"] and duty.career != null and duty.career.first("hint_dock"):
		duty.say("Turn the wheel the wrong way first: the back goes where the wheel does not", 7.0)


func _ended(s: Dictionary) -> void:
	if s.get("load", false):
		clock_on = true
		score.loaded = true
		duty.load_vehicle(float(offer["weight"]) if not tail else 0.0)
		duty.sound("load_shut", 0.8)
		duty.say("%s, %s t, for %s" % [String(offer["what"]).left(1).to_upper() + String(offer["what"]).substr(1), _tonnes(), offer["to"]["name"]], 5.0)
	elif s["do"] == "stop" and s.get("drop", false):
		score.loaded = false
	elif s.has("left"):
		_left = float(s["left"])
		duty.load_vehicle(float(offer["weight"]) * _left)
		duty.sound("load_shut", 0.8)
		score.loaded = not s.get("end", false)
	elif s["do"] == "dock" and s.get("end", false) and not helped:
		var exact := float(s.get("exact", 0.0))
		if exact > 70.0:
			bonus = roundi(pay * 0.08 * (exact - 70.0) / 30.0)
			bonus_name = "Parked exactly"


func _way_known(way_km: float) -> void:
	if not clock_on:
		return
	if not offer.has("drops") and not offer.has("back"):
		km = maxf(km, way_km)
		pay = maxi(pay, mini(Economy.pay_for("lorry" if tail else "truck", way_km, float(offer.get("factor", 1.0))), roundi(pay * 1.5)))
	allowed = maxf(allowed, time + WorldLink.drive_time(way_km, true) * (1.12 if offer.get("urgent", false) else 1.7) + 90.0)


func late() -> float:
	return super()


func _complain(_what: String, _text: String) -> void:
	duty.say("The load has moved. Take it easy", 3.0)


func _words() -> Array:
	var w := super()
	w.push_front(["Load: %d%% whole" % roundi(score.care * 100.0), score.care > 0.85])
	return w


func _goodbye(_out: Dictionary) -> void:
	duty.say("Delivered: %s" % offer["what"], 4.0)


func tidy() -> void:
	super()
	duty.load_vehicle(0.0)
	duty.take_trailer_away()
