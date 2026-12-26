extends Node
## Is there room for a lorry with a trailer in every yard that a job may send it to? Nothing is driven: the ground that
## lorry and trailer sweep over is worked out for the way out of several bays, to both sides, and for the way in, from
## both sides, and measured against fence, hut, trailers next door and the other side of the street.
## Prints LORRY YARDS TEST PASSED or FAILED. Options after "--": --seeds=N worlds, --all also lists the good ones.

const REAR := 1.95 # the lorry's rear axles behind its middle, metres
const BASE := 3.9
const PIN := 1.5 # the hitch behind its middle
const LORRY := Vector2(3.4, 1.27) # half its length and width
const TRAILER := Vector2(6.8, 1.29)
const TO_PIN := 5.2 # from the trailer's middle
const REACH := 7.91 # from the pin to its wheels
const ENOUGH := 0.3 # metres of air
const KERB := 1.0 # metres beyond the edge of the road that a corner may hang over

var gen: WorldGen
var link: WorldLink
var least := INF
var least_at := ""


func _ready() -> void:
	var seeds := 3
	var all := false
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--seeds="):
			seeds = int(a.get_slice("=", 1))
		all = all or a == "--all"
	var yards := 0
	var bad := 0
	for n in seeds:
		gen = WorldGen.new()
		gen.set_seed(20261224 + n * 7919)
		link = WorldLink.new(gen)
		var seen := {}
		for mid: Vector2 in [Vector2.ZERO, Vector2(14000, 0), Vector2(0, 14000), Vector2(-14000, 0), Vector2(0, -14000)]:
			for s: Dictionary in link.facility_spots(mid.x, mid.y, 9000.0, ["depot"]):
				if seen.has(s["id"]):
					continue
				seen[s["id"]] = true
				yards += 1
				var f := link.places.facility(s["id"])
				var found := _judge(f)
				if found != "":
					bad += 1
				if found != "" or all:
					print("  %s  world %d, %s at (%.0f, %.0f), road %s: %s" % ["TIGHT" if found != "" else "ok", n, f["name"], f["x"], f["z"], f["road"], found if found != "" else "%.2f m" % _air])
	print("  %s  %d yards, %d too tight, the least air %.2f m: %s" % ["ok  " if bad == 0 and yards > 0 else "FAIL", yards, bad, least, least_at])
	print("LORRY YARDS TEST %s" % ("PASSED" if bad == 0 and yards > 0 else "FAILED"))
	get_tree().quit(0 if bad == 0 and yards > 0 else 1)


var _air := INF
var _where := ""
var _gate := 0.0
var _yard := {}
var _solid: Array[Rect2] = []
var _middle := Vector2.ZERO
var _out := Vector2.ZERO
var _over := Vector2.ZERO


## What is too tight in a yard, in words, or "".
func _judge(f: Dictionary) -> String:
	_yard = f
	_out = Vector2(sin(float(f["yaw"])), cos(float(f["yaw"])))
	_over = Vector2(-_out.y, _out.x)
	_middle = Vector2(float(f["x"]), float(f["z"]))
	var g := WorldLink.gate(f)
	var gate := (g[1] - _middle).dot(_over)
	var deep := float(f["d"]) * 0.5
	var hit := gen.nearest_road(g[2].x, g[2].y, 60.0)
	if not hit.get("found", false):
		return "no road at the gate"
	var said: PackedStringArray = []
	var bays := WorldLink.lorry_bays(f)
	var worst := INF
	for way: float in [1.0, -1.0]:
		# The hand of the road gives the lane; the way out is laid by the game itself.
		for b in range(0, bays.size()):
			var at := Vector2(float(bays[b]["x"]), float(bays[b]["z"]))
			_begin(gate, deep, at)
			var lorry := at + _out * (TO_PIN + PIN)
			var pts := link._way_with_trailer(f, lorry, _out, way)
			_sweep(pts, lorry, _out, _out)
			worst = minf(worst, _air)
			if _air < ENOUGH:
				said.append("out of bay %d to the %s %.2f m (%s)" % [b, "right" if way > 0.0 else "left", _air, _where])
		_begin(gate, deep, Vector2.INF)
		var turn := link.way_in(f, _over * way)
		var coming := (turn[3] - turn[0]).normalized()
		_sweep(turn, turn[0], coming, coming)
		worst = minf(worst, _air)
		if _air < ENOUGH:
			said.append("in from the %s %.2f m (%s)" % ["left" if way > 0.0 else "right", _air, _where])
	_air = worst
	if worst < least:
		least = worst
		least_at = "%s at (%.0f, %.0f)" % [f["name"], f["x"], f["z"]]
	return "; ".join(said)


