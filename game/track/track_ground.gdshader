shader_type spatial;
// Flat ground for the proving ground: a base colour with a metre grid so
// speed and distance are easy to judge.
uniform vec3 base : source_color = vec3(0.16);
uniform float rough = 0.6;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float grid(vec2 p, float spacing, float width) {
	vec2 g = abs(fract(p / spacing - 0.5) - 0.5) * spacing;
	vec2 fw = fwidth(p);
	vec2 l = smoothstep(fw * 1.5 + width, vec2(width), g);
	return max(l.x, l.y) * clamp(1.0 - max(fw.x, fw.y) / spacing * 3.0, 0.0, 1.0);
}

void fragment() {
	float n = fract(sin(dot(floor(wpos.xz * 9.0), vec2(12.9898, 78.233))) * 43758.5453);
	vec3 c = base * (0.92 + 0.16 * n);
	float lines = max(grid(wpos.xz, 10.0, 0.04) * 0.35, grid(wpos.xz, 100.0, 0.12) * 0.8);
	c = mix(c, vec3(0.9), lines);
	ALBEDO = c;
	ROUGHNESS = rough;
}
