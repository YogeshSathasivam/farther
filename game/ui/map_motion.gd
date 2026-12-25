class_name MapMotion
extends RefCounted
## How the full map moves: under two fingers on a trackpad, a mouse, keys and a stick, and by itself to a place.
## Knows nothing of windows or pictures. Whatever comes in between two pictures is worked off by time, so the map
## goes just as far at 30 pictures a second as at 120, and never faster than the limits here.
##
## Two fingers move the map exactly as far as they go. Their glide comes from the system as more of the same
## movement, so none is added here. Only a map let go by the mouse glides by itself.

const TOP_SPEED := 15000.0 # points a second two fingers can move it; what is beyond that follows in the next pictures
const TOP_THROW := 6000.0 # points a second it can be thrown with the mouse
const THROW_FADE := 4.2 # how fast a throw dies away, a second
const TOP_ZOOM := 9.0 # natural logarithm of the zoom, a second
const PINCH := 60.0 # how closely the zoom follows: two fingers at once, a mouse wheel softly
const WHEEL := 16.0
const FLIGHT := 11.0
const NOTCH := 0.2 # logarithm of the zoom for one click of a mouse wheel: 1.22 times
const MOST_WAITING := 1.5 # logarithm of the zoom that turning a wheel fast can pile up
const KEY_SPEED := 780.0 # points a second with a key held or the stick right over
const KEY_ZOOM := 1.6 # logarithm of the zoom a second
const KEY_SOFT := 14.0 # how fast keys and the stick take hold and let go
const THROW_TIME := 0.08 # the speed of a throw is that of its last moment, seconds

var centre := Vector2.ZERO # world x, z in the middle of the screen
var mpp := 6.0 # metres in a point
var size := Vector2(1600.0, 900.0) # of the screen, points
var cross := Vector2(800.0, 450.0) # where keys and the stick zoom to, and where places are brought
var closest := 0.3
var widest := 60.0
var moving := false # whether the last step moved anything

var _pan := Vector2.ZERO # points two fingers have moved that the map has not
var _zoom := 0.0 # logarithm of the zoom that is still to come
var _zoom_speed := 0.0
var _follow := WHEEL
var _about := Vector2.ZERO # the point of the screen that stays where it is while zooming
var _held := false # by the mouse
var _hold_place := Vector2.ZERO # the place in the world that is held, and where the mouse has it
var _hold_at := Vector2.ZERO
var _track: Array[Vector3] = [] # where the mouse was lately: x, y, seconds
var _clock := 0.0
var _throw := Vector2.ZERO # points a second
var _push := Vector2.ZERO # what the keys want, and how fast the map goes for them
var _push_speed := Vector2.ZERO
var _close := 0.0
var _close_speed := 0.0
var _fly := false
var _to := Vector2.ZERO # the place that is brought under the cross
var _to_mpp := 6.0
var _fly_speed := Vector2.ZERO


func to_screen(place: Vector2) -> Vector2:
	return size * 0.5 + (place - centre) / mpp


func to_world(at: Vector2) -> Vector2:
	return centre + (at - size * 0.5) * mpp


# --- What comes in ---

## Two fingers moved, in points of the interface; also while the system lets them glide.
func pan(points: Vector2) -> void:
	_stop_flight()
	_throw = Vector2.ZERO
	_pan += points


## Two fingers opened (above 1) or closed.
func pinch(factor: float, at: Vector2) -> void:
	_zoom_to(-log(clampf(factor, 0.2, 5.0)), at, PINCH, INF)


## A mouse wheel turned towards the player (above 0, further away) or from them.
func turn_wheel(clicks: float, at: Vector2) -> void:
	_zoom_to(clicks * NOTCH, at, WHEEL, MOST_WAITING)


## A press of a button that zooms, about the cross.
func zoom_step(factor: float) -> void:
	_zoom_to(log(factor), cross, WHEEL, MOST_WAITING)


