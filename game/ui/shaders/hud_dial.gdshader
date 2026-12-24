shader_type canvas_item;
// The rev counter: a dark pool of shade, an arc that fills, ticks, the red end, and boost inside it.
// Angles run from 0 at the start of the arc to 1 at its end; the arc opens at the bottom.
uniform float value = 0.0;
uniform float zero = 0.0;      // where the fill starts: above 0 for the power gauge of an electric vehicle
uniform float red_from = 0.9;
uniform float majors = 7.0;    // numbered steps along the arc
uniform float alight = 0.0;    // shift light
uniform float boost = -1.0;    // below 0: no gauge
uniform float shade = 0.62;
uniform vec4 hot : source_color = vec4(1.0, 0.18, 0.13, 1.0);
uniform vec4 fill_a : source_color = vec4(0.965, 0.955, 0.93, 1.0);
uniform vec4 fill_b : source_color = vec4(1.0, 0.545, 0.16, 1.0);
uniform vec4 fill_neg : source_color = vec4(0.35, 0.85, 0.45, 1.0);

const float SWEEP = 4.5379; // 260 degrees

float ring(float d, float r, float w, float px) {
	return 1.0 - smoothstep(w * 0.5 - px, w * 0.5 + px, abs(d - r));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	float px = max(fwidth(p.x), 0.001);
	// Turn so that 0 is at the start of the arc, lower left, going clockwise.
	float a = mod(atan(p.x, -p.y) + SWEEP * 0.5 + 6.28318 * 2.0, 6.28318) / SWEEP;
	float inside = smoothstep(-0.002, 0.0, a) * (1.0 - smoothstep(1.0, 1.002, a));
	vec3 col = vec3(0.016, 0.02, 0.027);
	float alpha = shade * (1.0 - smoothstep(0.62, 1.0, d));
	// Track.
	float t = ring(d, 0.86, 0.045, px) * inside;
	bool red = a >= red_from;
	col = mix(col, red ? hot.rgb : vec3(1.0), t);
	alpha = max(alpha, t * (red ? 0.6 : 0.2));
	// What has been filled.
	float lo = min(zero, value);
	float hi = max(zero, value);
	float f = ring(d, 0.86, 0.075, px) * inside * step(lo, a) * step(a, hi);
	vec3 warm = value < zero ? fill_neg.rgb : mix(fill_a.rgb, fill_b.rgb, smoothstep(red_from - 0.35, red_from, a));
	warm = red ? hot.rgb : warm;
	warm = mix(warm, hot.rgb, alight);
	col = mix(col, warm, f);
	alpha = max(alpha, f);
	// The end of the fill glows, like the sun on the horizon line.
	float da = (a - value) * SWEEP * 0.86;
	float g = exp(-(da * da * 90.0 + (d - 0.86) * (d - 0.86) * 260.0)) * inside;
	col = mix(col, mix(fill_b.rgb, hot.rgb, alight), g * 0.8 * (1.0 - f));
	alpha = max(alpha, g * 0.85);
	float tip = (1.0 - smoothstep(0.012, 0.012 + px * 2.0, abs(da))) * step(0.79, d) * step(d, 0.93) * inside;
	col = mix(col, vec3(1.0), tip);
	alpha = max(alpha, tip);
	// Ticks, long at the numbers.
	float m = a * majors;
	float at = abs(m - round(m)) / majors * SWEEP * d;
	float major = (1.0 - smoothstep(0.007, 0.007 + px * 1.5, at)) * step(0.74, d) * step(d, 0.81);
	float n = a * majors * 5.0;
	float at2 = abs(n - round(n)) / (majors * 5.0) * SWEEP * d;
	float minor = (1.0 - smoothstep(0.003, 0.003 + px * 1.5, at2)) * step(0.785, d) * step(d, 0.81);
	float ticks = max(major, minor * 0.5) * step(-0.004, a) * step(a, 1.004);
	col = mix(col, red ? hot.rgb : vec3(1.0), ticks);
	alpha = max(alpha, ticks * 0.85);
	// Boost: a thin arc on the left, inside the numbers.
	if (boost >= 0.0) {
		float b = clamp(a / 0.42, 0.0, 2.0);
		float br = ring(d, 0.545, 0.022, px) * step(b, 1.0) * inside;
		float on = step(b, boost);
		col = mix(col, mix(vec3(1.0), fill_b.rgb, on), br);
		alpha = max(alpha, br * mix(0.16, 0.95, on));
	}
	COLOR = vec4(col, alpha * COLOR.a);
}
