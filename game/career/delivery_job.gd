class_name DeliveryJob
extends Job
## Something to be brought from one place to another in a car or a van.


func _plan() -> void:
	profile = "car"
	score.fragile = float(offer.get("fragile", 1.0)) / (1.0 + 0.12 * int(duty.vehicle.spec.get("comfort", 0)))
	var what: String = offer["what"]
	if offer.has("from"):
		steps.append({"do": "stop", "spot": offer["from"], "line": "Fetch %s from %s" % [what, offer["from"]["name"]]})
		steps.append({"do": "wait", "seconds": 4.0, "line": "Loading %s" % what, "sound": "load_open", "moving": "Stand still while it is loaded", "load": true})
	else:
		steps.append({"do": "call", "line": "Loading", "load": true})
	var drops: Array = offer["drops"]
	for i in drops.size():
		var d: Dictionary = drops[i]
		steps.append({"do": "stop", "spot": d, "line": "Bring %s to %s" % [what, d["name"]]})
		steps.append({"do": "wait", "seconds": 3.5, "line": "Unloading", "sound": "load_open", "moving": "Stand still while it is unloaded", "last": i == drops.size() - 1})


func _ended(s: Dictionary) -> void:
	if s.get("load", false):
		clock_on = true
		score.loaded = true
		duty.sound("load_shut", 0.7)
		if offer.get("urgent", false):
			duty.say("They are waiting for it: be there in time", 4.0)
		elif float(offer.get("fragile", 1.0)) > 1.7:
			duty.say("Fragile! Take the bends gently", 4.0)
	elif s["do"] == "wait":
		duty.sound("load_shut", 0.7)
		if s.get("last", false):
			score.loaded = false


func _way_known(way_km: float) -> void:
	if clock_on and step()["do"] == "stop":
		if (offer["drops"] as Array).size() == 1:
			km = maxf(km, way_km)
			pay = maxi(pay, mini(Economy.pay_for("delivery", way_km, float(offer.get("factor", 1.0))), roundi(pay * 1.5)))
		if offer.get("urgent", false):
			allowed = maxf(allowed, time + WorldLink.drive_time(way_km) * 1.05 + 30.0)


func _complain(_what: String, _text: String) -> void:
	if score.fragile > 1.5:
		duty.say("Something slid about in the back", 3.0)


func _words() -> Array:
	var w := super()
	w.push_front(["The load is whole" if score.care > 0.95 else ("The load is a little worse for it" if score.care > 0.7 else "The load has suffered"), score.care > 0.7])
	return w


func _goodbye(_out: Dictionary) -> void:
	duty.acts.count_delivery(driven)
	duty.say("Delivered: %s" % offer["what"], 4.0)
