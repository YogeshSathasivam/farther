class_name DriveAudio
extends Node
## Everything heard on a drive. --record-sound=<file.wav> saves it, for checks. The engine, tyres, wind and rain are made live by
## the native sound streams, on the sound card's own thread: this script only tells
## them what the car is doing, so a slow frame cannot make them crackle or stop.
## Short sounds and background loops come from SoundBank.

const CAR_BUSES := ["Engine", "Tyres", "Wind", "Ambient", "Traffic"]
const BUSES := ["Engine", "Tyres", "Wind", "Ambient", "Traffic", "Music", "UI"]
const BUS_KEYS := {"Engine": "audio/engine", "Tyres": "audio/tyres", "Wind": "audio/wind", "Ambient": "audio/ambient", "Traffic": "audio/traffic", "Music": "audio/music", "UI": "audio/ui"}
## How much of each camera view is inside the car, how close it is to the engine, and how loud the engine is there.
const VIEWS := {
	"Chase": [0.0, 0.0, 1.0], "Far chase": [0.0, 0.0, 0.72], "Bonnet": [0.25, 0.9, 0.85], "Cockpit": [1.0, 0.0, 0.9],
	"Bumper": [0.0, 0.8, 0.9], "Orbit": [0.0, 0.2, 0.9],
}
const TRAFFIC_VOICES := 6
const SOUND_SPEED := 343.0

var session: DriveSession
var vehicle: Vehicle
var engine: SynthStream
var tyres: SynthStream
var wind := SynthStream.new()
var rain := SynthStream.new()

var _players: Dictionary = {} # engine, tyres, wind, rain -> AudioStreamPlayer
var _loops: Dictionary = {} # name -> AudioStreamPlayer
var _levels: Dictionary = {} # name -> loudness now
var _wanted: Dictionary = {} # loops other parts of the game asked for: name -> [loudness, pitch]
var _shots: Array[AudioStreamPlayer] = []
var _traffic: Array[Dictionary] = []
var _traffic_timer := 0.0
var _hoot: AudioStreamPlayer3D # of whoever is stuck behind the player
var _thunder_wait := -1.0
var _thunder_loud := 0.0
var _awake := 0.0 # 0 while the game is paused .. 1 driving
var _space := 0.0
var _space_now := 0.0
var _inside := 0.0
var _gear := 0
var _blip := 0.0
var _lead := 0.0 # seconds the engine note still runs ahead to the next gear's revs
var _lead_rpm := 0.0
var _was_stalled := false
var _throttle_before := 0.0
var _handbrake := false
var _doors: VehicleDoors # of the vehicle being driven, once it has a body
var _brake_air := 0.0 # pressure in the brakes, let out with a hiss when the pedal is lifted
var _grind_wait := 0.0
var _squash := [0.0, 0.0, 0.0, 0.0] # suspension compression at the last step
var _thump_wait := [0.0, 0.0, 0.0, 0.0]
var _puddle := 0.0
var _recorder: AudioEffectRecord


# --- The mixing desk -------------------------------------------------------

## Five sounds of the drive go through one group with a little room echo and gentle
## levelling; the music and menu sounds go straight out; a limiter guards the end.
static func ensure_buses() -> void:
	if AudioServer.get_bus_index("Drive") < 0:
		_add_bus("Drive", "Master")
		var drive := AudioServer.get_bus_index("Drive")
		var echo := AudioEffectReverb.new()
		echo.hipass = 0.25
		AudioServer.add_bus_effect(drive, echo)
		var muffle := AudioEffectLowPassFilter.new()
		muffle.cutoff_hz = 20000.0
		muffle.resonance = 0.5
		AudioServer.add_bus_effect(drive, muffle)
		AudioServer.set_bus_effect_enabled(drive, 1, false)
		var level := AudioEffectCompressor.new()
		level.threshold = -17.0
		level.ratio = 2.2
		level.attack_us = 12000.0
		level.release_ms = 260.0
		level.gain = 5.0
		AudioServer.add_bus_effect(drive, level)
		var guard := AudioEffectHardLimiter.new()
		guard.ceiling_db = -1.0
		guard.release = 0.12
		AudioServer.add_bus_effect(0, guard)
		set_bus_space(0.0)
	for bus_name: String in BUSES:
		if AudioServer.get_bus_index(bus_name) < 0:
			_add_bus(bus_name, "Drive" if CAR_BUSES.has(bus_name) else "Master")
			if bus_name == "Traffic": # closed windows keep the top of other cars' noise out
				var glass := AudioEffectLowPassFilter.new()
				glass.resonance = 0.5
				glass.cutoff_hz = 20000.0
				AudioServer.add_bus_effect(AudioServer.bus_count - 1, glass)
	apply_volumes()


