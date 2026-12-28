class_name Traffic
extends Node3D
## The other vehicles on the road: where they appear, how they follow each
## other, give way and obey the lights, and what they do about the player.

const PRESETS := {
	"empty": {"traffic/density": 0.0, "traffic/speed": 1.0, "traffic/aggression": 0.3, "traffic/law_abiding": 0.9, "traffic/trucks": 0.15, "traffic/parked": 0.25, "traffic/breakdowns": 0.0, "traffic/roadworks": 0.0},
	"relaxed": {"traffic/density": 0.25, "traffic/speed": 0.9, "traffic/aggression": 0.1, "traffic/law_abiding": 0.98, "traffic/trucks": 0.1, "traffic/parked": 0.4, "traffic/breakdowns": 0.03, "traffic/roadworks": 0.05},
	"realistic": {"traffic/density": 0.5, "traffic/speed": 1.0, "traffic/aggression": 0.3, "traffic/law_abiding": 0.85, "traffic/trucks": 0.15, "traffic/parked": 0.5, "traffic/breakdowns": 0.1, "traffic/roadworks": 0.1},
	"rush_hour": {"traffic/density": 0.9, "traffic/speed": 0.9, "traffic/aggression": 0.45, "traffic/law_abiding": 0.8, "traffic/trucks": 0.12, "traffic/parked": 0.8, "traffic/breakdowns": 0.15, "traffic/roadworks": 0.15},
	"chaos": {"traffic/density": 0.8, "traffic/speed": 1.25, "traffic/aggression": 1.0, "traffic/law_abiding": 0.25, "traffic/trucks": 0.2, "traffic/parked": 0.6, "traffic/breakdowns": 0.4, "traffic/roadworks": 0.3},
}
const MAX_CARS := 40
const SIGHT := 330.0 # from here on a car is a few pixels wide, and may come and go
const MIN_GREEN := 5.0
const MAX_GREEN := 18.0
const AMBER := 2.5
const ALL_RED := 1.5
const SIGNALS := 2 # the kind of junction that has traffic lights
const SIG_GREEN := 0
const SIG_AMBER := 1
const SIG_RED := 2
const COLOURS := [Color(0.82, 0.83, 0.84), Color(0.55, 0.57, 0.6), Color(0.2, 0.21, 0.23), Color(0.03, 0.03, 0.035), Color(0.07, 0.16, 0.36), Color(0.5, 0.05, 0.05), Color(0.1, 0.2, 0.14), Color(0.55, 0.5, 0.4), Color(0.75, 0.55, 0.06), Color(0.3, 0.4, 0.5)]
const TRUCK_COLOURS := [Color(0.85, 0.85, 0.83), Color(0.8, 0.6, 0.08), Color(0.1, 0.25, 0.5), Color(0.5, 0.08, 0.06)]

var world: World
var player: Vehicle
var driver: PlayerDriver
var cars: Array[TrafficCar] = []
var junctions := {} # node_id -> who is crossing
var _between := {} # metres between two ways through a junction, see _ways_apart
const LONG := 5.9 # metres from which on a vehicle needs more than its lane in a turn
const STANDS_BACK: Array[String] = ["way out", "others first", "behind", "no room"] # these would not go if they were let through
const SMALL := {"base": 2.75, "rear": 1.4, "front": 3.75, "back": 1.0, "width": 1.9, "run": 8.0, "bend": 0.2} # any car, for finding ways
var plans: TurnPlans # the ways through junctions that traffic takes
var _questions := {}
var signals := {} # node_id -> lights at that junction
var _asked := {} # [junction, road] that somebody on foot waits to cross
var clock := 0.0
var stats := {"spawned": 0, "removed_far": 0, "removed_stuck": 0, "wrecks": 0, "longest_stop": 0.0, "passed_junctions": 0}
var _rng := RandomNumberGenerator.new()
var _manage_timer := 0.5
var _signal_timer := 0.0
var _scan_index := 0
var _player_cursor := RoadCursor.new()
var _player_length := 4.4
## The player's vehicle and the trailer behind it, and how far that reaches past the vehicle's own tail.
var _player_bodies: Array[WheeledBody] = []
var _player_tail := 0.0
var _player_half_w := 0.95
var wrecks: Array[TrafficCar] = []
var _last_flash := -10.0
var _react_wait := 0.0
var _dark := false
var _lamp_materials := {}
var _debug_near := false
var chatty := false
var _player_pass: Object
var _player_squeeze: Object # who it goes past by a hand's breadth, both having stood for a while
var _player_wait := 0.0
var _player_pass_time := 0.0
var _player_blocking := false # the player has stopped in the road for no reason traffic can see
var _player_still := 0.0
var hooter: TrafficCar # who sounds the horn at the player
var hoot_left := 0.0 # for how many more seconds
var _hoot_wait := 0.0
const WORKS_LINE := 42.0 # the closed side waits this far before the works truck, ahead of the cones
const WORKS_FAR := 40.0 # the open side waits this far beyond it
var _works := {} # road key -> roadworks site, or null where a road has none
var _cone_mesh: Mesh
var _board_mesh: Mesh


func _ready() -> void:
	_rng.seed = 90210
	_player_cursor.roads = world.roads
	if Args.has("traffic") and PRESETS.has(Args.text("traffic", "")):
		apply_preset(Args.text("traffic", "realistic"))
	_debug_near = Args.has("traffic-near")
	chatty = Args.has("verbose")
	RoadCursor.side = -1.0 if String(Settings.v("traffic/side")) == "left" else 1.0
	Places.side = RoadCursor.side
	Settings.changed.connect(_on_setting)
	Controls.action.connect(_on_action)
	world.shifted.append(_on_shift)
	for id: String in ["off", "red", "amber", "green"]:
		var m := StandardMaterial3D.new()
		m.albedo_color = {"off": Color(0.02, 0.02, 0.02), "red": Color(0.9, 0.05, 0.03), "amber": Color(0.95, 0.55, 0.05), "green": Color(0.05, 0.85, 0.3)}[id]
		m.roughness = 0.3
		if id != "off":
			m.emission_enabled = true
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 4.0
		_lamp_materials[id] = m


func set_player(v: Vehicle, d: PlayerDriver) -> void:
	player = v
	driver = d
	if v != null:
		_player_length = float(v.spec["length"])
		_player_half_w = float(v.spec["width"]) * 0.5
		if not v.body_entered.is_connected(_on_player_touch):
			v.body_entered.connect(_on_player_touch)
			v.trailer_changed.connect(_measure_player)
	_measure_player()
	if d != null and d.autodrive != null:
		d.autodrive.obstacle_ahead = obstacle_for
		d.autodrive.in_the_way = in_the_way


func _measure_player() -> void:
	_player_bodies.clear()
	_player_tail = 0.0
	if player == null or not is_instance_valid(player):
		return
	_player_bodies.append(player)
	var t := player.trailer
	if t != null:
		_player_bodies.append(t)
		_player_tail = maxf((player.spec["hitch"] as Vector3).z - (t.spec["pin"] as Vector3).z + (float(t.spec["length"]) - _player_length) * 0.5, 0.0)


## Sets every traffic option to a named preset.
static func apply_preset(preset: String) -> void:
	if not PRESETS.has(preset):
		return
	for key: String in PRESETS[preset]:
		Settings.put(key, PRESETS[preset][key])
	Settings.put("traffic/preset", preset)


func _on_setting(key: String) -> void:
	if key == "traffic/side":
		RoadCursor.side = -1.0 if String(Settings.v("traffic/side")) == "left" else 1.0
		Places.side = RoadCursor.side
		clear()
	elif key == "traffic/collisions":
		var solid: bool = Settings.v("traffic/collisions")
		for c in cars:
			c.collision_layer = 2 if solid else 0


func _on_action(action_name: String) -> void:
	if action_name == "lights":
		# Two flicks of the lights in a second is a flash at the car in front.
		if clock - _last_flash < 1.0:
			_ask_to_move_over()
		_last_flash = clock


func _on_shift(delta: Vector3) -> void:
	for c in cars:
		if c.state == TrafficCar.State.WRECKED:
			c.global_position += delta
		elif c.state == TrafficCar.State.PARKED:
			c.global_position = c.world_pos - Vector3(world.origin_x, 0.0, world.origin_z)
		elif not c.conn.is_empty():
			for k: String in ["p0", "p1", "p2"]:
				c.conn[k] = (c.conn[k] as Vector3) + delta
		if c.state == TrafficCar.State.RECOVERING:
			c._from.origin += delta
		c.reset_physics_interpolation()
	for node_id: Vector3i in signals:
		var node: Node3D = signals[node_id]["node"]
		node.position += delta
	for key: Vector3i in _works:
		if _works[key] != null and _works[key]["node"] != null:
			(_works[key]["node"] as Node3D).position += delta


func clear() -> void:
	for key: Vector3i in _works.keys():
		_drop_works(key)
	_works.clear()
	for c in cars.duplicate():
		if c.temporary:
			cars.erase(c)
			wrecks.erase(c)
			c.queue_free()
	junctions.clear()
	_between.clear()


func remove(car: TrafficCar) -> void:
	release(car)
	wrecks.erase(car)
	cars.erase(car)
	car.queue_free()


## A car left standing at a place in the world. stance: how it stands, as the town worked it out (a Basis), or only
## the way it faces (a Vector3), and then it leans with the ground below it.
func add_parked(world_position: Vector3, stance: Variant, pick: float) -> TrafficCar:
	var id := "hatchback"
	if pick > 0.95:
		id = "supercar"
	elif pick > 0.85:
		id = "coupe"
	elif pick > 0.62:
		id = "pickup"
	elif pick > 0.36:
		id = "sedan_ev"
	var car := TrafficCar.new()
	car.setup(self, id, COLOURS[int(pick * 977.0) % COLOURS.size()], bool(Settings.v("traffic/collisions")))
	car.temporary = false
	add_child(car)
	cars.append(car)
	var origin := Vector3(world.origin_x, 0.0, world.origin_z)
	if stance is Vector3:
		car.park(world_position, Basis.looking_at(stance, Vector3.UP), origin)
		return car
	var basis: Basis = stance
	car.park(world_position, basis, origin)
	car.global_transform.basis = basis # it may stand on a drive or a yard, which only the town knows: no leaning with the ground below
	car.heading = -basis.z
	return car


func moving_count() -> int:
	var n := 0
	for c in cars:
		if c.temporary:
			n += 1
	return n


var filling := false # behind the loading screen, when cars may appear close by
var _fill_tries := 0
var _in_town := false # or just about to drive into one
var _cars_ahead := 0 # on the road the player is on, both ways
var _filled_at := Vector2.INF # where that was, in the world


## Fills the roads while nobody is looking, and says how full they are, 0 to 1.
func ready_share() -> float:
	if player == null or not is_instance_valid(player):
		return 0.0
	var here := Vector2(player.global_position.x + world.origin_x, player.global_position.z + world.origin_z)
	if here.distance_to(_filled_at) > 250.0:
		_filled_at = here
		_fill_tries = 0
	# Without the roads there is nowhere to put anyone, and the tries would be over before the first street is there.
	if world.roads.ready_share() < 1.0:
		return 0.0
	var want := _target_count()
	if moving_count() >= want or _fill_tries >= 90:
		return 1.0
	_fill_tries += 1
	filling = true
	_manage()
	filling = false
	return minf(float(moving_count()) / maxf(want, 1.0), 0.99)


