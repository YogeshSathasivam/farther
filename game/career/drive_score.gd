class_name DriveScore
extends RefCounted
## How a drive goes for those who ride along: hard braking, fast bends, jolts, speeding, red lights and
## knocks, and how much of the way autodrive did. Says a word when something is noticed.

signal noticed(what: String, text: String)

const LIMITS := {"brake": 4.6, "throttle": 4.4, "side": 4.8} # m/s2 that people put up with
const SPEED_SLACK := 1.08
const RED_GRACE := 1.2 # seconds of red that are forgiven, but only if the amber came too late to stop for
const SPEED_GRACE := 3.0 # seconds over the limit before it counts

var link: WorldLink
var loaded := false # somebody or something is on board
var soft := 1.0 # above 1 for better springs and seats, below for easily broken goods
var metres := 0.0
var auto_metres := 0.0
var seconds := 0.0
var rough := 0.0 # how uneasy the ride has been, in all
var knocks := 0.0
var speeding := 0
var reds := 0
var harsh := {"brake": 0, "throttle": 0, "side": 0}
var care := 1.0 # how whole the load is
var fragile := 1.0 # how quickly a load suffers

var _v := Vector3.ZERO
var _p := Vector2.ZERO
var _a := Vector3.ZERO
var _known := false
var _over := 0.0
var _quiet := 0.0 # seconds before anything is said again
var _said := 0
var _bad := {"brake": 0.0, "throttle": 0.0, "side": 0.0}
var _road := Vector3i.ZERO
var _node := Vector3i.ZERO
var _red_for := 0.0 # seconds that the light ahead has been red
var _too_near := false # when it went amber there was no room left to stop, not even at the speed allowed here
var _amber := false
var _mine: Vehicle
var _to_node := 0.0
var _line := 12.0 # metres from the middle of the junction where the lights count


func attach(v: Vehicle) -> void:
	_mine = v
	v.impact.connect(knock)
	_known = false


func detach(v: Vehicle) -> void:
	if v != null and is_instance_valid(v) and v.impact.is_connected(knock):
		v.impact.disconnect(knock)


func knock(strength: float) -> void:
	if strength < 1.6:
		return
	if is_instance_valid(_mine) and _mine.not_mine:
		if _quiet <= 0.0:
			_say("knock", "They ran into us. That was not your doing")
		return
	knocks += strength
	if loaded:
		care = maxf(care - 0.022 * (strength - 1.0) * fragile, 0.0)
		if _quiet <= 0.0 and strength > 2.5:
			_say("knock", ["Ouch! What was that?", "Careful, please!", "That was a bump."][randi() % 3])


func _say(what: String, text: String) -> void:
	# The more has been said, the longer until the next word.
	_quiet = 12.0 + 14.0 * minf(_said, 4.0)
	_said += 1
	noticed.emit(what, text)


## The ride as a share, 1 smooth to 0 dreadful.
func comfort() -> float:
	return clampf(1.0 - rough / (4.0 + 0.11 * seconds), 0.0, 1.0)


func auto_share() -> float:
	return clampf(auto_metres / maxf(metres, 1.0), 0.0, 1.0)


func tick(dt: float, v: Vehicle, nav: Navigator, on_auto: bool) -> void:
	_quiet = maxf(_quiet - dt, 0.0)
	var p := Vector2(v.global_position.x + link.world.origin_x, v.global_position.z + link.world.origin_z)
	var gone := p.distance_to(_p)
	var speed := v.linear_velocity.length()
	if not _known or gone > speed * dt * 2.0 + 2.0:
		# Just begun, or set down somewhere else: nothing to compare with.
		_known = true
		_p = p
		_v = v.linear_velocity
		_a = Vector3.ZERO
		return
	_p = p
	metres += gone
	if on_auto:
		auto_metres += gone
	if speed > 1.0:
		seconds += dt
	var a := (v.linear_velocity - _v) / dt
	_v = v.linear_velocity
	_a = _a.lerp(a, clampf(dt / 0.18, 0.0, 1.0))
	if loaded and speed > 0.8:
		_ride(dt, v)
	_speed(dt, v, nav)
	_lights(dt, nav, speed, float(v.spec["length"]))


func _ride(dt: float, v: Vehicle) -> void:
	var local := v.global_transform.basis.inverse() * _a
	var pull := {"brake": local.z, "throttle": -local.z, "side": absf(local.x)}
	for what: String in pull:
		var most := float(LIMITS[what]) * soft
		var over := float(pull[what]) - most
		if over > 0.0:
			var add := over / most * dt
			rough += add * 2.2
			care = maxf(care - add * 0.05 * fragile, 0.0)
			_bad[what] = float(_bad[what]) + dt
			if float(_bad[what]) > 0.22 and float(_bad[what]) - dt <= 0.22:
				harsh[what] = int(harsh[what]) + 1
				if _quiet <= 0.0:
					_say(what, {"brake": ["That was hard on the brakes.", "Easy on the brakes, please."], "throttle": ["What's the rush?", "Gently off the line, please."], "side": ["Whoa, that was a fast bend!", "A bit slower round the bends, please."]}[what][randi() % 2])
		else:
			_bad[what] = maxf(float(_bad[what]) - dt * 0.5, 0.0)


