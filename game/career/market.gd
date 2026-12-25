class_name Market
extends RefCounted
## Finds work: trips, parcels, loads and lines near a place. The same place, day and hour always give the same
## work, so nothing is gained by looking again. Runs on any thread and changes nothing.

const PROFILES := {"taxi": "car", "delivery": "car", "truck": "truck", "bus": "bus"}
const HOURS := 3 # new offers come every so many hours of the day in the game

var link: WorldLink
var level := 1
var ratings := {} # trade -> stars
var licences: Array = [] # empty: everything is allowed (free drive)
var hour := 12.0
var salt := 0 # the day and part of the day


## What the search needs to know, taken on the main thread.
static func ask(world_link: WorldLink, career: Career, hours: float) -> Market:
	var m := Market.new()
	m.link = world_link
	m.hour = hours
	if career != null:
		m.level = career.level()
		for t: String in career.ratings:
			m.ratings[t] = career.rating(t)
		m.licences = career.licences.duplicate()
		m.salt = career.day * 24 + int(hours / HOURS)
	else:
		m.level = 6
		m.salt = int(hours / HOURS)
	return m


## Work for a trade near a place, nearest first. count: how many to look for.
func find(trade: String, x: float, z: float, count: int = 6) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rng := RandomNumberGenerator.new()
	# Places a few hundred metres apart see the same offers.
	rng.seed = hash([link.world_seed, trade, salt, roundi(x / 1500.0), roundi(z / 1500.0)])
	var here := link.on_road(x, z)
	var on_foot := Vector2(x, z)
	x = roundf(x / 1500.0) * 1500.0
	z = roundf(z / 1500.0) * 1500.0
	for i in count * 2:
		if out.size() >= count:
			break
		var o := {}
		match trade:
			"taxi":
				o = trip(rng, x, z, 300.0, 3200.0)
			"delivery":
				o = parcel(rng, x, z)
			"truck":
				o = haul(rng, x, z, i % 2 == 1 and _may("lorry"))
			"bus":
				o = bus_line(rng, x, z, i)
		if o.is_empty():
			continue
		var twice := false
		for other in out:
			twice = twice or other["line"] == o["line"]
		if not twice:
			var start: Dictionary = o["stops"][0] if trade == "bus" else o["from"]
			var way := link.road_km(here, start, PROFILES[trade], true) if not here.is_empty() else -1.0
			o["away"] = way * 1000.0 if way >= 0.0 else Vector2(float(o["x"]), float(o["z"])).distance_to(on_foot) * 1.4
			out.append(o)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["away"] < b["away"])
	return out


func _may(licence: String) -> bool:
	return licences.is_empty() or licences.has(licence)


func night() -> bool:
	return hour >= 22.0 or hour < 5.5


## Longer work comes with experience.
func _longest(first: float, each: float, most: float) -> float:
	return minf(first + each * (level - 1), most) * 1000.0


func _offer(trade: String, o: Dictionary, from: Dictionary, x: float, z: float, factor: float, rate: String = "") -> Dictionary:
	o["trade"] = trade
	o["icon"] = Economy.TRADES[trade]["icon"]
	o["factor"] = factor * Economy.rating_factor(float(ratings.get(trade, 4.0)))
	o["pay"] = roundi(Economy.pay_for(rate if rate != "" else trade, float(o["km"]), float(o["factor"])) / 5.0) * 5
	o["x"] = from["x"]
	o["z"] = from["z"]
	o["away"] = Vector2(float(from["x"]) - x, float(from["z"]) - z).length()
	o["id"] = hash([trade, o["title"], o["line"], int(from["x"]), int(from["z"]), o["pay"]])
	return o


# --- Taxi ---

