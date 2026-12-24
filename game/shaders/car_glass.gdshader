shader_type spatial;
// Vehicle glass: see-through straight on, a mirror at a glancing angle, with rain that beads,
// runs back with speed and is cleared by the wipers.
render_mode cull_disabled, depth_draw_never, specular_schlick_ggx;

global uniform samplerCube car_env; // what stands around the car (car_probe.gd)
global uniform float car_env_on;

uniform vec4 tint : source_color = vec4(0.02, 0.03, 0.03, 0.3);
uniform float rain : hint_range(0.0, 1.0) = 0.0;
uniform float speed = 0.0;
uniform float dirt : hint_range(0.0, 1.0) = 0.0;
// Two wipers: pivot, direction across the glass and up it (car space), length and how long ago each swept.
uniform vec3 wiper_at[2];
uniform vec3 wiper_x[2];
uniform vec3 wiper_y[2];
uniform float wiper_len[2];
uniform float wiper_angle = 0.0; // radians from parked
uniform float wiper_max = 1.75;
uniform float wiper_going = 0.0; // +1 out, -1 back
uniform bool wiped = false; // this pane has wipers
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;

varying vec3 at;
varying vec3 flat_side;

float hash1(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Beads that sit still, and a few that let go and run. Returns a slope (xy) and how wet (z).
vec3 beads(vec2 p, float amount, float t) {
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 2; i++) {
		float cells = i == 0 ? 62.0 : 128.0;
		vec2 q = p * cells;
		vec2 c = floor(q);
		float h = hash1(c + float(i) * 17.0);
		float life = fract(h * 7.0 + t * (0.05 + 0.1 * h));
		vec2 o = vec2(hash1(c + 3.1), hash1(c + 9.7)) * 0.5 + 0.25;
		vec2 d = fract(q) - o;
		float r = (0.10 + 0.24 * hash1(c + 5.5)) * smoothstep(0.0, 0.12, life) * smoothstep(1.0, 0.8, life);
		float on = step(h, amount * 0.85);
		float k = on * smoothstep(r, r * 0.35, length(d));
		sum += vec3(d / max(r, 0.02) * k, k);
	}
	// Runners.
	vec2 q = p * vec2(26.0, 3.0);
	float col = floor(q.x);
	float h = hash1(vec2(col, 2.0));
	float y = q.y + t * (0.25 + h) * 1.4 + h * 9.0;
	float cell = floor(y);
	float hh = hash1(vec2(col, cell));
	vec2 d = vec2(fract(q.x) - 0.5 + sin(y * 5.0 + h * 6.0) * 0.12, fract(y) - 0.2);
	float on = step(hh, amount * 0.4);
	float head = on * smoothstep(0.16, 0.05, length(d * vec2(1.0, 7.0)));
	float trail = on * smoothstep(0.09, 0.02, abs(d.x)) * step(0.0, d.y) * smoothstep(0.75, 0.0, d.y) * 0.5;
	sum += vec3(d.x * 5.0 * (head + trail), 0.0, head + trail);
	return sum;
}

void vertex() {
	at = VERTEX;
	flat_side = NORMAL;
}

void fragment() {
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	float facing = clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0);
	float edge = pow(1.0 - facing, 5.0);
	float alpha = clamp(tint.a + edge * 0.75, 0.0, 1.0);
	vec3 col = tint.rgb;
	vec3 glow = vec3(0.0);
	float near = 1.0;
	if (rain > 0.01) {
		vec2 p = abs(flat_side.x) > 0.75 ? at.zy : vec2(at.x, at.y * 1.3 - at.z * 0.5);
		float fresh = 1.0;
		if (wiped) {
			// Time since a blade last passed this spot, as a share of a whole sweep.
			for (int i = 0; i < 2; i++) {
				vec3 r = at - wiper_at[i];
				vec2 w = vec2(dot(r, wiper_x[i]), dot(r, wiper_y[i]));
				float len = length(w);
				float a = atan(w.y, w.x);
				if (len < wiper_len[i] * 1.08 && len > wiper_len[i] * 0.14 && a > -0.02 && a < wiper_max) {
					float behind = wiper_going >= 0.0 ? wiper_angle - a : a - wiper_angle;
					float since = behind >= 0.0 ? behind : behind + 2.0 * (wiper_going >= 0.0 ? a : wiper_max - a);
					fresh = min(fresh, clamp(since / (wiper_max * 2.0), 0.0, 1.0));
				}
			}
		}
		near = clamp(1.4 - length(fwidth(p)) * 90.0, 0.0, 1.0);
		vec3 b = beads(p, rain * mix(0.12, 1.0, fresh), TIME * (1.0 + speed * 0.12));
		float wet = clamp(b.z, 0.0, 1.0) * near;
		n = normalize(n + (VIEW_MATRIX * MODEL_MATRIX * vec4(b.x, b.y, 0.0, 0.0)).xyz * 0.35 * near);
		// Each bead is a tiny lens that shows the view upside down and a little bright at the rim.
		vec2 uv = SCREEN_UV + vec2(-b.x, b.y) * 0.035 * near;
		vec3 through = textureLod(screen, clamp(uv, vec2(0.002), vec2(0.998)), 1.0).rgb;
		glow = through * wet * 0.92;
		alpha = mix(alpha, 0.9, wet);
		col = mix(col, vec3(0.0), wet);
		// A thin film where nothing has settled into beads.
		alpha = max(alpha, rain * fresh * 0.10);
	}
	if (dirt > 0.02) {
		float d = dirt * 0.35;
		alpha = max(alpha, d);
		col = mix(col, vec3(0.2, 0.17, 0.13), d);
	}
	ALBEDO = col;
	EMISSION = glow;
	ALPHA = alpha;
	ROUGHNESS = 0.0;
	METALLIC = 0.0;
	SPECULAR = 0.65;
	NORMAL = n;
	if (car_env_on > 0.5) {
		// Seen from the seats the pane mirrors only the dark cabin.
		vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, n), 0.0)).xyz;
		RADIANCE = vec4(textureLod(car_env, r, 0.0).rgb * (FRONT_FACING ? 1.0 : 0.12), 1.0);
	}
}
