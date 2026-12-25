class_name ReadyGate
extends RefCounted
## Decides when the loading screen may go: when every part of the world says it is there, every camera
## view has been drawn once (so that no shader is left to translate on the road), and the frames have been
## coming evenly for about a second. It never waits for ever.

const LONGEST := 40.0 # seconds, after which the drive begins whatever is missing, but for the ground round the car
const EVEN_FRAMES := 50
const PATIENCE := 3.5 # seconds given to that: a busy or modest computer may never run evenly, and all is there by now
## What is said while each part is still missing, and how much of the bar it is worth.
const PARTS := {
	"roads": ["Laying out the roads", 1.5], "land": ["Shaping the land", 2.5], "the rest": ["Building towns, planting trees", 4.0],
	"traffic": ["Letting the traffic out", 1.0], "people": ["Waking the people", 0.8], "reflections": ["Polishing the car", 0.3],
}
const VIEWS_WORTH := 1.4
const EVEN_WORTH := 0.9

var graphics: GraphicsControl # fits the sharpness to what a frame costs here, while nobody can see it
var share := 0.0
var saying := ""
var missing: Array[String] = [] # what had not finished when time ran out
var waited := 0.0

static var compiled_at_lift := {} # see compilations()


## Shaders translated so far. "draw" are the ones that hold up a frame; the others are made
## while loading or on other threads.
static func compilations() -> Dictionary:
	return {
		"canvas": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS)),
		"mesh": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH)),
		"surface": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE)),
		"draw": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)),
		"special": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION)),
	}


## Shaders translated since the loading screen last went away.
static func since_lift() -> Dictionary:
	var now := compilations()
	for key: String in now:
		now[key] = int(now[key]) - int(compiled_at_lift.get(key, 0))
	return now


