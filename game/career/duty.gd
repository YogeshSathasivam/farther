class_name Duty
extends Node3D
## The working side of a drive: the job in hand, requests that come in, people waving at the roadside, fuel, the
## help on offer, and the career it all counts for. In free drive there is no career: jobs are done for the fun of it.

signal changed
signal job_ended(summary: Dictionary)

const ASK_TIME := 18.0 # seconds a request stays up
const HOLD := 0.55 # seconds that make a press a long one
const LOW := 0.18
const VERY_LOW := 0.07
const FILL_TIME := {"petrol": 9.0, "diesel": 11.0, "electric": 22.0} # seconds from empty to full

var session: DriveSession
var world: World
var nav: Navigator
var driver: PlayerDriver
var acts: Activities
var career: Career # null in free drive
var link: WorldLink
var vehicle: Vehicle
var guide := GroundGuide.new()

var job: Job
var lent := false
var taking := false # requests come in
var asking := {} # the request that is up
var asking_left := 0.0
var board := {} # trade -> offers, for the menus and the map
var searching := false
var result := {} # the summary of the last job, while it is shown
var result_left := 0.0
var docking := {} # for the display: how a vehicle stands against its bay
var help := {} # what the button does now: {id, label}
var waiting_trailer: Node3D
var moving := false
var dt := 0.016

var fuel := Fuel.new()
var station := {} # the nearest place to fill up
var at_pump := {}
var filling := false
var fill_cost := 0.0
var stranded := 0.0 # seconds until help is there; 0 means not called
var hail := {} # somebody waving: {trip, rider, spot, kerb}

var top_view: Camera3D
var _held := 0.0
var _was_held := false
var _spent := false # this press has done its work
var _next_ask := 9.0
var _ask_count := 0
var _second := 0.0
var _looked_at := Vector2.INF
var _looked_salt := -1
var _look_wait := 0.0
var _station_wait := 0.0
var _save_wait := 20.0
var _warned := 0
var _last := Vector2.ZERO
var _known := false
var _loaded := 0.0
var _chosen := {} # an offer to start as soon as the vehicle is on a road
var _chosen_wait := 0.0
var _refit := false
var _pressed_at := -1 # the last tick the button was looked at
var rested := false # had a break: the next job pays a little more
var _wheel_time := 0.0 # seconds at the wheel since the last break
var _break := 0.0
var _overdue := false # wants a service
var _fuel_was := 0.0
var _to_take_up := {} # the job from last time, as soon as the vehicle stands on a road or in a yard


func _ready() -> void:
	link = WorldLink.new(world.gen, world, nav)
	guide.link = link
	add_child(guide)
	world.shifted.append(_shift)
	taking = career != null
	Settings.changed.connect(_on_setting)
	_chosen = session.options.get("job", {})
	if career != null:
		if career.home_seed == 0:
			career.home_seed = int(world.options.get("seed", Settings.v("world/seed")))
		_to_take_up = career.held
		if career.trouble != "":
			say(career.trouble, 8.0)
			career.trouble = ""
		get_tree().root.close_requested.connect(finish)


func _exit_tree() -> void:
	finish()
	if world != null and is_instance_valid(world):
		world.shifted.erase(_shift)


## Before the vehicle is made: what is fitted to it, in the career.
func fitted_for(id: String) -> Dictionary:
	return (career.vehicles[id]["fitted"] as Dictionary) if career != null and career.owns(id) else {}


func attach(v: Vehicle) -> void:
	_keep_fuel()
	if job != null:
		job.score.detach(vehicle)
	elif vehicle != null and is_instance_valid(vehicle) and vehicle.impact.is_connected(_on_impact):
		vehicle.impact.disconnect(_on_impact)
	vehicle = v
	lent = career != null and not career.owns(v.spec_id)
	fuel.setup(v.spec)
	_use_fuel()
	v.impact.connect(_on_impact)
	if job != null:
		job.score.attach(v)
	_warned = 0
	_known = false
	if career != null and not lent:
		career.active = v.spec_id


## Whether fuel runs down is a setting, which may be changed during a drive too.
func _use_fuel() -> void:
	vehicle.fuel_used = bool(Settings.v("career/fuel" if career != null else "drive/fuel"))
	vehicle.fuel = float(career.vehicles[vehicle.spec_id]["fuel"]) if vehicle.fuel_used and career != null and not lent else 1.0
	stranded = 0.0


func _on_setting(key: String) -> void:
	if key == ("career/fuel" if career != null else "drive/fuel") and vehicle != null and is_instance_valid(vehicle):
		_keep_fuel()
		_use_fuel()


func _on_impact(strength: float) -> void:
	# Knocks between jobs, to one's own vehicle.
	if career != null and not lent and job == null and strength > 2.0 and not vehicle.not_mine:
		career.bill += Economy.repair_cost(vehicle.spec_id, strength) * 0.5


func _keep_fuel() -> void:
	if career != null and vehicle != null and is_instance_valid(vehicle) and vehicle.fuel_used and career.owns(vehicle.spec_id):
		career.vehicles[vehicle.spec_id]["fuel"] = vehicle.fuel


