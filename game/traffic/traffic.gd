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
const GREEN := 9.5
const AMBER := 2.5
const PHASE := 14.0
const SIG_GREEN := 0
const SIG_AMBER := 1
const SIG_RED := 2
const COLOURS := [Color(0.82, 0.83, 0.84), Color(0.55, 0.57, 0.6), Color(0.2, 0.21, 0.23), Color(0.03, 0.03, 0.035), Color(0.07, 0.16, 0.36), Color(0.5, 0.05, 0.05), Color(0.1, 0.2, 0.14), Color(0.55, 0.5, 0.4), Color(0.75, 0.55, 0.06), Color(0.3, 0.4, 0.5)]
const TRUCK_COLOURS := [Color(0.85, 0.85, 0.83), Color(0.8, 0.6, 0.08), Color(0.1, 0.25, 0.5), Color(0.5, 0.08, 0.06)]

var world: World
var player: Vehicle
var driver: PlayerDriver
var cars: Array[TrafficCar] = []
var junctions := {} # cell -> who is crossing
var signals := {} # cell -> lights at that junction
var clock := 0.0
var stats := {"spawned": 0, "removed_far": 0, "removed_stuck": 0, "wrecks": 0, "longest_stop": 0.0, "passed_junctions": 0}
var _rng := RandomNumberGenerator.new()
var _manage_timer := 0.5
var _signal_timer := 0.0
var _scan_index := 0
var _player_cursor := RoadCursor.new()
var _player_length := 4.4
var _last_flash := -10.0
var _react_wait := 0.0
var _dark := false
var _lamp_materials := {}
var _debug_near := false


func _ready() -> void:
	_rng.seed = 90210
	_player_cursor.roads = world.roads
	if Args.has("traffic"):
		apply_preset(Args.text("traffic", "realistic"))
	_debug_near = Args.has("traffic-near")
	RoadCursor.side = -1.0 if String(Settings.v("traffic/side")) == "left" else 1.0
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
		if not v.body_entered.is_connected(_on_player_touch):
			v.body_entered.connect(_on_player_touch)
	if d != null and d.autodrive != null:
		d.autodrive.obstacle_ahead = obstacle_for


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
	for cell: Vector2i in signals:
		var node: Node3D = signals[cell]["node"]
		node.position += delta


func clear() -> void:
	for c in cars:
		c.queue_free()
	cars.clear()
	junctions.clear()


func remove(car: TrafficCar) -> void:
	release(car)
	cars.erase(car)
	car.queue_free()


func moving_count() -> int:
	var n := 0
	for c in cars:
		if c.temporary:
			n += 1
	return n