func _physics_process(dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	clock += dt
	if plans != null:
		plans.tick(dt)
	var n := cars.size()
	if n > 0:
		for k in maxi(1, int(ceil(n * 5.0 * dt))):
			_scan_index = (_scan_index + 1) % n
			_look_ahead(cars[_scan_index])
	var ppos := player.global_position
	for i in range(cars.size() - 1, -1, -1):
		var c := cars[i]
		c.tick(dt, c.global_position.distance_squared_to(ppos) < 32400.0)
	_manage_timer -= dt
	if _manage_timer <= 0.0:
		_manage_timer = 0.25
		_manage()
	_signal_timer -= dt
	if _signal_timer <= 0.0:
		_signal_timer = 0.2
		_update_signals()
	_hoot(dt)
	_react_wait -= dt
	if Controls.horn and _react_wait <= 0.0:
		_ask_to_move_over()


## Whoever is stuck behind a player that stands for no reason sounds the horn now and then, one at a time.
func _hoot(dt: float) -> void:
	hoot_left -= dt
	if hoot_left > 0.0 or not _player_blocking or _player_still < 20.0 or String(player.spec.get("category", "")) == "bus":
		return
	hoot_left = 0.0
	_hoot_wait -= dt
	if _hoot_wait > 0.0:
		return
	_hoot_wait = 1.0
	for o in cars:
		if o.lead == player and o.lead_gap < 9.0 and o.stopped_for > 6.0 and o.is_moving_traffic():
			hooter = o
			hoot_left = randf_range(0.25, 0.9)
			_hoot_wait = randf_range(7.0, 16.0)
			stats["hoots"] = int(stats.get("hoots", 0)) + 1
			return


# --- What each driver sees ahead ---

func _look_ahead(car: TrafficCar) -> void:
	if not car.is_moving_traffic():
		return
	var c := car.cursor
	if not c.valid():
		remove(car)
		return
	var snow := float(world.snow_cover)
	var wet := float(world.wetness)
	var weather := 1.0 - 0.12 * wet * (1.0 - snow) - 0.32 * snow
	if world.atmosphere != null:
		weather *= 1.0 - 0.25 * clampf(float(world.atmosphere.fog), 0.0, 1.0)
	var over := 1.0 if car.lawful else 1.18
	var limit := c.speed_limit() / 3.6 * car.cruise * over * float(Settings.v("traffic/speed")) * weather
	if c.road_class() == 2:
		limit = minf(limit, 13.0)
	var a_lat := 2.4 * (1.0 - 0.3 * wet - 0.5 * snow) * (0.8 + 0.6 * car.bold)
	var reach := clampf(car.speed * 3.5 + 16.0, 24.0, 130.0)
	var here := car.global_position
	var near: Array = []
	var r2 := (reach + 16.0) * (reach + 16.0)
	for o in cars:
		if o != car and here.distance_squared_to(o.global_position) < r2:
			near.append(o)
	var player_near := here.distance_squared_to(player.global_position) < r2
	var scan := RoadLine.new(c, car.turn, 0.0 if car.turn == null else minf(car.turn_s + float(car.body["rear"]), car.turn.length), car.lane, func(at: RoadCursor) -> TurnWay: return car.next_way() if at.key == c.key and car.turn == null else way_for(at, car))
	var prev_p := here
	var travelled := 0.0
	var allowed := limit
	var gap := INF
	var gap_speed := 0.0
	var lead: Object = null
	var step := 6.0
	# Whoever has stood in front of another for a moment looks more closely whether there is room beside it.
	if car.squeezing != null and (not is_instance_valid(car.squeezing) or here.distance_to(car.squeezing.global_position) > 18.0):
		car.squeezing = null
		car.squeezing_hard = false
		car.squeezing_free = false
	_mind_the_player(car)
	var round_it: Array[Vector2] = []
	while travelled < reach:
		if not scan.step(step):
			break
		var p := scan.p
		var t := scan.t
		var v_here := limit
		if scan.bend > 0.0007:
			v_here = minf(v_here, maxf(sqrt(a_lat / scan.bend), 2.0))
		if scan.entered:
			v_here = minf(v_here, 8.0 + 3.0 * car.bold)
		allowed = minf(allowed, sqrt(v_here * v_here + 2.0 * car.ease * travelled))
		if lead == null:
			var seg := Vector2(p.x - prev_p.x, p.z - prev_p.z)
			var seg2 := maxf(seg.length_squared(), 0.01)
			var seg_len := sqrt(seg2)
			for o: TrafficCar in near:
				var g := _on_path(prev_p, seg, seg2, seg_len, t, o.global_position, o.heading, o.speed, o.half_w, o.length * 0.5, car.half_w + 0.25)
				if g >= 0.0 and car.stopped_for > 2.0 and (o.stopped_for > 2.0 or o.speed < 0.5) and car.lead == o and o.is_moving_traffic() and ((not o.passing and not car.passing) or car.stopped_for > 30.0) and (car.turn != null or o.heading.dot(car.heading) < -0.2):
					car.squeezing = o
					# Nose to nose for long, each in its own lane: then a hand's breadth has to do.
					car.squeezing_hard = car.squeezing_hard or (car.stopped_for > 8.0 and (o.lead == car or o.waiting))
					# And if not even that helps, past it goes: the two would hold up the whole town until somebody drove away.
					car.squeezing_free = car.squeezing_free or (car.stopped_for > 20.0 and o.heading.dot(car.heading) < -0.2 and o.heading.dot(t) < -0.2) # not one that stands in the queue it turns into
					if car.stopped_for > 10.0:
						for one: TrafficCar in [car, o]: # both to their own edge before that
							if one.aside <= 0.0 and one.turn == null and not one.passing and one.cursor.valid():
								one.aside_by = _edge_room(one.cursor, one.lane_home, one.half_w)
								one.aside = 25.0
								one.lane_target = one.lane_home + RoadCursor.side * one.aside_by
				if o == car.squeezing and car.squeezing_free and o.speed < 1.0:
					g = -1.0
				elif o == car.squeezing and o.speed < 1.0 and car.turn != null:
					# In a turn only the true way of its body tells.
					if round_it.is_empty():
						round_it = _sweep(car.body, car.length, car.turn, car.turn_s)
					if not _in_sweep(round_it, car.half_w, car.body, Vector2(o.global_position.x, o.global_position.z), Vector2(o.heading.x, o.heading.z).normalized(), o, 0.05):
						g = -1.0
				elif o == car.squeezing and o.speed < 1.0:
					if not _brushes(Vector2(car.half_w, car.length), prev_p, p, t, o.global_position, o.heading, Vector2(o.half_w, o.length)):
						g = -1.0
					elif car.squeezing_hard:
						g = _on_path(prev_p, seg, seg2, seg_len, t, o.global_position, o.heading, 0.0, o.half_w, 0.0, car.half_w - 0.1)
				if g >= 0.0:
					g = travelled + g * seg_len - (o.length + car.length) * 0.5
					if o.passing and o.heading.dot(t) < -0.4:
						g -= 28.0 # leave it room to get back to its own side
					if g < gap:
						gap = g
						gap_speed = maxf(0.0, o.heading.dot(t) * o.speed)
						lead = o
				if o.trailer != null:
					var way := o.trailer.way()
					g = _on_path(prev_p, seg, seg2, seg_len, t, o.trailer.global_position, way, o.speed, o.half_w, o.trailer.length * 0.5, car.half_w + 0.25)
					if g >= 0.0:
						g = travelled + g * seg_len - (o.trailer.length + car.length) * 0.5
						if g < gap:
							gap = g
							gap_speed = maxf(0.0, way.dot(t) * o.speed)
							lead = o
			if player_near:
				if car.squeezes_player and absf(player.speed) < 1.0 and not _player_bodies.any(func(b: WheeledBody) -> bool: return _brushes(Vector2(car.half_w, car.length), prev_p, p, t, b.global_position, -b.global_transform.basis.z, Vector2(_player_half_w, float(b.spec["length"])))):
					travelled += step
					prev_p = p
					continue
				for b in _player_bodies:
					var pf := -b.global_transform.basis.z
					var long := float(b.spec["length"])
					# Half a metre between them where the lanes leave that much: whoever is over the middle line is in the way.
					var side := clampf(absf(car.lane) * 2.0 - car.half_w - _player_half_w - 0.1, 0.1, 0.6)
					# Coming towards us in line with the road: its length does not count. Turned across it, its tail does.
					var meets := pf.dot(t) < -0.97 and absf(player.speed) > 1.0
					var g := _on_path(prev_p, seg, seg2, seg_len, t, b.global_position, pf, 0.0, _player_half_w, 0.0 if meets else long * 0.5, car.half_w + side)
					if g >= 0.0:
						g = travelled + g * seg_len - (long + car.length) * 0.5
						if _player_pass != null and pf.dot(t) < -0.4:
							g -= 28.0
						if g < gap:
							gap = g
							gap_speed = maxf(0.0, player.linear_velocity.dot(t))
							lead = player
		travelled += step
		prev_p = p

	if c.long and car.turn == null and not car.has_lock and c.to_junction() < 90.0:
		_mind_the_corner(car)
	# The junction ahead: wait at the line unless it is ours to cross.
	var jd := c.to_junction()
	var node_id := c.junction_ahead()
	var stop_gap := INF
	car.waiting = false
	if car.has_lock and car.lock_node != node_id:
		var info: Dictionary = world.roads.nodes.get(car.lock_node, {})
		if info.is_empty() or _node_pos(info).distance_to(here) > float(info.get("radius", 12.0)) + 6.0 + car.tail:
			release(car)
			stats["passed_junctions"] += 1
	if not (car.has_lock and car.lock_node == node_id):
		var info: Dictionary = world.roads.nodes.get(node_id, {})
		var line := jd - float(info.get("radius", 12.0)) - 3.5 - car.length * 0.5
		var need := car.speed * car.speed / (2.0 * car.ease) + 10.0 + car.speed
		if int(info.get("control", 0)) == RoadStreamer.MERGE:
			# Lanes that come together: fall in behind whoever will be there first.
			var first := _first_at_merge(car, node_id, near) if jd < 170.0 else []
			if not first.is_empty() and float(first[0]) < gap:
				gap = first[0]
				gap_speed = first[1]
				lead = first[2]
		elif line < need:
			if line < -1.5 or _request(car, node_id, line):
				_grant(car, node_id)
			else:
				stop_gap = maxf(line - _room_for_long(car, node_id, line), 0.0)
				car.waiting = true

	# People on the road are given time to cross.
	if world.people != null:
		stop_gap = minf(stop_gap, world.people.on_road_ahead(here, car.heading, minf(reach, 60.0), car.half_w + 0.6, car.length * 0.5 - 0.2) - car.length * 0.5 - 2.5)
	# A level crossing: wait at the line when the lights are on, or when there is no room beyond the tracks.
	var tracks := _tracks_ahead(car)
	if not tracks.is_empty() and _wait_at_tracks(car, tracks, gap, gap_speed):
		stop_gap = minf(stop_gap, maxf(float(tracks[0]) - car.length * 0.5, 0.0))
		car.waiting = true
	_choose_lane(car, near, limit, gap, gap_speed)

	# Moving across into a lane: never into the side of someone already there. Drop in
	# behind whoever is level or ahead; anyone further back is left behind first.
	car.hold_lane = false
	if absf(car.lane - car.lane_target) > 0.4:
		var across := c.lane_point(car.lane_target) - c.lane_point(car.lane)
		across.y = 0.0
		var width := across.length()
		across /= maxf(width, 0.01)
		for o: TrafficCar in near:
			var rel := o.global_position - here
			var beside := rel.dot(across)
			var ahead := rel.dot(car.heading)
			var room := (o.length + car.length) * 0.5
			if beside > 0.5 and beside < width + o.half_w + car.half_w + 0.3 and ahead < room + 1.5 + (o.tail if o.heading.dot(car.heading) > 0.0 else 0.0) and ahead > -room - car.tail - 1.5 and absf(rel.y) < 3.0:
				car.hold_lane = true
				if ahead > -1.0 and o.heading.dot(car.heading) > 0.0:
					var g := maxf(ahead - room, 0.0) + 1.0
					if g < gap:
						gap = g
						gap_speed = maxf(0.0, o.speed - 1.5)
						lead = o

	# Roadworks on this road: wait at the line for our turn, or stop for those coming through.
	var waited := car.works_wait
	car.works_wait = false
	var site: Variant = _works.get(c.key)
	if site != null and site["node"] != null:
		stop_gap = minf(stop_gap, _works_rule(car, site, waited))
		if car.passing and car.pass_obj == site["truck"]:
			allowed = minf(allowed, 9.0)
		elif absf(_works_s(site, c.along())) < 90.0:
			allowed = minf(allowed, 14.0)

	# Stuck behind something that is not going to move: go round it if the other lane is clear.
	if car.passing:
		var done := not is_instance_valid(car.pass_obj)
		if not done:
			var rel: Vector3 = (car.pass_obj as Node3D).global_position - here
			done = rel.dot(car.heading) < -(car.length * 0.5 + car.tail + 7.0) or rel.length() > 60.0
		if done:
			car.passing = false
			car.pass_obj = null
			car.lane_target = car.lane_home
	elif lead != null and gap < 14.0 and car.stopped_for > 3.5 and not car.waiting and tracks.is_empty() and jd > 70.0 and c.lanes() == 1 and not bool(c.data()["one_way"]) and bool(Settings.v("traffic/overtaking")) and _is_blocker(lead):
		var at_works: bool = site != null and site["truck"] == lead
		var queue_beyond := false
		if not at_works:
			var mine := c.along()
			for o: TrafficCar in near:
				if o != lead and o.is_moving_traffic() and o.speed < 2.0 and not o.passing and o.cursor != null and o.cursor.key == c.key and o.cursor.forward == c.forward:
					var beyond := (o.cursor.along() - mine) * (1.0 if c.forward else -1.0)
					if beyond > gap + 3.0 and beyond < gap + 55.0:
						queue_beyond = true
		if (at_works and int(site["turn"]) == 1 and _works_clear(c.key, site) and _works_exit_free(c.key, site)) or (not at_works and not queue_beyond and _lane_clear(car, -car.lane_home, 210.0)):
			car.passing = true
			car.pass_obj = lead
			car.lane_target = -car.lane_home * 0.95
			if at_works:
				(site["holders"] as Array).append(car)
		elif at_works:
			car.works_wait = true
	elif lead == player and _player_blocking and gap < 14.0 and car.stopped_for > 3.5 and tracks.is_empty() and jd <= 70.0 and car.turn == null:
		_round_at_the_mouth(car, node_id, jd)
	car.allowed = allowed
	car.lead = lead
	car.lead_gap = gap
	car.lead_speed = gap_speed
	car.stop_gap = stop_gap


## The player stands for no reason where a road meets a junction: past them on the other side, once that is clear and
## the junction is free.
func _round_at_the_mouth(car: TrafficCar, node_id: Vector3i, jd: float) -> void:
	var c := car.cursor
	var d := c.data()
	if car.length > 6.5 or car.trailer != null or c.lanes() != 1 or bool(d["one_way"]) or float(d["median"]) > 1.0 or not bool(Settings.v("traffic/overtaking")) or car.has_lock:
		return
	if junctions.has(node_id) and not (junctions[node_id]["holders"] as Array).is_empty():
		return
	if cars.any(func(o: TrafficCar) -> bool: return o.passing and o.pass_obj == player) or not _lane_clear(car, -car.lane_home, jd + 8.0, true):
		return
	car.passing = true
	car.pass_obj = player
	if _request(car, node_id, jd - float((world.roads.nodes.get(node_id, {}) as Dictionary).get("radius", 12.0)) - 3.5 - car.length * 0.5):
		_grant(car, node_id)
		car.lane_target = -car.lane_home * 0.95
	else:
		car.passing = false
		car.pass_obj = null


## The next level crossing on a vehicle's way, as Rails.crossing_ahead tells it. Empty when there is none near.
func _tracks_ahead(car: TrafficCar) -> Array:
	var rails: Variant = world.get("rails")
	if rails == null or not car.cursor.valid():
		return []
	return rails.crossing_ahead(car.cursor, car.length * 0.5 + car.speed * car.speed / (2.0 * car.ease) + car.speed + 25.0)


func _wait_at_tracks(car: TrafficCar, tracks: Array, gap: float, gap_speed: float) -> bool:
	var room := float(tracks[0]) - car.length * 0.5
	if room < -1.5:
		return false # its nose is past the line: on, and off the tracks
	var calm := car.speed * car.speed / (2.0 * car.ease)
	if int(tracks[2]) == 0:
		var whole := float(tracks[1]) - car.length * 0.5 + car.length + car.tail + 2.0
		return gap_speed < 1.5 and gap < whole and room > calm * 0.7
	return int(tracks[2]) == 2 or room > calm * 0.9


## Nose to nose with the player in a narrow street, and both have stood for a while: it keeps to its own edge, and a
## hand's breadth between them has to do.
func _mind_the_player(car: TrafficCar) -> void:
	var rel := player.global_position - car.global_position
	if car.squeezes_player:
		if rel.length_squared() > 400.0 or rel.dot(car.heading) < -(_player_length + car.length) * 0.5:
			car.squeezes_player = false
		else:
			car.aside = maxf(car.aside, 2.0)
		return
	if car.lead != player or car.lead_gap > 12.0 or car.stopped_for < 3.0 or _player_still < 3.0 or car.passing or car.turn != null or not car.cursor.valid() or (-player.global_transform.basis.z).dot(car.heading) > -0.2:
		return
	car.squeezes_player = true
	car.aside_by = _edge_room(car.cursor, car.lane_home, car.half_w)
	car.aside = 15.0
	car.lane_target = car.lane_home + RoadCursor.side * car.aside_by


## How far something can keep further to its own edge than its lane does, with its wheels just off the tarmac at most.
func _edge_room(c: RoadCursor, lane: float, half_w: float) -> float:
	return clampf(float(c.data()["half_width"]) + 0.4 - absf(lane) - half_w, 0.0, 0.7)


## Whether nothing stands within reach of a spot on the road (other than the vehicle asking).
func spot_free(who: TrafficCar, at: Vector3, reach: float) -> bool:
	for o in cars:
		if o != who and o.global_position.distance_to(at) < reach + o.length * 0.5:
			return false
	for b in _player_bodies:
		if b.global_position.distance_to(at) <= reach + float(b.spec["length"]) * 0.5:
			return false
	return true


## How far along a stretch of path (0..1) something sits, or -1 if it is not in the way.
## half_w and half_l are the size of the thing; how it is turned decides how much of the lane it takes.
func _on_path(from: Vector3, seg: Vector2, seg2: float, seg_len: float, dir: Vector3, pos: Vector3, heading: Vector3, speed: float, half_w: float = 0.95, half_l: float = 2.2, mine: float = 1.2) -> float:
	var rel := Vector2(pos.x - from.x, pos.z - from.z)
	var u := rel.dot(seg) / seg2
	if u < 0.0 or u > 1.0:
		return -1.0
	var along := absf(heading.x * dir.x + heading.z * dir.z)
	var across := sqrt(maxf(1.0 - along * along, 0.0))
	var room := mine + along * half_w + across * half_l
	if speed > 1.0 and heading.dot(dir) < (-0.4 if half_l < 3.0 else -0.95):
		room = minf(room, 1.45) # something coming the other way in its own lane
	if absf(rel.x * seg.y - rel.y * seg.x) / seg_len > room:
		return -1.0
	return u


## True if a vehicle moving on by dist would run into the player or a wreck:
## things the physics moves, which a vehicle on rails would otherwise bat away.
func about_to_hit(car: TrafficCar, dist: float, margin: float) -> Object:
	# Only the front half counts: something brushing the flank or the tail is no reason to stop.
	var grow := margin + (0.2 if absf(car.lane - car.lane_target) > 0.05 else 0.0)
	if car.squeezes_player and car.speed < 3.0:
		grow = minf(grow, 0.04)
	var c := car.global_position + car.heading * (car.length * 0.25 + dist * 0.5)
	var f := Vector2(car.heading.x, car.heading.z).normalized()
	var half := Vector2(car.half_w + grow, car.length * 0.25 + margin + dist * 0.5)
	for b in _player_bodies:
		var reach := 12.0 + maxf(float(b.spec["length"]) * 0.5 - 4.0, 0.0)
		if absf(b.global_position.y - car.global_position.y) < 3.0 and b.global_position.distance_squared_to(car.global_position) < reach * reach:
			var pb := b.global_transform.basis
			if boxes_touch(Vector2(c.x, c.z), f, half, Vector2(b.global_position.x, b.global_position.z), Vector2(-pb.z.x, -pb.z.z).normalized(), Vector2(_player_half_w, float(b.spec["length"]) * 0.5)):
				return player
	for w in wrecks:
		if w != car and w.global_position.distance_squared_to(car.global_position) < 144.0 and absf(w.global_position.y - car.global_position.y) < 3.0:
			var wb := w.global_transform.basis
			if boxes_touch(Vector2(c.x, c.z), f, half, Vector2(w.global_position.x, w.global_position.z), Vector2(-wb.z.x, -wb.z.z).normalized(), Vector2(w.half_w, w.length * 0.5)):
				return w
	return null


## Whether a vehicle on its way from one point to the next, where it goes in direction t, would touch another that stands there.
## Both sizes are half a width and a whole length.
func _brushes(who: Vector2, from: Vector3, to: Vector3, t: Vector3, other: Vector3, its_way: Vector3, its: Vector2) -> bool:
	var at := Vector2(other.x, other.z)
	var facing := Vector2(its_way.x, its_way.z).normalized()
	var size := Vector2(its.x, its.y * 0.5)
	var mine := Vector2(who.x + 0.08, who.y * 0.5 + 0.4)
	var a := Vector2(from.x, from.z)
	var b := Vector2(to.x, to.z)
	var way := (b - a).normalized() if a.distance_to(b) > 0.1 else Vector2(t.x, t.z)
	return boxes_touch(a.lerp(b, 0.5), way, mine, at, facing, size) or boxes_touch(b, Vector2(t.x, t.z).normalized(), mine, at, facing, size)


## Whether two boxes on the ground overlap. Each is a centre, the way it faces, and half its width and length.
static func boxes_touch(ca: Vector2, fa: Vector2, ha: Vector2, cb: Vector2, fb: Vector2, hb: Vector2) -> bool:
	var ra := Vector2(-fa.y, fa.x)
	var rb := Vector2(-fb.y, fb.x)
	var d := cb - ca
	for axis: Vector2 in [fa, ra, fb, rb]:
		var reach_a := absf(axis.dot(ra)) * ha.x + absf(axis.dot(fa)) * ha.y
		var reach_b := absf(axis.dot(rb)) * hb.x + absf(axis.dot(fb)) * hb.y
		if absf(d.dot(axis)) > reach_a + reach_b:
			return false
	return true


func _is_blocker(o: Object) -> bool:
	if o == player:
		return _player_blocking
	var c := o as TrafficCar
	return c != null and (c.state == TrafficCar.State.WRECKED or c.state == TrafficCar.State.PARKED)


# --- Roadworks ---

## Now and then a road has a works truck coned off in one lane, and traffic takes turns going round.
func _update_roadworks(ppos: Vector3) -> void:
	var share := float(Settings.v("traffic/roadworks"))
	for key: Vector3i in world.roads.roads:
		if _works.has(key):
			continue
		_works[key] = null
		var d: Dictionary = world.roads.roads[key]["data"]
		var n := int(world.roads.roads[key]["n"])
		var h := absi(hash([key, world.gen.get_seed(), 77]))
		if float(h % 1000) / 1000.0 >= share * 0.6 or n < 120 or int(d["cls"]) == 2 or int(d["kind"]) != 0 or int(d["lanes"]) > 1:
			continue
		var idx := int(n * (0.3 + 0.4 * float((h / 1000) % 1000) / 1000.0))
		var built: PackedByteArray = d["built"]
		var bridge: PackedByteArray = d["bridge"]
		var ok := true
		for i in range(idx - 12, idx + 13):
			if built[i] != 0 or bridge[i] != 0:
				ok = false
		if ok:
			var pts: PackedFloat64Array = d["points"]
			_works[key] = {"idx": idx, "forward": (h / 7) % 2 == 0, "x": pts[idx * 2], "z": pts[idx * 2 + 1], "node": null, "truck": null, "along": 0.0, "turn": 0, "since": 0.0, "holders": [], "player_in": false, "player_against": false, "player_wait_at": -10.0, "player_open_at": -10.0}
	for key: Vector3i in _works.keys():
		if not world.roads.roads.has(key):
			_drop_works(key)
			_works.erase(key)
			continue
		if _works[key] == null:
			continue
		var site: Dictionary = _works[key]
		var dist := Vector2(float(site["x"]) - world.origin_x - ppos.x, float(site["z"]) - world.origin_z - ppos.z).length()
		if site["node"] == null and dist < 620.0 and dist > 180.0:
			_build_works(key, site)
		elif site["node"] != null and (dist > 800.0 or not is_instance_valid(site["truck"])):
			_drop_works(key) # too far away, or its truck has been cleared off the road: then there is nothing to go round
		elif site["node"] != null:
			_run_works(key, site)


## Metres past the works truck, measured the way the closed lane runs.
func _works_s(site: Dictionary, along: float) -> float:
	return (along - float(site["along"])) * (1.0 if site["forward"] else -1.0)


## True when nothing on the open side is in the single lane or about to arrive in it.
func _works_clear(key: Vector3i, site: Dictionary) -> bool:
	if site["player_against"]:
		return false
	for o in cars:
		if not o.is_moving_traffic() or o.cursor == null or o.cursor.key != key or o.cursor.forward == bool(site["forward"]):
			continue
		var s := _works_s(site, o.cursor.along())
		if s > -WORKS_LINE - 4.0 and s < WORKS_FAR:
			return false
		if s >= WORKS_FAR and not o.works_wait and s - WORKS_FAR < maxf(o.speed, 8.0) * 7.0 + 20.0:
			return false
	return true


## Decides whether the player is standing in the road for no good reason, so that
## traffic goes round. Someone queueing behind others, waiting at a junction or
## waiting their turn at roadworks is left alone, like any other driver.
func _judge_player(ppos: Vector3, heading: Vector3) -> void:
	_player_still = _player_still + 0.25 if absf(player.speed) < 1.0 else 0.0
	_player_blocking = false
	if _player_still < 5.0:
		return
	if _player_cursor.valid():
		if _player_cursor.to_junction() < 45.0:
			# Anyone may wait at a junction for a while, and at a red light for as long as it takes.
			var light := signal_state(_player_cursor.junction_ahead(), _player_cursor.key)
			if _player_still < 20.0 or light == SIG_RED or light == SIG_AMBER or (driver != null and driver.autodrive_on):
				return
		var site: Variant = _works.get(_player_cursor.key)
		if site != null and site["node"] != null and _player_cursor.forward == bool(site["forward"]):
			var s := _works_s(site, _player_cursor.along())
			if s > -WORKS_LINE - 30.0 and s < -WORKS_LINE + 6.0:
				return
	var right := Vector3(-heading.z, 0.0, heading.x)
	for o in cars:
		var rel := o.global_position - ppos
		var ahead := rel.dot(heading)
		if ahead > 1.0 and ahead < (o.length + _player_length) * 0.5 + 9.0 and absf(rel.dot(right)) < 1.6 and (o.is_moving_traffic() or o.hazard):
			return # in a queue, or held up by something everyone has to go round
	_player_blocking = true


## True when there is room to come back in beyond the works: nobody sets off round
## the truck only to find a queue standing where they need to pull in.
func _works_exit_free(key: Vector3i, site: Dictionary) -> bool:
	var reach := 60.0 + 12.0 * (site["holders"] as Array).size()
	for o in cars:
		if o.is_moving_traffic() and not o.passing and o.speed < 3.0 and o.cursor != null and o.cursor.key == key and o.cursor.forward == bool(site["forward"]):
			var s := _works_s(site, o.cursor.along())
			if s > 2.0 and s < reach:
				return false
	return true


## The two directions take turns through roadworks, as with temporary lights:
## the open side goes by default, and the closed side gets its turn in a gap
## or after the open side has had a fair while.
func _run_works(key: Vector3i, site: Dictionary) -> void:
	var holders: Array = site["holders"]
	for i in range(holders.size() - 1, -1, -1):
		var h: Variant = holders[i]
		if not is_instance_valid(h):
			holders.remove_at(i)
		elif h == player:
			if _player_pass != site["truck"]:
				holders.remove_at(i)
		elif not (h as TrafficCar).passing or not (h as TrafficCar).is_moving_traffic():
			holders.remove_at(i)
	var truck: TrafficCar = site["truck"]
	site["player_in"] = false
	site["player_against"] = false
	if truck != null and is_instance_valid(truck):
		var rel := player.global_position - truck.global_position
		var s := rel.dot(truck.heading)
		var facing := (-player.global_transform.basis.z).dot(truck.heading)
		if (rel - truck.heading * s).length() < 9.0 and absf(player.speed) > 1.0:
			if facing > 0.3 and s > -WORKS_LINE - 2.0 and s < WORKS_FAR - 10.0:
				site["player_in"] = true
			elif facing < -0.3 and s > -WORKS_LINE - 4.0 and s < WORKS_FAR + absf(player.speed) * 7.0 + 20.0:
				site["player_against"] = true
	var closed_waiting := clock - float(site["player_wait_at"]) < 0.5
	var closed_coming := false
	var open_waiting := clock - float(site["player_open_at"]) < 0.5
	for o in cars:
		if not o.is_moving_traffic() or o.cursor == null or o.cursor.key != key:
			continue
		if o.cursor.forward == bool(site["forward"]):
			if o.works_wait:
				closed_waiting = true
			elif not o.passing:
				var s := _works_s(site, o.cursor.along())
				if s < -WORKS_LINE and s > -WORKS_LINE - 60.0 and o.speed > 2.0:
					closed_coming = true
		elif o.works_wait and o.speed < 1.0:
			open_waiting = true
	# A turn is counted from when the single lane is free of those who came through before. Counted from the change of
	# lights, a long queue would hardly start before its turn is over, and could wait for ever.
	if (int(site["turn"]) == 0 and not holders.is_empty()) or (int(site["turn"]) == 1 and holders.is_empty() and closed_waiting and not _works_clear(key, site)):
		site["since"] = clock
	var lasted := clock - float(site["since"])
	if int(site["turn"]) == 0:
		# Those who stand at the line need a moment to get going: until then the lane only looks as if nobody wanted it.
		if closed_waiting and (lasted > 18.0 or (lasted > 5.0 and not open_waiting and _works_clear(key, site))):
			site["turn"] = 1
			site["since"] = clock
	elif (holders.is_empty() and not closed_waiting and not closed_coming and lasted > 2.0) or (lasted > 16.0 and open_waiting):
		site["turn"] = 0
		site["since"] = clock


## What roadworks ahead ask of a vehicle: the distance to the line it must stop at,
## or INF when it may carry on. Starts it round the closed lane when it is its turn.
func _works_rule(car: TrafficCar, site: Dictionary, waited: bool) -> float:
	var c := car.cursor
	var s := _works_s(site, c.along())
	var holders: Array = site["holders"]
	if c.forward == bool(site["forward"]):
		if car.passing or s > -WORKS_LINE + 3.0:
			return INF
		var line := -WORKS_LINE - s - car.length * 0.5
		if line > car.speed * car.speed / (2.0 * car.ease) + 10.0 + car.speed:
			car.works_wait = car.speed < 1.0 and line < 160.0 # standing in the queue for it
			return INF
		if int(site["turn"]) == 1 and site["truck"] != null and _works_clear(c.key, site) and _works_exit_free(c.key, site):
			car.passing = true
			car.pass_obj = site["truck"]
			car.lane_target = -car.lane_home * 0.95
			holders.append(car)
			return INF
		car.works_wait = true
		return maxf(line, 0.0)
	var far_line := s - car.length * 0.5 - WORKS_FAR
	# Whoever has begun to stop for the line goes on doing so: somebody may be on the way round by now.
	var over := minf(car.length * 0.5 - 0.5, 3.0) if waited else 1.0
	if far_line < -over or far_line > 400.0 or not (int(site["turn"]) == 1 or not holders.is_empty() or site["player_in"]):
		return INF
	if not waited and far_line < car.speed * car.speed / 12.0 - 2.0:
		return INF # too close to stop: it comes through, and the others wait for it
	car.works_wait = true
	return maxf(far_line, 0.0)


func _drop_works(key: Vector3i) -> void:
	if _works.get(key) == null:
		return
	var site: Dictionary = _works[key]
	if site["node"] != null:
		(site["node"] as Node3D).queue_free()
		site["node"] = null
	if site["truck"] != null and is_instance_valid(site["truck"]):
		remove(site["truck"])
	site["truck"] = null
	(site["holders"] as Array).clear()
	site["turn"] = 0


func _build_works(key: Vector3i, site: Dictionary) -> void:
	if _cone_mesh == null:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.035
		cone.bottom_radius = 0.15
		cone.height = 0.55
		cone.radial_segments = 10
		cone.rings = 1
		cone.material = Headlamps.sheeting(Color(0.95, 0.3, 0.04))
		_cone_mesh = cone
		var board := BoxMesh.new()
		board.size = Vector3(1.8, 0.3, 0.05)
		board.material = Headlamps.sheeting(Color(0.85, 0.08, 0.05), 1.5)
		_board_mesh = board
	var probe := RoadCursor.new()
	probe.roads = world.roads
	probe.key = key
	probe.forward = site["forward"]
	probe.idx = float(site["idx"])
	var lane := probe.lane_offset()
	var hw := probe.half_width()
	var origin := probe.lane_point(0.0)
	var node := Node3D.new()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	node.position = origin
	add_child(node)
	# Cones: a taper in from the edge, a line along the middle of the road, a taper back out.
	var places: Array[Vector3] = []
	var walk := probe.copy()
	walk.forward = not walk.forward
	walk.advance(36.0)
	walk.forward = not walk.forward
	var board_at := walk.lane_point(lane)
	var board_dir := walk.tangent()
	for k in 26:
		var along := k * 2.0
		var off := RoadCursor.side * hw * 0.92
		if along < 14.0:
			off = lerpf(RoadCursor.side * hw * 0.92, RoadCursor.side * 0.25, along / 14.0)
		elif along < 44.0:
			off = RoadCursor.side * 0.25
		else:
			off = lerpf(RoadCursor.side * 0.25, RoadCursor.side * hw * 0.92, (along - 44.0) / 6.0)
		places.append(walk.lane_point(off) + Vector3(0.0, 0.29, 0.0))
		walk.advance(2.0)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _cone_mesh
	mm.instance_count = places.size()
	var row := PackedFloat32Array()
	for p in places:
		var at := p - origin
		row.append_array([1.0, 0.0, 0.0, at.x, 0.0, 1.0, 0.0, at.y, 0.0, 0.0, 1.0, at.z])
	mm.buffer = row
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	node.add_child(mmi)
	var board := MeshInstance3D.new()
	board.mesh = _board_mesh
	board.transform = Transform3D(Basis.looking_at(board_dir, Vector3.UP), board_at + Vector3(0.0, 0.85, 0.0) - origin)
	node.add_child(board)
	if world.knock != null:
		world.knock.add_multimesh(mmi, 0.16, 0.55, 3.0, row)
	site["node"] = node
	site["along"] = probe.along()
	site["turn"] = 0
	site["since"] = clock
	var truck_at := probe.lane_point(lane)
	var truck := TrafficCar.new()
	truck.setup(self, "truck" if absi(hash(key)) % 3 > 0 else "pickup", Color(0.9, 0.62, 0.06), bool(Settings.v("traffic/collisions")))
	truck.temporary = false
	truck.hazard = true
	add_child(truck)
	cars.append(truck)
	truck.park(truck_at + Vector3(world.origin_x, 0.0, world.origin_z), Basis.looking_at(probe.tangent(), Vector3.UP), Vector3(world.origin_x, 0.0, world.origin_z))
	site["truck"] = truck


func _lane_clear(car: TrafficCar, offset: float, reach: float, to_mouth: bool = false) -> bool:
	var scan := car.cursor.copy()
	var here := car.global_position
	var prev := scan.lane_point(offset)
	var travelled := 0.0
	while travelled < reach:
		if not scan.advance(8.0):
			return false
		if scan.key != car.cursor.key:
			return to_mouth or travelled >= 70.0 # never across a junction; beyond one, nothing is coming yet
		var p := scan.lane_point(offset)
		var seg := Vector2(p.x - prev.x, p.z - prev.z)
		var seg2 := maxf(seg.length_squared(), 0.01)
		var seg_len := sqrt(seg2)
		var t := scan.tangent()
		for o in cars:
			# The thing being passed counts too: if it sits across both lanes there is no way round.
			if o != car and here.distance_squared_to(o.global_position) < 52900.0:
				if _on_path(prev, seg, seg2, seg_len, t, o.global_position, o.heading, 0.0, o.half_w, o.length * 0.5, car.half_w + 0.2) >= 0.0:
					return false
				if o.trailer != null and _on_path(prev, seg, seg2, seg_len, t, o.trailer.global_position, o.trailer.way(), 0.0, o.half_w, o.trailer.length * 0.5, car.half_w + 0.2) >= 0.0:
					return false
		for b in _player_bodies:
			if _on_path(prev, seg, seg2, seg_len, t, b.global_position, -b.global_transform.basis.z, 0.0, _player_half_w, float(b.spec["length"]) * 0.5, car.half_w + 0.2) >= 0.0:
				return false
		prev = p
		travelled += 8.0
	return true


# --- Junctions ---

## The way a vehicle takes through the junction ahead of a cursor, or null while it is not known. Cars of about the
## same size share theirs.
func way_for(at: RoadCursor, car: TrafficCar) -> TurnWay:
	if not at.valid() or at.joins_ahead():
		return null # where lanes part or come together everyone just drives on
	var size: Variant = car.spec_id if car.trailer == null else "%s %s" % [car.spec_id, car.trailer.spec["name"] if car.trailer.spec.has("name") else car.trailer.length]
	var room := car.body
	if car.length < 5.0:
		size = "car"
		room = SMALL
	var pick: Array = at.plan.get(at.junction_ahead(), at.choices.get(at.junction_ahead(), []))
	var question: Dictionary = _questions.get([at.key, at.forward, pick], {})
	if question.is_empty():
		question = TurnWay.ask(at, -1, true)
		if question.is_empty():
			return null
		if _questions.size() > 400:
			_questions.clear()
		_questions[[at.key, at.forward, at.plan.get(at.junction_ahead(), at.choices.get(at.junction_ahead(), []))]] = question
	if plans == null:
		plans = TurnPlans.new(world.gen)
	return plans.find(question, room, size, false)


func _node_pos(info: Dictionary) -> Vector3:
	return Vector3(float(info["x"]) - world.origin_x, float(info["y"]), float(info["z"]) - world.origin_z)


func _junction(node_id: Vector3i) -> Dictionary:
	if not junctions.has(node_id):
		junctions[node_id] = {"holders": [], "from": Vector3i.ZERO, "t": 0.0, "first": 0.0}
	return junctions[node_id]


## The road it takes at the next junction, as [road, forward], or nothing.
func _next_road(c: RoadCursor) -> Array:
	var probe := c.copy()
	return [probe.key, probe.forward] if probe.advance(c.to_junction() + 0.5) else []


## Whether a road, as [road, forward], may be driven in that direction.
func _may_enter(way: Array) -> bool:
	var d := world.roads.get_data(way[0])
	return not d.is_empty() and (not bool(d["one_way"]) or bool(way[1]) == (RoadCursor.side > 0.0))


## Whether someone from another road has waited much longer to get into the same one. Where a queue only moves up now
## and then, those with the right of way would otherwise take every gap.
func _others_first(car: TrafficCar, node_id: Vector3i) -> bool:
	var way: Array = []
	for o in cars:
		if o == car or not o.waiting or o.stopped_for < maxf(car.stopped_for + 6.0, 15.0) or o.cursor == null or o.cursor.key == car.cursor.key or o.cursor.junction_ahead() != node_id:
			continue
		if way.is_empty():
			way = _next_road(car.cursor)
		if _next_road(o.cursor) == way:
			return true
	if _player_still > maxf(car.stopped_for + 6.0, 15.0) and _player_still < 40.0 and driver != null and driver.autodrive_on and _player_cursor.valid() and _player_cursor.key != car.cursor.key and _player_cursor.to_junction() < 40.0 and _player_cursor.junction_ahead() == node_id:
		return _next_road(driver.autodrive.cursor) == _next_road(car.cursor)
	return false


## Whether there is room for all of a vehicle on the road it takes, beyond the junction. Whoever drives in without it
## stands in everyone's way, and a few of them are enough to bring a whole town to a halt.
func _way_out_free(way: Array, node_id: Vector3i, long: float, who: Object) -> bool:
	if way.is_empty() or not world.roads.roads.has(way[0]):
		return true
	var info: Dictionary = world.roads.nodes.get(node_id, {})
	var room := float(info.get("radius", 12.0)) + long + 4.0
	# Those who are crossing already and take the same road need their room as well.
	if junctions.has(node_id):
		for h: Variant in junctions[node_id]["holders"]:
			if is_instance_valid(h) and h != who and (h as TrafficCar).has_lock and (h as TrafficCar).cursor != null and (h as TrafficCar).cursor.key != way[0] and _next_road((h as TrafficCar).cursor) == way:
				room += (h as TrafficCar).length + (h as TrafficCar).tail + 3.0
	for o in cars:
		if o == who or o.speed > (2.5 if long < 9.0 else 7.0) or not o.is_moving_traffic() or o.passing or o.cursor == null or o.cursor.key != way[0] or o.cursor.forward != way[1]:
			continue
		if o.cursor.length() - o.cursor.to_junction() - o.length * 0.5 - o.tail < room:
			return false
	if who != player and _player_cursor.valid() and _player_cursor.key == way[0] and _player_cursor.forward == way[1] and absf(player.speed) < 2.0:
		return _player_cursor.length() - _player_cursor.to_junction() - _player_length * 0.5 - _player_tail >= room
	# Nor where the player stands over the middle line, facing whoever comes round the corner.
	if who != player and _player_cursor.valid() and _player_cursor.key == way[0] and _player_cursor.forward != way[1] and absf(player.speed) < 2.0 and _player_cursor.beside < _player_half_w + 0.2:
		return _player_cursor.to_junction() - _player_length * 0.5 >= room
	return true


## Something long looks whether it can get round the corner ahead. If not, it takes another road.
func _mind_the_corner(car: TrafficCar) -> void:
	var c := car.cursor
	var node_id := c.junction_ahead()
	if car.unfit_at != node_id:
		car.unfit_at = node_id
		car.unfit = {}
	var way := car.next_way()
	if way == null or not c.plan.is_empty() or car.unfit.has(way.to) or not (way.awkward or way.clear < 0.05):
		return
	car.unfit[way.to] = -9.0 if way.awkward else way.clear
	var best: Array = []
	var straightest := -2.0
	var here := c.tangent()
	for o: Array in world.roads.roads_at(node_id):
		if o[0] == c.key or car.unfit.has(o[0]) or not _may_enter(o) or not RoadCursor.fits_long(world.roads.roads[o[0]]["data"]):
			continue
		var probe := RoadCursor.new()
		probe.roads = world.roads
		probe.key = o[0]
		probe.forward = o[1]
		probe.idx = 0.0 if o[1] else float(probe.count() - 1)
		var straight := probe.tangent().dot(here)
		if straight > straightest:
			straightest = straight
			best = o
	if best.is_empty():
		# None is wide enough: the one with the most room.
		for o: Array in world.roads.roads_at(node_id):
			if car.unfit.has(o[0]) and (best.is_empty() or float(car.unfit[o[0]]) > float(car.unfit[best[0]])):
				best = o
	if not best.is_empty():
		c.choices[node_id] = [best[0], best[1]]
		car.change_way()


## Whether a lorry or a bus from another road is on its way through a junction: it needs all of the room there.
func _long_crossing(node_id: Vector3i, from: Vector3i) -> bool:
	if not junctions.has(node_id):
		return false
	for h: Variant in junctions[node_id]["holders"]:
		if is_instance_valid(h) and (h as TrafficCar).has_lock and (h as TrafficCar).lock_from != from and (h as TrafficCar).length + (h as TrafficCar).tail > 8.0 and (h as TrafficCar).is_moving_traffic():
			return true
	return false


## Whether somebody who is driving through a junction already will cross the way that the player's car takes there.
func _crossed(node_id: Vector3i, c: RoadCursor) -> bool:
	if not junctions.has(node_id):
		return false
	var mine: TurnWay = null
	for h: Variant in junctions[node_id]["holders"]:
		if not is_instance_valid(h):
			continue
		var car := h as TrafficCar
		if not car.has_lock or car.lock_from == c.key or car.speed < 1.5 or car.lock_way == null or not car.is_moving_traffic():
			continue
		if mine == null:
			mine = driver.autodrive.way_ahead()
			if mine == null:
				return false
		var need := car.half_w + _player_half_w + 0.6
		var until := _clear_after(mine, car.lock_way, need)
		if until > 0.0 and car.way_gone(car.lock_way) - float(car.body["back"]) - car.tail < until:
			return true
	return false


func _request(car: TrafficCar, node_id: Vector3i, line: float) -> bool:
	var j := _junction(node_id)
	var holders: Array = j["holders"]
	for i in range(holders.size() - 1, -1, -1):
		# Untyped, since it may have been taken off the road by now.
		var h: Variant = holders[i]
		if not is_instance_valid(h) or not (h as TrafficCar).has_lock or (h as TrafficCar).lock_node != node_id:
			holders.remove_at(i)
	if not holders.is_empty() and clock - float(j["t"]) > 25.0:
		for h: TrafficCar in holders:
			h.has_lock = false
		holders.clear()
	var sig := signal_state(node_id, car.cursor.key)
	if sig == SIG_RED and (car.lawful or not _just_turned_red(node_id, car.cursor.key)):
		car.refused = "red"
		return false
	if sig == SIG_AMBER and line > car.speed * car.speed / 6.0:
		car.refused = "amber"
		return false
	if _player_claims(node_id, car, line) or _player_turns_back(node_id):
		car.refused = "player"
		return false
	if not _way_out_free(_next_road(car.cursor), node_id, car.length + car.tail, car):
		# Never into a junction that cannot be left. After a fair wait, another way will do.
		car.refused = "way out"
		if car.stopped_for > 20.0:
			_take_another(car, node_id)
		return false
	if _held_up(car):
		car.refused = "behind"
		return false
	if car.stopped_for < 45.0 and _mouth_blocked(car, node_id): # two may each wait for the other: not for ever
		car.refused = "no room"
		if car.stopped_for > 15.0 and car.next_way() != null:
			_take_another(car, node_id) # two long ones may each stand in the other's way
		return false
	if _others_first(car, node_id):
		car.refused = "others first"
		return false
	car.refused = "taken"
	if sig >= 0:
		# On a green, everyone from this road goes, once the last road's stragglers are clear.
		return holders.all(func(h: TrafficCar) -> bool: return h.lock_from == car.cursor.key or _ways_apart(car, car.next_way(), h, h.lock_way))
	if not holders.is_empty():
		# Others from the same road may follow the first across, and so may all whose ways stay clear of each other,
		# but not for ever while somebody waits.
		if clock - float(j["first"]) > 8.0 and _somebody_waits(car, node_id):
			return false
		for h: TrafficCar in holders:
			if h.lock_from != car.cursor.key and not _ways_apart(car, car.next_way(), h, h.lock_way):
				return false
		if holders.any(func(h: TrafficCar) -> bool: return h.lock_from == car.cursor.key):
			return true
	if _must_yield(car, node_id, not holders.is_empty()):
		car.refused = "yields"
		return false
	return true


## Takes another road than the one it wanted: one with room, and if there is one, where nobody waits to come out.
func _take_another(car: TrafficCar, node_id: Vector3i) -> void:
	if not car.cursor.plan.is_empty() or not car.may_change_way():
		return
	var wanted := _next_road(car.cursor)
	var pick: Array = []
	for o: Array in world.roads.roads_at(node_id):
		if o[0] == car.cursor.key or o == wanted or not _may_enter(o) or (car.cursor.long and not RoadCursor.fits_long(world.roads.roads[o[0]]["data"])) or not _way_out_free(o, node_id, car.length + car.tail, car):
			continue
		var free := not cars.any(func(c: TrafficCar) -> bool: return c.waiting and c.cursor != null and c.cursor.key == o[0] and c.cursor.junction_ahead() == node_id)
		if free or car.length + car.tail <= LONG:
			pick = o # something long would only stand nose to nose with whoever waits there
		if free:
			break
	if not pick.is_empty():
		car.cursor.choices[node_id] = [pick[0], pick[1]]
		car.change_way()


## Whether whoever is right in front waits at the junction or stands: the junction is no use to those behind.
func _held_up(car: TrafficCar) -> bool:
	if not is_instance_valid(car.lead) or car.lead_gap > 12.0:
		return false
	if car.lead == player:
		return not car.passing and absf(player.speed) < 0.5 and _player_cursor.valid() and _player_cursor.key == car.cursor.key
	var o := car.lead as TrafficCar
	return o != null and o.waiting and o.cursor != null and o.cursor.key == car.cursor.key and o.cursor.forward == car.cursor.forward


## Where the body of a vehicle is, step by step, on its way through a junction and on along the next road: a place and
## the way it faces, one after the other. Its rear wheels keep to the line, so its nose swings out by itself.
func _sweep(body: Dictionary, long: float, way: TurnWay, from: float = -1.0) -> Array[Vector2]:
	var out: Array[Vector2] = []
	var ahead := (float(body["front"]) - float(body["back"])) * 0.5
	var s := way.length * 0.4 if from < 0.0 else from
	while s < way.length:
		var p := way.scene_point(s, world.origin_x, world.origin_z)
		var d := way.direction(s)
		out.append(Vector2(p.x, p.z) + d * ahead)
		out.append(d)
		s += 1.5
	var on := RoadCursor.new()
	on.roads = world.roads
	on.key = way.to
	on.forward = way.to_forward
	if not on.valid():
		return out
	on.idx = 0.0 if way.to_forward else float(on.count() - 1)
	if not on.advance(maxf(way.trail, 0.1)):
		return out
	var lane := on.lane_offset(way.lane_out)
	for k in ceili((long + 16.0) / 2.0):
		if on.key != way.to:
			break
		var p := on.lane_point(lane)
		var t := on.tangent()
		var d := Vector2(t.x, t.z).normalized()
		out.append(Vector2(p.x, p.z) + d * ahead)
		out.append(d)
		if not on.advance(2.0):
			break
	return out


## Whether a vehicle that stands at a place would be touched by one that takes such a way.
func _in_sweep(boxes: Array[Vector2], half_w: float, body: Dictionary, at: Vector2, facing: Vector2, stands: TrafficCar, spare: float = 0.15) -> bool:
	var mine := Vector2(half_w + spare, (float(body["front"]) + float(body["back"])) * 0.5 + 0.3)
	var other := Vector2(stands.half_w, stands.length * 0.5)
	for k in range(0, boxes.size(), 2):
		if boxes[k].distance_squared_to(at) < 900.0 and boxes_touch(boxes[k], boxes[k + 1], mine, at, facing, other):
			return true
	return false


## Whether somebody waits at the line of the very road this one wants to go into, where its turn needs the room. That
## one goes first, or both would stand nose to nose.
func _mouth_blocked(car: TrafficCar, node_id: Vector3i) -> bool:
	var way := car.next_way()
	if way == null:
		return car.length + car.tail > LONG and car.way_pending() # something long does not set off before it knows
	var boxes: Array[Vector2] = []
	for o in cars:
		if o == car or not o.waiting or o.cursor == null or o.cursor.key != way.to or o.cursor.junction_ahead() != node_id or o.has_lock:
			continue
		if boxes.is_empty():
			boxes = _sweep(car.body, car.length, way)
		if _in_sweep(boxes, car.half_w, car.body, Vector2(o.global_position.x, o.global_position.z), Vector2(o.heading.x, o.heading.z).normalized(), o):
			return true
	return false


## The player's vehicle is stuck in a turn against somebody who stands there: that one rolls back a little.
func _ask_for_room(v: Vehicle, auto: Autodrive) -> void:
	if auto.turn == null or _player_still < 4.0:
		return
	var f := Vector2(-v.global_transform.basis.z.x, -v.global_transform.basis.z.z).normalized()
	var at := Vector2(v.global_position.x, v.global_position.z)
	var boxes := _sweep(auto.body(), _player_length, auto.turn, auto._turn_s)
	for o in cars:
		if o.back_wait > 0.0 or o.speed > 1.0 or o.trailer != null or not o.is_moving_traffic() or o.global_position.distance_to(v.global_position) > 25.0:
			continue
		var there := Vector2(o.global_position.x, o.global_position.z)
		var faces := Vector2(o.heading.x, o.heading.z).normalized()
		if faces.dot(f) > 0.5:
			continue # one in front of it in the same queue goes on by itself
		if boxes_touch(at, f, Vector2(_player_half_w + 0.35, _player_length * 0.5 + 0.5), there, faces, Vector2(o.half_w, o.length * 0.5)) or _in_sweep(boxes, _player_half_w, auto.body(), there, faces, o, 0.3):
			o.back_off = 4.0
			if chatty:
				print("  %s rolls back at t=%.0f" % [o.spec_id, clock])
			o.back_wait = 14.0


## Whether a vehicle stands or drives where the player's goes next, while autodrive turns it forward and back. One that
## stands there is asked to roll back. With close, only what it would really touch in the next moment.
func in_the_way(v: Vehicle, gear: float, close: bool = false) -> bool:
	var f := Vector2(-v.global_transform.basis.z.x, -v.global_transform.basis.z.z).normalized()
	var ahead := (0.4 if close else 1.6) + absf(v.speed) * 0.8
	var room := 0.1 if close else 0.3
	var at := Vector2(v.global_position.x, v.global_position.z) + f * gear * ahead * 0.5
	var nose := Vector2(v.global_position.x, v.global_position.z) + f * _player_length * 0.25
	var found := false
	for o in cars:
		if o.global_position.distance_to(v.global_position) > 25.0 or not o.is_moving_traffic():
			continue
		if o.speed < 1.0 and o.stopped_for > 3.0 and o.aside <= 0.0 and o.turn == null and not o.passing and o.cursor != null and o.cursor.valid() and Vector2(o.heading.x, o.heading.z).dot(f) < -0.7:
			# The queue it turns in beside keeps to its own edge until it is by.
			o.aside_by = _edge_room(o.cursor, o.lane_home, o.half_w)
			o.aside = 25.0
			o.lane_target = o.lane_home + RoadCursor.side * o.aside_by
		var there := Vector2(o.global_position.x, o.global_position.z)
		var o_faces := Vector2(o.heading.x, o.heading.z).normalized()
		# Going back, its nose swings out to the side.
		var beside_nose := gear < 0.0 and boxes_touch(nose, f, Vector2(_player_half_w + (0.25 if close else 0.6), _player_length * 0.25), there, o_faces, Vector2(o.half_w, o.length * 0.5))
		if not beside_nose and ((there - at).dot(f) * gear < 0.0 or not boxes_touch(at, f, Vector2(_player_half_w + room, (_player_length + ahead) * 0.5), there, Vector2(o.heading.x, o.heading.z).normalized(), Vector2(o.half_w, o.length * 0.5))):
			continue
		found = true
		if driver != null and driver.autodrive != null:
			driver.autodrive.beside_turn = signf((there - at).dot(Vector2(-f.y, f.x)))
		if o.back_wait <= 0.0 and o.speed < 1.0 and o.trailer == null:
			o.back_off = 4.0
			o.back_wait = 14.0
	return found


## Whether a vehicle that rolls back has room for it. Whoever stands close behind is asked to do the same.
func room_behind(car: TrafficCar) -> bool:
	var free := true
	for o in cars:
		if o == car or not is_instance_valid(o):
			continue
		var rel := o.global_position - car.global_position
		var behind := -rel.dot(car.heading)
		if behind < 0.0 or absf(rel.dot(Vector3(-car.heading.z, 0.0, car.heading.x))) > car.half_w + o.half_w:
			continue
		if behind - (car.length + o.length) * 0.5 - o.tail < 0.8:
			free = false
			if o.back_wait <= 0.0 and o.is_moving_traffic() and o.trailer == null and o.speed < 1.0 and o.heading.dot(car.heading) > 0.5:
				o.back_off = car.back_off + 0.5
				o.back_wait = car.back_wait
	for b in _player_bodies:
		var rel: Vector3 = b.global_position - car.global_position
		if -rel.dot(car.heading) > 0.0 and rel.length() < (car.length + float(b.spec["length"])) * 0.5 + 1.0:
			free = false
	return free


## How many metres before the line to wait, so that something long on its way into this very road gets round the corner.
func _room_for_long(car: TrafficCar, node_id: Vector3i, line: float) -> float:
	if line < 1.0:
		return 0.0
	# Those on their way through, and those who wait to: whoever stood at the line would keep them out.
	var coming: Array[TrafficCar] = []
	for o in cars:
		if o != car and o.length + o.tail > LONG and o.is_moving_traffic() and o.cursor != null and (o.lock_node == node_id if o.has_lock else (o.waiting and o.cursor.key != car.cursor.key and o.cursor.junction_ahead() == node_id)):
			coming.append(o)
	var back := 0.0
	for h in coming:
		back = _back_from(car, line, back, h.lock_way if h.has_lock else h.next_way(), h.body, h.length, h.half_w)
	if _player_length + _player_tail > LONG and _player_cursor.valid() and _player_cursor.key != car.cursor.key and _player_cursor.junction_ahead() == node_id and _player_cursor.to_junction() < 70.0:
		back = _back_from(car, line, back, _player_way(), driver.autodrive.body(), _player_length, _player_half_w)
	return minf(back, line) # too near already: it stops at once


## The same for one of them, where so much is needed for the others already.
func _back_from(car: TrafficCar, line: float, back: float, way: TurnWay, body: Dictionary, long: float, half_w: float) -> float:
	if way == null or way.to != car.cursor.key or way.to_forward == car.cursor.forward:
		return back
	var stand := car.cursor.copy()
	if not stand.advance(maxf(line - back, 0.1)):
		return back
	var facing := Vector2(stand.tangent().x, stand.tangent().z).normalized()
	var spot := stand.lane_point(car.lane)
	var at := Vector2(spot.x, spot.z)
	var boxes := _sweep(body, long, way)
	var more := back
	while _in_sweep(boxes, half_w, body, at, facing, car):
		more += 2.0
		at -= facing * 2.0
		if more > 20.0:
			return back # no better further back
	return more


## The player's way through the junction it is at or comes to, or null: known only while autodrive has the wheel.
func _player_way() -> TurnWay:
	if driver == null or not driver.autodrive_on:
		return null
	return driver.autodrive.turn if driver.autodrive.turn != null else driver.autodrive.way_ahead()


## Whether somebody waits in the mouth of the road the player's long vehicle turns into, where it needs the room.
func _player_mouth_blocked(node_id: Vector3i) -> bool:
	var way := _player_way() if _player_length + _player_tail > LONG else null
	if way == null:
		return false
	var body: Dictionary = driver.autodrive.body()
	var boxes: Array[Vector2] = []
	for o in cars:
		if not o.waiting or o.has_lock or o.cursor == null or o.cursor.key != way.to or o.cursor.junction_ahead() != node_id:
			continue
		if boxes.is_empty():
			boxes = _sweep(body, _player_length, way)
		if _in_sweep(boxes, _player_half_w, body, Vector2(o.global_position.x, o.global_position.z), Vector2(o.heading.x, o.heading.z).normalized(), o):
			return true
	return false


## Whether anybody on another road, whose way this one would cross, has stood before a junction for longer and could go.
func _somebody_waits(car: TrafficCar, node_id: Vector3i) -> bool:
	for o in cars:
		if o.waiting and o.stopped_for > car.stopped_for + 1.0 and not o.refused in STANDS_BACK and o.cursor != null and o.cursor.key != car.cursor.key and o.cursor.junction_ahead() == node_id and not _ways_apart(car, car.next_way(), o, o.next_way()):
			return true
	return _player_still > car.stopped_for + 1.0 and _player_cursor.valid() and _player_cursor.key != car.cursor.key and _player_cursor.junction_ahead() == node_id and _player_cursor.to_junction() < 45.0


## How far along b its driver is out of the way of whoever takes a, see TurnWay.clear_of().
func _clear_after(a: TurnWay, b: TurnWay, need: float) -> float:
	var key := [a.from, a.to, a.lane_in, b.from, b.to, b.lane_in, roundi(need * 5.0)]
	if not _between.has(key):
		if _between.size() > 1000:
			_between.clear()
		_between[key] = a.clear_of(b, need)
	return _between[key]


## Whether somebody can go through a junction while another is on its way through, without touching: their ways never
## meet, or the other is past the place where they do.
func _ways_apart(car: TrafficCar, a: TurnWay, other: TrafficCar, b: TurnWay) -> bool:
	if a == null or b == null:
		return false
	# Long ones swing out in a turn.
	var need := car.half_w + other.half_w + 0.5 + (1.2 if a.way != 0 and car.length + car.tail > LONG else 0.0) + (1.2 if b.way != 0 and other.length + other.tail > LONG else 0.0)
	var until := _clear_after(a, b, need)
	if until <= 0.0:
		return true
	# Whoever starts from the line takes two seconds to get to the junction: the other drives on meanwhile.
	var soon := other.speed * 2.0 if car.speed < 3.0 and other.speed > 3.0 and other.turn != null else 0.0
	return other.way_gone(b) + soon - float(other.body["back"]) - other.tail > until


## Where lanes come together: [gap, speed, who] for the next one ahead on the other way in, or [].
func _first_at_merge(car: TrafficCar, node_id: Vector3i, near: Array) -> Array:
	var mine := car.cursor.next_road()
	if mine.is_empty():
		return []
	var left := car.cursor.to_junction()
	var here := _lane_beyond(car.cursor, mine)
	var best := []
	for o: TrafficCar in near:
		if o.cursor == null or not o.is_moving_traffic() or o.cursor.key == car.cursor.key or o.cursor.junction_ahead() != node_id:
			continue
		var theirs := o.cursor.next_road()
		if theirs != mine or _lane_beyond(o.cursor, theirs) != here:
			continue
		var ahead := left - o.cursor.to_junction()
		if ahead < 0.0 or (ahead == 0.0 and o.get_instance_id() > car.get_instance_id()):
			continue
		var g := maxf(ahead - (o.length + car.length) * 0.5, 0.6)
		# Far off there is time to open the gap gently.
		g += left * 0.12
		if best.is_empty() or g < float(best[0]):
			best = [g, o.speed, o]
	return best


## The lane that somebody will be in on the road that comes next.
func _lane_beyond(c: RoadCursor, next: Array) -> int:
	var d: Dictionary = world.roads.roads[next[0]]["data"]
	return c.lane_index() if c.kind() == 2 and int(d["kind"]) == 2 else int(d["lanes"]) - 1


## Which lane of a motorway to be in: the one that leads the right way, an inner one to get by somebody
## slower, and otherwise the outer one.
func _choose_lane(car: TrafficCar, near: Array, limit: float, gap: float, gap_speed: float) -> void:
	var c := car.cursor
	var n := c.lanes()
	if n < 2 or c.kind() != 2 or car.passing or car.lane_time < 3.0:
		return
	var now := c.lane_index()
	var want := c.wanted_lane()
	var to := now
	if want >= 0:
		to = now + signi(want - now)
	elif bool(Settings.v("traffic/overtaking")) and now > (1 if n > 2 and float(car.spec["mass"]) > 3500.0 else 0) and gap < car.speed * 3.2 + 14.0 and gap_speed < limit * 0.88 and car.speed > 4.0 and _lane_open(car, near, now - 1, limit):
		car.change_lane(now - 1)
		return
	elif now < n - 1 and car.lane_time > 7.0 and _lane_open(car, near, now + 1, limit):
		to = now + 1
	if to != now and _lane_open(car, near, to, car.speed if want >= 0 else limit):
		car.change_lane(to)


## Room in another lane: nobody level, nobody coming up fast behind, and worth moving to.
func _lane_open(car: TrafficCar, near: Array, to: int, hope: float) -> bool:
	var c := car.cursor
	var s := c.along() * (1.0 if c.forward else -1.0)
	for o: TrafficCar in near:
		if o.cursor == null or o.cursor.key != c.key or o.cursor.forward != c.forward or o.cursor.lane_index() != to:
			continue
		var ahead := o.cursor.along() * (1.0 if c.forward else -1.0) - s
		var room := (o.length + car.length) * 0.5 + 2.0
		if ahead > -room and ahead < room:
			return false
		if ahead < 0.0 and -ahead < room + maxf(o.speed - car.speed, 0.0) * 4.0 + o.speed * 0.5:
			return false
		if ahead > 0.0 and ahead < room + car.speed * 1.6 and o.speed < minf(hope, car.speed + 1.5) * 0.92:
			return false
	if _player_cursor.valid() and _player_cursor.key == c.key and _player_cursor.forward == c.forward and _player_cursor.lane_index() == to:
		var ahead := _player_cursor.along() * (1.0 if c.forward else -1.0) - s
		if absf(ahead) < (_player_length + car.length) * 0.5 + 3.0 + (maxf(player.speed - car.speed, 0.0) * 4.0 if ahead < 0.0 else car.speed * 0.8):
			return false
	return true


func _grant(car: TrafficCar, node_id: Vector3i) -> void:
	var j := _junction(node_id)
	var holders: Array = j["holders"]
	if holders.is_empty():
		j["first"] = clock
	if not holders.has(car):
		holders.append(car)
	j["from"] = car.cursor.key
	j["t"] = clock
	car.lock_from = car.cursor.key
	car.lock_way = car.next_way()
	car.has_lock = true
	car.lock_node = node_id


func release(car: TrafficCar) -> void:
	if not car.has_lock:
		return
	car.has_lock = false
	if junctions.has(car.lock_node):
		(junctions[car.lock_node]["holders"] as Array).erase(car)


## Give way to bigger roads, then to whoever has waited longest. Who joins others that are crossing already does not
## keep those waiting for any longer than they do.
func _must_yield(car: TrafficCar, node_id: Vector3i, joining: bool) -> bool:
	var mine := car.cursor.road_class()
	# A bigger road is worth ten seconds of waiting, so side roads still get a turn.
	var my_rank := car.stopped_for + (2 - mine) * 10.0
	for o in cars:
		if o == car or not o.is_moving_traffic() or o.cursor.key == car.cursor.key or o.cursor.junction_ahead() != node_id:
			continue
		var theirs := o.cursor.road_class()
		if o.waiting and o.refused in STANDS_BACK:
			continue # it would not go if it were let through; letting each other through they would stand for ever
		if joining and o.waiting or _ways_apart(car, car.next_way(), o, o.next_way() if o.cursor.to_junction() < 60.0 else null):
			continue
		if o.waiting:
			var their_rank := o.stopped_for + (2 - theirs) * 10.0
			if their_rank > my_rank + 0.01 or (absf(their_rank - my_rank) <= 0.01 and o.get_instance_id() < car.get_instance_id()):
				return true
		elif theirs < mine and car.stopped_for < 14.0 and o.cursor.to_junction() / maxf(o.speed, 2.0) < 5.0:
			return true
	return false


## Whether the player's autodrive is turning something long round there, forward and back: that takes the whole junction.
func _player_turns_back(node_id: Vector3i) -> bool:
	if driver == null or not driver.autodrive_on:
		return false
	var way: TurnWay = driver.autodrive.turn
	return way != null and way.awkward and way.node == node_id


## The player gets the junction if they are coming up to it at speed.
func _player_claims(node_id: Vector3i, car: TrafficCar, line: float) -> bool:
	# Too late to stop. One that has rolled up to the line and all but stands there still lets a moving player go.
	if line < 1.0 and (line < -1.5 or car.speed > 2.5 or absf(player.speed) < 1.5):
		return false
	var info: Dictionary = world.roads.nodes.get(node_id, {})
	if info.is_empty():
		return false
	if absf(player.speed) < 1.5:
		# Waiting at the line on autodrive: it goes next, if it can go at all.
		return _player_still > 2.0 and _player_still < 40.0 and driver != null and driver.autodrive_on and signal_state(node_id, car.cursor.key) < 0 and _player_cursor.valid() and _player_cursor.key != car.cursor.key and _player_cursor.junction_ahead() == node_id and _player_cursor.to_junction() < float(info.get("radius", 12.0)) + _player_length + 10.0 and _way_out_free(_next_road(driver.autodrive.cursor), node_id, _player_length + _player_tail, player)
	var to_node := _node_pos(info) - player.global_position
	if to_node.length() > 60.0 or to_node.dot(player.linear_velocity) <= 0.0:
		return false
	# Not when the player is simply following this car in.
	return (player.global_position - car.global_position).dot(car.heading) > -2.0 or not _same_way(car)


func _same_way(car: TrafficCar) -> bool:
	return (-player.global_transform.basis.z).dot(car.heading) > 0.5


# --- Traffic lights ---

func signal_state(node_id: Vector3i, approach: Vector3i) -> int:
	if not signals.has(node_id):
		return -1
	var s: Dictionary = signals[node_id]
	var list: Array = s["approaches"]
	var i := list.find(approach)
	if i < 0:
		return -1
	if i != int(s["phase"]) or int(s["stage"]) == 2:
		return SIG_RED
	return SIG_GREEN if int(s["stage"]) == 0 else SIG_AMBER


## True for the moment after an approach has lost its green, when the impatient still go.
func _just_turned_red(node_id: Vector3i, approach: Vector3i) -> bool:
	var s: Dictionary = signals[node_id]
	return int(s["stage"]) == 2 and float(s["t"]) < 1.0 and (s["approaches"] as Array).find(approach) == int(s["phase"])


## Somebody on foot waits to cross this road at the lights: its green ends as if a car waited on another road.
func ask_to_cross(node_id: Vector3i, approach: Vector3i) -> void:
	_asked[[node_id, approach]] = true


## Each set of lights gives one road at a time a green, for as long as cars
## keep coming (within limits), then moves on to the next road with anyone waiting.
func _run_signals(dt: float) -> void:
	var demand := {}
	for c in cars:
		if c.is_moving_traffic():
			var node_id := c.cursor.junction_ahead()
			if signals.has(node_id) and c.cursor.to_junction() < 80.0:
				var k := [node_id, c.cursor.key]
				demand[k] = int(demand.get(k, 0)) + 1
	if _player_cursor.valid() and signals.has(_player_cursor.junction_ahead()) and _player_cursor.to_junction() < 110.0:
		var k := [_player_cursor.junction_ahead(), _player_cursor.key]
		demand[k] = int(demand.get(k, 0)) + 1
	for node_id: Vector3i in signals:
		var s: Dictionary = signals[node_id]
		var list: Array = s["approaches"]
		var phase := int(s["phase"])
		s["t"] = float(s["t"]) + dt
		var t := float(s["t"])
		match int(s["stage"]):
			0:
				var own := int(demand.get([node_id, list[phase]], 0))
				var others := _asked.has([node_id, list[phase]])
				for i in list.size():
					if i != phase and demand.has([node_id, list[i]]):
						others = true
				if others and (t >= MAX_GREEN or (t >= MIN_GREEN and own == 0)):
					s["stage"] = 1
					s["t"] = 0.0
			1:
				if t >= AMBER:
					s["stage"] = 2
					s["t"] = 0.0
			_:
				if t >= ALL_RED:
					var next := (phase + 1) % list.size()
					for step in list.size():
						var i := (phase + 1 + step) % list.size()
						if demand.has([node_id, list[i]]):
							next = i
							break
					s["phase"] = next
					s["stage"] = 0
					s["t"] = 0.0
	_asked.clear()


func _update_signals() -> void:
	var px := player.global_position.x + world.origin_x
	var pz := player.global_position.z + world.origin_z
	_run_signals(0.2)
	for node_id: Vector3i in world.roads.nodes:
		var info: Dictionary = world.roads.nodes[node_id]
		if int(info["control"]) != SIGNALS:
			continue
		var d := Vector2(float(info["x"]) - px, float(info["z"]) - pz).length()
		if d < 1300.0 and not signals.has(node_id):
			var arms := world.roads.roads_at(node_id)
			if arms.size() >= 3 and (world.places == null or world.places.ready_around(float(info["x"]), float(info["z"]), 90.0)):
				_build_signals(node_id, info, arms)
	var drop: Array[Vector3i] = []
	for node_id: Vector3i in signals:
		var s: Dictionary = signals[node_id]
		if not world.roads.nodes.has(node_id) or Vector2(float(s["x"]) - px, float(s["z"]) - pz).length() > 1700.0:
			drop.append(node_id)
			continue
		var list: Array = s["approaches"]
		for i in list.size():
			var state := signal_state(node_id, list[i])
			if state != int(s["shown"][i]):
				s["shown"][i] = state
				var lamps: Array = s["lamps"][i]
				if lamps.is_empty():
					continue
				(lamps[0] as MeshInstance3D).material_override = _lamp_materials["red" if state == SIG_RED else "off"]
				(lamps[1] as MeshInstance3D).material_override = _lamp_materials["amber" if state == SIG_AMBER else "off"]
				(lamps[2] as MeshInstance3D).material_override = _lamp_materials["green" if state == SIG_GREEN else "off"]
	for node_id in drop:
		(signals[node_id]["node"] as Node3D).queue_free()
		signals.erase(node_id)


## Where the lights for those who come in along a road stand: behind the kerb on their side, never in the way into a
## yard. [x, z, the way they drive], or [] where there is no room for them at all.
static func signal_post(d: Dictionary, starts: bool, radius: float, gates: Array) -> Array:
	var long := float(d["length"])
	var per := ((d["y"] as PackedFloat32Array).size() - 1) / long
	for back: float in [4.5, 5.5, 3.5, 6.5, 7.5, 8.5, 9.5, 10.5, 12.0, 14.0]:
		if radius + back > long * 0.5 and back > 4.5:
			continue
		var r := TownPlan.road_at(d, (radius + back if starts else long - radius - back) * per)
		var way := Vector2(float(r["tx"]), float(r["tz"])) * (-1.0 if starts else 1.0)
		var off := RoadCursor.side * (float(d["half_width"]) + float(d.get("park", 0.0)) + 0.45)
		var at := Vector2(float(r["x"]), float(r["z"])) + Vector2(-way.y, way.x) * off
		if not TownPlan.in_gate(gates, at.x, at.y):
			return [at.x, at.y, way]
	return []


func _build_signals(node_id: Vector3i, info: Dictionary, arms: Array) -> void:
	var node := Node3D.new()
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)
	var centre := _node_pos(info)
	node.position = centre
	var approaches: Array = []
	var lamps: Array = []
	var shown: Array = []
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.12, 0.13, 0.13)
	pole_mat.roughness = 0.5
	pole_mat.metallic = 0.6
	var radius := float(info["radius"])
	var gates: Array = []
	for c in world.places._around(float(info["x"]), float(info["z"]), 90.0) if world.places != null else []:
		gates.append_array(TownPlan.gates_of(c))
	for arm: Array in arms:
		var key: Vector3i = arm[0]
		approaches.append(key)
		shown.append(-1)
		var spot := signal_post(world.roads.roads[key]["data"], arm[1], radius, gates)
		if spot.is_empty():
			lamps.append([]) # the others still show whose turn it is
			continue
		var base := Vector3(float(spot[0]) - world.origin_x, 0.0, float(spot[1]) - world.origin_z) # just behind the kerb
		var facing := -Vector3((spot[2] as Vector2).x, 0.0, (spot[2] as Vector2).y) # towards the drivers coming in
		base.y = float(world.gen.surface_at(base.x + world.origin_x, base.z + world.origin_z)[6])
		var post := Node3D.new()
		post.position = base - centre
		post.basis = Basis.looking_at(-facing, Vector3.UP)
		node.add_child(post)
		var pole := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.06
		cyl.bottom_radius = 0.08
		cyl.height = 3.5
		cyl.radial_segments = 10
		pole.mesh = cyl
		pole.material_override = pole_mat
		pole.position.y = 1.75
		post.add_child(pole)
		var head := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.34, 1.0, 0.26)
		head.mesh = box
		head.material_override = pole_mat
		head.position = Vector3(0.0, 3.1, 0.0)
		post.add_child(head)
		var set_of: Array = []
		for k in 3:
			var l := MeshInstance3D.new()
			var disc := SphereMesh.new()
			disc.radius = 0.11
			disc.height = 0.22
			disc.radial_segments = 12
			disc.rings = 6
			l.mesh = disc
			l.scale = Vector3(1.0, 1.0, 0.35)
			l.position = Vector3(0.0, 3.42 - k * 0.32, 0.14)
			l.material_override = _lamp_materials["off"]
			l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			post.add_child(l)
			set_of.append(l)
		var body := StaticBody3D.new()
		body.collision_layer = 4
		body.collision_mask = 0
		var col := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 0.09
		shape.height = 3.5
		col.shape = shape
		col.position.y = 1.75
		body.add_child(col)
		post.add_child(body)
		lamps.append(set_of)
	signals[node_id] = {"node": node, "approaches": approaches, "lamps": lamps, "shown": shown, "phase": absi(hash(node_id)) % approaches.size(), "stage": 0, "t": 0.0, "x": float(info["x"]), "z": float(info["z"])}