## Puts the job in hand on record as well, so that it can be gone on with next time.
func _keep_job() -> void:
	if career != null and _to_take_up.is_empty():
		career.held = HeldJob.pack(job)


## Goes on with the job from last time. If its vehicle or its places are no longer there, somebody else has done it.
func _take_up() -> void:
	var kept := _to_take_up
	var offer := HeldJob.offer_of(kept)
	if offer.is_empty() or String(kept["vehicle"]) != vehicle.spec_id or not HeldJob.same_world(kept, link.world_seed):
		print("a job in hand: with the %s in world %s, now the %s in world %d%s" % [kept.get("vehicle"), kept.get("world"), vehicle.spec_id, link.world_seed, ", its offer cannot be read" if offer.is_empty() else ""])
		_hand_on(kept)
		return
	if searching:
		return
	searching = true
	var l := link
	world.jobs.add(3000.0, func() -> bool:
		return HeldJob.still_there(offer, l), func(there: bool) -> void:
			searching = false
			if job != null or _to_take_up.is_empty():
				return
			if not there:
				_hand_on(kept)
				return
			_to_take_up = {}
			_begin(offer, kept)
			if job != null:
				say("On with the job. %s" % job.line, 5.0))


func _hand_on(kept: Dictionary) -> void:
	_to_take_up = {}
	career.held = {}
	say("A colleague has finished “%s” for you. It does not count against you." % String(kept.get("title", "your last job")), 6.0)


## The trailer that was behind the lorry before the break.
func trailer_again(id: String, full: float, yaw: float) -> void:
	var back := vehicle.global_transform.basis if yaw == INF else Basis(Vector3.UP, yaw)
	bring_trailer(id, full, Transform3D(back.orthonormalized(), vehicle.global_position))
	if waiting_trailer != null:
		waiting_trailer.call("join", vehicle)


## Puts everything on record, the job in hand too.
func finish() -> void:
	if filling:
		_stop_filling()
	if career == null:
		return
	_keep_fuel()
	if vehicle != null and is_instance_valid(vehicle) and vehicle.is_inside_tree():
		var p := where()
		var f := -vehicle.global_transform.basis.z
		career.at = {"x": p.x, "z": p.y, "fx": f.x, "fz": f.z}
	_keep_job()
	career.settle_bill()
	career.save(true)


func _shift(by: Vector3) -> void:
	guide.shift(by)
	for c in get_children():
		if c is Rider:
			(c as Rider).global_position += by
			(c as Rider).shift(by)
	if not hail.is_empty():
		hail["at"] = (hail["at"] as Vector3) + by


# --- For the jobs ---

func say(text: String, seconds: float = 4.0) -> void:
	acts.message.emit(text, seconds)


func sound(name: String, loud: float = 0.6) -> void:
	if name != "" and session != null and session.audio != null:
		session.audio.play_once(name, loud, 1.0, "Ambient")


func _loop(name: String, loud: float) -> void:
	if session != null and session.audio != null:
		session.audio.set_loop(name, loud)


## Vehicles with doors that move make the sound themselves.
func door_sound(opens: bool) -> void:
	if not vehicle.spec.has("doors"):
		sound("load_open" if opens else "load_shut", 0.7)


func visual() -> VehicleVisual:
	return session.visual if session != null else null


func where() -> Vector2:
	return Vector2(vehicle.global_position.x + world.origin_x, vehicle.global_position.z + world.origin_z)


func on_auto() -> bool:
	return driver.autodrive_on and driver.auto_mode() != "lane"


## Autodrive looks after everything: then doors, hitching and parking also go by themselves.
func on_auto_hands() -> bool:
	return driver.autodrive_on and driver.auto_mode() == "full"


## Where autodrive should come to a stand at the side of the road: {key, along, shift}, or {} to drive on.
func halt(at: Dictionary) -> void:
	if driver != null and driver.autodrive != null:
		driver.autodrive.halt = at


func dark() -> bool:
	return world.atmosphere != null and world.atmosphere.is_dark()


func hours() -> float:
	return float(world.atmosphere.time_hours) if world.atmosphere != null else 12.0


func sky() -> String:
	return String(world.atmosphere.weather) if world.atmosphere != null else "fair"


## How many people are about, against the usual: more in the morning and after work, few at night.
func busy_hour() -> float:
	var h := hours()
	if h < 5.0 or h > 22.5:
		return 0.4
	return 1.35 if (h > 6.8 and h < 9.2) or (h > 15.8 and h < 18.5) else 1.0


func meter(figures: String) -> void:
	var v := visual()
	if v != null and v.has_method("set_fare"):
		v.call("set_fare", figures)


## The lamp on a taxi's roof: 0 free, 1 taken.
func board_lamp(state: int) -> void:
	var v := visual()
	if v != null and v.has_method("set_roof_sign"):
		v.call("set_roof_sign", state)


func route_text(number: String, place: String) -> void:
	var v := visual()
	if v != null and v.has_method("set_route"):
		v.call("set_route", number, place)


func load_vehicle(tonnes: float) -> void:
	# A box truck really gets heavier; the springs and brakes have to cope.
	if vehicle == null or not is_instance_valid(vehicle):
		return
	if vehicle.has_method("load_up"):
		vehicle.call("load_up", tonnes * 1000.0)
	_loaded = tonnes


