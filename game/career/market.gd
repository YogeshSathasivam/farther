class_name Market
extends RefCounted
## Finds work: trips, parcels, loads and lines near a place. Kinds says what there is, this finds the places for it.
## The same place, day and hour always give the same work, so nothing is gained by looking again. Every offer has been
## checked: its places are there, and a way leads to them that its vehicle can take. Runs on any thread and changes nothing.

const PROFILES := {"taxi": "car", "delivery": "car", "truck": "truck", "bus": "bus"}
const HOURS := 3 # new offers come every so many hours of the day in the game
const WET := ["rain", "storm", "fog", "snow"]
const SPECIAL_PAY := 1.3 # against the usual, for the job of the day

var link: WorldLink
var level := 1
var ratings := {} # trade -> stars
var standing := {} # trade -> 0..3
var known := {} # who one has worked for: name -> [jobs, stars]
var licences: Array = [] # empty: everything is allowed (free drive)
var hour := 12.0
var weather := "fair"
var salt := 0 # the day and part of the day
var day := 0
var special_done := false


## What the search needs to know, taken on the main thread.
static func ask(world_link: WorldLink, career: Career, hours: float, weather_now: String = "fair") -> Market:
	var m := Market.new()
	m.link = world_link
	# All through a part of the day there is the same work.
	m.hour = float(int(hours / HOURS) * HOURS) + HOURS * 0.5
	m.weather = weather_now
	if career != null:
		m.level = career.level()
		for t: String in Economy.TRADES:
			m.ratings[t] = career.rating(t)
			m.standing[t] = career.standing(t)
		m.known = career.known.duplicate(true)
		m.licences = career.licences.duplicate()
		m.day = career.day
		m.special_done = career.special_day == career.day
		m.salt = career.day * 24 + int(hours / HOURS)
	else:
		m.level = 6
		for t: String in Economy.TRADES:
			m.standing[t] = 3
		m.salt = int(hours / HOURS)
	return m


## Work for a trade near a place, nearest first. count: how many to look for.
func find(trade: String, x: float, z: float, count: int = 6) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if Economy.closed(trade):
		return out
	var rng := RandomNumberGenerator.new()
	# Places a few hundred metres apart see the same offers.
	rng.seed = hash([link.world_seed, trade, salt, roundi(x / 1500.0), roundi(z / 1500.0)])
	var here := link.on_road(x, z)
	var on_foot := Vector2(x, z)
	x = roundf(x / 1500.0) * 1500.0
	z = roundf(z / 1500.0) * 1500.0
	var used := {}
	if trade == "taxi":
		var friend := _regular(x, z)
		if not friend.is_empty():
			_take(out, friend, trade, here, on_foot)
			if not out.is_empty() and float(out[0]["away"]) > 9000.0:
				out.clear()
	for i in count * 8:
		# Where the country has little to offer it is asked for longer: three to choose from is the least.
		if out.size() >= count or (i >= count * 3 and out.size() >= 3):
			break
		var kinds := kinds_for(trade, trade == "truck" and i % 2 == 1 and _may("lorry"))
		var kind := Kinds.draw(rng, kinds, used)
		if kind == "":
			break
		used[kind] = int(used.get(kind, 0)) + 1
		var o := make(kind, rng, x, z, i)
		if not o.is_empty():
			_take(out, o, trade, here, on_foot)
	_mark_special(trade, out)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["away"] < b["away"])
	return out


func _take(out: Array[Dictionary], o: Dictionary, trade: String, here: Dictionary, on_foot: Vector2) -> void:
	for other in out:
		if other["line"] == o["line"]:
			return
	var start: Dictionary = o["stops"][0] if trade == "bus" else o["from"]
	if here.is_empty():
		o["away"] = Vector2(float(o["x"]), float(o["z"])).distance_to(on_foot) * 1.4
	else:
		# Whatever has no way to it from here is not offered here.
		var way := link.road_km(here, start, PROFILES[trade], true, trade in ["bus", "truck"])
		if way < 0.0:
			return
		o["away"] = way * 1000.0
		o["off"] = link.facing(here, start, PROFILES[trade], trade in ["bus", "truck"])
	out.append(o)


## The kinds of a trade that are to be had now.
func kinds_for(trade: String, lorry: bool = false) -> Array[String]:
	var out: Array[String] = []
	for id: String in Kinds.ALL:
		var k: Dictionary = Kinds.ALL[id]
		if k["trade"] == trade and bool(k.get("lorry", false)) == lorry and Kinds.offered(id, hour, weather in WET, level, int(standing.get(trade, 0))):
			out.append(id)
	return out


## One offer of a kind near a place, or {} if there are no places for it here.
func make(kind: String, rng: RandomNumberGenerator, x: float, z: float, n: int = 0) -> Dictionary:
	match String(Kinds.ALL[kind]["trade"]):
		"taxi":
			return trip(rng, kind, x, z, 300.0, 3200.0)
		"delivery":
			return parcel(rng, kind, x, z)
		"truck":
			return haul(rng, kind, x, z)
		"bus":
			return bus_line(rng, kind, x, z, n)
	return {}


