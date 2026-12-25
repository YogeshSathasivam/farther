class_name LoadingScreen
extends Control
## Between the menu and the road: a photograph of the kind of place the drive starts in, drifting slowly,
## a tip, and the sun moving along the horizon as the world is made ready.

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
	"In the career {use} takes a job, opens the doors and calls for help. Hold it to say no, or to fill up.",
	"Backing up with a trailer: turn the wheel the wrong way first, and only a little.",
	"Passengers like it smooth. Brake early, and they tip better.",
	"Let autodrive do the work and you get half the pay.",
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
var _logo: Texture2D = load("res://assets/ui/logo.svg") # kept: a picture nobody holds is drawn as a white box
var _words := 0.0 # they come in a moment after the picture
var _drift := 1.0 # which way the picture moves
const FOOT := 168.0


func logo_rect() -> Rect2:
	return Rect2(Vector2(maxf(UiScreen.EDGE, (size.x - UiScreen.WIDEST) * 0.5), 46.0), UiKit.logo_size(MainMenu.LOGO_BOX))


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
	_drift = 1.0 if randf() < 0.5 else -1.0
	add_child(_line)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	_line.position = Vector2(0, size.y - FOOT - 20.0)
	_line.size = Vector2(size.x, 40.0)


func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	_time += dt
	_words = minf(_words + dt * 1.6, 1.0)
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
	# Sideways and a little nearer, slowing but never standing still.
	var gone := 1.0 - exp(-_time / 16.0)
	UiPictures.cover(self, pic, full, Color.WHITE, 1.08 + 0.07 * gone, _drift * (0.75 - 1.5 * gone))
	# The words stand on the dark the picture fades into, as in the menu.
	var y := size.y - FOOT
	_dusk(Rect2(0.0, y - 330.0, size.x, 330.0), 0.0, 0.72)
	_dusk(Rect2(0.0, y, size.x, FOOT), 0.72, 0.94)
	_dusk(Rect2(0.0, 0.0, size.x, 190.0), 0.55, 0.0)
	var e := smoothstep(0.0, 1.0, _words)
	var ink := Color(UiKit.TEXT, e)
	var x := maxf(UiScreen.EDGE, (size.x - UiScreen.WIDEST) * 0.5)
	draw_texture_rect(_logo, logo_rect(), false, Color(1, 1, 1, e))
	var info: Array = UiPictures.PLACES.get(start, UiPictures.PLACES[-1])
	var name: String = "PROVING GROUND" if is_track else info[1]
	var line := "Flat, dry and empty. Find out what the car does." if is_track else String(info[2])
	var card := {}
	var car := ""
	var car_w := 0.0
	if vehicle != "":
		card = VehicleSpecs.card(vehicle)
		car = "%s %s" % [card["make"], card["model"]]
		car_w = UiKit.text_width("bold", car, UiKit.fs(18)) + 88.0
	var fs := UiKit.fs(68)
	while fs > 24 and UiKit.text_width("wide", name, fs) > size.x - x * 2.0:
		fs -= 2
	var slide := (1.0 - e) * 18.0
	UiKit.write(self, "wide", Vector2(x - 3.0 - slide, y - UiKit.px(52.0) - fs * 1.02), name, fs, ink)
	UiKit.write(self, "body", Vector2(x - slide, y - UiKit.px(44.0)), line, UiKit.fs(18), Color(UiKit.TEXT, 0.88 * e))
	if car != "" and UiKit.text_width("body", line, UiKit.fs(18)) + car_w + 40.0 < size.x - x * 2.0:
		UiKit.write_mid(self, "bold", size.x - x - car_w + 88.0, y - UiKit.px(32.0), car, UiKit.fs(18), ink)
		UiKit.draw_badge(self, Vector2(size.x - x - car_w, y - UiKit.px(32.0) - 11.0), card["class"], int(card["rating"]), 23.0)
	UiIcons.draw(self, "route", Vector2(x + 13.0, y + 68.0), 26.0, Color(UiKit.ACCENT, e))
	draw_multiline_string(UiKit.font("body"), Vector2(x + 44.0, y + 74.0), _tip, HORIZONTAL_ALIGNMENT_LEFT, size.x - x * 2.0 - 330.0, UiKit.fs(18), 2, ink)
	UiKit.write_mid(self, "num_wide", size.x - x - 200.0, y + 64.0, "%d%%" % int(round(_shown * 100.0)), UiKit.fs(40), ink, HORIZONTAL_ALIGNMENT_RIGHT, 200.0)
	UiKit.write_mid(self, "bold", size.x - x - 400.0, y + 106.0, stage, UiKit.fs(14), Color(UiKit.TEXT, 0.72 * e), HORIZONTAL_ALIGNMENT_RIGHT, 400.0)


## A band of the dark, getting deeper or lighter downwards.
func _dusk(r: Rect2, above: float, below: float) -> void:
	var a := Color(UiKit.INK, above)
	var b := Color(UiKit.INK, below)
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]), PackedColorArray([a, a, b, b]))