## What the button does now, said by whoever wants it in this tick.
func offer_help(id: String, label: String) -> void:
	help = {"id": id, "label": label, "t": 0.25}


func trailer() -> Node3D:
	return vehicle.get("trailer") as Node3D if vehicle != null and "trailer" in vehicle else null


## Gets the shapes of a trailer from the disk on a thread, long before it is there to be hitched.
func trailer_ahead(id: String) -> void:
	for file: String in [id, id + "_lod", "running"]:
		var path := "res://assets/vehicles/trailers/%s.glb" % file
		if not _asked_for.has(path) and ResourceLoader.exists(path):
			_asked_for[path] = true
			ResourceLoader.load_threaded_request(path)
			_ahead.append(path)


var _ahead: Array[String] = []
var _asked_for := {}
var _shapes: Array[Resource] = [] # kept, so that they are still there when they are asked for


func _fetch_ahead() -> void:
	for path: String in _ahead.duplicate():
		if ResourceLoader.load_threaded_get_status(path) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_ahead.erase(path)
			_shapes.append(ResourceLoader.load_threaded_get(path))


func bring_trailer(id: String, full: float, xform: Transform3D) -> void:
	if not ResourceLoader.exists("res://game/vehicle/trailer.gd") or not "trailer" in vehicle:
		return
	take_trailer_away()
	var t: Node3D = load("res://game/vehicle/trailer.gd").new()
	world.add_child(t)
	t.call("setup", id, full)
	t.set("ground_lookup", world.ground_at)
	t.call("place", xform)
	waiting_trailer = t


func hitch() -> void:
	if moving:
		return # it is being done, behind the dark
	if vehicle.has_method("hitch") and vehicle.call("hitch"):
		sound("hitch", 0.8)


func hitch_now() -> void:
	if waiting_trailer != null and is_instance_valid(waiting_trailer) and not moving:
		moving = true
		# The lorry is put in front of the trailer, not the other way round: the bay behind may be a wall.
		var pin: Vector3 = waiting_trailer.call("pin_point")
		var fwd := ParkingJudge._flat(-waiting_trailer.global_transform.basis.z)
		var at := pin + fwd * (vehicle.spec["hitch"] as Vector3).z
		at.y = world.ground_at(at)
		var its_job := job
		var its_step := job.at if job != null else -1
		await _taken_to(Transform3D(Basis.looking_at(fwd, Vector3.UP), at))
		# Only if that is still what is to be done: not if the job was given up in the dark, or the trailer is on already.
		var still := job == its_job and (job == null or job.at == its_step)
		if still and waiting_trailer != null and is_instance_valid(waiting_trailer) and trailer() == null:
			waiting_trailer.call("join", vehicle)
			sound("hitch", 0.8)
		moving = false


func unhitch() -> void:
	if vehicle.has_method("unhitch") and vehicle.call("unhitch"):
		sound("hitch", 0.7)


## A trailer that nobody needs any more goes once it is out of sight.
func take_trailer_away() -> void:
	var t := waiting_trailer
	waiting_trailer = null
	if t != null and is_instance_valid(t):
		if t == trailer():
			t.call("let_go")
		_left_behind.append(t)


var _left_behind: Array[Node3D] = []


func _sweep() -> void:
	for t: Variant in _left_behind.duplicate():
		if not is_instance_valid(t):
			_left_behind.erase(t)
		elif (t as Node3D).global_position.distance_to(vehicle.global_position) > 260.0:
			_left_behind.erase(t)
			(t as Node3D).queue_free()


## Sets the vehicle down somewhere close by, in a yard or a bay, behind the same moment of black as every jump: it lifts
## once the ground is there and the picture runs evenly.
func put(goal: Transform3D) -> void:
	if moving or session == null:
		return
	moving = true
	await _taken_to(goal)
	moving = false


func _taken_to(goal: Transform3D) -> void:
	var fwd := ParkingJudge._flat(-goal.basis.z)
	var spot := {"x": goal.origin.x + world.origin_x, "z": goal.origin.z + world.origin_z, "y": goal.origin.y, "facing": fwd, "lift": 0.02}
	await session.take(func() -> Dictionary: return spot)


# --- Jobs ---

func busy() -> bool:
	return job != null


## Why nothing new can be begun just now, or "".
func busy_with() -> String:
	return "Finish the job you have first" if job != null else ""


## From the menus: changes to a vehicle, if it is another one, and starts an offer ({} for the change alone).
func begin_with(id: String, offer: Dictionary) -> void:
	if busy():
		return
	if vehicle.spec_id != id:
		_swap(id, offer)
	elif not offer.is_empty():
		start(offer)


func _swap(id: String, offer: Dictionary) -> void:
	if moving:
		return
	moving = true
	# In a lane close by, clear of junctions and of everybody there.
	var xf := vehicle.global_transform
	xf.origin += Vector3(world.origin_x, 0.0, world.origin_z)
	var off: Dictionary = offer.get("off", {})
	var way := Vector3(float(off["fx"]), 0.0, float(off["fz"])) if not off.is_empty() and float(offer.get("away", INF)) < 60000.0 else -xf.basis.z
	await session.take(world.find_spot.bind("teleport", xf, way), id)
	moving = false
	if not offer.is_empty():
		_chosen = offer


