class_name DriveAudio
extends Node
## Everything heard on a drive: the engine (generated from revs and load),
## tyres, wind, rain, the surface under the wheels, knocks, the horn, passing
## traffic and the countryside.

const ENGINE_RATE := 32000.0
const BUSES := ["Engine", "Tyres", "Wind", "Ambient", "Traffic", "Music"]
const BUS_KEYS := {"Engine": "audio/engine", "Tyres": "audio/tyres", "Wind": "audio/wind", "Ambient": "audio/ambient", "Traffic": "audio/traffic", "Music": "audio/music"}

var session: DriveSession
var vehicle: Vehicle
var synth: EngineSynth
var _engine: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _loops: Dictionary = {} # name -> AudioStreamPlayer
var _levels: Dictionary = {} # name -> current loudness 0..1
var _shots: Array[AudioStreamPlayer] = []
var _traffic: Array[AudioStreamPlayer3D] = []
var _traffic_cars: Array = []
var _traffic_timer := 0.0
var _built := false
var _thunder_wait := -1.0
var _thunder_loud := 0.0
var _load := 0.0


static func ensure_buses() -> void:
	for bus_name: String in BUSES:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus_name)
			AudioServer.set_bus_send(i, "Master")
	apply_volumes()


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


func _ready() -> void:
	ensure_buses()
	SoundBank.prepare()
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("audio/"):
			apply_volumes())
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = ENGINE_RATE
	gen.buffer_length = 0.1
	_engine = AudioStreamPlayer.new()
	_engine.stream = gen
	_engine.bus = "Engine"
	add_child(_engine)


func attach(v: Vehicle) -> void:
	vehicle = v
	synth = EngineSynth.new()
	var sound: Dictionary = v.spec.get("sound", {})
	synth.setup(int(sound.get("cylinders", 4)), float(sound.get("roughness", 0.3)), bool(v.spec.get("electric", false)), float(sound.get("pitch", 1.0)))
	_engine.play()
	_playback = _engine.get_stream_playback()
	v.impact.connect(_on_impact)


func _build() -> void:
	_built = true
	for item: Array in [["roll", "Tyres"], ["gravel", "Tyres"], ["skid", "Tyres"], ["spray", "Tyres"], ["wind", "Wind"], ["rain", "Ambient"], ["birds", "Ambient"], ["crickets", "Ambient"], ["horn", "Engine"]]:
		var p := AudioStreamPlayer.new()
		p.stream = SoundBank.sounds["rain" if item[0] == "spray" else item[0]]
		p.bus = item[1]
		p.volume_db = -80.0
		add_child(p)
		_loops[item[0]] = p
		_levels[item[0]] = 0.0
	for i in 4:
		var s := AudioStreamPlayer.new()
		s.bus = "Tyres"
		add_child(s)
		_shots.append(s)
	for i in 6:
		var t := AudioStreamPlayer3D.new()
		t.stream = SoundBank.sounds["pass"]
		t.bus = "Traffic"
		t.unit_size = 7.0
		t.max_distance = 140.0
		t.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		t.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(t)
		_traffic.append(t)
		_traffic_cars.append(null)
	var world := session.world
	if "atmosphere" in world and world.atmosphere != null:
		world.atmosphere._thunder = func(strength: float) -> void:
			_thunder_wait = randf_range(0.4, 3.5)
			_thunder_loud = clampf(strength, 0.3, 1.0)


## Plays a short sound once. loud is 0..1.
func play_once(sound: String, loud: float = 1.0, pitch: float = 1.0, bus: String = "Tyres") -> void:
	if not _built or loud <= 0.01:
		return
	for s in _shots:
		if not s.playing:
			s.stream = SoundBank.sounds[sound]
			s.volume_db = linear_to_db(clampf(loud, 0.02, 1.5))
			s.pitch_scale = pitch
			s.bus = bus
			s.play()
			return


func _on_impact(strength: float) -> void:
	if strength > 4.5:
		play_once("crunch", clampf(strength / 12.0, 0.4, 1.3), randf_range(0.85, 1.1))
	else:
		play_once("thud", clampf(strength / 5.0, 0.15, 1.0), randf_range(0.9, 1.25))


func _loop(loop: String, loud: float, pitch: float, dt: float) -> void:
	var p: AudioStreamPlayer = _loops[loop]
	var now: float = lerpf(float(_levels[loop]), clampf(loud, 0.0, 1.5), clampf(dt * 9.0, 0.0, 1.0))
	_levels[loop] = now
	if now < 0.004:
		if p.playing:
			p.stop()
		return
	if not p.playing:
		p.play(randf() * 1.5)
	p.volume_db = linear_to_db(now)
	p.pitch_scale = clampf(pitch, 0.3, 3.0)