static func _add_bus(bus_name: String, send: String) -> void:
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, bus_name)
	AudioServer.set_bus_send(i, send)


static func apply_volumes() -> void:
	var master := float(Settings.v("audio/master"))
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master, 0.0001)))
	AudioServer.set_bus_mute(0, master <= 0.001)
	for bus_name: String in BUSES:
		var i := AudioServer.get_bus_index(bus_name)
		if i >= 0:
			var v := float(Settings.v(BUS_KEYS[bus_name]))
			AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.0001)))
			AudioServer.set_bus_mute(i, v <= 0.001)


## 0 is open country, where only a hint of the surroundings comes back; 1 is a tunnel.
static func set_bus_space(space: float) -> void:
	var i := AudioServer.get_bus_index("Drive")
	if i < 0:
		return
	var echo: AudioEffectReverb = AudioServer.get_bus_effect(i, 0)
	echo.room_size = lerpf(0.30, 0.82, space)
	echo.damping = lerpf(0.85, 0.45, space)
	echo.spread = 1.0
	echo.predelay_msec = lerpf(40.0, 24.0, space)
	echo.predelay_feedback = lerpf(0.0, 0.25, space)
	echo.wet = lerpf(0.035, 0.34, space)
	echo.dry = lerpf(1.0, 0.85, space)


# --- Setting up ------------------------------------------------------------

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS # it fades things out itself when the game is paused
	ensure_buses()
	SoundBank.prepare()
	Settings.changed.connect(_on_setting)
	wind.setup("wind", {})
	rain.setup("rain", {})
	for item: Array in [["engine", "Engine"], ["tyres", "Tyres"], ["wind", "Wind"], ["rain", "Ambient"]]:
		var p := AudioStreamPlayer.new()
		p.bus = item[1]
		add_child(p)
		_players[item[0]] = p
	_players["rain"].stream = rain
	_players["rain"].play()
	for i in 8:
		var s := AudioStreamPlayer.new()
		add_child(s)
		_shots.append(s)
	for i in TRAFFIC_VOICES:
		_traffic.append({"car": null, "tyres": _voice("traffic_tyres", 6.0), "engine": _voice("traffic_petrol", 4.5), "level": 0.0, "kind": "", "leaving": false})
	_hoot = _voice("horn", 9.0)
	if Args.has("record-sound"):
		_recorder = AudioEffectRecord.new()
		AudioServer.add_bus_effect(0, _recorder)
		_recorder.set_recording_active(true)
	var world := session.world if session != null else null
	if world != null and "atmosphere" in world and world.atmosphere != null:
		world.atmosphere._thunder = func(strength: float) -> void:
			_thunder_wait = randf_range(0.4, 3.5)
			_thunder_loud = clampf(strength, 0.3, 1.0)


func _exit_tree() -> void:
	if _recorder != null and _recorder.is_recording_active():
		_recorder.set_recording_active(false)
		_recorder.get_recording().save_to_wav(Args.text("record-sound"))
		var used := cost()
		for part: String in used:
			print("sound %s: %s" % [part, used[part]])
	# The desk outlives the drive: leave it the way the menus expect it.
	var i := AudioServer.get_bus_index("Drive")
	if i >= 0:
		AudioServer.set_bus_effect_enabled(i, 1, false)
		set_bus_space(0.0)


func _on_setting(key: String) -> void:
	if key.begins_with("audio/"):
		apply_volumes()


func _voice(sound: String, size: float) -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.set_meta("sound", sound)
	p.bus = "Traffic"
	p.unit_size = size
	p.max_distance = 160.0
	p.max_db = 3.0
	p.attenuation_filter_cutoff_hz = 6500.0
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(p)
	return p


