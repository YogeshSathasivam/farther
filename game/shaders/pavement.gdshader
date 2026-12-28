shader_type spatial;
// Kerbs, pavements and the islands in roundabouts. COLOR.r says what a spot is:
// 0 slabs, 1 kerbstone, 2 turf, 3 bare earth, all divided by four.
// UV is (metres from the kerb, metres along it), UV2.x the width of the pavement.
global uniform vec3 world_origin;
global uniform float wetness;
global uniform float snow_cover;
uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D turf_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float layer = 3.0;
uniform bool use_textures = false;

varying vec3 wp;
varying flat float kind;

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

// 1 on a joint of a given half width, thinned out with distance.
float joint(float x, float half_width) {
	float aw = fwidth(x) + 0.0005;
	return (1.0 - smoothstep(half_width, half_width + aw, abs(x))) * clamp(half_width * 2.0 / aw, 0.0, 1.0);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + world_origin;
	kind = floor(COLOR.r * 4.0 + 0.5);
}

void fragment() {
	float near = clamp(1.0 - length(VERTEX) / 70.0, 0.0, 1.0);
	float broad = noise(wp.xz * 0.35);
	float fine = mix(0.5, noise(wp.xz * 17.0), near);
	vec3 col;
	float rough = 0.88;
	vec3 grain = vec3(1.0);
	if (use_textures) {
		vec3 t = texture(albedo_tex, vec3(wp.xz / 2.2, layer)).rgb;
		grain = mix(vec3(1.0), clamp(vec3(dot(t, vec3(0.333))) / 0.3, 0.5, 1.6), 0.45);
	}
	if (kind < 0.5) {
		// Slabs of 0.6 by 0.45 metres in courses across the pavement, each a little different.
		float course = floor(UV.y / 0.45);
		float across = (UV.x - 0.16) / 0.6 + 0.5 * mod(course, 2.0);
		float tone = hash(vec2(course + 3.0, floor(across) + 11.0));
		col = vec3(0.225, 0.22, 0.208) * (0.86 + 0.28 * mix(0.5, tone, near)) * grain;
		float j = max(joint((fract(UV.y / 0.45 + 0.5) - 0.5) * 0.45, 0.004), joint((fract(across + 0.5) - 0.5) * 0.6, 0.004));
		col *= 1.0 - 0.5 * j;
		// Chewing gum, drips and dirt against the walls.
		col *= 0.9 + 0.2 * broad;
		col *= 1.0 - 0.12 * step(0.985, noise(wp.xz * 9.0)) * near;
	} else if (kind < 1.5) {
		col = vec3(0.3, 0.295, 0.28) * (0.8 + 0.3 * fine) * grain;
		col *= 1.0 - 0.6 * joint((fract(UV.y / 0.91 + 0.5) - 0.5) * 0.91, 0.005);
		col *= 0.85 + 0.2 * broad;
	} else if (kind < 2.5) {
		col = vec3(0.075, 0.115, 0.03) * (0.7 + 0.6 * fine) * (0.8 + 0.4 * broad);
		if (use_textures) {
			col *= clamp(vec3(dot(texture(turf_tex, wp.xz / 2.0).rgb, vec3(0.333))) / 0.2, 0.5, 1.6);
		}
		rough = 0.97;
	} else {
		col = vec3(0.1, 0.085, 0.06) * (0.8 + 0.4 * fine);
		rough = 0.97;
	}
	float snow = snow_cover * smoothstep(0.15, 0.5, snow_cover + broad * 0.4 - 0.15) * step(0.6, NORMAL.y * 0.0 + 1.0);
	float wet = wetness * (1.0 - snow);
	col *= 1.0 - 0.4 * wet;
	col = mix(col, vec3(0.84, 0.86, 0.9), snow);
	ALBEDO = col;
	ROUGHNESS = mix(mix(rough, 0.35, wet * 0.7), 0.8, snow);
	SPECULAR = 0.35;
}
