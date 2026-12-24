extends Node
## Checks how the picture is suited to the computer, with made-up computers: the sharpness may only creep,
## must settle, must never see-saw, and is fitted in one go only while a drive loads.
##   godot --headless --path . res://tests/graphics_test.tscn

var failures := 0


func _ready() -> void:
	_run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


## Plays minutes of driving on a computer that needs fixed ms and pixels ms at full sharpness.
## load(t) makes some places dearer. Returns what was seen.
func play(g: GraphicsControl, fixed: float, pixels: float, load_at: Callable, minutes: float) -> Dictionary:
	g.drive_started()
	var dt := 1.0 / 60.0
	var history: Array[float] = []
	var turns := 0
	var way := 0.0
	var late := 0.0
	for i in int(minutes * 3600.0):
		var cost: float = fixed + pixels * g.scale_now * g.scale_now * float(load_at.call(i * dt))
		var before := g.scale_now
		g.creep(dt, maxf(cost, 1000.0 / 60.0), cost)
		history.append(g.scale_now)
		var step := g.scale_now - before
		if step != 0.0:
			if way != 0.0 and signf(step) != way:
				turns += 1
			way = signf(step)
		if cost > 17.5:
			late += dt
	var worst := 0.0
	for i in range(60, history.size()):
		worst = maxf(worst, absf(history[i] - history[i - 60]))
	return {"worst": worst, "turns": turns, "last": g.scale_now, "late": late}


func _run() -> void:
	Settings.sandbox = true
	Settings.put_base("graphics/auto_scale", false)
	Settings.put_base("graphics/render_scale", 1.0)
	Settings.put_base("graphics/auto_adapt", true)
	var g := GraphicsControl.new()
	add_child(g)
	var steady := func(_t: float) -> float: return 1.0
	g.scale_now = 1.0
	var r := play(g, 6.0, 5.0, steady, 3.0)
	check(r["last"] == 1.0 and r["turns"] == 0, "a quick computer keeps full sharpness")
	r = play(g, 6.0, 14.0, steady, 5.0)
	check(r["worst"] <= 0.03 and r["turns"] <= 1 and r["last"] < 0.95, "a slow one creeps down to %.2f, at most %.2f a second, %d turns" % [r["last"], r["worst"], r["turns"]])
	g.scale_now = 1.0
	var waves := func(t: float) -> float: return 1.0 + 0.35 * sin(t * TAU / 40.0)
	r = play(g, 6.0, 11.0, waves, 15.0)
	check(r["worst"] <= 0.03 and r["turns"] <= 12, "town and country by turns for 15 minutes: %d turns, at most %.2f a second" % [r["turns"], r["worst"]])
	g.scale_now = 1.0
	r = play(g, 22.0, 0.5, steady, 5.0)
	check(r["last"] > 0.75, "when pixels are not what is slow, it stops trying at %.2f" % r["last"])
	g.scale_now = 1.0
	g.fit(28.0)
	check(g.scale_now < 0.75, "behind the loading screen it goes straight to %.2f" % g.scale_now)
	check(GraphicsControl.level_for(6.0) == "ultra" and GraphicsControl.level_for(12.0) == "high" and GraphicsControl.level_for(20.0) == "medium" and GraphicsControl.level_for(50.0) == "low", "levels for quick and slow computers")
	print("graphics test: %s" % ("PASSED" if failures == 0 else "%d FAILED" % failures))
	get_tree().quit(1 if failures > 0 else 0)
