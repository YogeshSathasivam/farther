class_name GraphicsControl
extends Node
## Picture options that belong to the window: how the 3D picture is scaled up,
## how edges are smoothed, lowering the sharpness for a while when the frame rate
## drops, and choosing a quality level on the first drive.

const LEVELS := ["low", "medium", "high", "ultra", "cinematic"]

var scale_now := 1.0 # the share of full sharpness in use at the moment
var method_name := "Plain"
var active := false # true while a drive is running and not paused
var message: Callable # called with text to show the player

var _since_change := 0.0
var _slow := 0.0
var _spare := 0.0
var _settle := 0.0
var _frame_ms := 16.0
var _cost_ms := 10.0
var _trial_time := 0.0
var _trial_cost := 0.0
var _trial_n := 0
var _cost_before := 0.0 # what a frame cost before the last lowering, to see whether it helped
var _pace_share := 0 # show a new frame every this many beats of the screen
var _pace_late := 0.0
var _pace_early := 0.0
var _pace_wait := 10.0
var _scale_before := 1.0
var _hold := 0.0 # seconds during which sharpness is left alone because lowering it did not help


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	Settings.changed.connect(func(key: String) -> void:
		if key.begins_with("graphics/"):
			apply())
	get_viewport().size_changed.connect(apply)
	apply()


static func level() -> int:
	return maxi(LEVELS.find(String(Settings.v("graphics/preset"))), 0)


## Lines of picture drawn at each quality level when sharpness is automatic; bigger screens are scaled up to.
const AUTO_HEIGHT := [800.0, 900.0, 960.0, 1080.0, 100000.0]


func base_scale() -> float:
	if Args.has("scale3d"):
		return Args.number("scale3d", 1.0)
	if Settings.v("graphics/auto_scale"):
		return clampf(snappedf(float(AUTO_HEIGHT[level()]) / maxf(screen_lines(), 1.0), 0.01), 0.34, 1.0)
	return clampf(float(Settings.v("graphics/render_scale")), 0.34, 1.0)


## Real lines of the window. (The visible rectangle is in interface units, which
## stay near 900 however fine the screen is, so it must not be used here.)
func screen_lines() -> float:
	return float(get_window().size.y)


## Sets the scaling method and edge smoothing for the chosen options.
func apply() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var vp := get_viewport()
	var base := base_scale()
	var adapt: bool = Settings.v("graphics/auto_adapt") and not Args.has("bench")
	if not adapt or scale_now > base:
		scale_now = base
	var want := String(Settings.v("graphics/upscaler"))
	var metal := RenderingServer.get_current_rendering_driver_name() == "metal"
	var scaling := scale_now < 0.999 or (adapt and want != "off")
	if want == "auto":
		want = ("metalfx" if metal else "fsr1") if scaling else "off"
	if want.begins_with("metalfx") and not metal:
		want = "fsr2" if want == "metalfx_temporal" else "fsr1"
	var mode := Viewport.SCALING_3D_MODE_BILINEAR
	method_name = "Plain"
	match want:
		"fsr1":
			mode = Viewport.SCALING_3D_MODE_FSR
			method_name = "FSR 1"
		"fsr2":
			mode = Viewport.SCALING_3D_MODE_FSR2
			method_name = "FSR 2"
		"metalfx":
			mode = Viewport.SCALING_3D_MODE_METALFX_SPATIAL
			method_name = "MetalFX"
		"metalfx_temporal":
			mode = Viewport.SCALING_3D_MODE_METALFX_TEMPORAL
			method_name = "MetalFX temporal"
	vp.scaling_3d_mode = mode
	vp.scaling_3d_scale = scale_now
	# The temporal methods smooth edges themselves; otherwise smooth them over time, or cheaply on Low.
	var temporal := mode == Viewport.SCALING_3D_MODE_FSR2 or mode == Viewport.SCALING_3D_MODE_METALFX_TEMPORAL
	var lv := level()
	var smooth := String(Settings.v("graphics/smoothing"))
	if smooth == "auto":
		smooth = "fast" if lv <= 1 else "best"
	if Args.has("no-aa"):
		smooth = "off"
	vp.use_taa = smooth == "best" and not temporal
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if smooth == "fast" and not temporal else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_debanding = true
	vp.fsr_sharpness = 0.35
	vp.texture_mipmap_bias = -0.4 if scale_now < 0.85 else 0.0


## The frame rate the game tries to hold.
func target_fps() -> float:
	var limit := int(Settings.v("graphics/max_fps"))
	return float(mini(limit, 60)) if limit > 0 else 60.0


## Frames only look smooth when each stays on screen equally long. On a 120 Hz
## screen a game managing 80 shows some frames for one beat and some for two,
## which looks like stutter. So hold an even share of the screen's rate, 60 a
## second to begin with. Go below that only when less sharpness cannot help, and
## try 60 again now and then: while frames are held back the graphics chip slows
## its clock, so its measured cost says little about what it could do.
func _pace(dt: float) -> void:
	if not Settings.v("graphics/vsync") or int(Settings.v("graphics/max_fps")) > 0 or Args.has("bench") or Args.has("shots"):
		return
	var hz := DisplayServer.screen_get_refresh_rate(get_window().current_screen)
	if hz < 75.0:
		_set_share(1, hz)
		return
	var sixty := maxi(1, int(hz / 58.0))
	if _pace_share == 0:
		_set_share(sixty, hz)
	var room := 1000.0 / hz * _pace_share
	var sharpness_can_help: bool = Settings.v("graphics/auto_adapt") and _hold <= 0.0 and scale_now > maxf(0.34, base_scale() * 0.65) + 0.011
	if _frame_ms > room * 1.12 and (_pace_share < sixty or not sharpness_can_help) and hz / (_pace_share + 1) > 38.0:
		_pace_late += dt
	else:
		_pace_late = maxf(0.0, _pace_late - dt)
	var faster := 1000.0 / hz * (_pace_share - 1)
	if _pace_share > 1 and _cost_ms < faster * (0.75 if _pace_share <= sixty else 1.05):
		_pace_early += dt
	else:
		_pace_early = maxf(0.0, _pace_early - dt)
	if _pace_late > 3.0:
		_pace_wait = minf(_pace_wait * 2.0, 160.0) # that was too fast, so wait longer before the next try
		_set_share(_pace_share + 1, hz)
	elif _pace_early > _pace_wait:
		_set_share(_pace_share - 1, hz)