# --- The player ---

## For autodrive: [distance, speed] of whatever is in the player's way, or [].
## Also steers autodrive round anything standing in its lane when the other lane is clear.
func obstacle_for(v: Vehicle) -> Array:
	if driver == null or driver.autodrive == null:
		return []
	var auto: Autodrive = driver.autodrive
	var c: RoadCursor = auto.cursor
	if not c.valid():
		return []
	var fwd := -v.global_transform.basis.z
	if _player_pass != null:
		var gone := not is_instance_valid(_player_pass)
		if not gone:
			var rel: Vector3 = (_player_pass as Node3D).global_position - v.global_position
			gone = rel.dot(fwd) < -(_player_length * 0.5 + _player_tail + 8.0) or rel.length() > 70.0
		# It gives up only while it is still behind it. Beside it, it would stand there for good.
		var behind := gone or ((_player_pass as Node3D).global_position - v.global_position).dot(fwd) > _player_length * 0.5 + 6.0
		_player_pass_time = _player_pass_time + get_physics_process_delta_time() if absf(v.speed) < 0.5 and behind else 0.0
		if gone or _player_pass_time > 12.0:
			_player_pass = null
			_player_pass_time = 0.0
			auto.pass_shift = 0.0
	if _player_squeeze != null:
		var by := not is_instance_valid(_player_squeeze) or not c.valid()
		if not by:
			var rel: Vector3 = (_player_squeeze as TrafficCar).global_position - v.global_position
			by = rel.dot(fwd) < -((_player_squeeze as TrafficCar).length + _player_length) * 0.5 - _player_tail or rel.length() > 20.0 + _player_tail
		if by:
			_player_squeeze = null
			if _player_pass == null:
				auto.pass_shift = 0.0
	_ask_for_room(v, auto)
	var shift := auto.pass_shift
	var found := _scan_for_player(v, c, shift)
	var facing := found[2] as TrafficCar
	if facing != null and _player_pass == null and _player_squeeze == null and float(found[0]) < 14.0 and _player_still > 3.0 and facing.stopped_for > 3.0 and facing.trailer == null and facing.is_moving_traffic() and facing.heading.dot(fwd) < -0.2:
		# Nose to nose in a narrow street: keep to the edge, and look whether that will do.
		_player_squeeze = facing
		if auto.on_the_way_to_turn():
			auto.pass_shift = RoadCursor.side * _edge_room(c, c.lane_offset(), _player_half_w)
			shift = auto.pass_shift
		found = _scan_for_player(v, c, shift)
	var best: float = found[0]
	var best_speed: float = found[1]
	var blocker: Object = found[2]
	# Out of its lane with something alongside: keep out and let it by before moving back in.
	var along_dir := c.tangent()
	var right := Vector3(-along_dir.z, 0.0, along_dir.x)
	var lateral := (v.global_position - c.point()).dot(right)
	var move := auto.lane_wanted() + shift - lateral
	auto.hold_lateral = false
	if absf(move) > 1.0 and auto.turn == null:
		for o in cars:
			var rel := o.global_position - v.global_position
			if rel.length_squared() > 400.0:
				continue
			var beside := rel.dot(right)
			if absf(rel.dot(along_dir)) < (o.length + _player_length) * 0.5 + _player_tail + o.tail + 2.0 + maxf(o.speed * o.heading.dot(along_dir) - v.speed, 0.0) * 1.5 and beside * move > 0.0 and absf(beside) < absf(move) + o.half_w + 1.0:
				auto.hold_lateral = true
				if best > 3.0:
					best = 3.0
					best_speed = maxf(0.0, o.speed * o.heading.dot(along_dir))
					blocker = null
	if _player_pass == null and blocker != null and best < 20.0 and absf(v.speed) < 1.0 and _is_blocker(blocker) and c.to_junction() > 70.0:
		_player_wait += 0.1
		if _player_wait > 2.0:
			var across := _way_round(c)
			var other := _scan_for_player(v, c, across)
			if across != 0.0 and (is_inf(float(other[0])) or float(other[0]) > 190.0):
				_player_pass = blocker
				auto.pass_shift = across
				_player_wait = 0.0
				return []
	else:
		_player_wait = 0.0
	if blocker != null and blocker != _player_pass and _is_blocker(blocker):
		best -= 4.0 # hold well back from something standing in the road: room to see past it and pull out
	# Roadworks: wait at the line with everyone else, and go round when it is this side's turn.
	var site: Variant = _works.get(c.key)
	if site != null and site["node"] != null and site["truck"] != null:
		var s := _works_s(site, c.along())
		if c.forward == bool(site["forward"]):
			var line := -WORKS_LINE - s - _player_length * 0.5
			if _player_pass == null and s < -WORKS_LINE + 3.0 and line < v.speed * v.speed / 5.0 + 25.0:
				if int(site["turn"]) == 1 and line < 12.0 and _works_clear(c.key, site) and _works_exit_free(c.key, site):
					_player_pass = site["truck"]
					_player_pass_time = 0.0
					auto.pass_shift = -2.0 * c.lane_offset() * 0.97
					(site["holders"] as Array).append(player)
				else:
					if line < 14.0 and absf(v.speed) < 1.5:
						site["player_wait_at"] = clock
					if line + 5.0 < best:
						best = line + 5.0
						best_speed = 0.0
		elif int(site["turn"]) == 1 or not (site["holders"] as Array).is_empty():
			var line := s - _player_length * 0.5 - WORKS_FAR
			if line > -1.0 and line < 14.0 and absf(v.speed) < 1.5:
				site["player_open_at"] = clock
			if line > -1.0 and line > v.speed * v.speed / 14.0 - 2.0 and line + 5.0 < best:
				best = line + 5.0
				best_speed = 0.0
	# A red light counts as something standing at the stop line.
	var node_id := c.junction_ahead()
	var sig := signal_state(node_id, c.key)
	if sig == SIG_RED or sig == SIG_AMBER:
		var info: Dictionary = world.roads.nodes.get(node_id, {})
		var line := c.to_junction() - float(info.get("radius", 12.0)) - 3.5 - _player_length * 0.5
		if line > -2.0 and line < best and not (sig == SIG_AMBER and line < v.speed * v.speed / 7.0):
			best = line + 5.0
			best_speed = 0.0
	elif sig < 0 and c.to_junction() < 60.0 and _player_still < 40.0:
		var info: Dictionary = world.roads.nodes.get(node_id, {})
		var line := c.to_junction() - float(info.get("radius", 12.0)) - 3.5 - _player_length * 0.5
		if line > 0.0 and line + 5.0 < best and (_player_mouth_blocked(node_id) or _long_crossing(node_id, c.key) or (line > v.speed * v.speed / 8.0 and _crossed(node_id, c)) or not _way_out_free(_next_road(c), node_id, _player_length + _player_tail, player)):
			best = line + 5.0
			best_speed = 0.0
	if is_inf(best):
		return []
	return [best, best_speed]


