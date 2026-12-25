class_name Kinds
extends RefCounted
## Every kind of job there is, in one table: when, where and to whom it is offered, what it pays against the usual,
## and the words that go with it. Market finds the places for them, and each trade's job drives them.
##
##   trade, title   whose work it is, and its name
##   share          how often it is offered, against the others of its trade
##   hours          the times of day it is offered, [from, to] each; none means always
##   level          the career level it takes; standing: how well known one has to be in the trade (see Economy)
##   pay            against the usual pay for the way
##   dry            only while it neither rains nor snows
##   lorry          only with a trailer behind
##   hail           people ask for it at the roadside
##   sub            two or three words beside the title
##   about          one sentence for the job page
##   hint           said once, the first time somebody does one

const ALL := {
	# --- Taxi ---
	"town": {"trade": "taxi", "title": "Town trip", "share": 5.0, "hail": true, "about": "A short trip through town."},
	"station": {"trade": "taxi", "title": "Station run", "share": 2.0, "pay": 1.08, "hail": true, "about": "To or from the trains, with luggage.", "hint": "Luggage goes in first. Stand still for a moment"},
	"airfield": {"trade": "taxi", "title": "Airfield run", "share": 1.6, "pay": 1.12, "about": "Out to the airfield, with luggage.", "hint": "Luggage goes in first. Stand still for a moment"},
	"clinic": {"trade": "taxi", "title": "To the hospital", "share": 1.3, "hours": [[7.0, 19.0]], "pay": 1.1, "sub": "Drive gently", "about": "Somebody with an appointment, who would like a gentle drive."},
	"errand": {"trade": "taxi", "title": "A stop on the way", "share": 1.4, "hours": [[8.0, 20.0]], "level": 2, "pay": 1.14, "sub": "One stop", "about": "Your passenger has something to fetch on the way. Wait for them outside.", "hint": "Your passenger will be back in a moment. Stay where you are"},
	"sights": {"trade": "taxi", "title": "Sights tour", "share": 1.1, "hours": [[9.0, 18.0]], "level": 2, "standing": 1, "pay": 1.06, "dry": true, "sub": "There and back", "about": "A round trip past the best places nearby, for a visitor with time.", "hint": "No hurry on a tour. A gentle drive is what they will remember"},
	"night": {"trade": "taxi", "title": "Night guest", "share": 5.0, "hours": [[22.0, 5.5]], "pay": 1.35, "hail": true, "about": "Somebody on the way home, late."},
	"long": {"trade": "taxi", "title": "Long trip", "share": 1.2, "level": 2, "hail": true, "sub": "Long way", "about": "Out of town and far away. A good fare for a good hour."},
	# --- Deliveries ---
	"parcel": {"trade": "delivery", "title": "Delivery", "share": 4.0, "about": "One thing, from one door to another."},
	"round": {"trade": "delivery", "title": "Delivery round", "share": 2.2, "hours": [[7.0, 20.0]], "about": "Several doors, one after the other."},
	"fragile": {"trade": "delivery", "title": "Handle with care", "share": 1.8, "pay": 1.2, "sub": "Fragile", "about": "It breaks easily. Take the bends gently.", "hint": "Brake early and take the bends gently: how whole it arrives counts most"},
	"urgent": {"trade": "delivery", "title": "Urgent delivery", "share": 1.5, "pay": 1.18, "sub": "In a hurry", "about": "Somebody is waiting for it."},
	"food": {"trade": "delivery", "title": "Hot food", "share": 2.6, "hours": [[11.0, 14.5], [17.0, 22.5]], "pay": 1.2, "sub": "While it is hot", "about": "From the café to hungry people. It should still be hot.", "hint": "It stays hot for a while. The time left stands beside the way"},
	"flowers": {"trade": "delivery", "title": "Wedding flowers", "share": 1.2, "hours": [[8.0, 15.0]], "level": 2, "pay": 1.3, "sub": "Fragile, on time", "about": "Fresh flowers for a wedding: whole, and before the guests are there."},
	"supplies": {"trade": "delivery", "title": "Early supplies", "share": 3.0, "hours": [[4.0, 8.5]], "pay": 1.15, "about": "Fresh goods for the cafés before they open."},
	"van": {"trade": "delivery", "title": "Van delivery", "share": 1.6, "about": "Something big, for a car or van with room."},
	"move": {"trade": "delivery", "title": "Moving house", "share": 1.2, "hours": [[8.0, 17.0]], "level": 3, "standing": 1, "pay": 1.45, "sub": "Everything they own", "about": "The last things from the old home to the new one."},
	# --- Truck ---
	"load": {"trade": "truck", "title": "Box truck", "share": 4.0, "about": "A load in the box, from yard to yard or to the door."},
	"shops": {"trade": "truck", "title": "Supply round", "share": 2.4, "hours": [[5.0, 18.0]], "pay": 1.1, "about": "Goods for several places, one after the other. No yards on the way."},
	"chilled": {"trade": "truck", "title": "Chilled goods", "share": 2.0, "pay": 1.16, "sub": "Keep it cold", "about": "It keeps for a while, but not for ever."},
	"glass": {"trade": "truck", "title": "Careful load", "share": 1.6, "pay": 1.08, "sub": "Fragile", "about": "It breaks easily. Take your time with it.", "hint": "Brake early and take the bends gently: how whole it arrives counts most"},
	"swap": {"trade": "truck", "title": "There and back", "share": 1.4, "level": 3, "standing": 1, "pay": 0.95, "sub": "Empties back", "about": "Full crates out, empty crates home."},
	# --- Lorry ---
	"trailer": {"trade": "truck", "lorry": true, "title": "Trailer", "share": 4.0, "about": "Pick up a trailer in one yard and leave it in another."},
	"trailer_cold": {"trade": "truck", "lorry": true, "title": "Chilled trailer", "share": 1.8, "pay": 1.12, "sub": "Keep it cold", "about": "It keeps for a while, but not for ever."},
	"heavy": {"trade": "truck", "lorry": true, "title": "Heavy load", "share": 2.0, "hours": [[6.0, 19.0]], "standing": 1, "pay": 1.06, "sub": "By day only", "about": "As heavy as it gets. Brake early, and mind the hills.", "hint": "Leave twice the room for braking with a load like this"},
	"haul": {"trade": "truck", "lorry": true, "title": "Long haul", "share": 1.6, "level": 5, "pay": 1.05, "sub": "Long way", "about": "Far across the country, with time to look at it."},
	# --- Bus ---
	"city": {"trade": "bus", "title": "City line", "share": 3.0, "hours": [[5.0, 23.0]], "about": "Many stops, close together."},
	"suburb": {"trade": "bus", "title": "Suburban line", "share": 3.0, "hours": [[5.0, 23.0]], "about": "From the houses into town."},
	"country": {"trade": "bus", "title": "Country line", "share": 3.0, "hours": [[5.0, 23.0]], "about": "From village to village."},
	"night_bus": {"trade": "bus", "title": "Night bus", "share": 8.0, "hours": [[22.0, 5.0]], "pay": 1.25, "sub": "Late", "about": "The last way home for a few tired people."},
	"school": {"trade": "bus", "title": "School bus", "share": 4.0, "hours": [[6.0, 9.0], [12.0, 16.5]], "level": 2, "pay": 1.12, "about": "To school in the morning, home again after the last lesson.", "hint": "Children on board: stand still until all of them are in"},
	"express": {"trade": "bus", "title": "Express bus", "share": 2.0, "hours": [[6.0, 21.0]], "standing": 1, "pay": 1.1, "sub": "Few stops", "about": "From town to town with hardly a stop between."},
	"match": {"trade": "bus", "title": "Match day bus", "share": 2.4, "hours": [[13.0, 20.0]], "standing": 1, "pay": 1.2, "sub": "To the stadium", "about": "A bus full of fans, straight to the ground."},
}