func _may(licence: String) -> bool:
	return (licences.is_empty() or licences.has(licence)) and not Economy.closed(licence)


func night() -> bool:
	return hour >= 22.0 or hour < 5.5


func rush() -> bool:
	return (hour > 6.8 and hour < 9.2) or (hour > 15.8 and hour < 18.5)


## Longer work comes with experience.
func _longest(first: float, each: float, most: float) -> float:
	return minf(first + each * (level - 1), most) * 1000.0


## What everything about now adds to the pay: a wet road, the rush hour, and how well one is known.
func _extra(trade: String) -> float:
	var f := Economy.rating_factor(float(ratings.get(trade, 4.0))) * Economy.standing_factor(int(standing.get(trade, 0)))
	if weather in ["storm", "snow", "fog"]:
		f *= 1.1
	elif weather == "rain":
		f *= 1.05
	if trade == "taxi" and rush():
		f *= 1.08
	return f


func _offer(kind: String, o: Dictionary, from: Dictionary, x: float, z: float, factor: float = 1.0, rate: String = "") -> Dictionary:
	var k: Dictionary = Kinds.ALL[kind]
	var trade: String = k["trade"]
	o["kind"] = kind
	o["trade"] = trade
	o["icon"] = Economy.TRADES[trade]["icon"]
	if not o.has("title"):
		o["title"] = k["title"]
	if not o.has("sub"):
		o["sub"] = k.get("sub", "")
	o["about"] = k["about"]
	o["factor"] = factor * Kinds.pay(kind) * _extra(trade)
	o["pay"] = roundi(Economy.pay_for(rate if rate != "" else trade, float(o["km"]), float(o["factor"])) / 5.0) * 5
	o["x"] = from["x"]
	o["z"] = from["z"]
	o["away"] = Vector2(float(from["x"]) - x, float(from["z"]) - z).length()
	if not o.has("by"):
		# Somebody at the place where it begins, who may know the driver already.
		var c := Folk.contact(from)
		if not c.is_empty() and trade in ["delivery", "truck"]:
			var times := int((known.get(c["key"], [0, 0.0]) as Array)[0])
			o["by"] = c["key"]
			o["contact"] = c
			o["says"] = Folk.greeting(c, times, absi(int(o.get("seed", 0))) / 7 if times < 2 else 0)
	o["id"] = hash([trade, o["title"], o["line"], int(from["x"]), int(from["z"]), o["pay"]])
	return o


## One job each day pays more. Whoever leaves it loses nothing by it, and tomorrow there is another.
func _mark_special(trade: String, out: Array[Dictionary]) -> void:
	if day <= 0 or special_done or out.is_empty():
		return
	var trades: Array = Economy.TRADES.keys().filter(func(t: String) -> bool: return _may(Economy.TRADES[t]["licence"]))
	if trades.is_empty() or trades[absi(hash([link.world_seed, "special", day])) % trades.size()] != trade:
		return
	var best := 0
	for i in out.size():
		if String(out[i].get("regular", "")) == "" and float(Kinds.ALL[out[i]["kind"]]["share"]) < float(Kinds.ALL[out[best]["kind"]]["share"]):
			best = i
	var o := out[best]
	o["special"] = true
	o["factor"] = float(o["factor"]) * SPECIAL_PAY
	o["pay"] = roundi(float(o["pay"]) * SPECIAL_PAY / 5.0) * 5
	o["id"] = hash([o["id"], "special"])


# --- Taxi ---

