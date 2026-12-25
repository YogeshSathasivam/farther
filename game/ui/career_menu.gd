class_name CareerMenu
extends UiPages
## The career: what to do next, the work there is, your own vehicles, the dealer and the record book.
## Opens from the main menu, and over a drive with the job button. There is one career; free drive never touches it.

signal start(opts: Dictionary)

const TRADE_ORDER := ["delivery", "taxi", "truck", "bus"]

var duty: Duty # when it is opened over a drive
var free := false # over a free drive: work and parking for the fun of it, with nothing kept
var career: Career
var _status := Control.new()
var _board := {}
var _looking := true
var _offers := {} # row -> offer
var _vehicles := {} # row -> vehicle id
var _open := "" # the vehicle whose parts are shown
var _sure := "" # what the next press will really do
var _task := -1
var _found := {}
var _parking: Array = []
var _parked_looking := true


func _init() -> void:
	heading = "CAREER"
	pages = ["Home", "Jobs", "Parking", "Vehicles", "Dealer", "Record"]
	icons = ["home", "route", "parking", "garage", "body", "star"]
	hint_items = [["accept", "CHOOSE"], ["back", "BACK"]]


func _build() -> void:
	free = duty != null and duty.career == null
	if free:
		# Nothing is kept: a driver who has every licence and whatever is being driven.
		heading = "JOBS"
		pages = ["Jobs", "Parking"]
		icons = ["route", "parking"]
		career = Career.new()
		career.path = ""
		for l: String in Economy.LICENCES:
			if not career.has_licence(l):
				career.licences.append(l)
		career.active = duty.vehicle.spec_id
	else:
		career = duty.career if duty != null else Career.me()
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.draw.connect(_draw_status)
	content.add_child(_status)
	_find_work()
	super()


func _place() -> void:
	super()
	_status.position = Vector2(content.size.x * 0.4, 0.0)
	_status.size = Vector2(content.size.x * 0.6, UiKit.px(56.0))
	_status.queue_redraw()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## The work near where the last drive ended. In a drive it is what the drive has found already.
func _find_work() -> void:
	if duty != null:
		_board = duty.board
		_looking = duty.board.is_empty()
		_find_parking()
		if _looking:
			duty.look_for_work()
			duty.changed.connect(func() -> void:
				if not leaving and not duty.board.is_empty():
					_board = duty.board
					_looking = false
					_work_found(), CONNECT_ONE_SHOT)
		return
	if career.home_seed == 0:
		career.home_seed = _seed()
	_find_at_home()


func _find_parking() -> void:
	var p := duty.where()
	var long := float(duty.vehicle.spec["length"])
	var link := duty.link
	var out := _found
	_task = WorkerThreadPool.add_task(func() -> void: out["parking"] = ParkingJob.find(link, p.x, p.y, long), false, "parking places")


func _find_at_home() -> void:
	var world_number := _seed()
	var p := _where()
	var placed := career.at.has("x")
	var hours := career.clock
	var sky := String(Settings.v("world/weather"))
	var out := _found
	_task = WorkerThreadPool.add_task(func() -> void:
		var gen := WorldGen.new()
		gen.set_seed(world_number)
		var link := WorldLink.new(gen)
		if not placed:
			out["at"] = link.first_spot()
			if not (out["at"] as Dictionary).is_empty():
				p = Vector2(out["at"]["x"], out["at"]["z"])
		var market := Market.ask(link, career, hours, sky)
		for trade: String in TRADE_ORDER:
			out[trade] = market.find(trade, p.x, p.y, 5), false, "career work")


func _process(_dt: float) -> void:
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if duty != null:
			_parking = _found.get("parking", [])
			_parked_looking = false
			if String(pages[page]) == "Parking":
				_refresh()
			return
		if not (_found.get("at", {}) as Dictionary).is_empty():
			career.at = _found["at"]
		_found.erase("at")
		_board = _found
		_looking = false
		_work_found()


func _work_found() -> void:
	if String(pages[page]) in ["Home", "Jobs"] and is_inside_tree():
		_refresh()


