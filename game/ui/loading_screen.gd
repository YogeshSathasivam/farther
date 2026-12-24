class_name LoadingScreen
extends Control
## Between the menu and the road: a photograph of where the drive starts, a tip, and the
## sun moving along the horizon as the world is built.

const TIPS := [
	"Autodrive follows the road, or your route if you have set one. {autodrive} switches it on and off.",
	"Purple stretches on the small map are drift zones. Slide through the bends to score.",
	"The same world number always gives the same roads. Share a good one.",
	"{map} opens the map. Choose any place on it and you will be guided there.",
	"Turn stability control down in Settings if you want the back of the car to come round.",
	"Sound the horn and the vehicle ahead may move over.",
	"Gravel roads driven from one end to the other count as trails.",
	"{photo} stops time so you can take a picture.",
	"Tall vehicles lean in corners and catch the wind. Take the truck gently.",
	"Wet roads halve your grip. Standing water takes the rest.",
	"{camera} changes the view. Each vehicle can remember its own.",
	"Time trials start from {activities}. Your best time is kept for each road and vehicle.",
	"If you end up on your roof, {reset} puts you back on the road.",
	"Set up a steering wheel from the main menu before your first drive with it.",
]

var start := -1
var is_track := false
var progress := 0.0 # what has been done; the sun eases towards it
var vehicle := ""
var stage := ""
var _shown := 0.0
var _time := 0.0
var _tip := ""
var _line := UiHorizon.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 50
	_tip = TIPS[randi() % TIPS.size()]
	for name: String in Controls.KEYS:
		_tip = _tip.replace("{%s}" % name, Controls.key_text(name).get_slice(" or ", 0))
	_line.spread = 1.6
	add_child(_line)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	_line.position = Vector2(0, size.y - 150.0 - 20.0)
	_line.size = Vector2(size.x, 40.0)


func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	_time += dt
	# Never back, never in jumps.
	_shown = minf(maxf(_shown, lerpf(_shown, progress, 1.0 - exp(-dt * 4.0))), _shown + dt * 0.55)
	_line.go(lerpf(size.x * 0.03, size.x * 0.97, _shown), true)
	queue_redraw()


## Waits until the sun has caught up with what has been done.
func arrived() -> void:
	while _shown < 0.985:
		await get_tree().process_frame


## Goes away over a moment, showing the road.
func finish() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := create_tween()
	t.tween_property(self, "modulate:a", 0.0, 0.7).set_trans(Tween.TRANS_SINE)
	t.tween_callback(queue_free)


func _draw() -> void:
	var full := Rect2(Vector2.ZERO, size)
	draw_rect(full, UiKit.INK)
	var pic := UiPictures.named("track") if is_track else UiPictures.place(start)
	UiPictures.cover(self, pic, full, Color(0.95, 0.95, 0.95), 1.03 + minf(_time * 0.006, 0.06))
	# Words sit on a dark foot; the picture fades into it.
	var y := size.y - 150.0
	var steps := PackedVector2Array([Vector2(0, y - 330.0), Vector2(size.x, y - 330.0), Vector2(size.x, y), Vector2(0, y)])
	draw_polygon(steps, PackedColorArray([Color(UiKit.INK, 0.0), Color(UiKit.INK, 0.0), Color(UiKit.INK, 0.88), Color(UiKit.INK, 0.88)]))
	draw_rect(Rect2(0, y, size.x, size.y - y), Color(UiKit.INK, 0.93))
	var x := maxf(UiScreen.EDGE, (size.x - UiScreen.WIDEST) * 0.5)
	var info: Array = UiPictures.PLACES.get(start, UiPictures.PLACES[-1])
	var name: String = "PROVING GROUND" if is_track else info[1]
	UiKit.write(self, "wide", Vector2(x - 3.0, y - UiKit.px(118.0)), name, UiKit.fs(68), UiKit.TEXT)
	var line := "Flat, dry and empty. Find out what the car does." if is_track else String(info[2])
	UiKit.write(self, "body", Vector2(x, y - UiKit.px(42.0)), line, UiKit.fs(18), Color(UiKit.TEXT, 0.85))
	if vehicle != "":
		var card := VehicleSpecs.card(vehicle)
		var n := "%s %s" % [card["make"], card["model"]]
		var w := UiKit.text_width("bold", n, UiKit.fs(18))
		UiKit.write_mid(self, "bold", size.x - x - w, y - UiKit.px(32.0), n, UiKit.fs(18), UiKit.TEXT)
		UiKit.draw_badge(self, Vector2(size.x - x - w - 88.0, y - UiKit.px(32.0) - 11.0), card["class"], int(card["rating"]), 23.0)
	UiIcons.draw(self, "route", Vector2(x + 13.0, y + 62.0), 26.0, UiKit.ACCENT)
	draw_multiline_string(UiKit.font("body"), Vector2(x + 44.0, y + 68.0), _tip, HORIZONTAL_ALIGNMENT_LEFT, size.x - x * 2.0 - 330.0, UiKit.fs(18), 2, UiKit.TEXT)
	UiKit.write_mid(self, "num_wide", size.x - x - 200.0, y + 60.0, "%d%%" % int(round(_shown * 100.0)), UiKit.fs(40), UiKit.TEXT, HORIZONTAL_ALIGNMENT_RIGHT, 200.0)
	UiKit.write_mid(self, "bold", size.x - x - 400.0, y + 100.0, stage, UiKit.fs(13), UiKit.DIM, HORIZONTAL_ALIGNMENT_RIGHT, 400.0)
