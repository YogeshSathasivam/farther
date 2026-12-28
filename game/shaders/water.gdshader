shader_type spatial;
// The sea, lakes and rivers. Vertex colour says which way the water runs (r, g), how fast
// it drops (b) and what it is (a: 0 river, 0.5 lake, 1 sea). UV: metres from the middle of a
// river, and half its width.
// It writes its depth: where a river comes down to the sea, the lower of the two sheets must not show through.
render_mode cull_back, depth_draw_always;
global uniform vec3 world_origin;
global uniform vec3 wind_vector;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform int mirror_steps = 14; // how carefully banks and trees are mirrored; 0 mirrors the sky alone
uniform float rain = 0.0;
uniform float ice = 0.0;

varying vec3 wp;
varying vec4 kind;
varying vec2 across;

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

// Ripples driven by the wind.
float waves(vec2 p, float t) {
	vec2 w = normalize(wind_vector.xz + vec2(0.001));
	float h = noise(p * 0.35 + w * t * 0.5) * 0.5;
	h += noise(p * 0.9 - w.yx * t * 0.35 + 9.0) * 0.3;
	h += noise(p * 2.3 + w * t * 0.9 + 21.0) * 0.2;
	return h;
}

// Ripples drawn out along a current.
float current(vec2 p, vec2 dir) {
	vec2 q = vec2(dot(p, dir) * 0.45, dot(p, vec2(-dir.y, dir.x)));
	return noise(q * 0.8) * 0.5 + noise(q * 1.9 + 13.0) * 0.32 + noise(q * 4.3 + 31.0) * 0.18;
}

// Rings of raindrops: the slope of the surface they make.
vec2 rings(vec2 p, float t) {
	vec2 sum = vec2(0.0);
	for (int k = 0; k < 2; k++) {
		vec2 q = p * (k == 0 ? 1.7 : 2.6) + float(k) * 7.7;
		vec2 cell = floor(q);
		float r = hash(cell + float(k) * 31.0);
		float age = fract(t * (0.9 + 0.5 * r) + r * 17.0);
		vec2 d = fract(q) - 0.5 - (vec2(hash(cell + 3.1), hash(cell + 5.7)) - 0.5) * 0.5;
		float far = length(d);
		float ring = sin((far - age * 0.45) * 60.0) * smoothstep(0.07, 0.0, abs(far - age * 0.45)) * (1.0 - age);
		sum += d / max(far, 0.01) * ring * step(hash(cell + floor(t * (0.9 + 0.5 * r) + r * 17.0)), rain * 1.2);
	}
	return sum;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + world_origin;
	kind = COLOR;
	across = UV;
}

float view_depth(vec2 uv, mat4 inv) {
	vec4 p = inv * vec4(uv * 2.0 - 1.0, textureLod(depth_tex, uv, 0.0).r, 1.0);
	return p.z / p.w;
}

