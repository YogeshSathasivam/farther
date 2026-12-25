class_name DeliveryJob
extends Job
## Something to be brought from one place to another in a car or a van.

const WORDS := {
	"food": "It is hot now. Off you go!",
	"flowers": "Whole and in time, please: there is only one wedding",
	"supplies": "The cafés open soon. They will be glad to see you",
	"move": "That was the last box. Drive gently, please: it is everything they own",
}


func _plan() -> void:
	profile = "car"
	score.fragile = float(offer.get("fragile", 1.0)) / (1.0 + 0.12 * int(duty.vehicle.spec.get("comfort", 0)))
	var what: String = offer["what"]
	var slow := 9.0 if kind == "move" else 4.0
	if offer.has("from"):
		steps.append({"do": "stop", "spot": offer["from"], "line": "Fetch %s from %s" % [what, offer["from"]["name"]]})
		steps.append({"do": "wait", "seconds": slow, "line": "Loading %s" % what, "sound": "load_open", "moving": "Stand still while it is loaded", "load": true})
	else:
		steps.append({"do": "call", "line": "Loading", "load": true})
	var drops: Array = offer["drops"]
	for i in drops.size():
		var d: Dictionary = drops[i]
		steps.append({"do": "stop", "spot": d, "line": "Bring %s to %s" % [what, d["name"]]})
		steps.append({"do": "wait", "seconds": slow - 0.5, "line": "Unloading", "sound": "load_open", "moving": "Stand still while it is unloaded", "last": i == drops.size() - 1})


func _ended(s: Dictionary) -> void:
	if s.get("load", false):
		clock_on = true
		score.loaded = true
		duty.sound("load_shut", 0.7)
		if kind in WORDS:
			duty.say(WORDS[kind], 4.0)
		elif offer.get("urgent", false):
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
	if kind == "food" and allowed > 0.0:
		w.push_front(["Still hot" if time <= allowed else "It has gone cold", time <= allowed])
	w.push_front(["The load is whole" if score.care > 0.95 else ("The load is a little worse for it" if score.care > 0.7 else "The load has suffered"), score.care > 0.7])
	return w


func _goodbye(_out: Dictionary) -> void:
	duty.acts.count_delivery(driven)
	duty.say("Delivered: %s" % offer["what"], 4.0)
