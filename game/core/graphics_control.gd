class_name GraphicsControl
extends Node
## Picture options that belong to the window: how the 3D picture is scaled up, how edges are smoothed,
## and suiting both to the computer. Big changes are made only where nobody sees them: the quality
## level is measured at the first start (measure) and the sharpness is fitted while a drive loads (fit).
## On the road the sharpness only creeps, a step so small that it cannot be seen, seconds apart.
## A computer that is still too slow gets the next lower level: before the next drive if it can wait
## (before_drive), and at once if the drive has become a slide show (ease).

signal eased(level: String) # the level was lowered while driving

const LEVELS := ["low", "medium", "high", "ultra", "cinematic"]

var scale_now := 1.0 # the share of full sharpness in use at the moment
var method_name := "Plain"
var active := false # true while a drive is running and not paused

const FLOOR := 0.75 # the least sharpness, as a share of what the level has by itself: below it the picture is soft, and a lower level is better
const STEP := 0.02 # the most the sharpness changes at once
const STEP_WAIT := 1.5 # seconds between two such steps
const CALM := 25.0 # seconds of room to spare before going up again, at first

var measuring := false
var _since_change := 0.0
var _slow := 0.0
var _spare := 0.0
var _calm := CALM # grows each time going up proved too much
var _went_up := -1.0 # seconds since the last step up, or -1
var _settle := 0.0
var _frame_ms := 16.0
var _cost_ms := 10.0
var _tried := 0 # steps down since the picture last kept up
var _cost_before := 0.0 # what a frame cost before them, to see whether they help
var _pace_share := 0 # show a new frame every this many beats of the screen
var _pace_late := 0.0
var _pace_room := 0.0 # seconds in which the next quicker share would have been held with ease
var _pace_calm := 20.0 # so many of them are needed; more after each return that proved too much
const SHOW := 50.0 # ms a frame: worse than this is a slide show
const POOR := 30.5 # ms a frame: worse than this is not steady at 30
var _poor := 0.0 # seconds of it
var _tired := 0.0 # seconds of driving, all in all, in which 60 or the chosen limit was far off and nothing helped
var _hold := 0.0 # seconds during which sharpness is left alone because lowering it did not help


var main_ms := 0.0 # what scripts and physics take of a frame, smoothed
var _main_from := 0 # when the first script of this frame began, 0 before it


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for last: bool in [false, true]:
		var bell := Bell.new()
		bell.process_priority = 1000000 if last else -1000000
		bell.process_physics_priority = -1000000
		bell.set_physics_process(not last)
		bell.rung.connect(_last_script if last else _first_script)
		add_child(bell)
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
const AUTO_HEIGHT := [800.0, 960.0, 1152.0, 1296.0, 100000.0]


func base_scale() -> float:
	if Args.has("scale3d"):
		return Args.number("scale3d", 1.0)
	if Settings.v("graphics/auto_scale"):
		return clampf(snappedf(float(AUTO_HEIGHT[level()]) / maxf(screen_lines(), 1.0), 0.01), 0.34, 1.0)
	return clampf(float(Settings.v("graphics/render_scale")), 0.34, 1.0)


## Real lines of the window. (The visible rectangle is in interface units, which
## stay near 900 however fine the screen is, so it must not be used here.)
## In the garage the vehicle stands still under hard light: there smoothing over time is the best, and nothing blurs.
var posing := false:
	set(on):
		if on != posing:
			posing = on
			apply()


func screen_lines() -> float:
	return lines_said if lines_said > 0.0 else float(get_window().size.y)


