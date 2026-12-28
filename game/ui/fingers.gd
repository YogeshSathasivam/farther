extends Node
## Two fingers on a trackpad, put right once for every screen, before anything else sees them (autoload "Fingers").
## Screens and lists then get each movement once, in points of the interface: a list moves as far as the fingers.
##
## Godot 4.8 hands every gesture on twice, one right after the other (Input::_parse_input_event_impl calls the window
## for gestures and then again for all events), and passes on the points of macOS as they are.

const REST := 0.2 # seconds without movement after which the fingers have let go of a list

var _first: Array = [] # the last gesture that was no echo, until its echo has come
var _list: ScrollContainer
var _rested := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)


func _input(event: InputEvent) -> void:
	if not event is InputEventGesture:
		return
	if _is_echo(event):
		get_viewport().set_input_as_handled()
	elif event is InputEventPanGesture:
		event.delta *= point()
		_hold(get_viewport().gui_get_hovered_control())


## Points of the interface in a point of the system: twice as fine on a Retina screen, and then the stretch of the
## interface.
func point() -> float:
	var fine := 1.0 if DisplayServer.get_name() == "headless" else DisplayServer.screen_get_max_scale()
	return fine / maxf(get_viewport().get_final_transform().get_scale().x, 0.01)


## Fingers may well send the same twice themselves: that comes as four, of which two are kept.
func _is_echo(event: InputEventGesture) -> bool:
	var what: Variant = (event as InputEventPanGesture).delta if event is InputEventPanGesture else (event as InputEventMagnifyGesture).factor
	var now := [Engine.get_process_frames(), event.position, what]
	if now == _first:
		_first = []
		return true
	_first = now
	return false


## A list that slides along under the pointer chooses line after line, and would jump to show each of them whole.
## While fingers move it, it does not.
func _hold(at: Node) -> void:
	while at != null and not at is ScrollContainer:
		at = at.get_parent()
	if at != _list:
		_let_go()
	if _list == null and at != null and (at as ScrollContainer).follow_focus:
		_list = at
		_list.follow_focus = false
	_rested = 0.0
	set_process(_list != null)


func _let_go() -> void:
	if is_instance_valid(_list):
		_list.follow_focus = true
	_list = null
	set_process(false)


func _process(dt: float) -> void:
	_rested += dt
	if _rested > REST:
		_let_go()
