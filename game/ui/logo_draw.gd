class_name LogoDraw
extends TextureRect
## The logo, drawn from nothing: set t from 0 to 1. It keeps no time of its own, so a slow frame does no harm,
## and at 1 it looks exactly like logo.svg (the material is taken off).

var t := 1.0:
	set(value):
		t = clampf(value, 0.0, 1.0)
		if t >= 1.0:
			material = null
			return
		if material == null:
			material = _ink
		_ink.set_shader_parameter("t", t)

var _ink := ShaderMaterial.new()


func _init() -> void:
	_ink.shader = load("res://game/ui/logo_draw.gdshader")
	_ink.set_shader_parameter("when", load("res://assets/ui/logo_when.png"))
	texture = load("res://assets/ui/logo.svg")
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