func attach(v: Vehicle) -> void:
	vehicle = v
	var sound := SoundBank.engine_sound(v.spec)
	engine = SynthStream.new()
	engine.setup("engine", sound)
	engine.set_param(SynthStream.ENGINE_RPM, float(v.spec.get("idle_rpm", 0.0)))
	engine.set_param(SynthStream.ENGINE_RUNNING, 1.0)
	engine.set_param(SynthStream.ENGINE_GAIN, 1.0)
	engine.send(SynthStream.ENGINE_START)
	tyres = SynthStream.new()
	tyres.setup("tyres", sound)
	wind = SynthStream.new()
	wind.setup("wind", sound)
	for part: Array in [["engine", engine], ["tyres", tyres], ["wind", wind]]:
		var p: AudioStreamPlayer = _players[part[0]]
		p.stream = part[1]
		p.play()
	_doors = null
	_brake_air = 0.0
	_gear = 0
	_was_stalled = false
	_lead = 0.0
	_squash.resize(v.wheel_count)
	_squash.fill(-1.0)
	_thump_wait.resize(v.wheel_count)
	_thump_wait.fill(0.0)
	v.impact.connect(_on_impact)
	v.gear_ground.connect(func() -> void:
		if _grind_wait <= 0.0:
			_grind_wait = 0.6
			play_once("grind", 0.6, randf_range(0.95, 1.05)))


# --- For the rest of the game ----------------------------------------------

## Plays a short sound once; see SoundForge for the names. loud is 0..1.
func play_once(sound: String, loud: float = 1.0, pitch: float = 1.0, bus: String = "Tyres") -> void:
	if loud <= 0.01 or _shots.is_empty():
		return
	var stream := SoundBank.find(sound)
	if stream == null:
		return
	var free := _shots[0]
	for s in _shots:
		if not s.playing:
			free = s
			break
		if s.get_playback_position() > free.get_playback_position():
			free = s
	free.stream = stream
	free.volume_db = linear_to_db(clampf(loud, 0.02, 1.5))
	free.pitch_scale = clampf(pitch, 0.3, 3.0)
	free.bus = bus
	free.play()


## Keeps a loop such as "wiper" or "horn" going at a loudness of 0..1 until it is set to 0.
func set_loop(loop: String, loud: float, pitch: float = 1.0) -> void:
	_wanted[loop] = [loud, pitch]


## How enclosed the car is: 0 open road, about 0.3 between tall buildings or under a bridge, 1 in a tunnel.
func set_space(space: float) -> void:
	_space = clampf(space, 0.0, 1.0)


## The share of one processor core each live sound uses, for checks.
func cost() -> Dictionary:
	return {"engine": engine.get_cost(), "tyres": tyres.get_cost(), "wind": wind.get_cost(), "rain": rain.get_cost()}


# --- Every frame -------------------------------------------------------------

func _loop(loop: String, loud: float, pitch: float, dt: float, speed: float = 9.0, bus: String = "Ambient") -> void:
	var now: float = lerpf(float(_levels.get(loop, 0.0)), clampf(loud, 0.0, 1.5), clampf(dt * speed, 0.0, 1.0))
	_levels[loop] = now
	var p: AudioStreamPlayer = _loops.get(loop)
	if now < 0.003:
		if p != null and p.playing:
			p.stop()
		return
	if p == null:
		var stream := SoundBank.find("wiper_loop" if loop == "wiper" else loop)
		if stream == null:
			return
		p = AudioStreamPlayer.new()
		p.stream = stream
		p.bus = bus
		add_child(p)
		_loops[loop] = p
	p.volume_db = linear_to_db(now)
	p.pitch_scale = clampf(pitch, 0.3, 3.0)
	if not p.playing:
		p.play(0.0 if loop in ["wiper", "horn", "horn_truck", "beeper"] else randf() * p.stream.get_length() * 0.9)


func _view() -> Array:
	var mode := clampi(session.rig.mode, 0, CameraRig.MODES.size() - 1)
	return VIEWS.get(CameraRig.MODES[mode], VIEWS["Chase"])


func _process(dt: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle) or engine == null:
		return
	var view := _view()
	_inside = view[0]
	_update_pause(dt)
	_space_now = move_toward(_space_now, _space, dt * 2.5)
	set_bus_space(_space_now * (1.0 - 0.5 * _inside))
	_update_engine(dt, view)
	_update_tyres()
	_update_air(dt)
	_update_cabin(dt)
	_update_traffic(dt)


