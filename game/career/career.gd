class_name Career
extends RefCounted
## The driver's working life: money, experience, ratings, licences, vehicles with what is fitted to them, a
## record of each day and medals. There is one, kept in a file that is written whole and then swapped in, with
## the one before it beside it. Nothing here is touched in free drive.

signal changed

const VERSION := 1
const PATH := "user://career.json"
const DAYS_KEPT := 60
const LOG_KEPT := 40

static var _me: Career
static var _path := ""

var path := PATH
var fresh := true # nothing has been done in it yet
var trouble := "" # what to tell the player about a file that could not be read

var owed := 0 # had on credit, and not paid back yet
var money := Economy.START_MONEY
var xp := 0
var ratings := {} # trade -> [stars, jobs]
var licences: Array[String] = ["car"]
var vehicles := {} # id -> {given, fitted: {part: step}, fuel, km}
var active := "hatchback" # the vehicle of one's own that is driven
var day := 1
var clock := 8.5 # hour of the day
var home_seed := 0 # the number of the world it takes place in; 0 until the first drive
var at := {} # where the last drive ended: {x, z, fx, fz}
var days := [] # [{day, income, fuel, repairs, fines, bought, jobs, km}], the newest last
var log := [] # [{day, clock, text, amount}], the newest last
var stats := {}
var medals := {} # challenge id -> [medal 1..3, points]
var seen := {} # hints and first times: name -> true
var bill := 0.0 # knocks between jobs, not paid yet
var held := {} # the job in hand, as HeldJob packs it
var known := {} # who one has worked for: name -> [jobs, stars on average, the day of the last one]
var special_day := 0 # the last day on which the job of the day was done
var _unknown := {} # what the file held that this version does not know: kept, and written back
var _dirty := false
var _writing := -1 # the task that writes the file during a drive
var _wrote := true


# --- The one career ---

static func me() -> Career:
	if _me == null:
		_me = Career.new()
		_me.path = where()
		_me.load_file()
	return _me


## Automated runs and tests have a file of their own, new every time. With --saves=<folder> it is kept in that folder,
## for tests that quit the game and start it again.
static func where() -> String:
	if _path == "" and Args.text("saves") != "":
		DirAccess.make_dir_recursive_absolute(Args.text("saves"))
		_path = Args.text("saves").path_join("career.json")
	elif _path == "":
		_path = PATH
		if Settings.sandbox:
			_path = "user://career_try_%d.json" % OS.get_process_id()
			_sweep()
			_remove(_path)
	return _path


## Files left by automated runs that have ended.
static func _sweep() -> void:
	for f in DirAccess.get_files_at("user://"):
		if f.begins_with("career_try_") and Time.get_unix_time_from_system() - FileAccess.get_modified_time("user://" + f) > 7200.0:
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://" + f))


static func _remove(p: String) -> void:
	for end: String in ["", ".bak", ".new"]:
		if FileAccess.file_exists(p + end):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p + end))


## Forgets the one in use, so that it is read from its file again. For tests.
static func let_go() -> void:
	if _me != null:
		_me.settle()
	_me = null


## Takes away the file of an automated run.
static func tidy_up() -> void:
	if _me != null:
		_me.settle()
	if Settings.sandbox and _path != "" and _path != PATH and Args.text("saves") == "":
		_remove(_path)
	_me = null


## Everything from the beginning. The old file stays beside it once as career.json.old.
func start_again() -> void:
	if FileAccess.file_exists(path):
		_copy(path, path + ".old")
	var clean := Career.new()
	_take(clean._give())
	fresh = true
	trouble = ""
	_dirty = true
	save()
	changed.emit()


func _init() -> void:
	vehicles["hatchback"] = _new_vehicle(true)
	for trade: String in Economy.TRADES:
		ratings[trade] = [4.0, 0]


static func _new_vehicle(given: bool) -> Dictionary:
	return {"given": given, "fitted": {}, "fuel": 1.0, "km": 0.0, "wear": 0.0}


# --- Money ---

func today() -> Dictionary:
	if days.is_empty() or int(days[-1]["day"]) != day:
		days.append({"day": day, "income": 0, "fuel": 0, "repairs": 0, "fines": 0, "bought": 0, "jobs": 0, "km": 0.0})
		while days.size() > DAYS_KEPT:
			days.pop_front()
	return days[-1]


