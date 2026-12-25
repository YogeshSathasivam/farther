class_name Stages
extends RefCounted
## With --warm-log: says when each stage of starting the game or a drive was reached, when each part of the
## world was finished, and how long every kind of background work took on the threads.

static var on := Args.has("warm-log")
static var _done := {} # part of the world -> when it was last seen finished, seconds
static var _work := {} # kind of work -> [times, ms in all, longest ms, ms on the main thread]


static func now() -> float:
	return Time.get_ticks_msec() / 1000.0


static func mark(what: String) -> void:
	if on:
		print("stage %6.2f s  %s" % [now(), what])


## Called every frame while waiting, with World.ready_report().
static func watch(report: Dictionary) -> void:
	if not on:
		return
	for what: String in report:
		if float(report[what]) < 1.0:
			_done.erase(what)
		elif not _done.has(what):
			_done[what] = now()


## Work that has been done: microseconds on a thread, and then on the main thread to put it in place.
static func count(what: String, usec: int, usec_main: int) -> void:
	if not on:
		return
	var w: Array = _work.get(what, [0, 0.0, 0.0, 0.0])
	_work[what] = [int(w[0]) + 1, float(w[1]) + usec / 1000.0, maxf(float(w[2]), usec / 1000.0), float(w[3]) + usec_main / 1000.0]


## Prints the parts and the work so far, and starts counting anew.
static func tell(title: String) -> void:
	if not on:
		return
	mark(title)
	for what: String in _done:
		print("   %-12s finished at %6.2f s" % [what, _done[what]])
	var names := _work.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return float(_work[a][1]) > float(_work[b][1]))
	for what: String in names:
		var w: Array = _work[what]
		print("   %-34s %4d times, %7.0f ms on threads, longest %5.0f ms, %5.0f ms on the main thread" % [what, w[0], w[1], w[2], w[3]])
	_work.clear()
	_done.clear()


## Which script and function a piece of work is.
static func name_of(work: Callable) -> String:
	var object := work.get_object()
	var script: Script = object if object is Script else (object.get_script() if object != null else null)
	return "%s.%s" % [script.resource_path.get_file().get_basename() if script != null else "native", work.get_method()]
