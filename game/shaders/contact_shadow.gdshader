shader_type spatial;
// The dark under a vehicle where little of the sky reaches the ground. Drawn as a flat box that looks up the
// ground behind it in the depth picture, so it follows slopes and kerbs and never floats.
render_mode unshaded, blend_mul, cull_front, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

global uniform float wetness;
uniform sampler2D depth_picture : hint_depth_texture, filter_nearest, repeat_disable;
uniform float sun = 0.0; // how strong the direct light is: it fills the soft edge around the body
uniform float far = 110.0; // no longer drawn from here on, metres
instance uniform vec4 size = vec4(1.9, 3.2, 0.0, 0.0); // of the box: half width, half length, where its middle lies
instance uniform vec4 body = vec4(0.9, 2.2, 0.16, 1.4); // half width, half length, clearance, height
instance uniform vec4 tyre = vec4(0.75, 0.11, 0.33, 0.0); // half track, half width, radius, how many axles
instance uniform vec4 axles = vec4(-1.3, 1.3, 0.0, 0.0); // where the axles stand along the body, from the middle
instance uniform vec4 lift_l = vec4(0.0); // how far each left tyre is off the ground, metres
instance uniform vec4 lift_r = vec4(0.0);

varying flat vec3 ax;
varying flat vec3 ay;
varying flat vec3 az;
varying flat vec3 at;

// A trailer stands high, and is too long to follow a road that twists: its ground may rise further above the wheels.
float spare() {
	return clamp(body.z - 0.45, 0.0, 0.25);
}

void vertex() {
	VERTEX = vec3(VERTEX.x * 2.0 * size.x, VERTEX.y > 0.0 ? 0.14 + spare() : -0.34, VERTEX.z * 2.0 * size.y + size.z);
	mat4 back = inverse(MODEL_MATRIX);
	ax = back[0].xyz;
	ay = back[1].xyz;
	az = back[2].xyz;
	at = back[3].xyz;
}

// How much of the sky a tyre hides from a point of the ground.
float under_tyre(vec2 p, float x, float z, float lift) {
	vec2 d = max(abs(p - vec2(x, z)) - vec2(tyre.y * 0.85, tyre.z * 0.24), 0.0);
	float away = length(d * vec2(1.0, 0.8));
	float reach = tyre.z * 0.42;
	return (1.0 - away / sqrt(away * away + reach * reach)) * exp(-max(lift, 0.0) * 14.0);
}

void fragment() {
	float depth = texture(depth_picture, SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	depth = depth * 2.0 - 1.0;
#endif
	vec4 seen = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	seen.xyz /= seen.w;
	vec3 w = (INV_VIEW_MATRIX * vec4(seen.xyz, 1.0)).xyz;
	vec3 p = ax * w.x + ay * w.y + az * w.z + at;
	// Only the ground: neither the car itself nor what lies well below.
	float ground = (1.0 - smoothstep(0.05 + spare(), 0.11 + spare(), p.y)) * smoothstep(-0.32, -0.14, p.y);
	vec2 out_by = abs(p.xz - vec2(0.0, size.z)) - body.xy;
	float dist = -seen.z;
	if (ground <= 0.0 || max(out_by.x, out_by.y) > 1.0 || dist > far) {
		discard;
	}
	// The floor of the body is a plate above the ground, its sides are walls.
	float h = body.z;
	int n = int(tyre.w);
	float last = axles[0];
	for (int i = 1; i < n; i++) {
		last = max(last, axles[i]);
	}
	h += 0.45 * smoothstep(last + tyre.z * 0.6, size.z + body.y, p.z); // the tail sweeps up and lets light in
	vec2 plate = 0.5 - 0.5 * out_by / sqrt(out_by * out_by + h * h);
	float under = plate.x * plate.y;
	float away = length(max(out_by, 0.0));
	float tall = min(body.w, 1.6) * 0.5;
	float wall = 0.5 * (1.0 - away / sqrt(away * away + tall * tall)) * smoothstep(1.0, 0.5, away);
	float hidden = max(under * mix(0.88, 0.70, sun), wall * mix(0.75, 0.2, sun) * exp(-h * 1.2));
	float dark = 0.0;
	// The tyre itself keeps its own light, so that it reads against the dark road.
	if (p.y > 0.004 && abs(abs(p.x) - tyre.x) < tyre.y + 0.02) {
		float drop = tyre.z - p.y;
		float half_way = sqrt(max(tyre.z * tyre.z - drop * drop, 0.0)) + 0.03;
		for (int i = 0; i < n; i++) {
			ground *= step(half_way, abs(p.z - axles[i]));
		}
	}
	for (int i = 0; i < n; i++) {
		dark = max(dark, under_tyre(p.xz, -tyre.x, axles[i], lift_l[i]));
		dark = max(dark, under_tyre(p.xz, tyre.x, axles[i], lift_r[i]));
	}
	hidden = 1.0 - (1.0 - hidden) * (1.0 - dark * mix(0.86, 0.7, sun));
	// A wet road mirrors what is above it: under a car that is the dark car, not the sky.
	hidden = 1.0 - pow(1.0 - hidden, 1.0 + 1.1 * wetness);
	ALBEDO = vec3(1.0 - hidden * ground * 0.94 * (1.0 - smoothstep(far * 0.6, far, dist)));
}