func _write(kind: String, amount: int, text: String) -> void:
	var t := today()
	t[kind] = int(t[kind]) + absi(amount)
	if text != "":
		log.append({"day": day, "clock": clock, "text": text, "amount": amount})
		while log.size() > LOG_KEPT:
			log.pop_front()
	money = maxi(money + amount, 0)
	fresh = false
	_dirty = true
	changed.emit()


func earn(amount: int, text: String) -> void:
	_write("income", maxi(amount, 0), text)
	count("earned", maxi(amount, 0))
	var back := back_from(amount)
	if back > 0:
		owed -= back
		_write("bought", -back, "Paid back" if owed > 0 else "Paid back, nothing owed any more")


# --- Credit ---
# Nobody may come to a stop for want of money: the licence that opens work, fuel and help can be had now and paid later.

## What goes towards the credit from a payment.
func back_from(amount: int) -> int:
	return mini(owed, ceili(maxi(amount, 0) * Economy.CREDIT_BACK))


## Puts something on the credit. Beyond the most that anybody owes it is on the house.
func on_credit(amount: int) -> void:
	owed += clampi(amount, 0, maxi(Economy.CREDIT_MOST - owed, 0))
	_dirty = true
	changed.emit()


## Whether there is any work with the licences held. A vehicle can always be borrowed for it.
func has_work() -> bool:
	return licences.any(func(l: String) -> bool: return not Economy.closed(_trade_of(l)))


## The licence that is given now and paid later, or "": only without any work, and without the money for one that has some.
func licence_on_credit() -> String:
	if has_work():
		return ""
	var best := ""
	for early: bool in [false, true]: # one that needs a higher level only if there is no other at all
		for l: String in Economy.LICENCES:
			var d: Dictionary = Economy.LICENCES[l]
			if has_licence(l) or Economy.closed(_trade_of(l)) or level() < int(d["level"]) and not early:
				continue
			if best == "" or int(d["price"]) < int(Economy.LICENCES[best]["price"]):
				best = l
		if best != "":
			break
	return best if best != "" and money < int(Economy.LICENCES[best]["price"]) else ""


static func _trade_of(licence: String) -> String:
	return "delivery" if licence == "car" else licence


## Pays for something if there is enough. kind: fuel, repairs, fines, bought.
func spend(amount: int, kind: String, text: String) -> bool:
	if amount > money:
		return false
	_write(kind, -maxi(amount, 0), text)
	return true


## Pays what can be paid, and the rest is let go. Returns what was paid.
func spend_what_there_is(amount: int, kind: String, text: String) -> int:
	var paid := clampi(amount, 0, money)
	if paid > 0:
		_write(kind, -paid, text)
	return paid


## Knocks between jobs are put on a bill, paid when the drive ends or the next job is done.
func settle_bill() -> int:
	var due := roundi(bill)
	bill = 0.0
	return spend_what_there_is(mini(due, maxi(money / 4, 0)), "repairs", "Repairs") if due > 0 else 0


# --- Experience and ratings ---

func level() -> int:
	return Economy.level_of(xp)


## How far to the next level, 0 to 1.
func level_share() -> float:
	var l := level()
	var from := Economy.xp_for(l)
	return clampf(float(xp - from) / float(Economy.xp_for(l + 1) - from), 0.0, 1.0)


func rating(trade: String) -> float:
	return float((ratings.get(trade, [4.0, 0]) as Array)[0])


func jobs_done(trade: String = "") -> int:
	if trade != "":
		return int((ratings.get(trade, [4.0, 0]) as Array)[1])
	var n := 0
	for t: String in ratings:
		n += int(ratings[t][1])
	return n


func standing(trade: String) -> int:
	return Economy.standing(jobs_done(trade), rating(trade))


## How often one has worked for somebody.
func times(who: String) -> int:
	return int((known.get(who, [0]) as Array)[0])


## Somebody one worked for remembers it. Of very many, those not seen for longest are forgotten.
func remember(who: String, stars: float) -> void:
	var k: Array = known.get(who, [0, stars, day])
	var n := int(k[0])
	known[who] = [n + 1, lerpf(float(k[1]), stars, 1.0 / (mini(n, 9) + 1.0)), day]
	if known.size() > 160:
		var oldest := ""
		for other: String in known:
			if oldest == "" or int(known[other][2]) < int(known[oldest][2]):
				oldest = other
		known.erase(oldest)
	_dirty = true


