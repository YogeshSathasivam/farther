class_name Fader
extends CanvasLayer
## A moment of black over everything, to hide a jump: back on the road, another vehicle, another place.

var _rect := ColorRect.new()
var _tween: Tween
var _words := Control.new() # comes when the dark lasts, so that nobody thinks the game has stopped
var _since := 0 # when it became dark


func _ready() -> void:
	layer = 9 # over the drive and its display, under the menus
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rect.color = Color(0.0, 0.0, 0.0, 0.0)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_rect)
	_words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_words.draw.connect(_draw_words)
	_words.visible = false
	add_child(_words)
	set_process(false)


func _process(_dt: float) -> void:
	_words.visible = _rect.color.a > 0.98 and Time.get_ticks_msec() - _since > 1500
	if _words.visible:
		_words.queue_redraw()


func _draw_words() -> void:
	var t := (Time.get_ticks_msec() - _since) / 1000.0
	var a := smoothstep(1.5, 2.2, t)
	var s := _words.size
	UiKit.write_mid(_words, "strong", 0.0, s.y * 0.5, "On the way there", UiKit.fs(22), Color(UiKit.TEXT, a), HORIZONTAL_ALIGNMENT_CENTER, s.x)
	for i in 3:
		var glow := pow(maxf(sin(t * 4.2 - i * 0.8), 0.0), 2.0)
		_words.draw_circle(Vector2(s.x * 0.5 + (i - 1) * 18.0, s.y * 0.5 + UiKit.px(40.0)), 3.6 + glow * 1.6, Color(UiKit.ACCENT, a * (0.25 + 0.75 * glow)))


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
	_since = Time.get_ticks_msec()
	set_process(true)
	await _to(1.0, seconds)
	# The black picture has to be on the screen before anything behind it changes.
	await get_tree().process_frame


## Up again.
func open(seconds: float = 0.28) -> void:
	set_process(false)
	_words.visible = false
	await _to(0.0, seconds)


## Black, the work, a few frames for the picture to come right, and up again.
func over(work: Callable, frames: int = 4) -> void:
	await close()
	await work.call()
	for i in frames:
		await get_tree().process_frame
	open()