## A pause takes the car away softly and leaves the countryside, dulled, behind the menu.
func _update_pause(dt: float) -> void:
	var paused := get_tree().paused
	_awake = move_toward(_awake, 0.0 if paused else 1.0, dt * (3.5 if paused else 2.5))
	var i := AudioServer.get_bus_index("Drive")
	if i < 0:
		return
	AudioServer.set_bus_effect_enabled(i, 1, _awake < 0.999)
	(AudioServer.get_bus_effect(i, 1) as AudioEffectLowPassFilter).cutoff_hz = 700.0 * pow(26.0, _awake)


func _update_engine(dt: float, view: Array) -> void:
	var spec := vehicle.spec
	var out := vehicle.out
	var stalled := out[Vehicle.O_STALLED] > 0.5
	if _was_stalled and not stalled:
		engine.send(SynthStream.ENGINE_START)
	_was_stalled = stalled
	var throttle := clampf(out[Vehicle.O_THROTTLE], 0.0, 1.0)
	var boost := clampf(out[Vehicle.O_BOOST], 0.0, 1.0)
	var gain := float(spec.get("turbo_gain", 0.0))
	var rpm := vehicle.rpm

	# A lower gear needs higher revs: the driver blips the throttle and the note jumps ahead to meet it.
	var gear := vehicle.gear
	if gear != _gear:
		if not spec.get("electric", false) and absf(vehicle.speed) > 1.0:
			play_once("shift", 0.20 + 0.25 * _inside, randf_range(0.94, 1.06) * (0.8 if vehicle.mass > 3500.0 else 1.0))
			var gears: Array = spec["gears"]
			if gear >= 1 and _gear > gear and _gear <= gears.size():
				_lead_rpm = minf(rpm * float(gears[gear - 1]) / float(gears[_gear - 1]), float(spec["redline_rpm"]) * 0.97)
				_lead = float(spec.get("shift_time", 0.25)) * 0.5 + 0.12
				_blip = 0.55
			elif gear > _gear and _gear >= 1 and _throttle_before > 0.75:
				engine.send(SynthStream.ENGINE_SHIFT_POP, 0.35 * float((spec.get("sound", {}) as Dictionary).get("crackle", 0.0)))
		_gear = gear
	if out[Vehicle.O_SHIFTING] < 0.5:
		_throttle_before = throttle
	_lead -= dt
	_blip = maxf(0.0, _blip - dt * 2.6)
	if _lead > 0.0:
		rpm = maxf(rpm, _lead_rpm)

	engine.set_param(SynthStream.ENGINE_RPM, rpm)
	engine.set_param(SynthStream.ENGINE_THROTTLE, throttle * (1.0 + boost * gain) / (1.0 + gain))
	engine.set_param(SynthStream.ENGINE_BLIP, _blip if _lead > 0.0 else 0.0)
	engine.set_param(SynthStream.ENGINE_BOOST, boost)
	engine.set_param(SynthStream.ENGINE_RUNNING, 0.0 if stalled else 1.0)
	engine.set_param(SynthStream.ENGINE_INSIDE, view[0])
	engine.set_param(SynthStream.ENGINE_FRONT, view[1])
	engine.set_param(SynthStream.ENGINE_GAIN, float(view[2]) * _awake)