## Books a finished job. what: {trade, stars, total, xp, km, title}. Returns the new level if one was reached, else 0.
func finish_job(what: Dictionary) -> int:
	var before := level()
	var trade: String = what["trade"]
	var r: Array = ratings.get(trade, [4.0, 0])
	ratings[trade] = [Economy.new_rating(float(r[0]), int(r[1]), float(what["stars"])), int(r[1]) + 1]
	xp += maxi(int(what["xp"]), 0)
	earn(int(what["total"]), String(what["title"]))
	today()["jobs"] = int(today()["jobs"]) + 1
	count("jobs")
	count("jobs_" + trade)
	count("job_km", float(what.get("km", 0.0)))
	if float(what["stars"]) >= 4.8:
		count("perfect")
	most("best_pay", float(what["total"]))
	settle_bill()
	save()
	return level() if level() > before else 0


## A job given up: a small mark, and nothing to pay.
func drop_job(trade: String, mark: float = 0.06) -> void:
	var r: Array = ratings.get(trade, [4.0, 0])
	ratings[trade] = [clampf(float(r[0]) - mark, 1.0, 5.0), int(r[1])]
	fresh = false
	_dirty = true
	changed.emit()


# --- Licences ---

func has_licence(id: String) -> bool:
	return licences.has(id)


## Why a licence cannot be had yet, or "" if it can.
func licence_wait(id: String) -> String:
	var l: Dictionary = Economy.LICENCES[id]
	if has_licence(id):
		return "You have it"
	if Economy.closed(id):
		return "Not in this version yet"
	if licence_on_credit() == id:
		return ""
	if level() < int(l["level"]):
		return "From level %d" % int(l["level"])
	if money < int(l["price"]):
		return "%s more needed" % Economy.money(int(l["price"]) - money)
	return ""


func buy_licence(id: String) -> bool:
	if licence_wait(id) != "":
		return false
	if licence_on_credit() == id:
		owed += int(Economy.LICENCES[id]["price"]) # all of it, whatever else is owed
		_write("bought", 0, "%s licence, to be paid later" % Economy.LICENCES[id]["name"])
	elif not spend(int(Economy.LICENCES[id]["price"]), "bought", "%s licence" % Economy.LICENCES[id]["name"]):
		return false
	licences.append(id)
	save()
	changed.emit()
	return true


# --- Vehicles ---

func owns(id: String) -> bool:
	return vehicles.has(id)


func fitted(id: String, part: String) -> int:
	if not owns(id):
		return 0
	return int((vehicles[id]["fitted"] as Dictionary).get(part, 0))


## Why a vehicle cannot be bought yet, or "".
func buy_wait(id: String) -> String:
	if owns(id):
		return "You have one"
	var licence := Economy.licence_of(id)
	if not has_licence(licence):
		return "Needs the %s licence" % String(Economy.LICENCES[licence]["name"]).to_lower()
	var price := Economy.vehicle_price(id)
	if money < price:
		return "%s more needed" % Economy.money(price - money)
	return ""


func buy(id: String) -> bool:
	if buy_wait(id) != "" or not spend(Economy.vehicle_price(id), "bought", VehicleSpecs.get_spec(id)["name"]):
		return false
	vehicles[id] = _new_vehicle(false)
	active = id
	count("bought")
	save()
	changed.emit()
	return true


func sell_price(id: String) -> int:
	return Economy.sell_price(id, vehicles[id]["fitted"], bool(vehicles[id]["given"])) if owns(id) else 0


## Sells a vehicle. The last one with a car licence stays: there must be something to drive.
func sell(id: String) -> bool:
	if sell_wait(id) != "":
		return false
	var got := sell_price(id)
	vehicles.erase(id)
	if active == id:
		active = vehicles.keys()[0]
	_write("income", got, "Sold the %s" % VehicleSpecs.get_spec(id)["name"])
	save()
	return true


func sell_wait(id: String) -> String:
	if not owns(id):
		return "Not yours"
	return "It is the only one you have" if vehicles.size() < 2 else ""


## Why the next step of an upgrade cannot be had, or "".
func upgrade_wait(id: String, part: String) -> String:
	if not owns(id):
		return "Not yours"
	var step := fitted(id, part) + 1
	if step > Economy.upgrade_steps(part):
		return "As good as it gets"
	var price := Economy.upgrade_price(id, part, step)
	return "%s more needed" % Economy.money(price - money) if money < price else ""


func upgrade(id: String, part: String) -> bool:
	if upgrade_wait(id, part) != "":
		return false
	var step := fitted(id, part) + 1
	if not spend(Economy.upgrade_price(id, part, step), "bought", "%s for the %s" % [Economy.UPGRADES[part]["name"], VehicleSpecs.get_spec(id)["model"]]):
		return false
	(vehicles[id]["fitted"] as Dictionary)[part] = step
	save()
	changed.emit()
	return true