func _speed(dt: float, v: Vehicle, nav: Navigator) -> void:
	if nav == null or not nav.on_road or not nav.cursor.valid():
		_over = 0.0
		return
	var limit := nav.cursor.speed_limit() * SPEED_SLACK + 4.0
	if v.speed_kmh() > limit:
		_over += dt
		if _over > SPEED_GRACE:
			_over = -9.0 # counts again only if it goes on
			speeding += 1
			noticed.emit("speed", "Too fast here: the limit is %s" % Activities.speed_text(nav.cursor.speed_limit() / 3.6))
	else:
		_over = 0.0 if _over > 0.0 else minf(_over + dt, 0.0)


func _lights(dt: float, nav: Navigator, speed: float, long: float) -> void:
	if nav == null or not nav.on_road or not nav.cursor.valid():
		return
	var key := nav.cursor.key
	var ahead := nav.cursor.junction_ahead()
	if key != _road or ahead != _node:
		# Only a road that begins at that junction says it was driven through: the sat-nav may have been on the
		# road beside for a while, or facing the other way, and neither road's light was for this vehicle then.
		if key != _road and _node in [nav.cursor.data().get("a_node"), nav.cursor.data().get("b_node")] and _red_for > (RED_GRACE if _too_near else 0.0) and _to_node < _line + 6.0 and speed > 2.0:
			reds += 1
			noticed.emit("red", "That light was red!")
		_road = key
		_red_for = 0.0
		_amber = false
		_too_near = false
	_node = ahead
	_to_node = nav.cursor.to_junction()
	_line = float(nav.cursor.data().get("b_radius" if nav.cursor.forward else "a_radius", 9.0)) + 2.5 + long * 0.5
	# What counts is the light while the nose passes the line, not what it turns to in the middle. Whoever stops
	# a little too far over it has still stopped.
	if _to_node > _line and _to_node < _line + 50.0:
		var lamp := link.light(_node, key)
		_red_for = _red_for + dt if lamp == 0 else 0.0
		if lamp == 1 and not _amber:
			_too_near = _to_node - _line < room_to_stop(minf(speed, nav.cursor.speed_limit() * SPEED_SLACK / 3.6))
		_amber = lamp == 1
		if lamp == 2:
			_too_near = false
	elif speed < 1.5:
		_red_for = 0.0


## Metres it takes to notice a light and stop for it without a jolt.
static func room_to_stop(speed: float) -> float:
	return speed * 0.7 + speed * speed / 6.0


const KEPT := ["loaded", "metres", "auto_metres", "seconds", "rough", "knocks", "speeding", "reds", "care"]


## For the file, and back from it.
func give() -> Dictionary:
	var out := {"harsh": harsh.duplicate()}
	for k: String in KEPT:
		out[k] = get(k)
	return out


func take(d: Dictionary) -> void:
	for k: String in KEPT:
		var v: Variant = d.get(k)
		match typeof(get(k)):
			TYPE_BOOL:
				set(k, v if v is bool else false)
			TYPE_INT:
				set(k, maxi(int(Career._num(v, 0.0)), 0))
			TYPE_FLOAT:
				set(k, maxf(Career._num(v, float(get(k))), 0.0))
	care = clampf(care, 0.0, 1.0)
	for what: String in harsh:
		harsh[what] = maxi(int(Career._num(Career._dict(d.get("harsh")).get(what), 0.0)), 0)


## The facts for Economy.stars_for().
func facts() -> Dictionary:
	return {"comfort": comfort(), "speeding": speeding, "reds": reds, "knocks": knocks, "care": care}


## In a few words, for the summary: [words, good or not].
func words() -> Array:
	var out: Array = []
	var c := comfort()
	out.append(["Smooth ride" if c > 0.92 else ("A fair ride" if c > 0.7 else "A rough ride"), c > 0.7])
	if speeding > 0:
		out.append(["Over the limit %s" % times(speeding), false])
	if reds > 0:
		out.append(["Red lights passed: %d" % reds, false])
	if speeding == 0 and reds == 0:
		out.append(["Kept to the rules", true])
	if knocks > 0.0:
		out.append(["A knock or two" if knocks < 6.0 else "Several hard knocks", false])
	else:
		out.append(["Not a scratch", true])
	return out


static func times(n: int) -> String:
	return "once" if n == 1 else ("twice" if n == 2 else "%d times" % n)
