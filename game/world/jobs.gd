class_name JobQueue
extends RefCounted
## Runs work on background threads, a few at a time, nearest first, and hands
## the results back on the main thread within a time budget per frame.
##
## The first jobs of each script run one at a time. Godot 4.8 notes the types of an untyped sum the first
## time it runs, and marks the note ready just before writing it: a second thread that reads it in between
## crashes the game. After a few jobs the notes are written and the rest can safely run side by side.
## Work done by the native library has no such trouble.

const ALONE := 12 # jobs of a script that run one at a time

static var _finished: Dictionary = {} # script -> how many of its jobs have ended, up to ALONE

var max_running := 4
var _pending: Array = []
var _sorted := true
var _running := 0
var _done: Array = []
var _mutex := Mutex.new()
var _tasks: Dictionary = {} # job number -> worker task id
var _owners: Dictionary = {} # job number -> the new script it belongs to
var _number := 0
var _closed := false
var _busy: Dictionary = {} # new scripts with a job running


func _init() -> void:
	max_running = clampi(OS.get_processor_count() - 2, 2, 6)


## Lower priority numbers run first. work runs on a thread and returns a
## value; deliver runs on the main thread with that value.
func add(priority: float, work: Callable, deliver: Callable) -> void:
	if _closed:
		return
	_pending.append([priority, work, deliver])
	_sorted = false


func busy() -> bool:
	return _running > 0 or not _pending.is_empty() or not _done.is_empty()


func pending_count() -> int:
	return _pending.size() + _running


func pump(budget_ms: float = 3.0) -> void:
	if not _sorted:
		_pending.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
		_sorted = true
	while _running < max_running:
		var job := _next()
		if job.is_empty():
			break
		_running += 1
		_number += 1
		_tasks[_number] = WorkerThreadPool.add_task(_run.bind(_number, job[1], job[2]))
		var script := _new_script(job[1])
		if script != null:
			_owners[_number] = script
			_busy[script] = true
	var start := Time.get_ticks_usec()
	while true:
		_mutex.lock()
		var item: Variant = _done.pop_front() if not _done.is_empty() else null
		_mutex.unlock()
		if item == null:
			break
		_running -= 1
		WorkerThreadPool.wait_for_task_completion(_tasks[item[2]]) # it has ended; this lets go of it
		_tasks.erase(item[2])
		if _owners.has(item[2]):
			var script: Script = _owners[item[2]]
			_finished[script] = int(_finished.get(script, 0)) + 1
			_busy.erase(script)
			_owners.erase(item[2])
		var from := Time.get_ticks_usec()
		(item[0] as Callable).call(item[1])
		if FrameProbe.on:
			FrameProbe.note(_name_of(item[0]), from)
		if (Time.get_ticks_usec() - start) > budget_ms * 1000.0:
			break


## For the list of slow frames: which part of the world, and what it did.
func _name_of(work: Callable) -> String:
	var object := work.get_object()
	var script: Script = object.get_script() if object != null else null
	return "%s.%s" % [script.resource_path.get_file().get_basename() if script != null else "?", work.get_method()]


## Takes the first job whose script is free, or nothing.
func _next() -> Array:
	for i in range(_pending.size() - 1, -1, -1):
		var job: Array = _pending[i]
		if _busy.is_empty() or not _busy.has(_new_script(job[1])):
			_pending.remove_at(i)
			return job
	return []


## The script that does the work, if it still has to run alone. Nothing for the native library.
func _new_script(work: Callable) -> Script:
	var object := work.get_object()
	var script: Script = object if object is Script else (object.get_script() if object != null else null)
	return script if script != null and int(_finished.get(script, 0)) < ALONE else null


## Blocks until everything queued has been delivered. For loading screens.
func drain() -> void:
	while busy():
		pump(1000.0)
		if busy():
			OS.delay_msec(2)


## Drops what has not begun and takes nothing new. What is running goes on; quiet() says when it has ended.
func cancel() -> void:
	_closed = true
	_pending.clear()


func quiet() -> bool:
	for number: int in _tasks:
		if not WorkerThreadPool.is_task_completed(_tasks[number]):
			return false
	return true


## Drops what has not begun and waits for the rest. Godot can hang while closing if work is still
## queued, so this must run before the world goes away.
func finish() -> void:
	_pending.clear()
	for number: int in _tasks:
		WorkerThreadPool.wait_for_task_completion(_tasks[number])
	_tasks.clear()
	_owners.clear()
	_busy.clear()
	_done.clear()
	_running = 0


func _run(number: int, work: Callable, deliver: Callable) -> void:
	var result: Variant = work.call()
	_mutex.lock()
	_done.append([deliver, result, number])
	_mutex.unlock()
