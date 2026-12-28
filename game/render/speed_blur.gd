class_name SpeedBlur
extends CompositorEffect
## Motion blur at speed: smears the picture outward from the middle of the screen,
## leaving the middle, where the road ahead is, and the player's own car sharp. Runs on the
## finished 3D picture, after rain and glass, before it is scaled up.

const CODE := """
#version 450
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict writeonly image2D target;
layout(set = 0, binding = 1) uniform sampler2D source;
layout(push_constant, std430) uniform Params {
	vec2 size;
	vec2 centre;
	float strength;
	float mode;
	vec2 pad;
	vec4 car; // left, top, right, bottom on the screen
} params;

// 0 on the player's own car, 1 well beside it.
float beside_car(vec2 uv) {
	vec2 out_by = max(max(params.car.xy - uv, uv - params.car.zw), vec2(0.0));
	return smoothstep(0.0, 0.05, max(out_by.x, out_by.y));
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	if (at.x >= int(params.size.x) || at.y >= int(params.size.y)) {
		return;
	}
	vec2 uv = (vec2(at) + 0.5) / params.size;
	if (params.mode < 0.5) {
		imageStore(target, at, textureLod(source, uv, 0.0));
		return;
	}
	vec2 d = uv - params.centre;
	float r = length(d * vec2(params.size.x / params.size.y, 1.0));
	float amount = params.strength * smoothstep(0.42, 1.0, r) * beside_car(uv);
	if (amount < 0.0015) {
		return;
	}
	float jitter = fract(52.9829189 * fract(dot(vec2(at), vec2(0.06711056, 0.00583715))));
	vec4 sum = vec4(textureLod(source, uv, 0.0).rgb, 1.0) * 0.001;
	for (int i = 0; i < 8; i++) {
		float t = (float(i) + jitter) / 8.0;
		vec2 from = uv - d * amount * t;
		sum += vec4(textureLod(source, from, 0.0).rgb, 1.0) * beside_car(from); // or the car would leave a trail
	}
	imageStore(target, at, vec4(sum.rgb / sum.a, 1.0));
}
"""

var strength := 0.0 # how far the edges smear, as a share of their distance from the middle
var centre := Vector2(0.5, 0.5)
var car := Rect2(2.0, 2.0, 0.0, 0.0) # where the player's own car is on the screen, in shares of it; outside when it is not

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _sampler: RID

static var _shared: SpeedBlur


## The one blur of the game. Making it translates its shader, which takes 40 ms: the opening screen does that,
## not the first frame of a drive.
static func shared() -> SpeedBlur:
	if _shared == null and RenderingServer.get_rendering_device() != null:
		_shared = SpeedBlur.new()
	return _shared


## At the end of the game, while there is still a renderer to give it back to.
static func let_go() -> void:
	_shared = null


func _init() -> void:
	effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	_rd = RenderingServer.get_rendering_device()
	if _rd != null:
		RenderingServer.call_on_render_thread(_setup)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		if _shader.is_valid():
			_rd.free_rid(_shader)
		if _sampler.is_valid():
			_rd.free_rid(_sampler)


func _setup() -> void:
	var src := RDShaderSource.new()
	src.language = RenderingDevice.SHADER_LANGUAGE_GLSL
	src.source_compute = CODE
	var spirv := _rd.shader_compile_spirv_from_source(src)
	if spirv.compile_error_compute != "":
		push_warning("Motion blur is unavailable: " + spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	if not _shader.is_valid():
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	var state := RDSamplerState.new()
	state.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	state.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	state.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_sampler = _rd.sampler_create(state)


func _pass(target: RID, source: RID, size: Vector2i, mode: float) -> void:
	var image := RDUniform.new()
	image.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	image.binding = 0
	image.add_id(target)
	var tex := RDUniform.new()
	tex.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	tex.binding = 1
	tex.add_id(_sampler)
	tex.add_id(source)
	var uniform_set := UniformSetCacheRD.get_cache(_shader, 0, [image, tex])
	var push := PackedFloat32Array([size.x, size.y, centre.x, centre.y, strength, mode, 0.0, 0.0, car.position.x, car.position.y, car.end.x, car.end.y]).to_byte_array()
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	_rd.compute_list_set_push_constant(list, push, push.size())
	_rd.compute_list_dispatch(list, (size.x - 1) / 8 + 1, (size.y - 1) / 8 + 1, 1)
	_rd.compute_list_end()


func _render_callback(_type: int, render_data: RenderData) -> void:
	if _rd == null or not _pipeline.is_valid() or strength < 0.004:
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	var size := buffers.get_internal_size()
	if size.x < 16 or size.y < 16:
		return
	if not buffers.has_texture(&"speed_blur", &"copy"):
		var usage := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
		buffers.create_texture(&"speed_blur", &"copy", RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT, usage, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	var copy := buffers.get_texture(&"speed_blur", &"copy")
	var colour := buffers.get_color_layer(0)
	_pass(copy, colour, size, 0.0)
	_pass(colour, copy, size, 1.0)
