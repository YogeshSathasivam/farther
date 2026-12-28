class_name CareerMenu
extends UiPages
## The career: what to do next, the work there is, your own vehicles, the dealer and the record book.
## Opens from the main menu, and over a drive with the job button. There is one career; free drive never touches it.

signal start(opts: Dictionary)

## Pages with a vehicle on them: a list on the left, and the large half on the right.
const STAGED := {"Home": "goals", "Vehicles": "own", "Dealer": "compare"}
const TRADE_ORDER := ["delivery", "taxi", "truck", "bus"]

var duty: Duty # when it is opened over a drive
var free := false # over a free drive: work and parking for the fun of it, with nothing kept
var career: Career
var _status := Control.new()
var _stage := CareerStage.new()
var _reward: Reward
var _board := {}
var _looking := true
var _offers := {} # row -> offer
var _vehicles := {} # row -> vehicle id
var _open := "" # the vehicle whose parts are shown
var _sure := "" # what the next press will really do
var _task := -1
var _again := false # a search is to begin as soon as the one before has ended
var _asked := false # the drive is searching for these pages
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
	_stage.career = career
	content.add_child(_stage)
	_side.add_to_group("vehicle_pictures")
	_find_work()
	super()
	_level_reached()


func _place() -> void:
	super()
	_status.position = Vector2(content.size.x * 0.4, 0.0)
	_status.size = Vector2(content.size.x * 0.6, UiKit.px(56.0))
	_status.queue_redraw()
	var staged := STAGED.has(String(pages[page]))
	_stage.visible = staged
	if staged and _list != null:
		var w := content.size.x
		var words := UiKit.px(104.0) # under the list: what the chosen line is about
		var list_w := clampf(w * 0.40, 360.0, 640.0)
		var tall := _scroll.size.y
		_stage.position = Vector2(list_w + 48.0, _scroll.position.y + 6.0)
		_stage.size = Vector2(w - list_w - 48.0, tall - 6.0)
		_side.position = Vector2(0.0, _scroll.position.y + tall - words)
		_side.size = Vector2(list_w, words)
		_scroll.size = Vector2(list_w, tall - words - 12.0)


## A level reached since these pages were last open is told once.
func _level_reached() -> void:
	if free:
		return
	var l := career.level()
	var told := int(career.stat("level_told"))
	if career.most("level_told", l) and told > 0:
		_reward = Reward.give(self, "LEVEL REACHED", "LEVEL %d" % l, "%d job%s done%s" % [career.jobs_done(), "" if career.jobs_done() == 1 else "s", _stage._opens(l)])


func _button(event: InputEvent) -> bool:
	if is_instance_valid(_reward) and _reward.press(event):
		return true
	return super(event)


## The vehicle on the stage goes with the chosen line.
func _put_on_stage() -> void:
	var name := String(pages[page])
	if not STAGED.has(name):
		return
	_stage.mode = STAGED[name]
	var id := career.active
	if _row != null and is_instance_valid(_row):
		if _vehicles.has(_row):
			id = _vehicles[_row]
		elif _offers.has(_row):
			id = vehicle_for(_offers[_row])
	_stage.put(id, not career.owns(id) and name == "Home")


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## Everything is asked once more: a new licence opens work that was left out before.
func _look_again() -> void:
	_board = {}
	_looking = true
	_asked = false
	_again = true