func _zoom_to(more: float, at: Vector2, follow: float, most: float) -> void:
	_stop_flight()
	_throw = Vector2.ZERO
	_follow = follow
	_about = at
	if most < INF:
		more = clampf(_zoom + more, minf(-most, _zoom), maxf(most, _zoom)) - _zoom
	_zoom = clampf(_zoom + more, log(closest / mpp), log(widest / mpp))


func grab(at: Vector2) -> void:
	stop()
	_held = true
	_hold_at = at
	_hold_place = to_world(at)
	_track = [Vector3(at.x, at.y, _clock)]


func drag(at: Vector2) -> void:
	if _held:
		_hold_at = at
		centre = _hold_place - (at - size * 0.5) * mpp


func held() -> bool:
	return _held


func let_go() -> void:
	if not _held:
		return
	_held = false
	var last := _track[-1]
	var first := last
	for t in _track:
		if last.z - t.z <= THROW_TIME:
			first = t
			break
	if last.z - first.z > 0.005:
		_throw = (Vector2(last.x - first.x, last.y - first.y) / (last.z - first.z)).limit_length(TOP_THROW)
	if _throw.length() < 60.0:
		_throw = Vector2.ZERO
	_track.clear()


## What keys, the stick and the triggers say now: which way, up to 1 long, and closer (above 0) or further.
func hold(way: Vector2, closer: float) -> void:
	_push = way.limit_length(1.0)
	_close = clampf(closer, -1.0, 1.0)
	if _push != Vector2.ZERO or _close != 0.0:
		_stop_flight()
		_throw = Vector2.ZERO


## Goes to a place by itself.
func go(place: Vector2, at_mpp: float) -> void:
	if not _fly:
		_fly_speed = Vector2.ZERO
		_zoom_speed = 0.0
	_fly = true
	_to = place
	_to_mpp = clampf(at_mpp, closest, widest)
	_pan = Vector2.ZERO
	_zoom = 0.0
	_throw = Vector2.ZERO


## Moves on by some points, from where it is going already.
func nudge(points: Vector2) -> void:
	var from := _to if _fly else to_world(cross)
	var zoom := _to_mpp if _fly else mpp * exp(_zoom)
	go(from + points * zoom, zoom)


func put(place: Vector2) -> void:
	stop()
	centre = place - (cross - size * 0.5) * mpp


## Stands still at once.
func stop() -> void:
	_stop_flight()
	_pan = Vector2.ZERO
	_zoom = 0.0
	_zoom_speed = 0.0
	_throw = Vector2.ZERO
	_push_speed = Vector2.ZERO
	_close_speed = 0.0


func _stop_flight() -> void:
	if _fly:
		_fly = false
		_fly_speed = Vector2.ZERO
		_zoom_speed = 0.0


# --- Every picture ---

func step(dt: float) -> void:
	_clock += dt
	var was := centre
	var was_mpp := mpp
	if _fly:
		_step_flight(dt)
	else:
		_step_zoom(dt)
		_step_move(dt)
	moving = centre != was or mpp != was_mpp


## Softly off and softly there, however far it is.
func _step_flight(dt: float) -> void:
	var fade := exp(-FLIGHT * dt)
	var place := to_world(cross)
	var off := place - _to
	var turn := _fly_speed + off * FLIGHT
	place = _to + (off + turn * dt) * fade
	_fly_speed = (_fly_speed - turn * FLIGHT * dt) * fade
	mpp = _to_mpp * exp(_spring(log(mpp / _to_mpp), FLIGHT, dt))
	centre = place - (cross - size * 0.5) * mpp
	if place.distance_to(_to) < mpp * 0.2 and _fly_speed.length() < mpp * 4.0 and absf(log(mpp / _to_mpp)) < 0.0005:
		mpp = _to_mpp
		put(_to)


## One step of something drawn to 0, with _zoom_speed.
func _spring(off: float, follow: float, dt: float) -> float:
	var fade := exp(-follow * dt)
	var turn := _zoom_speed + off * follow
	_zoom_speed = (_zoom_speed - turn * follow * dt) * fade
	return (off + turn * dt) * fade