## A trip for somebody who waits between two distances from here. from: where they stand already.
func trip(rng: RandomNumberGenerator, kind: String, x: float, z: float, least: float, most: float, from: Dictionary = {}) -> Dictionary:
	var start := from
	var to := {}
	var luggage := false
	match kind:
		"station":
			var near := link.facility_spots(x, z, 9000.0, ["station"])
			if near.is_empty():
				return {}
			var s: Dictionary = near[rng.randi() % mini(near.size(), 3)]
			if start.is_empty() and rng.randf() < 0.5 and float(s["dist"]) < most * 1.6:
				start = s
			else:
				to = s
			luggage = true
		"airfield":
			to = airfield(x, z, 14000.0)
			luggage = true
			if to.is_empty():
				return {}
		"clinic":
			var near := link.facility_spots(x, z, 9000.0, ["hospital"])
			if near.is_empty():
				return {}
			to = near[rng.randi() % mini(near.size(), 2)]
		"night":
			var open := link.facility_spots(x, z, most, ["cafe", "station"])
			if start.is_empty() and not open.is_empty() and rng.randf() < 0.6:
				start = open[rng.randi() % mini(open.size(), 5)]
	if start.is_empty():
		start = link.address(rng, x, z, least, most)
	if start.is_empty():
		return {}
	var o := {"from": start, "seed": rng.randi()}
	o["who"] = TaxiJob.NAMES[rng.randi() % TaxiJob.NAMES.size()]
	o["people"] = 1 if rng.randf() < 0.72 else 2
	o["stars"] = snappedf(rng.randf_range(3.7, 5.0), 0.1)
	if kind == "sights":
		return _tour(rng, o, x, z)
	var sx := float(start["x"])
	var sz := float(start["z"])
	if to.is_empty():
		if kind == "long":
			to = link.address(rng, sx, sz, 5500.0, _longest(9.0, 2.5, 26.0))
		else:
			to = link.address(rng, sx, sz, 700.0, _longest(3.6, 0.5, 6.5))
			if to.is_empty(): # a village on its own: the next one, then
				to = link.address(rng, sx, sz, 700.0, 9000.0)
	if to.is_empty():
		return {}
	var km := link.road_km(start, to)
	if km < 0.7 or km > 40.0:
		return {}
	o["to"] = to
	o["km"] = km
	o["luggage"] = luggage
	if kind == "errand":
		var shop := _on_the_way(rng, start, to, km)
		if shop.is_empty():
			return {}
		o["stop"] = shop["spot"]
		o["km"] = shop["km"]
	var factor := 1.0
	if night() and kind != "night":
		factor *= 1.25
	if kind == "clinic":
		o["wish"] = "gentle"
	elif kind != "errand" and rng.randf() < 0.45:
		factor *= _wish(rng, o, start, to, km)
	o["line"] = "%s to %s" % [WorldLink.full_name(start), WorldLink.full_name(to)]
	o["sub"] = "%s ★%.1f" % [o["who"], o["stars"]]
	return _offer(kind, o, start, x, z, factor)


## What a passenger would like. Returns what it adds to the fare.
func _wish(rng: RandomNumberGenerator, o: Dictionary, start: Dictionary, to: Dictionary, km: float) -> float:
	var wish: String = ["hurry", "gentle", "quiet", "scenic"][rng.randi() % 4]
	if wish == "scenic":
		var via := _pretty_way(rng, start, to)
		var round_km := link.way_km([start, via, to]) if not via.is_empty() and km < 10.0 and weather not in WET and not night() else -1.0
		if round_km < 0.0 or round_km > km * 2.6 + 3.0:
			wish = "gentle"
		else:
			o["via"] = via
			o["km"] = round_km
	o["wish"] = wish
	return 1.1 if wish == "hurry" else 1.0


## A café or shop that is not much of a detour: {spot, km (of the whole way)}, or {}.
func _on_the_way(rng: RandomNumberGenerator, a: Dictionary, b: Dictionary, km: float) -> Dictionary:
	var mid := Vector2(float(a["x"]) + float(b["x"]), float(a["z"]) + float(b["z"])) * 0.5
	var list := link.facility_spots(mid.x, mid.y, maxf(km * 700.0, 1200.0), ["cafe", "services"])
	list.append_array(link.lot_spots(mid.x, mid.y, maxf(km * 500.0, 900.0), [LotUse.SHOP]).slice(0, 12))
	for go in mini(list.size(), 6):
		var s: Dictionary = list[rng.randi() % list.size()]
		if _apart(s, a) < 350.0 or _apart(s, b) < 350.0:
			continue
		var whole := link.way_km([a, s, b])
		if whole > 0.0 and whole < km * 1.7 + 1.5:
			return {"spot": s, "km": whole}
	return {}


static func _apart(a: Dictionary, b: Dictionary) -> float:
	return Vector2(float(a["x"]) - float(b["x"]), float(a["z"]) - float(b["z"])).length()


## A round past two or three places worth seeing, and back to where it began.
func _tour(rng: RandomNumberGenerator, o: Dictionary, x: float, z: float) -> Dictionary:
	var start: Dictionary = o["from"]
	var spots: Array = [start]
	var names: Array[String] = []
	var list := lovely(float(start["x"]), float(start["z"]), 7000.0)
	for p: Dictionary in link.places.places_near(float(start["x"]), float(start["z"]), 7000.0):
		if list.size() >= 6:
			break
		if float(p["dist"]) > 1500.0:
			var near := link.facility_spots(float(p["x"]), float(p["z"]), 900.0, ["cafe", "bus_stop", "parking", "station"])
			if not near.is_empty():
				var s: Dictionary = near[0].duplicate()
				s["name"] = p["name"]
				list.append(s)
	for go in 8:
		if spots.size() >= 4 or list.is_empty():
			break
		var s: Dictionary = list.pop_at(rng.randi() % mini(list.size(), 5))
		var good := not names.has(s["name"])
		for other: Dictionary in spots:
			good = good and _apart(s, other) > 1100.0
		if good and link.road_km(spots[-1], s) > 0.0:
			spots.append(s)
			names.append(String(s["name"]))
	if spots.size() < 3:
		return {}
	var home := start.duplicate()
	spots.append(home)
	var km := link.way_km(spots)
	if km < 3.0 or km > 26.0:
		return {}
	o["to"] = home
	o["vias"] = spots.slice(1, -1)
	o["km"] = km
	o["people"] = 2
	o["wish"] = "gentle"
	for i in names.size():
		if names[i].begins_with("The "):
			names[i] = "the " + names[i].substr(4)
	o["line"] = "From %s past %s and back" % [start["name"], " and ".join(names) if names.size() < 3 else "%s, %s and %s" % [names[0], names[1], names[2]]]
	o["sub"] = "%s ★%.1f" % [o["who"], o["stars"]]
	return _offer("sights", o, start, x, z)