## The work near where the last drive ended. In a drive it is what the drive has found already.
func _find_work() -> void:
	if duty != null:
		_board = duty.board
		_looking = duty.board.is_empty()
		_find_parking()
		_again = _looking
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
	var out := {} # each search has its own, for the thread writes into it
	_found = out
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
	if duty != null and duty.searching and get_tree().paused:
		duty.world.jobs.pump(2.0) # the world stands still behind these pages, and so would the search
	if duty != null and _asked and not duty.searching:
		_asked = false
		_board = duty.board
		_looking = false
		_work_found()
	if _again and _task < 0 and (duty == null or not duty.searching):
		_again = false
		if duty != null:
			duty.look_for_work()
			_asked = true
		else:
			_find_at_home()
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
		if _again:
			return # it was asked before the new licence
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
	_place()
	_put_on_stage()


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
		_said = career.trouble
	_heading("DAY %d" % career.day)
	var held := HeldJob.about(career.held) if duty == null else {}
	if not held.is_empty() and VehicleSpecs.ORDER.has(held["vehicle"]):
		var r := _add(UiRow.action("Go on with your job", "%s. %s. If you begin something else, a colleague takes it over." % [held["title"], held["line"]], "Drive", func() -> void:
			close()
			start.emit(_options(held["vehicle"]))))
		_vehicles[r] = held["vehicle"]
		_make_big(r, String(held["title"]))
	if duty == null:
		var id := career.active
		# No work for any licence in hand: then the first thing to do is to get one.
		var first := "" if _has_work() or not held.is_empty() else _first_licence()
		if first != "":
			var d: Dictionary = Economy.LICENCES[first]
			var wait := career.licence_wait(first)
			var later := career.licence_on_credit() == first
			var row := _add(UiRow.action("Get the %s licence" % String(d["name"]).to_lower(), String(d["about"]) + "  A vehicle for it is lent to you until you have your own.", wait if wait != "" else ("Pay later" if later else Economy.money(int(d["price"]))), _take_licence.bind(first)))
			_vehicles[row] = _for_licence(first)
			_make_big(row, "Pay later, from your first fares" if later else "There is work for it at once")
		var r := _add(UiRow.action("Take a drive" if first != "" else "Go to work" if not career.fresh else "Start your first day", ("Drive your %s." if first != "" else "Drive your %s. Work comes to you on the way, and the job board is one button away.") % VehicleSpecs.get_spec(id)["model"], "Drive", func() -> void:
			close()
			start.emit(_options(id))))
		_vehicles[r] = id
		if held.is_empty() and first == "":
			_make_big(r, "Work comes to you on the way")
	else:
		_make_big(_add(UiRow.action("Drive on", "Back to the road.", "Drive", close)), "Back to the road")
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
	_stage.goal = []
	if not next.is_empty():
		if duty != null or _has_work(): # otherwise it is the first row of the page already
			_add(UiRow.action(next[0], next[1], next[2], next[3])).value_from = 0.6
		_stage.goal = [String(next[0]).trim_prefix("Next: ").trim_prefix("the ").trim_prefix("your own ").capitalize() if String(next[0]).contains("licence") else String(next[0]).trim_prefix("Next: your own "), next[4], next[5]]
	_heading("LICENCES")
	for l: String in Economy.LICENCES:
		var d: Dictionary = Economy.LICENCES[l]
		var have := career.has_licence(l)
		if Economy.closed(l) and not have:
			continue # nothing is shown that this version does not have
		var words := "Yours" if have else "Pay later" if career.licence_on_credit() == l else ("From level %d" % int(d["level"]) if career.level() < int(d["level"]) else Economy.money(int(d["price"])))
		var r := _add(UiRow.action(String(d["name"]), String(d["about"]) + ("" if have else "  A vehicle for it is lent to you until you have your own."), words, func() -> void:
			if not have:
				_take_licence(l)))
		r.plain = not have
		_vehicles[r] = _for_licence(l)


func _take_licence(l: String) -> void:
	var wait := career.licence_wait(l)
	if wait != "":
		_tell(wait)
		return
	var title := String(Economy.LICENCES[l]["name"])
	career.buy_licence(l)
	_look_again()
	_refresh()
	_reward = Reward.give(self, "LICENCE PASSED", title.to_upper(), "There is work for it on the Jobs page, and a vehicle is lent to you for it.", _for_licence(l))
	_tell("You have the %s licence. There is work for it on the Jobs page." % title.to_lower())


