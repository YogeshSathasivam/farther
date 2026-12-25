class_name MenuArrow
extends Node
## The mouse arrow of the menus: an arrow head with a road running to its tip, in the game's own colours,
## and the same one lit up over anything that can be pressed. Drawn afresh for the fineness of the screen.
## Pointer decides when it is on the screen; UiNav puts it away while keys, a gamepad or a wheel are used.

const SIZE := 34.0 # points across the picture
const SPOT := Vector2(7.0, 7.0) # the tip
const TURN := -0.56
## The head upright, tip at nothing: tip, right wing, notch, left wing.
const HEAD: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(8.6, 22.0), Vector2(0.0, 17.4), Vector2(-8.6, 22.0)]

## Dashes along its middle: from, to, half the width at each.
const DASHES: Array[Vector4] = [Vector4(18.0, 13.4, 1.25, 0.95), Vector4(11.0, 7.8, 0.85, 0.6)]

static var _scale := 0.0
static var _art := {} # "plain", "lit", "down" -> Texture2D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	dress()
	get_window().dpi_changed.connect(dress)
	get_window().size_changed.connect(dress)


## Dots to a point on the screen the window is on.
func _fineness() -> float:
	if OS.get_name() == "macOS":
		return DisplayServer.screen_get_max_scale()
	return clampf(snappedf(DisplayServer.screen_get_dpi(get_window().current_screen) / 96.0, 0.25), 1.0, 3.0)


func dress() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var fine := _fineness()
	if is_equal_approx(fine, _scale):
		return
	_scale = fine
	for look: String in ["plain", "lit", "down"]:
		_art[look] = picture(look, fine)
	_give("lit")


func _give(hand: String) -> void:
	var to_a_point := 1.0
	if OS.get_name() == "macOS" and _scale > 1.0:
		if SharpCursor.set_dots_per_point(_scale):
			to_a_point = _scale
		else: # plain size, a little soft
			for look: String in ["plain", "lit", "down"]:
				_art[look] = picture(look, 1.0)
			_scale = 1.0
	Pointer.set_cursor_art(_art["plain"], _art[hand], SPOT * _scale, SPOT * _scale)
	if to_a_point > 1.0:
		SharpCursor.set_dots_per_point(1.0)


func _input(event: InputEvent) -> void:
	# It gives a little under the finger.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not _art.is_empty() and Pointer.me != null and Pointer.me.use == Pointer.Use.SHOWN:
		_give("down" if event.pressed else "lit")


static func picture(look: String, scale: float) -> Texture2D:
	var img := Image.new()
	if img.load_svg_from_string(drawing(look), scale) != OK:
		return null
	return ImageTexture.create_from_image(img)


## The arrow as an SVG picture.
static func drawing(look: String) -> String:
	var k := 0.9 if look == "down" else 1.0
	var pts := ""
	for p in HEAD:
		var q := SPOT + (p * k).rotated(TURN)
		pts += "%.2f,%.2f " % [q.x, q.y]
	var fill: String = {"plain": "#f6f3ed", "lit": "#ff8b29", "down": "#ffc96b"}[look]
	# The middle line of the road, going off to the tip as in the name of the game.
	var road := ""
	for dash in DASHES:
		var line := ""
		for p: Vector2 in [Vector2(-dash.z, dash.x), Vector2(dash.z, dash.x), Vector2(dash.w, dash.y), Vector2(-dash.w, dash.y)]:
			var q := SPOT + (p * k).rotated(TURN)
			line += "%.2f,%.2f " % [q.x, q.y]
		road += '<polygon points="%s" fill="#06070a"/>' % line
	return '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d"><polygon points="%s" fill="#06070a" stroke="#06070a" stroke-width="3.4" stroke-linejoin="round"/><polygon points="%s" fill="%s"/>%s</svg>' % [SIZE, SIZE, SIZE, SIZE, pts, pts, fill, road]