void fragment() {
	float dist = length(VERTEX);
	float t = TIME;
	float river = 1.0 - smoothstep(0.1, 0.4, kind.a);
	float open = smoothstep(0.6, 0.9, kind.a); // the sea
	float still = (1.0 - river) * (1.0 - open);
	float fast = river * kind.b;
	float frozen = ice * (still + river * smoothstep(0.35, 0.75, abs(across.x) / max(across.y, 0.5)) * (1.0 - smoothstep(0.1, 0.3, kind.b)));

	const float CALM = 0.3;
	float close = clamp(1.0 - dist / 600.0, 0.08, 1.0);
	vec3 slope = vec3(0.0); // x, z: the slope of the surface; y: its height
	if (river < 1.0) {
		float s = close * (0.35 + length(wind_vector.xz) * 0.06) * mix(0.55, 1.0, open);
		float h0 = waves(wp.xz, t);
		slope += vec3((h0 - waves(wp.xz + vec2(CALM, 0.0), t)) * s, h0, (h0 - waves(wp.xz + vec2(0.0, CALM), t)) * s) * (1.0 - river);
		// Swell.
		vec2 w = normalize(wind_vector.xz + vec2(0.001));
		float a = dot(wp.xz, w) * 0.21 - t * 1.1 + noise(wp.xz * 0.03) * 6.0;
		slope.xz -= w * cos(a) * 0.018 * open * close;
	}
	if (river > 0.0) {
		vec2 dir = normalize(kind.rg * 2.0 - 1.0 + vec2(0.0001));
		float speed = 0.7 + 3.0 * kind.b;
		float s = close * (0.28 + 1.3 * kind.b);
		// Two copies carried along in turn, each fading out before it has gone too far.
		for (int k = 0; k < 2; k++) {
			float phase = fract(t * 0.35 + 0.5 * float(k));
			vec2 p = wp.xz - dir * speed * (phase - 0.5) / 0.35 + float(k) * 37.0;
			float h0 = current(p, dir);
			vec3 one = vec3((h0 - current(p + vec2(CALM, 0.0), dir)) * s, h0, (h0 - current(p + vec2(0.0, CALM), dir)) * s);
			slope += one * (1.0 - abs(phase * 2.0 - 1.0)) * river;
		}
	}
	if (rain > 0.02 && dist < 45.0) {
		slope.xz += rings(wp.xz, t) * 0.16 * (1.0 - dist / 45.0) * (1.0 - frozen);
	}
	vec3 n = normalize(vec3(slope.x * (1.0 - frozen * 0.93), 0.25, slope.z * (1.0 - frozen * 0.93)));
	vec3 nv = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// How much water is between the surface and what lies under it.
	vec2 bent = SCREEN_UV + n.xz * 0.03 * clamp(6.0 / dist, 0.05, 1.0);
	float below = view_depth(bent, INV_PROJECTION_MATRIX);
	if (below > VERTEX.z) {
		bent = SCREEN_UV; // that is something standing in front of the water
		below = view_depth(bent, INV_PROJECTION_MATRIX);
	}
	float through = max(0.0, VERTEX.z - below) / max(-VERTEX.z, 0.01) * dist;
	vec3 up = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
	float deep = through * max(dot(VIEW, up), 0.03); // straight down
	vec3 under = textureLod(screen_tex, bent, 0.0).rgb;

	// Lakes are dark and clear, rivers a little brown or green, the sea blue-green.
	vec3 shallow = mix(mix(vec3(0.05, 0.11, 0.08), vec3(0.075, 0.1, 0.06), river), vec3(0.048, 0.108, 0.104), open);
	vec3 body = mix(mix(vec3(0.008, 0.028, 0.032), vec3(0.02, 0.035, 0.025), river), vec3(0.01, 0.045, 0.07), open);
	vec3 clear = exp(-through * mix(mix(vec3(0.75, 0.4, 0.45), vec3(0.85, 0.55, 0.7), river), vec3(0.62, 0.36, 0.37), open));
	vec3 colour = mix(shallow, body, smoothstep(0.0, 5.0, deep));

	// Foam: a thin line at the edge, breakers on a beach, white water where a river drops.
	float froth = noise(wp.xz * 3.0 + t * 0.3) * 0.6 + noise(wp.xz * 9.0 - t * 0.4) * 0.4;
	float foam = (1.0 - smoothstep(0.0, mix(0.07, 0.22, open), deep)) * smoothstep(0.35, 0.65, froth) * mix(0.35, 0.75, open);
	float surf = sin(deep * 5.5 + t * 0.8 + noise(wp.xz * 0.12) * 5.0);
	foam = max(foam, open * smoothstep(0.72, 1.0, surf) * smoothstep(0.8, 0.2, deep) * smoothstep(0.4, 0.62, noise(wp.xz * 0.035 + t * 0.02)) * smoothstep(0.35, 0.6, froth) * 0.9 * clamp(1.0 - dist / 900.0, 0.0, 1.0));
	foam = max(foam, smoothstep(0.62 - 0.4 * fast, 0.95 - 0.3 * fast, slope.y + (froth - 0.5) * 0.5) * smoothstep(0.12, 0.4, fast));
	foam *= 1.0 - frozen;

	// Banks and trees mirrored in the water, as far as they are on the screen.
	vec3 mirrored = vec3(0.0);
	float found = 0.0;
	if (mirror_steps > 0 && dist < 900.0 && frozen < 0.5) {
		vec3 calm = normalize(mix(up, nv, 0.35));
		vec3 ray = reflect(-VIEW, calm);
		if (ray.y > -0.2) {
			vec3 at = VERTEX;
			float stride = 0.35 + dist * 0.035;
			at += ray * stride * hash(FRAGCOORD.xy);
			for (int i = 0; i < mirror_steps; i++) {
				at += ray * stride;
				stride *= 1.32;
				vec4 c = PROJECTION_MATRIX * vec4(at, 1.0);
				vec2 uv = c.xy / c.w * 0.5 + 0.5;
				if (c.w <= 0.0 || any(greaterThan(abs(uv - 0.5), vec2(0.5)))) {
					break;
				}
				float z = view_depth(uv, INV_PROJECTION_MATRIX);
				if (z > at.z && z - at.z < stride * 2.5 && z > -4000.0) {
					vec2 edge = smoothstep(vec2(0.5), vec2(0.4), abs(uv - 0.5));
					mirrored = textureLod(screen_tex, uv, 1.0).rgb;
					found = edge.x * edge.y;
					break;
				}
			}
		}
	}
	float facing = clamp(dot(VIEW, nv), 0.0, 1.0);
	float shine = 0.02 + 0.98 * pow(1.0 - facing, 5.0);
	found *= 1.0 - foam;

	// Ice: grey-white, cracked, with snow blown over it.
	float crack = smoothstep(0.03, 0.0, abs(noise(wp.xz * 0.16) - 0.5)) + 0.6 * smoothstep(0.025, 0.0, abs(noise(wp.xz * 0.5 + 40.0) - 0.5));
	float drift = smoothstep(0.4, 0.75, noise(wp.xz * 0.07 + 5.0) * 0.7 + noise(wp.xz * 0.6) * 0.3);
	vec3 icy = mix(mix(vec3(0.2, 0.28, 0.3), vec3(0.6, 0.68, 0.7), clamp(crack, 0.0, 1.0) * 0.5), vec3(0.8, 0.83, 0.87), drift);

	EMISSION = (under * clear * (1.0 - foam) * (1.0 - shine) + mirrored * shine * found) * (1.0 - frozen);
	ALBEDO = mix(mix(colour * (1.0 - clear.g), vec3(0.75), foam), icy, frozen);
	ROUGHNESS = mix(mix(0.05, 0.6, foam), mix(0.22, 0.8, drift), frozen);
	METALLIC = 0.0;
	SPECULAR = 0.5 * (1.0 - found);
	NORMAL = nv;
}
