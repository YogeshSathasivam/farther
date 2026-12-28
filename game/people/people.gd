class_name People
extends Node3D
## People in the streets: who is about, where they go and what they do. The native PeopleSim moves and draws them.
##
## Every quarter of a second this looks who is far enough away to go, who is missing, and where each should go next.
## Nobody is ever hurt: whoever a car comes at steps or leaps clear, and the native side never lets one touch them.

const MOST := 260
const NEAR := 34.0 # nobody appears closer than this, even behind the camera
const SEEN := 120.0 # where somebody may appear in plain sight, faded in
const FAR := 235.0
const FADE := 1.4 # seconds
const LEVELS := {"off": 0.0, "low": 0.4, "normal": 1.0, "busy": 1.8}
const BY_PRESET := {"low": 0.35, "medium": 0.6, "high": 1.0, "ultra": 1.15, "cinematic": 1.3}
const REACH := { # metres to which each shape is drawn, by preset
	"low": [3.0, 11.0, 45.0, 130.0], "medium": [5.0, 19.0, 65.0, 185.0], "high": [9.0, 32.0, 90.0, 260.0],
	"ultra": [12.0, 42.0, 120.0, 300.0], "cinematic": [16.0, 55.0, 150.0, 340.0],
}
const SHADOWS := {"low": 28.0, "medium": 50.0, "high": 80.0} # metres to which people throw a shadow, and a simple one
const RESTS := {"low": [2, 4], "medium": [2, 3], "high": [1, 2], "ultra": [1, 1], "cinematic": [1, 1]} # far people move every so many frames

var world: World
var player: Vehicle
var crowd: PeopleCrowd
var walkways: Walkways
var gatherings: Gatherings
var folk := {} # native id -> Person
var waving := {} # native id -> when to put the arm down
var clock := 0.0
var stats := {"spawned": 0, "gone": 0, "frights": 0, "leaps": 0, "vanished": 0, "crossed": 0, "boarded": 0, "late": 0, "behind": 0, "entered": 0}
var last_ms := 0.0 # of the latest frame, native part included
var voices: Voices
var _rng := RandomNumberGenerator.new()
var _turn_of := 0
var _think := 0.0
var _scan := 0.0
var _turn := 0 # whose plans are looked at next
var _threats: Array[Node3D] = []
var _filling := true
var _filling_since := 0.0
var _listed_ahead := Vector2(0.0, -1.0)
var _short := 0 # people still missing
var _streets_there := 0 # looks in a row that found every street in place
var _filled := 0.0
var _streets := PackedInt32Array() # pavements within reach
var _lengths := PackedFloat64Array()
var _listed := -1
var _listed_at := Vector2.INF
var _by_tag := {}
var eye := Vector3.ZERO # where the camera is, also in the frame after the scene's origin has moved
var _moved := Vector3.ZERO # how far the origin has moved since the last frame
var _lately: Array[int] = [] # the last few models chosen
var _frames := {} # vehicle -> number of the frame its passengers ride in


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_rng.randomize()
	crowd = PeopleCrowd.new(get_world_3d().scenario)
	walkways = Walkways.new(world)
	gatherings = Gatherings.new(self)
	voices = Voices.new(world)
	add_child(voices)
	for i in crowd.cast.names.size():
		for t in crowd.cast.tags[i]:
			if not _by_tag.has(t):
				_by_tag[t] = []
			(_by_tag[t] as Array).append(i)
	Settings.changed.connect(_on_setting)
	world.shifted.append(func(by: Vector3) -> void: _moved += by)
	_apply_reach()


func set_player(v: Vehicle, _d: PlayerDriver) -> void:
	player = v
	_filling = true
	_filling_since = clock
	_streets_there = 0


func _on_setting(key: String) -> void:
	if key == "" or key == "graphics/preset":
		_apply_reach()


func _apply_reach() -> void:
	var r: Array = REACH.get(String(Settings.v("graphics/preset")), REACH["high"])
	crowd.sim.set_reach(r[0], r[1], r[2], r[3])
	var rest: Array = RESTS.get(String(Settings.v("graphics/preset")), [1, 2])
	crowd.sim.set_rests(rest[0], rest[1])
	var preset := String(Settings.v("graphics/preset"))
	crowd.sim.set_shadows(SHADOWS.has(preset), float(SHADOWS.get(preset, 0.0)))


func _exit_tree() -> void:
	crowd.sim.clear()


# --- Every frame ---

func _process(dt: float) -> void:
	var from := Time.get_ticks_usec()
	clock += dt
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	_find_eye(cam)
	_send_threats()
	_send_frames()
	_think -= dt
	var busy := _think <= 0.0
	if busy:
		_think = 0.0625
		_turn_of = (_turn_of + 1) % 4 # a quarter of the work each time, so that no frame gets all of it
		match _turn_of:
			0:
				_mind_late()
				walkways.update(eye.x + world.origin_x, eye.z + world.origin_z, _filling)
			1:
				_list_streets(Vector2(eye.x + world.origin_x, eye.z + world.origin_z))
			2:
				_manage(cam)
			3:
				gatherings.update(clock, Vector2(eye.x + world.origin_x, eye.z + world.origin_z), cam, _filling)
	if not _filling and (not busy or dt > 0.03): # as many in a second, however slow the picture is
		_fill(cam, Vector2(eye.x + world.origin_x, eye.z + world.origin_z), mini(ceili(dt * 90.0), 8))
	if _filling or not busy or dt > 0.03:
		walkways.search(crowd.sim, Vector2(eye.x + world.origin_x, eye.z + world.origin_z), 2500 if _filling else 150)
	_plan()
	_mind_doors(dt)
	_fade(dt)
	crowd.sim.set_wet(world.wetness if world.atmosphere == null or float(world.atmosphere.rain) > 0.05 else world.wetness * 0.3)
	crowd.sim.draw(dt, eye, world.origin_x, world.origin_z)
	_hear()
	last_ms = (Time.get_ticks_usec() - from) / 1000.0


## The camera follows the player only after this part has had its turn, so in the frame in which the scene's origin
## moves it is still where it was: without this, nobody would be drawn in that frame.
func _find_eye(cam: Camera3D) -> void:
	var at := cam.global_position
	if _moved != Vector3.ZERO:
		if at.distance_squared_to(eye) < at.distance_squared_to(eye + _moved):
			at += _moved
			_think = maxf(_think, 0.05) # what the camera sees is not known in this frame
		_moved = Vector3.ZERO
	eye = at


## The player and whatever drives near them: people keep out of the way of all of it.
func _send_threats() -> void:
	_threats.clear()
	var list := PackedFloat64Array()
	if player != null and is_instance_valid(player):
		_threats.append(player)
		var b := player.global_transform.basis
		var v := player.linear_velocity
		list.append_array(PackedFloat64Array([player.global_position.x + world.origin_x, player.global_position.z + world.origin_z, v.x, v.z, -b.z.x, -b.z.z, float(player.spec["length"]) * 0.5, float(player.spec["width"]) * 0.5, 1.0]))
	if world.traffic != null:
		for c: TrafficCar in (world.traffic as Traffic).cars:
			if c.global_position.distance_squared_to(eye) < 62500.0:
				_threats.append(c)
				var h := c.heading
				list.append_array(PackedFloat64Array([c.global_position.x + world.origin_x, c.global_position.z + world.origin_z, h.x * c.speed, h.z * c.speed, h.x, h.z, c.length * 0.5, c.half_w, 0.0]))
	crowd.sim.set_threats(list)


func _send_frames() -> void:
	for v: Variant in _frames.keys():
		if is_instance_valid(v):
			crowd.sim.move_frame(_frames[v], (v as Node3D).get_global_transform_interpolated())
		else:
			_frames.erase(v)


func _fade(dt: float) -> void:
	for id: int in folk.keys():
		var p: Person = folk[id]
		if p.fading != 0.0:
			p.shown = clampf(p.shown + p.fading * dt / FADE, 0.0, 1.0)
			crowd.sim.set_visible(id, p.shown)
			if p.shown <= 0.0 and p.skips:
				_be_there(p)
			elif p.shown <= 0.0:
				_drop(p)
			elif p.shown >= 1.0:
				p.fading = 0.0