## A vehicle of one's own as it is with everything fitted to it.
func spec_of(id: String) -> Dictionary:
	return Upgrades.apply(VehicleSpecs.get_spec(id), vehicles[id]["fitted"] if owns(id) else {})


# --- What was done ---

func count(what: String, by: float = 1.0) -> void:
	stats[what] = float(stats.get(what, 0.0)) + by
	_dirty = true


func most(what: String, value: float) -> bool:
	if value <= float(stats.get(what, 0.0)):
		return false
	stats[what] = value
	_dirty = true
	return true


func stat(what: String) -> float:
	return float(stats.get(what, 0.0))


func drove(id: String, metres: float) -> void:
	if owns(id):
		vehicles[id]["km"] = float(vehicles[id]["km"]) + metres / 1000.0
		vehicles[id]["wear"] = minf(wear(id) + metres / 1000.0 / Economy.SERVICE_KM, 1.3)
	today()["km"] = float(today()["km"]) + metres / 1000.0
	count("km", metres / 1000.0)
	fresh = false


## How much a vehicle wants a service: 0 not at all, 1 it is due.
func wear(id: String) -> float:
	return float((vehicles.get(id, {}) as Dictionary).get("wear", 0.0))


func service(id: String) -> void:
	var cost := Economy.service_price(id, wear(id))
	if owns(id) and money >= cost:
		spend_what_there_is(cost, "repairs", "Service")
		vehicles[id]["wear"] = 0.0
		_dirty = true


## Keeps the better of an old and a new medal. Returns what the medal is worth, only for a better one than before.
func medal(id: String, which: int, points: float) -> int:
	var old: Array = medals.get(id, [0, 0.0])
	var better := which > int(old[0])
	medals[id] = [maxi(which, int(old[0])), maxf(points, float(old[1]))]
	_dirty = true
	var worth := 0
	if better:
		for m in range(int(old[0]) + 1, which + 1):
			worth += [0, 60, 90, 150][m]
	return worth


## True the first time something is asked for by this name.
func first(what: String) -> bool:
	if seen.has(what):
		return false
	seen[what] = true
	_dirty = true
	return true


## The hour as the drive has it; past midnight a new day begins. Returns true then.
func tell_time(hours: float) -> bool:
	var next := hours < clock - 12.0
	clock = hours
	if next:
		day += 1
		today()
		_dirty = true
	return next


# --- The file ---

func _give() -> Dictionary:
	return _with_unknown({"version": VERSION, "money": money, "owed": owed, "xp": xp, "ratings": ratings, "licences": licences, "vehicles": vehicles, "active": active, "day": day, "clock": clock,
		"home_seed": home_seed, "at": at, "days": days, "log": log, "stats": stats, "medals": medals, "seen": seen, "bill": bill, "fresh": fresh, "held": held, "known": known, "special_day": special_day})


## Puts back what _take() did not know, so that a game of another version never eats a part of a career.
func _with_unknown(d: Dictionary) -> Dictionary:
	if _unknown.is_empty():
		return d
	for k: Variant in _unknown["parts"]:
		d[k] = _unknown["parts"][k]
	if not (_unknown["licences"] as Array).is_empty():
		var all_licences: Array = []
		all_licences.append_array(licences)
		all_licences.append_array(_unknown["licences"])
		d["licences"] = all_licences
	if not (_unknown["ratings"] as Dictionary).is_empty():
		d["ratings"] = ratings.merged(_unknown["ratings"])
	if held.is_empty() and not (_unknown["held"] as Dictionary).is_empty():
		d["held"] = _unknown["held"]
	var all := vehicles.merged(_unknown["vehicles"])
	for id: String in _unknown["fitted"]:
		if not vehicles.has(id):
			continue # sold since then
		var v: Dictionary = (all[id] as Dictionary).duplicate()
		var parts: Dictionary = (v["fitted"] as Dictionary).duplicate()
		for part: Variant in _unknown["fitted"][id]:
			# A part that goes further than this version knows: only as long as nothing else has been fitted since.
			if not Economy.UPGRADES.has(part) or int(parts.get(part, 0)) == Economy.upgrade_steps(part):
				parts[part] = _unknown["fitted"][id][part]
		v["fitted"] = parts
		all[id] = v
	d["vehicles"] = all
	return d