func _seed() -> int:
	return career.home_seed if career.home_seed != 0 else int(Settings.base("world/seed"))


func _where() -> Vector2:
	if career.at.has("x"):
		return Vector2(career.at["x"], career.at["z"])
	return Vector2.ZERO


# --- Going to work ---

func _options(id: String, offer: Dictionary = {}) -> Dictionary:
	var o := {"scene": "world", "career": true, "vehicle": id, "seed": _seed(), "time": career.clock}
	if career.at.has("x"):
		o["at"] = career.at.duplicate()
	if not offer.is_empty():
		o["job"] = offer
	return o


## The vehicle for an offer: one's own if it suits, otherwise one that is lent. "" when there is none yet.
func vehicle_for(offer: Dictionary) -> String:
	var trade: String = offer["trade"]
	var pulls := String(offer.get("trailer", "")) != ""
	var order: Array = [career.active]
	order.append_array(career.vehicles.keys())
	order.append(Economy.TRADES[trade]["lend"])
	order.append_array(VehicleSpecs.ORDER)
	for id: String in order:
		if VehicleSpecs.ORDER.has(id) and Economy.suits(id, trade) and (trade != "truck" or pulls == VehicleSpecs.get_spec(id).has("hitch")) and (not offer.get("van", false) or Economy.category_of(id) == "van"):
			return id
	return ""


func _licence_for(offer: Dictionary) -> String:
	return "lorry" if String(offer.get("trailer", "")) != "" else String(Economy.TRADES[offer["trade"]]["licence"])


func _why_not(offer: Dictionary) -> String:
	var l := _licence_for(offer)
	if not career.has_licence(l):
		return "Needs the %s licence" % String(Economy.LICENCES[l]["name"]).to_lower()
	if vehicle_for(offer) == "":
		return "There is no vehicle for this"
	return duty.busy_with() if duty != null else ""


func _take(offer: Dictionary) -> void:
	var why := _why_not(offer)
	if why != "":
		_tell(why)
		return
	var id := vehicle_for(offer)
	close()
	if duty != null:
		duty.begin_with(id, offer)
	else:
		start.emit(_options(id, offer))


func _tell(words: String) -> void:
	_said = words
	_side.queue_redraw()


## Asks once more before something that cannot be undone. True on the second press.
func _certain(what: String, words: String) -> bool:
	if _sure == what:
		_sure = ""
		return true
	_sure = what
	_tell(words)
	return false


func back() -> void:
	if _open != "":
		_open = ""
		UiKit.sound("back")
		_sure = ""
		_said = ""
		_refresh()
		_choose_first.call_deferred()
		return
	super()


func show_page(i: int) -> void:
	_open = ""
	_sure = ""
	super(i)


# --- The pages ---

func _page(name: String) -> void:
	_offers = {}
	_vehicles = {}
	_status.queue_redraw()
	match name:
		"Home":
			_home()
		"Jobs":
			_jobs()
		"Parking":
			_parking_page()
		"Vehicles":
			if _open != "":
				_one_vehicle(_open)
			else:
				_mine()
		"Dealer":
			_dealer()
		"Record":
			_record()