## Nobody whom a taxi or bus waits for may stay away for ever: whoever is held up for too long, by cars that go by, by
## people in the way or by a door that does not open, makes their way through, and is helped along if that does not do.
## They get into a vehicle only while it stands there with its door asked to open.
func _mind_late() -> void:
	for id: int in folk.keys():
		var p: Person = folk[id]
		if not p.job or p.skips:
			continue
		if p.busy in ["walk", "to_door", "off", "back"] and crowd.sim.doing(id) == 3: # there, but frightened just when they arrived
			_on_arrived(p)
		elif clock < p.due:
			continue
		elif p.busy in ["walk", "to_door", "off", "back"]:
			var at := p.place()
			var cam := get_viewport().get_camera_3d()
			if p.busy == "off": # out they are: good enough
				_be_there(p)
			elif not p.pushes: # first they make their way through
				p.pushes = true
				crowd.sim.set_pushing(id, true)
				p.due = clock + minf(crowd.sim.path_left(id) / p.pace, 20.0) + 5.0
			elif clock > p.due + 10.0 or cam == null or not in_view(cam, world.to_local_pos(at[0], at[1] + 1.0, at[2])) or world.to_local_pos(at[0], at[1], at[2]).distance_to(eye) > 45.0:
				p.skips = true # and only then they go, out of sight if that can be
				p.fading = -1.0
		elif p.busy == "at_door" or p.busy == "leave" and p.stage < 0:
			p.past = true


func _be_there(p: Person) -> void:
	p.skips = false
	if p.shown < 1.0:
		p.fading = 1.0
	if p.busy == "to_door":
		if not is_instance_valid(p.vehicle):
			return
		if _speed(p.vehicle) > 0.4:
			p.due = clock + 2.0
			return
		var to := p.vehicle.to_global(_stand_at(p.door))
		to.y = _ground(to, to.y)
		crowd.sim.place(p.id, to.x + world.origin_x, to.y, to.z + world.origin_z, p.place()[3])
		_at_the_door(p)
	elif p.busy == "off":
		crowd.sim.play(p.id, p.idle, 0.3)
		_is_out(p)
	elif p.busy == "walk" or p.busy == "back":
		var n := p.points.size()
		crowd.sim.place(p.id, p.points[n - 3], p.points[n - 2], p.points[n - 1], p.place()[3])
		crowd.sim.play(p.id, p.idle, 0.0)
		crowd.sim.set_pushing(p.id, false)
		p.busy = "wait"
		p.arrived.emit()
	stats["late"] += 1


func _drop(p: Person) -> void:
	if p.alive():
		crowd.sim.remove(p.id)
		folk.erase(p.id)
		waving.erase(p.id)
		p.id = -1
		stats["gone"] += 1


## What happened to people since the last frame.
func _hear() -> void:
	var news := crowd.sim.take_news()
	for i in range(0, news.size(), 3):
		if not folk.has(news[i]):
			continue
		var p: Person = folk[news[i]]
		match news[i + 1]:
			0:
				_on_arrived(p)
			2, 3:
				if crowd.sim.alive(p.id):
					_use_phone(p, false)
				if p.busy == "sit": # up and away
					crowd.sim.set_sit(p.id, -1.0, 0.0, 0.25)
					crowd.sim.overlay(p.id, 0, PeopleCrowd.Over.NONE, 0.25) # hands off the lap
					p.busy = "about"
				stats["frights" if news[i + 1] == 2 else "leaps"] += 1
				if news[i + 2] == 0 and crowd.sim.alive(p.id): # they may be gone in the same moment
					var at := p.place()
					voices.shout(world.to_local_pos(at[0], at[1] + 1.6 * p.scale, at[2]), news[i + 1] == 3, crowd.cast.names[p.model].begins_with("f_"), p.style == 3)
			5: # nowhere to go, but a job needs them
				p.shown = 0.0
				p.fading = 1.0
			4:
				stats["vanished"] += 1
				folk.erase(p.id)
				p.id = -1


# --- Who is about ---

## How many people the streets near the player should hold.
func wanted() -> int:
	var share := level()
	if share <= 0.0:
		return 0
	return roundi(minf(_lengths[-1] / 10.0 * share, _most()) * busyness()) if not _lengths.is_empty() else 0


func _most() -> float:
	return MOST * minf(float(BY_PRESET.get(String(Settings.v("graphics/preset")), 1.0)), 1.0)


## What the settings ask for: 0 nobody, 1 as many as there should be.
func level() -> float:
	return float(LEVELS.get(String(Settings.v("people/density")), 1.0)) * float(BY_PRESET.get(String(Settings.v("graphics/preset")), 1.0))


## 0 to 1: how many are out at this hour and in this weather.
func busyness() -> float:
	var a := world.atmosphere as Node
	if a == null:
		return 0.8
	var h := float(a.get("time_hours"))
	var day := clampf(minf((h - 5.5) / 2.5, (23.8 - h) / 4.5), 0.0, 1.0)
	var out := lerpf(0.07, 1.0, day)
	out *= 1.0 - 0.55 * float(a.get("rain")) - 0.35 * float(a.get("snow"))
	return out * (0.75 if float(a.get("temperature")) < 0.0 else 1.0)


## The pavements within reach, with their lengths added up, each as much as it is lively. Made anew after a few steps.
func _list_streets(here: Vector2) -> void:
	var ahead := Vector2(0.0, -1.0)
	if player != null and is_instance_valid(player):
		var way := -player.global_transform.basis.z
		ahead = Vector2(way.x, way.z).normalized()
	if here.distance_to(_listed_at) > 150.0: # a jump to another place, or the first time
		_filling = true
		_filling_since = clock
		_streets_there = 0
	elif here.distance_to(_listed_at) < 20.0 and _listed == walkways.version and ahead.dot(_listed_ahead) > 0.9:
		return
	_listed_at = here
	_listed_ahead = ahead
	_listed = walkways.version
	_streets.clear()
	_lengths.clear()
	var sum := 0.0
	for id: int in walkways.ways:
		var w: Walkways.Way = walkways.ways[id]
		if w.kind == Walkways.Kind.CROSSING or w.length < 4.0 or w.mid.distance_to(here) - w.length * 0.5 > FAR - 15.0:
			continue
		sum += w.length * w.lively * _worth(w.mid - here, w.length, ahead)
		_streets.append(id)
		_lengths.append(sum)


## There are only so many people: most of them belong in the streets round the player and ahead, few in those left behind.
static func _worth(to: Vector2, length: float, ahead: Vector2) -> float:
	var d := maxf(to.length() - length * 0.5, 0.0)
	if d < 60.0:
		return 1.8
	var side := to.normalized().dot(ahead)
	return 1.8 if side > 0.55 else (1.0 if side > -0.3 else 0.3)


func _manage(cam: Camera3D) -> void:
	var here := Vector2(eye.x + world.origin_x, eye.z + world.origin_z)
	var far := crowd.sim.distances(here.x, here.y)
	var aim := wanted()
	var loose := 0
	var spare := 2 if _short < 8 and aim >= roundi(_most() * busyness()) else 0
	for id: int in folk.keys():
		var p: Person = folk[id]
		if p.job:
			continue
		var d := far[id]
		if _filling and d > FAR + 60.0: # the player has jumped away from them
			_drop(p)
			continue
		if p.spot == null:
			loose += 1
		if d > FAR:
			p.fading = -1.0
			continue
		if d < NEAR or loose <= aim + 6 and aim > 0 and (spare <= 0 or d < 100.0 or p.spot != null):
			continue
		var at := crowd.sim.get_place(id)
		if (loose > aim + 6 or aim == 0) and (d > SEEN or d > NEAR and not in_view(cam, world.to_local_pos(at[0], at[1] + 1.0, at[2]))):
			p.fading = -1.0
		elif spare > 0 and d > 100.0 and p.spot == null and _worth(Vector2(at[0], at[2]) - here, 0.0, _listed_ahead) < 0.5 and not in_view(cam, world.to_local_pos(at[0], at[1] + 1.0, at[2])):
			spare -= 1 # left behind: somebody else can be ahead instead
			p.fading = -1.0
	_short = aim - loose
	if _filling:
		_fill(cam, here, 60)
		loose = aim - _short
	if not _filling:
		return
	# Full once the streets are all there, too; but not for long after that, or people would appear in plain sight.
	var there := world.roads.ready_share() >= 1.0 and walkways.settled()
	_streets_there = _streets_there + 1 if there else 0
	_filled = minf(loose / maxf(aim, 1.0), 0.99)
	if _streets_there > 2 and (loose >= aim * 0.95 or _streets_there > 24) or clock > _filling_since + 30.0:
		_filling = false


## How much of the crowd is out in the streets, 0 to 1: the loading screen stays until everyone is there.
func ready_share() -> float:
	return _filled if _filling else 1.0


## Lets people into the streets, so many tries at most.
func _fill(cam: Camera3D, here: Vector2, tries: int) -> void:
	while _short > 0 and tries > 0:
		tries -= 1
		_short -= _try_spawn(cam, here)


func in_view(cam: Camera3D, p: Vector3) -> bool:
	return cam.is_position_in_frustum(p) or cam.is_position_in_frustum(p + Vector3.UP * 0.9)


## Whether somebody there would be seen: in view, and not behind a house. A lamp post hides nobody.
func _seen(cam: Camera3D, p: Vector3) -> bool:
	if not in_view(cam, p):
		return false
	var from := cam.global_position
	var side := (p - from).cross(Vector3.UP).normalized() * 0.7
	var space := get_world_3d().direct_space_state
	for k: float in [-1.0, 1.0]:
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(from, p + side * k + Vector3.UP * 0.7, 1)).is_empty():
			return true
	return false


