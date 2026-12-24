class_name JobQueue
extends RefCounted
## Runs work on background threads, a few at a time, nearest first, and hands
## the results back on the main thread within a time budget per frame.

var max_running := 4
var _pending: Array = []
var _sorted := true
var _running := 0
var _done: Array = []
var _mutex := Mutex.new()
var _tasks: Dictionary = {} # job number -> worker task id
var _number := 0


func _init() -> void:
	max_running = clampi(OS.get_processor_count() - 2, 2, 6)


## Lower priority numbers run first. work runs on a thread and returns a
## value; deliver runs on the main thread with that value.
func add(priority: float, work: Callable, deliver: Callable) -> void:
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
	while _running < max_running and not _pending.is_empty():
		var job: Array = _pending.pop_back()
		_running += 1
		_number += 1
		_tasks[_number] = WorkerThreadPool.add_task(_run.bind(_number, job[1], job[2]))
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
		var from := Time.get_ticks_usec()
		(item[0] as Callable).call(item[1])
		FrameProbe.note(String((item[0] as Callable).get_method()), from)
		if (Time.get_ticks_usec() - start) > budget_ms * 1000.0:
			break


## Blocks until everything queued has been delivered. For loading screens.
func drain() -> void:
	while busy():
		pump(1000.0)
		if busy():
			OS.delay_msec(2)


## Drops what has not begun and waits for the rest. Godot can hang while closing if work is still
## queued, so this must run before the world goes away.
func finish() -> void:
	_pending.clear()
	for number: int in _tasks:
		WorkerThreadPool.wait_for_task_completion(_tasks[number])
	_tasks.clear()
	_done.clear()
	_running = 0


func _run(number: int, work: Callable, deliver: Callable) -> void:
	var result: Variant = work.call()
	_mutex.lock()
	_done.append([deliver, result, number])
	_mutex.unlock()