## How far aside to go round something standing in the lane: over the other side of a road, or into the next lane of a
## motorway. 0 where there is no room.
func _way_round(c: RoadCursor) -> float:
	if c.lanes() > 1:
		return RoadCursor.side * float(c.data()["lane_width"]) * (-1.0 if c.lane_index() > 0 else 1.0)
	return 0.0 if bool(c.data()["one_way"]) else -2.0 * c.lane_offset() * 0.97


## The nearest vehicle on the player's path, with the path moved sideways by shift: [distance, speed, vehicle].
func _scan_for_player(v: Vehicle, c: RoadCursor, shift: float) -> Array:
	var reach := clampf(absf(v.speed) * 3.5 + 20.0, 30.0, 150.0) if shift == 0.0 or _player_pass != null else 200.0
	var here := v.global_position
	var auto: Autodrive = driver.autodrive
	var sweep: Array[Vector2] = []
	var scan: RoadLine = auto.line(shift)
	var prev := scan.p
	var travelled := 0.0
	var best := INF
	var best_speed := 0.0
	var blocker: Object = null
	while travelled < reach and is_inf(best):
		if not scan.step(6.0):
			break
		var p := scan.p
		var t := scan.t
		var seg := Vector2(p.x - prev.x, p.z - prev.z)
		var seg2 := maxf(seg.length_squared(), 0.01)
		var seg_len := sqrt(seg2)
		for o in cars:
			if here.distance_squared_to(o.global_position) > (reach + 20.0) * (reach + 20.0):
				continue
			var g := _on_path(prev, seg, seg2, seg_len, t, o.global_position, o.heading, o.speed, o.half_w, o.length * 0.5, _player_half_w + 0.3)
			if g >= 0.0 and o == _player_squeeze and o.speed < 1.0:
				if auto.turn != null and auto.turn.inside(auto._turn_s):
					# In a junction only the true way of its body tells, above all for something long.
					if sweep.is_empty():
						sweep = _sweep(auto.body(), _player_length, auto.turn, auto._turn_s)
					if not _in_sweep(sweep, _player_half_w, auto.body(), Vector2(o.global_position.x, o.global_position.z), Vector2(o.heading.x, o.heading.z).normalized(), o):
						g = -1.0
				elif not _brushes(Vector2(_player_half_w, _player_length), prev, p, t, o.global_position, o.heading, Vector2(o.half_w, o.length)):
					g = -1.0
			if g >= 0.0:
				g = travelled + g * seg_len - (o.length + _player_length) * 0.5
				if g < best:
					best = g
					best_speed = maxf(0.0, o.heading.dot(t) * o.speed)
					blocker = o
			if o.trailer != null:
				g = _on_path(prev, seg, seg2, seg_len, t, o.trailer.global_position, o.trailer.way(), o.speed, o.half_w, o.trailer.length * 0.5, _player_half_w + 0.3)
				if g >= 0.0:
					g = travelled + g * seg_len - (o.trailer.length + _player_length) * 0.5
					if g < best:
						best = g
						best_speed = maxf(0.0, o.trailer.way().dot(t) * o.speed)
						blocker = o
		prev = p
		travelled += 6.0
	return [best, best_speed, blocker]