func _try_spawn(cam: Camera3D, here: Vector2) -> int:
	if _streets.is_empty():
		return 0
	var w: Walkways.Way = walkways.ways.get(_streets[mini(_lengths.bsearch(_rng.randf() * _lengths[-1]), _streets.size() - 1)])
	if w == null:
		return 0
	var along := _rng.randf_range(1.0, w.length - 1.0)
	var s := Walkways.spot(w, along)
	var d := Vector2(s[0], s[2]).distance_to(here)
	if d > FAR - 15.0:
		return 0
	if not _filling and d < NEAR:
		return 0
	var seen := not _filling and _seen(cam, world.to_local_pos(s[0], s[1] + 1.0, s[2]))
	if seen and d < SEEN:
		return 0
	if not crowd.sim.near_line(PackedFloat64Array([s[0], s[2], s[0] + s[3], s[2] + s[4]]), 0.9).is_empty():
		return 0
	var instant := _filling or not seen
	var roll := _rng.randf()
	if roll < 0.13 and w.kind != Walkways.Kind.LINK:
		return _spawn_talkers(w, s, instant)
	var forward := _rng.randf() < 0.5
	var a := world.atmosphere as Node
	var jogs := _rng.randf() < 0.035 and (a == null or float(a.get("daylight")) > 0.3 and float(a.get("rain")) < 0.3 and float(a.get("temperature")) > 4.0)
	var p := _make(_pick("jogger" if jogs else ""), s, atan2(-s[3], -s[4]) + (0.0 if forward else PI), instant)
	if p == null:
		return 0
	if jogs:
		p.pace = _rng.randf_range(2.6, 3.3)
		p.lat = _own_lat(w, forward)
		_start(p, w, along, forward)
		return 1
	p.lat = _own_lat(w, forward)
	_dress_up(p, true)
	_start(p, w, along, forward)
	if roll > 0.8 and p.style != 3:
		# Two together: a couple, friends, or a grown-up with a child.
		var child := _by_tag.has("child") and _rng.randf() < 0.35
		var other := _make(_pick("child") if child else _pick(), s, 0.0, instant)
		if other != null:
			p.pace = minf(p.pace, other.pace) if not child else 1.12
			other.with = p
			other.pace = p.pace
			_dress_up(other, false)
			_start(p, w, along, forward)
			return 2
	elif roll > 0.72 and p.style < 3 and world.animals != null and p.carries & 0b11110 == 0:
		# Out with the dog: the lead is in the left hand.
		crowd.sim.overlay(p.id, 1, PeopleCrowd.Over.LEAD, 0.0)
		(world.animals as Animals).give_dog(p)
	return 1


func _own_lat(w: Walkways.Way, forward: bool) -> float:
	var l := -w.room_left * 0.85 if forward else -w.room_right * 0.85
	var r := w.room_right * 0.85 if forward else w.room_left * 0.85
	return lerpf(l, r, clampf(0.55 + _rng.randfn(0.0, 0.25), 0.0, 1.0))


## Two who have met and stand talking at the back of the pavement.
func _spawn_talkers(w: Walkways.Way, s: PackedFloat64Array, instant: bool) -> int:
	if w.kind != Walkways.Kind.STREET:
		return 0
	var back := -w.room_left if w.kerb_right else w.room_right
	var at := PackedFloat64Array([s[0] - s[4] * back * 0.8, s[1], s[2] + s[3] * back * 0.8])
	var pair := talkers(at, atan2(s[4], s[3]) + _rng.randf_range(-0.5, 0.5), instant)
	for p in pair:
		p.way = w.id
	return pair.size()


## Two who stand and talk, either side of a place, on a line at some angle.
func talkers(at: PackedFloat64Array, angle: float, instant: bool) -> Array[Person]:
	var ax := cos(angle)
	var az := sin(angle)
	var pair: Array[Person] = []
	var apart := 0.64 if wet() else 0.48 # room for umbrellas
	for k: float in [-1.0, 1.0]:
		var p := _make(_pick(), PackedFloat64Array([at[0] + ax * apart * k, at[1], at[2] + az * apart * k]), atan2(ax * k, az * k), instant)
		if p == null:
			break
		p.busy = "talk"
		p.until = clock + _rng.randf_range(20.0, 90.0)
		_dress_up(p, false)
		crowd.sim.play(p.id, p.idle, 0.0)
		pair.append(p)
	if pair.size() == 2:
		pair[0].with = pair[1]
		pair[1].with = pair[0]
		_take_turns(pair[0])
	return pair


## One person who stands somewhere, dressed for the weather. dry: under a roof, where nobody holds an umbrella up.
func somebody(at: PackedFloat64Array, yaw: float, instant: bool, alone: bool, dry: bool = false, beside: Array[Person] = []) -> Person:
	var p := _make(_pick("", beside), at, yaw, instant)
	if p != null:
		_dress_up(p, alone, dry)
		crowd.sim.play(p.id, p.idle, 0.0)
	return p


## Seats somebody where they stand, on something this high.
func sit_on(p: Person, height: float) -> void:
	var sim := crowd.sim
	sim.play(p.id, PeopleCrowd.Clip.SIT, 0.0)
	sim.set_sit(p.id, height, 0.40, 0.0)
	var reads := p.carries & (1 << PeopleCrowd.Prop.PHONE) != 0
	sim.overlay(p.id, 0, PeopleCrowd.Over.PHONE_READ if reads else PeopleCrowd.Over.LAP, 0.0)
	sim.set_props(p.id, p.carries & (1 << PeopleCrowd.Prop.PHONE))
	p.busy = "sit"
	p.spot = gatherings.bench
	p.until = clock + _rng.randf_range(1.0, 9.0)


func wet() -> bool:
	var a := world.atmosphere
	return a != null and (float(a.get("rain")) > 0.08 or float(a.get("snow")) > 0.08)


func _take_turns(p: Person) -> void:
	var o := p.with
	if o == null or not o.alive() or not p.alive():
		return
	var over := PeopleCrowd.Over.TALK if _rng.randf() < 0.55 else PeopleCrowd.Over.TALK_B
	if p.carries & 1:
		over = PeopleCrowd.Over.NONE # one hand holds the umbrella
	crowd.sim.overlay(p.id, 0, over, 0.6)
	crowd.sim.overlay(o.id, 0, PeopleCrowd.Over.LISTEN, 0.6)
	crowd.sim.set_talking(p.id, true)
	crowd.sim.set_talking(o.id, false)
	p.gate_wait = clock + _rng.randf_range(3.0, 8.0)
	o.gate_wait = 1e12


## Somebody for this weather and hour, or with a given tag.
func _pick(tag: String = "", beside: Array[Person] = []) -> int:
	if tag == "":
		var a := world.atmosphere as Node
		var warm := float(a.get("temperature")) if a != null else 18.0
		var rain := float(a.get("rain")) if a != null else 0.0
		var h := float(a.get("time_hours")) if a != null else 12.0
		var r := _rng.randf()
		if rain > 0.15 and r < 0.4:
			tag = "rain"
		elif r > 0.94 and h > 7.0 and h < 17.0:
			tag = "worker" if warm > 9.0 else "worker_cold"
		elif r > 0.80 and h > 7.0 and h < 19.5 and warm > 6.0:
			tag = "business"
		elif warm < 9.0:
			tag = "winter"
		elif warm < 17.0:
			tag = "cool" if r < 0.55 else "everyday"
		else:
			tag = "summer" if r < 0.6 else "everyday"
	var list: Array = _by_tag.get(tag, _by_tag["everyday"])
	var found: int = list[0]
	for i in 12:
		var m: int = list[_rng.randi() % list.size()]
		if tag != "child" and crowd.cast.tags[m].has("child"):
			continue
		found = m
		if not _lately.has(m) and not beside.any(func(o: Person) -> bool: return o.model == m): # no twins side by side
			break
	_lately.append(found)
	if _lately.size() > 5:
		_lately.pop_front()
	return found


func _make(model: int, at: PackedFloat64Array, yaw: float, instant: bool, seed_value: int = -1) -> Person:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value if seed_value >= 0 else _rng.randi()
	var p := Person.new()
	p.people = self
	p.model = model
	p.look_seed = rng.seed
	p.scale = rng.randf_range(0.965, 1.035)
	var age := crowd.cast.age[model]
	p.style = 3 if age < 14.0 else (2 if age > 68.0 else (0 if crowd.cast.gender[model] > 0.5 else 1))
	p.idle = [PeopleCrowd.Clip.STAND, PeopleCrowd.Clip.STAND_F, PeopleCrowd.Clip.STAND_OLD, PeopleCrowd.Clip.STAND][p.style]
	if p.style < 2 and rng.randf() < 0.4:
		p.idle = PeopleCrowd.Clip.SHIFT
	p.pace = [1.38, 1.32, 0.82, 1.15][p.style] * rng.randf_range(0.86, 1.18)
	p.id = crowd.sim.add(model, at[0], at[1], at[2], yaw, p.scale, crowd.colours(model, rng), rng.randi() & 0x7fffffff)
	if p.id < 0:
		return null
	crowd.sim.set_gait(p.id, p.style, p.idle)
	folk[p.id] = p
	p.door_next = clock + _rng.randf_range(2.0, 20.0)
	if not instant:
		p.shown = 0.0
		p.fading = 1.0
		crowd.sim.set_visible(p.id, 0.0)
	stats["spawned"] += 1
	return p