## After something was fitted in the workshop: the vehicle being driven gets it at once, or when the job is done.
func fit_again() -> void:
	_refit = true


## Which trade the vehicle being driven is for.
func trade_of(id: String = "") -> String:
	var c := Economy.category_of(id if id != "" else vehicle.spec_id)
	for t: String in ["taxi", "truck", "bus", "delivery"]:
		if (Economy.TRADES[t]["for"] as Array).has(c):
			return t
	return "delivery"


static func make(offer: Dictionary) -> Job:
	match String(offer["trade"]):
		"taxi":
			return TaxiJob.new()
		"truck":
			return TruckJob.new()
		"bus":
			return BusJob.new()
		"parking":
			return ParkingJob.new()
		_:
			return DeliveryJob.new()


## Why an offer cannot be taken with the vehicle being driven, or "".
func cannot(offer: Dictionary) -> String:
	if job != null:
		return "Finish what you are doing first"
	var trade: String = offer["trade"]
	if trade == "parking":
		return ""
	if not (Economy.TRADES[trade]["for"] as Array).has(Economy.category_of(vehicle.spec_id)):
		return "Needs a %s" % {"taxi": "taxi", "truck": "truck", "bus": "bus"}.get(trade, "car or van")
	if offer.get("van", false) and Economy.category_of(vehicle.spec_id) != "van":
		return "Needs a van"
	if String(offer.get("trailer", "")) != "" and not vehicle.spec.has("hitch"):
		return "Needs a lorry that can pull a trailer"
	if trade == "truck" and String(offer.get("trailer", "")) == "" and vehicle.spec.has("hitch"):
		return "Needs a box truck"
	if career != null:
		var licence := Economy.licence_of(vehicle.spec_id)
		if not career.has_licence(licence):
			return "Needs the %s licence" % String(Economy.LICENCES[licence]["name"]).to_lower()
	return ""


func start(offer: Dictionary) -> bool:
	var why := cannot(offer)
	if why != "":
		say(why, 3.5)
		return false
	asking = {}
	result = {}
	if offer["trade"] != "taxi" or not offer.get("hailed", false):
		_drop_hail()
	if not _to_take_up.is_empty():
		_hand_on(_to_take_up)
	_begin(offer)
	if job != null:
		var words := job.opening()
		say(words if words != "" else job.title + ": " + job.line, 6.0)
	return true


## kept: how the job stood when it was left, if it is not new.
func _begin(offer: Dictionary, kept: Dictionary = {}) -> void:
	job = make(offer)
	acts.current = "job"
	acts.job = job
	job.prepare(self, offer)
	job.score.attach(vehicle)
	if not hail.is_empty():
		job.riders.append(hail["rider"])
		hail = {}
	job.finished.connect(_on_finished)
	nav.clear_route()
	if kept.is_empty():
		job.begin()
	else:
		job.go_on(kept)
	changed.emit()


func _on_finished(summary: Dictionary) -> void:
	if asking.has("dare"):
		asking = {}
	var ended := job
	job = null
	acts.job = null
	if acts.current == "job":
		acts.current = ""
	if ended != null:
		ended.score.detach(vehicle)
		ended.tidy()
	if career != null:
		career.held = {}
	nav.clear_route()
	docking = {}
	_leave_top()
	_next_ask = 14.0
	if not summary.is_empty():
		result = summary
		result_left = 16.0
		sound("cash" if summary.get("paid", false) else "chime", 0.7)
		if int(summary.get("level", 0)) > 0:
			say("Level %d! %s" % [int(summary["level"]), _news(int(summary["level"]))], 7.0)
		if career != null:
			career.save_soon()
	job_ended.emit(summary)
	changed.emit()


## What a new level opens.
static func _news(level: int) -> String:
	var out: Array[String] = []
	for l: String in Economy.LICENCES:
		if int(Economy.LICENCES[l]["level"]) == level:
			out.append("%s licence" % Economy.LICENCES[l]["name"])
	return "You can now get the %s." % String(" and the ".join(out)).to_lower() if not out.is_empty() else "Longer and better paid work is open to you."


func cancel() -> void:
	if job != null:
		job.call_off("Called off")


# --- Work that can be had ---

## Looks for work near here on a thread. The answer goes into board.
func look_for_work() -> void:
	if searching or vehicle == null:
		return
	searching = true
	_looked_at = where()
	var h := hours()
	_looked_salt = int(h / Market.HOURS)
	var m := Market.ask(link, career, h, sky())
	var p := _looked_at
	world.jobs.add(4000.0, func() -> Dictionary:
		var out := {}
		for trade: String in Economy.TRADES:
			out[trade] = m.find(trade, p.x, p.y, 5)
		return out, func(out: Dictionary) -> void:
			board = out
			searching = false
			changed.emit())


## For the map: work that can be had with this vehicle, and where it begins.
func offers() -> Array:
	return board.get(trade_of(), []) if job == null else []


