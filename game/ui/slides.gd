class_name Slides
extends Control
## The pictures behind the title and the main menu: photographs taken in the game itself
## (tools/art/make_title_pictures.sh), one after another with a slow cross-fade. Each is read and scaled to the
## window on a thread, and only the one on show and the next are kept. Between two fades nothing is drawn at all.

const FOLDER := "res://assets/ui/title/"
const STAY := 9.0 # seconds
const FADE := 2.4

## The first picture is there.
var ready_to_show := false
var _order: PackedStringArray = []
var _at := 0
var _front := TextureRect.new()
var _over := TextureRect.new() # the next one, while it fades in
var _soft: Texture2D # of the picture on show, for the pages
var _next: Array = [] # [picture, its soft version] waiting for its turn
var _clock := Timer.new()
var _task := -1
var _result: Array = [] # filled by the thread
var _due := false
var _fading := false
var _held := false # a page is open over it


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for r: TextureRect in [_front, _over]:
		r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(r)
	_over.modulate.a = 0.0
	_clock.one_shot = true
	_clock.timeout.connect(func() -> void:
		_due = true
		_turn())
	add_child(_clock)
	for file in ResourceLoader.list_directory(FOLDER):
		if file.get_extension() == "webp":
			_order.append(FOLDER + file)
	var list := Array(_order)
	list.shuffle()
	_order = PackedStringArray(list)
	if Args.has("slide"): # --slide=coast begins with that one
		var first := FOLDER + Args.text("slide") + ".webp"
		if first in _order:
			_order.remove_at(_order.find(first))
			_order.insert(0, first)
	_read()


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


## While a page is open the picture behind stays as it is, and is not drawn: the page has a soft one of its own.
func hold(on: bool) -> void:
	_held = on
	visible = not on
	Still.picture = _soft
	if not on:
		_turn()


func _read() -> void:
	if _order.is_empty():
		ready_to_show = true
		return
	_result = []
	_task = WorkerThreadPool.add_task(_fetch.bind(_order[_at % _order.size()], get_window().size, _result))
	_at += 1
	set_process(true)


## On a thread. The files are far larger than most windows, so that they are sharp in every one.
static func _fetch(path: String, window: Vector2i, into: Array) -> void:
	var img := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Image
	if img == null:
		return
	var k := maxf(float(window.x) / img.get_width(), float(window.y) / img.get_height())
	if k < 0.97:
		img.resize(ceili(img.get_width() * k), ceili(img.get_height() * k), Image.INTERPOLATE_LANCZOS)
	img.convert(Image.FORMAT_RGBA8)
	into.append(img)
	into.append(Still.soften(img.duplicate() as Image))


func _process(_dt: float) -> void:
	if _task < 0:
		set_process(false)
		return
	if _fading or not WorkerThreadPool.is_task_completed(_task):
		return
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	set_process(false)
	if _result.size() < 2:
		ready_to_show = true
		return
	_next = [ImageTexture.create_from_image(_result[0]), ImageTexture.create_from_image(_result[1])]
	_result = []
	if not ready_to_show:
		_front.texture = _next[0]
		_soft = _next[1]
		_next = []
		Still.picture = _soft
		ready_to_show = true
		_clock.start(STAY)
		_read()
	else:
		_turn()


## Goes on to the next picture when it is time, it is there, and somebody is looking.
func _turn() -> void:
	if not _due or _next.is_empty() or _fading or _held:
		return
	_due = false
	_fading = true
	_over.texture = _next[0]
	var soft: Texture2D = _next[1]
	_next = []
	var t := create_tween()
	t.tween_property(_over, "modulate:a", 1.0, FADE).set_trans(Tween.TRANS_SINE)
	await t.finished
	_front.texture = _over.texture
	_over.texture = null
	_over.modulate.a = 0.0
	_soft = soft
	if not _held:
		Still.picture = _soft
	_fading = false
	_clock.start(STAY)
	if _order.size() > 1:
		_read()