## What they carry and do with their hands.
func _dress_up(p: Person, alone: bool, dry: bool = false) -> void:
	var sim := crowd.sim
	var a := world.atmosphere as Node
	var rain := maxf(float(a.get("rain")), float(a.get("snow")) * 0.4) if a != null and not dry else 0.0
	var tags := crowd.cast.tags[p.model]
	var props := 0
	var right := 0
	var left := 0
	if p.style == 2 and _rng.randf() < 0.5:
		props |= 1 << PeopleCrowd.Prop.STICK
		right = PeopleCrowd.Over.STICK
	elif rain > 0.12 and not tags.has("rain") and p.style != 3 and _rng.randf() < 0.75:
		props |= 1 << PeopleCrowd.Prop.UMBRELLA
		right = PeopleCrowd.Over.UMBRELLA
		sim.set_tilt(p.id, _rng.randf_range(3.0, 12.0), _rng.randf_range(-5.0, 3.0))
	elif alone and p.style < 2 and _rng.randf() < 0.17:
		props |= 1 << PeopleCrowd.Prop.PHONE
		right = PeopleCrowd.Over.PHONE_READ if _rng.randf() < 0.6 else PeopleCrowd.Over.PHONE_EAR
		sim.set_talking(p.id, right == PeopleCrowd.Over.PHONE_EAR)
		p.phone = right
		p.phone_away = 0.0
	var r := _rng.randf()
	if p.style != 3:
		if tags.has("business") and r < 0.45:
			props |= 1 << (PeopleCrowd.Prop.BRIEFCASE if p.style != 1 else PeopleCrowd.Prop.HANDBAG)
			left = PeopleCrowd.Over.BAG
		elif p.style == 1 and r < 0.35:
			props |= 1 << PeopleCrowd.Prop.HANDBAG
			left = PeopleCrowd.Over.BAG
		elif r > 0.8:
			props |= 1 << PeopleCrowd.Prop.SHOPPING
			left = PeopleCrowd.Over.BAG
	if (tags.has("student") or p.style == 3) and _rng.randf() < 0.55:
		props |= 1 << PeopleCrowd.Prop.BACKPACK
	p.carries = props
	sim.set_props(p.id, props)
	sim.overlay(p.id, 0, right, 0.0)
	sim.overlay(p.id, 1, left, 0.0)


## Puts the phone away before the kerb and when a car frightens them, and takes it out again later.
func _use_phone(p: Person, on: bool) -> void:
	if p.phone == 0 or on == (p.phone_away == 0.0):
		return
	p.phone_away = 0.0 if on else clock
	crowd.sim.set_props(p.id, p.carries if on else p.carries & ~(1 << PeopleCrowd.Prop.PHONE))
	crowd.sim.overlay(p.id, 0, p.phone if on else PeopleCrowd.Over.NONE, 0.5)
	crowd.sim.set_talking(p.id, on and p.phone == PeopleCrowd.Over.PHONE_EAR)


# --- Where they go ---

func _start(p: Person, w: Walkways.Way, along: float, forward: bool) -> void:
	p.way = w.id
	p.way_forward = forward
	var line := Walkways.line(w, p.way_forward)
	var done := along if p.way_forward else w.length - along
	p.points = _tail(line, done)
	p.gates.clear()
	_extend(p)
	_send(p)


## What is left of a line after some metres of it.
static func _tail(line: PackedFloat64Array, done: float) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var left := done
	for i in line.size() / 3 - 1:
		var a := i * 3
		var dx := line[a + 3] - line[a]
		var dz := line[a + 5] - line[a + 2]
		var l := sqrt(dx * dx + dz * dz)
		if out.is_empty():
			if left <= l:
				var t := left / maxf(l, 0.001)
				out.append_array(PackedFloat64Array([line[a] + dx * t, lerpf(line[a + 1], line[a + 4], t), line[a + 2] + dz * t]))
			else:
				left -= l
				continue
		out.append_array(line.slice(a + 3, a + 6))
	if out.is_empty():
		out = line.slice(line.size() - 3)
	return out


static func _measure(line: PackedFloat64Array) -> float:
	var l := 0.0
	for i in line.size() / 3 - 1:
		l += Vector2(line[i * 3 + 3] - line[i * 3], line[i * 3 + 5] - line[i * 3 + 2]).length()
	return l


## Adds the ways that come after the last one, up to and over the next choice.
func _extend(p: Person) -> bool:
	for step in 3:
		if not walkways.ways.has(p.way):
			return false
		var w: Walkways.Way = walkways.ways[p.way]
		var join := w.to if p.way_forward else w.from
		var next: Array = []
		if not join.is_empty() and walkways.joins.has(join):
			for e: Array in walkways.joins[join]:
				if e[0] != p.way:
					next.append(e)
		if next.is_empty():
			# The end of the pavement: turn round.
			p.way_forward = not p.way_forward
			p.points.append_array(Walkways.line(w, p.way_forward).slice(3))
			p.lat = -p.lat
			return true
		var pick: Array = next[_rng.randi() % next.size()]
		var n: Walkways.Way = walkways.ways[pick[0]]
		if n.kind == Walkways.Kind.CROSSING and next.size() > 1 and _rng.randf() < 0.35:
			for e: Array in next:
				if (walkways.ways[e[0]] as Walkways.Way).kind != Walkways.Kind.CROSSING:
					pick = e
					n = walkways.ways[pick[0]]
					break
		p.way = pick[0]
		p.way_forward = pick[1]
		if n.kind == Walkways.Kind.CROSSING:
			p.gates.append([_measure(p.points), n.id])
		p.points.append_array(Walkways.line(n, p.way_forward).slice(3))
		if n.kind == Walkways.Kind.STREET:
			break
	return true


## Hands the line to the native crowd, for the person and whoever walks with them.
func _send(p: Person) -> void:
	var w: Walkways.Way = walkways.ways.get(p.way)
	var room := Vector2(0.85, 0.85)
	if w != null:
		room = Vector2(w.room_left, w.room_right) if p.way_forward else Vector2(w.room_right, w.room_left)
	var lat := clampf(p.lat, -room.x, room.y)
	var group: Array[Person] = [p]
	for id: int in folk:
		var o: Person = folk[id]
		if o.with == p and o.busy == "":
			group.append(o)
	for i in group.size():
		var o := group[i]
		var at := lat
		if group.size() == 2: # side by side
			at = clampf((room.y - room.x) * 0.5, -room.x + 0.31, room.y - 0.31) + (0.33 if i == 0 else -0.33)
		crowd.sim.follow(o.id, p.points, p.pace, at, room.x, room.y)
		crowd.sim.hold(o.id, float(p.gates[0][0]) - 0.3 if not p.gates.is_empty() else -1.0)


## Looks after a few people each frame: new ways to go, crossings, and those who have talked enough.
func _plan() -> void:
	var ids := folk.keys()
	if ids.is_empty():
		return
	for k in mini(ceili(ids.size() / 12.0), ids.size()):
		_turn = (_turn + 1) % ids.size()
		if not folk.has(ids[_turn]):
			continue
		var p: Person = folk[ids[_turn]]
		if p.id in waving and clock > float(waving[p.id]):
			waving.erase(p.id)
			crowd.sim.overlay(p.id, 0, 0, 0.35)
		if p.busy == "talk":
			_mind_talk(p)
		elif p.busy != "":
			_mind_job(p)
		elif p.with != null:
			if not p.with.alive():
				p.with = null
				p.way = 0
				p.fading = -1.0
		else:
			_mind_walk(p)


func _mind_talk(p: Person) -> void:
	if p.with == null or not p.with.alive() or clock > p.until:
		var o := p.with
		for q: Person in [p, o]:
			if q != null and q.alive():
				q.with = null
				q.busy = ""
				crowd.sim.set_talking(q.id, false)
				crowd.sim.overlay(q.id, 0, PeopleCrowd.Over.UMBRELLA if q.carries & 1 else 0, 0.5)
				if q.spot != null:
					q.busy = "about"
				else:
					_rejoin(q)
	elif clock > p.gate_wait:
		_take_turns(p.with)


