class_name Trains
extends Node3D
## The trains on the lines near the player. Where each one is follows from the clock (see RailTimes), so nothing is
## kept about trains that are out of sight. Only a train that had to brake for the player's car is behind its time;
## it makes that up again, or it is forgotten once it is far away.
## What happens when a train meets the car: it sounds its horn and brakes from as far away as it can see. If that is
## not enough it shoves the car aside, off the tracks. Nobody is hurt, and the car can be put back on the road.

const SEEN := 3900.0 # trains nearer than this are drawn
const CLEAR := 3400.0 # and nearer than this they are quite solid
const HEARD := 1100.0
const SOLID := 220.0 # cars of a train this near can be bumped into
const NEAR := 75.0 # versions of a car, by distance
const MIDDLE := 520.0
const BRAKE := 1.1 # metres per second each second
const HARD := 1.9 # once it has hit something
const PICK_UP := 0.5
const SOUND := 340.0 # its speed in air

# Kinds of car, as in kit_trains.cpp.
const CAB := 0
const SALOON := 1
const LOCO := 2
const BOXES := 3
const TANK := 4
const HOPPER := 5
const FLAT := 6

# [kind, load, faces backwards]. Each reads the same from both ends: a train goes back the way it came.
const PASSENGER_CARS := [[CAB, 0, false], [SALOON, 0, false], [SALOON, 0, true], [CAB, 0, true]]
const FREIGHT_CARS := [
	[[BOXES, 0], [BOXES, 1], [BOXES, 0], [BOXES, 0], [BOXES, 1], [BOXES, 0]],
	[[TANK, 0], [TANK, 0], [HOPPER, 1], [HOPPER, 0], [FLAT, 0], [FLAT, 1]],
]
const PASSENGER_COLOURS := [[Color("c9ced2"), Color("1f5d6b")], [Color("e4dcc8"), Color("7a2f2a")]]
const FREIGHT_COLOURS := [[Color("31506b"), Color("d9a33a")], [Color("4d6b45"), Color("cfd2cc")]]
const LOADS := [Color("8a3b2a"), Color("2f5d7c"), Color("5f6b3d"), Color("b9b3a4"), Color("9a5a22"), Color("44505a")]

## One train within sight.
class Train:
	var id: Array # line, kind, direction, number of its period
	var line: RefCounted # Rails.Line
	var cars: Array = [] # nodes that stand over their bogies
	var skins: Array[MeshInstance3D] = []
	var what: Array = [] # kind and load of each car
	var lods: PackedInt32Array = []
	var offsets: PackedFloat32Array = []
	var halves: PackedFloat32Array = []
	var lengths: PackedFloat32Array = []
	var half := 0.0
	var at := 0.0
	var speed := 0.0
	var share := 1.0 # of the speed the timetable asks for
	var late := 0.0 # seconds
	var hit := 0.0 # after it has hit the car: the seconds it still stands
	var look := 0.0
	var gap := INF # metres to the player
	var fade := -1.0
	var bodies: Array = []
	var roll: AudioStreamPlayer3D
	var motor: AudioStreamPlayer3D
	var horn: AudioStreamPlayer3D
	var blow := 0.0 # seconds the horn still sounds
	var blown := -INF # when it last sounded for a crossing
	var lamp: SpotLight3D

var world: World
var rails: Rails
var freight_half := 104.2
var live := {} # id -> Train
var hits := 0 # how often a train has met something on its tracks
var _struck := -INF # when that was last
var shunts: Array[Shunt] = [] # what is being cleared off the line just now
var _meshes := {} # Vector3i(kind, load, version) -> mesh
var _sizes := {} # kind -> [length, metres from the middle to a bogie]
var _material: ShaderMaterial
var _timer := 0.0
var _here := Vector2(INF, INF)
var _closing := false


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = load("res://game/shaders/train.gdshader")
	if world.sync_loading:
		_take_meshes(_make_meshes())
	else:
		world.jobs.add(500.0, _make_meshes, _take_meshes)
	world.shifted.append(_on_shift)