func _physics_process(dt: float) -> void:
	if player == null or not is_instance_valid(player):
		return
	clock += dt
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
	_react_wait -= dt
	if Controls.horn and _react_wait <= 0.0:
		_ask_to_move_over()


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
	var weather := 1.0 - 0.12 * wet * (1.0 - snow) - 0.4 * snow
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
	var scan := c.copy()
	var start_key := scan.key
	var prev_t := scan.tangent()
	var prev_p := scan.lane_point(car.lane)
	var travelled := 0.0
	var allowed := limit
	var gap := INF
	var gap_speed := 0.0
	var lead: Object = null
	var step := 6.0
	while travelled < reach:
		var before := scan.key
		if not scan.advance(step):
			break
		var off := car.lane if scan.key == start_key else scan.lane_offset() + (car.lane - car.lane_home)
		var p := scan.lane_point(off)
		var t := scan.tangent()
		var turn := prev_t.angle_to(t)
		var v_here := limit
		if turn > 0.004:
			v_here = minf(v_here, sqrt(a_lat * step / turn))
		if scan.key != before:
			v_here = minf(v_here, 8.0 + 3.0 * car.bold)
		allowed = minf(allowed, sqrt(v_here * v_here + 2.0 * car.ease * travelled))
		if lead == null:
			var seg := Vector2(p.x - prev_p.x, p.z - prev_p.z)
			var seg2 := maxf(seg.length_squared(), 0.01)
			var seg_len := sqrt(seg2)
			for o: TrafficCar in near:
				var g := _on_path(prev_p, seg, seg2, seg_len, t, o.global_position, o.heading, o.speed, car.passing)
				if g >= 0.0:
					g = travelled + g * step - (o.length + car.length) * 0.5
					if g < gap:
						gap = g
						gap_speed = maxf(0.0, o.heading.dot(t) * o.speed)
						lead = o
			if player_near:
				var pf := -player.global_transform.basis.z
				var g := _on_path(prev_p, seg, seg2, seg_len, t, player.global_position, pf, absf(player.speed), car.passing)
				if g >= 0.0:
					g = travelled + g * step - (_player_length + car.length) * 0.5
					if g < gap:
						gap = g
						gap_speed = maxf(0.0, player.linear_velocity.dot(t))
						lead = player
		travelled += step
		prev_p = p
		prev_t = t

	# The junction ahead: wait at the line unless it is ours to cross.
	var jd := c.to_junction()
	var cell := c.junction_ahead()
	var stop_gap := INF
	car.waiting = false
	if car.has_lock and car.lock_cell != cell:
		var info: Dictionary = world.roads.nodes.get(car.lock_cell, {})
		if info.is_empty() or _node_pos(info).distance_to(here) > float(info.get("radius", 12.0)) + 6.0:
			release(car)
			stats["passed_junctions"] += 1
	if not (car.has_lock and car.lock_cell == cell):
		var info: Dictionary = world.roads.nodes.get(cell, {})
		var line := jd - float(info.get("radius", 12.0)) - 3.5 - car.length * 0.5
		var need := car.speed * car.speed / (2.0 * car.ease) + 10.0 + car.speed
		if line < need:
			if line < -1.5 or _request(car, cell, line):
				_grant(car, cell)
			else:
				stop_gap = maxf(line, 0.0)
				car.waiting = true

	# Stuck behind something that is not going to move: go round it if the other lane is clear.
	if car.passing:
		var done := not is_instance_valid(car.pass_obj)
		if not done:
			var rel: Vector3 = (car.pass_obj as Node3D).global_position - here
			done = rel.dot(car.heading) < -(car.length * 0.5 + 7.0) or rel.length() > 60.0
		if done:
			car.passing = false
			car.pass_obj = null
			car.lane_target = car.lane_home
	elif lead != null and gap < 14.0 and car.stopped_for > 3.5 and not car.waiting and jd > 70.0 and bool(Settings.v("traffic/overtaking")) and _is_blocker(lead):
		if _lane_clear(car, -car.lane_home, 120.0):
			car.passing = true
			car.pass_obj = lead
			car.lane_target = -car.lane_home * 0.95
	car.allowed = allowed
	car.lead = lead
	car.lead_gap = gap
	car.lead_speed = gap_speed
	car.stop_gap = stop_gap


## How far along a stretch of path (0..1) something sits, or -1 if it is not in the way.
func _on_path(from: Vector3, seg: Vector2, seg2: float, seg_len: float, dir: Vector3, pos: Vector3, heading: Vector3, speed: float, ignore_oncoming: bool) -> float:
	var rel := Vector2(pos.x - from.x, pos.z - from.z)
	var u := rel.dot(seg) / seg2
	if u < 0.0 or u > 1.0:
		return -1.0
	var oncoming := heading.dot(dir) < -0.4
	if oncoming and ignore_oncoming:
		return -1.0
	var room := 1.45 if oncoming and speed > 1.0 else 2.15
	if absf(rel.x * seg.y - rel.y * seg.x) / seg_len > room:
		return -1.0
	return u


func _is_blocker(o: Object) -> bool:
	if o == player:
		return absf(player.speed) < 1.0
	var c := o as TrafficCar
	return c != null and (c.state == TrafficCar.State.WRECKED or c.state == TrafficCar.State.PARKED)


func _lane_clear(car: TrafficCar, offset: float, reach: float) -> bool:
	var scan := car.cursor.copy()
	var here := car.global_position
	var prev := scan.lane_point(offset)
	var travelled := 0.0
	while travelled < reach:
		if not scan.advance(8.0):
			return false
		if scan.key != car.cursor.key:
			return false # never across a junction
		var p := scan.lane_point(offset)
		var seg := Vector2(p.x - prev.x, p.z - prev.z)
		var seg2 := maxf(seg.length_squared(), 0.01)
		var seg_len := sqrt(seg2)
		var t := scan.tangent()
		for o in cars:
			if o != car and o != car.lead and here.distance_squared_to(o.global_position) < 25600.0:
				if _on_path(prev, seg, seg2, seg_len, t, o.global_position, t, 0.0, false) >= 0.0:
					return false
		if _on_path(prev, seg, seg2, seg_len, t, player.global_position, t, 0.0, false) >= 0.0 and car.lead != player:
			return false
		prev = p
		travelled += 8.0
	return true