func _on_player_touch(body: Node) -> void:
	var car := (body as TrafficTrailer).car if body is TrafficTrailer else body as TrafficCar
	if car == null or car.state == TrafficCar.State.WRECKED:
		return
	var rel := (player.linear_velocity - car.heading * car.speed).length()
	if rel > 2.2:
		if chatty:
			print("  touched at t=%.0f: %s at %.0f km/h, player at %.0f km/h" % [clock, car.spec_id, car.speed * 3.6, player.speed * 3.6])
		car.wreck()
		stats["wrecks"] += 1


## Horn or flashed lights: the car just ahead keeps to the edge to let the player by.
func _ask_to_move_over() -> void:
	_react_wait = 1.5
	if not bool(Settings.v("traffic/react")):
		return
	var fwd := -player.global_transform.basis.z
	var best: TrafficCar = null
	var best_d := 45.0
	for c in cars:
		if c.state != TrafficCar.State.DRIVING or c.heading.dot(fwd) < 0.6:
			continue
		var rel := c.global_position - player.global_position
		var ahead := rel.dot(fwd)
		if ahead > 2.0 and ahead < best_d and absf(rel.cross(fwd).y) < 3.5:
			best = c
			best_d = ahead
	if best != null and not best.passing:
		best.aside = 8.0
		best.aside_by = 1.1
		best.lane_target = best.lane_home + RoadCursor.side * 1.1