func _exit_tree() -> void:
	_closing = true


## Runs on a worker thread.
static func _make_meshes() -> Dictionary:
	var kit := BuildingKit.new()
	var out := {}
	for kind in 7:
		for cargo in (1 if kind in [CAB, SALOON, LOCO, TANK] else 2):
			for lod in 3:
				out[Vector3i(kind, cargo, lod)] = kit.build_rail_car(kind, cargo, lod)
	return out


func _take_meshes(made: Dictionary) -> void:
	if _closing:
		return
	for key: Vector3i in made:
		var d: Dictionary = made[key]
		_meshes[key] = d["solid"]
		_sizes[key.x] = [float(d["length"]), float(d["pivot"])]
	freight_half = float(_sizes[LOCO][0]) + float(_sizes[BOXES][0]) * (FREIGHT_CARS[0] as Array).size()


## Seconds that a train is behind its timetable.
func late(line: Vector3i, kind: int, dir: int, k: int) -> float:
	if live.is_empty():
		return 0.0
	var t: Train = live.get([line, kind, dir, k])
	return t.late if t != null else 0.0


## Called by Rails once a frame, after the clock has moved on.
func work(dt: float) -> void:
	if _meshes.is_empty():
		return
	var here := Vector2(world.focus_x, world.focus_z)
	var jumped := here.distance_to(_here) > 400.0
	_here = here
	_timer -= dt
	if _timer <= 0.0 or jumped or world.sync_loading:
		_timer = 0.4
		_call_up(here)
	if _material != null and world.atmosphere != null:
		_material.set_shader_parameter("night", 1.0 - float(world.atmosphere.get("daylight")))
	for id: Array in live.keys():
		_run(live[id], dt)


## Finds the trains that ought to be there. They come and go far beyond where they fade away.
func _call_up(here: Vector2) -> void:
	for key: Vector3i in rails.lines:
		var line: Rails.Line = rails.lines[key]
		if line.path == null or Rails._to_box(line.box, here) > SEEN + 300.0:
			continue
		for kind in 2:
			var phase := RailTimes.phase(kind, rails.clock)
			for dir: int in [1, -1]:
				var id := [key, kind, dir, int(phase.x)]
				if live.has(id) or _going_on(id):
					continue
				var pose := line.path.pose(line.times.at(kind, dir, phase.y), dir, 5.0, world.origin_x, world.origin_z)
				if _far(pose.origin) < SEEN + 150.0:
					_add(id, line)


## Whether a train that is late still has to finish the length before.
func _going_on(id: Array) -> bool:
	for t: Train in live.values():
		if t.late > 0.0 and int(t.id[1]) == int(id[1]) and _next(t) == id:
			return true
	return false


func _far(p: Vector3) -> float:
	return Vector2(p.x + world.origin_x - _here.x, p.z + world.origin_z - _here.y).length()


