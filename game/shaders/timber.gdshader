shader_type spatial;
// Weathered wood for fences and posts, drawn from noise along the grain (the
// longest side of each piece runs along UV.x, in metres).

global uniform float wetness;
global uniform float snow_cover;

varying vec3 at;
varying vec3 up_n;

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

void vertex() {
	at = VERTEX + vec3(float(INSTANCE_ID % 64) * 3.7);
	up_n = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	float grain = noise(vec2(UV.x * 2.2, UV.y * 95.0) + at.xx * 3.0) * 0.6 + noise(vec2(UV.x * 7.0, UV.y * 230.0) + 9.0) * 0.4;
	float blotch = noise(vec2(UV.x * 1.3 + at.x, UV.y * 6.0 + at.y));
	vec3 c = mix(vec3(0.17, 0.145, 0.115), vec3(0.4, 0.365, 0.31), grain * 0.7 + blotch * 0.3);
	c = mix(c, vec3(0.2, 0.135, 0.075), smoothstep(0.55, 0.9, blotch) * 0.5);
	// Green algae low down and on the shaded faces.
	c = mix(c, vec3(0.12, 0.14, 0.07), smoothstep(0.55, 0.0, COLOR.r) * 0.45 * noise(at.xy * 9.0));
	c = mix(c, vec3(0.86, 0.88, 0.92), snow_cover * smoothstep(0.55, 0.8, up_n.y));
	ALBEDO = c * mix(1.0, 0.62, wetness);
	ROUGHNESS = mix(0.88, 0.45, wetness);
	SPECULAR = 0.3;
}
