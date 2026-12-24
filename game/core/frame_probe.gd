class_name FrameProbe
extends Node
## Finds out what makes a frame slow. While it is running every frame is split
## into physics, scripts and drawing, and work that reports itself with note()
## is added up by name. Slow frames are listed when the run ends.
##   --bench=6 --quit=20 --spikes[=25]   list every frame over 25 ms

static var on := false
static var _parts: Dictionary = {}

var limit := 25.0
var slow: Array[String] = []
var count := 0
var worst_parts: Dictionary = {}

var _late: Node
var _start := 0
var _physics_from := 0
var _physics_ticks := 0
var _physics_ms := 0.0
var _process_from := 0
var _process_ms := 0.0
var _compiled := 0
var _time := 0.0


## Adds time (from Time.get_ticks_usec()) to a named kind of work in this frame.
static func note(what: String, from_usec: int) -> void:
	if on:
		_parts[what] = float(_parts.get(what, 0.0)) + (Time.get_ticks_usec() - from_usec) / 1000.0


func _ready() -> void:
	on = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -100000
	process_physics_priority = -100000
	limit = maxf(Args.number("spikes", 25.0), 2.0)
	_late = LateProbe.new()
	_late.early = self
	add_child(_late)


func _exit_tree() -> void:
	on = false


static func _compilations() -> int:
	var n := 0
	for m: int in [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH, Performance.PIPELINE_COMPILATIONS_SURFACE, Performance.PIPELINE_COMPILATIONS_DRAW, Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]:
		n += int(Performance.get_monitor(m))
	return n


func _physics_process(_dt: float) -> void:
	if _physics_ticks == 0:
		_physics_from = Time.get_ticks_usec()
	_physics_ticks += 1


## A new frame's scripts begin here: close the books on the frame before.
func _process(dt: float) -> void:
	var now := Time.get_ticks_usec()
	_time += dt
	if _start > 0:
		# The physics that just ran belongs to the frame that is starting, so take it off this one.
		var physics_now := (now - _physics_from) / 1000.0 if _physics_ticks > 0 else 0.0
		var frame := (now - _start) / 1000.0 - physics_now + _physics_ms
		if frame > limit:
			count += 1
			var made := _compilations()
			var names := _parts.keys()
			names.sort_custom(func(a: String, b: String) -> bool: return _parts[a] > _parts[b])
			var text := ""
			for k: String in names.slice(0, 5):
				if _parts[k] >= 0.3:
					text += ", %s %.1f" % [k, _parts[k]]
			slow.append("%6.1f s  %5.1f ms: physics %.1f (%d ticks), scripts %.1f, drawing and waiting %.1f, new pipelines %d%s" % [_time, frame, _physics_ms, _last_ticks, _process_ms, frame - _physics_ms - _process_ms, made - _compiled, text])
			_compiled = made
		else:
			_compiled = _compilations()
		_physics_ms = physics_now
		_last_ticks = _physics_ticks
	_physics_ticks = 0
	_parts.clear()
	_start = now
	_process_from = now


var _last_ticks := 0


func _late_process() -> void:
	_process_ms = (Time.get_ticks_usec() - _process_from) / 1000.0


func reset() -> void:
	slow.clear()
	count = 0


func report() -> void:
	print("   %d frames over %.0f ms" % [count, limit])
	for line in slow.slice(0, 40):
		print("     ", line)


class LateProbe extends Node:
	var early: FrameProbe

	func _ready() -> void:
		process_priority = 100000

	func _process(_dt: float) -> void:
		early._late_process()