func _keep_board() -> void:
	if job == null and (_looked_at == Vector2.INF or _looked_at.distance_to(where()) > 1800.0 or _looked_salt != int(hours() / Market.HOURS)):
		look_for_work()


## A request, now and then, that suits the vehicle and the place.
func _requests() -> void:
	if not asking.is_empty():
		asking_left -= dt
		if asking_left <= 0.0:
			decline(false)
		return
	if not taking or job != null or not _to_take_up.is_empty() or searching or not result.is_empty() or filling or absf(vehicle.speed) > 45.0:
		return
	_next_ask -= dt
	if _next_ask > 0.0 or not hail.is_empty():
		return
	var trade := trade_of()
	if career != null and not career.has_licence(Economy.licence_of(vehicle.spec_id)):
		return
	_ask_count += 1
	_next_ask = 4.0
	if trade == "taxi" and _ask_count % 3 != 0 and _hail_ahead():
		return
	var list: Array = board.get(trade, [])
	var fits: Array = list.filter(func(o: Dictionary) -> bool: return cannot(o) == "")
	if fits.is_empty():
		_next_ask = 20.0
		_looked_at = Vector2.INF
		return
	asking = fits[0] if trade != "taxi" else fits[_ask_count % mini(fits.size(), 3)]
	list.erase(asking)
	if list.size() < 2:
		_looked_at = Vector2.INF
	asking_left = ASK_TIME
	sound("request", 0.7)
	changed.emit()


## Something comes up on the way: a question with a yes and a no, both of them fair.
func ask_on_the_way(o: Dictionary) -> void:
	if asking.is_empty() and not filling:
		asking = o
		asking_left = ASK_TIME
		sound("request", 0.6)
		changed.emit()


func accept() -> void:
	var o := asking
	asking = {}
	if o.has("dare"):
		if job != null:
			job.dare_taken(o["dare"])
		changed.emit()
	elif not o.is_empty():
		start(o)


func decline(by_hand: bool = true) -> void:
	asking = {}
	_next_ask = 22.0 if by_hand else 30.0
	changed.emit()


# --- Somebody waving at the roadside ---

func _hail_ahead() -> bool:
	var c := nav.cursor
	if not nav.on_road or not c.valid() or not c.built_up() or c.to_junction() < 230.0 or on_auto():
		return false
	var ahead := c.copy()
	ahead.advance(minf(c.to_junction() - 40.0, 210.0))
	var p := ahead.point()
	var spot := {"x": p.x + world.origin_x, "z": p.z + world.origin_z, "name": "the roadside", "kind": "", "road": ahead.key, "along": ahead.along(), "side": 1, "id": Vector3i.ZERO}
	var m := Market.ask(link, career, hours(), sky())
	var n := _ask_count
	searching = true
	world.jobs.add(500.0, func() -> Dictionary:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([int(spot["x"]), int(spot["z"]), n])
		var kinds: Array[String] = m.kinds_for("taxi").filter(func(k: String) -> bool: return bool(Kinds.ALL[k].get("hail", false)))
		return m.trip(rng, Kinds.draw(rng, kinds, {}), float(spot["x"]), float(spot["z"]), 0.0, 0.0, spot), func(o: Dictionary) -> void:
			searching = false
			if not o.is_empty() and job == null and hail.is_empty() and asking.is_empty() and _to(spot) > 60.0:
				_put_hail(o, spot))
	return true


func _to(spot: Dictionary) -> float:
	return where().distance_to(Vector2(float(spot["x"]), float(spot["z"])))


func _put_hail(o: Dictionary, spot: Dictionary) -> void:
	var forward := nav.cursor.forward if nav.cursor.key == spot["road"] else true
	var k := link.kerb(spot, forward, float(vehicle.spec["width"]))
	if not k["ready"]:
		return
	o["hailed"] = true
	o["people"] = 1
	var edge: Vector3 = k["edge"]
	edge.y = world.ground_at(edge)
	var r := link.person(self, edge, (k["at"] as Vector3) - edge, int(o["seed"]))
	r.wave()
	hail = {"trip": o, "rider": r, "spot": spot, "at": edge, "near": INF}


func _hailing() -> void:
	if hail.is_empty():
		return
	var spot: Dictionary = hail["spot"]
	var d := _to(spot)
	if d < 150.0 and not hail.has("told"):
		hail["told"] = true
		say("Somebody is waving for a taxi ahead. Stop beside them to pick them up", 4.0)
		(hail["rider"] as Rider).wave()
	if d < 16.0 and absf(vehicle.speed) < 0.6:
		var trip: Dictionary = hail["trip"]
		# Where the car stands is near enough.
		start(trip)
		if job != null and job.step().get("do", "") == "stop":
			job.next()
		return
	hail["near"] = minf(float(hail["near"]), d)
	if d > float(hail["near"]) + 70.0 or d > 500.0:
		_drop_hail()


func _drop_hail() -> void:
	if not hail.is_empty():
		(hail["rider"] as Rider).dismiss()
		hail = {}


# --- Every tick ---