func _update_tyres() -> void:
	# What the wheels are on, and how much they are sliding.
	var on := [0.0, 0.0, 0.0, 0.0, 0.0] # tarmac, gravel, grass, sand, snow
	var slip := [0.0, 0.0] # front and rear, on hard ground
	var scrape := 0.0
	var water := 0.0
	var snow := vehicle.snow_cover
	var each := 1.0 / vehicle.wheel_count
	for i in vehicle.wheel_count:
		if vehicle.contacts[i * 10] < 0.5:
			continue
		var sliding := vehicle.wheel_value(i, 5)
		water += vehicle.contacts[i * 10 + 9] * each
		match int(vehicle.wheel_surface[i]):
			0, 6, 8:
				on[0] += each * (1.0 - snow)
				on[4] += each * snow
				var end := 1 if vehicle.wheel_is_rear(i) else 0
				slip[end] = maxf(slip[end], sliding)
			1:
				on[1] += each
				scrape = maxf(scrape, sliding)
			3: # bare earth: between gravel and grass
				on[1] += each * 0.48
				on[2] += each * 0.52
				scrape = maxf(scrape, sliding)
			4:
				on[3] += each
				scrape = maxf(scrape, sliding)
			5:
				on[4] += each
				scrape = maxf(scrape, sliding)
			7:
				water += each
			_:
				on[2] += each * (1.0 - snow)
				on[4] += each * snow
				scrape = maxf(scrape, sliding)
	tyres.set_param(SynthStream.TYRE_SPEED, vehicle.linear_velocity.length())
	tyres.set_param(SynthStream.TYRE_TARMAC, on[0])
	tyres.set_param(SynthStream.TYRE_GRAVEL, on[1])
	tyres.set_param(SynthStream.TYRE_GRASS, on[2])
	tyres.set_param(SynthStream.TYRE_SAND, on[3])
	tyres.set_param(SynthStream.TYRE_SNOW, on[4])
	tyres.set_param(SynthStream.TYRE_WET, clampf(vehicle.wetness, 0.0, 1.0) * (1.0 - snow))
	tyres.set_param(SynthStream.TYRE_SLIP_FRONT, slip[0])
	tyres.set_param(SynthStream.TYRE_SLIP_REAR, slip[1])
	tyres.set_param(SynthStream.TYRE_SCRAPE, clampf(scrape / 7.0, 0.0, 1.0))
	tyres.set_param(SynthStream.TYRE_PUDDLE, clampf(water, 0.0, 1.0))
	tyres.set_param(SynthStream.TYRE_INSIDE, _inside)
	tyres.set_param(SynthStream.TYRE_GAIN, 0.65 * _awake)
	if water > _puddle + 0.2 and vehicle.linear_velocity.length() > 5.0:
		tyres.send(SynthStream.TYRE_SPLASH, clampf(water * vehicle.linear_velocity.length() / 22.0, 0.2, 1.0))
	_puddle = lerpf(_puddle, water, 0.2)


## Kerbs, joints and landings are heard from how quickly each spring is squeezed.
func _physics_process(dt: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle) or tyres == null or get_tree().paused:
		return
	var moving := vehicle.linear_velocity.length() > 0.8
	for i in vehicle.wheel_count:
		var c := vehicle.wheel_value(i, 4) if vehicle.contacts[i * 10] > 0.5 else 0.0
		var before: float = _squash[i]
		_squash[i] = c
		_thump_wait[i] = maxf(0.0, _thump_wait[i] - dt)
		if before < 0.0 or not moving or _thump_wait[i] > 0.0:
			continue
		var push := (c - before) / dt
		if push > 0.45:
			_thump_wait[i] = 0.11
			tyres.send(SynthStream.TYRE_THUMP, clampf((push - 0.35) / 2.6, 0.04, 0.9), -0.6 if i % 2 == 0 else 0.6)


func _update_air(dt: float) -> void:
	var world := session.world
	var speed := vehicle.linear_velocity.length()
	var storm := 0.0
	var wet := 0.0
	var daylight := 1.0
	var warm := true
	if "atmosphere" in world and world.atmosphere != null:
		var atmos: Node = world.atmosphere
		storm = clampf((atmos.wind as Vector3).length() / 15.0, 0.0, 1.0)
		wet = float(atmos.rain)
		daylight = float(atmos.daylight)
		warm = float(atmos.temperature) > 9.0
	var open := 1.0 - _space_now # tunnels keep the weather out
	wind.set_param(SynthStream.WIND_SPEED, speed)
	wind.set_param(SynthStream.WIND_STORM, storm * open)
	wind.set_param(SynthStream.WIND_INSIDE, _inside)
	wind.set_param(SynthStream.WIND_GAIN, _awake)
	rain.set_param(SynthStream.RAIN_AMOUNT, wet * open)
	rain.set_param(SynthStream.RAIN_INSIDE, _inside)
	rain.set_param(SynthStream.RAIN_SPEED, speed)
	rain.set_param(SynthStream.RAIN_GAIN, lerpf(0.6, 1.0, _awake))
	var calm := clampf(1.0 - speed / 20.0, 0.0, 1.0) * clampf(1.0 - wet * 3.0, 0.0, 1.0) * (1.0 - vehicle.snow_cover) * open * (1.0 - 0.7 * _inside)
	_loop("birds", calm * clampf((daylight - 0.35) * 3.0, 0.0, 1.0) * 0.30, 1.0, dt, 1.5)
	_loop("crickets", calm * clampf((0.25 - daylight) * 5.0, 0.0, 1.0) * (0.10 if warm else 0.0), 1.0, dt, 1.5)
	if _thunder_wait >= 0.0 and _awake > 0.5:
		_thunder_wait -= dt
		if _thunder_wait < 0.0:
			play_once("thunder", _thunder_loud * (0.6 if _inside > 0.5 else 0.9), randf_range(0.8, 1.05), "Ambient")


