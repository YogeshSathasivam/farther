shader_type sky;
render_mode use_quarter_res_pass;
// The dark studio. What the camera sees is a black sky over a thin line of dawn; what the
// paint reflects is a set of long soft lamps, as a photographer would hang them.

uniform vec3 dawn_colour : source_color = vec3(1.0, 0.42, 0.12);
uniform vec3 lamp_colour : source_color = vec3(0.93, 0.96, 1.0);
uniform float lamps = 1.0;

float box(vec2 p, vec2 c, vec2 half_size, float soft) {
	vec2 d = abs(p - c) - half_size;
	return (1.0 - smoothstep(0.0, soft, d.x)) * (1.0 - smoothstep(0.0, soft, d.y));
}

vec3 dawn(vec3 dir) {
	// Brightest behind the car, where the camera usually looks; only a cold trace the other way.
	vec2 flat_dir = normalize(dir.xz + vec2(0.0001));
	float toward = pow(max(flat_dir.y * 0.5 + 0.5, 0.0), 7.0);
	float h = max(dir.y, 0.0);
	vec3 warm = dawn_colour * exp(-h * 75.0) * 0.8 + vec3(0.46, 0.13, 0.12) * exp(-h * 17.0) * 0.10;
	vec3 cold = vec3(0.10, 0.18, 0.30) * exp(-h * 16.0) * 0.16;
	return warm * toward + cold;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float below = 1.0;
	if (AT_CUBEMAP_PASS && dir.y < 0.0) {
		// Under the horizon the paint sees the lamps again, dimly, in the wet road.
		dir.y = -dir.y;
		below = 0.42;
	}
	vec3 col = vec3(0.0022, 0.0028, 0.004);
	col += dawn(dir);
	if (AT_CUBEMAP_PASS) {
		if (dir.y > 0.02) {
			// Overhead: two long lamps beside the car and lighter bars across it.
			vec2 p = dir.xz * (3.4 / dir.y);
			float over = box(p, vec2(-1.75, 0.0), vec2(0.42, 5.2), 0.28) + box(p, vec2(1.75, 0.0), vec2(0.42, 5.2), 0.28);
			for (int i = -2; i <= 2; i++) {
				over += box(p, vec2(0.0, float(i) * 3.6), vec2(4.6, 0.07), 0.05) * 0.8;
			}
			col += lamp_colour * over * 7.0 * lamps;
		}
		// Low strips along both sides draw a clean line down the flanks.
		if (abs(dir.x) > 0.05) {
			vec2 q = vec2(dir.z, dir.y) * (6.0 / abs(dir.x));
			float side = box(q, vec2(0.0, 2.3), vec2(6.5, 0.32), 0.35);
			// Behind it a wide, dim screen, brightest at the top, gives the doors their shape.
			float screen = box(q, vec2(0.0, 1.5), vec2(8.0, 1.5), 1.2) * clamp(q.y / 3.0, 0.0, 1.0);
			col += lamp_colour * (side * (dir.x > 0.0 ? 3.4 : 2.6) + screen * 0.55) * lamps;
		}
		// A big, faint bounce from the ends.
		if (abs(dir.z) > 0.05) {
			vec2 e = vec2(dir.x, dir.y) * (9.0 / abs(dir.z));
			col += (dir.z > 0.0 ? dawn_colour * 0.9 : vec3(0.75, 0.85, 1.0)) * box(e, vec2(0.0, 1.1), vec2(5.5, 0.55), 0.9) * 0.9 * lamps;
		}
		col += vec3(0.006, 0.007, 0.009);
	}
	COLOR = col * below;
}
