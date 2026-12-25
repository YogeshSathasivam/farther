class_name Activities
extends Node
## Things to do on a drive beyond driving: deliveries, time trials, drift
## scoring and drift zones, trails, discovering places, and the trip record.

signal message(text: String, seconds: float)
signal chime

const PROFILE := "user://profile.cfg"
const CARGO := ["garden furniture", "a crate of apples", "bicycle parts", "bags of flour", "a piano", "printer paper", "paint", "a market stall", "machine parts", "seed potatoes", "books for the library", "a wardrobe", "roof tiles", "sacks of coffee", "a prize pumpkin"]

var world: World
var vehicle: Vehicle
var driver: PlayerDriver
var jump: Callable # takes the player to a place with the jump hidden (DriveSession.take)
var nav: Navigator
var album: Album

# The trip so far.
var trip_distance := 0.0
var trip_time := 0.0
var trip_moving := 0.0
var trip_top := 0.0
var trip_knocks := 0
var trip_places := 0

# What is going on now: "", "delivery", "trial".
var current := ""
var delivery: Dictionary = {}
var trial: Dictionary = {}
var drift_score := 0.0 # the slide in progress
var drift_show := 0.0 # seconds to keep showing a finished slide
var drift_last := 0.0
var lap: Dictionary = {} # the race circuit the player is on: {name, key, time (-1 before the line), last, best, count, share}
var zone: Dictionary = {} # the drift zone the player is in: {key, total, best}

var _profile := ConfigFile.new()
var _dirty := false
var _save_timer := 30.0
var _second := 0.0
var _drift_grace := 0.0
var _zones: Dictionary = {} # road key -> [i0, i1] or []
var _trail_key := Vector3i(0, 0, -1)
var _trail_lo := 0.0
var _trail_hi := 0.0
var _seed := 0


func _ready() -> void:
	if not Settings.sandbox:
		_profile.load(PROFILE)
	_seed = int(world.gen.get_seed())
	nav.arrived.connect(_on_arrived)
	album = Album.new()
	album.name = "Album"
	album.world = world
	album.acts = self
	add_child(album)


func attach(v: Vehicle) -> void:
	vehicle = v
	v.impact.connect(_on_impact)


func _exit_tree() -> void:
	save()


func save() -> void:
	if _dirty and not Settings.sandbox:
		_profile.save(PROFILE)
		_dirty = false


func total(key: String) -> float:
	return float(_profile.get_value("totals", key, 0.0))


func _add(key: String, amount: float) -> void:
	_profile.set_value("totals", key, total(key) + amount)
	_dirty = true


func _best(section: String, key: String, value: float, lower_is_better: bool) -> bool:
	var old := float(_profile.get_value(section, key, -1.0))
	if old < 0.0 or (value < old if lower_is_better else value > old):
		_profile.set_value(section, key, value)
		_dirty = true
		return true
	return false


func discovered_count() -> int:
	return _profile.get_section_keys("places").size() if _profile.has_section("places") else 0


func discovered(cell: Vector2i) -> bool:
	return _profile.has_section_key("places", "%d:%d:%d" % [_seed, cell.x, cell.y])


## Whether an airfield, quarry or circuit has been visited. key is the road it stands on.
func discovered_site(key: Vector3i) -> bool:
	return _profile.has_section_key("places", "%d:%d:%d:%d" % [_seed, key.x, key.y, key.z])


func world_seed() -> int:
	return _seed


func album_ids() -> PackedStringArray:
	return _profile.get_section_keys("album") if _profile.has_section("album") else PackedStringArray()


func album_page(id: String) -> Dictionary:
	return (_profile.get_value("album", id, {}) as Dictionary).duplicate()


## Keeps a page; a new one also counts among the places discovered.
func album_write(id: String, page: Dictionary, fresh: bool = false) -> void:
	_profile.set_value("album", id, page)
	if fresh:
		_profile.set_value("places", "album:" + id, page["name"])
	_dirty = true


func found_place(title: String) -> void:
	trip_places += 1
	_say("Discovered %s" % title, 5.0, true)


func _say(text: String, seconds: float = 4.0, with_chime: bool = false) -> void:
	message.emit(text, seconds)
	if with_chime:
		chime.emit()


