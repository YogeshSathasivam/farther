class_name Pointer
extends Node
## Owns the mouse. While someone is driving it is hidden and kept inside the game, and moving it looks round.
## In menus, on the map, in photo mode and whenever the game is not in front, it is free and shown as the
## game's own arrow, never the system's. Nothing else in the game may set the mouse mode.
##
## main.gd says when someone is driving, through `driving`. Everything else is worked out here every frame, so
## no way in or out of a drive can leave the mouse in the wrong state.

enum Use { SHOWN, HIDDEN, LOOK }

static var me: Pointer
## Set by the menus when keys, a gamepad or a wheel are being used: the arrow is not shown until the mouse moves.
static var put_away := false

## Says whether someone is driving at this moment, with no menu or screen in the way.
var driving: Callable
## What the mouse is being used for now.
var use := Use.SHOWN

static var _arrow: Texture2D
static var _hand: Texture2D
static var _arrow_spot := Vector2.ZERO
static var _hand_spot := Vector2.ZERO

var _settle := 0 # frames to wait after taking the mouse: the first movement can be a leap


func _init() -> void:
	me = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -90


func _ready() -> void:
	if _arrow == null:
		set_cursor_art(_plain_arrow(), null, Vector2(2.0, 2.0))
	else:
		_dress()


func _exit_tree() -> void:
	if me == self:
		me = null
	if may_touch():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## The arrow for the menus, and a second shape for things that can be clicked (the arrow again if null).
## The spots are the points of each that do the clicking, in pixels.
static func set_cursor_art(arrow: Texture2D, hand: Texture2D = null, arrow_spot: Vector2 = Vector2.ZERO, hand_spot: Vector2 = Vector2.ZERO) -> void:
	_arrow = arrow
	_hand = hand if hand != null else arrow
	_arrow_spot = arrow_spot
	_hand_spot = hand_spot if hand != null else arrow_spot
	_dress()


static func _dress() -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.set_custom_mouse_cursor(_arrow, Input.CURSOR_ARROW, _arrow_spot)
	Input.set_custom_mouse_cursor(_hand, Input.CURSOR_POINTING_HAND, _hand_spot)


## False in every kind of automated run. Those must never take the mouse from whoever is using the computer.
static func may_touch() -> bool:
	if DisplayServer.get_name() == "headless" or Settings.sandbox:
		return false
	for o: String in ["quit", "shots", "bench", "no-mouse"]:
		if Args.has(o):
			return false
	return true


## True while moving the mouse should turn the view.
static func looking() -> bool:
	return me != null and me.use == Use.LOOK and me._settle <= 0


## What the mouse should be doing.
static func wanted(is_driving: bool, in_front: bool, is_put_away: bool) -> Use:
	if is_driving and in_front:
		return Use.LOOK
	return Use.HIDDEN if is_put_away and in_front else Use.SHOWN


func _process(_dt: float) -> void:
	_settle -= 1
	var on_road: bool = driving.is_valid() and bool(driving.call())
	var in_front := DisplayServer.get_name() == "headless" or get_window().has_focus()
	take(wanted(on_road, in_front, put_away))


## Puts the mouse to a use. Only ever touches the real mouse when a person is playing.
func take(to: Use) -> void:
	if to != use:
		use = to
		if to == Use.LOOK:
			_settle = 3
	if not may_touch():
		return
	var mode := Input.MOUSE_MODE_VISIBLE
	match to:
		Use.LOOK: mode = Input.MOUSE_MODE_CAPTURED
		Use.HIDDEN: mode = Input.MOUSE_MODE_HIDDEN
	if Input.mouse_mode != mode:
		Input.mouse_mode = mode


## A simple arrow until the menus bring their own.
static func _plain_arrow() -> Texture2D:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="28" height="32"><path d="M2 2 L2 25 L8.5 19.5 L13 29 L17.5 27 L13.2 17.8 L21.5 17.2 Z" fill="#f4f1ea" stroke="#14181c" stroke-width="2" stroke-linejoin="round"/></svg>'
	var img := Image.new()
	if img.load_svg_from_string(svg) != OK:
		return null
	return ImageTexture.create_from_image(img)
