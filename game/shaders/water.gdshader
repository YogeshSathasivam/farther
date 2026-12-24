shader_type spatial;
// Sea and lakes.
render_mode cull_back;
global uniform vec3 world_origin;
global uniform vec3 wind_vector;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;

varying vec3 wp;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float waves(vec2 p, float t) {
	vec2 w = normalize(wind_vector.xz + vec2(0.001));
	float h = noise(p * 0.35 + w * t * 0.5) * 0.5;
	h += noise(p * 0.9 - w.yx * t * 0.35 + 9.0) * 0.3;
	h += noise(p * 2.3 + w * t * 0.9 + 21.0) * 0.2;
	return h;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + world_origin;
}

void fragment() {
	float dist = length(VERTEX);
	float t = TIME;
	float e = 0.35;
	float strength = clamp(1.0 - dist / 600.0, 0.08, 1.0) * (0.35 + length(wind_vector.xz) * 0.06);
	float h0 = waves(wp.xz, t);
	float hx = waves(wp.xz + vec2(e, 0.0), t);
	float hz = waves(wp.xz + vec2(0.0, e), t);
	vec3 n = normalize(vec3((h0 - hx) * strength, 0.25, (h0 - hz) * strength));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// How much water is between the surface and what lies under it.
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 upos = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float thickness = max(0.0, -upos.z / upos.w + VERTEX.z);
	vec3 under = textureLod(screen_tex, SCREEN_UV + n.xz * 0.012 * clamp(thickness, 0.0, 1.0), 0.0).rgb;
	vec3 shallow = vec3(0.07, 0.2, 0.19);
	vec3 deep = vec3(0.012, 0.05, 0.075);
	float fog = 1.0 - exp(-thickness * 0.35);
	vec3 body = mix(shallow, deep, clamp(thickness / 9.0, 0.0, 1.0));
	// What shows through is already lit; the water's own colour is lit here.
	float foam = (1.0 - smoothstep(0.0, 0.35, thickness)) * smoothstep(0.35, 0.7, noise(wp.xz * 3.0 + t * 0.3)) * 0.6;
	EMISSION = under * vec3(0.75, 0.95, 0.92) * (1.0 - fog) * (1.0 - foam);
	ALBEDO = mix(body * fog, vec3(0.8), foam);
	ROUGHNESS = 0.06;
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
