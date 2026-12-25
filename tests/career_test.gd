extends Node
## The career without a world: its sums, its file (damaged, cut short, from another version), buying and selling,
## and a whole first hour and more played out by numbers in every trade.
##   godot --headless --path . res://tests/career_test.tscn [-- --table]

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _run() -> void:
	_file()
	_dealer()
	_credit()
	_stars()
	_sums()
	_play()
	Career.tidy_up()
	check(not FileAccess.file_exists(Career.where()), "nothing is left behind")
	print("CAREER TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _put(p: String, text: String) -> void:
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _again() -> Career:
	Career.let_go()
	return Career.me()


# --- The file ---

func _file() -> void:
	print("the file")
	check(Career.where() != Career.PATH, "a test has a file of its own")
	var c := Career.me()
	check(c.fresh and c.money == Economy.START_MONEY and c.owns("hatchback"), "a new career has some money and a small car")
	c.earn(500, "A job")
	c.xp = 777
	c.at = {"x": 123456.5, "z": -98765.25, "fx": 0.6, "fz": 0.8}
	check(c.save(), "it is saved")
	c = _again()
	check(c.money == Economy.START_MONEY + 500 and c.xp == 777 and absf(float(c.at["x"]) - 123456.5) < 0.01, "and read again the same")
	check(int(c.today()["income"]) == 500 and c.log.size() == 1, "with the day's record")
	c.earn(250, "Another job")
	c.save_soon()
	c.save_soon()
	c.settle()
	var good := FileAccess.get_file_as_string(c.path)
	# Cut short, as after a power cut.
	_put(c.path, good.left(good.length() / 2))
	c = _again()
	check(c.money == Economy.START_MONEY + 500 and c.trouble != "", "a file cut short: the one before is used, and the player is told")
	check(FileAccess.file_exists(c.path + ".damaged"), "the damaged one is kept")
	check(c.save() and not Career._read(c.path).is_empty(), "and a good one is written again")
	_put(c.path, "")
	_put(c.path + ".bak", "{ nonsense")
	c = _again()
	check(c.money == Economy.START_MONEY and c.trouble != "", "both files gone bad: a new start, without a crash")
	# Every value wrong in its own way.
	_put(c.path, JSON.stringify({"version": 1, "money": "lots", "xp": -5, "ratings": {"taxi": ["a", null], "bus": 7}, "licences": ["taxi", "rocket", 5], "vehicles": {"spaceship": {}, "taxi": 3, "coupe": {"fuel": 9, "km": -4, "fitted": {"engine": 99, "wings": 2}}},
		"active": "spaceship", "day": 0, "clock": 99, "at": [1, 2], "days": [3, {"day": 2, "income": "x"}], "log": [{"text": 5}, null], "stats": {"km": "far"}, "medals": {"a": 5, "b": [9, 1]}, "seen": []}))
	c = _again()
	check(c.money == Economy.START_MONEY and c.xp == 0 and c.day == 1 and c.clock < 24.0, "wrong values are put right")
	check(c.licences == (["car", "taxi"] as Array[String]) and c.owns("coupe") and not c.owns("spaceship") and c.active == "coupe", "things that do not exist are left out")
	check(c.fitted("coupe", "engine") == 3 and float(c.vehicles["coupe"]["fuel"]) == 1.0, "and nothing is better than the best")
	# A career as the first versions wrote it: no people one knows, no job in hand, no wear, no special of the day.
	_put(c.path, JSON.stringify({"version": 1, "money": 15250, "xp": 900, "ratings": {"taxi": [4.6, 12], "delivery": [4.1, 5]}, "licences": ["car", "taxi"], "vehicles": {"hatchback": {"given": true, "fitted": {"tyres": 1}, "fuel": 0.4, "km": 88.5}, "taxi": {"given": false, "fitted": {}, "fuel": 0.7, "km": 31.0}},
		"active": "taxi", "day": 6, "clock": 14.25, "home_seed": 20261224, "at": {"x": 10.0, "z": 20.0, "fx": 0.0, "fz": -1.0}, "days": [{"day": 6, "income": 700, "fuel": 40, "repairs": 0, "fines": 0, "bought": 0, "jobs": 2, "km": 14.0}], "log": [], "stats": {"km": 119.5}, "medals": {"bay:car": [2, 80.0]}, "seen": {"taxi": true}, "bill": 0.0, "fresh": false}))
	c = _again()
	check(c.trouble == "" and c.money == 15250 and c.xp == 900 and c.day == 6 and c.jobs_done("taxi") == 12 and is_equal_approx(c.rating("taxi"), 4.6) and c.has_licence("taxi"), "an older career goes on: money, experience, ratings, licences")
	check(c.owns("taxi") and c.active == "taxi" and c.fitted("hatchback", "tyres") == 1 and is_equal_approx(c.stat("km"), 119.5) and c.medals.has("bay:car") and c.home_seed == 20261224 and int(c.today()["income"]) == 700, "vehicles, parts, record, medals and its world")
	check(c.save() and int(Career._read(c.path).get("version", 0)) == Career.VERSION and _again().money == 15250, "and it is kept in the new form")
	# Ended between taking the old file away and putting the new one in its place.
	c = Career.me()
	c.earn(5, "The last job")
	c.save()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(c.path), ProjectSettings.globalize_path(c.path + ".new"))
	c = _again()
	check(c.money == 15255 and c.trouble == "", "ended half way through the swap: the newest is used")
	c.save()
	_put(c.path + ".new", good.left(200))
	check(_again().money == 15255, "a new file that was cut short is not looked at")
	var later := {"version": 99, "money": 4321, "wings": true}
	_put(c.path, JSON.stringify(later))
	c = _again()
	check(c.money == 4321 and FileAccess.file_exists(c.path + ".newer"), "a file from a later version is read as far as it goes, and kept")
	# What this version does not know is neither used nor lost, over several rounds of playing and saving.
	var strange := {"version": 99, "money": 4321, "wings": {"left": 2}, "licences": ["car", "taxi", "rocket"], "ratings": {"taxi": [4.5, 3], "space": [4.9, 7]},
		"vehicles": {"hatchback": {"given": true, "fitted": {"tyres": 1, "wings": 2, "engine": 5}, "fuel": 0.5, "km": 10.0}, "spaceship": {"given": false, "km": 3.0}},
		"held": {"v": 7, "title": "To the moon", "line": "Fly", "vehicle": "spaceship"}}
	_put(c.path, JSON.stringify(strange))
	c = _again()
	check(c.licences == (["car", "taxi"] as Array[String]) and not c.owns("spaceship") and not c.ratings.has("space") and c.fitted("hatchback", "engine") == Economy.upgrade_steps("engine") and c.fitted("hatchback", "wings") == 0 and c.held.is_empty(), "what a later version has is not used here")
	for i in 3:
		c.earn(10, "A job here")
		c.save()
		c = _again()
	c.vehicles["hatchback"]["fitted"]["tyres"] = 2
	c.save(true)
	var raw := Career._read(c.path)
	check(int(raw["money"]) == 4351 and raw["licences"] == ["car", "taxi", "rocket"] and raw["wings"] == {"left": 2.0} and raw["ratings"]["space"] == [4.9, 7.0] and raw["held"].get("title") == "To the moon", "but it stays in the file: licence, rating, job in hand and what it cannot even name")
	check(raw["vehicles"].has("spaceship") and raw["vehicles"]["hatchback"]["fitted"] == {"tyres": 2.0, "wings": 2.0, "engine": 5.0}, "and so do its vehicles and parts, beside what is bought here: %s" % str(raw["vehicles"]["hatchback"]["fitted"]))
	c.start_again()
	check(not Career._read(c.path).has("wings") and c.money == Economy.START_MONEY and c.fresh, "starting again")
	check(FileAccess.file_exists(c.path + ".old"), "keeps the old career once")
	c = _again()
	check(c.money == Economy.START_MONEY and c.trouble == "", "and is saved at once")
	for end: String in [".old", ".newer", ".damaged"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(c.path + end))
	check(c.clock == 8.5 and not c.tell_time(23.9) and c.tell_time(0.1) and c.day == 2, "a new day begins at midnight")