func _process(dt: float) -> void:
	if vehicle == null or not is_instance_valid(vehicle):
		return
	# Engine: fill whatever the sound card has room for.
	if _playback != null:
		var frames := _playback.get_frames_available()
		if frames > 0:
			var throttle := clampf(vehicle.out[Vehicle.O_THROTTLE], 0.0, 1.0)
			_load = lerpf(_load, maxf(throttle, 0.06), clampf(dt * 10.0, 0.0, 1.0))
			_playback.push_buffer(synth.render(frames, ENGINE_RATE, maxf(vehicle.rpm, 0.0), _load, clampf(vehicle.out[Vehicle.O_BOOST], 0.0, 1.0)))
		var inside := session.rig.mode == 3
		_engine.volume_db = lerpf(-9.0, -2.5, _load) - (2.0 if inside else 0.0)
	if not _built:
		if SoundBank.poll():
			_build()
		return
	var world := session.world
	var speed := vehicle.linear_velocity.length()
	var inside := session.rig.mode == 3 or session.rig.mode == 2
	var wet := float(vehicle.wetness)
	var snow := float(vehicle.snow_cover)

	# What the wheels are on, and how much they are sliding.
	var grounded := 0
	var loose := 0.0
	var slide := 0.0
	for i in 4:
		if vehicle.contacts[i * 10] > 0.5:
			grounded += 1
			var surf: int = vehicle.wheel_surface[i]
			var slip := vehicle.wheel_value(i, 5)
			if surf == 0 or surf == 6:
				slide = maxf(slide, slip)
			elif surf == 1 or surf == 3:
				loose += 1.0 + clampf(slip / 6.0, 0.0, 1.0)
			else:
				loose += 0.5 + clampf(slip / 8.0, 0.0, 0.6)
	var on_ground := grounded / 4.0
	var loose_share := clampf(loose / 4.0, 0.0, 1.3)
	var quiet := 1.0 - 0.55 * snow
	_loop("roll", pow(clampf(speed / 38.0, 0.0, 1.0), 0.8) * on_ground * (1.0 - 0.6 * minf(loose_share, 1.0)) * quiet * 0.8, 0.55 + speed / 48.0, dt)
	_loop("gravel", clampf(speed / 16.0, 0.0, 1.0) * loose_share * quiet * 0.9, 0.7 + speed / 40.0, dt)
	_loop("skid", clampf((slide - 2.2) / 6.5, 0.0, 1.0) * (1.0 - 0.75 * wet) * (1.0 - snow) * 0.75, 0.82 + clampf(slide * 0.018, 0.0, 0.4), dt)
	_loop("spray", clampf(speed / 30.0, 0.0, 1.0) * wet * (1.0 - snow) * on_ground * 0.6, 1.35, dt)

	# Air.
	var storm := 0.0
	var rain := 0.0
	var daylight := 1.0
	var warm := true
	if "atmosphere" in world and world.atmosphere != null:
		var atmos: Node = world.atmosphere
		storm = clampf((atmos.wind as Vector3).length() / 14.0, 0.0, 1.0)
		rain = float(atmos.rain)
		daylight = float(atmos.daylight)
		warm = float(atmos.temperature) > 9.0
	var rush := pow(clampf((speed - 7.0) / 48.0, 0.0, 1.0), 1.3)
	_loop("wind", (rush * (0.6 if inside else 1.0) + storm * 0.25) * 0.9, 0.65 + speed / 85.0 + storm * 0.15, dt)
	_loop("rain", rain * (1.0 if inside else 0.8), 1.0 if not inside else 0.8, dt)
	var calm := clampf(1.0 - speed / 22.0, 0.0, 1.0) * clampf(1.0 - rain * 3.0, 0.0, 1.0) * (1.0 - snow)
	_loop("birds", calm * clampf((daylight - 0.35) * 3.0, 0.0, 1.0) * 0.35, 1.0, dt)
	_loop("crickets", calm * clampf((0.25 - daylight) * 5.0, 0.0, 1.0) * (0.22 if warm else 0.0), 1.0, dt)
	_loop("horn", 0.9 if (Controls.horn and Controls.enabled) else 0.0, 1.0, dt * 4.0)

	if _thunder_wait >= 0.0:
		_thunder_wait -= dt
		if _thunder_wait < 0.0:
			play_once("thunder", _thunder_loud, randf_range(0.8, 1.1), "Ambient")

	_update_traffic(dt, world)


## The six nearest moving vehicles each get a voice.
func _update_traffic(dt: float, world: Node) -> void:
	if not ("traffic" in world) or world.traffic == null:
		return
	_traffic_timer -= dt
	if _traffic_timer <= 0.0:
		_traffic_timer = 0.3
		var here := vehicle.global_position
		var near: Array = []
		for c: TrafficCar in world.traffic.cars:
			if c.speed > 1.0 and c.global_position.distance_squared_to(here) < 19600.0:
				near.append(c)
		near.sort_custom(func(a: TrafficCar, b: TrafficCar) -> bool: return a.global_position.distance_squared_to(here) < b.global_position.distance_squared_to(here))
		# Keep voices on the cars they already follow where possible, so nothing jumps.
		var wanted := near.slice(0, _traffic.size())
		for i in _traffic.size():
			if _traffic_cars[i] != null and not wanted.has(_traffic_cars[i]):
				_traffic_cars[i] = null
		for c: TrafficCar in wanted:
			if not _traffic_cars.has(c):
				var free := _traffic_cars.find(null)
				if free >= 0:
					_traffic_cars[free] = c
	for i in _traffic.size():
		var p := _traffic[i]
		var c: TrafficCar = _traffic_cars[i] if is_instance_valid(_traffic_cars[i]) else null
		if c == null or c.speed < 0.5:
			if p.playing:
				p.stop()
			_traffic_cars[i] = null if c == null else _traffic_cars[i]
			continue
		p.global_position = c.global_position + Vector3.UP * 0.6
		p.pitch_scale = clampf(0.62 + c.speed / 30.0, 0.5, 1.9) * (0.85 if c.spec_id == "truck" else 1.0)
		p.volume_db = linear_to_db(clampf(0.25 + c.speed / 26.0, 0.1, 1.2) * (1.4 if c.spec_id == "truck" else 1.0))
		if not p.playing:
			p.play(randf() * 1.5)