# --- Who is on the road ---

func _target_count() -> int:
	var density := float(Settings.v("traffic/density"))
	var n := density * 34.0
	if bool(Settings.v("traffic/adapt_to_time")) and world.atmosphere != null:
		var h := float(world.atmosphere.time_hours)
		if h < 5.0 or h >= 22.5:
			n *= 0.3
		elif (h >= 7.0 and h < 9.2) or (h >= 16.4 and h < 18.6):
			n *= 1.5
		elif h < 6.5 or h >= 20.5:
			n *= 0.6
	n *= 1.0 - 0.4 * float(world.snow_cover)
	if bool(Settings.v("traffic/adapt_to_place")) and _player_cursor.valid():
		var cls := _player_cursor.road_class()
		if _in_town:
			n *= 1.7 if GraphicsControl.level() > 0 else 1.2
		else:
			n *= 0.45 if cls == 2 else (1.15 if cls == 0 else 0.85)
	return mini(int(round(n)), MAX_CARS)


func _manage() -> void:
	var ppos := player.global_position
	var town := _in_town
	var far := 760.0 + absf(player.speed) * 4.0
	if town:
		far = 520.0 # a town is full of roads: keep its traffic where it can be met
	for i in range(cars.size() - 1, -1, -1):
		var c := cars[i]
		if not c.temporary:
			continue
		var d := c.global_position.distance_to(ppos)
		stats["longest_stop"] = maxf(float(stats["longest_stop"]), c.stopped_for if c.is_moving_traffic() and not c.waiting and not c.works_wait else 0.0)
		if c.state == TrafficCar.State.WRECKED:
			if d > 330.0 or (c.wreck_time > 150.0 and d > 140.0):
				remove(c)
			elif c.rest_time > 10.0 and (d > 14.0 or (d > c.length * 0.56 + _player_length * 0.56 + _player_tail + 0.4 and absf(player.speed) < 2.0)) and c.try_recover():
				pass
			elif c.rest_time > 45.0 and c.wreck_time > 60.0 and (d > 60.0 or absf(player.speed) < 0.5):
				remove(c) # on its roof or off in a field: cleared away
		elif (d > far and (d > SIGHT or _out_of_sight(c.global_position))) or (c.cursor != null and not c.cursor.valid()):
			remove(c)
			stats["removed_far"] += 1
		elif c.is_moving_traffic() and not c.works_wait and c.stopped_for > 60.0 and d > 80.0 and _out_of_sight(c.global_position) and signal_state(c.cursor.junction_ahead(), c.cursor.key) < 0:
			remove(c)
			stats["removed_stuck"] += 1
	var heading := -player.global_transform.basis.z
	if _player_cursor.seat(ppos, heading, 60.0):
		_player_cursor.take_lane()
	_in_town = _player_cursor.valid() and (_player_cursor.built_up() or _town_ahead())
	_judge_player(ppos, heading)
	var want := _target_count()
	var have := moving_count()
	for k in 12 if filling else 3:
		if have >= want:
			break
		_count_ahead()
		if _spawn_one(ppos, heading):
			have += 1
	_update_lamps(ppos)
	_update_roadworks(ppos)


