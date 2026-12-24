shader_type spatial;
// Leaves and needles on branch cards, and tree bark (set `bark`).
// Sways in the wind; sunlight shines through the leaves.
render_mode cull_disabled, depth_draw_opaque;
global uniform vec3 wind_vector;
global uniform vec3 season_tint;
global uniform float snow_cover;
global uniform float wetness;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool bark = false;
uniform bool evergreen = false;
uniform vec3 tint : source_color = vec3(1.0);
uniform float alpha_cut = 0.42;
uniform int bake = 0; // 1 colour only, 2 surface direction; for making the far-away pictures
uniform float sway_scale = 1.0;

varying float shade;
varying vec3 world_n;
varying float inst_rand;

void vertex() {
	shade = COLOR.a;
	inst_rand = fract(INSTANCE_CUSTOM.x * 7.13 + INSTANCE_CUSTOM.y);
	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 origin = MODEL_MATRIX[3].xyz;
	float t = TIME;
	float strength = length(wind_vector.xz) * sway_scale;
	vec2 wdir = normalize(wind_vector.xz + vec2(0.0001));
	// The whole tree leans and rocks; branches bob; leaves flutter.
	float h = max(VERTEX.y, 0.0);
	float gust = sin(t * 0.9 + origin.x * 0.05 + origin.z * 0.07) * 0.5 + sin(t * 0.37 + origin.x * 0.013) * 0.5;
	float bend = h * h * 0.00045 * strength * (1.0 + 0.7 * gust);
	vec3 offs = vec3(wdir.x, 0.0, wdir.y) * bend;
	float branch = COLOR.r * strength * 0.022;
	offs.y += sin(t * 1.7 + COLOR.g * 6.28 + origin.x) * branch;
	offs.xz += wdir * sin(t * 1.3 + COLOR.g * 9.0 + wpos.y) * branch * 0.8;
	if (!bark) {
		float flutter = COLOR.b * COLOR.r * strength * 0.006;
		offs += vec3(sin(t * 7.0 + wpos.x * 3.1 + COLOR.g * 20.0), sin(t * 8.3 + wpos.z * 2.7), cos(t * 6.1 + wpos.y * 3.3)) * flutter;
	}
	VERTEX += (inverse(MODEL_MATRIX) * vec4(offs, 0.0)).xyz;
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	vec3 col = tex.rgb;
	float snow = 0.0;
	if (bark) {
		col *= tint;
		ROUGHNESS = 0.9;
		snow = snow_cover * smoothstep(0.3, 0.8, world_n.y) * 0.6;
	} else {
		if (tex.a < alpha_cut) {
			discard;
		}
		// Each tree a slightly different green; broadleaves follow the season.
		vec3 var_tint = mix(vec3(0.86, 0.95, 0.8), vec3(1.1, 1.05, 0.92), inst_rand);
		vec3 seasonal = evergreen ? mix(vec3(1.0), season_tint, 0.15) : season_tint;
		col *= tint * var_tint * seasonal * (0.45 + 0.55 * shade);
		ROUGHNESS = mix(0.62, 0.35, wetness);
		SPECULAR = 0.35;
		BACKLIGHT = col * 0.75;
		snow = snow_cover * smoothstep(-0.1, 0.6, world_n.y) * (evergreen ? 0.75 : 0.4);
		AO = 0.55 + 0.45 * shade;
		AO_LIGHT_AFFECT = 0.35;
	}
	col = mix(col, vec3(0.86, 0.88, 0.92), snow);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	if (bake == 1) {
		ALBEDO = vec3(0.0);
		EMISSION = col;
		BACKLIGHT = vec3(0.0);
		SPECULAR = 0.0;
	} else if (bake == 2) {
		ALBEDO = vec3(0.0);
		// Direction as seen from the front: x right, y up, z towards the viewer.
		EMISSION = NORMAL * 0.5 + 0.5;
		BACKLIGHT = vec3(0.0);
		SPECULAR = 0.0;
	} else {
		ALBEDO = col;
	}
}
