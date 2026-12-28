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

static var worked := 0 # microseconds of work done on threads since the game began, for measurements
static var _finished: Dictionary = {} # script -> how many of its jobs have ended, up to ALONE

## Whose work comes and goes all through a drive: herds, talk, the map, clearing out memory. Nobody waits for it.
const PASSING := ["animals", "voices", "map_store", "world"]
static var _passing: Dictionary = {} # script -> whether it is one of those

const LARGE := 10 # pieces a frame that took a thread more than 1.5 ms: the renderer has to take in their shapes

## While nobody can see the world: as many threads as there are and most of every frame, instead of a few
## threads and a sliver of each frame.
var hurry := false
var max_running := 4
## Jobs at a time while hurrying. A few threads always stay free: the engine sorts what is to be drawn and moves
## the physics on the same threads, and would stand still behind a long job.
var rush := 6
var _pending: Array = []
var _sorted := true
var _added := 0
var _running := 0
var _done: Array = []
var _mutex := Mutex.new()
var _tasks: Dictionary = {} # job number -> worker task id
var _owners: Dictionary = {} # job number -> the new script it belongs to
var _handed: Dictionary = {} # job number -> the job, while it runs
var _number := 0
var _closed := false
var handed_in := 0 # jobs done that somebody may have waited for, see needed()
var _busy: Dictionary = {} # new scripts with a job running


func _init() -> void:
	var cores := int(Args.number("threads", OS.get_processor_count())) # --threads=4: as on a small laptop
	max_running = clampi(cores - 2, 2, 6)
	rush = clampi(cores - 3, 2, 12)


## Lower priority numbers run first. work runs on a thread and returns a
## value; deliver runs on the main thread with that value.
func add(priority: float, work: Callable, deliver: Callable) -> void:
	if _closed:
		return
	_added += 1
	_pending.append([-priority, -_added, work, deliver]) # sorts by itself: the last goes first
	_sorted = false


func busy() -> bool:
	return _running > 0 or not _pending.is_empty() or not _done.is_empty()


## What is being worked on or waits, by name, for checks.
func names() -> PackedStringArray:
	var out: PackedStringArray = []
	for job: Array in _pending + _handed.values():
		out.append(Stages.name_of(job[3]))
	return out


## Whether anything is still to come that belongs to what one sees. How many jobs are left says little: all the
## houses of a town are one job until they are planned.
func needed() -> bool:
	for job: Array in _handed.values():
		if not _passes(job[3]):
			return true
	for i in range(_pending.size() - 1, -1, -1):
		if not _passes(_pending[i][3]):
			return true
	return false


static func _passes(deliver: Callable) -> bool:
	var object := deliver.get_object()
	var script: Script = object if object is Script else (object.get_script() if object != null else null)
	if script == null:
		return false
	if not _passing.has(script):
		_passing[script] = script.resource_path.get_file().get_basename() in PASSING
	return _passing[script]


func pending_count() -> int:
	return _pending.size() + _running


func pump(budget_ms: float = 3.0) -> void:
	if not _sorted:
		_pending.sort()
		_sorted = true
	if hurry:
		budget_ms = maxf(budget_ms, 9.0)
	var start := Time.get_ticks_usec()
	var large := 0
	_hand_out()
	while true:
		_mutex.lock()
		var item: Variant = _done.pop_front() if not _done.is_empty() else null
		_mutex.unlock()
		if item == null:
			# Much of the work is small and leads to more: worth a moment's wait rather than a whole frame.
			if hurry and _running > 0 and (Time.get_ticks_usec() - start) < budget_ms * 1000.0:
				OS.delay_usec(150)
				continue
			break
		_running -= 1
		WorkerThreadPool.wait_for_task_completion(_tasks[item[2]]) # it has ended; this lets go of it
		_tasks.erase(item[2])
		_handed.erase(item[2])
		if _owners.has(item[2]):
			var script: Script = _owners[item[2]]
			_finished[script] = int(_finished.get(script, 0)) + 1
			_busy.erase(script)
			_owners.erase(item[2])
		if not _passes(item[0]):
			handed_in += 1
		var from := Time.get_ticks_usec()
		(item[0] as Callable).call(item[1])
		if FrameProbe.on or Stages.on:
			var name := Stages.name_of(item[0])
			FrameProbe.note(name, from)
			Stages.count(name, item[3], Time.get_ticks_usec() - from)
		if (Time.get_ticks_usec() - start) > budget_ms * 1000.0:
			break
		if hurry:
			if int(item[3]) > 1500:
				large += 1
				if large >= LARGE:
					break
			_hand_out()


## Starts as many jobs as may run at once.
func _hand_out() -> void:
	while _running < (rush if hurry else max_running):
		var job := _next()
		if job.is_empty():
			return
		_running += 1
		_number += 1
		_handed[_number] = job
		_tasks[_number] = WorkerThreadPool.add_task(_run.bind(_number, job[2], job[3]), hurry)
		var script := _new_script(job[2])
		if script != null:
			_owners[_number] = script
			_busy[script] = true


## Takes the first job whose script is free, or nothing.
func _next() -> Array:
	for i in range(_pending.size() - 1, -1, -1):
		var job: Array = _pending[i]
		if _busy.is_empty() or not _busy.has(_new_script(job[2])):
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
	var from := Time.get_ticks_usec()
	var result: Variant = work.call()
	var took := Time.get_ticks_usec() - from
	_mutex.lock()
	worked += took
	_done.append([deliver, result, number, took])
	_mutex.unlock()