## A trip for somebody who waits between two distances from here. from: where they stand already.
func trip(rng: RandomNumberGenerator, x: float, z: float, least: float, most: float, from: Dictionary = {}) -> Dictionary:
	var kind := "town"
	var roll := rng.randf()
	var start := from
	var to := {}
	var factor := 1.0
	var title := "Town trip"
	if roll < 0.2:
		kind = "station"
		title = "Station run"
		var near := link.facility_spots(x, z, 9000.0, ["station"])
		if not near.is_empty():
			var s: Dictionary = near[rng.randi() % mini(near.size(), 3)]
			if start.is_empty() and rng.randf() < 0.5 and float(s["dist"]) < most * 1.6:
				start = s
			else:
				to = s
			factor = 1.08
	elif roll < 0.34:
		kind = "airfield"
		title = "Airfield run"
		to = airfield(x, z, 14000.0)
		factor = 1.12
	elif roll < 0.34 + 0.05 * level and roll < 0.62:
		kind = "long"
		title = "Long trip"
	if start.is_empty():
		start = link.address(rng, x, z, least, most)
	if start.is_empty():
		return {}
	if to.is_empty():
		if kind in ["station", "airfield"] and start.get("kind", "") != "station":
			kind = "town"
			title = "Town trip"
			factor = 1.0
		if kind == "long":
			to = link.address(rng, float(start["x"]), float(start["z"]), 5500.0, _longest(9.0, 2.5, 26.0))
		else:
			to = link.address(rng, float(start["x"]), float(start["z"]), 700.0, _longest(3.6, 0.5, 6.5))
			if to.is_empty(): # a village on its own: the next one, then
				to = link.address(rng, float(start["x"]), float(start["z"]), 700.0, 9000.0)
	if to.is_empty():
		return {}
	var km := link.road_km(start, to)
	if km < 0.7 or km > 40.0:
		return {}
	var o := {"kind": kind, "from": start, "to": to, "km": km, "seed": rng.randi()}
	o["who"] = TaxiJob.NAMES[rng.randi() % TaxiJob.NAMES.size()]
	o["people"] = 1 if rng.randf() < 0.72 else 2
	o["stars"] = snappedf(rng.randf_range(3.7, 5.0), 0.1)
	if night():
		factor *= 1.35
		title = "Night fare" if kind == "town" else title + ", at night"
	if rng.randf() < 0.45:
		var wishes := ["hurry", "gentle", "quiet", "scenic"]
		var wish: String = wishes[rng.randi() % 4]
		if wish == "scenic":
			var via := _pretty_way(rng, start, to)
			var round_km := link.way_km([start, via, to]) if not via.is_empty() and km < 10.0 else -1.0
			if round_km < 0.0 or round_km > km * 2.6 + 3.0:
				wish = "gentle"
			else:
				o["via"] = via
				o["km"] = round_km
		if wish == "hurry":
			factor *= 1.1
		o["wish"] = wish
	o["title"] = title
	o["line"] = "%s to %s" % [start["name"], to["name"]]
	o["sub"] = "%s ★%.1f" % [o["who"], o["stars"]]
	return _offer("taxi", o, start, x, z, factor)


## A place some way beside the straight line between two others.
func _pretty_way(rng: RandomNumberGenerator, a: Dictionary, b: Dictionary) -> Dictionary:
	var mid := Vector2(float(a["x"]) + float(b["x"]), float(a["z"]) + float(b["z"])) * 0.5
	var far := Vector2(float(a["x"]) - float(b["x"]), float(a["z"]) - float(b["z"])).length()
	for p: Dictionary in link.places.places_near(mid.x, mid.y, far + 3200.0):
		var at := Vector2(float(p["x"]), float(p["z"]))
		var round_way := at.distance_to(Vector2(float(a["x"]), float(a["z"]))) + at.distance_to(Vector2(float(b["x"]), float(b["z"])))
		if round_way > far * 1.25 and round_way < far * 2.6 and round_way > 3000.0 and at.distance_to(Vector2(float(b["x"]), float(b["z"]))) > 900.0 and at.distance_to(Vector2(float(a["x"]), float(a["z"]))) > 900.0:
			var spots := link.facility_spots(at.x, at.y, 900.0, [])
			if not spots.is_empty():
				var s: Dictionary = spots[rng.randi() % spots.size()].duplicate()
				s["name"] = p["name"]
				return s
	return {}


