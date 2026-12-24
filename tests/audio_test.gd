extends Node
## Checks the sound: every generated sound is clean, the live streams keep going
## without a gap while the game itself is stuck, and they cost little to make.
##   godot --headless --path . res://tests/audio_test.tscn [-- --wav=<file>]

const RATE := 44100.0

var _failed := 0
var _session: DriveSession
var _audio: DriveAudio
var _capture := AudioEffectCapture.new()
var _taken: PackedVector2Array = []


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("ok    " if ok else "FAIL  ") + what)
	if not ok:
		_failed += 1


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout


func _run() -> void:
	_short_sounds()
	_engines()
	UiSound.play("move")
	UiSound.play("nothing like this")
	await _menu_music()
	await _drive()
	print("PASSED" if _failed == 0 else "FAILED (%d)" % _failed)
	get_tree().quit(0 if _failed == 0 else 1)


## Behind the menus soft chords fade in; they stop when a drive begins.
func _menu_music() -> void:
	var source := GDScript.new()
	source.source_code = "extends Node\nvar session: Variant = null\n"
	source.reload()
	var main := Node.new()
	main.set_script(source)
	var music := MusicPlayer.new()
	main.add_child(music)
	add_child(main)
	var heard := false
	for i in 120: # a slow computer takes a while to make it
		await _wait(0.25)
		heard = music._bed.playing and music._bed.volume_db > -60.0
		if heard:
			break
	main.set("session", main)
	await _wait(1.6)
	_check(heard and not music._bed.playing, "music in the menus only")
	main.set("session", null)
	main.queue_free()


func _short_sounds() -> void:
	for sound: String in SoundForge.get_names():
		if sound == "ambience":
			continue
		var made := SoundForge.make(sound)
		var data: PackedByteArray = made["data"]
		var step := 4 if made["stereo"] else 2
		var n := data.size() / step
		var peak := 0
		var sum := 0.0
		for i in n:
			var v := data.decode_s16(i * step)
			peak = maxi(peak, absi(v))
			sum += v
		# A loop's end must meet its start; anything else must begin and end in silence.
		var seam := absi(data.decode_s16((n - 1) * step) - data.decode_s16(0))
		var ends := maxi(absi(data.decode_s16(0)), absi(data.decode_s16((n - 1) * step)))
		var clean: bool = (seam < 6500) if made["loop"] else (ends < 500)
		if not (peak > 2000 and peak < 32700 and absf(sum / n) < 330.0 and clean):
			_check(false, "%s: peak %d, offset %.0f, seam %d, ends %d" % [sound, peak, sum / n, seam, ends])
	_check(SoundForge.make("no such sound").is_empty(), "short sounds made (%d of them)" % SoundForge.get_names().size())


func _engines() -> void:
	# Every vehicle, and one that says nothing about its sound at all.
	var specs := {"unknown": {"sound": {"colour": "blue", "pipe": "long"}}}
	for id: String in VehicleSpecs.SPECS:
		specs[id] = VehicleSpecs.get_spec(id)
	for id: String in specs:
		var s := SynthStream.new()
		s.setup("engine", SoundBank.engine_sound(specs[id]))
		var red := float(specs[id].get("redline_rpm", 6500.0))
		s.set_param(SynthStream.ENGINE_RUNNING, 1.0)
		s.set_param(SynthStream.ENGINE_GAIN, 1.0)
		var peak := 0.0
		var sum := 0.0
		var n := 0
		for b in 160:
			s.set_param(SynthStream.ENGINE_RPM, red * (0.15 + 0.85 * b / 160.0))
			s.set_param(SynthStream.ENGINE_THROTTLE, 1.0 if b < 140 else 0.0)
			for f in s.render(512, RATE):
				peak = maxf(peak, maxf(absf(f.x), absf(f.y)))
				sum += f.x * f.x
				n += 1
		var rms := linear_to_db(sqrt(sum / n))
		_check(is_finite(sum) and peak < 0.9 and peak > 0.03 and rms > -40.0 and rms < -11.0, "engine %s: peak %.2f, loudness %.1f dB" % [id, peak, rms])


func _collect() -> void:
	_taken.append_array(_capture.get_buffer(_capture.get_frames_available()))


## The longest stretch of complete silence, in milliseconds.
func _gap(frames: PackedVector2Array) -> float:
	var longest := 0
	var now := 0
	for f in frames:
		now = now + 1 if absf(f.x) < 1e-6 and absf(f.y) < 1e-6 else 0
		longest = maxi(longest, now)
	return longest * 1000.0 / AudioServer.get_mix_rate()