## A place some way beside the straight line between two others.
func _pretty_way(rng: RandomNumberGenerator, a: Dictionary, b: Dictionary) -> Dictionary:
	var mid := Vector2(float(a["x"]) + float(b["x"]), float(a["z"]) + float(b["z"])) * 0.5
	var far := _apart(a, b)
	for p: Dictionary in link.places.places_near(mid.x, mid.y, far + 3200.0):
		var round_way := _apart(p, a) + _apart(p, b)
		if round_way > far * 1.25 and round_way < far * 2.6 and round_way > 3000.0 and _apart(p, b) > 900.0 and _apart(p, a) > 900.0:
			var spots := link.facility_spots(float(p["x"]), float(p["z"]), 900.0, [])
			if not spots.is_empty():
				var s: Dictionary = spots[rng.randi() % spots.size()].duplicate()
				s["name"] = p["name"]
				return s
	return {}


## Viewpoints, lighthouses, chapels, castles and stone circles near a point, nearest first.
func lovely(x: float, z: float, reach: float) -> Array[Dictionary]:
	var c := Vector2i(int(floor(x / 3000.0)), int(floor(z / 3000.0)))
	var r := int(ceil(reach / 3000.0))
	var out: Array[Dictionary] = []
	for j in range(-r, r + 1):
		for i in range(-r, r + 1):
			for dir in 4:
				if not link.gen.has_road(c.x + i, c.y + j, dir):
					continue
				for s: Dictionary in link.gen.get_spots(c.x + i, c.y + j, dir):
					if not int(s["kind"]) in [Sights.VIEW, Sights.LIGHTHOUSE, Sights.CHAPEL, Sights.CASTLE, Sights.STONES]:
						continue
					var gx := float(s["x"]) + float(s["vx"]) * float(s["road_v"])
					var gz := float(s["z"]) + float(s["vz"]) * float(s["road_v"])
					var d := Vector2(gx - x, gz - z).length()
					if d < reach:
						var key := Vector3i(c.x + i, c.y + j, dir)
						var g := Navigator._gate(link.gen, key, s)
						out.append({"x": gx, "z": gz, "name": PlaceNames.spot(link.world_seed, int(s["salt"]), int(s["kind"])), "kind": "sight", "road": key, "along": g["along"], "side": 1, "id": Vector3i.ZERO, "dist": d})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return out


## Airfields, quarries and race circuits near a point, nearest first, as spots at their gates.
func sites(x: float, z: float, reach: float, only: int = -1) -> Array[Dictionary]:
	var c := Vector2i(int(floor(x / 3000.0)), int(floor(z / 3000.0)))
	var r := int(ceil(reach / 3000.0))
	var out: Array[Dictionary] = []
	for j in range(-r, r + 1):
		for i in range(-r, r + 1):
			for dir in 4:
				var key := Vector3i(c.x + i, c.y + j, dir)
				if not link.gen.has_road(key.x, key.y, dir):
					continue
				var s := link.gen.get_site(key.x, key.y, dir)
				if s.is_empty() or (only >= 0 and int(s["kind"]) != only):
					continue
				var g := Navigator._gate(link.gen, key, s)
				var d := Vector2(float(g["x"]) - x, float(g["z"]) - z).length()
				if d < reach:
					out.append({"x": g["x"], "z": g["z"], "name": PlaceNames.landmark(link.world_seed, key, int(s["kind"])), "kind": "sight", "road": key, "along": g["along"], "side": 1, "id": Vector3i.ZERO, "dist": d})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["dist"] < b["dist"])
	return out


## The gate of the nearest airfield, or {}.
func airfield(x: float, z: float, reach: float) -> Dictionary:
	var list := sites(x, z, reach, Landmarks.AIRFIELD)
	return list[0] if not list.is_empty() else {}