func _spawn_one(ppos: Vector3, heading: Vector3) -> bool:
	var c := RoadCursor.new()
	c.roads = world.roads
	var town := _in_town
	var reach := 300.0 if town else 740.0
	var near_limit := 250.0 + absf(player.speed) * 4.0
	if filling:
		near_limit = 45.0
	elif town:
		near_limit = 100.0 # out of sight, that is far enough
	if _debug_near:
		near_limit = 45.0
	var behind := false
	var how := _rng.randf()
	if town and _cars_ahead > (10 if _target_count() < 40 else 7):
		how = 1.0 # the player's own road is full enough: more would only stand in a queue
	if town and how > 0.55 and how < 0.85 and _player_cursor.valid():
		if not _from_the_side(c):
			return false
	elif how < 0.65 and _player_cursor.valid():
		c.key = _player_cursor.key
		c.forward = _player_cursor.forward
		c.idx = _player_cursor.idx
		c.choices = {}
		c.wander = 0.15 if town else 0.4
		c.seed_value = _rng.randi()
		if _rng.randf() < (0.08 if town else 0.15):
			behind = true
			c.forward = not c.forward
			if not c.advance(_rng.randf_range(150.0, 380.0)):
				return false
			c.forward = not c.forward
		else:
			# Behind the loading screen most of them close by, where the player will look first.
			var away := _rng.randf()
			if not c.advance(near_limit + (away * away if filling else away) * ((300.0 if filling else 450.0) - near_limit if town else 380.0)):
				return false
			if _rng.randf() < float(Settings.v("traffic/oncoming")):
				c.forward = not c.forward
		c.choices = {}
	else:
		# Any road near a spot somewhere round about.
		var way := Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(70.0 if town else near_limit, reach)
		if not c.seat(ppos + Vector3(way.x, 0.0, way.y), Vector3(way.y, 0.0, way.x) * (1.0 if _rng.randf() < 0.5 else -1.0), 70.0):
			return false
		c.seed_value = _rng.randi()
	if not c.valid() or c.to_junction() < (24.0 if town else 50.0) or c.length() - c.to_junction() < (34.0 if town else 30.0):
		return false
	if town and int(c.data()["rank"]) == 4 and _rng.randf() < 0.6:
		return false # little goes on in the lanes
	if bool(c.data()["one_way"]):
		c.forward = RoadCursor.side > 0.0
	c.lane = _rng.randi() % c.lanes() if c.kind() == 2 else -1
	var lane := c.lane_offset()
	var p := c.lane_point(lane)
	var d := p.distance_to(ppos)
	if d > 740.0 or (behind and d < 120.0) or (filling and d < near_limit * 0.85):
		return false
	# While someone is watching, only where they cannot see it: round a corner, over a hill, or very far off.
	if not filling and not _debug_near and (d < 70.0 or (d < SIGHT and not _out_of_sight(p, c.tangent()))):
		return false
	# Not where the player is looking from close by.
	if not behind and not town and d < near_limit * 1.3 and (p - ppos).normalized().dot(heading) < -0.2 and d < 200.0:
		return false
	for o in cars:
		if o.global_position.distance_squared_to(p) < (900.0 if o.is_moving_traffic() else 36.0):
			return false
	var trucks := float(Settings.v("traffic/trucks"))
	var variety := float(Settings.v("traffic/variety"))
	var r := _rng.randf()
	var id := "hatchback"
	var heavy := VehicleSpecs.traffic_pick(_rng.randf(), r < trucks, c.built_up())
	if heavy in ["bus", "lorry"] and not RoadCursor.fits_long(c.data()):
		heavy = ""
	if heavy != "":
		id = heavy
	elif r < trucks:
		id = "truck"
	elif r < trucks + 0.14 * variety:
		id = "pickup"
	elif r < trucks + (0.14 + 0.1) * variety:
		id = "coupe"
	elif r < trucks + (0.14 + 0.1 + 0.03) * variety:
		id = "supercar"
	else:
		var q := _rng.randf()
		if q < 0.33:
			id = "sedan_ev"
		elif q < 0.33 + 0.34 * variety:
			id = "suv"
		elif q < 0.33 + 0.40 * variety:
			id = "muscle"
	var colour: Color = TRUCK_COLOURS[_rng.randi() % TRUCK_COLOURS.size()] if id == "truck" else COLOURS[_rng.randi() % COLOURS.size()]
	var own := VehicleSpecs.traffic_colour(id, _rng.randf())
	if own.a > 0.0:
		colour = own
	var car := TrafficCar.new()
	car.setup(self, id, colour, bool(Settings.v("traffic/collisions")))
	car.cursor = c
	if float(car.spec["mass"]) > 3500.0:
		c.lane = -1
	c.wander = 0.4 if town else 0.55
	c.long = car.trailer != null or car.length > 8.0
	if c.long:
		for to: Array in c.choices.values():
			if not world.roads.roads.has(to[0]) or not RoadCursor.fits_long(world.roads.roads[to[0]]["data"]):
				c.choices = {}
				break
	c.seed_value = _rng.randi()
	var aggression := float(Settings.v("traffic/aggression"))
	car.bold = clampf(aggression + _rng.randf_range(-0.2, 0.2) * variety, 0.0, 1.0)
	car.lawful = _rng.randf() < float(Settings.v("traffic/law_abiding"))
	car.cruise = clampf(0.86 + 0.12 * _rng.randf() * variety + 0.14 * car.bold, 0.7, 1.2)
	car.headway = lerpf(1.7, 0.7, car.bold)
	car.push = lerpf(1.3, 2.9, car.bold) * (0.55 if float(car.spec["mass"]) > 3500.0 else 1.0)
	car.ease = lerpf(2.2, 4.0, car.bold)
	lane = car._lane()
	car.lane = lane
	car.lane_home = lane
	car.lane_target = lane
	add_child(car)
	Fades.arrive.call_deferred(car, 1.0)
	cars.append(car)
	stats["spawned"] += 1
	# Now and then one has broken down at the side of the road.
	if _rng.randf() < float(Settings.v("traffic/breakdowns")) * 0.12 and not c.built_up() and may_break_down(c, car):
		var edge := RoadCursor.side * (c.half_width() + 0.7)
		var q := c.lane_point(edge)
		q.y = float(world.gen.surface_at(q.x + world.origin_x, q.z + world.origin_z)[6])
		car.park(q + Vector3(world.origin_x, 0.0, world.origin_z), Basis.looking_at(c.tangent(), Vector3.UP), Vector3(world.origin_x, 0.0, world.origin_z), true)
		car.hazard = true
		return true
	_look_ahead(car)
	car.speed = minf(car.allowed, c.speed_limit() / 3.6) * 0.85
	# As fast as it can still stop in time, and no slower: whoever comes up behind does not expect it to stand there.
	if not is_inf(car.lead_gap):
		car.speed = minf(car.speed, sqrt(car.lead_speed * car.lead_speed + car.ease * maxf(car.lead_gap - 5.0, 0.0)))
	if not is_inf(car.stop_gap):
		car.speed = minf(car.speed, sqrt(car.ease * maxf(car.stop_gap - 2.0, 0.0)))
	car.snap()
	return true