func _home() -> void:
	if career.trouble != "":
		_note = career.trouble
	_heading("DAY %d" % career.day)
	var held := HeldJob.about(career.held) if duty == null else {}
	if not held.is_empty() and VehicleSpecs.ORDER.has(held["vehicle"]):
		var r := _add(UiRow.action("Go on with your job", "%s. %s. If you begin something else, a colleague takes it over." % [held["title"], held["line"]], "Drive", func() -> void:
			close()
			start.emit(_options(held["vehicle"]))))
		_vehicles[r] = held["vehicle"]
	if duty == null:
		var id := career.active
		var r := _add(UiRow.action("Go to work" if not career.fresh else "Start your first day", "Drive your %s. Work comes to you on the way, and the job board is one button away." % VehicleSpecs.get_spec(id)["model"], "Drive", func() -> void:
			close()
			start.emit(_options(id))))
		_vehicles[r] = id
	else:
		_add(UiRow.action("Drive on", "Back to the road.", "Drive", close))
		if duty.job != null:
			_add(UiRow.action("Call off the job", "%s. It costs a little of your rating, no money." % duty.job.title, "Call off", func() -> void:
				if _certain("call off", "Press again to call it off."):
					duty.cancel()
					close()))
	var best := _best_offer()
	if not best.is_empty() and (duty == null or duty.job == null):
		var r := _add(UiRow.action("Best work nearby", _about(best), Economy.money(_pay(best)), _take.bind(best)))
		r.plain = true
		_offers[r] = best
	elif _looking:
		_add(UiRow.action("Best work nearby", "Asking around.", "...", func() -> void: pass))
	var next := _next_goal()
	if not next.is_empty():
		_add(UiRow.action(next[0], next[1], next[2], next[3]))
	_heading("LICENCES")
	for l: String in Economy.LICENCES:
		var d: Dictionary = Economy.LICENCES[l]
		var have := career.has_licence(l)
		var words := "Yours" if have else ("From level %d" % int(d["level"]) if career.level() < int(d["level"]) else Economy.money(int(d["price"])))
		var r := _add(UiRow.action(String(d["name"]), String(d["about"]) + ("" if have else "  A vehicle for it is lent to you until you have your own."), words, func() -> void:
			if have:
				return
			var wait := career.licence_wait(l)
			if wait != "":
				_tell(wait)
				return
			career.buy_licence(l)
			UiKit.sound("select")
			_refresh()
			_tell("You have the %s licence. There is work for it on the Jobs page." % String(d["name"]).to_lower())))
		r.plain = not have
	if duty == null:
		_heading("THIS CAREER")
		_add(UiRow.action("Start again", "A new career from the first day, with the old hatchback and %s. Money, vehicles, licences and the record are gone for good." % Economy.money(Economy.START_MONEY), "Start again", func() -> void:
			if _certain("again", "This cannot be undone. Press again to start a new career."):
				career.start_again()
				_find_work()
				_refresh()
				_tell("A new start. Good luck!")))


## What there is to work towards: [title, about, words, press].
func _next_goal() -> Array:
	for l: String in ["taxi", "truck", "bus", "lorry"]:
		if not career.has_licence(l):
			var d: Dictionary = Economy.LICENCES[l]
			var wait := career.licence_wait(l)
			return ["Next: the %s licence" % String(d["name"]).to_lower(), String(d["about"]), wait if wait != "" else "Ready", func() -> void: _tell("Choose it below, under Licences.")]
	var best := ""
	for id: String in VehicleSpecs.ORDER:
		if not career.owns(id) and career.has_licence(Economy.licence_of(id)) and Economy.TRADES.keys().any(func(t: String) -> bool: return t != "delivery" and Economy.suits(id, t)):
			if best == "" or Economy.vehicle_price(id) < Economy.vehicle_price(best):
				best = id
	if best == "":
		return []
	return ["Next: your own %s" % VehicleSpecs.get_spec(best)["model"], "With a vehicle of your own you keep all of the pay, not %d%% of it." % roundi(Economy.LENT_SHARE * 100.0), career.buy_wait(best) if career.buy_wait(best) != "" else "Ready", func() -> void: show_page(pages.find("Dealer"))]


func _pay(offer: Dictionary) -> int:
	var id := vehicle_for(offer)
	return roundi(float(offer["pay"]) * (1.0 if career.owns(id) else Economy.LENT_SHARE))


func _worth(o: Dictionary) -> String:
	return Activities.distance_text(float(o["km"]) * 1000.0) if free else Economy.money(_pay(o))


func _best_offer() -> Dictionary:
	var best := {}
	var most := 0.0
	for trade: String in _board:
		for o: Dictionary in _board[trade]:
			if _why_not(o) != "":
				continue
			var worth := float(_pay(o)) / (float(o["km"]) + float(o["away"]) / 1000.0 + 1.5)
			if worth > most:
				most = worth
				best = o
	return best


