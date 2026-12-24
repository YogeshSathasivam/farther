class_name SoundBank
extends RefCounted
## The short sounds and background loops. All are worked out by the native
## SoundForge when the game starts, on worker threads. Nothing is recorded, so
## there are no sound files to license or download.

static var _done: Dictionary = {} # name -> AudioStreamWAV
static var _tasks: Dictionary = {} # name -> worker task id
static var _made: Dictionary = {} # filled by the workers, read once their task is finished
static var _lock := Mutex.new()
static var _leaving := false


## Starts making every sound, menu sounds first, if that has not been done yet.
static func prepare() -> void:
	for sound: String in SoundForge.get_names():
		if sound != "ambience":
			_start(sound)


static func has(sound: String) -> bool:
	return SoundForge.get_names().has(sound)


## A sound if it is ready, otherwise null (it is then on its way).
static func find(sound: String) -> AudioStreamWAV:
	if _done.has(sound):
		return _done[sound]
	if not _tasks.has(sound):
		if not has(sound):
			return null
		_start(sound)
	if not WorkerThreadPool.is_task_completed(_tasks[sound]):
		return null
	return take(sound)


## A sound, waiting for it to be made if need be.
static func take(sound: String) -> AudioStreamWAV:
	if _done.has(sound):
		return _done[sound]
	if not has(sound):
		return null
	_start(sound)
	if not _tasks.has(sound): # the game is closing
		return null
	WorkerThreadPool.wait_for_task_completion(_tasks[sound])
	_tasks.erase(sound)
	_lock.lock()
	_done[sound] = _made[sound]
	_made.erase(sound)
	_lock.unlock()
	return _done[sound]


## Before the game closes. Godot never finishes closing while work is still queued, which it is when
## someone leaves soon after starting on a computer with few cores. Work not yet begun is skipped.
static func finish() -> void:
	_leaving = true
	for sound: String in _tasks:
		WorkerThreadPool.wait_for_task_completion(_tasks[sound])
	_tasks.clear()


static func _start(sound: String) -> void:
	if not _leaving and not _done.has(sound) and not _tasks.has(sound):
		_tasks[sound] = WorkerThreadPool.add_task(_make.bind(sound))


static func _make(sound: String) -> void:
	if _leaving:
		return
	var wav := to_wav(SoundForge.make(sound))
	_lock.lock()
	_made[sound] = wav
	_lock.unlock()


static func to_wav(made: Dictionary) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = made["rate"]
	w.stereo = made["stereo"]
	w.data = made["data"]
	if made["loop"]:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = (made["data"] as PackedByteArray).size() / (4 if made["stereo"] else 2)
	return w


## Everything the live sounds need to know about a vehicle: its own "sound" entry plus
## facts from the rest of its description. Vehicles without an entry still sound sensible.
static func engine_sound(spec: Dictionary) -> Dictionary:
	var s: Dictionary = (spec.get("sound", {}) as Dictionary).duplicate()
	if spec.get("electric", false):
		s["layout"] = "electric"
	s["idle"] = maxf(float(spec.get("idle_rpm", 850.0)), 300.0)
	s["redline"] = float(spec.get("redline_rpm", 6500.0))
	if not s.has("turbo") and spec.has("turbo_gain"):
		s["turbo"] = 0.35
	if not s.has("tread"):
		s["tread"] = clampf(float(spec.get("tyre_offroad", 0.0)), 0.0, 1.0)
	if not s.has("weight"):
		s["weight"] = clampf(sqrt(float(spec.get("mass", 1400.0)) / 1400.0), 0.8, 2.0)
	if not s.has("sleek"):
		s["sleek"] = clampf(1.3 - float(spec.get("cda", 0.7)), 0.0, 1.0)
	return s