func _add(id: Array, line: Rails.Line) -> void:
	var t := Train.new()
	t.id = id
	t.line = line
	var kind: int = id[1]
	var make := RailTimes.make_up(int(id[3]), int(id[2]))
	var cars: Array = []
	if kind == RailTimes.PASSENGER:
		cars = PASSENGER_CARS
	else:
		var half: Array = FREIGHT_CARS[make]
		cars = [[LOCO, 0, false]]
		cars.append_array(half)
		var back := half.duplicate()
		back.reverse()
		cars.append_array(back)
		cars.append([LOCO, 0, true])
	var colours: Array = (PASSENGER_COLOURS if kind == RailTimes.PASSENGER else FREIGHT_COLOURS)[make]
	var total := 0.0
	for c: Array in cars:
		total += float(_sizes[int(c[0])][0])
	t.half = total * 0.5
	var from := total * 0.5
	for i in cars.size():
		var c: Array = cars[i]
		var size: Array = _sizes[int(c[0])]
		var node := Node3D.new()
		node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		var skin := MeshInstance3D.new()
		skin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		skin.material_override = _material
		var backwards := c.size() > 2 and bool(c[2])
		if backwards:
			skin.rotation.y = PI
		skin.set_instance_shader_parameter("first", colours[0])
		skin.set_instance_shader_parameter("second", colours[1])
		# The same from both ends, like the cars themselves.
		var place := mini(i, cars.size() - 1 - i)
		skin.set_instance_shader_parameter("load_colour", LOADS[(place * 5 + make * 2) % LOADS.size()])
		skin.set_instance_shader_parameter("dust", 0.25 if kind == RailTimes.PASSENGER else 0.6)
		var lamps := Vector2.ZERO
		if i == 0:
			lamps.x = 1.0
		elif i == cars.size() - 1:
			lamps.x = 2.0
		skin.set_instance_shader_parameter("lamps", lamps)
		node.add_child(skin)
		add_child(node)
		t.cars.append(node)
		t.skins.append(skin)
		t.what.append(Vector2i(c[0], c[1]))
		t.lods.append(-1)
		t.lengths.append(size[0])
		t.halves.append(size[1])
		t.offsets.append(from - float(size[0]) * 0.5)
		from -= float(size[0])
	live[id] = t


func _drop(t: Train) -> void:
	for c: Node in t.cars:
		c.queue_free()
	_soften(t)
	live.erase(t.id)


## The same train on the next length of its way, or on its way back.
func _next(t: Train) -> Array:
	var dir: int = t.id[2]
	var d: Dictionary = (t.line as Rails.Line).data
	var last: bool = d["ends_b"] if dir > 0 else d["ends_a"]
	var key: Vector3i = t.id[0] if last else (d["next_b"] if dir > 0 else d["next_a"])
	return [key, t.id[1], -dir, int(t.id[3]) + 1]


func _run(t: Train, dt: float) -> void:
	var kind: int = t.id[1]
	var dir: int = t.id[2]
	var line: Rails.Line = t.line
	var phase := RailTimes.phase(kind, rails.clock)
	var now := phase.y + (phase.x - float(t.id[3])) * RailTimes.PERIOD
	# Braking for the car, and making up the time afterwards.
	var full := line.times.pace(kind, dir, now - t.late)
	var stop := t.hit > 0.0 or _car_ahead(t, full * t.share)
	if t.share <= 0.0:
		t.hit = maxf(t.hit - dt, 0.0) # it stands for a while before it goes on
	if full > 0.5:
		if stop:
			t.share = maxf(t.share - (HARD if t.hit > 0.0 else BRAKE) * dt / full, 0.0)
		else:
			t.share = move_toward(t.share, 1.08 if t.late > 0.5 else 1.0, PICK_UP * dt / full)
	elif stop:
		t.share = 0.0 # it does not leave
	else:
		t.share = maxf(t.share, 0.3)
	t.late = maxf(t.late + (1.0 - t.share) * dt, 0.0)
	now -= t.late
	if now >= RailTimes.PERIOD:
		# On to the next length.
		var id := _next(t)
		if not rails.lines.has(id[0]) or live.has(id):
			_drop(t)
			return
		live.erase(t.id)
		if id[0] == t.id[0]:
			# It goes back the way it came: what was last is now first.
			_turn_round(t)
		t.id = id
		t.line = rails.lines[id[0]]
		live[id] = t
		line = t.line
		dir = id[2]
		now -= RailTimes.PERIOD
	elif rails.lines.get(t.id[0]) != line:
		_drop(t)
		return
	t.at = line.times.at(kind, dir, now)
	t.speed = line.times.pace(kind, dir, now) * t.share
	line.path.place(t.cars, t.offsets, t.halves, t.at, dir, world.origin_x, world.origin_z)
	t.look -= dt
	if t.look <= 0.0 or world.sync_loading:
		t.look = 0.15
		t.gap = INF
		for i in t.cars.size():
			var d := _far((t.cars[i] as Node3D).position)
			t.gap = minf(t.gap, d - t.lengths[i] * 0.5)
			var lod := 0 if d < NEAR else (1 if d < MIDDLE else 2)
			if lod != t.lods[i] and (t.lods[i] < 0 or absf(d - (NEAR if mini(lod, t.lods[i]) == 0 else MIDDLE)) > 6.0):
				t.lods[i] = lod
				t.skins[i].mesh = _meshes[Vector3i(t.what[i].x, t.what[i].y, lod)]
				t.skins[i].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lod < 2 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if t.gap > SEEN + 400.0:
			_drop(t)
			return
		var fade := 1.0 - smoothstep(CLEAR, SEEN, t.gap)
		if absf(fade - t.fade) > 0.004:
			t.fade = fade
			for i in t.skins.size():
				t.skins[i].set_instance_shader_parameter("fade", fade)
				t.skins[i].visible = fade > 0.0
	_sound(t, dt)
	_light(t)


