class_name SmoothWatch
extends Node
## Finds things that are moved by a script in every frame and then smoothed once more by the engine. The engine draws
## such a thing between where it was at the last two physics ticks and where it has just been put, which shows as a
## shiver. Whatever moves in _process needs physics_interpolation_mode = OFF, or has to move in _physics_process.
## What moves in one frame only, as a lamp that is tilted when it is switched on, does no harm and is not counted.
## Add it to a test, give it something to watch, and look at `found` in the end.

var root: Node
var every := 2 # look at two frames together out of so many: a whole country takes a while to look through
var found := {} # name -> how often
var moved := {} # all that moved in a frame, rightly or not

var _before := {}
var _last := {} # what moved in the frame before


func _init(what: Node, two_in: int = 2) -> void:
	root = what
	every = two_in
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000000 # after everything else


func _enter_tree() -> void:
	get_tree().process_frame.connect(_frame_begins)


func _exit_tree() -> void:
	get_tree().process_frame.disconnect(_frame_begins)


func _frame_begins() -> void:
	_before.clear()
	if is_instance_valid(root) and Engine.get_process_frames() % every < 2:
		_note(root)


func _note(n: Node) -> void:
	if n is Node3D:
		_before[n] = (n as Node3D).transform
	for c in n.get_children():
		_note(c)


func _process(_dt: float) -> void:
	var now := {}
	for n: Variant in _before:
		if not is_instance_valid(n) or not (n as Node3D).is_inside_tree() or (n as Node3D).transform == _before[n]:
			continue
		var what := _name(n)
		now[n] = true
		if not _last.has(n):
			continue
		moved[what] = int(moved.get(what, 0)) + 1
		if (n as Node3D).is_physics_interpolated():
			found[what] = int(found.get(what, 0)) + 1
	_last = now


## The path below what is watched, without the numbers the engine makes up.
func _name(n: Node) -> String:
	var bits := PackedStringArray()
	for part in String(root.get_path_to(n)).split("/"):
		bits.append(part.split("@")[1] if part.begins_with("@") else part)
	return "/".join(bits)
