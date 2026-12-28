extends SceneTree
## A long drive forgets the roads far behind it. Is that never felt at the wheel, and is
## the land the same as before, near by and where it was forgotten?
##   godot --headless --path . -s tests/forget_test.gd

const Pace := preload("res://tests/pace.gd")
const NEAR := 15000.0 # half the side of the land round the car
const FAR := 70000.0
const LONGEST := 20.0 # ms that a look at the ground may take meanwhile

var failures := 0
var gen: RefCounted


func check(ok: bool, what: String) -> void:
	print("  %s  %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _initialize() -> void:
	gen = WorldGen.new()
	gen.set_seed(20260101)
	var began := Time.get_ticks_msec()
	gen.ensure_region(-NEAR, -NEAR, NEAR, NEAR)
	gen.ensure_region(FAR, -NEAR, FAR + NEAR, NEAR)
	var cells: int = gen.get_cached_cell_count()
	print("%d cells made in %d ms" % [cells, Time.get_ticks_msec() - began])
	var near := _look(0.0)
	var far := _look(FAR + 7000.0)
	var quiet := _longest_look(func() -> bool: return false, 400)
	var thread := Thread.new()
	began = Time.get_ticks_msec()
	thread.start(func() -> int: return gen.evict_far(0.0, 0.0, 42000.0))
	var busy := _longest_look(thread.is_alive, 100)
	var gone: int = thread.wait_to_finish()
	print("%d cells forgotten in %d ms; the longest look at the ground took %.1f ms meanwhile, %.1f ms without it" % [gone, Time.get_ticks_msec() - began, busy, quiet])
	check(gone > 20 and gen.get_cached_cell_count() == cells - gone, "the far cells are forgotten and the near ones kept")
	check(busy < maxf(LONGEST * Pace.of_machine(), quiet * 2.0), "nobody waits for it")
	check(_look(0.0) == near, "the land round the car is as it was")
	gen.ensure_region(FAR, -NEAR, FAR + NEAR, NEAR)
	check(_look(FAR + 7000.0) == far, "forgotten land comes back the same")
	print("FORGET TEST PASSED" if failures == 0 else "FORGET TEST FAILED")
	quit(1 if failures > 0 else 0)


func _look(x: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in 4000:
		var at: PackedFloat32Array = gen.surface_at(x + fmod(i * 97.0, 6000.0) - 3000.0, fmod(i * 61.0, 6100.0) - 3050.0)
		out.append(at[0])
		out.append(at[6])
	check(out.size() == 8000, "the ground was looked at")
	return out


## Looks at the ground again and again, as the wheels do; the longest wait in ms.
func _longest_look(going: Callable, at_least: int) -> float:
	var longest := 0
	var n := 0
	while n < at_least or going.call():
		var from := Time.get_ticks_usec()
		gen.surface_at(fmod(n * 13.0, 5000.0), fmod(n * 7.0, 5000.0))
		longest = maxi(longest, Time.get_ticks_usec() - from)
		n += 1
		if n % 50 == 0:
			OS.delay_usec(500)
	return longest / 1000.0