func _turn_round(t: Train) -> void:
	t.cars.reverse()
	t.skins.reverse()
	t.what.reverse()
	t.lods.reverse()
	_soften(t)
	for i in t.skins.size():
		# Each keeps standing as it stood, though the train now goes the other way.
		t.skins[i].rotation.y = PI if t.skins[i].rotation.y < 1.0 else 0.0
	t.skins[0].set_instance_shader_parameter("lamps", Vector2(1.0, 0.0))
	t.skins[-1].set_instance_shader_parameter("lamps", Vector2(2.0, 0.0))


# --- What stands on the tracks ---------------------------------------------------

## Whether the player's vehicle, or a trailer left behind, stands where this train is about to be.
func _car_ahead(t: Train, speed: float) -> bool:
	if t.gap > 900.0 or world.player == null or not is_instance_valid(world.player):
		return false
	var stop := false
	for unit: Array[WheeledBody] in _units():
		stop = _in_the_way(t, unit, speed) or stop
	return stop


## Each vehicle that a train may meet, with its trailer.
func _units() -> Array:
	var car := world.player as Vehicle
	var own: Array[WheeledBody] = [car]
	if is_instance_valid(car.trailer):
		own.append(car.trailer)
	var out := [own]
	for left: Trailer in get_tree().get_nodes_in_group("trailers"):
		if left.tow == null:
			var one: Array[WheeledBody] = [left]
			out.append(one)
	return out


func _in_the_way(t: Train, unit: Array[WheeledBody], speed: float) -> bool:
	var line: Rails.Line = t.line
	var dir: int = t.id[2]
	var stop := false
	for p in unit:
		var x := p.global_position.x + world.origin_x
		var z := p.global_position.z + world.origin_z
		if absf(x - line.box.get_center().x) > line.box.size.x * 0.5 + 20.0 or absf(z - line.box.get_center().y) > line.box.size.y * 0.5 + 20.0 or line.path.gap(x, z) > 14.0:
			continue
		var s := line.path.nearest(x, z)
		var ahead := (s - t.at) * dir - t.half
		if ahead < -t.half * 2.0 - 12.0 or ahead > maxf(speed * speed * 0.5 / BRAKE * 1.25 + 40.0, 120.0) + 12.0:
			continue
		var track := line.path.pose(s, dir, 2.0, world.origin_x, world.origin_z)
		var up := p.global_position.y - track.origin.y
		if up > 6.0 or up < -3.0:
			continue
		var shape := Shunt.corners(p, track)
		var reach := Shunt.inside(shape, Shunt.TRAIN + 0.2)
		if reach.x < INF and ahead + reach.y > 0.0:
			stop = true
			if ahead + reach.x > 0.0 and speed > 3.0:
				t.blow = maxf(t.blow, 0.35)
		else:
			# Beside it already: only what has got right in between its wheels counts.
			reach = Shunt.inside(shape, Shunt.TRAIN - 0.35)
			if reach.x == INF or ahead + reach.y < -2.0 * t.half:
				continue
		if speed > 0.8 and ahead + reach.x < speed * 0.034 + 0.5 and not _shunted(unit[0]):
			hits += 1
			t.hit = 15.0
			stop = true
			_struck = rails.clock
			for i in range(shunts.size() - 1, -1, -1):
				if shunts[i].parts[0] == unit[0]:
					shunts.remove_at(i) # it had got away from the last one
			shunts.append(Shunt.new(world, t, unit, speed if ahead + reach.y > 0.0 else 0.0))
	return stop


