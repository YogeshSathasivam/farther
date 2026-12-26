extends Node
## Adds the materials of every vehicle and trailer to the list that is prepared at the start (list_materials.sh).

func _ready() -> void:
	for id: String in VehicleSpecs.ORDER:
		var v := Vehicle.new()
		add_child(v)
		v.setup(id)
		v.freeze = true
		v.rest_pose()
		var look := VehicleVisual.new()
		look.is_player = true
		v.add_child(look)
		look.setup(v, VehicleSpecs.paint_colour(id))
		print(id)
		MaterialKinds.gather(v, Args.text("material-kinds"))
	get_tree().quit()