# --- Buying and selling ---

func _dealer() -> void:
	print("the dealer")
	var c := Career.new()
	c.path = Career.where()
	check(c.buy_wait("truck") != "" and not c.buy("truck"), "no truck without a licence (%s)" % c.buy_wait("truck"))
	check(c.buy_licence("taxi") and c.money == Economy.START_MONEY - 800, "the first taxi licence can be had at the start")
	check(not c.buy_licence("lorry"), "the lorry licence takes experience (%s)" % c.licence_wait("lorry"))
	check(not c.sell("hatchback"), "the only car cannot be sold")
	c.money = 100000
	check(c.buy("coupe") and c.active == "coupe", "a coupe is bought for %s" % Economy.money(Economy.vehicle_price("coupe")))
	var before := c.money
	var worth := c.sell_price("coupe")
	for i in 5:
		c.upgrade("coupe", "engine")
	check(c.fitted("coupe", "engine") == 3 and c.sell_price("coupe") - worth < before - c.money, "upgrades cost more than they bring back")
	var was: Array = VehicleSpecs.get_spec("coupe")["torque_curve"]
	var now: Array = c.spec_of("coupe")["torque_curve"]
	check(float(now[3]) > float(was[3]) * 1.2 and float(VehicleSpecs.get_spec("coupe")["torque_curve"][3]) == float(was[3]), "the engine really pulls harder, and only in this one")
	var spent := 100000 - c.money
	c.sell("coupe")
	check(c.money < 100000 - spent * 0.4, "buying and selling loses money")
	check(c.medal("a", 2, 80.0) == 150 and c.medal("a", 2, 90.0) == 0 and c.medal("a", 3, 95.0) == 150, "a medal pays once")
	c.money = 10
	check(c.spend_what_there_is(500, "fines", "Fine") == 10 and c.money == 0, "money never goes below nothing")
	check(Economy.money(1234567) == "1,234,567 cr" and Economy.money(-40) == "-40 cr", "money is written well")


