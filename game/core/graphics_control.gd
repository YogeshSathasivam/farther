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
const AUTO_HEIGHT := [810.0, 1080.0, 1200.0, 1440.0, 100000.0]


func base_scale() -> float:
	if Args.has("scale3d"):
		return Args.number("scale3d", 1.0)
	if Settings.v("graphics/auto_scale"):
		var h := float(get_viewport().get_visible_rect().size.y)
		return clampf(snappedf(float(AUTO_HEIGHT[level()]) / maxf(h, 1.0), 0.05), 0.5, 1.0)
	return clampf(float(Settings.v("graphics/render_scale")), 0.5, 1.0)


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


func drive_started() -> void:
	_settle = 6.0
	_slow = 0.0
	_spare = 0.0
	_trial_time = 0.0
	_trial_cost = 0.0
	_trial_n = 0


func _process(dt: float) -> void:
	if not active or get_tree().paused:
		return
	var vp := get_viewport().get_viewport_rid()
	var cost := RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.viewport_get_measured_render_time_gpu(vp) + RenderingServer.get_frame_setup_time_cpu() + 2.0
	_frame_ms = lerpf(_frame_ms, dt * 1000.0, 0.05)
	_cost_ms = lerpf(_cost_ms, cost, 0.05)
	if _settle > 0.0:
		_settle -= dt
		return
	if (not Settings.v("graphics/chosen") and not Args.has("bench") and not Settings.sandbox) or (Args.has("pick") and _trial_n < 100000):
		_choose_level(dt, cost)
		return
	if not Settings.v("graphics/auto_adapt") or Args.has("bench"):
		return
	_since_change += dt
	_hold = maxf(0.0, _hold - dt)
	# Lowering only helps when the picture is what is slow. If the last step made no difference, undo it and wait.
	if _cost_before > 0.0 and _since_change > 2.5:
		if _cost_ms > _cost_before * 0.95:
			_hold = 60.0
			_cost_before = 0.0
			_set_scale(minf(scale_now + 0.1, base_scale()))
			return
		_cost_before = 0.0
	var budget := 1000.0 / target_fps()
	var base := base_scale()
	var lowest := maxf(0.5, base * 0.6)
	# Too slow for a while: draw fewer pixels.
	if _frame_ms > budget * 1.12 and _cost_ms > budget * 0.95:
		_slow += dt
	else:
		_slow = maxf(0.0, _slow - dt * 0.5)
	# Plenty to spare for a good while: bring the sharpness back.
	var next := minf(scale_now + 0.1, base)
	var grown := _cost_ms * pow(next / scale_now, 2.0)
	if scale_now < base - 0.001 and grown < budget * 0.8:
		_spare += dt
	else:
		_spare = 0.0
	if _slow > 1.5 and _since_change > 2.0 and scale_now > lowest + 0.001 and _hold <= 0.0 and _cost_before <= 0.0:
		var was := _cost_ms
		_set_scale(maxf(scale_now - 0.1, lowest))
		_cost_before = was
	elif _spare > 5.0 and _since_change > 6.0:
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