static func clock(seconds: float) -> String:
	return "%d:%04.1f" % [int(seconds) / 60, fmod(seconds, 60.0)]


static func distance_text(metres: float) -> String:
	if Settings.v("drive/units") == "mph":
		var miles := metres / 1609.344
		return "%.1f mi" % miles if miles >= 0.2 else "%d yd" % (int(metres * 1.0936 / 10.0) * 10)
	return "%.1f km" % (metres / 1000.0) if metres >= 950.0 else "%d m" % (int(metres / 10.0) * 10)


static func speed_text(mps: float) -> String:
	if Settings.v("drive/units") == "mph":
		return "%d mph" % int(round(mps * 2.23694))
	return "%d km/h" % int(round(mps * 3.6))


# --- Every tick ---

func _physics_process(dt: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	var speed := vehicle.linear_velocity.length()
	trip_time += dt
	trip_distance += speed * dt
	if speed > 0.5:
		trip_moving += dt
	trip_top = maxf(trip_top, speed)
	_drift(dt, speed)
	if not lap.is_empty():
		_lap_tick(dt)
	if current == "trial":
		_trial_tick(dt)
	elif current == "delivery":
		_delivery_tick(dt)
	_second -= dt
	if _second <= 0.0:
		_second = 0.5
		_discover()
		_discover_sites()
		_find_circuit()
		_trail()
		_zone()
	_save_timer -= dt
	if _save_timer <= 0.0:
		_save_timer = 30.0
		_bank_trip()
		save()


var _banked_distance := 0.0
var _banked_time := 0.0


## Moves what has been driven since the last call into the lifetime record.
func _bank_trip() -> void:
	var d := trip_distance - _banked_distance
	var t := trip_time - _banked_time
	if d < 1.0 and t < 1.0:
		return
	_banked_distance = trip_distance
	_banked_time = trip_time
	_add("distance", d)
	_add("time", t)
	if vehicle != null:
		_add("distance_" + vehicle.spec_id, d)
	_best("totals", "top_speed", trip_top, false)


func finish() -> void:
	_bank_trip()
	save()


func _on_impact(strength: float) -> void:
	if strength > 2.0:
		trip_knocks += 1
		if current == "delivery":
			delivery["knocks"] = float(delivery["knocks"]) + strength
		if drift_score > 0.0 and strength > 3.0:
			drift_score = 0.0
			_drift_grace = 0.0
			_say("Slide lost")


# --- Discoveries ---

func _discover() -> void:
	var pos := vehicle.global_position
	for id: Vector3i in world.roads.nodes:
		var n: Dictionary = world.roads.nodes[id]
		if id.z != 0 or not Navigator.is_place(int(n["type"])):
			continue
		var cell := Vector2i(id.x, id.y)
		var d := Vector2(float(n["x"]) - world.origin_x - pos.x, float(n["z"]) - world.origin_z - pos.z).length()
		if d < 130.0 and not discovered(cell):
			var place := PlaceNames.name_for(_seed, cell)
			_profile.set_value("places", "%d:%d:%d" % [_seed, cell.x, cell.y], place)
			_dirty = true
			trip_places += 1
			_say("Discovered %s" % PlaceNames.full(_seed, cell, int(n["type"])), 5.0, true)


# (Landmarks count once the car is through the gate.)
func _discover_sites() -> void:
	var wx := vehicle.global_position.x + world.origin_x
	var wz := vehicle.global_position.z + world.origin_z
	album.look(wx, wz)
	if world.landmarks == null:
		return
	for s: Dictionary in world.landmarks.near(wx, wz):
		if float(s["dist"]) > 450.0:
			break
		var inside := world.gen.surface_at(wx, wz)[11] < 0.0
		if inside and not discovered_site(s["key"]):
			var place := PlaceNames.landmark(_seed, s["key"], int(s["kind"]))
			var k: Vector3i = s["key"]
			_profile.set_value("places", "%d:%d:%d:%d" % [_seed, k.x, k.y, k.z], place)
			_dirty = true
			trip_places += 1
			_say("Discovered %s" % place, 5.0, true)
		break


# --- Laps of a race circuit ---

func _find_circuit() -> void:
	if world.landmarks == null:
		return
	var wx := vehicle.global_position.x + world.origin_x
	var wz := vehicle.global_position.z + world.origin_z
	var site: Dictionary = world.landmarks.inside(wx, wz)
	var auto: Autodrive = driver.autodrive if driver != null else null
	if auto != null:
		auto.way_out = Landmarks.way_out(site) if not site.is_empty() and int(site["kind"]) != Landmarks.CIRCUIT else PackedVector2Array()
	if not site.is_empty() and int(site["kind"]) == Landmarks.CIRCUIT:
		if lap.get("key") == site["key"] and lap.get("vehicle") == vehicle.spec_id:
			if auto != null and auto.circuit.is_empty():
				auto.circuit = lap["pts"]
			return
		var from := Landmarks.start_of(site)
		var pts := Landmarks.line_of(site)
		if auto != null:
			auto.circuit = pts
		var way := Vector2(from[2].x, from[2].z)
		var k: Vector3i = site["key"]
		var record := "%d:%d:%d:%d:%s" % [_seed, k.x, k.y, k.z, vehicle.spec_id]
		# The line itself is painted a few metres beyond where a drive starts.
		lap = {"key": k, "name": PlaceNames.landmark(_seed, k, Landmarks.CIRCUIT), "record": record, "vehicle": vehicle.spec_id, "pts": pts, "at": Vector2(from[0], from[1]) + way * 15.0, "way": way,
			"time": -1.0, "last": 0.0, "best": maxf(float(_profile.get_value("laps", record, 0.0)), 0.0), "count": 0, "share": 0.0, "i": -1, "gone": 0, "side": 0.0}
		return
	if auto != null and not lap.is_empty():
		auto.circuit = PackedVector2Array()
	lap = {}


func _lap_tick(dt: float) -> void:
	var p := Vector2(vehicle.global_position.x + world.origin_x, vehicle.global_position.z + world.origin_z)
	var pts: PackedVector2Array = lap["pts"]
	var n := pts.size()
	# How far round: the nearest point of the track, looked for close to the last one.
	var old: int = lap["i"]
	var best := INF
	var now := maxi(old, 0)
	for k in (range(-12, 13) if old >= 0 else range(n)):
		var j := posmod(old + k, n) if old >= 0 else int(k)
		var d := pts[j].distance_squared_to(p)
		if d < best:
			best = d
			now = j
	if old >= 0:
		lap["gone"] = int(lap["gone"]) + wrapi(now - old, -n / 2, n / 2)
	lap["i"] = now if best < 60.0 * 60.0 else -1
	if best > 40.0 * 40.0:
		lap["time"] = -1.0 # wandered right off, or cut across the middle: no time
		lap["gone"] = 0
	var way: Vector2 = lap["way"]
	var rel: Vector2 = p - (lap["at"] as Vector2)
	var side := rel.dot(way)
	var before: float = lap["side"]
	lap["side"] = side
	if float(lap["time"]) >= 0.0:
		lap["time"] = float(lap["time"]) + dt
	lap["share"] = clampf(float(lap["gone"]) / n, 0.0, 1.0)
	if not (before < 0.0 and side >= 0.0 and before > -8.0 and absf(rel.dot(Vector2(-way.y, way.x))) < 12.0):
		return
	var over := dt * side / maxf(side - before, 0.0001) # crossed part of the way through this step
	if float(lap["time"]) > 10.0 and int(lap["gone"]) > n * 0.93:
		var t := float(lap["time"]) - over
		lap["last"] = t
		lap["count"] = int(lap["count"]) + 1
		var had := float(lap["best"])
		if _best("laps", lap["record"], t, true):
			lap["best"] = t
			_say("Lap %s   %s" % [clock(t), "New best, %.1f s quicker" % (had - t) if had > 0.0 else "First time round here"], 5.0, true)
		else:
			_say("Lap %s   %.1f s off your best" % [clock(t), t - had], 5.0)
	lap["time"] = over
	lap["gone"] = 0


# --- Trails: gravel roads driven from one end to the other ---

func _trail() -> void:
	if not nav.on_road:
		return
	var key := nav.cursor.key
	var at := nav.cursor.along()
	if key != _trail_key:
		if _trail_key.z >= 0 and world.roads.roads.has(_trail_key):
			var r: Dictionary = world.roads.roads[_trail_key]
			var length: float = (r["cum"] as PackedFloat32Array)[-1] if r.has("cum") else 0.0
			if int(r["data"]["cls"]) == 2 and length > 300.0 and (_trail_hi - _trail_lo) > length * 0.9:
				var id := "%d:%d:%d:%d" % [_seed, _trail_key.x, _trail_key.y, _trail_key.z]
				if not _profile.has_section_key("trails", id):
					_profile.set_value("trails", id, length)
					_add("trails", 1.0)
					_say("Trail driven end to end: %s. That makes %d." % [distance_text(length), int(total("trails"))], 5.0, true)
		_trail_key = key
		_trail_lo = at
		_trail_hi = at
	_trail_lo = minf(_trail_lo, at)
	_trail_hi = maxf(_trail_hi, at)


# --- Drifting ---

func _drift(dt: float, speed: float) -> void:
	drift_show = maxf(0.0, drift_show - dt)
	var local := vehicle.global_transform.basis.inverse() * vehicle.linear_velocity
	var angle := atan2(absf(local.x), maxf(-local.z, 0.01))
	var sliding := speed > 11.0 and angle > 0.2 and angle < 1.5 and -local.z > 5.0 and vehicle.wheels_on_ground() >= 3
	if sliding:
		drift_score += angle * speed * dt * 12.0
		_drift_grace = 1.3
	elif drift_score > 0.0:
		_drift_grace -= dt
		if _drift_grace <= 0.0:
			var score := drift_score
			drift_score = 0.0
			if score >= 120.0:
				drift_last = score
				drift_show = 3.5
				if not zone.is_empty():
					zone["total"] = float(zone["total"]) + score
				if _best("totals", "best_slide", score, false) and score > 400.0:
					_say("Best slide yet: %d" % int(score), 4.0, true)


## The twistiest stretch of a road, if it is twisty enough to be a drift zone.
func zone_of(key: Vector3i) -> Array:
	if _zones.has(key):
		return _zones[key]
	var out: Array = []
	if world.roads.roads.has(key):
		var d: Dictionary = world.roads.roads[key]["data"]
		var pts: PackedFloat64Array = d["points"]
		var n := pts.size() / 2
		if int(d["cls"]) <= 1 and n > 160:
			var turn := PackedFloat32Array()
			turn.resize(n)
			for i in range(1, n - 1):
				var a := Vector2(pts[i * 2] - pts[i * 2 - 2], pts[i * 2 + 1] - pts[i * 2 - 1])
				var b := Vector2(pts[i * 2 + 2] - pts[i * 2], pts[i * 2 + 3] - pts[i * 2 + 1])
				turn[i] = absf(a.angle_to(b))
			var window := 110
			var sum := 0.0
			for i in range(30, 30 + window):
				sum += turn[i]
			var best := sum
			var best_i := 30
			for i in range(31, n - window - 30):
				sum += turn[i + window - 1] - turn[i - 1]
				if sum > best:
					best = sum
					best_i = i
			if best > 4.2:
				out = [best_i, best_i + window]
		_zones[key] = out
	return out


func _zone() -> void:
	var inside := false
	var key := nav.cursor.key
	if nav.on_road:
		var z := zone_of(key)
		inside = not z.is_empty() and nav.cursor.idx >= float(z[0]) and nav.cursor.idx <= float(z[1])
	if inside and zone.is_empty():
		var id := "%d:%d:%d:%d" % [_seed, key.x, key.y, key.z]
		zone = {"key": key, "id": id, "total": 0.0, "best": float(_profile.get_value("drift", id, 0.0))}
		_say("Drift zone" + (". Best here: %d" % int(zone["best"]) if float(zone["best"]) > 0.0 else ". Slide through the bends to score."), 4.0)
	elif not inside and not zone.is_empty() and drift_score <= 0.0:
		var total_score := float(zone["total"])
		if total_score > 0.0:
			var record := _best("drift", String(zone["id"]), total_score, false)
			_say("Drift zone: %d%s" % [int(total_score), "  New best" if record else "  Best %d" % int(zone["best"])], 5.0, record)
		zone = {}


# --- Deliveries ---

## Starts a delivery to a settlement some way off. places is what Navigator.find_places gave.
func start_delivery(places: Array) -> bool:
	if current != "" or not nav.on_road:
		return false
	var options: Array = []
	for p: Dictionary in places:
		if float(p["dist"]) > 3500.0 and float(p["dist"]) < 22000.0:
			options.append(p)
	if options.is_empty():
		_say("Nowhere near enough needs anything delivered just now")
		return false
	options = options.slice(0, 6)
	options.shuffle()
	delivery = {"cargo": CARGO[randi() % CARGO.size()], "options": options, "time": 0.0, "knocks": 0.0, "start_distance": trip_distance, "state": "planning"}
	current = "delivery"
	_next_delivery_option()
	return true


## Tries the next place that might want the load; some cannot be reached by road from here.
func _next_delivery_option() -> void:
	var options: Array = delivery["options"]
	if options.is_empty():
		_say("Delivery called off: nowhere that wants it can be reached by road")
		current = ""
		delivery = {}
		return
	var pick: Dictionary = options.pop_front()
	delivery["to"] = pick["cell"]
	delivery["name"] = pick["name"]
	delivery["type"] = pick["type"]
	delivery["state"] = "planning"
	nav.failed = ""
	nav.go_to(pick["cell"], pick["name"], pick["type"])


func _delivery_tick(dt: float) -> void:
	delivery["time"] = float(delivery["time"]) + dt
	if delivery["state"] == "arrived" and vehicle.linear_velocity.length() < 1.5:
		var driven := trip_distance - float(delivery["start_distance"])
		var care := clampf(1.0 - float(delivery["knocks"]) / 40.0, 0.0, 1.0)
		var words := "not a scratch" if care > 0.97 else ("a few knocks" if care > 0.6 else "rather shaken")
		_add("deliveries", 1.0)
		_add("delivery_distance", driven)
		_say("Delivered %s to %s: %s in %s, %s. Deliveries made: %d" % [delivery["cargo"], delivery["name"], distance_text(driven), clock(float(delivery["time"])), words, int(total("deliveries"))], 7.0, true)
		current = ""
		delivery = {}
	elif delivery["state"] == "planning" and not nav.planning:
		if nav.has_route:
			delivery["state"] = "driving"
			delivery["time"] = 0.0
			_say("Delivery: take %s to %s, %s by road" % [delivery["cargo"], PlaceNames.full(_seed, delivery["to"], int(delivery["type"])), distance_text(nav.route_length())], 6.0, true)
		else:
			_next_delivery_option()


func _on_arrived(place: String) -> void:
	if current == "delivery" and place == String(delivery.get("name", "")):
		delivery["state"] = "arrived"
		_say("You are here. Stop to unload.", 5.0)
	else:
		_say("You have arrived at %s" % place, 5.0, true)
		if driver != null and driver.autodrive_on:
			driver.set_autodrive(false, "you have arrived at %s" % place)


func cancel() -> void:
	if current == "delivery":
		nav.clear_route()
		_say("Delivery called off")
	elif current == "trial":
		driver.active = true
		_say("Time trial stopped")
	current = ""
	delivery = {}
	trial = {}


# --- Time trials: one road, junction to junction, from a standing start ---

func start_trial() -> bool:
	if current != "" or not nav.on_road:
		return false
	var c := nav.cursor.copy()
	if c.length() < 600.0:
		_say("This road is too short to time")
		return false
	c.idx = 5.0 if c.forward else float(c.count()) - 6.0
	var p := c.point()
	var at := Vector3(p.x + world.origin_x, 0.0, p.z + world.origin_z)
	if jump.is_valid():
		jump.call(world.find_spot.bind("teleport", Transform3D(Basis.IDENTITY, at), c.tangent(), 40.0))
	else:
		vehicle.place(world.teleport(at.x, at.z, c.tangent(), 40.0))
	driver.set_autodrive(false)
	var id := "%d:%d:%d:%d:%d:%s" % [_seed, c.key.x, c.key.y, c.key.z, int(c.forward), vehicle.spec_id]
	trial = {"key": c.key, "forward": c.forward, "id": id, "countdown": 3.5, "time": 0.0, "length": c.length(), "best": float(_profile.get_value("trials", id, -1.0)), "left": c.length(), "off": 0.0}
	current = "trial"
	driver.active = false
	_say("Time trial: %s to the next junction" % distance_text(c.length()), 3.0)
	return true


func _trial_tick(dt: float) -> void:
	if float(trial["countdown"]) > 0.0:
		var before := float(trial["countdown"])
		trial["countdown"] = before - dt
		vehicle.in_brake = 1.0
		vehicle.in_throttle = 0.0
		if before > 0.5 and float(trial["countdown"]) <= 0.5:
			driver.active = true
			chime.emit()
		return
	trial["time"] = float(trial["time"]) + dt
	if not nav.on_road or nav.cursor.key != trial["key"]:
		trial["off"] = float(trial["off"]) + dt
		# Leaving by the far end is the finish; anywhere else is giving up.
		if float(trial["left"]) < 40.0:
			_finish_trial()
		elif float(trial["off"]) > 6.0:
			_say("Time trial stopped: you left the road")
			current = ""
			trial = {}
		return
	trial["off"] = 0.0
	var c := nav.cursor
	trial["left"] = (c.length() - c.along()) if bool(trial["forward"]) else c.along()
	if float(trial["left"]) < 16.0:
		_finish_trial()


func _finish_trial() -> void:
	var t := float(trial["time"])
	var old := float(trial["best"])
	var record := _best("trials", String(trial["id"]), t, true)
	_add("trials", 1.0)
	var text := "Finished in %s" % clock(t)
	if old > 0.0:
		text += ("  New best, by %.1f s" % (old - t)) if record else ("  Best %s" % clock(old))
	else:
		text += "  First time on this road"
	_say(text, 7.0, true)
	current = ""
	trial = {}


# --- For the display ---

## Lines describing what is going on, for the corner of the screen.
func status_lines() -> PackedStringArray:
	var out: PackedStringArray = []
	if current == "delivery":
		out.append("Delivery: %s to %s" % [delivery["cargo"], delivery.get("name", "")])
		out.append(clock(float(delivery["time"])) if delivery["state"] != "planning" else "Finding the way…")
	elif current == "trial":
		if float(trial["countdown"]) > 0.5:
			out.append("Ready: %d" % int(ceil(float(trial["countdown"]) - 0.5)))
		else:
			out.append("Time trial  %s" % clock(float(trial["time"])))
			var line := "%s to go" % distance_text(float(trial["left"]))
			if float(trial["best"]) > 0.0:
				line += "   Best %s" % clock(float(trial["best"]))
			out.append(line)
	if not lap.is_empty() and float(lap["time"]) >= 0.0:
		out.append("Lap  %s" % clock(float(lap["time"])))
	if drift_score > 60.0:
		out.append("Slide  %d" % int(drift_score))
	elif drift_show > 0.0:
		out.append("Slide  %d" % int(drift_last))
	if not zone.is_empty():
		out.append("Drift zone  %d" % int(float(zone["total"]) + drift_score))
	return out


func trip_lines() -> PackedStringArray:
	var out: PackedStringArray = []
	var avg := trip_distance / maxf(trip_moving, 1.0)
	out.append("This drive: %s in %s" % [distance_text(trip_distance), clock(trip_time)])
	out.append("Top speed %s, average %s while moving" % [speed_text(trip_top), speed_text(avg)])
	out.append("Places discovered on this drive: %d   Knocks: %d" % [trip_places, trip_knocks])
	var all_d := total("distance") + (trip_distance - _banked_distance)
	var all_t := total("time") + (trip_time - _banked_time)
	out.append("All drives: %s in %d h %02d min" % [distance_text(all_d), int(all_t) / 3600, (int(all_t) / 60) % 60])
	out.append("Fastest ever: %s" % speed_text(maxf(total("top_speed"), trip_top)))
	out.append("Places discovered: %d   Deliveries: %d   Trails: %d   Time trials: %d" % [discovered_count(), int(total("deliveries")), int(total("trails")), int(total("trials"))])
	out.append("Best slide: %d" % int(total("best_slide")))
	return out