# --- Out of money ---

## Spends everything in the worst way at each stage: there is always work that can be begun.
func _credit() -> void:
	print("out of money")
	Economy.as_player = true
	var c := Career.new()
	c.path = Career.where()
	var open := "" # the cheapest licence whose trade is open in this version
	for l: String in Economy.LICENCES:
		if l != "car" and not Economy.closed(l) and (open == "" or int(Economy.LICENCES[l]["price"]) < int(Economy.LICENCES[open]["price"])):
			open = l
	check(open != "", "some trade is open")
	if Economy.closed("delivery"):
		var price := int(Economy.LICENCES[open]["price"])
		check(not c.has_work() and c.licence_on_credit() == "", "with enough money a licence is paid for")
		c.money = price - 1
		check(c.licence_on_credit() == open and c.licence_wait(open) == "", "with one credit too little it can be had and paid later")
		c.money = 0
		c.on_credit(5000)
		check(c.owed == Economy.CREDIT_MOST, "fuel and help never pile up higher than %s" % Economy.money(Economy.CREDIT_MOST))
		check(c.buy_licence(open) and c.has_work() and c.owed == Economy.CREDIT_MOST + price and c.money == 0, "even then the licence is given")
		for l: String in Economy.LICENCES:
			check(c.has_licence(l) or c.licence_on_credit() != l and c.licence_wait(l) != "", "and no second one: %s" % l)
	else:
		c.money = 0
		check(c.has_work() and c.licence_on_credit() == "", "deliveries need no licence")
		c.on_credit(700)
	c.save()
	Career.let_go()
	c = Career.me()
	var owed := c.owed
	check(owed > 0 and c.has_work(), "what is owed is in the file: %s" % Economy.money(owed))
	c.earn(400, "A job")
	check(c.money == 300 and c.owed == owed - 100, "a quarter of a payment goes back")
	var n := 0
	while c.owed > 0 and n < 200:
		c.spend_what_there_is(c.money, "bought", "All of it, at once")
		c.earn(401, "A job")
		n += 1
		check(c.money >= 300 or c.owed == 0, "and three quarters stay") if n == 1 else null
	check(c.owed == 0 and n < 200, "it is paid back after %d more jobs" % n)
	var was := c.money
	c.earn(400, "A job")
	check(c.money == was + 400, "and then all the pay is one's own again")
	# At any level, with nothing left: some work, or a licence for some.
	for xp: int in [0, 500, 5000, 100000]:
		var d := Career.new()
		d.xp = xp
		d.money = 0
		check(d.has_work() or d.buy_licence(d.licence_on_credit()) and d.has_work(), "at level %d without a credit there is work" % d.level())
	Economy.as_player = false
	Career.tidy_up()