# --- Junctions ---

func _node_pos(info: Dictionary) -> Vector3:
	return Vector3(float(info["x"]) - world.origin_x, float(info["y"]), float(info["z"]) - world.origin_z)


func _junction(cell: Vector2i) -> Dictionary:
	if not junctions.has(cell):
		junctions[cell] = {"holders": [], "from": Vector3i.ZERO, "t": 0.0, "first": 0.0}
	return junctions[cell]


func _request(car: TrafficCar, cell: Vector2i, line: float) -> bool:
	var j := _junction(cell)
	var holders: Array = j["holders"]
	for i in range(holders.size() - 1, -1, -1):
		var h: TrafficCar = holders[i]
		if not is_instance_valid(h) or not h.has_lock or h.lock_cell != cell:
			holders.remove_at(i)
	if not holders.is_empty() and clock - float(j["t"]) > 25.0:
		for h: TrafficCar in holders:
			h.has_lock = false
		holders.clear()
	var sig := signal_state(cell, car.cursor.key)
	if sig == SIG_RED and (car.lawful or _red_for(cell) > 1.2):
		return false
	if sig == SIG_AMBER and line > car.speed * car.speed / 6.0:
		return false
	if _player_claims(cell, car, line):
		return false
	if not holders.is_empty():
		# Others from the same road may follow the first across, but not for ever.
		return j["from"] == car.cursor.key and clock - float(j["first"]) < 8.0
	if sig < 0 and _must_yield(car, cell):
		return false
	return true


func _grant(car: TrafficCar, cell: Vector2i) -> void:
	var j := _junction(cell)
	var holders: Array = j["holders"]
	if holders.is_empty():
		j["first"] = clock
	if not holders.has(car):
		holders.append(car)
	j["from"] = car.cursor.key
	j["t"] = clock
	car.has_lock = true
	car.lock_cell = cell


func release(car: TrafficCar) -> void:
	if not car.has_lock:
		return
	car.has_lock = false
	if junctions.has(car.lock_cell):
		(junctions[car.lock_cell]["holders"] as Array).erase(car)


## Give way to bigger roads, then to whoever has waited longest.
func _must_yield(car: TrafficCar, cell: Vector2i) -> bool:
	var mine := car.cursor.road_class()
	# A bigger road is worth ten seconds of waiting, so side roads still get a turn.
	var my_rank := car.stopped_for + (2 - mine) * 10.0
	for o in cars:
		if o == car or not o.is_moving_traffic() or o.cursor.key == car.cursor.key or o.cursor.junction_ahead() != cell:
			continue
		var theirs := o.cursor.road_class()
		if o.waiting:
			var their_rank := o.stopped_for + (2 - theirs) * 10.0
			if their_rank > my_rank + 0.01 or (absf(their_rank - my_rank) <= 0.01 and o.get_instance_id() < car.get_instance_id()):
				return true
		elif theirs < mine and car.stopped_for < 14.0 and o.cursor.to_junction() / maxf(o.speed, 2.0) < 5.0:
			return true
	return false


## The player gets the junction if they are coming up to it at speed.
func _player_claims(cell: Vector2i, car: TrafficCar, line: float) -> bool:
	if line < 1.0 or absf(player.speed) < 1.5:
		return false
	var info: Dictionary = world.roads.nodes.get(cell, {})
	if info.is_empty():
		return false
	var to_node := _node_pos(info) - player.global_position
	if to_node.length() > 60.0 or to_node.dot(player.linear_velocity) <= 0.0:
		return false
	# Not when the player is simply following this car in.
	return (player.global_position - car.global_position).dot(car.heading) > -2.0 or not _same_way(car)


func _same_way(car: TrafficCar) -> bool:
	return (-player.global_transform.basis.z).dot(car.heading) > 0.5


# --- Traffic lights ---

