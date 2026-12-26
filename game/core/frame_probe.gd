class_name FrameProbe
extends Node
## Finds out what makes a frame slow. While it is running every frame is split
## into physics, scripts and drawing, and work that reports itself with note()
## is added up by name. Slow frames are listed when the run ends.
##   --bench=6 --quit=20 --spikes[=25]   list every frame over 25 ms
##   --tally=8 --quit=60                 after 8 s, hide one kind of thing after another and print what each cost

static var on := false
static var waking := "" # the part of the game that is having its first turn, see Slices.wake()
static var _parts: Dictionary = {}

var limit := 25.0
var slow: Array[String] = []
var where := Callable() # says what the player sees at the moment, for the list
var count := 0
var worst_parts: Dictionary = {}
var all_physics := 0.0 # ms in physics and in scripts since reset(), and how many frames and physics steps that was
var all_scripts := 0.0
var all_frames := 0
var all_ticks := 0

var _late: Node
var _start := 0
var _physics_from := 0
var _physics_ticks := 0
var _physics_ms := 0.0
var _tick_from := 0
var _ticks_now := 0.0 # ms in physics scripts; the rest of the physics is the engine moving things and taking in new ones
var _ticks_ms := 0.0
var _before: Dictionary = {}
var _deferred_from := 0
var _deleting_from := 0
var _step_from := 0
var _answers_from := 0
var _turn := ""
var _process_from := 0
var _process_ms := 0.0
var _compiled := 0
var _things := PackedInt64Array([0, 0, 0]) # nodes, resources and bytes of pictures, as of the last frame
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
	limit = maxf(Args.number("spikes", 25.0), 2.0) if Args.has("spikes") else 1e9
	get_tree().process_frame.connect(_frame_begins)
	if Args.has("spikes"):
		get_tree().node_added.connect(_note_newcomer)
	_late = LateProbe.new()
	_late.early = self
	add_child(_late)


func _exit_tree() -> void:
	on = false


var _came: Array = [] # [when, node] of what is drawn and came into the scene lately


func _note_newcomer(n: Node) -> void:
	if n is GeometryInstance3D:
		_came.append([Time.get_ticks_msec(), n])


## What came into the scene in the last second: whose it is, its shader and how its shape is made up.
func _newcomers() -> String:
	var kinds := {}
	for c: Array in _came:
		if Time.get_ticks_msec() - int(c[0]) > 1500 + limit or not is_instance_valid(c[1]):
			continue
		var g: GeometryInstance3D = c[1]
		var mesh: Mesh = g.get("mesh") if g is MeshInstance3D else ((g as MultiMeshInstance3D).multimesh.mesh if g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh != null else null)
		var from: Node = g
		while from != null and from.get_script() == null:
			from = from.get_parent()
		for i in (mesh.get_surface_count() if mesh != null else 0):
			var m := g.material_override if g.material_override != null else mesh.surface_get_material(i)
			var shader := String(m.shader.resource_path.get_file()) if m is ShaderMaterial and m.shader != null else (m.get_class() if m != null else "none")
			kinds["%s %s %s %x" % [from.name if from != null else &"?", g.get_class().left(5), shader, mesh.surface_get_format(i) if mesh is ArrayMesh else 0]] = true
	_came = _came.filter(func(c: Array) -> bool: return Time.get_ticks_msec() - int(c[0]) < 1500)
	return ", came: " + "; ".join(PackedStringArray(kinds.keys()))


static func _compilations() -> int:
	var n := 0
	for m: int in [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH, Performance.PIPELINE_COMPILATIONS_SURFACE, Performance.PIPELINE_COMPILATIONS_DRAW, Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]:
		n += int(Performance.get_monitor(m))
	return n


## What came into being shows whether a slow frame unpacked something.
static func _count_things() -> PackedInt64Array:
	return PackedInt64Array([int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), int(Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)), int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))])


func _physics_process(_dt: float) -> void:
	if _step_from > 0:
		note("engine step", _step_from)
		_step_from = 0
	if _physics_ticks == 0:
		_physics_from = Time.get_ticks_usec()
		_before = _parts # what is noted from now on belongs to the frame that is starting
		_parts = {}
	_tick_from = Time.get_ticks_usec()
	_physics_ticks += 1


## Whoever waits for process_frame goes on before the scripts of the frame.
func _frame_begins() -> void:
	if _step_from > 0:
		note("engine step", _step_from)
		_step_from = 0
	_answers_from = Time.get_ticks_usec()