func _about(o: Dictionary) -> String:
	var id := vehicle_for(o)
	var out := "%s. %s" % [String(o["title"]), String(o.get("about", ""))]
	if String(o.get("sub", "")) != "":
		out += "\n%s." % String(o["sub"])
	if String(o.get("says", "")) != "":
		out += "\n%s" % String(o["says"])
	out += "\n%s to drive, and it starts %s from here." % [Activities.distance_text(float(o["km"]) * 1000.0), Activities.distance_text(float(o["away"]))]
	if free:
		return out + ("" if id == duty.vehicle.spec_id or id == "" else "\nWith the %s." % VehicleSpecs.get_spec(id)["model"])
	if id != "":
		var name: String = VehicleSpecs.get_spec(id)["model"]
		out += "\n" + ("With your %s: all of the pay is yours." % name if career.owns(id) else "With a %s that is lent to you: %d%% of %s. The firm pays for fuel and repairs." % [name, roundi(Economy.LENT_SHARE * 100.0), Economy.money(float(o["pay"]))])
	return out


func _jobs() -> void:
	if _looking:
		_heading("LOOKING FOR WORK")
		return
	for trade: String in TRADE_ORDER:
		var t: Dictionary = Economy.TRADES[trade]
		var list: Array = _board.get(trade, [])
		_heading("%s     RATING %.1f     %s" % [String(t["name"]).to_upper(), career.rating(trade), String(Economy.STANDING[career.standing(trade)]).to_upper()] if career.jobs_done(trade) > 0 else String(t["name"]).to_upper())
		if list.is_empty():
			_add(UiRow.action("Nothing near here just now", "New work comes every %d hours of the day." % Market.HOURS, "", func() -> void: pass))
		for o: Dictionary in list:
			var why := _why_not(o)
			var r := _add(UiRow.action(("Today's special: " if o.get("special", false) else "") + String(o["line"]), _about(o), _worth(o) if why == "" or why.begins_with("Finish") else why, _take.bind(o)))
			r.value_from = 0.68
			r.plain = true
			_offers[r] = o


func _parking_page() -> void:
	_heading("PARKING CHALLENGES")
	_note = "Neat, quick and without touching anything. A medal is worth something the first time." if not free else "Neat, quick and without touching anything. Your best points are kept."
	if duty == null:
		_add(UiRow.action("On the road", "Parking challenges are chosen during a drive, with the job button.", "", func() -> void: pass))
	else:
		var here := duty.link.world_xz(duty.vehicle.global_position)
		var list: Array = [{"trade": "parking", "kind": "parallel", "title": ParkingJob.KINDS["parallel"]["name"], "line": "Here, at the side of this road", "about": ParkingJob.KINDS["parallel"]["about"], "x": here.x, "z": here.y, "away": 0.0, "seed": hash([int(here.x / 50.0), int(here.y / 50.0)]), "icon": "parking", "km": 0.0, "pay": 0}]
		list.append_array(_parking)
		for o: Dictionary in list:
			var id := "%s:%s" % [o["kind"], Economy.category_of(duty.vehicle.spec_id)]
			var got := int((career.medals.get(id, [0, 0.0]) as Array)[0])
			var row := _add(UiRow.action("%s   %s" % [o["title"], o["line"] if float(o["away"]) > 0.0 else ""], "%s\n%s" % [o["about"], ("%s. %s from here; you are taken there." % [o["line"], Activities.distance_text(float(o["away"]))]) if float(o["away"]) > 0.0 else String(o["line"]) + "."], ParkingJudge.MEDALS[got] if got > 0 else "Try", func() -> void:
				var why := duty.busy_with()
				if why != "":
					_tell(why)
					return
				close()
				duty.start(o)))
			row.value_from = 0.72
			row.plain = true
		if _parked_looking:
			_add(UiRow.action("Looking for car parks", "", "...", func() -> void: pass))
	_heading("MEDALS")
	for kind: String in ParkingJob.KINDS:
		var cells: Array[String] = []
		for id: String in career.medals:
			if id.begins_with(kind + ":") and int((career.medals[id] as Array)[0]) > 0:
				cells.append("%s: %s" % [id.get_slice(":", 1), String(ParkingJudge.MEDALS[int((career.medals[id] as Array)[0])]).to_lower()])
		if not cells.is_empty():
			_add(UiRow.action(String(ParkingJob.KINDS[kind]["name"]), "", ", ".join(cells), func() -> void: pass)).plain = true


