class_name RailTimes
extends RefCounted
## The timetable of one length of line. Every length, long or short, takes a train the same time from one end to
## the other, so all passenger trains of the country stand at the ends of their lengths at the same moments, and
## meet there. Goods trains keep half a period away from them. Where a train is follows from the clock alone.

const PERIOD := 720.0 # seconds from one end to the other
const PULL := 0.8 # metres per second each second, away from a station and into one
const STAY := 40.0 # at the end of a length
const CALL := 30.0 # at a station on the way
const SLOW := 21.0
const SEAM := 24.0 # metres per second where one length goes on into the next
const PASSENGER := 0
const FREIGHT := 1

var from := 0.0
var to := 0.0
var speed := {} # Vector2i(kind, dir) -> how fast it goes at its fastest
var _plans := {} # Vector2i(kind, dir) -> [[t0, t1, p0, v0, pull], ...]: p is metres gone from the start


## d: a line from WorldGen.get_rail.
func _init(d: Dictionary) -> void:
	from = d["from"]
	to = d["to"]
	var calls: Array = d["calls"]
	for dir: int in [1, -1]:
		var stops: Array = calls.duplicate()
		if dir < 0:
			stops.reverse()
		for kind: int in [PASSENGER, FREIGHT]:
			var halts: Array = [] # metres gone and seconds spent there
			for i in stops.size():
				var c: Dictionary = stops[i]
				var last: bool = d["ends_a"] if (i == 0) == (dir > 0) else d["ends_b"]
				if i > 0 and i < stops.size() - 1:
					last = false
				if last or (kind == PASSENGER and bool(c["station"])):
					var at := absf(float(c["s"]) - (from if dir > 0 else to))
					halts.append([at, CALL if i > 0 and i < stops.size() - 1 else STAY * 0.5])
			_plans[Vector2i(kind, dir)] = _plan(halts, to - from, Vector2i(kind, dir))


func _plan(halts: Array, length: float, key: Vector2i) -> Array:
	# The speed at which the way, with what is lost in starting and stopping, takes just the period.
	var low := 5.0
	var high := 90.0
	for i in 30:
		var mid := (low + high) * 0.5
		if float(_drive(halts, length, mid)[-1][1]) > PERIOD:
			low = mid
		else:
			high = mid
	var starts := not halts.is_empty() and float(halts[0][0]) < 1.0
	var ends := not halts.is_empty() and float(halts[-1][0]) > length - 1.0
	if high < SLOW and (starts or ends):
		# A short way to the end of the railway: rather a longer wait there than a crawl.
		high = SLOW
		halts[0 if starts else -1][1] += PERIOD - float(_drive(halts, length, high)[-1][1])
	speed[key] = high
	return _drive(halts, length, high)


## The whole way at a steady speed of v between the stops. Where the line goes on into the next length, every train
## passes at the same speed, so that nothing is felt there.
func _drive(halts: Array, length: float, v: float) -> Array:
	var out: Array = []
	var t := 0.0
	var p := 0.0
	var starts := not halts.is_empty() and float(halts[0][0]) < 1.0
	var way: Array = halts.slice(1 if starts else 0)
	if way.is_empty() or float(way[-1][0]) < length - 1.0:
		way.append([length, -1.0])
	var pace_in := SEAM
	if starts:
		t = float(halts[0][1])
		out.append([0.0, t, 0.0, 0.0, 0.0])
		pace_in = 0.0
	for h: Array in way:
		var goal: float = h[0]
		var pace_out := 0.0 if float(h[1]) >= 0.0 else SEAM
		# Between two stops close together there is no room to go that fast.
		var top := minf(v, sqrt(PULL * (goal - p) + (pace_in * pace_in + pace_out * pace_out) * 0.5))
		var up := absf(top - pace_in) / PULL
		var down := absf(top - pace_out) / PULL
		out.append([t, t + up, p, pace_in, PULL * signf(top - pace_in)])
		t += up
		p += (pace_in + top) * 0.5 * up
		var brake := (top + pace_out) * 0.5 * down
		var run := maxf(goal - brake - p, 0.0) / top
		out.append([t, t + run, p, top, 0.0])
		t += run
		p = goal - brake
		out.append([t, t + down, p, top, PULL * signf(pace_out - top)])
		t += down
		p = goal
		if float(h[1]) >= 0.0:
			out.append([t, t + float(h[1]), p, 0.0, 0.0])
			t += float(h[1])
		pace_in = 0.0
	return out


## Metres from the start of the line of the middle of a train t seconds after the period began. dir is 1 up the
## line and -1 down it.
func at(kind: int, dir: int, t: float) -> float:
	var gone := _gone(kind, dir, t)
	return from + gone if dir > 0 else to - gone


func _gone(kind: int, dir: int, t: float) -> float:
	for part: Array in _plans[Vector2i(kind, dir)]:
		if t <= float(part[1]):
			var u := maxf(t - float(part[0]), 0.0)
			return float(part[2]) + float(part[3]) * u + 0.5 * float(part[4]) * u * u
	return to - from


## How fast it goes then.
func pace(kind: int, dir: int, t: float) -> float:
	var plan: Array = _plans[Vector2i(kind, dir)]
	for part: Array in plan:
		if t <= float(part[1]) or part == plan[-1]:
			return float(part[3]) + float(part[4]) * maxf(minf(t, part[1]) - float(part[0]), 0.0)
	return 0.0


## Seconds into the period when a train of that kind reaches a place, INF if it does not.
func when(kind: int, dir: int, place: float) -> float:
	var goal := place - from if dir > 0 else to - place
	var a := 0.0
	var b := PERIOD
	if goal < 0.0 or goal > to - from:
		return INF
	for i in 24:
		var mid := (a + b) * 0.5
		if _gone(kind, dir, mid) < goal:
			a = mid
		else:
			b = mid
	return b


## The period that a moment belongs to for one kind of train, and the seconds since it began.
static func phase(kind: int, clock: float) -> Vector2:
	var t := clock - (PERIOD * 0.5 if kind == FREIGHT else 0.0)
	var k := floorf(t / PERIOD)
	return Vector2(k, t - k * PERIOD)


## Which of two make-ups a train has: the same all along its journey, for it changes direction with every length.
static func make_up(k: int, dir: int) -> int:
	return posmod(k + (1 if dir < 0 else 0), 2)