## Whether something was hit in the last minute.
func struck_lately() -> bool:
	return absf(rails.clock - _struck) < 60.0


func _shunted(p: WheeledBody) -> bool:
	for one in shunts:
		if one.parts[0] == p and not one.leaving:
			return true
	return false


## The cars of near trains can be bumped into. Their boxes are moved in step with everything solid.
func _physics_process(dt: float) -> void:
	for i in range(shunts.size() - 1, -1, -1):
		if shunts[i].step(dt):
			shunts.remove_at(i)
	for t: Train in live.values():
		if t.gap > SOLID:
			if not t.bodies.is_empty():
				_soften(t)
			continue
		if t.bodies.is_empty():
			for i in t.cars.size():
				var body := AnimatableBody3D.new()
				body.sync_to_physics = false
				body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
				body.collision_layer = TownPieces.SOLID_LAYER
				body.collision_mask = 0
				var col := CollisionShape3D.new()
				var box := BoxShape3D.new()
				var tall := 3.4 if int(t.what[i].x) != FLAT else 1.9
				box.size = Vector3(2.84, tall, t.lengths[i] - 0.5)
				col.shape = box
				col.position.y = 0.32 + tall * 0.5
				body.add_child(col)
				body.transform = (t.cars[i] as Node3D).transform
				add_child(body)
				t.bodies.append(body)
		for i in t.bodies.size():
			(t.bodies[i] as Node3D).transform = (t.cars[i] as Node3D).transform


func _soften(t: Train) -> void:
	for b: Node in t.bodies:
		b.queue_free()
	t.bodies.clear()


func _on_shift(_delta: Vector3) -> void:
	# A solid thing that is moved a kilometre in one step would sweep up all that is between.
	for t: Train in live.values():
		_soften(t)
		(t.line as Rails.Line).path.place(t.cars, t.offsets, t.halves, t.at, t.id[2], world.origin_x, world.origin_z)


# --- Sounds and lights ------------------------------------------------------------

func _voice(sound: String, size: float, far: float) -> AudioStreamPlayer3D:
	var stream := SoundBank.find(sound)
	if stream == null:
		return null
	var p := AudioStreamPlayer3D.new()
	p.stream = stream
	p.unit_size = size
	p.max_distance = far
	p.attenuation_filter_cutoff_hz = 7000.0
	p.attenuation_filter_db = -18.0
	p.bus = "Traffic" if AudioServer.get_bus_index("Traffic") >= 0 else "Master"
	add_child(p)
	return p


