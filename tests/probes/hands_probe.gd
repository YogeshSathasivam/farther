extends Node3D
## Prints, for every vehicle, how far the driver's arms have to reach at each place on the wheel.
##   tools/godot_run.sh 60 --headless res://tests/probes/hands_probe.tscn


func _ready() -> void:
	for id: String in VehicleSpecs.ORDER:
		var visual := VehicleVisual.new()
		visual.is_player = true
		add_child(visual)
		visual.dress(id, VehicleSpecs.get_spec(id), Color.WHITE, VehicleOptions.DEFAULTS.duplicate())
		var d := visual.driver
		if d == null:
			print(id, ": no driver")
			continue
		var line := "%-10s rim %.3f thick %.4f home %.0f spokes %s |" % [id, d.rim.size, RimShape.value(d.rim.thick, 1.3), rad_to_deg(d.plan.home), str(d.rim.spokes.map(func(z: Vector2) -> String: return "%.0f+-%.0f" % [rad_to_deg(z.x), rad_to_deg(z.y)]))]
		for deg: float in [-75.0, -40.0, 0.0, 40.0, 76.0, 120.0, 160.0, 200.0]:
			d.plan.right.at = deg_to_rad(deg)
			for i in 40:
				d._reach(d.arms[0], 0.05)
			var a := d.arms[0]
			line += " %d:%.2f" % [deg, (d._neck + DriverArms.SHOULDER).distance_to(a.wrist)]
		print(line, " long ", d.arms[0].long_upper + d.arms[0].long_fore, " neck ", d._neck - (visual.spec["seat"] as Vector3))
	get_tree().quit()