func _physics_process(delta: float) -> void:
	dt = delta
	if vehicle == null or not is_instance_valid(vehicle):
		return
	if not help.is_empty():
		help["t"] = float(help["t"]) - dt
		if float(help["t"]) <= 0.0:
			help = {}
	if not _chosen.is_empty():
		_chosen_wait += dt
		if nav.on_road and not nav.planning and _chosen_wait > 0.6:
			var o := _chosen
			_chosen = {}
			_chosen_wait = 0.0
			start(o)
	elif not _to_take_up.is_empty() and job == null and not moving:
		_chosen_wait += dt
		if _chosen_wait > 0.6 and (nav.on_road or _chosen_wait > 4.0):
			_take_up()
	elif _refit and job == null and not moving:
		_refit = false
		session.spawn_vehicle(vehicle.spec_id, vehicle.global_transform)
	_press()
	if vehicle.fuel_used:
		_fuel()
	if job != null:
		job.tick(dt)
	_requests()
	_hailing()
	if not result.is_empty():
		result_left -= dt
		if result_left <= 0.0:
			result = {}
	_second -= dt
	if _second <= 0.0:
		_second = 1.0
		_each_second()


func _each_second() -> void:
	_keep_board()
	_sweep()
	_fetch_ahead()
	var p := where()
	var gone := p.distance_to(_last) if _known else 0.0
	_last = p
	_known = true
	link.look_round(p.x, p.y)
	if career == null:
		return
	if gone < 120.0:
		career.drove(vehicle.spec_id, gone)
	_keep_well(gone)
	if career.tell_time(hours()):
		say("Day %d" % career.day, 4.0)
	_save_wait -= 1.0
	if _save_wait <= 0.0:
		_save_wait = 30.0
		_keep_fuel()
		_keep_job()
		var f := -vehicle.global_transform.basis.z
		career.at = {"x": p.x, "z": p.y, "fx": f.x, "fz": f.z}
		career._dirty = true
		career.save_soon()


## Service and breaks: a word at the right time, and never more than that.
func _keep_well(gone: float) -> void:
	var due := not lent and bool(Settings.v("career/wear")) and career.wear(vehicle.spec_id) >= 1.0
	if due and not _overdue and job == null:
		say("The %s is due for a service: see My vehicles on the career page" % vehicle.spec["model"], 6.0)
	_overdue = due if job == null else _overdue
	if not bool(Settings.v("career/breaks")):
		return
	if gone > 2.0:
		var before := _wheel_time
		_wheel_time += 1.0
		_break = 0.0
		if before < Economy.BREAK_AFTER and _wheel_time >= Economy.BREAK_AFTER:
			say("You have been at the wheel for a good while. A short break does you good: services, a café or a car park will do", 7.0)
	elif _wheel_time >= Economy.BREAK_AFTER and gone < 0.5:
		_break += 1.0
		if _break == 3.0:
			var p := where()
			var places: Object = link.places
			world.jobs.add(500.0, func() -> bool:
				return not (places.facilities_near(p.x, p.y, 85.0, ["services", "cafe", "parking", "fuel"]) as Array).is_empty(), func(good: bool) -> void:
					if not good:
						_break = -1.0e6) # not here
		elif _break >= Economy.BREAK_LONG:
			_break = 0.0
			_wheel_time = 0.0
			rested = true
			say("A coffee, a stretch, and on we go. The next job pays %d%% more" % roundi(Economy.RESTED * 100.0), 5.0)


# --- The one button ---

func _press() -> void:
	var held := Controls.use and Controls.enabled
	# A button still down from a menu that was just closed says nothing to the drive.
	var frame := Engine.get_physics_frames()
	if held and not _was_held and frame - _pressed_at > 1 and _pressed_at >= 0 or _pressed_at < 0:
		_held = 0.0
		_spent = true
		_was_held = held
		_pressed_at = frame
		return
	_pressed_at = frame
	if held:
		if not _was_held:
			_held = 0.0
			_spent = false
			# Filling up goes on for as long as it is held.
			if not at_pump.is_empty() and absf(vehicle.speed) < 0.5 and vehicle.fuel < 0.995 and job_wants() == "":
				_start_filling()
				_spent = true
		_held += dt
		if filling:
			_fill()
		elif not _spent and _held > HOLD:
			_spent = true
			use_long()
	elif _was_held:
		if filling:
			_stop_filling()
		elif not _spent:
			use()
	_was_held = held


## What a job does with the button at this moment, in words.
func job_wants() -> String:
	if job is BusJob:
		return (job as BusJob).use_label()
	return String(help.get("label", ""))


## What is said beside the button: [short press, long press], either may be empty.
func button_words() -> Array:
	if not asking.is_empty():
		return [asking.get("yes", "Take it"), asking.get("no", "No, thanks")]
	if job is BusJob and (job as BusJob).use_label() != "":
		return [(job as BusJob).use_label(), ""]
	if _dry():
		return ["Call for help" + (" (%s)" % Economy.money(Economy.HELP_PRICE) if career != null and not lent and career.money >= Economy.HELP_PRICE else ""), ""]
	if not help.is_empty():
		if help["id"] == "park":
			return ["Normal view" if _on_top() else "View from above", help["label"]]
		return [help["label"], ""]
	if stranded > 0.0:
		return ["", ""]
	if not at_pump.is_empty() and absf(vehicle.speed) < 0.5 and vehicle.fuel < 0.995:
		return ["", "Charge" if fuel.kind == "electric" else "Fill up"]
	return ["", ""]


