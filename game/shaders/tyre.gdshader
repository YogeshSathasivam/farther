shader_type spatial;
// Tyre: tread blocks, ribs and raised lettering drawn from the wheel's own coordinates.
// UV.x runs once round the wheel, UV.y is -0.5..0.5 across the tread and 1..2 down each side.
render_mode specular_schlick_ggx;

uniform float blocky : hint_range(0.0, 1.0) = 0.0;
uniform float dirt : hint_range(0.0, 1.0) = 0.0;
uniform vec3 dirt_colour : source_color = vec3(0.2, 0.17, 0.13);
uniform float radius = 0.33;
uniform float wet : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 4758.5453);
}

float height(vec2 uv) {
	float across = uv.y;
	float h = 0.0;
	if (abs(across) < 0.9) {
		float n = mix(74.0, 46.0, blocky);
		float shoulder = smoothstep(0.26, 0.30, abs(across));
		float lean = across * (shoulder > 0.5 ? 0.9 : 2.2) * sign(across);
		float c = abs(fract(uv.x * n + lean) - 0.5) * 2.0;
		h = smoothstep(mix(0.08, 0.2, blocky), mix(0.16, 0.34, blocky), c) - 1.0;
		h *= mix(shoulder * 0.8 + 0.35, 1.0, blocky);
	} else {
		float down = abs(across) - 1.0; // 0 at the tread, 1 at the rim
		// Fine ribs near the tread and a smooth band with raised blocks like lettering.
		h = 0.10 * step(0.5, fract(down * 34.0)) * step(down, 0.30);
		float band = step(0.40, down) * step(down, 0.62);
		vec2 g = vec2(uv.x * 96.0, (down - 0.40) / 0.22);
		float word = step(0.35, fract(uv.x * 3.0)) * step(fract(uv.x * 3.0), 0.72);
		vec2 cell = floor(g);
		vec2 f = fract(g);
		float glyph = step(0.14, f.x) * step(f.x, 0.80) * (step(hash(cell), 0.92));
		float hole = step(0.34, f.x) * step(f.x, 0.62) * step(0.25 + 0.2 * hash(cell + 3.0), g.y) * step(g.y, 0.55 + 0.25 * hash(cell + 5.0));
		h += band * word * glyph * (1.0 - hole) * step(0.08, g.y) * step(g.y, 0.92) * 0.32;
		h += 0.25 * smoothstep(0.02, 0.0, abs(down - 0.80));
	}
	return h;
}

void vertex() {
	// The side bulges a little where the tyre is pressed flat on the road, whichever way the wheel has turned.
	float down = clamp(abs(UV.y) - 1.0, 0.0, 1.0);
	if (abs(UV.y) > 1.0) {
		float low = MODEL_MATRIX[3].y - (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
		VERTEX.x += sign(NORMAL.x) * radius * 0.034 * sin(down * 3.1416) * smoothstep(radius * 0.45, radius * 0.95, low);
	}
}

void fragment() {
	float fade = clamp(1.6 - length(fwidth(UV * vec2(74.0, 6.0))) * 1.4, 0.0, 1.0);
	float h = height(UV);
	vec2 e = vec2(0.0006, 0.006);
	float hx = height(UV + vec2(e.x, 0.0)) - h;
	float hy = height(UV + vec2(0.0, e.y)) - h;
	vec3 t = normalize(dFdx(VERTEX) * dFdy(UV).y - dFdy(VERTEX) * dFdx(UV).y + 1e-9);
	vec3 b = normalize(dFdy(VERTEX) * dFdx(UV).x - dFdx(VERTEX) * dFdy(UV).x + 1e-9);
	NORMAL = normalize(NORMAL - (t * hx + b * hy) * 0.9 * fade * (dot(cross(t, b), NORMAL) > 0.0 ? 1.0 : 1.0));
	float ao = COLOR.r;
	// The face of the tread is worn grey by the road, and has to read against the shadow under the car.
	float worn = smoothstep(0.62, 0.46, abs(UV.y));
	vec3 rubber = mix(vec3(0.034, 0.0337, 0.0343), mix(vec3(0.095, 0.093, 0.090), vec3(0.048, 0.048, 0.049), wet), worn) * (1.0 + 0.35 * h * fade) * mix(0.3, 1.0, ao);
	float grime = clamp(dirt * (0.6 + 0.5 * hash(floor(UV * vec2(300.0, 40.0)))), 0.0, 0.9);
	ALBEDO = mix(rubber, dirt_colour, grime);
	ROUGHNESS = mix(mix(0.82, 0.95, grime), 0.35, wet * 0.7);
	SPECULAR = 0.35;
}