func signal_state(cell: Vector2i, approach: Vector3i) -> int:
	if not signals.has(cell):
		return -1
	var s: Dictionary = signals[cell]
	var list: Array = s["approaches"]
	var i := list.find(approach)
	if i < 0:
		return -1
	var t := fposmod(clock + float(s["offset"]), list.size() * PHASE)
	if int(t / PHASE) != i:
		return SIG_RED
	var tp := t - int(t / PHASE) * PHASE
	return SIG_GREEN if tp < GREEN else (SIG_AMBER if tp < GREEN + AMBER else SIG_RED)


## Seconds since the lights at a junction last changed to all red.
func _red_for(cell: Vector2i) -> float:
	var s: Dictionary = signals[cell]
	var tp := fposmod(clock + float(s["offset"]), PHASE)
	return tp - GREEN - AMBER if tp > GREEN + AMBER else tp + PHASE - GREEN - AMBER


func _update_signals() -> void:
	var px := player.global_position.x + world.origin_x
	var pz := player.global_position.z + world.origin_z
	for cell: Vector2i in world.roads.nodes:
		var info: Dictionary = world.roads.nodes[cell]
		if not info.get("exists", false) or int(info["type"]) < 2 or int(info["type"]) > 3:
			continue
		var d := Vector2(float(info["x"]) - px, float(info["z"]) - pz).length()
		if d < 1300.0 and not signals.has(cell):
			var arms := world.roads.roads_at(cell)
			if arms.size() >= 3:
				_build_signals(cell, info, arms)
	var drop: Array[Vector2i] = []
	for cell: Vector2i in signals:
		var s: Dictionary = signals[cell]
		if not world.roads.nodes.has(cell) or Vector2(float(s["x"]) - px, float(s["z"]) - pz).length() > 1700.0:
			drop.append(cell)
			continue
		var list: Array = s["approaches"]
		for i in list.size():
			var state := signal_state(cell, list[i])
			if state != int(s["shown"][i]):
				s["shown"][i] = state
				var lamps: Array = s["lamps"][i]
				(lamps[0] as MeshInstance3D).material_override = _lamp_materials["red" if state == SIG_RED else "off"]
				(lamps[1] as MeshInstance3D).material_override = _lamp_materials["amber" if state == SIG_AMBER else "off"]
				(lamps[2] as MeshInstance3D).material_override = _lamp_materials["green" if state == SIG_GREEN else "off"]
	for cell in drop:
		(signals[cell]["node"] as Node3D).queue_free()
		signals.erase(cell)


func _build_signals(cell: Vector2i, info: Dictionary, arms: Array) -> void:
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
	for arm: Array in arms:
		var key: Vector3i = arm[0]
		var probe := RoadCursor.new()
		probe.roads = world.roads
		probe.key = key
		probe.forward = not bool(arm[1]) # travelling towards this junction
		var n := int(world.roads.roads[key]["n"])
		var back := (radius + 4.5) / RoadCursor.STEP
		probe.idx = back if arm[1] else float(n - 1) - back
		var hw := probe.half_width()
		var base := probe.lane_point(RoadCursor.side * (hw + 1.4))
		var facing := -probe.tangent() # towards the drivers coming in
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
		approaches.append(key)
		lamps.append(set_of)
		shown.append(-1)
	signals[cell] = {"node": node, "approaches": approaches, "lamps": lamps, "shown": shown, "offset": float(absi(hash(cell)) % 1000) * 0.1, "x": float(info["x"]), "z": float(info["z"])}


# --- The player ---