## Every rating can be drawn as stars, also one a hair below full.
func _stars() -> void:
	var bad := 0
	var poor := 0
	for size: float in [9.0, 14.0, 22.0, 40.0]:
		var pts := JobPanel.star(Vector2(300.0, 200.0), size * 0.5)
		var before := 0.0
		for n in range(2, 99):
			var sum := 0.0
			for part in JobPanel.left_part(pts, Vector2(300.0, 200.0), 300.0 + size * (n / 100.0 - 0.5)):
				bad += 1 if Geometry2D.triangulate_polygon(part).is_empty() else 0
				for k in part.size():
					sum += part[k].cross(part[(k + 1) % part.size()]) * 0.5
			poor += 1 if absf(sum) < before - 0.6 else 0
			before = absf(sum)
	check(bad == 0 and poor == 0, "every part of a star can be drawn, and more stars fill more of it (%d, %d)" % [bad, poor])


# --- The sums ---

func _sums() -> void:
	print("the sums")
	var worst := {"pay": 300, "stars": 1.0, "lent": true, "auto": 1.0, "helped": true, "fines": 9000, "repairs": 9000}
	check(int(Economy.settle(worst)["total"]) >= 0, "the worst job there is pays %d, never less than nothing" % int(Economy.settle(worst)["total"]))
	var clean := Economy.settle({"pay": 400, "stars": 5.0, "tip": true})
	var sum := 0
	for l: Array in clean["lines"]:
		sum += int(l[1])
	check(sum == int(clean["total"]) and sum == 480, "the lines add up to the total (%d)" % sum)
	for f: Dictionary in [worst, {"pay": 777, "stars": 2.2, "bonus": 31, "auto": 0.33, "fines": 40, "repairs": 55}]:
		var s := Economy.settle(f)
		sum = 0
		for l: Array in s["lines"]:
			sum += int(l[1])
		check(absi(sum - int(s["total"])) <= 1, "and here too (%d, %d)" % [sum, int(s["total"])])
	var by_hand := int(Economy.settle({"pay": 500, "stars": 4.5, "tip": true})["total"])
	var by_auto := int(Economy.settle({"pay": 500, "stars": 5.0, "tip": true, "auto": 1.0})["total"])
	check(by_auto < by_hand * 0.6, "autodrive earns about half (%d against %d)" % [by_auto, by_hand])
	check(Economy.stars_for({}) == 5.0 and Economy.stars_for({"comfort": 0.0, "knocks": 50.0, "reds": 9}) == 1.0, "stars go from 5 to 1")
	var r := 4.0
	for i in 40:
		r = Economy.new_rating(r, i, 5.0)
	check(r > 4.9, "forty perfect jobs make a rating of %.2f" % r)
	check(Economy.level_of(0) == 1 and Economy.level_of(Economy.xp_for(7)) == 7 and Economy.level_of(Economy.xp_for(7) - 1) == 6, "levels begin where they should")


# --- A career played by numbers ---

## Typical work: kilometres with the load, kilometres to get there, minutes for everything that is not driving, km/h.
const WORK := {
	"delivery": {"km": [4.0, 11.0], "empty": 0.0, "stops": 0.9, "pace": 55.0},
	"taxi": {"km": [1.6, 5.5], "empty": 0.9, "stops": 1.1, "pace": 42.0},
	"truck": {"km": [6.0, 16.0], "empty": 1.0, "stops": 3.4, "pace": 50.0},
	"bus": {"km": [3.5, 7.0], "empty": 0.4, "stops": 4.4, "pace": 34.0},
	"lorry": {"km": [12.0, 34.0], "empty": 1.2, "stops": 5.0, "pace": 56.0},
}
const BURN := {"delivery": 0.75, "taxi": 0.8, "truck": 2.0, "bus": 3.6, "lorry": 3.6} # litres a km, at the game's pace
## Three kinds of driver: stars they get, how often they knock something, and how quick they are.
const DRIVERS := {"careful": [4.7, 0.03, 0.95], "usual": [4.1, 0.15, 1.0], "clumsy": [2.9, 0.6, 1.0]}


