class_name UiScreen
extends Control
## What every menu screen shares: it fills the window, slides in, can be left with the
## back button, and shows which button does what along the bottom.

signal closed

const EDGE := 72.0
const WIDEST := 1900.0

var hints := UiHints.new()
var content := Control.new() # everything that slides; inside the margins
var leaving := false
var _slide := Vector2(0, 18)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(content)
	hints.align_right = true
	add_child(hints)
	resized.connect(_layout)
	_layout()
	_build()
	_layout()
	_arrive()


## For screens to fill in: what is behind, what is on it, and where things go.
func _backdrop() -> void:
	pass


func _build() -> void:
	pass


func _place() -> void:
	pass


## The margins, wider on very wide screens so nothing sits far out at the sides.
func edge() -> float:
	return maxf(EDGE, (size.x - WIDEST) * 0.5)


func _layout() -> void:
	content.position = Vector2(edge(), 44.0)
	content.size = Vector2(size.x - edge() * 2.0, size.y - 44.0 - 64.0)
	hints.position = Vector2(edge(), size.y - 54.0)
	hints.size = Vector2(size.x - edge() * 2.0, UiKit.px(30))
	_place()


func _arrive() -> void:
	modulate.a = 0.0
	var home := content.position
	content.position = home + _slide
	var t := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	t.tween_property(self, "modulate:a", 1.0, 0.22)
	t.tween_property(content, "position", home, 0.34)


## Goes away with a short fade, then tells whoever opened it.
func close() -> void:
	if leaving:
		return
	leaving = true
	Settings.save()
	vanish()
	closed.emit()


func vanish() -> void:
	leaving = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	var f := get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if f != null and is_ancestor_of(f):
		f.release_focus()
	for c: Control in find_children("*", "Control", true, false):
		c.focus_mode = Control.FOCUS_NONE
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var t := create_tween()
	t.tween_property(self, "modulate:a", 0.0, 0.14)
	t.tween_callback(queue_free)


func back() -> void:
	UiKit.sound("back")
	close()


## Screens handle their own buttons here; true means it was used.
func _button(_event: InputEvent) -> bool:
	return false


func _input(event: InputEvent) -> void:
	if leaving or not is_visible_in_tree():
		return
	if _button(event):
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back()
