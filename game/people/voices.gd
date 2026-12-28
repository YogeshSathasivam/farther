class_name Voices
extends Node3D
## Short shouts of people who get a fright: "Hey!", "Oi!", "Whoa!" and "Ah!". Worked out when the game starts, on a
## worker thread: a buzzing throat and a mouth that changes its shape. Nothing is recorded.

const RATE := 22050
## Each shape of the mouth is three tones it lets through, in hertz; each word goes through a few shapes.
const WORDS: Array[Dictionary] = [
	{"long": 0.40, "breath": 0.07, "pitch": [1.0, 1.32, 0.92], "mouth": [[560.0, 1800.0, 2550.0], [500.0, 1950.0, 2600.0], [330.0, 2200.0, 2900.0]]},
	{"long": 0.36, "breath": 0.0, "pitch": [0.95, 1.25, 1.02], "mouth": [[520.0, 880.0, 2450.0], [480.0, 1100.0, 2450.0], [320.0, 2150.0, 2850.0]]},
	{"long": 0.52, "breath": 0.02, "pitch": [0.9, 1.3, 0.75], "mouth": [[330.0, 650.0, 2300.0], [640.0, 1050.0, 2450.0], [420.0, 800.0, 2400.0]]},
	{"long": 0.30, "breath": 0.03, "pitch": [1.1, 1.45, 1.1], "mouth": [[760.0, 1250.0, 2550.0], [780.0, 1300.0, 2550.0], [700.0, 1200.0, 2500.0]]},
]
const SPEAKERS := [[132.0, 1.0], [158.0, 1.04], [226.0, 1.16], [262.0, 1.2], [330.0, 1.36]] # pitch, how small the head is

var world: World
var _made: Array = [] # [speaker][word] -> AudioStreamWAV
var _players: Array[AudioStreamPlayer3D] = []
var _next := 0
var _quiet := 0.0
var _rng := RandomNumberGenerator.new()


func _init(w: World) -> void:
	world = w


func _ready() -> void:
	_rng.randomize()
	for i in 3:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 7.0
		p.max_distance = 90.0
		p.attenuation_filter_cutoff_hz = 7000.0
		if AudioServer.get_bus_index("Traffic") >= 0:
			p.bus = "Traffic"
		add_child(p)
		_players.append(p)
	for speaker: Array in SPEAKERS:
		world.jobs.add(900.0, _speak.bind(float(speaker[0]), float(speaker[1])), func(words: Array) -> void: _made.append(words))


func _process(dt: float) -> void:
	_quiet = maxf(_quiet - dt, 0.0)


## Somebody at this place calls out; grown says how, small is for a child.
func shout(at: Vector3, leapt: bool, woman: bool, child: bool) -> void:
	if _quiet > 0.0 or _made.size() < SPEAKERS.size():
		return
	_quiet = _rng.randf_range(0.25, 0.7)
	var who := 4 if child else _rng.randi() % 2 + (2 if woman else 0)
	var words: Array = _made[who]
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.global_position = at
	p.stream = words[3 if leapt and _rng.randf() < 0.4 else _rng.randi() % 3]
	p.pitch_scale = _rng.randf_range(0.94, 1.07)
	p.volume_db = 2.0 if leapt else -3.0
	p.play()


static func _speak(pitch: float, small: float) -> Array:
	var out: Array = []
	for word in WORDS:
		out.append(_word(word, pitch, small))
	return out


static func _word(word: Dictionary, pitch: float, small: float) -> AudioStreamWAV:
	var length := float(word["long"])
	var breath := float(word["breath"])
	var n := int((length + breath) * RATE)
	var tones: Array = word["pitch"]
	var mouth: Array = word["mouth"]
	var sound := PackedFloat32Array()
	sound.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(pitch * 100.0) + n
	var a1 := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
	var a2 := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
	var phase := 0.0
	var last := 0.0
	var top := 0.001
	var k := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
	var q := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
	var wide := [85.0, 110.0, 170.0, 260.0]
	var loud := [1.0, 0.75, 0.42, 0.2]
	for i in n:
		var t := float(i) / RATE
		var u := clampf((t - breath) / length, 0.0, 1.0)
		if i % 32 == 0:
			var part := minf(u * 2.0, 1.999)
			var from: Array = mouth[int(part)]
			var to: Array = mouth[int(part) + 1]
			var f := smoothstep(0.0, 1.0, fmod(part, 1.0))
			for j in 4:
				var hz := (lerpf(from[j], to[j], f) if j < 3 else 3600.0) * small
				var r := exp(-PI * float(wide[j]) * small / RATE)
				k[j] = 2.0 * r * cos(TAU * hz / RATE)
				q[j] = r * r
		var rise := lerpf(tones[0], tones[1], smoothstep(0.0, 0.35, u)) if u < 0.35 else lerpf(tones[1], tones[2], smoothstep(0.35, 1.0, u))
		phase += pitch * rise * 1.45 * (1.0 + 0.012 * sin(t * 41.0) + rng.randf_range(-0.01, 0.01)) / RATE
		phase -= floorf(phase)
		# The throat opens slowly and shuts at once, which is what gives a raised voice its edge.
		var flow := phase * phase * (3.0 - 2.0 * phase / 0.62) if phase < 0.62 else 0.0
		var source := (flow - last) * 9.0
		last = flow
		var noise := rng.randf_range(-1.0, 1.0)
		var voiced := smoothstep(breath * 0.6, breath + 0.03, t) * (1.0 - smoothstep(0.62, 1.0, u))
		source = source * voiced + noise * (0.03 * voiced + 0.12 * smoothstep(0.0, 0.02, t) * (1.0 - smoothstep(breath * 0.7, breath + 0.02, t)) * float(breath > 0.01))
		var v := 0.0
		for j in 4:
			var y := source * (1.0 - q[j]) + k[j] * a1[j] - q[j] * a2[j]
			a2[j] = a1[j]
			a1[j] = y
			v += y * float(loud[j]) * (1.0 if j % 2 == 0 else -1.0)
		sound[i] = v
		top = maxf(top, absf(v))
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(clampf(tanh(sound[i] / top * 1.5) * 1.05, -1.0, 1.0) * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = bytes
	return wav
