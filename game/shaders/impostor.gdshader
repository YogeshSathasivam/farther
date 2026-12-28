shader_type spatial;
// Far-away trees: a picture of the tree on one upright card that turns to face the
// eye, lit using a second picture that records which way each part of the tree faces.
render_mode cull_disabled, depth_draw_opaque;
#include "res://game/shaders/tree_fade.gdshaderinc"
global uniform vec3 wind_vector;
global uniform vec3 season_tint;
global uniform float season_now;
global uniform float snow_cover;
global uniform vec3 world_origin;
global uniform vec3 eye_pos;
global uniform float tree_swap;

const float COLS = 12.0;
const float ROWS = 8.0;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D normal_tex : filter_linear_mipmap, repeat_disable;
uniform int first = 0;
uniform float shapes = 64.0;
uniform vec2 sizes[10];
uniform float evergreen[10];

varying flat vec4 vary; // brightness, warmth, dryness, 1 for evergreens
varying flat float fade;
varying vec2 piece; // for the hand-over
varying vec3 up_vs;

void vertex() {
	int which = first + int(INSTANCE_CUSTOM.z * shapes);
	int kind = clamp(which / 4, 0, 9);
	vec3 origin = MODEL_MATRIX[3].xyz;
	float dist = distance(origin, eye_pos);
	fade = clamp((dist - (IN_SHADOW_PASS ? min(tree_swap, 36.0) : tree_swap)) / 12.0 + 0.5, 0.0, 1.0); // as in foliage.gdshader
	if (fade <= 0.0) {
		VERTEX = vec3(0.0, -100000.0, 0.0);
	} else {
		vec2 place = origin.xz + world_origin.xz;
		float r1 = fract(INSTANCE_CUSTOM.x * 7.13 + INSTANCE_CUSTOM.y);
		float r2 = fract(INSTANCE_CUSTOM.x * 3.7 + INSTANCE_CUSTOM.y * 11.9);
		float stand = sin(place.x * 0.013) * sin(place.y * 0.017 + 1.3) * 0.5;
		vary = vec4(0.82 + 0.34 * r1, clamp(r2 - 0.5 + stand * 0.6, -0.7, 0.7), smoothstep(0.93, 1.0, r2), evergreen[kind]);
		vec2 scale = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
		// Towards the eye; towards the light when it is a shadow that is being drawn.
		vec3 look = IN_SHADOW_PASS ? INV_VIEW_MATRIX[2].xyz : INV_VIEW_MATRIX[3].xyz - origin;
		look.xz += vec2(0.0, 0.0001);
		vec2 to = normalize(look.xz);
		vec3 right = vec3(to.y, 0.0, -to.x);
		// Seen from above the card leans back, so that it does not thin to a line.
		float above = clamp(look.y / length(look), 0.0, 0.8);
		vec3 up = normalize(vec3(-to.x * above * 0.75, 1.0, -to.y * above * 0.75));
		vec2 at = vec2(UV.x - 0.5, 1.0 - UV.y - 0.03) * sizes[kind] * scale;
		float strength = length(wind_vector.xz);
		vec2 wdir = normalize(wind_vector.xz + vec2(0.0001));
		float h = max(at.y / max(scale.y, 0.01), 0.0);
		float gust = sin(TIME * 0.9 + place.x * 0.05 + place.y * 0.07) * 0.5 + sin(TIME * 0.37 + place.x * 0.013) * 0.5;
		vec3 world = origin + right * at.x + up * at.y + vec3(wdir.x, 0.0, wdir.y) * h * h * 0.00045 * strength * (1.0 + 0.7 * gust);
		piece = tree_piece(origin + right * at.x + up * at.y, origin, eye_pos, tree_swap);
		VERTEX = (inverse(MODEL_MATRIX) * vec4(world, 1.0)).xyz;
		NORMAL = normalize(vec3(to.x, 0.0, to.y) * mat3(MODEL_MATRIX));
		TANGENT = normalize(right * mat3(MODEL_MATRIX));
		// Which of its two pictures: the nearest quarter turn, and mirrored from the other side.
		vec2 front = normalize(MODEL_MATRIX[2].xz + vec2(0.0, 0.0001));
		float ahead = dot(front, to);
		float beside = dot(vec2(front.y, -front.x), to);
		bool side = abs(beside) > abs(ahead);
		bool mirror = side ? beside < 0.0 : ahead < 0.0;
		float col = float(kind);
		if (vary.w < 0.5 && kind != 9 && season_now > 2.5 && r2 < 0.93) {
			col = kind == 1 ? 10.0 : 11.0;
			vary = vec4(vary.x, 0.0, 0.0, 1.0);
		}
		float row = float((which % 4) * 2 + (side ? 1 : 0));
		UV = (vec2(col, row) + vec2(0.004) + vec2(mirror ? 1.0 - UV.x : UV.x, UV.y) * 0.992) / vec2(COLS, ROWS);
		if (mirror) {
			TANGENT = -TANGENT;
		}
	}
	up_vs = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	if (tex.a < 0.4) {
		discard;
	}
	if (fade < 1.0) {
		float grain = tree_grain(piece);
		if (grain >= fade) {
			discard;
		}
	}
	vec3 nm = texture(normal_tex, UV).rgb * 2.0 - 1.0;
	vec3 warm = mix(vec3(0.86, 0.97, 1.02), vec3(1.12, 1.02, 0.8), vary.y + 0.5);
	vec3 seasonal = mix(season_tint, vec3(1.0), 0.85 * vary.w);
	vec3 col = tex.rgb * warm * vary.x * seasonal;
	if (vary.w < 0.5) {
		col = mix(col, col.ggg * vec3(1.5, 1.05, 0.35), vary.z * 0.6);
	}
	vec3 n_card = normalize(NORMAL);
	if (dot(n_card, VIEW) < 0.0) {
		n_card = -n_card;
	}
	vec3 n = normalize(TANGENT * nm.x + up_vs * nm.y + n_card * max(nm.z, 0.15));
	float snow = snow_cover * smoothstep(-0.1, 0.6, nm.y) * mix(0.4, 0.75, vary.w);
	ALBEDO = mix(col, vec3(0.86, 0.88, 0.92), snow);
	NORMAL = n;
	ROUGHNESS = 0.75;
	SPECULAR = 0.12;
	BACKLIGHT = col * vec3(1.1, 1.2, 0.5) * 0.8;
}