## For autodrive: [distance, speed] of whatever is in the player's way, or [].
func obstacle_for(v: Vehicle) -> Array:
	if driver == null or driver.autodrive == null:
		return []
	var c: RoadCursor = driver.autodrive.cursor
	if not c.valid():
		return []
	var reach := clampf(absf(v.speed) * 3.5 + 20.0, 30.0, 150.0)
	var here := v.global_position
	var scan := c.copy()
	var lane := c.lane_offset()
	var prev := scan.lane_point(lane)
	var travelled := 0.0
	var best := INF
	var best_speed := 0.0
	while travelled < reach and is_inf(best):
		if not scan.advance(6.0):
			break
		var p := scan.lane_point(scan.lane_offset())
		var t := scan.tangent()
		var seg := Vector2(p.x - prev.x, p.z - prev.z)
		var seg2 := maxf(seg.length_squared(), 0.01)
		var seg_len := sqrt(seg2)
		for o in cars:
			if here.distance_squared_to(o.global_position) > (reach + 20.0) * (reach + 20.0):
				continue
			var g := _on_path(prev, seg, seg2, seg_len, t, o.global_position, o.heading, o.speed, false)
			if g >= 0.0:
				g = travelled + g * 6.0 - (o.length + _player_length) * 0.5
				if g < best:
					best = g
					best_speed = maxf(0.0, o.heading.dot(t) * o.speed)
		prev = p
		travelled += 6.0
	# A red light counts as something standing at the stop line.
	var cell := c.junction_ahead()
	var sig := signal_state(cell, c.key)
	if sig == SIG_RED or sig == SIG_AMBER:
		var info: Dictionary = world.roads.nodes.get(cell, {})
		var line := c.to_junction() - float(info.get("radius", 12.0)) - 3.5 - _player_length * 0.5
		if line > -2.0 and line < best and not (sig == SIG_AMBER and line < v.speed * v.speed / 7.0):
			best = line + 5.0
			best_speed = 0.0
	if is_inf(best):
		return []
	return [best, best_speed]


func _on_player_touch(body: Node) -> void:
	var car := body as TrafficCar
	if car == null or car.state == TrafficCar.State.WRECKED:
		return
	var rel := (player.linear_velocity - car.heading * car.speed).length()
	if rel > 2.2:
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
		n *= 0.45 if cls == 2 else (1.15 if cls == 0 else 0.85)
		if _player_cursor.built_up() > 0.0:
			n *= 1.4
	return mini(int(round(n)), MAX_CARS)


func _manage() -> void:
	var ppos := player.global_position
	var far := 760.0 + absf(player.speed) * 4.0
	for i in range(cars.size() - 1, -1, -1):
		var c := cars[i]
		if not c.temporary:
			continue
		var d := c.global_position.distance_to(ppos)
		stats["longest_stop"] = maxf(float(stats["longest_stop"]), c.stopped_for if c.is_moving_traffic() and not c.waiting else 0.0)
		if c.state == TrafficCar.State.WRECKED:
			if d > 330.0 or (c.wreck_time > 150.0 and d > 140.0):
				remove(c)
			elif c.rest_time > 10.0 and d > 14.0 and c.try_recover():
				pass
		elif d > far or (c.cursor != null and not c.cursor.valid()):
			remove(c)
			stats["removed_far"] += 1
		elif c.is_moving_traffic() and c.stopped_for > 60.0 and d > 80.0 and signal_state(c.cursor.junction_ahead(), c.cursor.key) < 0:
			remove(c)
			stats["removed_stuck"] += 1
	var heading := -player.global_transform.basis.z
	_player_cursor.seat(ppos, heading, 60.0)
	var want := _target_count()
	var have := moving_count()
	for k in 3:
		if have >= want:
			break
		if _spawn_one(ppos, heading):
			have += 1
	_update_lamps(ppos)