## Puts somebody who stood still back on the way they stand by.
func _rejoin(p: Person) -> void:
	if not walkways.ways.has(p.way):
		p.fading = -1.0
		return
	var w: Walkways.Way = walkways.ways[p.way]
	var at := p.place()
	var best := 0.0
	var near := 1e12
	var along := 0.0
	while along < w.length:
		var s := Walkways.spot(w, along)
		var d := Vector2(s[0] - at[0], s[2] - at[2]).length()
		if d < near:
			near = d
			best = along
		along += 1.0
	var forward := _rng.randf() < 0.5
	p.lat = _own_lat(w, forward)
	_start(p, w, best, forward)


## For somebody whom a job has let go: on along the nearest pavement. True while there is nothing else to do for them.
func _find_way(p: Person) -> bool:
	var at := p.place()
	var best: Walkways.Way = null
	var least := 15.0
	for w: Walkways.Way in walkways.ways.values():
		if w.kind != Walkways.Kind.STREET or w.mid.distance_to(Vector2(at[0], at[2])) > w.length * 0.5 + 20.0:
			continue
		var along := 1.0
		while along < w.length:
			var s := Walkways.spot(w, along)
			var d := Vector2(s[0] - at[0], s[2] - at[2]).length()
			if d < least:
				least = d
				best = w
			along += 3.0
	if best != null:
		p.way = best.id
		_rejoin(p)
		return true
	var cam := get_viewport().get_camera_3d()
	if cam == null or world.to_local_pos(at[0], at[1], at[2]).distance_to(eye) > NEAR and not in_view(cam, world.to_local_pos(at[0], at[1] + 1.0, at[2])):
		p.fading = -1.0 # no pavement here: forgotten when out of sight
	return true


func _mind_walk(p: Person) -> void:
	var sim := crowd.sim
	var doing := sim.doing(p.id)
	if doing >= 4: # getting clear of a car
		return
	var done := sim.path_done(p.id)
	if p.phone != 0:
		var kerb := p.on_crossing != 0 or not p.gates.is_empty() and done > float(p.gates[0][0]) - 5.0
		if kerb or clock > p.phone_away + 8.0:
			_use_phone(p, not kerb)
	if p.on_crossing != 0 and done > p.crossing_end - 0.8:
		p.on_crossing = 0
	if not p.gates.is_empty():
		var gate: Array = p.gates[0]
		if not walkways.ways.has(gate[1]):
			p.fading = -1.0
			return
		if done > float(gate[0]) - 2.2:
			var w: Walkways.Way = walkways.ways[gate[1]]
			if p.gate_wait <= 0.0:
				p.gate_wait = clock
			var there := p.with == null or true
			if there and may_cross(w):
				p.crossing_end = float(gate[0]) + w.length
				p.gates.pop_front()
				p.gate_wait = 0.0
				p.on_crossing = w.id
				stats["crossed"] += 1
				for id: int in folk:
					if id == p.id or (folk[id] as Person).with == p and (folk[id] as Person).busy == "":
						sim.hold(id, float(p.gates[0][0]) - 0.3 if not p.gates.is_empty() else -1.0)
			else:
				var traffic := world.traffic as Traffic
				if traffic != null and traffic.signals.has(w.node):
					traffic.ask_to_cross(w.node, w.road)
				# A look at the cars, left and right.
				if doing == 2:
					sim.look_at(p.id, 55.0 * signf(sin(clock * 1.1 + p.id)), 0.0)
			return
	if clock > p.door_next and p.gates.is_empty() and p.on_crossing == 0 and _go_in(p):
		return
	if p.way == 0 and _find_way(p):
		return
	if sim.path_left(p.id) < 5.0:
		sim.look_at(p.id, 0.0, 0.0)
		p.points = _tail(p.points, done)
		for g: Array in p.gates:
			g[0] = float(g[0]) - done
		p.crossing_end -= done
		if not _extend(p):
			p.fading = -1.0
			return
		_send(p)


## Now and then somebody goes into a building they come past, and somebody else comes out.
func _go_in(p: Person) -> bool:
	p.door_next = clock + _rng.randf_range(4.0, 9.0)
	if _rng.randf() > 0.22 or p.pace > 2.0:
		return false
	for id: int in folk:
		if (folk[id] as Person).with == p:
			return false
	var w: Walkways.Way = walkways.ways.get(p.way)
	if w == null or w.kind != Walkways.Kind.STREET or crowd.sim.path_done(p.id) < 1.0:
		return false
	var at := p.place()
	var door := gatherings.door_near(at[0], at[2], 8.0)
	if door.is_empty() or not gatherings.way_to_door(at[0], at[1], at[2], door):
		return false
	var out := Vector2(sin(float(door[3])), cos(float(door[3])))
	var foot := PackedFloat64Array([float(door[0]) + out.x * 0.7, door[1], float(door[2]) + out.y * 0.7])
	var line := foot.duplicate()
	line.append_array(PackedFloat64Array([float(door[0]) + out.x * 0.05, door[1], float(door[2]) + out.y * 0.05]))
	stats["entered"] += 1
	walk_line(p, line, p.pace)
	p.busy = "enter"
	if _rng.randf() < 0.9 and folk.size() < MOST:
		_come_out(w, door, foot, at)
	return true


func _come_out(w: Walkways.Way, door: Array, foot: PackedFloat64Array, to: PackedFloat64Array) -> void:
	var q := _make(_pick(), PackedFloat64Array([door[0], door[1], door[2]]), float(door[3]) + PI, false)
	if q == null:
		return
	_dress_up(q, true)
	q.way = w.id
	q.busy = "exit"
	q.door_next = clock + 60.0
	var line := foot.duplicate()
	line.append_array(to.slice(0, 3))
	walk_line(q, line, q.pace)
	crowd.sim.hold(q.id, -1.0)


func _on_arrived(p: Person) -> void:
	if p.busy == "walk":
		p.busy = "wait"
		p.arrived.emit()
	elif p.busy != "":
		_mind_job(p)


## Whether somebody may step off the kerb: the cars on that street have a red light, or nothing is coming.
func may_cross(w: Walkways.Way) -> bool:
	var traffic := world.traffic as Traffic
	if traffic != null and traffic.signals.has(w.node):
		if traffic.signal_state(w.node, w.road) != Traffic.SIG_RED:
			return false
	var need := w.length / 1.25
	var at := world.to_local_pos(w.mid.x, 0.0, w.mid.y)
	for i in _threats.size():
		var c := _threats[i]
		if not is_instance_valid(c):
			continue
		var speed := (c as TrafficCar).speed if c is TrafficCar else (c as Vehicle).linear_velocity.length()
		var to := Vector2(at.x - c.global_position.x, at.z - c.global_position.z)
		var d := to.length()
		if d < 5.0:
			return false
		if speed < 0.5 or d > maxf(14.0, speed * need):
			continue
		var h := (c as TrafficCar).heading if c is TrafficCar else (c as Vehicle).linear_velocity.normalized()
		if (to / d).dot(Vector2(h.x, h.z)) > 0.35 and not (c is TrafficCar and (c as TrafficCar).allowed < 0.6):
			return false
	return true


# --- For traffic ---

## The nearest person on the road ahead of a car, or about to step onto a crossing there: metres to them, or INF.
## at is in the scene; heading is the way of travel. Whoever is less than from ahead is beside it and not in its way:
## they wait for the car to go, so it must not wait for them.
func on_road_ahead(at: Vector3, heading: Vector3, reach: float, half_width: float = 1.3, from: float = -INF) -> float:
	var x := at.x + world.origin_x
	var z := at.z + world.origin_z
	var best := INF
	for id: int in crowd.sim.near_line(PackedFloat64Array([x, z, x + heading.x * reach, z + heading.z * reach]), half_width):
		# Those on the pavement beside a bend are in line with the car, but not in its way.
		var who: Person = folk.get(id)
		if who == null or who.busy in ["talk", "stop", "about", "stroll", "sit", "enter", "exit"] and crowd.sim.doing(id) < 4 or who.busy == "" and who.on_crossing == 0 and (who.with == null or who.with.on_crossing == 0) and crowd.sim.doing(id) < 4 or who.vehicle != null and who.busy != "to_door":
			continue
		var p := crowd.sim.get_place(id)
		var ahead := (p[0] - x) * heading.x + (p[2] - z) * heading.z
		if ahead >= from:
			best = minf(best, maxf(0.0, ahead))
	return best


# --- For jobs ---

## Somebody who waits at a place for a taxi or bus. at: scene position; facing: the way they look; the same seed always
## gives the same person. They stay until the job lets them go with release().
func spawn_waiting(at: Vector3, facing: Vector3, look_seed: int) -> Person:
	var keep := _rng.state
	_rng.seed = look_seed
	var lately := _lately
	_lately = [] # whoever else is about makes no difference
	var p := _make(_pick(), PackedFloat64Array([at.x + world.origin_x, at.y, at.z + world.origin_z]), atan2(-facing.x, -facing.z), true, look_seed)
	if p != null:
		p.job = true
		crowd.sim.set_kept(p.id, true)
		p.busy = "wait"
		_dress_up(p, false)
		crowd.sim.play(p.id, p.idle, 0.0)
	_rng.state = keep
	_lately = lately
	return p


