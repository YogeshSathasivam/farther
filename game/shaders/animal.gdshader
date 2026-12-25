shader_type spatial;
render_mode cull_back;
// Animals: legs, neck, tail and wings are turned here from a step phase, so a herd is one draw. Made by
// tools/art/people/animals.py; moved by game/people/animals.gd.
//   CUSTOM0  chain (0 body, 1 neck, 2-5 legs FL FR HL HR, 6 tail, 7 8 wings) and how much its joints turn a point
//   UV       kind (0 coat, 1 horn, 2 eye, 3 wing), daylight that reaches the point
//   INSTANCE_CUSTOM  step phase, gait (0 stand, 1 walk, 2 trot, 3 gallop; parts are mixed), seed, spare
//   COLOR    head down 0..1, head turned -1..1, wings folded 0..1 or tail, shown 0..1

uniform vec4 fore_a; // y, z of the shoulder and the knee
uniform vec4 fore_b; // y, z of the fetlock
uniform vec4 hind_a; // hip and stifle
uniform vec4 hind_b; // hock
uniform vec4 neck; // y, z of its root and of the poll
uniform vec2 tail;
uniform vec4 graze; // how far the three neck joints bend to reach the ground, and how much the neck stretches
uniform float leg_x = 0.1;
uniform int coat = 0; // 0 cow, 1 sheep, 2 horse, 3 deer, 4 dog, 5 bird
uniform float wet = 0.0;
uniform float snow = 0.0;

varying vec3 rest;
varying vec3 rest_normal;
varying flat vec2 info; // seed, shown
varying vec2 kind;

const vec4 WALK = vec4(0.25, 0.75, 0.0, 0.5);
const vec4 TROT = vec4(0.0, 0.5, 0.5, 0.0);
const vec4 GALLOP = vec4(0.55, 0.68, 0.0, 0.12);

void turn(inout vec3 p, inout vec3 n, inout vec3 t, vec2 at, float a) {
	float c = cos(a), s = sin(a);
	p.yz = at + vec2((p.y - at.x) * c - (p.z - at.y) * s, (p.y - at.x) * s + (p.z - at.y) * c);
	n.yz = vec2(n.y * c - n.z * s, n.y * s + n.z * c);
	t.yz = vec2(t.y * c - t.z * s, t.y * s + t.z * c);
}

// Foot forward 1 to back -1 on the ground at an even pace, then quickly forward through the air.
float stride(float phase, float duty, out float lift) {
	float p = fract(phase);
	if (p < duty) {
		lift = 0.0;
		return 1.0 - 2.0 * p / duty;
	}
	float t = (p - duty) / (1.0 - duty);
	lift = sin(3.14159 * t);
	return -cos(3.14159 * t);
}