## Waits until a drive is ready to be seen. told is called every frame with (share, what is being done).
func wait(session: DriveSession, told: Callable) -> void:
	var tree := session.get_tree()
	var world: World = session.world as World
	var began := Time.get_ticks_msec()
	var quiet := 0
	var since_quiet := 0
	while world != null:
		var report := world.ready_report()
		Stages.watch(report)
		var total := VIEWS_WORTH + EVEN_WORTH
		var done := 0.0
		saying = "Nearly there"
		missing.clear()
		for what: String in report:
			var part: Array = PARTS.get(what, ["Getting ready: " + what, 0.5])
			total += float(part[1])
			done += float(part[1]) * float(report[what])
			if float(report[what]) < 1.0:
				if missing.is_empty():
					saying = part[0]
				missing.append(what)
		share = maxf(share, done / total)
		told.call(share, saying)
		# Parts ask for more work as others arrive, so all of it has to stay finished for a while. A few small jobs
		# do not count: in a city there is one every second, and at a low frame rate the wait would never end.
		if missing.is_empty() or world.nearly_ready():
			quiet += 1
			if quiet == 1:
				since_quiet = Time.get_ticks_msec()
		else:
			quiet = 0
		var calm := quiet >= 30 or (quiet >= 6 and Time.get_ticks_msec() - since_quiet > 700)
		if (calm or _over(began)) and (world.ground_finished(session.vehicle.global_position) or Time.get_ticks_msec() - began > 2500.0 * LONGEST):
			break
		await tree.process_frame
		if not is_instance_valid(session) or not session.is_inside_tree():
			return
	if world != null:
		world.jobs.hurry = false
	Stages.tell("drive: country finished")
	var from := share
	await _look_everywhere(session, func(u: float) -> void:
		share = maxf(share, lerpf(from, 0.93, u))
		told.call(share, "Trying every view"))
	if not is_instance_valid(session) or not session.is_inside_tree():
		return
	Stages.mark("drive: every view drawn")
	if graphics != null and graphics.unmeasured():
		# The first drive on this computer: Medium is timed on the finished world, out of sight, and the level
		# picked decides what grows where, so the country is finished once more.
		var told_level := func() -> void: told.call(share, "Finding the best picture quality for this computer")
		tree.process_frame.connect(told_level)
		await graphics.measure(session.get_viewport().get_viewport_rid())
		tree.process_frame.disconnect(told_level)
		if not is_instance_valid(session) or not session.is_inside_tree():
			return
		if world != null:
			world.jobs.hurry = true
			quiet = 0
			while quiet < 30 and not _over(began):
				await tree.process_frame
				if not is_instance_valid(session) or not session.is_inside_tree():
					return
				quiet = quiet + 1 if world.nearly_ready() else 0
			world.jobs.hurry = false
		await _look_everywhere(session, func(_u: float) -> void: told.call(share, "Trying every view"))
		if not is_instance_valid(session) or not session.is_inside_tree():
			return
		Stages.mark("drive: quality chosen")
	if graphics != null:
		var view := session.get_viewport().get_viewport_rid()
		var costs: Array[float] = []
		for i in 40:
			await tree.process_frame
			if not is_instance_valid(session) or not session.is_inside_tree():
				return
			if i >= 10:
				costs.append(graphics.cost_of(view))
		costs.sort()
		graphics.fit(costs[costs.size() / 2])
	Stages.mark("drive: cost of a frame known")
	# Even frames: none much longer than usual for a while.
	from = share
	var times: Array[float] = []
	var last := Time.get_ticks_usec()
	var even := 0
	var since := Time.get_ticks_msec()
	var late := PackedStringArray() # work that was still going on at the end
	while even < EVEN_FRAMES and Time.get_ticks_msec() - since < PATIENCE * 1000.0:
		await tree.process_frame
		if not is_instance_valid(session) or not session.is_inside_tree():
			return
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		last = now
		if times.size() > 90:
			times.pop_front()
		var sorted := times.duplicate()
		sorted.sort()
		var usual: float = sorted[sorted.size() / 2]
		even = even + 1 if times[-1] < maxf(usual * 1.7, usual + 7.0) else even / 3
		if even >= EVEN_FRAMES and world != null and not world.nearly_ready():
			even = EVEN_FRAMES - 1 # something was asked for in the meantime
			late = world.jobs.names()
		share = maxf(share, lerpf(from, 1.0, float(even) / EVEN_FRAMES))
		told.call(share, "Steadying the picture")
	Stages.mark("drive: steady" if even >= EVEN_FRAMES else "drive: not steady after %.1f s, at work on %s" % [PATIENCE, late])
	waited = (Time.get_ticks_msec() - began) / 1000.0
	compiled_at_lift = compilations()
	if Args.has("warm-log"):
		print("ready after %.1f s%s, shaders so far %s" % [waited, "" if missing.is_empty() else ", without " + ", ".join(missing), compiled_at_lift])


func _over(began: int) -> bool:
	return Time.get_ticks_msec() - began > LONGEST * 1000.0


## Draws the drive from every camera the player can choose, ahead, behind and to the sides, with
## and without its lamps, with the display on: all behind the loading screen.
func _look_everywhere(session: DriveSession, told: Callable) -> void:
	var tree := session.get_tree()
	var rig := session.rig
	var mode := rig.mode
	var lamps := session.visual.lights_on
	var auto := session.auto_lights
	session.auto_lights = false
	session.hud.hidden_for_photo = false
	var count := CameraRig.MODES.size()
	for i in count:
		for turn in 4:
			if not is_instance_valid(session) or not session.is_inside_tree():
				return
			rig.preview(i, turn * PI * 0.5)
			session.visual.set_lights((turn + i) % 2 == 0)
			await tree.process_frame
			told.call((i + (turn + 1) / 4.0) / count)
	if not is_instance_valid(session) or not session.is_inside_tree():
		return
	rig.preview(mode, 0.0)
	session.visual.set_lights(lamps)
	session.auto_lights = auto
	session.hud.hidden_for_photo = true
	await tree.process_frame
	await tree.process_frame