static func of(id: String) -> Dictionary:
	return ALL.get(id, {})


static func text(id: String, what: String) -> String:
	return String((ALL.get(id, {}) as Dictionary).get(what, ""))


static func pay(id: String) -> float:
	return float((ALL.get(id, {}) as Dictionary).get("pay", 1.0))


static func at_hour(id: String, hour: float) -> bool:
	var spans: Array = (ALL[id] as Dictionary).get("hours", [])
	for s: Array in spans:
		var from := float(s[0])
		var to := float(s[1])
		if (hour >= from and hour < to) if from <= to else (hour >= from or hour < to):
			return true
	return spans.is_empty()


## Whether a kind is offered at an hour, in a weather, to a driver of a level and standing.
static func offered(id: String, hour: float, wet: bool, level: int, standing: int) -> bool:
	var k: Dictionary = ALL[id]
	return at_hour(id, hour) and level >= int(k.get("level", 1)) and standing >= int(k.get("standing", 0)) and not (wet and bool(k.get("dry", false)))


## Draws a kind from a list. used: how often each one has been taken already, so that a list has something of everything.
static func draw(rng: RandomNumberGenerator, list: Array[String], used: Dictionary) -> String:
	var sum := 0.0
	for id in list:
		sum += float(ALL[id]["share"]) / (1.0 + 4.0 * float(used.get(id, 0)))
	var at := rng.randf() * sum
	for id in list:
		at -= float(ALL[id]["share"]) / (1.0 + 4.0 * float(used.get(id, 0)))
		if at <= 0.0:
			return id
	return list[-1] if not list.is_empty() else ""