## Somebody who has a place of their own near where careers begin, and goes the same way each time. {} if nobody asks now.
func _regular(x: float, z: float) -> Dictionary:
	var home := link.home()
	if home.is_empty() or Vector2(float(home["x"]) - x, float(home["z"]) - z).length() > 14000.0:
		return {}
	# One of them at most, and not all the time.
	var turn := RandomNumberGenerator.new()
	turn.seed = hash([link.world_seed, "regular", salt])
	if turn.randf() > 0.55:
		return {}
	var first := turn.randi() % Folk.REGULARS.size()
	for i in Folk.REGULARS.size():
		var n := (first + i) % Folk.REGULARS.size()
		var r: Dictionary = Folk.REGULARS[n]
		var now := false
		for s: Array in r["hours"]:
			now = now or (hour >= float(s[0]) and hour < float(s[1]))
		if not now or (r["to"] == "sights" and weather in WET):
			continue
		# The same address and the same way, whenever they ask. If no way leads there, they live somewhere else.
		var o := {}
		for go in 12:
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([link.world_seed, "lives", n, go / 3])
			var at := lives(n, go / 3)
			if at.is_empty() or Vector2(float(at["x"]) - x, float(at["z"]) - z).length() > 5500.0:
				continue
			for skip in go % 3:
				rng.randi()
			o = trip(rng, r["to"], float(at["x"]), float(at["z"]), 0.0, 0.0, at)
			if not o.is_empty():
				break
		if o.is_empty():
			continue
		var times := int((known.get(r["who"], [0, 0.0]) as Array)[0])
		o["who"] = r["who"]
		o["people"] = 1
		o["by"] = r["who"]
		o["regular"] = r["who"]
		o["stars"] = 5.0
		o["sub"] = r["who"] if times == 0 else "%s, again" % r["who"]
		o["story"] = Folk.story(r["who"], times)
		if times > 0:
			o["says"] = "%s is asking for you" % r["who"]
		o["seed"] = absi(hash(r["who"])) # always the same looks
		if r["to"] != "sights" and not o.has("via") and not o.has("stop"):
			o["wish"] = r.get("wish", "")
		o["about"] = "Somebody who asks for you by name." if times > 0 else "Somebody from round here, who takes a taxi often."
		o["id"] = hash([o["id"], r["who"], times])
		return o
	return {}


## Where one of the regulars lives: the first place, or the next ones, for when nobody gets away from the first.
func lives(n: int, go: int) -> Dictionary:
	var home := link.home()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([link.world_seed, "lives", n, go])
	return link.address(rng, float(home["x"]), float(home["z"]), 300.0, 6000.0)


# --- Parcels ---

func parcel(rng: RandomNumberGenerator, kind: String, x: float, z: float) -> Dictionary:
	var what: Dictionary = Cargo.draw(rng, kind)
	var van := kind in ["van", "move"]
	var from := {}
	match kind:
		"food", "flowers", "supplies":
			var shops: Array = link.facility_spots(x, z, 5000.0, {"food": ["cafe"], "flowers": [], "supplies": ["depot", "services"]}[kind]) if kind != "flowers" else link.lot_spots(x, z, 3500.0, [LotUse.SHOP])
			if shops.is_empty():
				return {}
			from = shops[rng.randi() % mini(shops.size(), 6)]
		"move":
			from = link.address(rng, x, z, 150.0, 3200.0)
		_:
			var shops := link.facility_spots(x, z, 3500.0, ["depot", "cafe", "station", "services"])
			from = shops[rng.randi() % mini(shops.size(), 6)] if not shops.is_empty() and rng.randf() < 0.6 else link.address(rng, x, z, 150.0, 3200.0)
	if from.is_empty():
		return {}
	var many: int = {"round": rng.randi_range(3, 5), "food": rng.randi_range(1, 3), "supplies": rng.randi_range(2, 3)}.get(kind, 1)
	var drops: Array = []
	var at := from
	var km := 0.0
	for i in many:
		var to := {}
		match kind:
			"food":
				to = link.address(rng, float(at["x"]), float(at["z"]), 500.0, 3500.0)
			"flowers":
				var halls := link.lot_spots(float(at["x"]), float(at["z"]), 9000.0, [LotUse.CHURCH, LotUse.HALL, LotUse.HOTEL]).filter(func(f: Dictionary) -> bool: return float(f["dist"]) > 1200.0)
				to = halls[rng.randi() % mini(halls.size(), 6)] if not halls.is_empty() else {}
			"supplies":
				var cafes := link.facility_spots(float(at["x"]), float(at["z"]), 7000.0, ["cafe"]).filter(func(f: Dictionary) -> bool: return float(f["dist"]) > 400.0 and not drops.any(func(d: Dictionary) -> bool: return d["id"] == f["id"]))
				to = cafes[rng.randi() % mini(cafes.size(), 3)] if not cafes.is_empty() else {}
			"round":
				to = link.address(rng, float(at["x"]), float(at["z"]), 350.0, 2600.0)
			_:
				to = link.address(rng, float(at["x"]), float(at["z"]), 1800.0, _longest(9.0, 1.5, 18.0))
		if to.is_empty():
			break
		var way := link.road_km(at, to)
		if way < 0.0 or way > 45.0:
			break
		km += way
		drops.append(to)
		at = to
	if drops.is_empty() or (kind == "round" and drops.size() < 2) or km < 0.4:
		return {}
	var o := {"drops": drops, "km": km, "what": what["name"], "fragile": what["fragile"], "urgent": kind in ["urgent", "food", "flowers"], "van": van, "seed": rng.randi(), "from": from, "to": drops[-1]}
	var goods := _first_up(String(what["name"]))
	o["line"] = "%s to %s" % [goods, drops[-1]["name"]] if drops.size() == 1 else "%s, %d stops, last to %s" % [goods, drops.size(), drops[-1]["name"]]
	if drops.size() > 1:
		o["sub"] = "%d stops%s" % [drops.size(), ", while it is hot" if kind == "food" else ""]
	return _offer(kind, o, from, x, z, float(what["pay"]) * (1.0 + 0.12 * (drops.size() - 1)))