func _has_work() -> bool:
	return _trades().any(func(t: String) -> bool: return career.has_licence(Economy.TRADES[t]["licence"]))


## The first licence with work that one does not have yet.
func _first_licence() -> String:
	if career.licence_on_credit() != "":
		return career.licence_on_credit()
	for t: String in _trades():
		if not career.has_licence(Economy.TRADES[t]["licence"]):
			return Economy.TRADES[t]["licence"]
	return ""


## The one thing a page is about.
func _make_big(r: UiRow, words: String) -> void:
	r.big = words
	r.custom_minimum_size.y = UiKit.px(88.0)


## What is driven with a licence: one's own if there is one, or what is lent.
func _for_licence(l: String) -> String:
	for id: String in career.vehicles:
		if Economy.licence_of(id) == l:
			return id
	for t: String in Economy.TRADES:
		if Economy.TRADES[t]["licence"] == l:
			return Economy.TRADES[t]["lend"]
	for id: String in VehicleSpecs.ORDER:
		if Economy.licence_of(id) == l:
			return id
	return career.active


## What there is to work towards: [title, about, words, press, what is missing, share of the way there].
func _next_goal() -> Array:
	for l: String in ["taxi", "truck", "bus", "lorry"]:
		if not career.has_licence(l) and not Economy.closed(l):
			var d: Dictionary = Economy.LICENCES[l]
			var wait := career.licence_wait(l)
			return ["Next: the %s licence" % String(d["name"]).to_lower(), String(d["about"]), wait if wait != "" else "Ready", func() -> void: _tell("Choose it below, under Licences."), "Pay later, from your first fares." if career.licence_on_credit() == l else _missing(int(d["price"]), int(d["level"])), 1.0 if career.licence_on_credit() == l else minf(float(career.money) / maxf(float(d["price"]), 1.0), 1.0) if career.level() >= int(d["level"]) else float(career.xp) / maxf(Economy.xp_for(int(d["level"])), 1.0)]
	var best := ""
	for id: String in VehicleSpecs.ORDER:
		if not career.owns(id) and not Economy.closed(Economy.licence_of(id)) and career.has_licence(Economy.licence_of(id)) and Economy.TRADES.keys().any(func(t: String) -> bool: return t != "delivery" and Economy.suits(id, t)):
			if best == "" or Economy.vehicle_price(id) < Economy.vehicle_price(best):
				best = id
	if best == "":
		return []
	return ["Next: your own %s" % VehicleSpecs.get_spec(best)["model"], "With a vehicle of your own you keep all of the pay, not %d%% of it." % roundi(Economy.LENT_SHARE * 100.0), career.buy_wait(best) if career.buy_wait(best) != "" else "Ready", func() -> void: show_page(pages.find("Dealer")), _missing(Economy.vehicle_price(best), 1), float(career.money) / maxf(Economy.vehicle_price(best), 1.0)]


func _missing(price: int, from_level: int) -> String:
	if career.level() < from_level:
		return "From level %d, for %s." % [from_level, Economy.money(price)]
	if career.money < price:
		return "%s of %s." % [Economy.money(career.money), Economy.money(price)]
	return "You can have it now, for %s." % Economy.money(price)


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


## The trades this version has.
func _trades() -> Array:
	return TRADE_ORDER.filter(func(t: String) -> bool: return not Economy.closed(t))