## Out of fuel, and nobody on the way yet.
func _dry() -> bool:
	return vehicle.fuel_used and vehicle.fuel <= 0.0 and stranded <= 0.0


func use() -> void:
	if not asking.is_empty():
		accept()
	elif job is BusJob and (job as BusJob).use():
		pass
	elif _dry(): # before anything else: with an empty tank there is no getting into a bay
		call_help()
	elif not help.is_empty():
		match String(help["id"]):
			"park":
				_top()
			"hitch":
				hitch()
			"unhitch":
				unhitch()
			"again":
				if job is ParkingJob:
					(job as ParkingJob).again()
	elif not result.is_empty():
		result = {}
	elif vehicle.spec.has("low_range_ratio") and career == null:
		driver._on_action("low_range")
	elif career != null:
		Controls.action.emit("activities")


func use_long() -> void:
	if not asking.is_empty():
		decline()
	elif help.get("id", "") == "park" and job != null:
		job.park_for_me()


# --- The view from above, for parking ---

func _on_top() -> bool:
	return top_view != null and top_view.current


func _top() -> void:
	if _on_top():
		_leave_top()
		return
	if top_view == null:
		top_view = Camera3D.new()
		top_view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		top_view.fov = 50.0
		top_view.far = 6000.0
		add_child(top_view)
	_reach = 0.0
	_see_from_above()
	top_view.make_current()


func _leave_top() -> void:
	if _on_top() and session != null:
		session.rig.camera.make_current()


func _process(_d: float) -> void:
	if _on_top():
		if docking.is_empty():
			_leave_top()
		else:
			_see_from_above()


## Straight down on open ground. A bay has a wall behind it, and often a roof over that, so there the view is from
## high over the yard, looking back at the wall: left and right are as they are for the driver who looks behind.
func _see_from_above() -> void:
	if docking.is_empty():
		return
	var goal: Transform3D = docking["goal"]
	var a := vehicle.get_global_transform_interpolated().origin
	var mid := (a + goal.origin) * 0.5
	var fwd := ParkingJudge._flat(-goal.basis.z)
	var wide := a.distance_to(goal.origin)
	if job is ParkingJob and not bool(docking.get("wall", false)):
		top_view.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, fwd), mid + Vector3.UP * clampf(wide * 0.95 + 15.0, 20.0, 62.0))
		return
	var from := mid + Vector3.UP * 1.5
	var away := clampf(wide * 0.9 + 17.0, 22.0, 56.0)
	var way := (fwd * 0.62 + Vector3.UP * 0.78).normalized()
	_eye.from = from
	_eye.to = from + way * away
	var skip: Array[RID] = [vehicle.get_rid()]
	var t := trailer()
	if t is CollisionObject3D:
		skip.append((t as CollisionObject3D).get_rid())
	_eye.exclude = skip
	var hit := world.get_world_3d().direct_space_state.intersect_ray(_eye)
	if not hit.is_empty():
		away = maxf(from.distance_to(hit["position"]) - 1.0, 9.0)
	_reach = away if _reach <= 0.0 or away < _reach else lerpf(_reach, away, 0.05)
	var eye := from + way * _reach
	top_view.global_transform = Transform3D(Basis.looking_at(mid - eye, Vector3.UP), eye)


var _eye := PhysicsRayQueryParameters3D.new()
var _reach := 0.0


# --- Fuel ---

func _fuel() -> void:
	if vehicle.fuel > 0.0:
		fuel.burn(vehicle, dt)
		if _overdue:
			vehicle.fuel = maxf(vehicle.fuel - (_fuel_was - vehicle.fuel) * 0.08, 0.0) if _fuel_was > vehicle.fuel else vehicle.fuel
		_fuel_was = vehicle.fuel
		if vehicle.fuel <= 0.0:
			say("Out of %s. %s" % ["charge" if fuel.kind == "electric" else "fuel", "Call for help and somebody comes"], 6.0)
			driver.set_autodrive(false)
	if stranded > 0.0:
		stranded -= dt
		if stranded <= 0.0:
			_helped()
	_station_wait -= dt
	if _station_wait <= 0.0:
		_station_wait = 1.5
		_find_station()
	_at_pump()
	var words := 0
	if vehicle.fuel < VERY_LOW:
		words = 2
	elif vehicle.fuel < LOW:
		words = 1
	if words > _warned:
		_warned = words
		var near := ". %s: %s" % [station["name"], Activities.distance_text(_to(station))] if not station.is_empty() else ""
		say("%s for about %s%s" % ["Charge" if fuel.kind == "electric" else "Fuel", Activities.distance_text(fuel.reach(vehicle.fuel) * 1000.0), near], 6.0)
		sound("chime", 0.5)
	elif words == 0:
		_warned = 0


var _finding := false
var _priced: Variant = null # the station whose price was told last