## Takes what a file said, one thing at a time. Whatever is missing or makes no sense is left as it was at the start.
func _take(d: Dictionary) -> void:
	_unknown = {}
	var strange := {"parts": {}, "licences": [], "vehicles": {}, "fitted": {}, "ratings": {}, "held": {}}
	var mine := _give()
	for k: Variant in d:
		if not mine.has(k):
			strange["parts"][k] = d[k]
	money = clampi(int(_num(d.get("money"), Economy.START_MONEY)), 0, 999999999)
	owed = clampi(int(_num(d.get("owed"), 0.0)), 0, 100000)
	xp = clampi(int(_num(d.get("xp"), 0.0)), 0, 99999999)
	day = clampi(int(_num(d.get("day"), 1.0)), 1, 999999)
	clock = clampf(_num(d.get("clock"), 8.5), 0.0, 23.999)
	home_seed = int(_num(d.get("home_seed"), 0.0))
	bill = clampf(_num(d.get("bill"), 0.0), 0.0, 100000.0)
	fresh = bool(d.get("fresh", false)) if d.get("fresh") is bool else false
	ratings = {}
	var r := _dict(d.get("ratings"))
	for trade: String in Economy.TRADES:
		var pair: Array = r[trade] if r.get(trade) is Array and (r[trade] as Array).size() >= 2 else [4.0, 0]
		ratings[trade] = [clampf(_num(pair[0], 4.0), 1.0, 5.0), maxi(int(_num(pair[1], 0.0)), 0)]
	for trade: Variant in r:
		if not Economy.TRADES.has(trade):
			strange["ratings"][trade] = r[trade]
	licences = ["car"]
	for l: Variant in _list(d.get("licences")):
		if l is String and not Economy.LICENCES.has(l) and not strange["licences"].has(l):
			strange["licences"].append(l)
		if l is String and Economy.LICENCES.has(l) and not licences.has(l):
			licences.append(l)
	vehicles = {}
	var owned := _dict(d.get("vehicles"))
	for id: Variant in owned:
		if not (id is String and VehicleSpecs.ORDER.has(id) and owned[id] is Dictionary):
			if id is String and owned[id] is Dictionary:
				strange["vehicles"][id] = owned[id]
			continue
		var v := _new_vehicle(bool(owned[id].get("given", false)) if owned[id].get("given") is bool else false)
		v["fuel"] = clampf(_num(owned[id].get("fuel"), 1.0), 0.0, 1.0)
		v["km"] = maxf(_num(owned[id].get("km"), 0.0), 0.0)
		var parts := _dict(owned[id].get("fitted"))
		for part: String in Economy.UPGRADES:
			var step := clampi(int(_num(parts.get(part), 0.0)), 0, Economy.upgrade_steps(part))
			if step > 0:
				v["fitted"][part] = step
		var more := {}
		for part: Variant in parts:
			if not Economy.UPGRADES.has(part) or _num(parts[part], 0.0) > Economy.upgrade_steps(part):
				more[part] = parts[part]
		if not more.is_empty():
			strange["fitted"][id] = more
		vehicles[id] = v
	if vehicles.is_empty():
		vehicles["hatchback"] = _new_vehicle(true)
	active = String(d["active"]) if d.get("active") is String and vehicles.has(d["active"]) else String(vehicles.keys()[0])
	at = {}
	var spot := _dict(d.get("at"))
	if spot.has("x") and spot.has("z"):
		at = {"x": _num(spot["x"], 0.0), "z": _num(spot["z"], 0.0), "fx": _num(spot.get("fx"), 0.0), "fz": _num(spot.get("fz"), -1.0)}
	for id: String in vehicles:
		vehicles[id]["wear"] = clampf(_num(_dict(_dict(d.get("vehicles")).get(id)).get("wear"), 0.0), 0.0, 1.3)
	held = _dict(d.get("held"))
	if HeldJob.about(held).is_empty() or HeldJob.offer_of(held).is_empty():
		strange["held"] = held
		held = {}
	known = {}
	var people := _dict(d.get("known"))
	for who: Variant in people:
		var k := _list(people[who])
		if who is String and k.size() >= 2:
			known[who] = [maxi(int(_num(k[0], 0.0)), 0), clampf(_num(k[1], 4.0), 1.0, 5.0), int(_num(k[2], 0.0)) if k.size() > 2 else 0]
	special_day = int(_num(d.get("special_day"), 0.0))
	days = []
	for one: Variant in _list(d.get("days")):
		if one is Dictionary:
			var clean := {"day": maxi(int(_num(one.get("day"), 1.0)), 1), "km": maxf(_num(one.get("km"), 0.0), 0.0)}
			for k: String in ["income", "fuel", "repairs", "fines", "bought", "jobs"]:
				clean[k] = maxi(int(_num(one.get(k), 0.0)), 0)
			days.append(clean)
	days = days.slice(-DAYS_KEPT)
	log = []
	for one: Variant in _list(d.get("log")):
		if one is Dictionary and one.get("text") is String:
			log.append({"day": int(_num(one.get("day"), 1.0)), "clock": _num(one.get("clock"), 0.0), "text": String(one["text"]).left(120), "amount": int(_num(one.get("amount"), 0.0))})
	log = log.slice(-LOG_KEPT)
	stats = {}
	var s := _dict(d.get("stats"))
	for k: Variant in s:
		if k is String:
			stats[k] = _num(s[k], 0.0)
	medals = {}
	var m := _dict(d.get("medals"))
	for k: Variant in m:
		if k is String and m[k] is Array and (m[k] as Array).size() >= 2:
			medals[k] = [clampi(int(_num(m[k][0], 0.0)), 0, 3), clampf(_num(m[k][1], 0.0), 0.0, 200.0)]
	seen = {}
	var h := _dict(d.get("seen"))
	for k: Variant in h:
		if k is String:
			seen[k] = true
	for k: String in strange:
		if not strange[k].is_empty():
			_unknown = strange
			break


