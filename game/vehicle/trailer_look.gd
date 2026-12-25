class_name TrailerLook
extends TrailerVisual
## What a trailer on the road looks like: its model, with wheels and legs that follow the physics and lamps that
## follow the lorry's. "wheels" has one node for each wheel, axle by axle, left then right.

var trailer: Trailer
var _tow: Vehicle
var _tow_visual: VehicleVisual


func build(t: Trailer) -> void:
	trailer = t
	dress(t.spec_id, t.colour, t.shown_load())
	_move()


func _process(_dt: float) -> void:
	if trailer == null:
		return
	if trailer.tow != _tow:
		_tow = trailer.tow
		_tow_visual = null
		if _tow != null:
			for c in _tow.get_children():
				if c is VehicleVisual:
					_tow_visual = c
	for n in REPEATED:
		var bright := 0.0
		if _tow_visual != null and _tow_visual.lamps.has(n):
			bright = (_tow_visual.lamps[n] as StandardMaterial3D).emission_energy_multiplier
		set_lamp(n, bright)


func _physics_process(_dt: float) -> void:
	if trailer == null:
		return
	set_legs(trailer.legs)
	if trailer.tow != null:
		_move()


func _move() -> void:
	shadow.follow(trailer)
	for i in wheels.size():
		wheels[i].position = trailer.wheel_drawn_position(i)
		spin[i].rotation.x = -trailer.wheel_spin[i]