func _find_station() -> void:
	if _finding or (not station.is_empty() and _to(station) < 400.0 and vehicle.speed < 1.0):
		return
	_finding = true
	var p := where()
	var places: Object = link.places
	world.jobs.add(4200.0, func() -> Array:
		var near: Array = places.facilities_near(p.x, p.y, 3000.0, ["fuel", "services"])
		if near.is_empty():
			near = places.facilities_near(p.x, p.y, 15000.0, ["fuel", "services"])
		return near.slice(0, 1), func(near: Array) -> void:
			_finding = false
			station = near[0] if not near.is_empty() else {})


## Whether the vehicle is on the ground of a filling station, or right beside it.
func _at_pump() -> void:
	at_pump = {}
	if station.is_empty():
		return
	var p := where()
	var yaw := float(station["yaw"])
	var rel := p - Vector2(float(station["x"]), float(station["z"]))
	var fwd := Vector2(sin(yaw), cos(yaw))
	if absf(rel.dot(fwd)) < float(station["d"]) * 0.5 + 7.0 and absf(rel.dot(Vector2(-fwd.y, fwd.x))) < float(station["w"]) * 0.5 + 5.0:
		at_pump = station
		if absf(vehicle.speed) < 6.0 and vehicle.fuel < 0.9 and career != null and career.first("hint_fuel"):
			say("Stop here and hold the button to fill up", 5.0)
		elif at_pump.get("id") != _priced and absf(vehicle.speed) < 6.0 and vehicle.fuel < 0.9 and career != null and not lent:
			_priced = at_pump["id"]
			var each := Economy.fuel_price(fuel.kind, at_pump)
			var usual := float(Economy.FUEL_PRICE[fuel.kind])
			say("%s: %.1f cr a %s%s" % [station["name"], each, "litre" if fuel.kind != "electric" else "kWh", ", cheaper than usual" if each < usual * 0.96 else (", dearer than usual" if each > usual * 1.04 else "")], 4.0)


func _start_filling() -> void:
	filling = true
	fill_cost = 0.0
	_loop("pump", 0.5)


func _fill() -> void:
	if absf(vehicle.speed) > 0.8:
		_stop_filling()
		return
	var more := minf(dt / float(FILL_TIME[fuel.kind]), 1.0 - vehicle.fuel)
	var price := more * fuel.tank * Economy.fuel_price(fuel.kind, at_pump)
	var pays := career != null and not lent
	if pays and fill_cost + price > career.money and vehicle.fuel >= Economy.CREDIT_FUEL:
		say("That is all your money for now", 3.0)
		_stop_filling()
		return
	vehicle.fuel += more
	fill_cost += price
	if vehicle.fuel >= 0.9999:
		vehicle.fuel = 1.0
		_stop_filling()


func _stop_filling() -> void:
	_loop("pump", 0.0)
	filling = false
	_warned = 0
	var cost := roundi(fill_cost)
	if cost > 0 and career != null:
		if lent:
			say("Full tank, on the firm" if vehicle.fuel > 0.99 else "Filled up, on the firm", 3.0)
		else:
			var short := cost - career.spend_what_there_is(cost, "fuel", "Charging" if fuel.kind == "electric" else "Fuel")
			if short > 0:
				career.on_credit(short)
			say("%s%s. %s" % [Economy.money(cost), ", %s of it to be paid later" % Economy.money(short) if short > 0 else "", "Full" if vehicle.fuel > 0.99 else "%d%% full" % roundi(vehicle.fuel * 100.0)], 3.0)
		career.count("fills")
	fill_cost = 0.0
	_keep_fuel()


func call_help() -> void:
	if stranded <= 0.0:
		stranded = 5.0
		say("Help is on the way", 4.0)


func _helped() -> void:
	vehicle.fuel = maxf(vehicle.fuel, 0.3)
	_warned = 0
	if career != null and not lent and career.money >= Economy.HELP_PRICE:
		career.spend(Economy.HELP_PRICE, "fuel", "Roadside help")
		say("A little to get you going again. %s" % Economy.money(Economy.HELP_PRICE), 5.0)
	elif career != null and not lent and career.owed < Economy.CREDIT_MOST:
		career.on_credit(Economy.HELP_PRICE)
		say("A little to get you going again. Pay later, from your next jobs", 5.0)
	else:
		say("A little to get you going again. This one is on the house", 5.0)


## For displays: {share, km, low (0, 1, 2), station: {name, x, z}}.
func fuel_info() -> Dictionary:
	if not vehicle.fuel_used:
		return {}
	return {"share": vehicle.fuel, "km": fuel.reach(vehicle.fuel), "low": 2 if vehicle.fuel < VERY_LOW else (1 if vehicle.fuel < LOW else 0), "station": station}


## The way to the nearest place to fill up, when no job has a way of its own.
func go_to_station() -> void:
	if not station.is_empty():
		link.go(WorldLink.spot(station))


# --- Vehicles in the career ---

## The next of one's own vehicles, for the key that changes vehicles. "" if there is no other, or a job is on.
func next_vehicle() -> String:
	if career == null or job != null:
		return ""
	var mine := VehicleSpecs.ORDER.filter(func(id: String) -> bool: return career.owns(id))
	var i := mine.find(vehicle.spec_id)
	return "" if mine.is_empty() or (mine.size() == 1 and i == 0) else String(mine[(i + 1) % mine.size()])