static func _first_up(s: String) -> String:
	return s.left(1).to_upper() + s.substr(1)


# --- Loads ---

func haul(rng: RandomNumberGenerator, kind: String, x: float, z: float) -> Dictionary:
	var with_trailer := bool(Kinds.ALL[kind].get("lorry", false))
	var yards := link.facility_spots(x, z, 9000.0, ["depot"])
	if yards.is_empty():
		yards = link.facility_spots(x, z, 24000.0, ["depot"])
	if yards.is_empty():
		return {}
	var from: Dictionary = yards[rng.randi() % mini(yards.size(), 4)]
	var fx := float(from["x"])
	var fz := float(from["z"])
	var what := Cargo.pick(rng, kind, with_trailer)
	if kind == "shops":
		return _supply_round(rng, from, what, x, z)
	var most := (_longest(9.0, 3.0, 24.0) if kind != "swap" else 12000.0) if not with_trailer else (_longest(8.0, 5.0, 34.0) if kind != "haul" else _longest(20.0, 5.0, 60.0))
	var least := 2200.0 if not with_trailer else (6000.0 if kind != "haul" else 18000.0)
	var goals: Array = []
	if most < 12500.0:
		goals = link.facility_spots(fx, fz, most, ["depot"]).filter(func(f: Dictionary) -> bool: return float(f["dist"]) > least)
	else:
		# Far away it is enough to look round some places, not at the whole country.
		for go in 4:
			var way := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(least + 2000.0, most)
			goals = link.facility_spots(fx + way.x, fz + way.y, 4500.0, ["depot"]).filter(func(f: Dictionary) -> bool: return _apart(f, from) > least)
			if not goals.is_empty():
				break
	if not with_trailer and kind != "swap" and bool(what.get("door", false)) and (goals.is_empty() or rng.randf() < 0.55):
		# In the neighbourhood, set down at the door.
		var local := link.facility_spots(fx, fz, minf(most, 11000.0), ["station", "services", "hospital", "cafe"]).filter(func(f: Dictionary) -> bool: return float(f["dist"]) > 1200.0)
		if not local.is_empty():
			goals = local.slice(0, 8)
	if goals.is_empty() and kind != "haul":
		goals = link.facility_spots(fx, fz, 14000.0, ["depot"]).filter(func(f: Dictionary) -> bool: return float(f["dist"]) > 900.0).slice(0, 1)
	if goals.is_empty():
		return {}
	var to: Dictionary = goals[rng.randi() % goals.size()]
	var km := link.road_km(from, to, "lorry" if with_trailer else "truck")
	if km < 0.7 or km > _apart(from, to) / 1000.0 * 2.4 + 4.0:
		return {} # no road leads there, or only a very long way round
	var o := {"from": from, "to": to, "km": km, "what": _in_words(what), "weight": what["weight"], "trailer": what["trailer"], "fragile": what["fragile"], "urgent": kind in ["chilled", "trailer_cold"], "seed": rng.randi()}
	if kind == "swap":
		var home := link.road_km(to, from, "truck")
		if home < 0.0:
			return {}
		o["back"] = true
		o["km"] = km + home
	for pair: Array in [["bay_from", from], ["bay_to", to]]:
		var f: Dictionary = link.places.facility(pair[1]["id"])
		var bays: Array = f.get("bays", []) if not with_trailer or f.is_empty() else WorldLink.lorry_bays(f)
		if not bays.is_empty():
			o[pair[0]] = (bays[rng.randi() % bays.size()] as Dictionary).duplicate()
	if with_trailer and not (o.has("bay_from") and o.has("bay_to")):
		return {} # nowhere to pick a trailer up or to leave it
	if kind == "trailer":
		o["title"] = String(Cargo.TRAILER_NAMES[what["trailer"]])
	o["line"] = "%s, %s t, to %s" % [what["name"], tonnes(float(what["weight"])), WorldLink.full_name(to)]
	o["needs"] = "lorry" if with_trailer else "truck"
	return _offer(kind, o, from, x, z, float(what["pay"]) * (0.92 if kind == "swap" else 1.0), "lorry" if with_trailer else "truck")