func _job(rng: RandomNumberGenerator, trade: String, driver: Array, own: String, auto: float = 0.0) -> Dictionary:
	var w: Dictionary = WORK[trade]
	var km := rng.randf_range(w["km"][0], w["km"][1])
	var minutes := (km + float(w["empty"])) / (float(w["pace"]) * float(driver[2])) * 60.0 + float(w["stops"])
	var stars := clampf(rng.randfn(float(driver[0]), 0.4), 1.0, 5.0)
	var pay := Economy.pay_for(trade, km)
	if trade == "bus":
		pay += roundi(Economy.PER_RIDER * rng.randf_range(10.0, 30.0))
	var knocks := rng.randf_range(2.0, 8.0) if rng.randf() < float(driver[1]) else 0.0
	var s := Economy.settle({"pay": pay, "stars": stars, "tip": trade == "taxi", "lent": own == "", "auto": auto, "repairs": Economy.repair_cost(own, knocks) if own != "" and knocks > 0.0 else 0})
	var fuel := 0.0 if own == "" else (km + float(w["empty"])) * float(BURN[trade]) * 4.1
	return {"minutes": minutes, "net": int(s["total"]) - roundi(fuel), "stars": stars, "km": km, "xp": Economy.xp_for_job(km, stars, auto)}


func _play() -> void:
	print("the first hours, by numbers")
	var rng := RandomNumberGenerator.new()
	var own := {"delivery": "hatchback", "taxi": "taxi", "truck": "truck", "bus": "bus", "lorry": "lorry"}
	for who: String in DRIVERS:
		var times: Array = []
		var levels: Array = []
		for go in 60:
			rng.seed = go * 977 + who.length()
			var money := Economy.START_MONEY - int(Economy.LICENCES["taxi"]["price"])
			var minutes := 0.0
			var xp := 0
			while money < 3600 and minutes < 600.0:
				var j := _job(rng, "taxi", DRIVERS[who], "")
				minutes += float(j["minutes"])
				money += int(j["net"])
				xp += int(j["xp"])
			times.append(minutes)
			levels.append(Economy.level_of(xp))
		times.sort()
		var mid: float = times[times.size() / 2]
		print("    %s driver: a taxi of one's own after %d minutes (%d to %d), at level %d" % [who, int(mid), int(times[3]), int(times[-4]), int(levels[30])])
		if who == "usual":
			check(mid > 42.0 and mid < 62.0, "the first better vehicle comes after 45 to 60 minutes")
		else:
			check(mid > 38.0 and mid < 85.0, "and not much sooner or later for a %s one" % who)
	# What an hour brings in each trade.
	var hour := {}
	for trade: String in WORK:
		for lent: bool in [true, false]:
			rng.seed = 5
			var net := 0.0
			var minutes := 0.0
			for i in 400:
				var j := _job(rng, trade, DRIVERS["usual"], "" if lent else String(own[trade]))
				net += float(j["net"])
				minutes += float(j["minutes"])
			hour["%s %s" % [trade, "lent" if lent else "own"]] = net / minutes * 60.0
	for k: String in hour:
		print("    %-16s %5d cr an hour" % [k, int(hour[k])])
	var lent_work := [hour["taxi lent"], hour["truck lent"], hour["bus lent"]]
	check(lent_work.min() > lent_work.max() * 0.55, "every trade with a lent vehicle is worth doing")
	check(float(hour["delivery own"]) > float(hour["taxi lent"]) * 0.75 and float(hour["delivery own"]) < float(hour["taxi own"]), "deliveries are a fair start, and a taxi of one's own beats them")
	check(float(hour["lorry own"]) > float(hour["truck own"]) and float(hour["truck own"]) > float(hour["taxi own"]), "bigger vehicles earn more")
	for id: String in ["truck", "bus", "lorry"]:
		var hours: float = Economy.vehicle_price(id) / (float(hour[id + " own"]) - float(hour[id + " lent"]))
		print("    a %s of one's own pays for itself after %.1f hours" % [id, hours])
		check(hours < 16.0, "    which is in reach")
	rng.seed = 5
	var a := 0.0
	var b := 0.0
	for i in 300:
		a += float(_job(rng, "taxi", [5.0, 0.0, 1.0], "taxi", 1.0)["net"])
		b += float(_job(rng, "taxi", DRIVERS["usual"], "taxi")["net"])
	check(a < b * 0.62, "letting autodrive do it all earns %d%% of driving oneself" % int(a / b * 100.0))