## The gate of the nearest airfield, or {}.
func airfield(x: float, z: float, reach: float) -> Dictionary:
	var c := Vector2i(int(floor(x / 3000.0)), int(floor(z / 3000.0)))
	var r := int(ceil(reach / 3000.0))
	var best := {}
	var least := reach
	for j in range(-r, r + 1):
		for i in range(-r, r + 1):
			for dir in 4:
				var key := Vector3i(c.x + i, c.y + j, dir)
				if not link.gen.has_road(key.x, key.y, dir):
					continue
				var s := link.gen.get_site(key.x, key.y, dir)
				if s.is_empty() or int(s["kind"]) != Landmarks.AIRFIELD:
					continue
				var g := Navigator._gate(link.gen, key, s)
				var d := Vector2(float(g["x"]) - x, float(g["z"]) - z).length()
				if d < least:
					least = d
					best = {"x": g["x"], "z": g["z"], "name": PlaceNames.landmark(link.world_seed, key, int(s["kind"])), "kind": "airfield", "road": key, "along": g["along"], "side": 1, "id": Vector3i.ZERO}
	return best


# --- Parcels ---

func parcel(rng: RandomNumberGenerator, x: float, z: float, here: Dictionary = {}) -> Dictionary:
	var van := rng.randf() < 0.3
	var list: Array = Cargo.VAN_LOADS if van else Cargo.PARCELS
	var what: Dictionary = list[rng.randi() % list.size()]
	var from := here
	if from.is_empty():
		var shops := link.facility_spots(x, z, 3500.0, ["depot", "cafe", "station", "services"])
		from = shops[rng.randi() % mini(shops.size(), 6)] if not shops.is_empty() and rng.randf() < 0.6 else link.address(rng, x, z, 150.0, 3200.0)
	if from.is_empty():
		return {}
	var drops: Array = []
	var many := 1 if rng.randf() < 0.65 else rng.randi_range(2, 3)
	var at := from
	var km := 0.0
	for i in many:
		var to := link.address(rng, float(at["x"]), float(at["z"]), 900.0 if i > 0 else 1800.0, _longest(9.0, 1.5, 18.0) if i == 0 else 3500.0)
		if to.is_empty():
			break
		var way := link.road_km(at, to)
		if way < 0.0 or way > 45.0:
			break
		km += way
		drops.append(to)
		at = to
	if drops.is_empty():
		return {}
	var factor := float(what["pay"])
	var urgent: bool = what.get("urgent", false)
	if urgent:
		factor *= 1.08
	factor *= 1.0 + 0.12 * (drops.size() - 1)
	var o := {"kind": "urgent" if urgent else ("fragile" if float(what["fragile"]) > 1.7 else ("round" if drops.size() > 1 else "")), "drops": drops, "km": km, "what": what["name"], "fragile": what["fragile"], "urgent": urgent, "van": van, "seed": rng.randi()}
	if here.is_empty():
		o["from"] = from
	o["to"] = drops[-1]
	o["title"] = "Van delivery" if van else ("Delivery round" if drops.size() > 1 else "Delivery")
	o["line"] = "%s to %s" % [_first_up(String(what["name"])), drops[-1]["name"]] if drops.size() == 1 else "%s, %d stops, last to %s" % [_first_up(String(what["name"])), drops.size(), drops[-1]["name"]]
	o["sub"] = {"urgent": "In a hurry", "fragile": "Fragile", "round": "%d stops" % drops.size()}.get(o["kind"], "")
	return _offer("delivery", o, from, x, z, factor)


static func _first_up(s: String) -> String:
	return s.left(1).to_upper() + s.substr(1)


# --- Loads ---