func _spawn_one(ppos: Vector3, heading: Vector3) -> bool:
	var c := RoadCursor.new()
	c.roads = world.roads
	var near_limit := 250.0 + absf(player.speed) * 4.0
	if _debug_near:
		near_limit = 45.0
	var behind := false
	if _rng.randf() < 0.6 and _player_cursor.valid():
		c.key = _player_cursor.key
		c.forward = _player_cursor.forward
		c.idx = _player_cursor.idx
		c.choices = {}
		c.wander = 0.4
		c.seed_value = _rng.randi()
		if _rng.randf() < 0.15:
			behind = true
			c.forward = not c.forward
			if not c.advance(_rng.randf_range(150.0, 380.0)):
				return false
			c.forward = not c.forward
		else:
			if not c.advance(_rng.randf_range(near_limit, near_limit + 380.0)):
				return false
			if _rng.randf() < float(Settings.v("traffic/oncoming")):
				c.forward = not c.forward
		c.choices = {}
	else:
		var keys: Array = world.roads.roads.keys()
		if keys.is_empty():
			return false
		var key: Vector3i = keys[_rng.randi() % keys.size()]
		var n := int(world.roads.roads[key]["n"])
		if n < 40:
			return false
		c.key = key
		c.forward = _rng.randf() < 0.5
		c.idx = _rng.randf_range(10.0, n - 11.0)
	if not c.valid() or c.to_junction() < 50.0 or (c.count() - 1) * RoadCursor.STEP - c.to_junction() < 30.0:
		return false
	var lane := c.lane_offset()
	var p := c.lane_point(lane)
	var d := p.distance_to(ppos)
	if d > 740.0 or (d < near_limit * 0.85 and not behind) or (behind and d < 120.0):
		return false
	# Not where the player is looking from close by.
	if not behind and d < near_limit * 1.3 and (p - ppos).normalized().dot(heading) < -0.2 and d < 200.0:
		return false
	for o in cars:
		if o.global_position.distance_squared_to(p) < 900.0:
			return false
	var trucks := float(Settings.v("traffic/trucks"))
	var variety := float(Settings.v("traffic/variety"))
	var r := _rng.randf()
	var id := "hatchback"
	if r < trucks:
		id = "truck"
	elif r < trucks + 0.14 * variety:
		id = "pickup"
	elif r < trucks + (0.14 + 0.1) * variety:
		id = "coupe"
	elif r < trucks + (0.14 + 0.1 + 0.03) * variety:
		id = "supercar"
	elif _rng.randf() < 0.45:
		id = "sedan_ev"
	var colour: Color = TRUCK_COLOURS[_rng.randi() % TRUCK_COLOURS.size()] if id == "truck" else COLOURS[_rng.randi() % COLOURS.size()]
	var car := TrafficCar.new()
	car.setup(self, id, colour, bool(Settings.v("traffic/collisions")))
	car.cursor = c
	c.wander = 0.55
	c.seed_value = _rng.randi()
	var aggression := float(Settings.v("traffic/aggression"))
	car.bold = clampf(aggression + _rng.randf_range(-0.2, 0.2) * variety, 0.0, 1.0)
	car.lawful = _rng.randf() < float(Settings.v("traffic/law_abiding"))
	car.cruise = clampf(0.86 + 0.12 * _rng.randf() * variety + 0.14 * car.bold, 0.7, 1.2)
	car.headway = lerpf(1.7, 0.7, car.bold)
	car.push = lerpf(1.3, 2.9, car.bold) * (0.55 if id == "truck" else 1.0)
	car.ease = lerpf(2.2, 4.0, car.bold)
	car.lane = lane
	car.lane_home = lane
	car.lane_target = lane
	add_child(car)
	cars.append(car)
	stats["spawned"] += 1
	# Now and then one has broken down at the side of the road.
	if _rng.randf() < float(Settings.v("traffic/breakdowns")) * 0.12 and c.built_up() <= 0.0:
		var edge := RoadCursor.side * (c.half_width() + 0.7)
		var q := c.lane_point(edge)
		q.y = float(world.gen.surface_at(q.x + world.origin_x, q.z + world.origin_z)[6])
		car.park(q + Vector3(world.origin_x, 0.0, world.origin_z), Basis.looking_at(c.tangent(), Vector3.UP), Vector3(world.origin_x, 0.0, world.origin_z))
		car.hazard = true
		return true
	_look_ahead(car)
	car.speed = minf(car.allowed, c.speed_limit() / 3.6) * 0.85
	if not is_inf(car.lead_gap) or not is_inf(car.stop_gap):
		car.speed = 0.0
	car.snap()
	return true


## Headlights on in the dark; the closest few also light the road.
func _update_lamps(ppos: Vector3) -> void:
	var dark: bool = world.atmosphere != null and world.atmosphere.is_dark()
	if dark != _dark:
		_dark = dark
		VehicleModel.light_material("headlight").emission_energy_multiplier = 5.0 if dark else 0.0
		VehicleModel.light_material("taillight").emission_energy_multiplier = 1.2 if dark else 0.0
	var budget := 5 if dark else 0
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
			lamp.rotation_degrees = Vector3(-4.0, 0.0, 0.0)
			lamp.spot_range = 50.0
			lamp.spot_angle = 34.0
			lamp.light_energy = 14.0
			lamp.light_color = Color(1.0, 0.96, 0.9)
			lamp.shadow_enabled = false
			c.add_child(lamp)
			c.lamp = lamp
		if c.lamp != null:
			c.lamp.visible = want
