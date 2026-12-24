extends SceneTree
## Writes every generated sound to a folder as wav files, to listen to or measure:
## each vehicle's engine at idle, cruising, sweeping through the revs and on a short
## drive with gear changes, plus tyres, wind, rain and all the short sounds.
## Run: godot --headless -s tools/art/dump_sounds.gd -- <folder> [engines|roads|shorts]

const RATE := 44100
const BLOCK := 256
## Vehicles planned but not in the list yet, so their sound can be judged beforehand.
const PLANNED := {
	"muscle": {"idle_rpm": 700.0, "redline_rpm": 6500.0, "gears": [2.97, 2.07, 1.43, 1.0, 0.71, 0.57], "shift_time": 0.25, "mass": 1750.0,
		"sound": {"layout": "v8_cross", "level": 1.55, "exhaust": 1.1, "intake": 0.6, "mech": 0.3, "pipe": 3.3, "muffle": 0.32, "bright": 0.5, "drive": 0.7, "body": [82.0, 175.0, 410.0], "airbox": 120.0, "roughness": 0.55, "uneven": 0.85, "crackle": 0.4, "cabin": 66.0, "insulation": 0.4}},
	"suv": {"idle_rpm": 700.0, "redline_rpm": 6500.0, "gears": [5.0, 3.2, 2.14, 1.72, 1.31, 1.0, 0.82, 0.64], "shift_time": 0.2, "mass": 2250.0, "turbo_gain": 0.4,
		"sound": {"layout": "i6", "level": 0.6, "exhaust": 0.85, "intake": 0.6, "mech": 0.35, "pipe": 3.0, "muffle": 0.68, "bright": 0.45, "drive": 0.35, "body": [98.0, 215.0, 500.0], "airbox": 140.0, "roughness": 0.25, "uneven": 0.5, "crackle": 0.08, "turbo": 0.3, "blowoff": 0.2, "cabin": 64.0, "insulation": 0.72}},
}

var folder := "user://sounds"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	folder = args[0] if args.size() > 0 else folder
	var only := args[1] if args.size() > 1 else ""
	DirAccess.make_dir_recursive_absolute(folder)
	if only in ["", "shorts"]:
		for sound: String in SoundForge.get_names():
			var t0 := Time.get_ticks_usec()
			SoundBank.to_wav(SoundForge.make(sound)).save_to_wav(folder.path_join("short_%s.wav" % sound))
			print("%-16s made in %.1f ms" % [sound, (Time.get_ticks_usec() - t0) / 1000.0])
	if only in ["", "engines"]:
		for id: String in VehicleSpecs.SPECS:
			_vehicle(id, VehicleSpecs.get_spec(id))
		for id: String in PLANNED:
			if not VehicleSpecs.SPECS.has(id):
				_vehicle(id, PLANNED[id])
	if only in ["", "roads"]:
		_roads()
	quit()


## Renders a stream while a function sets its numbers from the time in seconds.
func _record(file: String, stream: SynthStream, seconds: float, at: Callable) -> void:
	var bytes := PackedByteArray()
	var blocks := int(seconds * RATE / BLOCK)
	bytes.resize(blocks * BLOCK * 4)
	var k := 0
	for b in blocks:
		at.call(float(b * BLOCK) / RATE)
		for f in stream.render(BLOCK, RATE):
			bytes.encode_s16(k, int(clampf(f.x, -1.0, 1.0) * 32767.0))
			bytes.encode_s16(k + 2, int(clampf(f.y, -1.0, 1.0) * 32767.0))
			k += 4
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = true
	w.data = bytes
	w.save_to_wav(folder.path_join(file + ".wav"))


func _engine(spec: Dictionary, rpm: float, throttle: float, inside: float) -> SynthStream:
	var s := SynthStream.new()
	s.setup("engine", SoundBank.engine_sound(spec))
	s.set_param(SynthStream.ENGINE_RUNNING, 1.0)
	s.set_param(SynthStream.ENGINE_GAIN, 1.0)
	s.set_param(SynthStream.ENGINE_INSIDE, inside)
	s.set_param(SynthStream.ENGINE_RPM, rpm)
	s.set_param(SynthStream.ENGINE_THROTTLE, throttle)
	return s


