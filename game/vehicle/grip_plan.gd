class_name GripPlan
extends RefCounted
## Decides where on the steering wheel each hand is. It knows nothing of arms or cars: it is given
## the wheel's angle and works out, for both hands, the place on the rim and how far the hand has let go.
##
## Angles are in radians, clockwise from the top as the driver sees it. A hand that holds moves with the
## rim. When it has gone as far as an arm goes, it lets go and takes hold again further back, while the
## other keeps hold. If the rim runs faster than hands can follow, it slips through the holding hand.

const REACH_OUT := 3.52 # how far each hand gets on its own side (just past the bottom)
const REACH_OVER := 1.34 # and over the top on the other side
const SOFT := 0.24 # the last bit of reach, where the rim begins to slip
const CALM := 0.75 # rad/s: slower than this the driver tidies up their hold


class Hand:
	var side := 1.0 ## 1 right, -1 left
	var at := 0.0 ## where on the wheel, from the top
	var moving := false
	var away := false ## off to the gear lever
	var over := true ## passes over the other arm rather than under it
	var big := 1.0 ## how far it lets go on this move: 0 slides along the rim, 1 clears it
	var s := 0.0 ## how far through the move
	var time := 0.3
	var from := 0.0
	var to := 0.0
	var fix := 0.0 # added while landing, so the hand does not land on a spoke
	var fixed := false
	var open := 0.0 ## fingers: 0 closed round the rim, 1 open
	var lift := 0.0 ## 0 on the rim, 1 fully clear of it
	var slip := 0.0 ## how much the rim is running through the hand


var right := Hand.new()
var left := Hand.new()
var wheel := 0.0 ## the wheel's angle, clockwise
var rate := 0.0 ## rad/s, smoothed
## Large flat wheels are passed from hand to hand, each staying on its own side.
var shuffle := false
var home := 1.33 ## where the hands rest: about quarter to three
## Stretches of the rim, turning with it, where a spoke is in the way: [middle, half width] for the right hand.
var spokes: Array[Vector2] = []
var _wound := false # turned so far that the first hold has been given up
var _calm := 0.0


func _init() -> void:
	left.side = -1.0
	reset(0.0)


func reset(angle: float) -> void:
	wheel = angle
	rate = 0.0
	_wound = absf(angle) > 1.8
	for h: Hand in [right, left]:
		h.moving = false
		h.away = false
		h.at = _ideal(h)
		h.open = 0.0
		h.lift = 0.0
		h.slip = 0.0


func other(h: Hand) -> Hand:
	return left if h == right else right


func advance(angle: float, dt: float) -> void:
	if dt <= 0.0:
		return
	# Short steps, so the hands do the same at any frame rate.
	var n := clampi(ceili(dt / 0.0085), 1, 12)
	var d := (angle - wheel) / n
	for i in n:
		_step(d, dt / n)


static func ease_in_out(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)


func _step(d: float, dt: float) -> void:
	wheel += d
	rate = lerpf(rate, d / dt, 1.0 - exp(-20.0 * dt))
	if absf(wheel) > 1.95:
		_wound = true
	elif absf(wheel) < 1.45:
		_wound = false
	for h: Hand in [right, left]:
		if h.away:
			h.at = lerpf(h.at, _ideal(h), 1.0 - exp(-9.0 * dt))
			h.slip = lerpf(h.slip, 0.0, 1.0 - exp(-12.0 * dt))
		elif h.moving:
			_move(h, d, dt)
		else:
			_hold(h, d, dt)
	if not (right.moving or left.moving or right.away or left.away):
		_plan(dt)


func _hold(h: Hand, d: float, dt: float) -> void:
	var out := h.at * h.side # grows round its own side, below zero over the top
	var way := d * h.side
	var room := REACH_OUT - out if way > 0.0 else out + REACH_OVER
	var follow := ease_in_out(room / SOFT)
	h.at += d * follow
	h.slip = lerpf(h.slip, 1.0 - follow if absf(d / dt) > 0.3 else 0.0, 1.0 - exp(-14.0 * dt))