func _jobs() -> void:
	if _looking:
		_heading("LOOKING FOR WORK")
		return
	for trade: String in _trades():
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
	var any := false
	for kind: String in ParkingJob.KINDS:
		var cells: Array[String] = []
		for id: String in career.medals:
			if id.begins_with(kind + ":") and int((career.medals[id] as Array)[0]) > 0:
				cells.append("%s: %s" % [id.get_slice(":", 1), String(ParkingJudge.MEDALS[int((career.medals[id] as Array)[0])]).to_lower()])
		if not cells.is_empty():
			_add(UiRow.action(String(ParkingJob.KINDS[kind]["name"]), "", ", ".join(cells), func() -> void: pass)).plain = true
			any = true
	if not any:
		_add(UiRow.action("None yet", "Park neatly in a challenge and the first medal is shown here.", "", func() -> void: pass)).plain = true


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
		var ids := VehicleSpecs.ORDER.filter(func(id: String) -> bool: return (group[1] as Array).has(Economy.category_of(id)) and not career.owns(id) and not Economy.closed(Economy.licence_of(id)))
		ids.sort_custom(func(a: String, b: String) -> bool: return Economy.vehicle_price(a) < Economy.vehicle_price(b))
		if ids.is_empty():
			continue
		_heading(group[0])
		for id: String in ids:
			var spec := VehicleSpecs.get_spec(id)
			var row := _add(UiRow.action(String(spec["name"]), String(spec["blurb"]), Economy.money(Economy.vehicle_price(id)), func() -> void:
				var why := career.buy_wait(id)
				if why != "":
					_tell(why)
					return
				if _certain("buy " + id, "%s. Press again to buy it." % Economy.money(Economy.vehicle_price(id))):
					var before := career.active
					career.buy(id)
					if duty != null:
						career.active = before
					_refresh()
					_reward = Reward.give(self, "YOURS", String(spec["name"]), "It stands ready under Vehicles, and all of its pay is yours.", id)
					_tell("It is yours! You find it under Vehicles.")))
			row.plain = true
			_vehicles[row] = id


func _record() -> void:
	_heading("ALL TOGETHER")
	var nothing := func() -> void: pass
	_add(UiRow.action("Jobs done", "Every job that was finished and paid.", str(career.jobs_done()), nothing))
	for line: Array in [["Distance", "km", "On the road for work and between jobs."], ["Earned", "earned", "All the pay and tips so far."]]:
		var n := career.stat(line[1])
		_add(UiRow.action(line[0], line[2], Activities.distance_text(n * 1000.0) if line[1] == "km" else Economy.money(n), nothing)).plain = true
	_heading("RATINGS")
	for t: String in _trades():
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
	if duty == null:
		_heading("THIS CAREER")
		_add(UiRow.action("Start again", "A new career from the first day, with the old hatchback and %s. Money, vehicles, licences and the record are gone for good." % Economy.money(Economy.START_MONEY), "Start again", func() -> void:
			if _certain("again", "This cannot be undone. Press again to start a new career."):
				career.start_again()
				_find_work()
				_refresh()
				_tell("A new start. Good luck!")))


# --- Drawing ---

## Money and level, always in the corner.
func _draw_status() -> void:
	if career == null or free:
		return
	var w := _status.size.x
	var y := UiKit.px(20.0)
	var money := Economy.money(career.money)
	UiKit.write_mid(_status, "num", 0.0, y, money, UiKit.fs(30), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, w)
	if career.owed > 0:
		UiKit.write_mid(_status, "body", 0.0, y + UiKit.px(29.0), "To pay back: %s, a quarter of each payment" % Economy.money(career.owed), UiKit.fs(14), UiKit.ACCENT_HI, HORIZONTAL_ALIGNMENT_RIGHT, w)
	var x := w - UiKit.text_width("num", money, UiKit.fs(30)) - 34.0
	var bar := UiKit.px(150.0)
	UiKit.write_mid(_status, "bold", x - bar, y - UiKit.px(6.0), "LEVEL %d" % career.level(), UiKit.fs(15), UiKit.TEXT)
	_status.draw_rect(Rect2(x - bar, y + UiKit.px(9.0), bar, 5.0), Color(1, 1, 1, 0.18))
	_status.draw_rect(Rect2(x - bar, y + UiKit.px(9.0), bar * clampf(career.level_share(), 0.0, 1.0), 5.0), UiKit.ACCENT)