func _mine() -> void:
	_heading("YOUR VEHICLES")
	for id: String in VehicleSpecs.ORDER:
		if not career.owns(id):
			continue
		var v: Dictionary = career.vehicles[id]
		var r := _add(UiRow.action(VehicleSpecs.get_spec(id)["name"], "%s %s in the tank." % ["%s driven with it." % Activities.distance_text(float(v["km"]) * 1000.0) if float(v["km"]) > 0.05 else "New to you.", "%d%%" % roundi(float(v["fuel"]) * 100.0)], "In use" if career.active == id else "Look", func() -> void:
			_open = id
			_refresh()
			_choose_first.call_deferred()))
		_vehicles[r] = id
	_note = "Work can be done with a lent vehicle too. Your own keeps all of the pay, and can be made better."


func _one_vehicle(id: String) -> void:
	var spec := VehicleSpecs.get_spec(id)
	_heading(String(spec["name"]).to_upper())
	var r := _add(UiRow.action("Drive this one", "Take it out today.", "In use" if career.active == id else "Choose", func() -> void:
		if career.active == id:
			_tell("It is the one you drive.")
			return
		if duty != null and duty.career != null:
			var why := duty.busy_with()
			if why != "":
				_tell(why)
				return
			close()
			duty.begin_with(id, {})
			return
		career.active = id
		career.save(true)
		_refresh()))
	_vehicles[r] = id
	_heading("WORKSHOP")
	for part: String in Economy.UPGRADES:
		var u: Dictionary = Economy.UPGRADES[part]
		var have := career.fitted(id, part)
		var most := Economy.upgrade_steps(part)
		var row := _add(UiRow.action("%s   %d of %d" % [u["name"], have, most], String(u["about"]), "Best there is" if have >= most else Economy.money(Economy.upgrade_price(id, part, have + 1)), func() -> void:
			var wait := career.upgrade_wait(id, part)
			if wait != "":
				_tell(wait)
				return
			career.upgrade(id, part)
			if duty != null and duty.vehicle != null and duty.vehicle.spec_id == id:
				duty.fit_again()
			UiKit.sound("select")
			_refresh()
			_tell("%s fitted." % u["name"])))
		row.plain = true
		_vehicles[row] = id
	if bool(Settings.v("career/wear")):
		var wear := career.wear(id)
		var price := Economy.service_price(id, wear)
		var fresh := wear < 0.15
		var row := _add(UiRow.action("Service   %s" % ("not needed yet" if fresh else ("due" if wear >= 1.0 else "good for another %s" % Activities.distance_text((1.0 - wear) * Economy.SERVICE_KM * 1000.0))), "Oil, brakes and a look at everything. Once it is overdue, the vehicle uses a little more fuel. Nothing breaks.", "" if fresh else Economy.money(price), func() -> void:
			if fresh:
				_tell("It is as good as new.")
			elif career.money < price:
				_tell("That needs %s more" % Economy.money(price - career.money))
			else:
				career.service(id)
				UiKit.sound("select")
				_refresh()
				_tell("As good as new.")))
		row.plain = true
		_vehicles[row] = id
	_heading("LET IT GO")
	var s := _add(UiRow.action("Sell it", "The dealer gives %s, with what is fitted to it." % Economy.money(career.sell_price(id)), Economy.money(career.sell_price(id)), func() -> void:
		var why := career.sell_wait(id)
		if why == "" and duty != null and duty.vehicle != null and duty.vehicle.spec_id == id:
			why = "You are driving it"
		if why != "":
			_tell(why)
			return
		if _certain("sell " + id, "Press again to sell it."):
			career.sell(id)
			_open = ""
			_refresh()
			_choose_first.call_deferred()))
	s.plain = true
	_vehicles[s] = id