var lines_said := 0.0 # for tests: a screen of this height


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
	# The temporal methods smooth edges themselves. Smoothing over time ("best") is not chosen by itself: it is calm at
	# rest, but on the road it took a third of the sharpness away (tests/sharp_look.gd: 67 % at 40 km/h, "clear" 113 %).
	var temporal := mode == Viewport.SCALING_3D_MODE_FSR2 or mode == Viewport.SCALING_3D_MODE_METALFX_TEMPORAL
	var lv := level()
	var smooth := String(Settings.v("graphics/smoothing"))
	if smooth == "auto":
		smooth = "best" if posing else ("fast" if lv == 0 else "clear")
	if Args.has("no-aa"):
		smooth = "off"
	vp.use_taa = smooth == "best" and not temporal
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	if not temporal and smooth in ["fast", "clear"]:
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if smooth == "fast" else Viewport.SCREEN_SPACE_AA_SMAA
	vp.use_debanding = true
	vp.fsr_sharpness = 0.35
	vp.texture_mipmap_bias = -0.4 if scale_now < 0.85 else 0.0


## The frame rate the game tries to hold.
func target_fps() -> float:
	var limit := int(Settings.v("graphics/max_fps"))
	return float(mini(limit, 60)) if limit > 0 else 60.0


func _beats() -> float:
	return DisplayServer.screen_get_refresh_rate(get_window().current_screen)


func _pace_is_ours() -> bool:
	return Settings.v("graphics/vsync") and int(Settings.v("graphics/max_fps")) == 0 and (Args.has("paced") or not Args.has("bench") and not Args.has("shots") and not Args.has("quit"))


## Frames only look smooth when each stays on screen equally long. On a 120 Hz screen a game managing 80
## shows some frames for one beat and some for two, which looks like stutter. So hold an even share of
## the screen's rate: 60 a second, in the menus too.
func _pace_even() -> void:
	if _pace_is_ours():
		var hz := _beats()
		_set_share(1 if hz < 75.0 else maxi(1, int(hz / 58.0)), hz)


## Goes down to the next even share when 60 cannot be held for a good while and less sharpness cannot help.
## It comes back only after a good while with plenty of room; the next drive, or the next pause, begins at 60 again.
func _pace_down(dt: float) -> void:
	if not _pace_is_ours() or _pace_share <= 0:
		return
	var hz := _beats()
	if _room_to_hurry(dt, _cost_ms, hz):
		_set_share(_pace_share - 1, hz)
		return
	# An even 40 or 30 looks better than anything between; 30 only when more is out of reach.
	if hz / (_pace_share + 1) < (38.0 if _frame_ms < 1000.0 / 42.0 else 28.0):
		return
	var can_help: bool = Settings.v("graphics/auto_adapt") and _hold <= 0.0 and scale_now > _lowest() + 0.011
	if _frame_ms > 1000.0 / hz * _pace_share * 1.15 and not can_help:
		_pace_late += dt
	else:
		_pace_late = maxf(0.0, _pace_late - dt)
	if _pace_late > 8.0:
		_set_share(_pace_share + 1, hz)


## Whether the next quicker even share would be held with ease, for long enough to be sure of it.
func _room_to_hurry(dt: float, cost_ms: float, hz: float) -> bool:
	if _pace_share <= (1 if hz < 75.0 else maxi(1, int(hz / 58.0))):
		_pace_room = 0.0
		return false
	if cost_ms < 1000.0 / hz * (_pace_share - 1) * 0.74:
		_pace_room += dt
	else:
		_pace_room = maxf(0.0, _pace_room - dt * 2.0)
	if _pace_room < _pace_calm:
		return false
	_pace_room = 0.0
	_pace_calm = minf(_pace_calm * 3.0, 600.0)
	return true


func _set_share(share: int, hz: float) -> void:
	if share == _pace_share:
		return
	_pace_share = share
	_pace_late = 0.0
	Engine.max_fps = int(round(hz / share)) if share > 1 else 0
	if Args.has("verbose"):
		print("graphics: showing every %d of the screen's %.0f beats, cost %.1f ms" % [share, hz, _cost_ms])