func _step_zoom(dt: float) -> void:
	var add := 0.0
	if _zoom != 0.0:
		var left := -_spring(-_zoom, _follow, dt)
		add = clampf(_zoom - left, -TOP_ZOOM * dt, TOP_ZOOM * dt)
		_zoom -= add
		if absf(_zoom) < 0.0004 and absf(_zoom_speed) < 0.02:
			add += _zoom
			_zoom = 0.0
			_zoom_speed = 0.0
	# Keys and triggers.
	var want := -_close * KEY_ZOOM
	var fade := exp(-KEY_SOFT * dt)
	if want != 0.0 or _close_speed != 0.0:
		add += want * dt + (_close_speed - want) * (1.0 - fade) / KEY_SOFT
		_close_speed = want + (_close_speed - want) * fade
		_about = cross
		if want == 0.0 and absf(_close_speed) < 0.01:
			_close_speed = 0.0
	if add == 0.0:
		return
	var about := _hold_at if _held else _about
	var place := _hold_place if _held else to_world(about)
	mpp = clampf(mpp * exp(add), closest, widest)
	centre = place - (about - size * 0.5) * mpp


func _step_move(dt: float) -> void:
	if _pan != Vector2.ZERO:
		var now := _pan.limit_length(TOP_SPEED * dt)
		centre += now * mpp
		_pan = Vector2.ZERO if now.is_equal_approx(_pan) else _pan - now
		if _held:
			_hold_place = to_world(_hold_at)
	if _held:
		_track.append(Vector3(_hold_at.x, _hold_at.y, _clock))
		while _track.size() > 2 and _clock - _track[0].z > THROW_TIME * 2.0:
			_track.pop_front()
	elif _throw != Vector2.ZERO:
		var fade := exp(-THROW_FADE * dt)
		centre -= _throw * (1.0 - fade) / THROW_FADE * mpp
		_throw *= fade
		if _throw.length() < 5.0:
			_throw = Vector2.ZERO
	var want := _push * KEY_SPEED
	if want != Vector2.ZERO or _push_speed != Vector2.ZERO:
		var fade := exp(-KEY_SOFT * dt)
		centre += (want * dt + (_push_speed - want) * (1.0 - fade) / KEY_SOFT) * mpp
		_push_speed = want + (_push_speed - want) * fade
		if want == Vector2.ZERO and _push_speed.length() < 3.0:
			_push_speed = Vector2.ZERO


# --- What the events mean ---

static var _first: Array = [] # the last gesture that was not an echo, until its echo has come


## Whether a gesture is only the echo of the one before. Godot 4.8 hands every gesture on twice, one right after the
## other (Input::_parse_input_event_impl calls the window for gestures and then for all events), which would move the
## map twice as far as the fingers. To be asked once for each gesture that comes in. Fingers may well send the same
## twice themselves: that comes as four.
static func is_echo(event: InputEventGesture) -> bool:
	var what: Variant = (event as InputEventPanGesture).delta if event is InputEventPanGesture else (event as InputEventMagnifyGesture).factor
	var now := [Engine.get_process_frames(), event.position, what]
	if now == _first:
		_first = []
		return true
	_first = now
	return false


## Points of the interface that two fingers moved. macOS gives them in points of its own, which Godot passes on as
## they are, so what the window makes of a point has to be put in: twice as fine on a Retina screen, and then the
## stretch of the interface.
static func points_of(event: InputEventPanGesture, sharp: float) -> Vector2:
	var fine := 1.0 if DisplayServer.get_name() == "headless" else DisplayServer.screen_get_max_scale()
	return event.delta * fine / maxf(sharp, 0.01)


static var _wheel_at := -1000


## How many clicks of a mouse wheel an event stands for, always above 0. macOS makes a slow click of a plain
## wheel count for as little as a tenth, and a fast one for many. A wheel without clicks sends many small parts.
static func clicks_of(event: InputEventMouseButton) -> float:
	var now := Time.get_ticks_msec()
	var alone := now - _wheel_at > 100
	_wheel_at = now
	return clampf(event.factor if event.factor > 0.0 else 1.0, 0.5 if alone else 0.0, 3.0)