func _dealer() -> void:
	for group: Array in [["CARS AND VANS", ["car", "van"]], ["TAXIS", ["taxi"]], ["TRUCKS", ["truck"]], ["BUSES", ["bus"]]]:
		var ids := VehicleSpecs.ORDER.filter(func(id: String) -> bool: return (group[1] as Array).has(Economy.category_of(id)) and not career.owns(id))
		ids.sort_custom(func(a: String, b: String) -> bool: return Economy.vehicle_price(a) < Economy.vehicle_price(b))
		if ids.is_empty():
			continue
		_heading(group[0])
		for id: String in ids:
			var spec := VehicleSpecs.get_spec(id)
			var row := _add(UiRow.action(String(spec["name"]), _what_for(id), Economy.money(Economy.vehicle_price(id)), func() -> void:
				var why := career.buy_wait(id)
				if why != "":
					_tell(why)
					return
				if _certain("buy " + id, "%s. Press again to buy it." % Economy.money(Economy.vehicle_price(id))):
					var before := career.active
					career.buy(id)
					if duty != null:
						career.active = before
					UiKit.sound("select")
					_refresh()
					_tell("It is yours! You find it under Vehicles.")))
			row.plain = true
			_vehicles[row] = id


func _what_for(id: String) -> String:
	var jobs: Array[String] = []
	for t: String in TRADE_ORDER:
		if Economy.suits(id, t):
			jobs.append(String(Economy.TRADES[t]["name"]).to_lower())
	var out := "Good for: %s." % ", ".join(jobs) if not jobs.is_empty() else "For the joy of it."
	if VehicleSpecs.get_spec(id).has("hitch"):
		out = "Pulls trailers: heavy loads and long roads."
	var why := career.buy_wait(id)
	var m: Dictionary = VehicleSpecs.get_spec(id).get("measured", {})
	if not m.is_empty():
		var mph: bool = Settings.v("drive/units") == "mph"
		var top := "%d mph" % roundi(float(m["top"]) * 0.6214) if mph else "%d km/h" % roundi(float(m["top"]))
		out += "\nUp to %s" % top
		if float(m.get("t100", 0.0)) > 0.0:
			out += ", and %s in %.1f s" % ["62 mph" if mph else "100 km/h", float(m["t100"])]
		out += ". It weighs %.1f t." % (float(VehicleSpecs.get_spec(id)["mass"]) / 1000.0)
	return out + ("  " + why + "." if why != "" else "")


func _record() -> void:
	_heading("ALL TOGETHER")
	var nothing := func() -> void: pass
	_add(UiRow.action("Jobs done", "Every job that was finished and paid.", str(career.jobs_done()), nothing))
	for line: Array in [["Distance", "km", "On the road for work and between jobs."], ["Earned", "earned", "All the pay and tips so far."]]:
		var n := career.stat(line[1])
		_add(UiRow.action(line[0], line[2], Activities.distance_text(n * 1000.0) if line[1] == "km" else Economy.money(n), nothing)).plain = true
	_heading("RATINGS")
	for t: String in TRADE_ORDER:
		var n := career.jobs_done(t)
		_add(UiRow.action(String(Economy.TRADES[t]["name"]), "A better rating brings better pay.", "%.1f   %d job%s" % [career.rating(t), n, "" if n == 1 else "s"] if n > 0 else "Not tried yet", nothing)).plain = true
	if not career.days.is_empty():
		_heading("THE LAST DAYS")
		for i in range(career.days.size() - 1, maxi(career.days.size() - 8, -1), -1):
			var d: Dictionary = career.days[i]
			var out := int(d["fuel"]) + int(d["repairs"]) + int(d["fines"])
			_add(UiRow.action("Day %d" % int(d["day"]), "%d job%s, %s.\nPay %s, fuel %s, repairs %s, fines %s, bought for %s." % [int(d["jobs"]), "" if int(d["jobs"]) == 1 else "s", Activities.distance_text(float(d["km"]) * 1000.0), Economy.money(d["income"]), Economy.money(d["fuel"]), Economy.money(d["repairs"]), Economy.money(d["fines"]), Economy.money(d["bought"])], Economy.money(int(d["income"]) - out), nothing)).plain = true
	if not career.log.is_empty():
		_heading("THE BOOKS")
		for i in range(career.log.size() - 1, maxi(career.log.size() - 13, -1), -1):
			var e: Dictionary = career.log[i]
			_add(UiRow.action(String(e["text"]), "Day %d, %s" % [int(e["day"]), UiKit.clock_text(float(e["clock"]))], ("+" if int(e["amount"]) > 0 else "") + Economy.money(int(e["amount"])), nothing)).plain = true