func _world_line(p: Person, line: Variant) -> PackedFloat64Array:
	var out := p.place().slice(0, 3)
	if line is PackedFloat64Array:
		out.append_array(line)
	else:
		for v: Vector3 in line:
			out.append_array(PackedFloat64Array([v.x + world.origin_x, v.y, v.z + world.origin_z]))
	return out


func walk(p: Person, line: Variant, speed: float) -> void:
	if not p.alive():
		return
	p.busy = "walk"
	p.points = _world_line(p, line)
	crowd.sim.set_loose(p.id, true)
	crowd.sim.follow(p.id, p.points, speed if speed > 0.0 else p.pace, 0.0, 0.6, 0.6)
	p.pushes = false
	crowd.sim.set_pushing(p.id, false)
	p.due = clock + crowd.sim.path_left(p.id) / minf(speed if speed > 0.0 else p.pace, p.pace) * 1.5 + PATIENCE


# Getting in and out. While somebody is at it, they are placed by hand in the vehicle's own axes, step by step:
# [seconds, position of the hips over the ground or floor, height of hips over feet (0 standing), way they face, clip]

const PATIENCE := 12.0 # seconds that somebody of a job may take longer than the way needs
const HIDE := 0.9 # seconds to go at a door that cannot open and be in the seat
const FLOOR := 0.30 # a car's floor under its door sill, when the seat does not tell


## The door by name, or the nearest one to the person that is not the driver's.
func find_door(v: Node3D, which: Variant, near: Vector3) -> Dictionary:
	var doors: Array = v.spec.get("doors", [])
	if which is Dictionary:
		return which
	var best: Dictionary = {}
	var least := INF
	for d: Dictionary in doors:
		if which is String and d["name"] == which:
			return d
		# A door that really opens comes before one that is only drawn on.
		var d2 := near.distance_to(v.to_global(d["step"])) + (0.0 if _opens(v, d) else 30.0)
		if d["name"] != "driver" and d2 < least:
			best = d
			least = d2
	if best.is_empty():
		# A vehicle without a list: beside the front passenger's seat.
		var seat: Vector3 = v.spec["seat"]
		var side := -signf(seat.x)
		var half := float(v.spec["width"]) * 0.5
		best = {"name": "", "pos": Vector3(side * half, FLOOR, seat.z), "step": Vector3(side * (half + 0.55), 0.0, seat.z), "side": int(side), "kind": "hinged"}
	return best


## A free seat for somebody who comes in by a door: hips, in the vehicle's axes.
func find_seat(v: Node3D, door: Dictionary) -> Vector3:
	var points: Array = v.spec.get("seat_points", [])
	var best := Vector3.INF
	var at: Vector3 = door["pos"]
	for s: Vector3 in points:
		var taken := false
		for id: int in folk:
			var o: Person = folk[id]
			if o.vehicle == v and o.seat.distance_to(s) < 0.2:
				taken = true
		if not taken and (best == Vector3.INF or s.distance_squared_to(at) < best.distance_squared_to(at)):
			best = s
	if best == Vector3.INF and door["kind"] == "plug":
		# Every seat taken: standing room along the aisle, by the poles. Below 0 means on their feet.
		var n := 0
		for id: int in folk:
			if (folk[id] as Person).vehicle == v and (folk[id] as Person).seat.y < 0.0:
				n += 1
		return Vector3(0.28 if n % 2 == 0 else -0.28, -1.0, at.z + 1.1 + 0.55 * (n % 9))
	if best == Vector3.INF:
		var seat: Vector3 = v.spec["seat"]
		best = Vector3(-seat.x, seat.y - 0.62, seat.z + 0.05)
	return best


func _frame_of(v: Node3D) -> int:
	if not _frames.has(v):
		var n := 0
		while _frames.values().has(n):
			n += 1
		_frames[v] = n
		crowd.sim.move_frame(n, v.get_global_transform_interpolated())
	return _frames[v]


## The doors of a vehicle that can move, or null.
func _doors_of(v: Node3D) -> Object:
	if v.get("doors") is Object:
		return v.get("doors")
	for c in v.get_children():
		if c is VehicleVisual:
			var doors: Variant = c.get("doors")
			return doors as Object if doors is Object and (doors as Object).has_method("is_open") else null
	return null


func _opens(v: Node3D, door: Dictionary) -> bool:
	var doors := _doors_of(v)
	return doors != null and (doors.call("names") as Array).has(door["name"])


func _door_open(p: Person, on: bool) -> void:
	var doors := _doors_of(p.vehicle)
	if doors == null:
		return
	if not on:
		# Held open for the next one.
		for id: int in folk:
			var o: Person = folk[id]
			if o != p and o.vehicle == p.vehicle and o.busy in ["at_door", "board", "leave"] and o.door["name"] == p.door["name"]:
				return
	doors.call("open", p.door["name"], on)


func _door_ready(p: Person) -> bool:
	return p.past or not _opens(p.vehicle, p.door) or bool(_doors_of(p.vehicle).call("is_open", p.door["name"]))


## Where somebody waits for a door to open: behind the space that a hinged one swings through.
static func _stand_at(door: Dictionary) -> Vector3:
	var step: Vector3 = door["step"]
	var out := (0.22 if door["kind"] == "hinged" else 0.0) - float(door.get("tight", 0.0))
	return step + Vector3(float(door["side"]) * out, 0.0, 0.5 if door["kind"] == "hinged" else 0.0)


## The same door, but with a place to stand closer to the vehicle where a parked car leaves little room beside it.
func _with_room(v: Node3D, door: Dictionary) -> Dictionary:
	var beside: Array[TrafficCar] = []
	for c in _threats:
		if c != v and is_instance_valid(c) and c is TrafficCar and (c as TrafficCar).speed < 0.3 and c.global_position.distance_to(v.global_position) < 14.0:
			beside.append(c)
	if beside.is_empty():
		return door
	var out := door.duplicate()
	for k in 10:
		out["tight"] = k * 0.05
		var at := v.to_global(_stand_at(out))
		var free := true
		for c in beside:
			var d := at - c.global_position
			var along := d.x * c.heading.x + d.z * c.heading.z
			var across := d.x * c.heading.z - d.z * c.heading.x
			free = free and (absf(along) > c.length * 0.5 + 0.32 or absf(across) > c.half_w + 0.32)
		if free:
			return out
	return door


func board(p: Person, v: Node3D, which: Variant) -> void:
	if not p.alive():
		return
	var at := p.place()
	p.vehicle = v
	p.door = _with_room(v, find_door(v, which, world.to_local_pos(at[0], at[1], at[2])))
	p.seat = find_seat(v, p.door)
	p.home = at.slice(0, 3)
	var there := v.to_global(p.door["step"])
	p.door_was = Vector3(there.x + world.origin_x, there.y, there.z + world.origin_z)
	p.driving = 0.0
	p.again = false
	walk(p, _way_round(v, world.to_local_pos(at[0], at[1], at[2]), _stand_at(p.door)), 0.0)
	p.busy = "to_door"


## The way to a door without walking through the vehicle: round its corners when they are on the other side.
func _way_round(v: Node3D, from: Vector3, step: Vector3) -> PackedVector3Array:
	var out := PackedVector3Array()
	var a := v.to_local(from)
	var half_l := float(v.spec["length"]) * 0.5 + 0.6
	var half_w := absf(step.x)
	if signf(a.x) != signf(step.x) or absf(a.x) < half_w - 0.35:
		if absf(a.z) < half_l:
			var end := half_l if absf(half_l - a.z) + absf(half_l - step.z) < absf(-half_l - a.z) + absf(-half_l - step.z) else -half_l
			if absf(a.x) < half_w - 0.35 or signf(a.x) != signf(step.x):
				out.append(v.to_global(Vector3(signf(a.x) * maxf(absf(a.x), half_w), 0.0, end)))
			out.append(v.to_global(Vector3(step.x, 0.0, end)))
		else:
			out.append(v.to_global(Vector3(step.x, 0.0, signf(a.z) * half_l)))
	out.append(v.to_global(step))
	for i in out.size():
		out[i].y = _ground(out[i], from.y)
	return out


## The height of the ground at a place in the world, near a known height.
func ground(x: float, y: float, z: float) -> float:
	return _ground(world.to_local_pos(x, y, z), y)


## Walks along points in the world without telling a job about it.
func walk_line(p: Person, points: PackedFloat64Array, speed: float) -> void:
	p.points = p.place().slice(0, 3)
	p.points.append_array(points)
	crowd.sim.set_loose(p.id, true)
	crowd.sim.follow(p.id, p.points, speed, 0.0, 0.5, 0.5)


func _ground(p: Vector3, near: float) -> float:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, near + 1.0, p.z), Vector3(p.x, near - 1.5, p.z), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if not hit.is_empty() else near