func _vehicle(id: String, spec: Dictionary) -> void:
	var idle := float(spec["idle_rpm"])
	var red := float(spec["redline_rpm"])
	var electric := bool(spec.get("electric", false))
	var cruise := lerpf(idle, red, 0.28)
	for inside: float in [0.0, 1.0]:
		var tag := "%s_%s" % [id, "in" if inside > 0.5 else "out"]
		_record("engine_%s_idle" % tag, _engine(spec, idle, 0.0, inside), 4.0, func(_t: float) -> void: pass)
		_record("engine_%s_cruise" % tag, _engine(spec, cruise, 0.2, inside), 4.0, func(_t: float) -> void: pass)
		var s := _engine(spec, idle, 1.0, inside)
		_record("engine_%s_sweep" % tag, s, 8.0, func(t: float) -> void:
			s.set_param(SynthStream.ENGINE_RPM, lerpf(idle, red * 0.985, t / 8.0))
			s.set_param(SynthStream.ENGINE_BOOST, clampf(t / 3.0, 0.0, 1.0) if spec.has("turbo_gain") else 0.0))
		var d := _engine(spec, idle, 0.0, inside)
		d.set_param(SynthStream.ENGINE_RUNNING, 1.0)
		d.send(SynthStream.ENGINE_START)
		var gears: Array = spec["gears"]
		var state := {"rpm": idle, "gear": 0, "shift": 0.0, "boost": 0.0, "last": 0.0}
		# Start, wait, pull away through the gears, lift off, coast, brake down a gear with a blip.
		_record("engine_%s_drive" % tag, d, 17.0, func(t: float) -> void:
			var dt: float = t - state["last"]
			state["last"] = t
			var throttle := 0.0
			var blip := 0.0
			if t > 3.0 and t < 12.0:
				throttle = 1.0
				if state["shift"] > 0.0:
					state["shift"] -= dt
					throttle = 0.0
					state["rpm"] = move_toward(state["rpm"], state["to"], red * 1.6 * dt)
				else:
					var ratio: float = float(gears[state["gear"]]) / float(gears[0])
					state["rpm"] = minf(state["rpm"] + red * (0.62 * ratio + 0.02) * dt, red * 1.001)
					if state["rpm"] > red * 0.96 and state["gear"] < gears.size() - 1 and not electric:
						state["to"] = state["rpm"] * float(gears[state["gear"] + 1]) / float(gears[state["gear"]])
						state["gear"] += 1
						state["shift"] = float(spec["shift_time"])
			elif t >= 12.0:
				state["rpm"] = maxf(state["rpm"] - red * 0.13 * dt, idle)
				if t > 14.5 and t < 14.8:
					blip = 0.7
					state["rpm"] += red * 0.9 * dt
			state["boost"] = lerpf(state["boost"], throttle * smoothstep(0.15, 0.4, state["rpm"] / red), clampf(dt * 3.0, 0.0, 1.0)) if spec.has("turbo_gain") else 0.0
			d.set_param(SynthStream.ENGINE_RPM, state["rpm"])
			d.set_param(SynthStream.ENGINE_THROTTLE, throttle)
			d.set_param(SynthStream.ENGINE_BLIP, blip)
			d.set_param(SynthStream.ENGINE_BOOST, state["boost"]))


func _roads() -> void:
	for inside: float in [0.0, 1.0]:
		var tag := "in" if inside > 0.5 else "out"
		for kind: String in ["tarmac", "gravel", "grass", "sand", "snow", "wet"]:
			var s := SynthStream.new()
			s.setup("tyres", {})
			s.set_param(SynthStream.TYRE_GAIN, 1.0)
			s.set_param(SynthStream.TYRE_INSIDE, inside)
			var on: int = {"tarmac": SynthStream.TYRE_TARMAC, "wet": SynthStream.TYRE_TARMAC, "gravel": SynthStream.TYRE_GRAVEL, "grass": SynthStream.TYRE_GRASS, "sand": SynthStream.TYRE_SAND, "snow": SynthStream.TYRE_SNOW}[kind]
			s.set_param(on, 1.0)
			s.set_param(SynthStream.TYRE_WET, 1.0 if kind == "wet" else 0.0)
			# Speeding up to 126 km/h, with a few bumps on the way.
			_record("road_%s_%s" % [kind, tag], s, 7.0, func(t: float) -> void:
				s.set_param(SynthStream.TYRE_SPEED, t * 5.0)
				if fmod(t, 1.5) < float(BLOCK) / RATE:
					s.send(SynthStream.TYRE_THUMP, 0.5, 0.0))
		var q := SynthStream.new()
		q.setup("tyres", {})
		q.set_param(SynthStream.TYRE_GAIN, 1.0)
		q.set_param(SynthStream.TYRE_INSIDE, inside)
		q.set_param(SynthStream.TYRE_TARMAC, 1.0)
		q.set_param(SynthStream.TYRE_SPEED, 18.0)
		_record("road_skid_%s" % tag, q, 6.0, func(t: float) -> void:
			var slip := 9.0 * sin(PI * clampf((t - 0.7) / 4.6, 0.0, 1.0))
			q.set_param(SynthStream.TYRE_SLIP_REAR, slip)
			q.set_param(SynthStream.TYRE_SLIP_FRONT, slip * 0.6))
		var w := SynthStream.new()
		w.setup("wind", {})
		w.set_param(SynthStream.WIND_GAIN, 1.0)
		w.set_param(SynthStream.WIND_INSIDE, inside)
		_record("wind_%s" % tag, w, 9.0, func(t: float) -> void:
			w.set_param(SynthStream.WIND_SPEED, t * 6.0)
			w.set_param(SynthStream.WIND_STORM, 0.2))
		var r := SynthStream.new()
		r.setup("rain", {})
		r.set_param(SynthStream.RAIN_GAIN, 1.0)
		r.set_param(SynthStream.RAIN_INSIDE, inside)
		r.set_param(SynthStream.RAIN_AMOUNT, 0.8)
		_record("rain_%s" % tag, r, 6.0, func(_t: float) -> void: pass)