# --- Drawing ---

## Money and level, always in the corner.
func _draw_status() -> void:
	if career == null or free:
		return
	var w := _status.size.x
	var y := UiKit.px(20.0)
	var money := Economy.money(career.money)
	UiKit.write_mid(_status, "num", 0.0, y, money, UiKit.fs(30), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, w)
	var x := w - UiKit.text_width("num", money, UiKit.fs(30)) - 34.0
	var bar := UiKit.px(150.0)
	UiKit.write_mid(_status, "bold", x - bar, y - UiKit.px(6.0), "LEVEL %d" % career.level(), UiKit.fs(15), UiKit.TEXT)
	_status.draw_rect(Rect2(x - bar, y + UiKit.px(9.0), bar, 5.0), Color(1, 1, 1, 0.18))
	_status.draw_rect(Rect2(x - bar, y + UiKit.px(9.0), bar * clampf(career.level_share(), 0.0, 1.0), 5.0), UiKit.ACCENT)


func _draw_side() -> void:
	super()
	if _row == null or not is_instance_valid(_row):
		return
	var w := _side.size.x
	if _vehicles.has(_row):
		var t := UiPictures.vehicle(_vehicles[_row])
		if t != null:
			var s := t.get_size()
			var k := minf(w / s.x, UiKit.px(190.0) / s.y)
			_side.draw_texture_rect(t, Rect2(Vector2((w - s.x * k) * 0.5, _side.size.y - s.y * k - 10.0), s * k), false)
	elif _offers.has(_row):
		var o: Dictionary = _offers[_row]
		if career.jobs_done(o["trade"]) > 0:
			var next := Economy.standing_next(career.jobs_done(o["trade"]), career.rating(o["trade"]))
			UiKit.write_mid(_side, "strong", 0.0, _side.size.y - 62.0, "Your rating" + ("" if next == "" else ".  %s" % next), UiKit.fs(14), UiKit.DIM)
			JobPanel.draw_stars(_side, Vector2(0, _side.size.y - 40.0), 22.0, career.rating(o["trade"]))
	elif String(pages[page]) == "Record":
		_draw_days(Rect2(0, _side.size.y - UiKit.px(170.0), w, UiKit.px(150.0)))


## What was earned on each of the last days.
func _draw_days(r: Rect2) -> void:
	var list := career.days.slice(-14)
	if list.size() < 2:
		return
	var most := 1.0
	for d: Dictionary in list:
		most = maxf(most, float(d["income"]))
	UiKit.write_mid(_side, "strong", r.position.x, r.position.y, "Pay by day, most %s" % Economy.money(most), UiKit.fs(13), UiKit.DIM)
	var each := r.size.x / 14.0
	var foot := r.end.y
	for i in list.size():
		var h := (r.size.y - 24.0) * float(list[i]["income"]) / most
		_side.draw_rect(Rect2(r.position.x + i * each, foot - h, each - 4.0, maxf(h, 2.0)), UiKit.ACCENT if i == list.size() - 1 else Color(UiKit.TEXT, 0.45))
	_side.draw_rect(Rect2(r.position.x, foot, r.size.x, 1.0), Color(1, 1, 1, 0.25))
