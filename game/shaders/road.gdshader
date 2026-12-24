shader_type spatial;
// Road surface: asphalt or gravel, with painted lines, worn wheel tracks and
// an earth shoulder. UV is (metres from the centre line, metres along).
global uniform vec3 world_origin;
global uniform float wetness;
global uniform float snow_cover;
uniform bool junction = false;

varying vec3 wp;
varying vec4 vc;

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
	vc = COLOR;
}

void fragment() {
	float lat = UV.x;
	float along = UV.y;
	float hw = UV2.x;
	float cls = UV2.y;
	float a = abs(lat);
	float dist = length(VERTEX);
	float near = clamp(1.0 - dist / 90.0, 0.0, 1.0);
	float n = noise(wp.xz * 1.3);
	float nf = mix(0.5, noise(wp.xz * 19.0), near);
	float nl = noise(wp.xz * 0.07);
	float gravel_road = junction ? 0.0 : step(1.5, cls);

	// Asphalt with slow colour drift, fine grain, and darker polished wheel tracks.
	vec3 asphalt = vec3(0.058) * (0.8 + 0.4 * nl) * (0.85 + 0.3 * n) * (0.8 + 0.4 * nf);
	float lane = hw * 0.5;
	float track = 0.0;
	if (!junction) {
		float t = abs(a - lane);
		track = (1.0 - smoothstep(0.25, 0.55, abs(t - 0.78))) * 0.5;
	}
	asphalt *= 1.0 - 0.22 * track;
	// Tar-sealed cracks here and there.
	float crack = smoothstep(0.492, 0.5, noise(wp.xz * 0.9 + 31.0)) * (1.0 - smoothstep(0.5, 0.508, noise(wp.xz * 0.9 + 31.0)));
	asphalt = mix(asphalt, vec3(0.02), crack * 0.7 * near);

	vec3 gravel = vec3(0.27, 0.235, 0.19) * (0.7 + 0.6 * nf) * (0.85 + 0.3 * n);
	float rut = (1.0 - smoothstep(0.2, 0.6, abs(a - 0.8))) * 0.25;
	gravel *= 1.0 - rut;

	// Painted lines.
	float aa = fwidth(lat) * 1.1 + 0.001;
	float line_fade = junction ? 0.0 : vc.r * clamp(1.0 - fwidth(lat) / 0.5, 0.0, 1.0);
	float edge = 1.0 - smoothstep(0.06, 0.06 + aa, abs(a - (hw - 0.24)));
	float period = cls < 0.5 ? 12.0 : 9.0;
	float ph = fract(along / period);
	float da = fwidth(along) / period;
	float dash = smoothstep(0.0, da, ph) * (1.0 - smoothstep(3.0 / period, 3.0 / period + da, ph));
	dash = mix(dash, 0.25, clamp(da * 4.0, 0.0, 1.0));
	float centre = (1.0 - smoothstep(0.06, 0.06 + aa, a)) * dash;
	float paint = max(edge * (cls < 0.5 ? 1.0 : 0.8), centre) * line_fade * (1.0 - gravel_road);
	paint *= 0.72 + 0.28 * smoothstep(0.25, 0.6, n + nf * 0.3);

	vec3 surface = mix(mix(asphalt, vec3(0.62, 0.62, 0.6), paint), gravel, gravel_road);

	// Shoulder: gravel thinning out into earth.
	float edge_noise = (nf - 0.5) * 0.18;
	float on_road = 1.0 - smoothstep(hw - 0.04, hw + 0.04, a + edge_noise);
	float out_t = clamp((a - hw) / 1.6, 0.0, 1.0);
	vec3 shoulder = mix(vec3(0.21, 0.185, 0.15), vec3(0.16, 0.135, 0.1), out_t) * (0.75 + 0.5 * nf);
	vec3 col = mix(shoulder, surface, on_road);

	float snow = snow_cover * (1.0 - 0.75 * track * on_road) * smoothstep(0.2, 0.5, snow_cover + n * 0.4 - (on_road * 0.25));
	float wet = wetness * (1.0 - snow);
	// Water sits in the wheel tracks and low spots first.
	float puddle = smoothstep(0.55, 0.9, wet * (0.55 + 0.6 * nl + 0.5 * track)) * on_road * (1.0 - gravel_road);
	col *= 1.0 - 0.45 * wet;
	col = mix(col, vec3(0.84, 0.86, 0.9), snow);
	ALBEDO = col;
	float rough = mix(0.95, mix(0.86, 0.62, paint), on_road * (1.0 - gravel_road));
	rough = mix(rough, 0.28, wet * 0.75 * on_road);
	rough = mix(rough, 0.04, puddle);
	ROUGHNESS = mix(rough, 0.8, snow);
	SPECULAR = 0.4;
}