## A new frame's scripts begin here: close the books on the frame before.
func _process(dt: float) -> void:
	var now := Time.get_ticks_usec()
	if _answers_from > 0 and _physics_ticks > 0:
		note("waiting for the frame", _answers_from)
	_time += dt
	var own := OwnTime.usec()
	if _start > 0:
		# The physics that just ran belongs to the frame that is starting, so take it off this one.
		var physics_now := (now - _physics_from) / 1000.0 if _physics_ticks > 0 else 0.0
		var frame := (now - _start) / 1000.0 - physics_now + _physics_ms
		all_physics += physics_now
		all_scripts += _process_ms
		all_frames += 1
		all_ticks += _physics_ticks
		if frame > limit:
			count += 1
			var made := _compilations()
			var parts := _before if _physics_ticks > 0 else _parts
			var names := parts.keys()
			names.sort_custom(func(a: String, b: String) -> bool: return parts[a] > parts[b])
			var text := ""
			for k: String in names.slice(0, 9):
				if parts[k] >= 0.3:
					text += ", %s %.1f" % [k, parts[k]]
			var things := _count_things()
			text += ", nodes %+d, resources %+d, pictures %+.1f MB" % [things[0] - _things[0], things[1] - _things[1], (things[2] - _things[2]) / 1048576.0]
			if made > _compiled:
				text += _newcomers()
			if _turn != "":
				text += ", first turn of %s" % _turn
			if where.is_valid():
				text += ", " + String(where.call())
			slow.append("%6.1f s  %5.1f ms, %.1f of it at work: physics %.1f (%d ticks, %.1f of it scripts), scripts %.1f, drawing and waiting %.1f, new pipelines %d%s" % [_time, frame, (own - _own_from) / 1000.0, _physics_ms, _last_ticks, _ticks_ms, _process_ms, frame - _physics_ms - _process_ms, made - _compiled, text])
			_compiled = made
		else:
			_compiled = _compilations()
		_things = _count_things()
		_physics_ms = physics_now
		_ticks_ms = _ticks_now
		_last_ticks = _physics_ticks
	if _physics_ticks == 0:
		_parts.clear()
	_physics_ticks = 0
	_ticks_now = 0.0
	_start = now
	_own_from = own
	_process_from = now
	_turn = waking


var _last_ticks := 0
var _own_from := 0


## After the scripts of a tick come deferred calls, then nodes are deleted, and then the engine moves things.
func _late_tick() -> void:
	var now := Time.get_ticks_usec()
	_ticks_now += (now - _tick_from) / 1000.0
	_deferred_from = now
	_after_deferred.call_deferred()
	var last := LastWord.new()
	last.early = self
	add_child(last)
	last.queue_free()


func _after_deferred() -> void:
	note("deferred calls", _deferred_from)
	_deleting_from = Time.get_ticks_usec()


func _after_deleting() -> void:
	note("deleting", _deleting_from)
	_step_from = Time.get_ticks_usec()


func _late_process() -> void:
	_process_ms = (Time.get_ticks_usec() - _process_from) / 1000.0


func reset() -> void:
	slow.clear()
	count = 0
	all_physics = 0.0
	all_scripts = 0.0
	all_frames = 0
	all_ticks = 0


func report() -> void:
	print("   %d frames over %.0f ms" % [count, limit])
	for line in slow.slice(0, 40):
		print("     ", line)


## Hides one kind of thing after another and prints how much less there is to draw without it.
static func tally(world: Node3D) -> void:
	var tree := world.get_tree()
	await tree.create_timer(Args.number("tally", 8.0)).timeout
	var kinds: Dictionary = {} # what -> nodes
	for node: Node in world.find_children("*", "GeometryInstance3D", true, false):
		if not (node as GeometryInstance3D).visible:
			continue
		var what := String(node.name).trim_prefix("@").get_slice("@", 0)
		var at := node.get_parent()
		while at != null and at != world:
			var file := ((at.get_script() as Script).resource_path if at.get_script() != null else "")
			if file != "":
				what = "%s %s" % [file.get_file().get_basename(), node.get_meta("tally", what)]
				break
			at = at.get_parent()
		if not kinds.has(what):
			kinds[what] = []
		(kinds[what] as Array).append(node)
		node.set_meta("tally_layers", (node as GeometryInstance3D).layers)
	var all := await _measure(world)
	print("tally: everything %s" % _figures(all))
	for what: String in kinds:
		for node: Variant in kinds[what]:
			if is_instance_valid(node):
				(node as GeometryInstance3D).layers = 0 # not hidden: other things hang below it
		var without := await _measure(world)
		for node: Variant in kinds[what]:
			if is_instance_valid(node):
				(node as GeometryInstance3D).layers = node.get_meta("tally_layers")
		var less: Array = []
		for i in all.size():
			less.append(float(all[i]) - float(without[i]))
		print("tally: %s (%d) %s" % [what, (kinds[what] as Array).size(), _figures(less)])


static func _figures(f: Array) -> String:
	return "gpu %.2f ms, %d calls and %.2f M triangles seen, %d calls and %.2f M in shadows" % [f[0], f[1], float(f[2]) / 1e6, f[3], float(f[4]) / 1e6]


static func _measure(world: Node3D) -> Array:
	var vp := world.get_viewport()
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	for i in 8:
		await RenderingServer.frame_post_draw
	var sum := [0.0, 0.0, 0.0, 0.0, 0.0]
	for i in 24:
		await RenderingServer.frame_post_draw
		sum[0] += RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()) / 24.0
		sum[1] += vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME) / 24.0
		sum[2] += vp.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME) / 24.0
		sum[3] += vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME) / 24.0
		sum[4] += vp.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME) / 24.0
	return sum


## Deleted after everything else that was to be deleted in a tick.
class LastWord extends Node:
	var early: FrameProbe

	func _notification(what: int) -> void:
		if what == NOTIFICATION_PREDELETE and is_instance_valid(early):
			early._after_deleting()


class LateProbe extends Node:
	var early: FrameProbe

	func _ready() -> void:
		process_priority = 100000
		process_physics_priority = 100000

	func _process(_dt: float) -> void:
		early._late_process()

	func _physics_process(_dt: float) -> void:
		early._late_tick()