static func tonnes(t: float) -> String:
	return String.num(t, 1).trim_suffix(".0")


static func _in_words(what: Dictionary) -> String:
	var name := String(what["name"])
	return name.left(1).to_lower() + name.substr(1)


## From one yard to the doors of several places.
func _supply_round(rng: RandomNumberGenerator, from: Dictionary, what: Dictionary, x: float, z: float) -> Dictionary:
	var drops: Array = []
	var at := from
	var km := 0.0
	for i in rng.randi_range(2, 4):
		var list := link.facility_spots(float(at["x"]), float(at["z"]), 6500.0, ["cafe", "services", "station", "hospital"]).filter(func(f: Dictionary) -> bool: return float(f["dist"]) > 600.0 and not drops.any(func(d: Dictionary) -> bool: return d["id"] == f["id"]))
		if list.is_empty():
			break
		var to: Dictionary = list[rng.randi() % mini(list.size(), 4)]
		var way := link.road_km(at, to, "truck")
		if way < 0.0 or way > 16.0:
			continue
		km += way
		drops.append(to)
		at = to
	if drops.size() < 2:
		return {}
	var o := {"from": from, "to": drops[-1], "drops": drops, "km": km, "what": _in_words(what), "weight": what["weight"], "trailer": "", "fragile": what["fragile"], "urgent": false, "seed": rng.randi(), "needs": "truck"}
	var bays: Array = (link.places.facility(from["id"]) as Dictionary).get("bays", [])
	if not bays.is_empty():
		o["bay_from"] = (bays[rng.randi() % bays.size()] as Dictionary).duplicate()
	o["line"] = "%s, %s t, for %d places, last %s" % [what["name"], tonnes(float(what["weight"])), drops.size(), WorldLink.full_name(drops[-1])]
	o["sub"] = "%d stops" % drops.size()
	return _offer("shops", o, from, x, z, float(what["pay"]) * (1.0 + 0.1 * (drops.size() - 1)))


# --- Lines ---

func bus_line(rng: RandomNumberGenerator, kind: String, x: float, z: float, n: int) -> Dictionary:
	var towns: Array = link.places.places_near(x, z, 9000.0)
	if towns.is_empty():
		towns = link.places.places_near(x, z, 24000.0)
	if towns.is_empty():
		return {}
	# Not every place has a round that a bus can drive: then the next one is asked.
	var stops: Array = []
	for go in mini(towns.size(), 4):
		stops = _stops_for(rng, kind, towns[(n / 3 + go) % mini(towns.size(), 5)], towns)
		if stops.size() >= 3:
			break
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
	if km > 34.0 or km < 0.8:
		return {}
	var number: String
	match kind:
		"city":
			number = "%d" % rng.randi_range(1, 39)
		"suburb":
			number = "%d" % rng.randi_range(40, 99)
		"night_bus":
			number = "N%d" % rng.randi_range(1, 9)
		"school":
			number = "S%d" % rng.randi_range(1, 9)
		"match":
			number = "M%d" % rng.randi_range(1, 4)
		"express":
			number = "X%d" % rng.randi_range(1, 20)
		_:
			number = "%d" % rng.randi_range(100, 189)
	var o := {"stops": stops, "ways": ways, "number": number, "km": km, "seed": rng.randi(), "to": stops[-1]}
	o["title"] = "%s %s" % [Kinds.text(kind, "title"), number]
	o["line"] = "%s to %s, %d stops" % [stops[0]["name"], stops[-1]["name"], stops.size()]
	var minutes := "%d min" % roundi(km / BusJob.PACE * 60.0 + stops.size() * BusJob.AT_A_STOP / 60.0)
	o["sub"] = minutes if Kinds.text(kind, "sub") == "" else "%s, %s" % [Kinds.text(kind, "sub"), minutes]
	return _offer(kind, o, stops[0], x, z)


func _stops_for(rng: RandomNumberGenerator, kind: String, town: Dictionary, towns: Array) -> Array:
	var stops: Array = []
	match kind:
		"city":
			stops = _in_town(rng, town, 7, 260.0)
		"suburb":
			stops = _in_town(rng, town, 4, 420.0)
		"night_bus":
			stops = _in_town(rng, town, 5, 420.0) if rng.randf() < 0.5 else _country(rng, town, towns)
		"school":
			stops = _to_lot(rng, town, LotUse.SCHOOL, 4, hour >= 11.0)
		"match":
			stops = _to_lot(rng, town, LotUse.STADIUM, 2)
		"express":
			var all := _country(rng, town, towns)
			if all.size() >= 4:
				stops = _joined([all[0], all[all.size() / 2], all[-1]])
		_:
			stops = _country(rng, town, towns)
	return stops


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