func haul(rng: RandomNumberGenerator, x: float, z: float, with_trailer: bool) -> Dictionary:
	var yards := link.facility_spots(x, z, 9000.0, ["depot"])
	if yards.is_empty():
		yards = link.facility_spots(x, z, 24000.0, ["depot"])
	if yards.is_empty():
		return {}
	var from: Dictionary = yards[rng.randi() % mini(yards.size(), 4)]
	var most := _longest(9.0, 3.0, 24.0) if not with_trailer else _longest(8.0, 5.0, 70.0)
	var least := 2200.0 if not with_trailer else 6000.0
	var goals: Array = []
	for f in link.facility_spots(float(from["x"]), float(from["z"]), most, ["depot"]):
		if float(f["dist"]) > least:
			goals.append(f)
	if not with_trailer and (goals.is_empty() or rng.randf() < 0.55):
		# A round in the neighbourhood, set down at the door.
		var local := link.facility_spots(float(from["x"]), float(from["z"]), minf(most, 11000.0), ["station", "services", "hospital", "cafe"])
		local = local.filter(func(f: Dictionary) -> bool: return float(f["dist"]) > 1200.0)
		if not local.is_empty():
			goals = local.slice(0, 8)
	if goals.is_empty():
		for f in link.facility_spots(float(from["x"]), float(from["z"]), 30000.0, ["depot"]):
			if float(f["dist"]) > 900.0:
				goals.append(f)
				break
	if goals.is_empty():
		return {}
	var to: Dictionary = goals[rng.randi() % goals.size()]
	var what := Cargo.pick(rng, with_trailer)
	var km := link.road_km(from, to, "truck")
	var straight := Vector2(float(from["x"]) - float(to["x"]), float(from["z"]) - float(to["z"])).length() / 1000.0
	if km < 0.7 or km > straight * 2.4 + 4.0:
		return {} # no road leads there, or only a very long way round
	var factor := float(what["pay"])
	var urgent := bool(what.get("urgent", false)) and rng.randf() < 0.6
	if urgent:
		factor *= 1.12
	var kind: String = "urgent" if urgent else String(what.get("kind", "long" if km > 18.0 else ""))
	var o := {"kind": kind, "from": from, "to": to, "km": km, "what": String(what["name"]).to_lower() if not String(what["name"]).begins_with("A ") else "a" + String(what["name"]).substr(1), "weight": what["weight"], "trailer": what["trailer"], "fragile": what["fragile"], "urgent": urgent, "seed": rng.randi()}
	for pair: Array in [["bay_from", from], ["bay_to", to]]:
		var bays: Array = (link.places.facility(pair[1]["id"]) as Dictionary).get("bays", [])
		if not bays.is_empty():
			o[pair[0]] = (bays[rng.randi() % bays.size()] as Dictionary).duplicate()
	var town := link.near_town(float(to["x"]), float(to["z"]))
	o["title"] = String(Cargo.TRAILER_NAMES[what["trailer"]])
	o["line"] = "%s, %s t, to %s in %s" % [what["name"], String.num(float(what["weight"]), 1).trim_suffix(".0"), to["name"], town]
	if String(to["name"]).contains(town):
		o["line"] = String(o["line"]).trim_suffix(" in " + town)
	o["sub"] = {"urgent": "In a hurry", "fragile": "Fragile", "heavy": "Heavy", "long": "Long way"}.get(kind, "")
	o["needs"] = "lorry" if with_trailer else "truck"
	return _offer("truck", o, from, x, z, factor, "lorry" if with_trailer else "truck")


# --- Lines ---

func bus_line(rng: RandomNumberGenerator, x: float, z: float, n: int) -> Dictionary:
	var towns: Array = link.places.places_near(x, z, 9000.0)
	if towns.is_empty():
		towns = link.places.places_near(x, z, 24000.0)
	if towns.is_empty():
		return {}
	var kind: String = ["city", "suburb", "country"][n % 3]
	var stops: Array = []
	var town: Dictionary = towns[(n / 3) % mini(towns.size(), 3)]
	if kind == "country":
		stops = _country(rng, town, towns)
	else:
		stops = _in_town(rng, town, 4 if kind == "suburb" else 7, 260.0 if kind == "city" else 420.0)
		if stops.size() < 4:
			kind = "country"
			stops = _country(rng, town, towns)
	if stops.size() < 3:
		return {}
	var km := 0.0
	var ways: Array[float] = [0.0]
	for i in range(1, stops.size()):
		var one := link.road_km(stops[i - 1], stops[i], "bus")
		if one < 0.0:
			return {}
		ways.append(one)
		km += one
	if km > 34.0:
		return {}
	var number := ("%d" % rng.randi_range(1, 39)) if kind == "city" else (("%d" % rng.randi_range(40, 99)) if kind == "suburb" else "X%d" % rng.randi_range(1, 20))
	var o := {"kind": kind, "stops": stops, "ways": ways, "number": number, "km": km, "seed": rng.randi(), "to": stops[-1]}
	o["title"] = "%s line %s" % [{"city": "City", "suburb": "Suburban", "country": "Country"}[kind], number]
	o["line"] = "%s to %s, %d stops" % [stops[0]["name"], stops[-1]["name"], stops.size()]
	o["sub"] = "%d min" % roundi((km / 33.0 * 60.0) + stops.size() * 0.45)
	return _offer("bus", o, stops[0], x, z, 1.0)


