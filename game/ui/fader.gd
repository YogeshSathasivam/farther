class_name Fader
extends CanvasLayer
## A moment of black over everything, to hide a jump: back on the road, another vehicle, another place.

var _rect := ColorRect.new()
var _tween: Tween


func _ready() -> void:
	layer = 9 # over the drive and its display, under the menus
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)


func dark() -> bool:
	return _rect.color.a > 0.0


func _to(a: float, seconds: float) -> void:
	if _tween != null:
		_tween.kill()
	_tween = create_tween().set_trans(Tween.TRANS_SINE)
	_tween.tween_property(_rect, "color:a", a, seconds)
	await _tween.finished


## Down to black.
func close(seconds: float = 0.14) -> void:
	await _to(1.0, seconds)
	# The black picture has to be on the screen before anything behind it changes.
	await get_tree().process_frame


## Up again.
func open(seconds: float = 0.28) -> void:
	await _to(0.0, seconds)


## Black, the work, a few frames for the picture to come right, and up again.
func over(work: Callable, frames: int = 4) -> void:
	await close()
	await work.call()
	for i in frames:
		await get_tree().process_frame
	open()