func _move(h: Hand, d: float, dt: float) -> void:
	var before := ease_in_out((h.s - 0.55) / 0.45)
	h.s = minf(h.s + dt / h.time, 1.0)
	var after := ease_in_out((h.s - 0.55) / 0.45)
	# It leaves at the speed of the rim, and matches it again before closing.
	h.from += d * (1.0 - ease_in_out(h.s / 0.4))
	h.to += d * (before + after) * 0.5
	if h.s >= 0.55 and not h.fixed:
		h.fixed = true
		var lands := h.to - wheel - rate * h.time * (1.0 - h.s) * 0.5
		h.fix = clear_of_spokes(h.side, lands) - lands
	h.to += h.fix * (after - before)
	h.at = lerpf(h.from, h.to, ease_in_out((h.s - 0.10) / 0.80))
	h.open = ease_in_out(h.s / 0.30) * (1.0 - ease_in_out((h.s - 0.70) / 0.30)) * lerpf(0.4, 1.0, h.big)
	h.lift = ease_in_out((h.s - 0.10) / 0.34) * (1.0 - ease_in_out((h.s - 0.56) / 0.34)) * h.big
	h.slip = lerpf(h.slip, 0.0, 1.0 - exp(-14.0 * dt))
	if h.s >= 1.0:
		h.moving = false
		h.at = h.to
		h.open = 0.0
		h.lift = 0.0


## Where a hand would like to be: at home on the rim, or at home in space once the wheel is well round.
func _ideal(h: Hand) -> float:
	if not _wound:
		return h.side * home + wheel
	return clear_of_spokes(h.side, h.side * home - wheel) + wheel


## The nearest place, measured on the rim itself, where a hand fits beside the spokes.
func clear_of_spokes(side: float, a: float) -> float:
	var best := a
	for tries in 3:
		var hit := false
		for z in spokes:
			var off := wrapf(best * side - z.x, -PI, PI)
			if absf(off) < z.y - 0.001:
				best += side * ((z.y if off >= 0.0 else -z.y) - off)
				hit = true
				break
		if not hit:
			return best
	return best


func _plan(dt: float) -> void:
	var fast := absf(rate)
	_calm = _calm + dt if fast < CALM else 0.0
	if fast > 0.3:
		var way := signf(rate)
		var most := 0.0
		var pick: Hand
		for h: Hand in [right, left]:
			var x := (h.at - _release(h, way)) * way
			if x > most:
				most = x
				pick = h
		if pick != null:
			var goal := _take(pick, way)
			# On the way back to straight, take the wheel where it belongs if that is in reach.
			var own := pick.side * home + wheel
			if wheel * way < 0.0 and own * way > goal * way - 0.4 and own * way < _release(pick, way) * way - 1.0:
				goal = own
			var pulls := pick.side * way > 0.0
			_go(pick, goal, clampf(0.36 - fast * 0.016, 0.17, 0.36), pulls)
			return
	if _calm > 0.30:
		var most := 0.38
		var pick: Hand
		for h: Hand in [right, left]:
			var x := absf(h.at - _ideal(h))
			if x > most:
				most = x
				pick = h
		if pick != null:
			_go(pick, _ideal(pick), 0.44, true)


## How far a hand carries the wheel in this direction before it lets go.
func _release(h: Hand, way: float) -> float:
	if shuffle:
		return way * (2.62 if h.side * way > 0.0 else -0.42)
	return way * (3.14 if h.side * way > 0.0 else 0.92)


## And where it takes hold again.
func _take(h: Hand, way: float) -> float:
	if shuffle:
		return way * (0.42 if h.side * way > 0.0 else -2.55)
	return way * (-0.36 if h.side * way > 0.0 else -1.45)


func _go(h: Hand, goal: float, time: float, over: bool) -> void:
	h.moving = true
	h.s = 0.0
	h.from = h.at
	h.to = goal
	h.fixed = false
	h.fix = 0.0
	h.over = over
	var far := absf(goal - h.at)
	h.time = maxf(time, far / 17.0)
	h.big = 0.16 if shuffle else clampf(far / 1.3, 0.5, 1.0)
	_calm = 0.0


## Lends a hand to the gear lever. Returns false if both are needed on the wheel.
func lend(h: Hand) -> bool:
	if h.moving or h.away or other(h).moving or other(h).away or absf(rate) > 3.0:
		return false
	h.away = true
	return true


func give_back(h: Hand) -> void:
	h.away = false