## The horn, the handbrake, and whatever loops other parts of the game asked for.
func _update_cabin(dt: float) -> void:
	var horn := 0.55 * (1.0 - 0.35 * _inside) if (Controls.horn and Controls.enabled) else 0.0
	_loop("horn_truck" if vehicle.mass > 3500.0 else "horn", horn, 1.0, dt, 40.0, "Engine")
	_grind_wait -= dt
	var sound: Dictionary = vehicle.spec.get("sound", {})
	var pulled := vehicle.in_handbrake > 0.5
	if pulled != _handbrake:
		_handbrake = pulled
		if float(sound.get("air", 0.0)) > 0.0:
			play_once("air_park" if pulled else "air_out", float(sound["air"]) * (0.75 - 0.3 * _inside), randf_range(0.96, 1.04))
		else:
			play_once("handbrake_on" if pulled else "handbrake_off", 0.18 + 0.3 * _inside)
	_heavy_sounds(sound, dt)
	for loop: String in _wanted:
		_loop(loop, float(_wanted[loop][0]) * _awake, float(_wanted[loop][1]), dt, 14.0, "Tyres")


## What lorries and buses add: air let out of the brakes, a warning going backwards, and doors worked by air.
func _heavy_sounds(sound: Dictionary, dt: float) -> void:
	if sound.has("air"):
		var brake := clampf(vehicle.in_brake, 0.0, 1.0)
		if brake < _brake_air - 0.12 and brake < 0.35:
			play_once("air_out", float(sound["air"]) * clampf(_brake_air, 0.25, 1.0) * (0.7 - 0.3 * _inside), randf_range(0.92, 1.1))
			_brake_air = brake
		_brake_air = brake if brake > _brake_air else move_toward(_brake_air, brake, dt * 0.25)
	if sound.has("beeper"):
		_loop("beeper", (0.34 - 0.2 * _inside) * _awake if vehicle.gear < 0 else 0.0, float(sound["beeper"]) / 1000.0, dt, 40.0, "Engine")
	if _doors == null:
		for c in vehicle.get_children():
			if c is VehicleVisual:
				_doors = (c as VehicleVisual).doors
				_doors.moving.connect(_on_door.bind(sound.has("air")))
				_doors.stopped.connect(func(_name: String, is_open: bool) -> void:
					if not is_open and not sound.has("air"):
						play_once("door_shut", 0.55, randf_range(0.94, 1.06)))


func _on_door(_name: String, opening: bool, by_air: bool) -> void:
	if by_air:
		play_once("door_air", 0.6, 1.0 if opening else 0.95)
	elif opening:
		play_once("door_open", 0.5, randf_range(0.95, 1.05))


func _on_impact(strength: float) -> void:
	if strength > 4.5:
		play_once("crunch", clampf(strength / 12.0, 0.4, 1.1), randf_range(0.88, 1.08))
	else:
		play_once("thud", clampf(strength / 5.0, 0.12, 0.9), randf_range(0.9, 1.2))


# --- Other traffic -----------------------------------------------------------