## The steps of getting in. Backwards they are the steps of getting out.
func _steps_in(p: Person) -> Array:
	var d := p.door
	var side := float(d["side"])
	var step: Vector3 = d["step"]
	var sill: Vector3 = d["pos"]
	var out := -side * PI * 0.5 # facing away from the vehicle
	if p.past or not _opens(p.vehicle, d):
		# The model's door is part of its side: gone at the door, and there in the seat.
		var floor_y := clampf(p.seat.y - 0.30, 0.08, 1.2)
		return [
			[0.0, _stand_at(d), 0.0, side * PI * 0.5, PeopleCrowd.Clip.STAND],
			[0.6, step, 0.0, side * PI * 0.5, PeopleCrowd.Clip.WALK_SLOW],
			[HIDE, Vector3(p.seat.x, floor_y, p.seat.z), p.seat.y - floor_y, 0.0, PeopleCrowd.Clip.SIT_CAR],
		]
	if d["kind"] == "hinged" or p.seat.y < 0.95 and d["kind"] != "plug":
		var floor_y := clampf(p.seat.y - 0.30, 0.08, 1.2)
		var edge := Vector3(side * maxf(absf(p.seat.x) + 0.12, absf(sill.x) - 0.30), 0.0, p.seat.z)
		if p.seat.y > 0.95:
			# High up: climb first, then sit down.
			return [
				[0.0, _stand_at(d), 0.0, side * PI * 0.5, PeopleCrowd.Clip.STAND],
				[0.6, step, 0.0, side * PI * 0.5, PeopleCrowd.Clip.WALK_SLOW],
				[0.7, Vector3(sill.x, floor_y * 0.55, p.seat.z), 0.0, side * PI * 0.5, PeopleCrowd.Clip.WALK_SLOW],
				[0.7, Vector3(edge.x, floor_y, p.seat.z), 0.62, side * PI * 0.25, PeopleCrowd.Clip.CROUCH],
				[0.7, Vector3(p.seat.x, floor_y, p.seat.z), p.seat.y - floor_y, 0.0, PeopleCrowd.Clip.SIT_CAR],
			]
		return [
			[0.0, _stand_at(d), 0.0, side * PI * 0.5, PeopleCrowd.Clip.STAND],
			[0.6, step, 0.0, side * PI * 0.5, PeopleCrowd.Clip.WALK_SLOW],
			[0.55, Vector3(lerpf(step.x, sill.x, 0.45), 0.0, p.seat.z), 0.0, out, PeopleCrowd.Clip.STAND],
			[0.75, Vector3(edge.x, 0.0, p.seat.z), p.seat.y + 0.03, out, PeopleCrowd.Clip.SIT],
			[0.55, Vector3(lerpf(edge.x, p.seat.x, 0.55), floor_y * 0.8, p.seat.z), p.seat.y - floor_y * 0.8 + 0.03, out * 0.45, PeopleCrowd.Clip.SIT_CAR],
			[0.45, Vector3(p.seat.x, floor_y, p.seat.z), p.seat.y - floor_y, 0.0, PeopleCrowd.Clip.SIT_CAR],
		]
	# A bus or van: up the step and in on foot, then along to the seat.
	var deck := sill.y
	var aisle := Vector3(0.0, deck, sill.z)
	var way: Array = [
		[0.0, step, 0.0, side * PI * 0.5, PeopleCrowd.Clip.STAND],
		[0.75, Vector3(sill.x, deck * 0.55, sill.z), 0.0, side * PI * 0.5, PeopleCrowd.Clip.WALK_SLOW],
		[0.65, Vector3(sill.x * 0.62, deck, sill.z), 0.0, side * PI * 0.5, PeopleCrowd.Clip.WALK_SLOW],
		[0.8, aisle, 0.0, side * PI * 0.5, PeopleCrowd.Clip.WALK_SLOW],
	]
	var before := Vector3(0.0, deck, p.seat.z - 0.35)
	var length := absf(before.z - aisle.z)
	if length > 0.2:
		way.append([0.35, aisle, 0.0, PI if before.z > aisle.z else 0.0, PeopleCrowd.Clip.STAND])
		way.append([length / 0.95, before, 0.0, PI if before.z > aisle.z else 0.0, PeopleCrowd.Clip.WALK_SLOW])
	if p.seat.y < 0.0: # no seat free: stands and holds on
		way.append([0.5, Vector3(p.seat.x, deck, p.seat.z), 0.0, 0.0, PeopleCrowd.Clip.STAND])
		return way
	way.append([0.6, Vector3(p.seat.x, deck, p.seat.z - 0.3), 0.0, 0.0, PeopleCrowd.Clip.WALK_SLOW])
	way.append([0.8, Vector3(p.seat.x, deck, p.seat.z), p.seat.y - deck, 0.0, PeopleCrowd.Clip.SIT_BUS])
	return way


func leave(p: Person, v: Node3D, which: Variant, line: Variant) -> void:
	if not p.alive():
		return
	p.vehicle = v
	p.door = _with_room(v, find_door(v, which, v.to_global(p.seat)) if which != null or p.door.is_empty() else p.door)
	p.after = PackedFloat64Array()
	if line != null:
		p.after = _world_line(p, line).slice(3)
	p.after_here = PackedVector3Array()
	for i in range(0, p.after.size(), 3):
		p.after_here.append(v.to_local(world.to_local_pos(p.after[i], p.after[i + 1], p.after[i + 2])))
	var there := v.to_global(p.door["step"])
	p.door_was = Vector3(there.x + world.origin_x, there.y, there.z + world.origin_z)
	p.busy = "leave"
	p.due = clock + PATIENCE
	p.stage = -1
	p.until = 0.0
	_door_open(p, true)


## A passenger who is already in a seat, for a drive that begins with people on board.
func seat_down(p: Person, v: Node3D, which: Variant = null) -> void:
	p.vehicle = v
	p.door = find_door(v, which, v.global_position)
	p.seat = find_seat(v, p.door)
	_settle(p)


func _settle(p: Person) -> void:
	p.past = false
	var last: Array = _steps_in(p).back()
	crowd.sim.set_frame(p.id, _frame_of(p.vehicle), last[1], last[3])
	crowd.sim.play(p.id, last[4], 0.3)
	crowd.sim.set_sit(p.id, float(last[2]) if last[2] > 0.0 else -1.0, _legs(p, last), 0.2)
	crowd.sim.overlay(p.id, 0, PeopleCrowd.Over.LAP if last[2] > 0.0 else PeopleCrowd.Over.POLE, 0.4)
	crowd.sim.set_props(p.id, p.carries & (1 << PeopleCrowd.Prop.PHONE))
	p.busy = "ride"


func _legs(_p: Person, step: Array) -> float:
	if step[2] <= 0.0:
		return 0.0
	return 0.62 if step[4] == PeopleCrowd.Clip.SIT_CAR else 0.40


