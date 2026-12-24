shader_type spatial;
// Honeycomb mesh over a dark opening. UV is in metres.
uniform float cell = 0.021;
uniform vec3 colour : source_color = vec3(0.012);
uniform int style = 0; // 0 honeycomb, 1 flat bars, 2 upright bars

float hex_edge(vec2 p) {
	vec2 s = vec2(1.0, 1.7320508);
	vec2 a = mod(p, s) - s * 0.5;
	vec2 b = mod(p - s * 0.5, s) - s * 0.5;
	vec2 g = dot(a, a) < dot(b, b) ? a : b;
	g = abs(g);
	return 0.5 - max(dot(g, vec2(0.5, 0.8660254)), g.x);
}

void fragment() {
	vec2 p = UV / cell;
	float d;
	if (style == 0) {
		d = hex_edge(p * vec2(0.8, 1.15));
	} else {
		float q = style == 1 ? p.y * 0.62 : p.x * 0.75;
		d = abs(fract(q) - 0.5) - 0.12;
	}
	float w = fwidth(d);
	float bar = 1.0 - smoothstep(0.07 - w, 0.07 + w, d);
	float blur = clamp(w * 3.0 - 0.6, 0.0, 1.0);
	bar = mix(bar, 0.32, blur);
	vec2 e = vec2(dFdx(d), dFdy(d));
	NORMAL = normalize(NORMAL + vec3(e * 6.0 * bar * (1.0 - blur), 0.0));
	ALBEDO = mix(vec3(0.001), colour, bar) * mix(0.4, 1.0, COLOR.r);
	ROUGHNESS = mix(1.0, 0.28, bar);
	SPECULAR = 0.6 * bar;
}