func _name_stop(s: Dictionary, town: String, used: Dictionary) -> Dictionary:
	var out := s.duplicate()
	var road := String(link.places.road_name(s["road"]))
	var name := road if road != "" else town
	used[name] = int(used.get(name, 0)) + 1
	if int(used[name]) > 1:
		var more := ["North", "Corner", "Park", "Gate", "South", "Bridge", "End"]
		name = "%s %s" % [name, more[(int(used[name]) - 2) % more.size()]]
	out["name"] = name
	return out


## Stops of one settlement in an order that makes a sensible way through it.
func _in_town(rng: RandomNumberGenerator, town: Dictionary, most: int, apart: float) -> Array:
	var all := link.facility_spots(float(town["x"]), float(town["z"]), float(town.get("radius", 500.0)) * 1.4 + 300.0, ["bus_stop"])
	if all.size() < 3:
		return []
	# Begin far out and go to the nearest of the others each time.
	all.reverse()
	var at: Dictionary = all[rng.randi() % maxi(all.size() / 3, 1)]
	var used := {}
	var out: Array = [_name_stop(at, String(town["name"]), used)]
	var left := all.duplicate()
	left.erase(at)
	while out.size() < most and not left.is_empty():
		var best := {}
		var least := 2600.0
		for s: Dictionary in left:
			var d := Vector2(float(s["x"]) - float(at["x"]), float(s["z"]) - float(at["z"])).length()
			if d > apart and d < least:
				least = d
				best = s
		if best.is_empty():
			break
		at = best
		out.append(_name_stop(at, String(town["name"]), used))
		var keep: Array[Dictionary] = []
		for s: Dictionary in left:
			if Vector2(float(s["x"]) - float(at["x"]), float(s["z"]) - float(at["z"])).length() > apart:
				keep.append(s)
		left = keep
	return out


## From one settlement through its neighbours to another, a stop or two in each.
func _country(rng: RandomNumberGenerator, town: Dictionary, towns: Array) -> Array:
	var used := {}
	var out: Array = []
	var at := Vector2(float(town["x"]), float(town["z"]))
	var been := {town["cell"]: true}
	var here := town
	for hop in 4:
		var stops := link.facility_spots(at.x, at.y, float(here.get("radius", 300.0)) * 1.2 + 200.0, ["bus_stop"])
		var last := {}
		for s in stops:
			if last.is_empty() or Vector2(float(s["x"]) - float(last["x"]), float(s["z"]) - float(last["z"])).length() > 300.0:
				last = s
				out.append(_name_stop(s, String(here["name"]), used))
				if out.size() % 2 == 0 or hop == 0:
					break
		var best := {}
		var least := 7500.0
		for p: Dictionary in link.places.places_near(at.x, at.y, 7500.0):
			if not been.has(p["cell"]) and float(p["dist"]) < least and float(p["dist"]) > 1200.0 and (hop > 0 or rng.randf() < 0.7 or towns.size() < 3):
				least = float(p["dist"])
				best = p
		if best.is_empty():
			break
		been[best["cell"]] = true
		here = best
		at = Vector2(float(best["x"]), float(best["z"]))
	return out