## Seconds of sound made for every second that went by.
func _pace(frames: PackedVector2Array, from_usec: int) -> float:
	return frames.size() / AudioServer.get_mix_rate() / ((Time.get_ticks_usec() - from_usec) / 1e6)


func _rms(frames: PackedVector2Array) -> float:
	var sum := 0.0
	for f in frames:
		sum += f.x * f.x + f.y * f.y
	return linear_to_db(maxf(sqrt(sum / maxf(frames.size() * 2.0, 1.0)), 1e-6))


func _drive() -> void:
	_session = DriveSession.new()
	_session.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_session)
	_session.start({"scene": "track", "vehicle": Args.text("vehicle", "hatchback")})
	if _session.audio == null: # not made when there is no window
		_audio = DriveAudio.new()
		_audio.session = _session
		_session.add_child(_audio)
		_session.audio = _audio
		_audio.attach(_session.vehicle)
	_audio = _session.audio
	_capture.buffer_length = 8.0
	AudioServer.add_bus_effect(0, _capture)
	Controls.enabled = true
	await _wait(2.5)
	Controls.script_input = {"throttle": 1.0, "brake": 0.0, "steer": 0.0}
	_capture.clear_buffer()
	var from := Time.get_ticks_usec()
	await _wait(3.0)
	var before := _capture.get_buffer(_capture.get_frames_available())
	_taken.append_array(before)
	var usual := _pace(before, from)

	# The game freezes for a fifth of a second, then half a second. The sound must not notice.
	# With no sound card, Godot keeps time by sleeping, which runs slow on a busy machine. So the
	# sound made while stuck is compared with what the same machine made just before.
	_capture.clear_buffer()
	from = Time.get_ticks_usec()
	for ms: int in [200, 500, 200]:
		OS.delay_msec(ms)
		await get_tree().process_frame
	await _wait(0.1)
	var during := _capture.get_buffer(_capture.get_frames_available())
	_taken.append_array(during)
	var stuck := _pace(during, from)
	_check(stuck > usual * 0.6 and usual > 0.2 and _gap(during) < 1.0, "no gap while the game was stuck: sound at %.2f of full pace, %.2f before, longest silence %.2f ms" % [stuck, usual, _gap(during)])
	await _wait(4.0)
	Controls.script_input = {"throttle": 0.0, "brake": 0.0, "steer": 0.0}
	await _wait(1.5)
	Controls.script_input = {"throttle": 0.0, "brake": 0.6, "steer": 0.7}
	await _wait(2.5)
	_collect()
	_audio.play_once("tick")
	_audio.play_once("no such sound")
	_audio.set_loop("wiper", 0.5)
	_audio.set_space(1.0)
	await _wait(1.5)
	_collect()
	var peak := 0.0
	for f in _taken:
		peak = maxf(peak, maxf(absf(f.x), absf(f.y)))
	_check(peak < 0.99 and peak > 0.05, "nothing clips: peak %.2f, loudness %.1f dB" % [peak, _rms(_taken)])

	get_tree().paused = true
	await _wait(1.0)
	_capture.clear_buffer()
	await _wait(0.5)
	var hushed := _rms(_capture.get_buffer(_capture.get_frames_available()))
	_check(hushed < -50.0, "the car is quiet behind the pause menu: %.1f dB" % hushed)
	get_tree().paused = false
	await _wait(0.5)

	var total := 0.0
	var cost := _audio.cost()
	var text := ""
	for part: String in cost:
		total += float(cost[part]["share"])
		text += " %s %.2f%% (longest %.2f ms)" % [part, float(cost[part]["share"]) * 100.0, cost[part]["longest_ms"]]
	_check(total < 0.05, "live sound uses %.2f%% of one core:%s" % [total * 100.0, text])
	if Args.has("wav"):
		_save(Args.text("wav"))
	_session.queue_free()
	await _wait(0.3) # the sound thread lets go of its streams a moment later


func _save(path: String) -> void:
	var bytes := PackedByteArray()
	bytes.resize(_taken.size() * 4)
	for i in _taken.size():
		bytes.encode_s16(i * 4, int(clampf(_taken[i].x, -1.0, 1.0) * 32767.0))
		bytes.encode_s16(i * 4 + 2, int(clampf(_taken[i].y, -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(AudioServer.get_mix_rate())
	w.stereo = true
	w.data = bytes
	w.save_to_wav(path)
