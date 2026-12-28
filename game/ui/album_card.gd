class_name AlbumCard
extends CanvasLayer
## The new page shown for a few seconds when a place has been found.

const STAY := 7.0

var page: Dictionary = {}
var picture: Texture2D
var _face := Control.new()
var _age := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_face.draw.connect(_draw_card)
	add_child(_face)


func _process(dt: float) -> void:
	visible = not get_tree().paused # nothing of it in photo mode or behind a menu
	if get_tree().paused:
		return
	_age += dt
	if _age > STAY:
		queue_free()
	_face.queue_redraw()


func _draw_card() -> void:
	var come := smoothstep(0.0, 0.45, _age) * (1.0 - smoothstep(STAY - 0.5, STAY, _age))
	var w := UiKit.px(330.0)
	var h := w * 9.0 / 16.0
	var foot := UiKit.px(74.0)
	var at := Vector2(_face.size.x - (w + 36.0) * come, _face.size.y * 0.2)
	_face.draw_rect(Rect2(at - Vector2(7, 7), Vector2(w + 14.0, h + foot + 14.0)), Color(0, 0, 0, 0.3))
	_face.draw_rect(Rect2(at - Vector2(5, 5), Vector2(w + 10.0, h + foot + 10.0)), UiKit.PLATE)
	if picture != null:
		UiPictures.cover(_face, picture, Rect2(at, Vector2(w, h)), Color.WHITE, 1.0)
	else:
		_face.draw_rect(Rect2(at, Vector2(w, h)), Color(UiKit.INK, 0.85))
	var y := at.y + h
	var fs := UiKit.fs(19)
	while fs > 10 and UiKit.text_width("wide", String(page["name"]), fs) > w - 14.0:
		fs -= 1
	UiKit.write_mid(_face, "wide", at.x + 6.0, y + foot * 0.32, String(page["name"]), fs, UiKit.INK)
	UiKit.write_mid(_face, "strong", at.x + 6.0, y + foot * 0.72, "%s, added to the album" % Album.kind_name(int(page["kind"])), UiKit.fs(13), Color(UiKit.INK, 0.72))