func _draw_side() -> void:
	_put_on_stage()
	if STAGED.has(String(pages[page])):
		_draw_words()
		return
	if _row != null and is_instance_valid(_row) and _offers.has(_row):
		_draw_offer(_offers[_row])
		return
	super()
	if String(pages[page]) == "Record":
		_draw_days(Rect2(0, _side.size.y - UiKit.px(170.0), _side.size.x, UiKit.px(150.0)))


## Under the list: what the chosen line is about, or the answer to what was pressed.
func _draw_words() -> void:
	_side.draw_rect(Rect2(0.0, 0.0, _side.size.x, 1.0), Color(1, 1, 1, 0.2))
	var words := _said if _said != "" else (_row.about if _row != null and is_instance_valid(_row) and _row.about != "" else _note)
	var f := UiKit.font("body")
	var fsize := UiKit.fs(15)
	_side.draw_multiline_string(f, Vector2(14.0 if _said != "" else 0.0, 14.0 + f.get_ascent(fsize)), words, HORIZONTAL_ALIGNMENT_LEFT, _side.size.x - 14.0, fsize, 4, UiKit.ACCENT_HI if _said != "" else UiKit.TEXT)
	if _said != "":
		_side.draw_rect(Rect2(0.0, 14.0, 3.0, UiKit.px(22.0)), UiKit.ACCENT)


## A job: what it pays first, then what it is, and what it is done with.
func _draw_offer(o: Dictionary) -> void:
	var w := _side.size.x
	UiIcons.draw(_side, String(Economy.TRADES[o["trade"]]["icon"]) if Economy.TRADES.has(o["trade"]) else "route", Vector2(UiKit.px(16.0), UiKit.px(24.0)), UiKit.px(32.0), UiKit.ACCENT)
	UiKit.write_mid(_side, "num", UiKit.px(44.0), UiKit.px(24.0), _worth(o), CareerStage._fit("num", _worth(o), 44, w - UiKit.px(44.0)), UiKit.TEXT)
	var f := UiKit.font("wide")
	var y := UiKit.px(56.0)
	_side.draw_multiline_string(f, Vector2(0, y + f.get_ascent(UiKit.fs(19))), String(o["line"]), HORIZONTAL_ALIGNMENT_LEFT, w, UiKit.fs(19), 2, UiKit.TEXT)
	y += minf(f.get_multiline_string_size(String(o["line"]), HORIZONTAL_ALIGNMENT_LEFT, w, UiKit.fs(19)).y, f.get_height(UiKit.fs(19)) * 2.0) + 12.0
	y = _paragraph(_about(o), y, UiKit.fs(16), UiKit.TEXT, w)
	if _said != "":
		_side.draw_rect(Rect2(0, y + 6.0, 3.0, UiKit.px(24.0)), UiKit.ACCENT)
		y = _paragraph(_said, y + 4.0, UiKit.fs(15), UiKit.ACCENT_HI, w, 14.0)
	var foot := _side.size.y
	if career.jobs_done(o["trade"]) > 0:
		var next := Economy.standing_next(career.jobs_done(o["trade"]), career.rating(o["trade"]))
		UiKit.write_mid(_side, "strong", 0.0, foot - 44.0, "Your rating" + ("" if next == "" else ".  %s" % next), UiKit.fs(14), UiKit.DIM)
		JobPanel.draw_stars(_side, Vector2(0, foot - 20.0), 22.0, career.rating(o["trade"]))
		foot -= 64.0
	var id := vehicle_for(o)
	var t := UiPictures.vehicle(id) if id != "" else null
	if t != null and foot - y > 60.0:
		var s := t.get_size()
		var k := minf(w / s.x, minf(foot - y - 10.0, UiKit.px(230.0)) / s.y)
		_side.draw_texture_rect(t, Rect2(Vector2(0.0, foot - s.y * k - 6.0), s * k), false)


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
