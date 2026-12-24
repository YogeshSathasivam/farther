class_name SoundBank
extends RefCounted
## Every sound except the engine and the player's own music is made here from
## noise and tones when the game starts, on a worker thread. Nothing is recorded,
## so there are no sound files to license or download.

const RATE := 22050

static var sounds: Dictionary = {}
static var ready := false
static var _task := -1
static var _built: Dictionary = {}


## Starts making the sounds, if that has not been done yet.
static func prepare() -> void:
	if ready or _task >= 0:
		return
	_task = WorkerThreadPool.add_task(_build)


## True once the sounds can be used. Call now and then from the main thread.
static func poll() -> bool:
	if ready:
		return true
	if _task >= 0 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		sounds = _built
		ready = true
	return ready


static func _build() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261224
	var out := {}
	out["roll"] = _wav(_roll(rng), true)
	out["gravel"] = _wav(_gravel(rng), true)
	out["skid"] = _wav(_skid(rng), true)
	out["wind"] = _wav(_wind(rng), true)
	out["rain"] = _wav(_rain(rng), true)
	out["pass"] = _wav(_pass_by(rng), true)
	out["horn"] = _wav(_horn(), true)
	out["birds"] = _wav(_birds(rng), true)
	out["crickets"] = _wav(_crickets(rng), true)
	out["thud"] = _wav(_thud(rng, 0.45, 0.05, 12.0), false)
	out["crunch"] = _wav(_thud(rng, 0.7, 0.3, 7.0), false)
	out["thunder"] = _wav(_thunder(rng), false)
	out["chime"] = _wav(_chime(), false)
	_built = out


