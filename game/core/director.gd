class_name Director
extends Node
## Runs the game unattended from command line options: scripted driving,
## screenshots at set times, and quitting when done.
##   --drive=straight|circle|slalom|brake   scripted inputs through the keyboard path
##   --shots=2,5,9 --out=tests/output       save a picture at these seconds
##   --quit=12                              leave after this many seconds
##   --camera=3  --inputs                   start camera, show the input display

var main: Node
var time := 0.0
var shots: Array[float] = []
var out_dir := "tests/output"
var quit_at := -1.0
var drive := ""
var shot_index := 0
var label := "shot"


func begin(m: Node) -> void:
	main = m
	for part in Args.text("shots", "").split(",", false):
		shots.append(float(part))
	out_dir = Args.text("out", out_dir)
	quit_at = Args.number("quit", -1.0)
	drive = Args.text("drive", "")
	label = Args.text("label", "shot")
	if drive == "auto":
		main.session.driver.autodrive_on = true
		drive = ""
		set_meta("auto", true)
	if Args.has("camera"):
		main.session.rig.set_mode(int(Args.number("camera")))
	if Args.has("inputs"):
		main.session.hud.show_inputs = true
		main.session.hud.show_fps = true
	if shots.is_empty() and quit_at < 0.0 and drive == "" and not has_meta("auto"):
		set_physics_process(false)
		set_process(false)


func _physics_process(dt: float) -> void:
	time += dt
	if drive == "":
		return
	var v: Vehicle = main.session.vehicle
	var inp := {"throttle": 0.0, "brake": 0.0, "steer": 0.0}
	match drive:
		"straight":
			inp["throttle"] = 1.0
		"circle":
			inp["throttle"] = 0.6 if v.speed_kmh() < 60.0 else 0.1
			inp["steer"] = 0.6 if time > 3.0 else 0.0
		"slalom":
			inp["throttle"] = 0.7 if v.speed_kmh() < 70.0 else 0.0
			inp["steer"] = signf(sin(time * 1.6)) if time > 4.0 else 0.0
		"brake":
			inp["throttle"] = 1.0 if time < 7.0 else 0.0
			inp["brake"] = 1.0 if time >= 7.0 else 0.0
	Controls.script_input = inp


func _process(_dt: float) -> void:
	if shot_index < shots.size() and time >= shots[shot_index]:
		shot_index += 1
		_save_shot(shot_index)
	if quit_at >= 0.0 and time >= quit_at and shot_index >= shots.size():
		Controls.stop_force()
		get_tree().quit()


func _save_shot(n: int) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_dir))
	var path := "res://%s/%s_%02d.png" % [out_dir, label, n]
	img.save_png(path)
	print("saved ", path)
