class_name CloudDome
extends Node
## Keeps a picture of all the clouds in the sky, for the sky shader to show.
## One small tile is drawn each frame. When a picture is complete the sky fades
## over to it from the one before, and the next is begun.

const TILES := 8 # each way

var sky: ShaderMaterial
var _views: Array[SubViewport] = []
var _rects: Array[ColorRect] = []
var _shifts: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
var _values: Dictionary = {}
var _size := 1536
var _writer := 0
var _tile := 0
var _whole := 3 # pictures still to be drawn in one go, after a jump in time or weather
var _made := {} # sun, cover and darkness when the current picture was begun
var _asked := false # something is to be drawn that no picture on the screen has drawn yet


func setup(sky_material: ShaderMaterial, textures: Dictionary) -> void:
	sky = sky_material
	process_mode = Node.PROCESS_MODE_ALWAYS # in photo mode the hour can change while the world stands still
	RenderingServer.frame_post_draw.connect(func() -> void: _asked = false)
	for i in 3:
		var view := SubViewport.new()
		view.disable_3d = true
		view.use_hdr_2d = true
		view.transparent_bg = true
		view.size = Vector2i(_size, _size)
		view.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var rect := ColorRect.new()
		var m := ShaderMaterial.new()
		m.shader = load("res://game/shaders/cloud_dome.gdshader")
		for key: String in textures:
			m.set_shader_parameter(key, textures[key])
		rect.material = m
		view.add_child(rect)
		add_child(view)
		_views.append(view)
		_rects.append(rect)
	_show(0, 0)


func set_quality(size: int, steps: int) -> void:
	for i in 3:
		(_rects[i].material as ShaderMaterial).set_shader_parameter("cloud_steps", steps)
	if size != _size:
		_size = size
		for v in _views:
			v.size = Vector2i(size, size)
		_whole = 1
		_tile = 0


## The same values the sky shader is given. A picture keeps those it was begun with.
func set_value(key: String, value: Variant) -> void:
	_values[key] = value


func _show(new: int, old: int) -> void:
	sky.set_shader_parameter("dome_new", _views[new].get_texture())
	sky.set_shader_parameter("dome_old", _views[old].get_texture())
	sky.set_shader_parameter("dome_new_shift", _shifts[new])
	sky.set_shader_parameter("dome_old_shift", _shifts[old])


## Whether the light or the weather is another than the clouds were last drawn for, by more than time alone makes it.
func _jumped(turn: float, change: float) -> bool:
	if _made.is_empty():
		return false
	return (_made["sun"] as Vector3).angle_to(_values["sun_dir"]) > turn or absf(float(_made["cover"]) - float(_values["cloud_cover"])) > change or absf(float(_made["dark"]) - float(_values["cloud_dark"])) > change


func _process(_dt: float) -> void:
	if _values.is_empty():
		return
	var still := get_tree().paused
	if _whole == 0 and _jumped(0.002 if still else 0.05, 0.08):
		_whole = 1
		_tile = 0
	elif _asked:
		return # a covered or hidden window draws nothing: going on would leave a hole that shows clouds of an earlier hour
	elif still and _whole == 0:
		return
	_asked = true
	var rect := _rects[_writer]
	if _tile == 0:
		var m: ShaderMaterial = rect.material
		for key: String in _values:
			m.set_shader_parameter(key, _values[key])
		_shifts[_writer] = _values["cloud_shift"]
		_made = {"sun": _values["sun_dir"], "cover": _values["cloud_cover"], "dark": _values["cloud_dark"]}
	var count := TILES * TILES
	if _whole > 0:
		# All at once, and shown without a fade.
		rect.position = Vector2.ZERO
		rect.size = Vector2(_size, _size)
		_views[_writer].render_target_update_mode = SubViewport.UPDATE_ONCE
		_whole -= 1
		_show(_writer, _writer)
		sky.set_shader_parameter("dome_fade", 1.0)
		_writer = (_writer + 1) % 3
		return
	if _tile < count:
		var side := float(_size) / TILES
		rect.position = Vector2(_tile % TILES, _tile / TILES) * side
		rect.size = Vector2(side, side)
		_views[_writer].render_target_update_mode = SubViewport.UPDATE_ONCE
		sky.set_shader_parameter("dome_fade", float(_tile + 1) / count)
		_tile += 1
	else:
		_show(_writer, (_writer + 2) % 3)
		sky.set_shader_parameter("dome_fade", 0.0)
		_writer = (_writer + 1) % 3
		_tile = 0
