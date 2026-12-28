extends Node
## How long each step of putting the player into a vehicle holds the picture up, in milliseconds.
##   tools/godot_run.sh 200 --windowed res://tools/bench_spawn.tscn -- --quit=190 [--vehicles=lorry,bus|all] [--rounds=2]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await get_tree().process_frame
	Settings.sandbox = true
	var all := Args.text("vehicles", "all")
	var ids: PackedStringArray = PackedStringArray(VehicleSpecs.ORDER) if all == "all" else all.split(",")
	var session := DriveSession.new()
	get_tree().root.add_child(session)
	session.start({"scene": "track", "vehicle": "suv"})
	var worst := 0.0
	for round in int(Args.number("rounds", 2)): # the first time in a run reads the files, later ones may find them in memory
		for id in ids:
			for i in 20:
				await get_tree().process_frame
			var from := Time.get_ticks_usec()
			VehicleModel.ask(id)
			var asked := _ms(from)
			while not VehicleModel.there():
				await get_tree().process_frame
			var waited := _ms(from)
			var said := PackedStringArray()
			var top := 0.0
			var sum := 0.0
			for step: Callable in session._spawn_steps(id, session.vehicle.global_transform):
				var began := Time.get_ticks_usec()
				step.call()
				var took := _ms(began)
				sum += took
				if took > 1.0:
					said.append("%s %.0f" % [step.get_method().trim_prefix("_"), took])
				top = maxf(top, took)
				await get_tree().process_frame
			VehicleModel.let_go()
			worst = maxf(worst, top)
			print("%-10s round %d: longest %.0f of %.0f ms (asked %.1f, read ahead for %.0f): %s" % [id, round + 1, top, sum, asked, waited, ", ".join(said)])
	print("longest step of all: %.0f ms" % worst)
	get_tree().quit(0)


func _ms(from: int) -> float:
	return (Time.get_ticks_usec() - from) / 1000.0