func drive_started() -> void:
	_settle = 4.0
	_slow = 0.0
	_poor = 0.0
	_spare = 0.0
	_tried = 0
	_hold = 0.0
	_calm = CALM
	_went_up = -1.0
	_pace_room = 0.0
	_pace_calm = 20.0
	_pace_even()


## What the last frame of a view took to make, in ms, waiting left out.
func cost_of(view: RID) -> float:
	# The rest: scripts, physics, and the small view cars mirror. A quick processor needs no more than the figures here.
	return RenderingServer.viewport_get_measured_render_time_cpu(view) + RenderingServer.viewport_get_measured_render_time_gpu(view) + RenderingServer.get_frame_setup_time_cpu() + maxf(3.2 if level() >= 2 else 2.0, main_ms)


func _first_script() -> void:
	if _main_from == 0:
		_main_from = Time.get_ticks_usec()


func _last_script() -> void:
	if _main_from > 0:
		main_ms = lerpf(main_ms, minf((Time.get_ticks_usec() - _main_from) / 1000.0, 100.0), 0.05)
	_main_from = 0


func _lowest() -> float:
	return base_scale() * FLOOR


## The time there is for a frame.
func _budget() -> float:
	var fps := target_fps()
	if _pace_share > 1 and _pace_is_ours():
		fps = minf(fps, _beats() / _pace_share)
	return 1000.0 / fps


func _process(dt: float) -> void:
	if measuring:
		return
	if not active or get_tree().paused:
		_pace_even()
		return
	_frame_ms = lerpf(_frame_ms, dt * 1000.0, 0.05)
	_cost_ms = lerpf(_cost_ms, cost_of(get_viewport().get_viewport_rid()), 0.05)
	if _settle > 0.0:
		_settle -= dt
		return
	_pace_down(dt)
	if Settings.v("graphics/auto_adapt") and not Args.has("bench"):
		creep(dt, _frame_ms, _cost_ms)
		ease(dt, _frame_ms)


## Lowers the level on the road, but only out of a drive that is hardly one: this rebuilds what is around, which
## can be seen. What is merely slow is remembered for the next drive.
func ease(dt: float, frame_ms: float) -> void:
	dt = minf(dt, 0.25) # one long wait is not a slow computer
	var no_help := _hold > 0.0 or scale_now <= _lowest() + 0.011
	if frame_ms > 1000.0 / target_fps() * 1.25 and no_help:
		_tired += dt
	else:
		_tired = maxf(0.0, _tired - dt)
	if frame_ms > SHOW or frame_ms > POOR and no_help:
		_poor += dt
	else:
		_poor = maxf(0.0, _poor - dt * 0.5)
	if _poor > (5.0 if frame_ms > SHOW else 12.0) and lower():
		eased.emit(String(Settings.base("graphics/preset")))


## Takes the next lower level. False on Low, where there is none.
func lower() -> bool:
	_poor = 0.0
	_tired = 0.0
	if level() == 0:
		return false
	Settings.put_base("graphics/preset", LEVELS[level() - 1])
	drive_started()
	_settle = 12.0 # until the country around has been made anew
	return true


## Called before a drive is built: if the last one was slow for a minute and nothing helped, this one is lighter.
func before_drive() -> void:
	if _tired > 60.0 and Settings.v("graphics/auto_adapt") and not Args.has("bench"):
		lower()


