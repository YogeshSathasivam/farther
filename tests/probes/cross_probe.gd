extends Node3D
## Prints how near the forearms come through one hand-over-hand turn, step by step.
##   tools/godot_run.sh 60 --headless res://tests/probes/cross_probe.tscn -- [--vehicle=coupe] [--rate=400] [--to=600]


func _ready() -> void:
	var visual := VehicleVisual.new()
	visual.is_player = true
	add_child(visual)
	var id := Args.text("vehicle", "coupe")
	visual.dress(id, VehicleSpecs.get_spec(id), Color.WHITE, VehicleOptions.DEFAULTS.duplicate())
	var d := visual.driver
	d.seen = DriverArms.Seen.OWN_EYES
	d.settle(0.0)
	var angle := 0.0
	var rate := deg_to_rad(Args.number("rate", 400.0)) / 120.0
	var i := 0
	while angle < deg_to_rad(Args.number("to", 600.0)):
		angle += rate
		d.follow(angle, 1.0 / 120.0)
		i += 1
		if i % int(Args.number("every", 6)) == 0:
			var r := d.arms[0]
			var l := d.arms[1]
			var q := Geometry3D.get_closest_points_between_segments(r.elbow, r.wrist, l.elbow, l.wrist)
			print("%4.0f  R %4.0f %s lift %.1f up %.2f | L %4.0f %s lift %.1f up %.2f | apart %3.0f mm, from wrist R %3.0f L %3.0f, top %s" % [
				rad_to_deg(angle), rad_to_deg(r.hand.at), "move" if r.hand.moving else "hold", r.hand.lift, r.raised,
				rad_to_deg(l.hand.at), "move" if l.hand.moving else "hold", l.hand.lift, l.raised,
				q[0].distance_to(q[1]) * 1000.0, q[0].distance_to(r.wrist) * 1000.0, q[1].distance_to(l.wrist) * 1000.0, "R" if d._on_top == r else "L"])
	# What it costs on the main thread.
	var began := Time.get_ticks_usec()
	for k in 2000:
		angle += rate if k % 1000 < 500 else -rate
		d.follow(angle, 1.0 / 120.0)
	print("%.0f microseconds a frame" % ((Time.get_ticks_usec() - began) / 2000.0))
	get_tree().quit()