func _sound(t: Train, dt: float) -> void:
	t.blow = maxf(t.blow - dt, 0.0)
	if t.gap > HEARD or DisplayServer.get_name() == "headless":
		for p: Variant in [t.roll, t.motor, t.horn]:
			if p != null:
				(p as Node).queue_free()
		t.roll = null
		t.motor = null
		t.horn = null
		return
	var freight := int(t.id[1]) == RailTimes.FREIGHT
	if t.roll == null:
		t.roll = _voice("rail_roll", 16.0, HEARD)
	if t.motor == null:
		t.motor = _voice("rail_diesel" if freight else "rail_motor", 15.0 if freight else 7.0, 700.0)
	if t.horn == null:
		t.horn = _voice("rail_horn", 42.0, HEARD * 1.4)
	if t.roll == null or t.motor == null or t.horn == null:
		return
	var ear := world.player.global_position if world.player != null and is_instance_valid(world.player) else Vector3.ZERO
	var pull := world.player.linear_velocity if world.player != null and is_instance_valid(world.player) else Vector3.ZERO
	# The wheels are heard from the part of the train that is nearest.
	var a: Vector3 = (t.cars[0] as Node3D).position
	var b: Vector3 = (t.cars[-1] as Node3D).position
	var near := Geometry3D.get_closest_point_to_segment(ear, a, b)
	var go := (a - b).normalized() * t.speed
	t.roll.position = near + Vector3.UP * 0.6
	t.motor.position = a + Vector3.UP * 2.0
	t.horn.position = a + Vector3.UP * 3.0
	var level := clampf(t.speed / 34.0, 0.0, 1.3)
	_play(t.roll, sqrt(level) * 0.95 if t.speed > 0.4 else 0.0, clampf(0.62 + level * 0.42, 0.5, 1.3))
	var bend := _bend(t.motor.position, go, ear, pull)
	if freight:
		_play(t.motor, 0.75 + 0.25 * minf(level, 1.0), (0.78 + 0.34 * minf(level, 1.0)) * bend)
	else:
		_play(t.motor, clampf(0.12 + 0.5 * minf(level * 2.0, 1.0), 0.0, 0.62), clampf(0.35 + level * 1.25, 0.35, 1.9) * bend)
	_crossing_horn(t)
	_play(t.horn, 1.0 if t.blow > 0.0 else 0.0, bend)


## How much higher a sound comes in from something that draws nearer.
static func _bend(from: Vector3, speed: Vector3, ear: Vector3, own: Vector3) -> float:
	var way := (ear - from).normalized()
	return clampf((SOUND - own.dot(way)) / (SOUND - speed.dot(way)), 0.75, 1.3)


static func _play(p: AudioStreamPlayer3D, level: float, pitch: float) -> void:
	if level <= 0.001:
		if p.playing:
			p.stop()
		return
	p.volume_db = linear_to_db(level)
	p.pitch_scale = pitch
	if not p.playing:
		p.play()


## One call before each level crossing.
func _crossing_horn(t: Train) -> void:
	if t.speed < 6.0 or t.gap > 700.0:
		return
	var line: Rails.Line = t.line
	for id: Vector4i in line.crossings:
		var c: Rails.Crossing = line.crossings[id]
		var ahead := (c.rail_s - t.at) * float(t.id[2]) - t.half
		if c.level and ahead > 0.0 and ahead < t.speed * 9.0 and ahead > t.speed * 7.0 and rails.clock - t.blown > 14.0:
			t.blown = rails.clock
			t.blow = 1.3
			return


## The bell of a crossing.
func ring(bell: AudioStreamPlayer3D, on: bool) -> void:
	if not on:
		if bell.playing:
			bell.stop()
		return
	if bell.playing or DisplayServer.get_name() == "headless":
		return
	bell.stream = SoundBank.find("rail_bell")
	if bell.stream != null:
		bell.volume_db = -4.0
		bell.play()


func _light(t: Train) -> void:
	var dark := world.atmosphere != null and float(world.atmosphere.get("daylight")) < 0.45
	if not dark or t.gap > 420.0:
		if t.lamp != null:
			t.lamp.queue_free()
			t.lamp = null
		return
	if t.lamp == null:
		t.lamp = SpotLight3D.new()
		t.lamp.light_color = Color(1.0, 0.95, 0.84)
		t.lamp.light_energy = 9.0
		t.lamp.spot_range = 130.0
		t.lamp.spot_angle = 16.0
		t.lamp.shadow_enabled = false
		t.lamp.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(t.lamp)
	var front: Transform3D = (t.cars[0] as Node3D).transform
	t.lamp.transform = front.translated_local(Vector3(0.0, 1.5, -t.lengths[0] * 0.5 - 0.3)).rotated_local(Vector3.RIGHT, -0.03)