## Down a little when frames have been late for a while, up a little when there has been room for long.
## Each time going up turns out to be too much, the next try waits twice as long, so it cannot see-saw.
func creep(dt: float, frame_ms: float, cost_ms: float) -> void:
	_since_change += dt
	_hold = maxf(0.0, _hold - dt)
	if _went_up >= 0.0:
		_went_up += dt
		if _went_up > 60.0:
			_went_up = -1.0
	var budget := _budget()
	var base := base_scale()
	var lowest := _lowest()
	if frame_ms > budget * 1.08 and cost_ms > budget * 0.92:
		_slow += dt
	else:
		_slow = maxf(0.0, _slow - dt * 0.5)
		if frame_ms < budget * 1.04:
			_tried = 0
	var next := minf(scale_now + STEP, base)
	if scale_now < base - 0.001 and cost_ms * pow(next / scale_now, 2.0) < budget * 0.78:
		_spare += dt
	else:
		_spare = 0.0
	if _slow > 1.2 and _since_change >= STEP_WAIT and scale_now > lowest + 0.001 and _hold <= 0.0:
		if _tried == 0:
			_cost_before = cost_ms
		elif _tried == 5 and cost_ms > _cost_before * 0.95:
			# A tenth less sharp and no quicker: the picture is not what is slow. Leave it alone.
			_hold = 600.0
			_tried = 0
			return
		_tried += 1
		if _went_up >= 0.0:
			_calm = minf(_calm * 2.0, 600.0)
			_went_up = -1.0
		_set_scale(maxf(scale_now - STEP, lowest))
	elif _spare > _calm and _since_change > 6.0:
		_went_up = 0.0
		_spare = _calm - 6.0
		_set_scale(next)


func _set_scale(s: float) -> void:
	scale_now = snappedf(s, 0.01)
	_since_change = 0.0
	apply()
	if Args.has("verbose"):
		print("graphics: sharpness now %d%%, frame %.1f ms, cost %.1f ms" % [int(scale_now * 100.0), _frame_ms, _cost_ms])


## The loading screen is still up and the drive behind it complete: goes straight to the sharpness that fits.
func fit(cost_ms: float) -> void:
	if not Settings.v("graphics/auto_adapt") or Args.has("bench"):
		return
	var room := _budget() * 0.86
	var want := clampf(scale_now * sqrt(clampf(room / maxf(cost_ms, 1.0), 0.3, 2.0)), _lowest(), base_scale())
	_cost_ms = minf(cost_ms, room)
	_frame_ms = _budget()
	if absf(want - scale_now) > 0.015:
		_set_scale(want)


## Whether this computer has yet to be measured.
func unmeasured() -> bool:
	return (not Settings.v("graphics/chosen") and not Args.has("bench") and not Settings.sandbox) or Args.has("pick")


## The level for a computer that takes so many ms for a frame on Medium.
static func level_for(ms: float) -> String:
	if ms < 8.5:
		return "ultra"
	if ms < 15.5:
		return "high"
	return "medium" if ms < 30.0 else "low"


## Times a view of the finished world on Medium, out of sight, and keeps the level this computer can hold.
func measure(view: RID) -> void:
	measuring = true
	RenderingServer.viewport_set_measure_render_time(view, true)
	var cap := Engine.max_fps
	Engine.max_fps = 0 # held back, a graphics chip slows its clock and says little about what it could do
	if String(Settings.base("graphics/preset")) != "medium":
		Settings.put_base("graphics/preset", "medium")
	var costs: Array[float] = []
	var began := Time.get_ticks_msec()
	while Time.get_ticks_msec() - began < 4000 or costs.size() < 30:
		await get_tree().process_frame
		if Time.get_ticks_msec() - began > 1500:
			costs.append(cost_of(view))
		if Time.get_ticks_msec() - began > 12000:
			break
	costs.sort()
	var ms: float = costs[int(costs.size() * 0.6)] if not costs.is_empty() else 20.0
	var pick := level_for(ms)
	Settings.put_base("graphics/chosen", true)
	Settings.put_base("graphics/preset", pick)
	Engine.max_fps = cap
	measuring = false
	if Args.has("verbose") or Args.has("warm-log"):
		print("graphics: %.1f ms a frame on Medium, chose %s" % [ms, pick])


## Tells when it is its turn among the scripts of a frame.
class Bell extends Node:
	signal rung

	func _init() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS

	func _process(_dt: float) -> void:
		rung.emit()

	func _physics_process(_dt: float) -> void:
		rung.emit()
