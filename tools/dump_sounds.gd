extends SceneTree
## Writes every generated sound to a folder as wav files, to listen to or measure.
## Run: godot --headless -s tools/dump_sounds.gd -- <folder>

func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://sounds"
	DirAccess.make_dir_recursive_absolute(out)
	var t0 := Time.get_ticks_msec()
	SoundBank._build()
	print("built in %d ms" % (Time.get_ticks_msec() - t0))
	for sound_name: String in SoundBank._built:
		(SoundBank._built[sound_name] as AudioStreamWAV).save_to_wav(out.path_join(sound_name + ".wav"))
	# The engine at a few speeds, half a second each.
	for id: String in ["hatchback", "coupe", "truck", "sedan_ev"]:
		var spec: Dictionary = load("res://game/vehicle/vehicle_specs.gd").SPECS[id]
		var synth := EngineSynth.new()
		var sound: Dictionary = spec.get("sound", {})
		synth.setup(int(sound.get("cylinders", 4)), float(sound.get("roughness", 0.3)), bool(spec.get("electric", false)), float(sound.get("pitch", 1.0)))
		var bytes := PackedByteArray()
		for step: Array in [[900.0, 0.06], [2500.0, 0.3], [4500.0, 1.0], [6000.0, 1.0], [3000.0, 0.06]]:
			var data := synth.render(16000, 32000.0, step[0], step[1], 0.3)
			var at := bytes.size()
			bytes.resize(at + data.size() * 2)
			for i in data.size():
				bytes.encode_s16(at + i * 2, int(clampf(data[i].x, -1.0, 1.0) * 32000.0))
		var w := AudioStreamWAV.new()
		w.format = AudioStreamWAV.FORMAT_16_BITS
		w.mix_rate = 32000
		w.data = bytes
		w.save_to_wav(out.path_join("engine_%s.wav" % id))
	quit()
