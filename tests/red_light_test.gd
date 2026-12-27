extends Node
## When a red light counts against the driver: for driving over the line on red, and never for the light of a road
## that the sat-nav only thought it was on.
##   godot --headless --path . res://tests/red_light_test.tscn

const NODE := Vector3i(0, 0, 1)
const OTHER := Vector3i(0, 0, 2)
const FAR := Vector3i(0, 0, 3)


class Way:
	extends RoadCursor
	var ways := {
		Vector3i(1, 0, 0): {"a_node": FAR, "b_node": NODE, "a_radius": 30.0, "b_radius": 12.0},
		Vector3i(2, 0, 0): {"a_node": NODE, "b_node": OTHER, "a_radius": 12.0, "b_radius": 12.0},
		Vector3i(3, 0, 0): {"a_node": FAR, "b_node": OTHER, "a_radius": 12.0, "b_radius": 12.0}, # beside the first
	}
	var left := 100.0

	func valid() -> bool: return true
	func data() -> Dictionary: return ways[key]
	func to_junction() -> float: return left
	func speed_limit() -> float: return 50.0


class Lights:
	extends WorldLink
	var lamp := 0 # at NODE; the other junctions have none

	func _init() -> void: super(WorldGen.new())
	func light(node: Vector3i, _key: Vector3i) -> int: return lamp if node == NODE else -1


var failures := 0


func _ready() -> void:
	# What, the light by metres before the line, what happens at the end, whether it counts.
	_try("over the line on red", func(_d: float) -> int: return 0, "on", 1)
	_try("over it on green", func(_d: float) -> int: return 2, "on", 0)
	_try("green at the last moment", func(d: float) -> int: return 0 if d > 1.0 else 2, "on", 0)
	_try("red when it is over the line already", func(d: float) -> int: return 2 if d > -1.0 else 0, "on", 0)
	_try("amber too late to stop for, then red", func(d: float) -> int: return 2 if d > 7.0 else (1 if d > 3.0 else 0), "on", 0)
	_try("amber in good time, then red", func(d: float) -> int: return 2 if d > 45.0 else (1 if d > 20.0 else 0), "on", 1)
	_try("red on the road beside, before its line", func(_d: float) -> int: return 0, "beside", 0)
	_try("red on the road beside, past its line", func(_d: float) -> int: return 0, "beside past", 0)
	_try("red, and it was facing the other way", func(_d: float) -> int: return 0, "about", 0)
	print("RED LIGHT TEST %s" % ("PASSED" if failures == 0 else "FAILED (%d)" % failures))
	get_tree().quit(1 if failures > 0 else 0)


func _try(what: String, light: Callable, end: String, want: int) -> void:
	var nav := Navigator.new()
	var way := Way.new()
	nav.cursor = way
	nav.on_road = true
	var lights := Lights.new()
	var score := DriveScore.new()
	score.link = lights
	way.key = Vector3i(1, 0, 0)
	const LONG := 12.0
	const SPEED := 9.0
	var line := 12.0 + 2.5 + LONG * 0.5
	var stop := {"on": 0.5, "beside": line + 2.0, "beside past": line - 3.0, "about": line + 30.0}
	while way.left > float(stop[end]):
		lights.lamp = light.call(way.left - line)
		score._lights(1.0 / 60.0, nav, SPEED, LONG)
		way.left -= SPEED / 60.0
	if end == "about":
		way.forward = false # and on to the end that is near already, over a line that is farther out
		way.left = 3.0
		score._lights(1.0 / 60.0, nav, SPEED, LONG)
	way.key = Vector3i(3 if end.begins_with("beside") else 2, 0, 0)
	way.forward = true
	way.left = 90.0
	if end == "about":
		way.ways[way.key]["a_node"] = FAR
	score._lights(1.0 / 60.0, nav, SPEED, LONG)
	print("  %s  %s: %d" % ["ok  " if score.reds == want else "FAIL", what, score.reds])
	if score.reds != want:
		failures += 1
	nav.free()
