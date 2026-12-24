shader_type spatial;
// Far-away trees: a picture of the tree on two crossed cards, lit using a
// second picture that records which way each part of the tree faces.
render_mode cull_disabled, depth_draw_opaque;
global uniform vec3 wind_vector;
global uniform vec3 season_tint;
global uniform float snow_cover;
global uniform vec3 world_origin;
global uniform vec3 eye_pos;
global uniform float tree_swap;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D normal_tex : filter_linear_mipmap;
uniform bool evergreen = false;
uniform vec3 tint = vec3(1.0);
uniform float variants = 4.0;

varying vec3 vary;
varying flat float which;
varying flat float fade;
varying vec3 up_vs;

void vertex() {
	which = floor(INSTANCE_CUSTOM.z * variants + 0.001);
	vec3 origin = MODEL_MATRIX[3].xyz;
	fade = clamp((distance(origin, eye_pos) - tree_swap) / 12.0 + 0.5, 0.0, 1.0);
	if (fade <= 0.0) {
		VERTEX = vec3(0.0, -100000.0, 0.0);
	} else {
		vec2 place = origin.xz + world_origin.xz;
		float r1 = fract(INSTANCE_CUSTOM.x * 7.13 + INSTANCE_CUSTOM.y);
		float r2 = fract(INSTANCE_CUSTOM.x * 3.7 + INSTANCE_CUSTOM.y * 11.9);
		float stand = sin(place.x * 0.013) * sin(place.y * 0.017 + 1.3) * 0.5;
		vary = vec3(0.82 + 0.34 * r1, clamp(r2 - 0.5 + stand * 0.6, -0.7, 0.7), smoothstep(0.93, 1.0, r2));
		float strength = length(wind_vector.xz);
		vec2 wdir = normalize(wind_vector.xz + vec2(0.0001));
		float h = max(VERTEX.y, 0.0);
		float gust = sin(TIME * 0.9 + place.x * 0.05 + place.y * 0.07) * 0.5 + sin(TIME * 0.37 + place.x * 0.013) * 0.5;
		vec3 offs = vec3(wdir.x, 0.0, wdir.y) * h * h * 0.00045 * strength * (1.0 + 0.7 * gust);
		// Back into the tree's own frame (it is only turned and scaled).
		VERTEX += offs * mat3(MODEL_MATRIX) / dot(MODEL_MATRIX[1].xyz, MODEL_MATRIX[1].xyz);
	}
	up_vs = normalize((MODELVIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void fragment() {
	vec2 uv = vec2((UV.x + which) / variants, UV.y);
	vec4 tex = texture(albedo_tex, uv);
	if (tex.a < 0.4) {
		discard;
	}
	if (fade < 1.0) {
		float grain = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (grain >= fade) {
			discard;
		}
	}
	vec3 nm = texture(normal_tex, uv).rgb * 2.0 - 1.0;
	vec3 warm = mix(vec3(0.86, 0.97, 1.02), vec3(1.12, 1.02, 0.8), vary.y + 0.5);
	vec3 seasonal = evergreen ? mix(vec3(1.0), season_tint, 0.15) : season_tint;
	vec3 col = tex.rgb * tint * warm * vary.x * seasonal;
	if (!evergreen) {
		col = mix(col, col.ggg * vec3(1.5, 1.05, 0.35), vary.z * 0.6);
	}
	vec3 n_card = FRONT_FACING ? NORMAL : -NORMAL;
	if (dot(n_card, VIEW) < 0.0) {
		n_card = -n_card;
	}
	vec3 n = normalize(TANGENT * nm.x + up_vs * nm.y + n_card * max(nm.z, 0.15));
	float snow = snow_cover * smoothstep(-0.1, 0.6, nm.y) * (evergreen ? 0.75 : 0.4);
	ALBEDO = mix(col, vec3(0.86, 0.88, 0.92), snow);
	NORMAL = n;
	ROUGHNESS = 0.75;
	SPECULAR = 0.12;
	BACKLIGHT = col * vec3(1.1, 1.2, 0.5) * 0.8;
}