## The nearest moving vehicles each get a voice: tyres that hiss and roar with speed, and an engine under them.
func _update_traffic(dt: float) -> void:
	var world := session.world
	if not ("traffic" in world) or world.traffic == null:
		return
	_traffic_timer -= dt
	if _traffic_timer <= 0.0:
		_traffic_timer = 0.3
		_choose_traffic(world)
	var cam := get_viewport().get_camera_3d()
	(AudioServer.get_bus_effect(AudioServer.get_bus_index("Traffic"), 0) as AudioEffectLowPassFilter).cutoff_hz = lerpf(20000.0, 900.0, _inside)
	var ear: Vector3 = cam.global_position if cam != null else vehicle.global_position
	if world.traffic.hoot_left > 0.0 and is_instance_valid(world.traffic.hooter):
		_place(_hoot, world.traffic.hooter, 1.1 * (1.0 - 0.5 * _inside) * _awake, 1.0 if float(world.traffic.hooter.spec["mass"]) < 3500.0 else 0.72)
	elif _hoot.playing:
		_hoot.stop()
	for t in _traffic:
		var c: TrafficCar = t["car"] if is_instance_valid(t["car"]) else null
		var want := _awake if c != null and not t["leaving"] else 0.0
		t["level"] = move_toward(t["level"], want, dt * 4.0)
		if c == null or t["level"] <= 0.0:
			(t["tyres"] as AudioStreamPlayer3D).stop()
			(t["engine"] as AudioStreamPlayer3D).stop()
			t["level"] = 0.0
			if c == null or t["leaving"]:
				t["car"] = null
			continue
		var heavy: bool = float(c.spec["mass"]) > 3500.0
		var speed := absf(c.speed)
		var away := c.global_position - ear
		var closing := (-c.global_basis.z * c.speed - vehicle.linear_velocity).dot(away.normalized())
		var doppler := clampf(SOUND_SPEED / (SOUND_SPEED + closing), 0.8, 1.25)
		var muffle := 1.0 - 0.55 * _inside
		var roar := pow(clampf(speed / 24.0, 0.0, 1.4), 1.2) * (1.0 + 0.4 * vehicle.wetness) * (1.0 - 0.6 * vehicle.snow_cover) * (1.35 if heavy else 1.0)
		_place(t["tyres"], c, roar * 0.8 * muffle * t["level"], (0.72 + speed / 75.0 + 0.2 * vehicle.wetness) * (0.88 if heavy else 1.0) * doppler)
		if t["kind"] != "":
			# Revs rise and fall as it works through its gears.
			var gear_top := 7.0
			while gear_top < speed and gear_top < 40.0:
				gear_top *= 1.55
			var revs := lerpf(0.42, 1.0, clampf(speed / gear_top, 0.0, 1.0))
			var effort := clampf(0.35 + maxf(c.accel, 0.0) * 0.3, 0.0, 1.0)
			t["revs"] = lerpf(float(t.get("revs", revs)), revs, clampf(dt * 4.0, 0.0, 1.0))
			_place(t["engine"], c, effort * (1.0 if heavy else 0.6) * muffle * t["level"], 1.35 * float(t["revs"]) * doppler)


func _place(p: AudioStreamPlayer3D, c: TrafficCar, loud: float, pitch: float) -> void:
	p.global_position = c.global_position + Vector3.UP * 0.6
	p.pitch_scale = clampf(pitch, 0.3, 2.5)
	p.volume_db = linear_to_db(clampf(loud, 0.001, 1.6))
	if not p.playing:
		var stream := SoundBank.find(p.get_meta("sound"))
		if stream != null:
			p.stream = stream
			p.play(randf() * stream.get_length() * 0.9)


## Keeps voices on the cars they already follow where possible, so nothing jumps.
func _choose_traffic(world: Node) -> void:
	var here := vehicle.global_position
	var near: Array = []
	for c: TrafficCar in world.traffic.cars:
		if absf(c.speed) > 0.8 and c.global_position.distance_squared_to(here) < 22500.0:
			near.append(c)
	near.sort_custom(func(a: TrafficCar, b: TrafficCar) -> bool: return a.global_position.distance_squared_to(here) < b.global_position.distance_squared_to(here))
	var wanted := near.slice(0, _traffic.size())
	for t in _traffic:
		t["leaving"] = not is_instance_valid(t["car"]) or not wanted.has(t["car"])
		if not t["leaving"]:
			wanted.erase(t["car"])
	for t in _traffic:
		if not wanted.is_empty() and not is_instance_valid(t["car"]):
			var c: TrafficCar = wanted.pop_front()
			var spec := VehicleSpecs.get_spec(c.spec_id)
			var diesel := String((spec.get("sound", {}) as Dictionary).get("fuel", "")) == "diesel"
			t["car"] = c
			t["leaving"] = false
			t["kind"] = "" if spec.get("electric", false) else ("diesel" if diesel else "petrol")
			t.erase("revs")
			(t["engine"] as AudioStreamPlayer3D).stop()
			(t["engine"] as AudioStreamPlayer3D).set_meta("sound", "traffic_diesel" if diesel else "traffic_petrol")