void vertex() {
	rest = VERTEX;
	rest_normal = NORMAL;
	kind = UV;
	info = vec2(INSTANCE_CUSTOM.z, COLOR.a);
	float phase = INSTANCE_CUSTOM.x;
	float gait = INSTANCE_CUSTOM.y;
	float move = clamp(gait, 0.0, 1.0);
	float trot = clamp(gait - 1.0, 0.0, 1.0);
	float run = clamp(gait - 2.0, 0.0, 1.0);
	int chain = int(CUSTOM0.x + 0.5);
	vec3 w = CUSTOM0.yzw;
	vec3 p = VERTEX, n = NORMAL, t = TANGENT;
	float breath = sin(TIME * 1.7 + info.x * 40.0);
	if (chain >= 2 && chain <= 5) {
		int leg = chain - 2;
		bool hind = leg >= 2;
		float ph = phase + mix(mix(WALK[leg], TROT[leg], step(0.5, trot)), GALLOP[leg], step(0.5, run));
		float duty = mix(mix(0.62, 0.46, trot), 0.30, run);
		float lift;
		float swing = stride(ph, duty, lift) * move;
		lift *= move;
		float reach = mix(mix(0.33, 0.40, trot), 0.62, run);
		float up = mix(mix(0.8, 1.15, trot), 1.5, run);
		vec4 a = hind ? hind_a : fore_a;
		vec2 b = hind ? hind_b.xy : fore_b.xy;
		float hip = swing * reach + lift * (hind ? 0.32 : 0.22) * up;
		if (hind) {
			turn(p, n, t, b, w.z * lift * 0.85 * up);
			turn(p, n, t, a.zw, -w.y * lift * 0.80 * up);
		} else {
			turn(p, n, t, b, -w.z * lift * 0.9 * up);
			turn(p, n, t, a.zw, -w.y * lift * 0.95 * up);
		}
		if (coat == 5) {
			hip = -1.35 * (1.0 - COLOR.b); // in the air the legs lie back under the tail
		}
		turn(p, n, t, a.xy, w.x * hip);
		// The leg swings on a circle, the ground is flat: it stretches a little at both ends.
		p.y -= w.x * a.x * (1.0 - cos(swing * reach)) * clamp((a.x - VERTEX.y) / a.x, 0.0, 1.0) * (1.0 - lift);
	} else if (chain == 1) {
		vec2 root = neck.xy, poll = neck.zw;
		vec2 mid = mix(root, poll, 0.5);
		float down = COLOR.r;
		float nod = sin(phase * 12.566 + 1.0) * mix(0.035, 0.012, trot) * move;
		float chew = down * sin(TIME * 5.0 + info.x * 30.0) * 0.012;
		turn(p, n, t, poll, w.z * (graze.z * down + chew * 3.0));
		turn(p, n, t, mid, w.y * (graze.y * down + nod));
		turn(p, n, t, root, w.x * (graze.x * down + nod + run * 0.12 * sin(phase * 6.283)));
		p.y -= graze.w * down * w.y;
		float yaw = COLOR.g * 0.9 * w.y;
		float c = cos(yaw), s = sin(yaw);
		p.xz = vec2(0.0, root.y) + vec2(p.x * c + (p.z - root.y) * s, -p.x * s + (p.z - root.y) * c);
		n.xz = vec2(n.x * c + n.z * s, -n.x * s + n.z * c);
	} else if (chain == 6) {
		float swish = sin(TIME * 2.3 + info.x * 50.0) * (0.10 + 0.35 * step(0.6, sin(TIME * 0.7 + info.x * 90.0)));
		turn(p, n, t, tail, w.x * (0.06 * move + 0.7 * run * 0.6 + float(coat == 4) * 0.3));
		p.x += (w.x * 0.35 + w.y) * swish * (tail.x * 0.18);
	} else if (chain >= 7) {
		// Wings: down slowly, up quickly, the tip a little late.
		float side = chain == 7 ? -1.0 : 1.0;
		float fold = COLOR.b;
		float beat = phase * 6.283;
		float a1 = (sin(beat) * 0.75 + 0.12) * move;
		float a2 = (sin(beat - 0.9) * 0.55 - 0.05) * move;
		vec2 wrist = vec2(0.22 * side, 0.165), root = vec2(0.03 * side, 0.165);
		float a = a2 * w.y * side;
		float c = cos(a), s = sin(a);
		p.xy = wrist + vec2((p.x - wrist.x) * c - (p.y - wrist.y) * s, (p.x - wrist.x) * s + (p.y - wrist.y) * c);
		n.xy = vec2(n.x * c - n.y * s, n.x * s + n.y * c);
		a = a1 * w.x * side;
		c = cos(a);
		s = sin(a);
		p.xy = root + vec2((p.x - root.x) * c - (p.y - root.y) * s, (p.x - root.x) * s + (p.y - root.y) * c);
		n.xy = vec2(n.x * c - n.y * s, n.x * s + n.y * c);
		// Folded they lie along the back.
		vec3 q = vec3(side * (0.040 + 0.012 * sin(VERTEX.z * 30.0) - 0.022 * smoothstep(0.1, 0.45, abs(VERTEX.x))), 0.165 - 0.03 * abs(VERTEX.z) / 0.1 + (VERTEX.z + 0.02) * -0.18, -0.06 + abs(VERTEX.x) * 0.52 + VERTEX.z * 0.3);
		p = mix(p, q, fold);
		n = normalize(mix(n, vec3(side, 0.5, 0.0), fold));
	}
	if (chain <= 1 && coat != 5) {
		p.x += NORMAL.x * breath * 0.004 * fore_a.x * (1.0 - w.x);
	}
	// The whole body rises and falls with the steps, and rocks at a gallop.
	float bob = (abs(sin(phase * 6.283)) * 0.03 * trot * (1.0 - run) + sin(phase * 6.283 + 2.0) * 0.06 * run) * fore_a.x;
	if (coat == 5) {
		bob = -sin(phase * 6.283) * 0.02 * move;
	}
	p.y += bob;
	VERTEX = p;
	NORMAL = normalize(n);
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise(vec3 x) {
	vec3 i = floor(x), f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	if (info.y < 0.999) {
		// Coming and going in a fine grain, as people do.
		float g = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		if (g > info.y) {
			discard;
		}
	}
	float s = info.x;
	float s2 = fract(s * 7.31), s3 = fract(s * 13.7), s4 = fract(s * 29.3);
	vec3 p = rest;
	float h = p.y / max(fore_a.x, 0.01); // 1 at the shoulder
	float far = length(VERTEX);
	float fine = smoothstep(30.0, 6.0, far);
	vec3 col = vec3(0.3);
	float rough = 0.78;
	float hair = noise(p * vec3(160.0, 60.0, 60.0) / fore_a.x) * 0.5 + noise(p * vec3(40.0, 14.0, 14.0) / fore_a.x) * 0.5;
	float muzzle = smoothstep(neck.w - 0.28 * fore_a.x, neck.w - 0.42 * fore_a.x, p.z);
	if (coat == 0) {
		vec3 dark = s2 < 0.55 ? vec3(0.020, 0.018, 0.017) : (s2 < 0.85 ? vec3(0.16, 0.062, 0.026) : vec3(0.33, 0.20, 0.10));
		vec3 pale = vec3(0.72, 0.67, 0.58);
		float n = noise(p * 2.3 + s * 60.0) * 0.72 + noise(p * 6.1 + s * 20.0) * 0.28;
		float patchy = s3 < 0.72 ? smoothstep(-0.012, 0.012, n - mix(0.38, 0.62, s4)) : 0.0;
		patchy *= smoothstep(0.33, 0.45, h + 0.1 * n); // white legs
		if (s3 >= 0.72) {
			patchy = 1.0; // one colour all over
		}
		patchy *= 1.0 - float(s3 < 0.72) * smoothstep(0.035, 0.02, abs(p.x)) * step(p.z, neck.w - 0.1); // a blaze
		col = mix(pale, dark, patchy);
		col = mix(col, vec3(0.36, 0.20, 0.17), muzzle * 0.75);
		float udder = smoothstep(0.72, 0.62, p.y) * step(0.25, p.z) * step(p.z, 0.56) * step(abs(p.x), 0.13);
		col = mix(col, vec3(0.55, 0.32, 0.27), udder);
	} else if (coat == 1) {
		bool black = s2 < 0.28;
		vec3 wool = mix(vec3(0.50, 0.45, 0.36), vec3(0.62, 0.58, 0.49), s3);
		float body = smoothstep(0.40, 0.55, h) * smoothstep(neck.w - 0.06, neck.w + 0.03, p.z);
		float curl = noise(p * 42.0) * 0.6 + noise(p * 90.0) * 0.4;
		vec3 face = black ? vec3(0.030, 0.026, 0.024) : vec3(0.55, 0.49, 0.40);
		col = mix(face, wool * (0.62 + 0.6 * curl), body);
		rough = 0.95;
		hair = 0.5;
	} else if (coat == 2) {
		vec3 base = s2 < 0.38 ? vec3(0.115, 0.045, 0.020) : (s2 < 0.65 ? vec3(0.20, 0.075, 0.028) : (s2 < 0.82 ? vec3(0.018, 0.015, 0.014) : vec3(0.42, 0.40, 0.38)));
		vec3 points_ = s2 < 0.38 || s2 > 0.65 && s2 < 0.82 ? vec3(0.012) : (s2 < 0.65 ? base * 0.8 : vec3(0.12));
		float low = smoothstep(0.46, 0.30, h);
		col = mix(base, points_, low * 0.9);
		col *= 0.85 + 0.35 * smoothstep(0.5, 1.1, h);
		float dapple = s2 > 0.82 ? smoothstep(0.45, 0.65, noise(p * 13.0)) * 0.25 : 0.0;
		col *= 1.0 + dapple;
		if (s3 < 0.6) {
			col = mix(col, vec3(0.68, 0.64, 0.58), smoothstep(0.030, 0.020, abs(p.x)) * step(p.z, neck.w - 0.07) * smoothstep(1.42, 1.5, p.y));
		}
		int leg = int(p.x > 0.0) + 2 * int(p.z > 0.0);
		if (fract(s4 * float(3 + leg * 5)) < 0.35) {
			col = mix(col, vec3(0.68, 0.64, 0.58), smoothstep(0.24, 0.20, h) * step(0.06, h));
		}
		float mane = step(abs(p.x), 0.027) * step(p.z, -0.48) * smoothstep(-0.02, 0.03, p.y - mix(1.42, 1.90, clamp((-p.z - 0.5) / 0.6, 0.0, 1.0)));
		float brush = step(0.93, p.z);
		vec3 long_ = s2 > 0.82 ? vec3(0.35, 0.33, 0.31) : (s2 < 0.65 && s2 > 0.38 ? base * 0.75 : vec3(0.012));
		col = mix(col, long_, max(mane, brush));
		rough = mix(0.55, 0.8, max(mane, brush));
		col = mix(col, vec3(0.05, 0.04, 0.038), muzzle * 0.0 + smoothstep(1.46, 1.40, p.y) * step(p.z, -1.42) * 0.8);
	} else if (coat == 3) {
		col = mix(vec3(0.20, 0.098, 0.044), vec3(0.15, 0.092, 0.055), s2);
		float under = smoothstep(0.1, -0.6, rest_normal.y) * smoothstep(0.55, 0.75, h);
		col = mix(col, vec3(0.44, 0.35, 0.25), under * 0.7);
		float rump = smoothstep(0.46, 0.54, p.z) * smoothstep(0.20, 0.10, abs(p.x)) * smoothstep(0.72, 0.85, p.y);
		col = mix(col, vec3(0.62, 0.52, 0.38), rump * 0.85);
		col = mix(col, vec3(0.03), smoothstep(-0.915, -0.93, p.z) * step(p.y, 1.36));
		col = mix(col, vec3(0.40, 0.33, 0.25), smoothstep(-0.80, -0.86, p.z) * smoothstep(1.35, 1.32, p.y) * 0.7);
	} else if (coat == 4) {
		vec3 base = s2 < 0.25 ? vec3(0.022, 0.018, 0.016) : (s2 < 0.55 ? vec3(0.42, 0.24, 0.10) : (s2 < 0.75 ? vec3(0.14, 0.060, 0.026) : vec3(0.60, 0.54, 0.45)));
		vec3 other = s3 < 0.5 ? base : (s2 > 0.75 ? vec3(0.10, 0.05, 0.03) : vec3(0.62, 0.57, 0.50));
		float n = noise(p * 6.0 + s * 40.0);
		float white = max(smoothstep(0.46, 0.40, h), max(smoothstep(0.02, 0.045, 0.06 - abs(p.x)) * step(p.z, -0.26) * smoothstep(0.0, 0.1, -rest_normal.z), smoothstep(0.60, 0.62, n)));
		col = mix(base, other, white);
		col = mix(col, vec3(0.012), smoothstep(-0.542, -0.548, p.z));
	} else {
		bool gull = s2 > 0.7;
		vec3 back = gull ? vec3(0.33, 0.35, 0.38) : (s2 > 0.35 ? vec3(0.17, 0.18, 0.20) : vec3(0.014, 0.014, 0.017));
		vec3 below = gull ? vec3(0.75) : back * 1.15;
		col = mix(below, back, smoothstep(-0.2, 0.3, rest_normal.y));
		col = mix(col, gull ? vec3(0.02) : back * 0.5, smoothstep(0.34, 0.42, abs(p.x)));
		if (s2 > 0.35 && !gull && p.z < -0.08 && kind.x < 0.5) {
			col = mix(vec3(0.05, 0.13, 0.09), vec3(0.12, 0.06, 0.14), smoothstep(-0.4, 0.6, rest_normal.x));
			rough = 0.4;
		}
		col = mix(col, gull ? vec3(0.65, 0.42, 0.04) : vec3(0.03), smoothstep(-0.185, -0.192, p.z));
		if (p.y < 0.075) {
			col = vec3(0.30, 0.11, 0.07);
		}
	}
	if (coat < 4 && h < 0.062) {
		col = vec3(0.035, 0.030, 0.026); // hooves
		rough = 0.55;
	}
	col *= mix(1.0, 0.72 + 0.56 * hair, fine);
	float dirt = smoothstep(0.42, 0.05, h) * 0.35 * float(coat < 4);
	col = mix(col, vec3(0.13, 0.095, 0.06), dirt * noise(p * 9.0 + s * 9.0));
	SPECULAR = 0.35;
	if (kind.x > 0.5 && kind.x < 1.5) {
		col = coat == 3 ? vec3(0.17, 0.12, 0.075) * (0.7 + 0.6 * noise(p * 40.0)) : vec3(0.42, 0.37, 0.28);
		rough = 0.6;
	} else if (kind.x > 1.5 && kind.x < 2.5) {
		col = vec3(0.010, 0.007, 0.005);
		rough = 0.08;
		SPECULAR = 0.5;
	}
	col *= mix(1.0, 0.72, wet);
	col = mix(col, vec3(0.80, 0.83, 0.88), snow * smoothstep(0.75, 0.95, rest_normal.y) * 0.5 * float(kind.x < 0.5));
	ALBEDO = col;
	ROUGHNESS = mix(rough, 0.45, wet * 0.6);
	AO = kind.y;
	AO_LIGHT_AFFECT = 0.55;
	// Light round the edge of the coat, as fur has.
	if (kind.x < 0.5 && coat != 5) {
		RIM = 0.25;
		RIM_TINT = 0.7;
	}
}