## Whether the others can get past a vehicle that stands broken down here. They need the other lane for it: away from
## junctions, where nobody goes over to it, and with nothing else that stands in the road near by. One on each side
## would leave two queues waiting for each other for ever.
func may_break_down(c: RoadCursor, car: TrafficCar = null) -> bool:
	var before := c.along() if c.forward else c.length() - c.along()
	if c.to_junction() < 140.0 or before < 140.0 or c.on_bridge() or c.road_class() == 2 or bool(c.data()["one_way"]):
		return false
	var p := c.point()
	for o in cars:
		if o != car and not o.is_moving_traffic() and o.global_position.distance_to(p) < 420.0:
			return false
	for key: Vector3i in _works:
		if _works[key] != null and Vector2(float(_works[key]["x"]) - world.origin_x - p.x, float(_works[key]["z"]) - world.origin_z - p.z).length() < 420.0:
			return false
	return true


## How many drive on the next 450 metres of the player's road.
func _count_ahead() -> void:
	_cars_ahead = 0
	if not _in_town or not _player_cursor.valid():
		return
	var path := _player_cursor.copy()
	path.wander = 0.0
	path.choices = {}
	var ahead := {}
	var left := 450.0
	while left > 0.0:
		ahead[path.key] = true
		var room := path.to_junction() + 0.5
		left -= room
		if left > 0.0 and not path.advance(room):
			break
	var here := player.global_position
	var heading := -player.global_transform.basis.z
	for c in cars:
		if c.is_moving_traffic() and c.cursor != null and ahead.has(c.cursor.key):
			var to := c.global_position - here
			if to.length() < 450.0 and to.dot(heading) > 0.0:
				_cars_ahead += 1


## Puts a cursor in a side street of the road the player is on, some junctions ahead, about to turn into that road.
## That is how the streets of a town fill: long straight ones offer no other place that is out of sight.
func _from_the_side(c: RoadCursor) -> bool:
	var path := _player_cursor.copy()
	path.wander = 0.15
	path.choices = {}
	path.seed_value = _rng.randi()
	if not path.advance(_rng.randf_range(0.0, 400.0)):
		return false
	var node_id := path.junction_ahead()
	var on := _next_road(path)
	var sides: Array = []
	for o: Array in world.roads.roads_at(node_id):
		if o[0] != path.key and (on.is_empty() or o[0] != on[0]) and not bool(world.roads.roads[o[0]]["data"]["one_way"]):
			sides.append(o)
	if sides.is_empty():
		return false
	var from: Array = sides[_rng.randi() % sides.size()]
	c.key = from[0]
	c.forward = not bool(from[1])
	c.seed_value = _rng.randi()
	var back := _rng.randf_range(30.0, 90.0)
	if back > c.length() - 34.0:
		return false
	c.set_along(c.length() - back if c.forward else back)
	# Most of them turn towards the player.
	if (_rng.randf() < 0.65 or on.is_empty()) and not bool(path.data()["one_way"]):
		c.choices = {node_id: [path.key, not path.forward]}
	elif not on.is_empty():
		c.choices = {node_id: [on[0], on[1]]}
	return true


## Whether the way ahead leads into a town. Its streets fill before the player gets there.
func _town_ahead() -> bool:
	var c := _player_cursor.copy()
	c.wander = 0.0
	c.choices = {}
	for k in 3:
		if not c.advance(120.0):
			return false
		if c.built_up():
			return true
	return false


## Whether houses or a hill hide a car at a spot from where the player is looking: both ends of it and its roof, also
## from the driver's seat, for a corner that hides it from one place may not from another a step away.
func _out_of_sight(p: Vector3, along: Vector3 = Vector3.ZERO) -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return true
	var eye := camera.global_position
	if (p - eye).dot(-camera.global_transform.basis.z) < -5.0:
		return true
	var space := get_world_3d().direct_space_state
	for from: Vector3 in [eye, player.global_position + Vector3(0.0, 1.5, 0.0)]:
		for at: Vector3 in [p + Vector3(0.0, 1.8, 0.0), p + Vector3(0.0, 0.6, 0.0), p + along * 4.0 + Vector3(0.0, 1.0, 0.0), p - along * 4.0 + Vector3(0.0, 1.0, 0.0)]:
			if space.intersect_ray(PhysicsRayQueryParameters3D.create(from, at, 1 | 4)).is_empty():
				return false
	return true


## Headlights on in the dark; the closest few also light the road.
func _update_lamps(ppos: Vector3) -> void:
	# Lights on in the dark, and in rain or fog as careful drivers do.
	var dark: bool = world.atmosphere != null and (world.atmosphere.is_dark() or float(world.atmosphere.rain) > 0.35 or float(world.atmosphere.fog) > 0.45)
	if dark != _dark:
		_dark = dark
		VehicleModel.light_material("headlight").emission_energy_multiplier = 5.0 if dark else 0.0
		VehicleModel.light_material("taillight").emission_energy_multiplier = 1.2 if dark else 0.0
	if dark:
		var glow := VehicleModel.glow_material()
		glow.set_shader_parameter("power", lerpf(0.35, 1.0, Headlamps.strength))
		glow.set_shader_parameter("mist", world.atmosphere.env.fog_density)
	for c in cars:
		c.show_glow(dark and c.is_moving_traffic())
	VehicleModel.light_material("blink").emission_energy_multiplier = 7.0 if fmod(clock, 0.72) < 0.36 else 0.0
	var budget := (2 if GraphicsControl.level() == 0 else 5) if dark and Headlamps.strength > 0.15 else 0 # by day they only glow
	var order: Array = []
	if dark:
		for c in cars:
			if c.is_moving_traffic():
				order.append([c.global_position.distance_squared_to(ppos), c])
		order.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var lit := {}
	for i in mini(budget, order.size()):
		if float(order[i][0]) < 32400.0:
			lit[order[i][1]] = true
	for c in cars:
		var want: bool = lit.has(c)
		if want and c.lamp == null:
			var lamp := SpotLight3D.new()
			lamp.position = Vector3(0.0, 0.7, -c.length * 0.5 + 0.1)
			Headlamps.dip(lamp, 0.8, false) # both lamps in one, dipped like the player's
			lamp.spot_range = 60.0
			# It has no shadow, so from behind it would shine through the player's vehicle into the cabin.
			lamp.light_cull_mask = 0xFFFFFFFF & ~(1 << (CarProbe.CAR_LAYER - 1))
			c.add_child(lamp)
			c.lamp = lamp
		if c.lamp != null:
			c.lamp.visible = want
			if want:
				Headlamps.refresh(c.lamp)