static func _wav(samples: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var n := samples.size()
	var peak := 0.0001
	for i in n:
		peak = maxf(peak, absf(samples[i]))
	var k := 30000.0 / peak
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in n:
		bytes.encode_s16(i * 2, int(samples[i] * k))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = n
	return w


## Blends the extra tail of a noise recording into its start so it repeats without a click.
static func _seamless(s: PackedFloat32Array, fade: int) -> PackedFloat32Array:
	var n := s.size() - fade
	var out := s.slice(0, n)
	for i in fade:
		var t := float(i) / fade
		out[i] = s[i] * sqrt(t) + s[n + i] * sqrt(1.0 - t)
	return out


static func _buffer(seconds: float, fade: int = 0) -> PackedFloat32Array:
	var s := PackedFloat32Array()
	s.resize(int(seconds * RATE) + fade)
	return s


## Tyres on tarmac: a broad low roar.
static func _roll(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var fade := 2205
	var s := _buffer(2.5, fade)
	var a := 0.0
	var b := 0.0
	for i in s.size():
		var x := rng.randf() * 2.0 - 1.0
		a += (x - a) * 0.11
		b += (x - b) * 0.02
		s[i] = a * 0.55 + b * 1.5
	return _seamless(s, fade)


## Loose stones under the wheels: a hiss with stones pinging off now and then.
static func _gravel(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var fade := 2205
	var s := _buffer(2.5, fade)
	var low := 0.0
	var smooth := 0.0
	var burst := 0.0
	for i in s.size():
		var x := rng.randf() * 2.0 - 1.0
		low += (x - low) * 0.05
		burst *= 0.9975
		if rng.randf() < 0.0035:
			burst = rng.randf_range(0.4, 1.0)
		smooth += ((x - low) * (0.32 + burst) - smooth) * 0.4
		s[i] = smooth
	return _seamless(s, fade)


## A sliding tyre: a wavering howl.
static func _skid(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(2.0 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var phase := 0.0
	var rough := 0.0
	var band := 0.0
	var low := 0.0
	for i in n:
		var t := float(i) / n
		# Wobbles that come back to where they began, so the loop is clean.
		var f := 760.0 * (1.0 + 0.05 * sin(TAU * t * 3.0) + 0.025 * sin(TAU * t * 11.0))
		phase += f / RATE
		var x := rng.randf() * 2.0 - 1.0
		rough += (x - rough) * 0.02
		low += (x - low) * 0.2
		band += ((x - low) - band) * 0.3
		var tone := sin(TAU * phase) * 0.6 + sin(TAU * phase * 2.0) * 0.28 + sin(TAU * phase * 3.0) * 0.14
		s[i] = tone * (0.75 + rough * 4.0) + band * 0.35
	# The noise part is free-running, so ease the last moments into the first.
	var fade := 441
	for i in fade:
		var k := float(i) / fade
		s[n - fade + i] = s[n - fade + i] * (1.0 - k) + s[0] * k
	return s


## Air past the car.
static func _wind(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var fade := 4410
	var s := _buffer(4.0, fade)
	var a := 0.0
	var b := 0.0
	var n := s.size()
	for i in n:
		var x := rng.randf() * 2.0 - 1.0
		a += (x - a) * 0.035
		b += (a - b) * 0.2
		var t := float(i) / (n - fade)
		s[i] = b * (0.8 + 0.2 * sin(TAU * t * 2.0) + 0.1 * sin(TAU * t * 5.0))
	return _seamless(s, fade)


## Rain: a steady hiss with drops landing close by.
static func _rain(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var fade := 2205
	var s := _buffer(3.0, fade)
	var low := 0.0
	var drop := 0.0
	var soft := 0.0
	for i in s.size():
		var x := rng.randf() * 2.0 - 1.0
		low += (x - low) * 0.25
		drop *= 0.985
		if rng.randf() < 0.004:
			drop = rng.randf_range(0.3, 1.0)
		soft += (x * drop - soft) * 0.5
		s[i] = (x - low) * 0.45 + soft * 0.8
	return _seamless(s, fade)


## Another vehicle going by: engine hum and tyre roar together.
static func _pass_by(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var fade := 2205
	var n := int(2.0 * RATE)
	var s := PackedFloat32Array()
	s.resize(n + fade)
	var a := 0.0
	var b := 0.0
	var tone := 0.0
	for i in n + fade:
		var t := float(i) / RATE
		var x := rng.randf() * 2.0 - 1.0
		a += (x - a) * 0.09
		b += (x - b) * 0.02
		var h := 0.0
		for k in range(1, 7):
			h += sin(TAU * 55.0 * k * t + k * 0.7) / k
		tone += (h - tone) * 0.25
		s[i] = tone * 0.5 + a * 0.5 + b * 1.2
	return _seamless(s, fade)


static func _horn() -> PackedFloat32Array:
	var n := RATE
	var s := PackedFloat32Array()
	s.resize(n)
	var y := 0.0
	for i in n:
		var t := float(i) / RATE
		var v := 0.0
		for f: float in [415.0, 520.0]:
			v += sin(TAU * f * t) + sin(TAU * f * 3.0 * t) * 0.4 + sin(TAU * f * 5.0 * t) * 0.22 + sin(TAU * f * 2.0 * t) * 0.3
		y += (v - y) * 0.6
		s[i] = y
	return s


static func _birds(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(9.0 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var at := 0.3
	while at < 8.4:
		var notes := rng.randi_range(2, 6)
		var base := rng.randf_range(2400.0, 4600.0)
		var loud := rng.randf_range(0.25, 1.0)
		for k in notes:
			var length := rng.randf_range(0.05, 0.16)
			var f0 := base * rng.randf_range(0.85, 1.2)
			var f1 := f0 * rng.randf_range(0.75, 1.35)
			var start := int(at * RATE)
			var count := int(length * RATE)
			var phase := 0.0
			for i in count:
				if start + i >= n:
					break
				var u := float(i) / count
				phase += lerpf(f0, f1, u) / RATE
				s[start + i] += sin(TAU * phase) * sin(PI * u) * sin(PI * u) * loud
			at += length + rng.randf_range(0.02, 0.09)
		at += rng.randf_range(0.4, 1.6)
	return s


static func _crickets(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(3.0 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	for voice in 3:
		var f := rng.randf_range(3900.0, 4700.0)
		var rate := rng.randf_range(24.0, 34.0)
		var offset := rng.randf() * 3.0
		var loud := rng.randf_range(0.4, 1.0)
		for i in n:
			var t := float(i) / RATE
			var chirp := fmod(t + offset, 1.0) < 0.55
			if chirp:
				var pulse := maxf(0.0, sin(TAU * rate * t))
				s[i] += sin(TAU * f * t) * pulse * pulse * loud
	return s


## A knock: a low thump with some rattle. bright and decay shape it from a soft bump to a crash.
static func _thud(rng: RandomNumberGenerator, seconds: float, bright: float, decay: float) -> PackedFloat32Array:
	var n := int(seconds * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var y := 0.0
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf() * 2.0 - 1.0
		y += (x - y) * bright
		s[i] = y * exp(-t * decay) * 1.4 + sin(TAU * 62.0 * t) * exp(-t * decay * 1.3) * 0.8
	return s


static func _thunder(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(5.5 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	var a := 0.0
	var b := 0.0
	var roll := 1.0
	for i in n:
		var t := float(i) / RATE
		var x := rng.randf() * 2.0 - 1.0
		a += (x - a) * 0.02
		b += (a - b) * 0.08
		if rng.randf() < 0.00012:
			roll = rng.randf_range(0.6, 1.4)
		roll = lerpf(roll, 0.5, 0.00004)
		var env := minf(t * 30.0, 1.0) * exp(-t * 0.75) * roll
		s[i] = b * env + a * exp(-t * 9.0) * 2.0
	return s


## A soft two-note chime for messages and finished tasks.
static func _chime() -> PackedFloat32Array:
	var n := int(0.9 * RATE)
	var s := PackedFloat32Array()
	s.resize(n)
	for i in n:
		var t := float(i) / RATE
		s[i] = sin(TAU * 880.0 * t) * exp(-t * 6.0)
		if t > 0.14:
			s[i] += sin(TAU * 1318.5 * (t - 0.14)) * exp(-(t - 0.14) * 5.0) * 0.8
	return s