## The nearest of some stops that a bus gets to without turning round in the street or a long detour, or {}.
func _next_stop(at: Dictionary, list: Array, apart: float, far: float) -> Dictionary:
	var near := list.filter(func(s: Dictionary) -> bool: return _apart(s, at) > apart and _apart(s, at) < far)
	near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _apart(a, at) < _apart(b, at))
	var best := {}
	var least := INF
	for s: Dictionary in near.slice(0, 8):
		var way := link.road_km(at, s, "bus")
		if way > 0.0 and way * 1000.0 < _apart(s, at) * 1.7 + 300.0:
			return s
		if way > 0.0 and way * 1000.0 < _apart(s, at) * 2.6 + 900.0 and way < least:
			least = way
			best = s
	return best


## Leaves out stops that no way leads to from the one before.
func _joined(stops: Array) -> Array:
	var out: Array = []
	for s: Dictionary in stops:
		if out.is_empty() or link.road_km(out[-1], s, "bus") > 0.0:
			out.append(s)
	return out


## Stops of one settlement in an order that makes a sensible way through it.
func _in_town(rng: RandomNumberGenerator, town: Dictionary, most: int, apart: float) -> Array:
	var all := link.facility_spots(float(town["x"]), float(town["z"]), float(town.get("radius", 500.0)) * 1.4 + 300.0, ["bus_stop"])
	if all.size() < 3:
		return []
	# Begin far out and go to the nearest of the others each time.
	all.reverse()
	for go in 3:
		var out := _through(all, all[rng.randi() % maxi(all.size() / 3, 1)], String(town["name"]), most, apart)
		if out.size() >= mini(most, 4):
			return out
	return []


func _through(all: Array, at: Dictionary, town: String, most: int, apart: float) -> Array:
	var used := {}
	var out: Array = [_name_stop(at, town, used)]
	var left: Array = all.duplicate()
	left.erase(at)
	while out.size() < most and not left.is_empty():
		var best := _next_stop(at, left, apart, 2600.0)
		if best.is_empty():
			break
		at = best
		out.append(_name_stop(at, town, used))
		left = left.filter(func(s: Dictionary) -> bool: return _apart(s, at) > apart)
	return out


## From one settlement through its neighbours to another, a stop or two in each. A stop lies on one side of its road:
## some lead the wrong way, so several are tried to begin with.
func _country(rng: RandomNumberGenerator, town: Dictionary, towns: Array) -> Array:
	var first := link.facility_spots(float(town["x"]), float(town["z"]), float(town.get("radius", 300.0)) * 1.2 + 200.0, ["bus_stop"])
	var best: Array = []
	for go in mini(first.size(), 4):
		var out := _past_villages(rng, town, towns, first[go])
		if out.size() > best.size():
			best = out
		if best.size() >= 4:
			break
	return best


func _past_villages(rng: RandomNumberGenerator, town: Dictionary, towns: Array, first: Dictionary) -> Array:
	var used := {}
	var out: Array = []
	var at := Vector2(float(town["x"]), float(town["z"]))
	var been := {town["cell"]: true}
	var here := town
	for hop in 4:
		var stops: Array = link.facility_spots(at.x, at.y, float(here.get("radius", 300.0)) * 1.2 + 200.0, ["bus_stop"])
		for again in (1 if hop == 0 or out.size() % 2 == 1 else 2):
			var s: Dictionary = first if out.is_empty() else _next_stop(out[-1], stops, 300.0, 9000.0)
			if s.is_empty():
				break
			out.append(_name_stop(s, String(here["name"]), used))
			stops.erase(s)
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


## Some stops of a settlement and then a building in it, such as a school, or the other way round. A stop lies on one
## side of its street, so not every one leads there: several are tried.
func _to_lot(rng: RandomNumberGenerator, town: Dictionary, use: int, most: int, back: bool = false) -> Array:
	var lots := link.lot_spots(float(town["x"]), float(town["z"]), 4500.0, [use]).slice(0, 3)
	var turn := rng.randi()
	for go in mini(lots.size() * 2, 5):
		var end: Dictionary = lots[(turn + go) % lots.size()].duplicate()
		end["name"] = "School" if use == LotUse.SCHOOL else "Stadium"
		if back:
			var all := link.facility_spots(float(end["x"]), float(end["z"]), 3500.0, ["bus_stop"])
			var home := _through(all, end, String(town["name"]), most + 1, 420.0)
			home[0] = end
			if home.size() >= 3:
				return home
			continue
		var out := _in_town(rng, town, most, 420.0)
		while out.size() > 1 and (_apart(out[-1], end) < 250.0 or link.road_km(out[-1], end, "bus") < 0.0):
			out.pop_back()
		if out.size() >= 2 and link.road_km(out[-1], end, "bus") > 0.0:
			out.append(end)
			return out
	return []