## Those who are getting in or out, every frame.
func _mind_doors(dt: float) -> void:
	for id: int in folk.keys():
		var p: Person = folk[id]
		if p.busy not in ["to_door", "at_door", "board", "leave"]:
			continue
		if not is_instance_valid(p.vehicle):
			p.vehicle = null
			p.busy = ""
			p.fading = -1.0
			continue
		if (p.busy == "to_door" or p.busy == "at_door") and _gone_off(p, dt):
			_leave_behind(p)
			continue
		if p.busy == "to_door":
			continue
		if p.busy == "at_door":
			if _door_ready(p) and clock > p.until:
				p.busy = "board"
				p.stage = 0
				var at := p.place()
				p.start = p.vehicle.to_local(world.to_local_pos(at[0], at[1], at[2]))
				p.inside = p.start
				p.inside_yaw = float(p.door["side"]) * PI * 0.5
				p.until = 0.0
				crowd.sim.set_props(p.id, p.carries & (1 << PeopleCrowd.Prop.PHONE))
				crowd.sim.overlay(p.id, 0, 0, 0.3)
				crowd.sim.overlay(p.id, 1, 0, 0.3)
			continue
		if p.busy == "leave" and p.stage < 0:
			if _speed(p.vehicle) > 0.4: # not before it stands
				p.due = clock + PATIENCE
				p.past = false
				if p.driving == 0.0:
					_door_open(p, false)
				p.driving = 1.0
				continue
			if p.driving != 0.0:
				p.driving = 0.0
				_door_open(p, true)
			if not _door_ready(p):
				continue
			crowd.sim.overlay(p.id, 0, 0, 0.3)
		var steps := _steps_in(p)
		var way := 1
		if p.busy == "leave":
			way = -1
			if p.stage < 0:
				p.stage = steps.size() - 1
				p.until = 0.0
		if _speed(p.vehicle) > 0.5: # it drives on
			var through := steps.size() == 3 and maxi(p.stage, p.stage + way) == 2 # half of that step is on one side of the door
			var inner := _inside(p, steps[p.stage + way]) if not through else (p.until < 0.5) == (way < 0)
			if way < 0 and p.job and (inner if through else _inside(p, steps[p.stage])): # they sit down again and wait
				p.stage -= 1
				p.until = 1.0 - p.until if p.until > 0.0 else 0.999
				p.busy = "board"
				p.again = true
				way = 1
			elif not inner:
				if p.shown < 1.0:
					p.fading = 1.0
				if way > 0:
					_put_down(p)
					_leave_behind(p)
				else:
					_step_off(p, true)
				continue
		var a: Array = steps[p.stage]
		var b: Array = steps[p.stage + way]
		if way > 0 and p.stage == 0:
			a[1] = p.start
		var seconds := maxf(float(b[0] if way > 0 else a[0]), 0.05) * (1.35 if p.style == 2 else 1.0)
		var hidden := steps.size() == 3 and maxi(p.stage, p.stage + way) == 2 # through a door that cannot open
		if p.until == 0.0 and not hidden: # this step begins
			var clip: int = b[4] if way > 0 else (b[4] if b[2] > 0.0 or a[4] != PeopleCrowd.Clip.WALK_SLOW else a[4])
			crowd.sim.play(p.id, clip, minf(0.35, seconds * 0.6))
			crowd.sim.set_speed(p.id, (a[1] as Vector3).distance_to(b[1]) / seconds if clip == PeopleCrowd.Clip.WALK_SLOW else 0.0)
			crowd.sim.set_sit(p.id, float(b[2]) if b[2] > 0.0 else -1.0, _legs(p, b), seconds)
		var before := p.until
		p.until += dt / seconds
		var t := clampf(p.until, 0.0, 1.0)
		if hidden:
			p.shown = clampf(absf(t - 0.5) * 2.4 - 0.2, 0.0, 1.0)
			crowd.sim.set_visible(p.id, p.shown)
			if before < 0.5 and t >= 0.5:
				crowd.sim.play(p.id, b[4], 0.0)
				crowd.sim.set_speed(p.id, 0.0)
				crowd.sim.set_sit(p.id, float(b[2]) if b[2] > 0.0 else -1.0, _legs(p, b), 0.0)
			a = a if t < 0.5 else b
			b = a
		var s := t if a[2] <= 0.0 and b[2] <= 0.0 and p.stage + way != 0 else smoothstep(0.0, 1.0, t)
		if a[2] > 0.0 and b[2] > 0.0 and not hidden: # from one way of sitting to another the hips glide along with the feet
			crowd.sim.set_sit(p.id, lerpf(a[2], b[2], s), lerpf(_legs(p, a), _legs(p, b), s), 0.0)
		p.inside = (a[1] as Vector3).lerp(b[1], s)
		p.inside_yaw = lerp_angle(a[3], b[3], s)
		crowd.sim.set_frame(p.id, _frame_of(p.vehicle), p.inside, p.inside_yaw)
		if t < 1.0:
			continue
		p.until = 0.0
		p.stage += way
		if way > 0 and p.stage == steps.size() - 1:
			_settle(p)
			_door_open(p, false)
			if p.again: # they still want to get out
				p.again = false
				p.busy = "leave"
				p.stage = -1
				p.until = 0.0
				p.driving = 1.0
				p.due = clock + PATIENCE
				continue
			stats["boarded"] += 1
			p.boarded.emit()
		elif way < 0 and p.stage == 0:
			_step_off(p)


## Turns to the door and waits for it.
func _at_the_door(p: Person) -> void:
	var face := p.vehicle.global_transform.basis * Vector3(-float(p.door["side"]), 0.0, 0.0)
	var at := p.place()
	crowd.sim.play(p.id, p.idle, 0.25)
	crowd.sim.place(p.id, at[0], at[1], at[2], atan2(-face.x, -face.z))
	_door_open(p, true)
	p.busy = "at_door"
	p.until = clock + 0.35
	p.due = clock + PATIENCE


func _is_out(p: Person) -> void:
	crowd.sim.set_pushing(p.id, false)
	p.busy = "wait" if p.job else ""
	p.left.emit()


## From the vehicle's axes to the world, onto the ground.
func _put_down(p: Person) -> void:
	var at := p.vehicle.to_global(p.inside)
	at.y = _ground(at, at.y)
	var face := p.vehicle.global_transform.basis * Vector3(float(p.door["side"]), 0.0, 0.0)
	crowd.sim.set_frame(p.id, -1, Vector3.ZERO, 0.0)
	crowd.sim.set_sit(p.id, -1.0, 0.0, 0.2)
	crowd.sim.place(p.id, at.x + world.origin_x, at.y, at.z + world.origin_z, atan2(-face.x, -face.z))
	crowd.sim.set_props(p.id, p.carries)
	crowd.sim.overlay(p.id, 1, PeopleCrowd.Over.BAG if p.carries & 0b11100 else 0, 0.3)
	crowd.sim.play(p.id, p.idle, 0.3)


## Whether a step of getting in is past the door.
func _inside(p: Person, step: Array) -> bool:
	return float(step[2]) > 0.0 or absf((step[1] as Vector3).x) < absf((p.door["pos"] as Vector3).x) - 0.05


## Metres a second.
static func _speed(v: Node3D) -> float:
	var by: Variant = v.get("linear_velocity")
	return (by as Vector3).length() if by is Vector3 else 0.0


## Whether the vehicle that somebody is on the way to has gone for good: faster than people walk, or far from where it was.
func _gone_off(p: Person, dt: float) -> bool:
	p.driving = p.driving + dt if _speed(p.vehicle) > 1.5 else 0.0
	var to := p.vehicle.to_global(p.door["step"])
	return p.driving > 1.0 or Vector2(to.x + world.origin_x - p.door_was.x, to.z + world.origin_z - p.door_was.z).length() > 15.0


## It has driven off without them: back to where they were, to wait on.
func _leave_behind(p: Person) -> void:
	_door_open(p, false)
	p.vehicle = null
	p.past = false
	p.skips = false
	if p.fading < 0.0:
		p.fading = 1.0
	stats["behind"] += 1
	walk(p, p.home, 0.0)
	p.busy = "back"
	p.left_behind.emit()


## Back on their own feet, in the world. here: right where they are, as it drives on.
func _step_off(p: Person, here: bool = false) -> void:
	var at: Vector3 = p.vehicle.to_global(p.inside if here else _stand_at(p.door))
	p.inside = p.vehicle.to_local(at)
	_put_down(p)
	_door_open(p, false)
	var door := p.vehicle.to_global(p.door["step"])
	if Vector2(door.x + world.origin_x - p.door_was.x, door.z + world.origin_z - p.door_was.z).length() > 2.0:
		for i in p.after_here.size(): # it has moved on: the same way from here
			var to := p.vehicle.to_global(p.after_here[i])
			to.y = _ground(to, to.y)
			p.after[i * 3] = to.x + world.origin_x
			p.after[i * 3 + 1] = to.y
			p.after[i * 3 + 2] = to.z + world.origin_z
	p.past = false
	p.vehicle = null
	if p.after.is_empty():
		_is_out(p)
	else:
		walk(p, p.after, 0.0)
		p.busy = "off"


func _mind_job(p: Person) -> void:
	if p.busy == "sit":
		if clock >= p.until and crowd.sim.doing(p.id) < 4:
			p.until = clock + _rng.randf_range(2.0, 14.0)
			crowd.sim.look_at(p.id, _rng.randf_range(-50.0, 50.0) if _rng.randf() < 0.6 else 0.0, _rng.randf_range(-12.0, 4.0))
		return
	if p.busy == "stop" or p.busy == "about" or p.busy == "stroll":
		gatherings.mind(p)
		return
	if p.busy == "enter":
		if crowd.sim.doing(p.id) == 3 or crowd.sim.path_left(p.id) < 0.9:
			p.fading = -1.0 # in at the door
		return
	if p.busy == "exit":
		if crowd.sim.doing(p.id) == 3:
			p.busy = ""
			crowd.sim.set_loose(p.id, false)
			_rejoin(p)
		return
	if p.busy == "to_door" and is_instance_valid(p.vehicle):
		if crowd.sim.doing(p.id) == 3:
			var at := p.place()
			var off := p.vehicle.to_local(world.to_local_pos(at[0], at[1], at[2])) - _stand_at(p.door)
			if Vector2(off.x, off.z).length() > 0.9: # it has moved on a little
				var due := p.due
				walk(p, _way_round(p.vehicle, world.to_local_pos(at[0], at[1], at[2]), _stand_at(p.door)), 0.0)
				p.busy = "to_door"
				p.due = due + 3.0
				return
			_at_the_door(p)
	elif p.busy == "off" and crowd.sim.doing(p.id) == 3:
		_is_out(p)
	elif p.busy == "back" and crowd.sim.doing(p.id) == 3:
		p.busy = "wait"
		p.arrived.emit()