func _set_share(share: int, hz: float) -> void:
	if share == _pace_share:
		return
	_pace_share = share
	_pace_late = 0.0
	_pace_early = 0.0
	Engine.max_fps = int(round(hz / share)) if share > 1 else 0
	if Args.has("verbose"):
		print("graphics: showing every %d of the screen's %.0f beats, cost %.1f ms" % [share, hz, _cost_ms])


func drive_started() -> void:
	_settle = 6.0
	_pace_wait = 10.0
	_slow = 0.0
	_spare = 0.0
	_trial_time = 0.0
	_trial_cost = 0.0
	_trial_n = 0


func _process(dt: float) -> void:
	if not active or get_tree().paused:
		return
	var vp := get_viewport().get_viewport_rid()
	var cost := RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.viewport_get_measured_render_time_gpu(vp) + RenderingServer.get_frame_setup_time_cpu() + (3.2 if level() >= 2 else 2.0) # the rest: scripts, physics, and the small view cars mirror
	_frame_ms = lerpf(_frame_ms, dt * 1000.0, 0.05)
	_cost_ms = lerpf(_cost_ms, cost, 0.05)
	if _settle > 0.0:
		_settle -= dt
		return
	_pace(dt)
	if (not Settings.v("graphics/chosen") and not Args.has("bench") and not Settings.sandbox) or (Args.has("pick") and _trial_n < 100000):
		_choose_level(dt, cost)
		return
	if not Settings.v("graphics/auto_adapt") or Args.has("bench"):
		return
	_since_change += dt
	_hold = maxf(0.0, _hold - dt)
	# Lowering only helps when the picture is what is slow. If the last step made no difference, undo it and wait.
	if _cost_before > 0.0 and _since_change > 2.5:
		if _cost_ms > _cost_before * 0.95 and _frame_ms > 1000.0 / target_fps() * 1.08:
			_hold = 60.0
			_cost_before = 0.0
			_set_scale(_scale_before)
			return
		_cost_before = 0.0
	var budget := 1000.0 / target_fps()
	var base := base_scale()
	var lowest := maxf(0.34, base * 0.65)
	# Too slow for a while: draw fewer pixels.
	if _frame_ms > budget * 1.1 and _cost_ms > budget * 0.92:
		_slow += dt
	else:
		_slow = maxf(0.0, _slow - dt * 0.5)
	# Plenty to spare for a good while: bring the sharpness back.
	var next := minf(scale_now * 1.18, base)
	var grown := _cost_ms * pow(next / scale_now, 2.0)
	if scale_now < base - 0.001 and grown < budget * 0.8:
		_spare += dt
	else:
		_spare = 0.0
	if _slow > 1.5 and _since_change > 2.0 and scale_now > lowest + 0.011 and _hold <= 0.0 and _cost_before <= 0.0:
		var was := _cost_ms
		var was_scale := scale_now
		# Changing sharpness costs a small pause, so go straight to what should fit rather than creeping there.
		_set_scale(clampf(scale_now * sqrt(clampf(budget * 0.85 / maxf(_cost_ms, 1.0), 0.45, 0.9)), lowest, base))
		if scale_now < was_scale - 0.01:
			_cost_before = was
			_scale_before = was_scale
	elif _spare > 8.0 and _since_change > 12.0:
		_set_scale(next)


func _set_scale(s: float) -> void:
	scale_now = snappedf(s, 0.01)
	_since_change = 0.0
	_slow = 0.0
	_spare = 0.0
	apply()
	if Args.has("verbose"):
		print("graphics: sharpness now %d%%, frame %.1f ms, cost %.1f ms" % [int(scale_now * 100.0), _frame_ms, _cost_ms])


## The first drive starts on Medium, is timed for a few seconds, and moves to the level this computer can hold.
func _choose_level(dt: float, cost: float) -> void:
	if _trial_n == 0 and String(Settings.base("graphics/preset")) != "medium":
		Settings.put_base("graphics/preset", "medium")
		_settle = 3.0
		_trial_n = -1
		return
	_trial_n = maxi(_trial_n, 0) + 1
	_trial_time += dt
	_trial_cost += cost
	if _trial_time < 5.0:
		return
	var ms := _trial_cost / _trial_n
	var pick := "low"
	if ms < 8.5:
		pick = "ultra"
	elif ms < 15.5:
		pick = "high"
	elif ms < 30.0:
		pick = "medium"
	Settings.put_base("graphics/chosen", true)
	Settings.put_base("graphics/preset", pick)
	_trial_n = 100000
	_settle = 4.0
	if Args.has("verbose"):
		print("graphics: first drive measured %.1f ms a frame on Medium, chose %s" % [ms, pick])
	if message.is_valid():
		message.call("Picture quality set to %s for this computer. Change it any time in Settings." % pick.capitalize(), 7.0)
