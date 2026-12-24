shader_type spatial;
// Lines painted on streets: worn thin where tyres run, hidden by snow, shiny in the wet.
global uniform vec3 world_origin;
global uniform float wetness;
global uniform float snow_cover;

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

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + world_origin;
}

void fragment() {
	float near = clamp(1.0 - length(VERTEX) / 60.0, 0.0, 1.0);
	float broad = noise(wp.xz * 1.3);
	float fine = noise(wp.xz * 23.0) * 0.6 + noise(wp.xz * 61.0) * 0.4;
	float worn = smoothstep(0.62, 0.95, broad * 0.55 + fine * 0.62);
	ALBEDO = vec3(0.56, 0.56, 0.53) * (0.88 + 0.2 * mix(0.5, fine, near));
	ALPHA = (1.0 - worn * mix(0.35, 0.75, near)) * (1.0 - smoothstep(0.15, 0.5, snow_cover)) * 0.92;
	ROUGHNESS = mix(0.65, 0.18, wetness);
	SPECULAR = 0.4;
}
