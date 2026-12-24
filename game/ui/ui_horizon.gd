class_name UiHorizon
extends Control
## The game's signature: a thin horizon with a low sun on it. The sun travels to whatever
## is chosen, or along the line as something loads.

var spread := 1.0 # how far the light reaches along the line
var _x := -1.0
var _want := 0.0
var _speed := 0.0

static var _halo: GradientTexture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _halo == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.16, 0.45, 1.0])
		g.colors = PackedColorArray([Color(1.0, 0.9, 0.7, 1.0), Color(1.0, 0.6, 0.22, 0.55), Color(1.0, 0.42, 0.12, 0.14), Color(1.0, 0.3, 0.1, 0.0)])
		_halo = GradientTexture2D.new()
		_halo.gradient = g
		_halo.fill = GradientTexture2D.FILL_RADIAL
		_halo.fill_from = Vector2(0.5, 0.5)
		_halo.fill_to = Vector2(1.0, 0.5)
		_halo.width = 256
		_halo.height = 256


## Sends the sun to a place along the line, in this control's own units.
func go(x: float, at_once: bool = false) -> void:
	_want = x
	if at_once or _x < 0.0:
		_x = x
		_speed = 0.0
	set_process(true)
	queue_redraw()


func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	_speed += ((_want - _x) * 190.0 - _speed * 26.0) * dt
	_x += _speed * dt
	if absf(_want - _x) < 0.2 and absf(_speed) < 1.0:
		_x = _want
		set_process(false)
	queue_redraw()


func _draw() -> void:
	var y := size.y * 0.5
	draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.22), 1.0)
	if _x < 0.0:
		return
	var reach := 330.0 * spread
	var pts := PackedVector2Array([Vector2(_x - reach, y), Vector2(_x - reach * 0.25, y), Vector2(_x, y), Vector2(_x + reach * 0.25, y), Vector2(_x + reach, y)])
	var warm := UiKit.ACCENT
	draw_polyline_colors(pts, PackedColorArray([Color(warm, 0.0), Color(warm, 0.75), Color(1.0, 0.93, 0.8, 1.0), Color(warm, 0.75), Color(warm, 0.0)]), 2.5)
	draw_texture_rect(_halo, Rect2(Vector2(_x - 150.0 * spread, y - 17.0), Vector2(300.0 * spread, 34.0)), false, Color(1, 1, 1, 0.75))
	draw_texture_rect(_halo, Rect2(Vector2(_x - 26.0, y - 26.0), Vector2(52.0, 52.0)), false, Color(1, 1, 1, 0.8))
	draw_circle(Vector2(_x, y), 4.0, Color(1.0, 0.96, 0.88), true, -1.0, true)