static func _num(v: Variant, fallback: float) -> float:
	if (v is float or v is int) and is_finite(float(v)):
		return float(v)
	return fallback


static func _dict(v: Variant) -> Dictionary:
	return v if v is Dictionary else {}


static func _list(v: Variant) -> Array:
	return v if v is Array else []


## Reads the file, or the one before it if this one is damaged. A file nobody can read is set aside, never deleted.
func load_file() -> void:
	trouble = ""
	var main := _read(path)
	if not main.is_empty():
		_take(main)
		if int(_num(main.get("version"), 0.0)) > VERSION:
			_copy(path, path + ".newer")
		return
	var spoiled := FileAccess.file_exists(path)
	if spoiled:
		_copy(path, path + ".damaged")
	# Ended in the moment when a new file takes the place of the old one: the new one is whole, and the newest there is.
	var after := _read(path + ".new")
	if not after.is_empty():
		_take(after)
		_dirty = true
		return
	var before := _read(path + ".bak")
	if not before.is_empty():
		_take(before)
		trouble = "Your career file was damaged. The copy from just before it is in use." if spoiled else ""
		_dirty = true
		return
	if spoiled:
		trouble = "Your career file could not be read, so this is a new start. The old file was kept."


## What a file holds, or {} if it is not there or not a career.
static func _read(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	var d: Dictionary = json.data
	return d if d.has("version") and d.has("money") else {}


## Writes everything to a new file, checks it, and only then puts it in the place of the old one.
func save(force: bool = false) -> bool:
	settle()
	if not _dirty and not force:
		return true
	if not _to_disk(path, JSON.stringify(_give(), "\t")):
		return false
	_dirty = false
	return true


## The same during a drive: a slow disk must not hold up a frame, so another thread writes. One at a time.
func save_soon() -> void:
	if _writing >= 0:
		if not WorkerThreadPool.is_task_completed(_writing):
			return # what is new since then goes with the next one
		settle()
	if not _dirty:
		return
	_dirty = false
	var all := _give().duplicate(true)
	var to := path
	_writing = WorkerThreadPool.add_task(func() -> void: _wrote = _to_disk(to, JSON.stringify(all, "\t")))


## Waits for a file that is being written.
func settle() -> void:
	if _writing < 0:
		return
	WorkerThreadPool.wait_for_task_completion(_writing)
	_writing = -1
	if not _wrote:
		_wrote = true
		_dirty = true


static func _to_disk(to: String, text: String) -> bool:
	var f := FileAccess.open(to + ".new", FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.flush()
	var bad := f.get_error() != OK
	f.close()
	if bad or _read(to + ".new").is_empty():
		return false
	if not _read(to).is_empty():
		_copy(to, to + ".bak")
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(to + ".new"), ProjectSettings.globalize_path(to)) == OK


static func _copy(from: String, to: String) -> void:
	DirAccess.copy_absolute(ProjectSettings.globalize_path(from), ProjectSettings.globalize_path(to))
