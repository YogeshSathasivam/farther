shader_type spatial;
// Far-away trees: a picture of the tree on two crossed cards, lit using a
// second picture that records which way each part of the tree faces.
render_mode cull_disabled, depth_draw_opaque;
global uniform vec3 wind_vector;
global uniform vec3 season_tint;
global uniform float snow_cover;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D normal_tex : filter_linear_mipmap;
uniform bool evergreen = false;
uniform vec3 tint : source_color = vec3(1.0);
uniform float variants = 3.0;

varying float inst_rand;
varying float which;
varying vec3 up_vs;

void vertex() {
	inst_rand = fract(INSTANCE_CUSTOM.x * 7.13 + INSTANCE_CUSTOM.y);
	which = floor(INSTANCE_CUSTOM.z * variants + 0.001);
	vec3 origin = MODEL_MATRIX[3].xyz;
	float strength = length(wind_vector.xz);
	vec2 wdir = normalize(wind_vector.xz + vec2(0.0001));
	float h = max(VERTEX.y, 0.0);
	float gust = sin(TIME * 0.9 + origin.x * 0.05 + origin.z * 0.07) * 0.5 + sin(TIME * 0.37 + origin.x * 0.013) * 0.5;
	vec3 offs = vec3(wdir.x, 0.0, wdir.y) * h * h * 0.00045 * strength * (1.0 + 0.7 * gust);
	VERTEX += (inverse(MODEL_MATRIX) * vec4(offs, 0.0)).xyz;
	up_vs = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	vec2 uv = vec2((UV.x + which) / variants, UV.y);
	vec4 tex = texture(albedo_tex, uv);
	if (tex.a < 0.4) {
		discard;
	}
	vec3 nm = texture(normal_tex, uv).rgb * 2.0 - 1.0;
	vec3 var_tint = mix(vec3(0.86, 0.95, 0.8), vec3(1.1, 1.05, 0.92), inst_rand);
	vec3 seasonal = evergreen ? mix(vec3(1.0), season_tint, 0.15) : season_tint;
	vec3 col = tex.rgb * tint * var_tint * seasonal;
	vec3 n_card = FRONT_FACING ? NORMAL : -NORMAL;
	vec3 n = normalize(TANGENT * nm.x + up_vs * nm.y + n_card * max(nm.z, 0.15));
	float snow = snow_cover * smoothstep(-0.1, 0.6, nm.y) * (evergreen ? 0.75 : 0.4);
	ALBEDO = mix(col, vec3(0.86, 0.88, 0.92), snow);
	NORMAL = n;
	ROUGHNESS = 0.6;
	SPECULAR = 0.2;
	BACKLIGHT = col * 0.5;
}