## What stands in a yard, in its own measure: along the fence and towards the street.
func _begin(gate: float, deep: float, bay: Vector2) -> void:
	_air = INF
	_where = ""
	_gate = gate
	var wide := float(_yard["w"]) * 0.5
	_solid = [
		Rect2(gate - 8.0, deep - 5.6, 2.8, 3.2), # the hut, with its roof
		Rect2(gate - 5.2, deep - 4.2, 0.4, 0.4), # the barrier's post
		Rect2(-wide, deep - 0.3, gate - 5.0 + wide, 0.6),
		Rect2(gate + 5.0, deep - 0.3, wide - gate - 5.0, 0.6),
		Rect2(wide - 0.3, -deep, 0.6, deep * 2.0),
	]
	if bay != Vector2.INF:
		var u := (bay - _middle).dot(_over)
		var v := (bay - _middle).dot(_out)
		for next: float in [-5.2, 5.2]:
			_solid.append(Rect2(u + next - 1.3, v - 6.8, 2.6, 13.6))


## Drives lorry and trailer along a line of points, a metre apart, as autodrive steers, and notes the least air.
func _sweep(pts: PackedVector2Array, start: Vector2, nose: Vector2, tail: Vector2) -> void:
	var p := start
	var h := nose.angle()
	var t := tail.angle()
	var steer := 0.0
	var at := 0
	var gone_out := nose == _out
	for k in 1600:
		var near := INF
		for i in range(at, mini(at + 60, pts.size())):
			var d := pts[i].distance_squared_to(p)
			if d < near:
				near = d
				at = i
		if at > pts.size() - 9 or gone_out and at > pts.size() - 46 and absf(Vector2.from_angle(h).dot(_over)) > 0.97 and absf(Vector2.from_angle(t).dot(_over)) > 0.86:
			return
		var from := pts[at]
		var leg := pts[mini(at + 7, pts.size() - 1)] - from
		var gone := clampf((p - from).dot(leg.normalized()) + 7.0, 0.0, leg.length())
		var aim := (from + leg.normalized() * gone - p).rotated(-h)
		var want := atan(2.0 * BASE * sin(aim.angle()) / maxf(aim.length(), 1.0))
		steer += clampf(clampf(want, -0.78, 0.78) - steer, -0.06, 0.06)
		var axle := p - Vector2.from_angle(h) * REAR + Vector2.from_angle(h) * 0.2
		h += 0.2 * tan(steer) / BASE
		p = axle + Vector2.from_angle(h) * REAR
		t += 0.2 * sin(h - t) / REACH
		if k % 3 == 0 and (gone_out or k > 60): # on the street it has to come into line first
			var pin := p - Vector2.from_angle(h) * PIN
			_measure(p, h, LORRY, "the lorry")
			_measure(pin - Vector2.from_angle(t) * TO_PIN, t, TRAILER, "the trailer")


func _measure(mid: Vector2, h: float, half: Vector2, who: String) -> void:
	var f := Vector2.from_angle(h)
	var r := Vector2(-f.y, f.x)
	var deep := float(_yard["d"]) * 0.5
	for side: float in [-1.0, 1.0]:
		var a := -half.x
		while a <= half.x + 0.01:
			var p := mid + f * a + r * half.y * side
			var rel := p - _middle
			var q := Vector2(rel.dot(_over), rel.dot(_out))
			for s in _solid:
				var d := Vector2(maxf(maxf(s.position.x - q.x, q.x - s.end.x), 0.0), maxf(maxf(s.position.y - q.y, q.y - s.end.y), 0.0)).length()
				if d < _air:
					_air = d
					_where = "%s, at %.0f, %.0f in the yard" % [who, q.x, q.y]
			if q.y > deep + 3.0 and absf(a) > half.x - 0.1 and absf(q.x - _gate) < 22.0:
				var hit := gen.nearest_road(p.x, p.y, 40.0)
				if hit.get("found", false) and (p - Vector2(float(hit["x"]), float(hit["z"]))).dot(_out) < 0.0:
					a += half.x / 8.0 # over the near kerb it comes out of the gate
					continue
				var d := float(hit["half_width"]) + KERB - Vector2(float(hit["x"]), float(hit["z"])).distance_to(p) if hit.get("found", false) else -9.0
				if d + ENOUGH < _air: # over the kerb by this much is still fine
					_air = d + ENOUGH
					_where = "%s, over the kerb at %.0f, %.0f from the yard" % [who, q.x, q.y]
			a += half.x / 8.0
