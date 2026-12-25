shader_type spatial;
// Car paint: a coloured base with metal flakes under a glassy clear coat, dirt that gathers low
// down, and drops of rain on top.
render_mode specular_schlick_ggx;

global uniform samplerCube car_env; // what stands around the car (car_probe.gd)
global uniform float car_env_on;

uniform vec3 colour : source_color = vec3(0.1, 0.2, 0.5);
uniform vec3 edge_colour : source_color = vec3(0.1, 0.2, 0.5); // pearl: the tint seen at a glancing angle
uniform float pearl : hint_range(0.0, 1.0) = 0.0;
uniform float metal : hint_range(0.0, 1.0) = 0.6;
uniform float flake : hint_range(0.0, 1.0) = 0.5;
uniform float rough : hint_range(0.0, 1.0) = 0.35;
uniform float coat : hint_range(0.0, 1.0) = 1.0;
uniform float coat_rough : hint_range(0.0, 1.0) = 0.02;
uniform float weave : hint_range(0.0, 1.0) = 0.0; // carbon fibre
uniform float dirt : hint_range(0.0, 1.0) = 0.0;
uniform vec3 dirt_colour : source_color = vec3(0.23, 0.19, 0.14);
uniform float wet : hint_range(0.0, 1.0) = 0.0;
uniform float rain : hint_range(0.0, 1.0) = 0.0;
// Traffic has few points in its doors. A small picture of the true slope of its sides keeps what they mirror smooth:
// lean up, lean forward, how far out the side stands, and whether there is one (tools/art/vehicles/body.py).
uniform sampler2D slope : filter_linear_mipmap, repeat_disable;
uniform vec4 slope_box = vec4(0.0); // nose, top, 1 / length, 1 / height; nothing when the length is 0

varying vec3 at;
varying vec3 side;
varying vec3 coat_normal; // the clear coat is smooth even where flakes lie under it

vec3 hash3(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash3(i).x, hash3(i + vec3(1, 0, 0)).x, f.x), mix(hash3(i + vec3(0, 1, 0)).x, hash3(i + vec3(1, 1, 0)).x, f.x), f.y);
	float b = mix(mix(hash3(i + vec3(0, 0, 1)).x, hash3(i + vec3(1, 0, 1)).x, f.x), mix(hash3(i + vec3(0, 1, 1)).x, hash3(i + vec3(1, 1, 1)).x, f.x), f.y);
	return mix(a, b, f.z);
}

void vertex() {
	at = VERTEX;
	side = NORMAL;
}

void fragment() {
	float ao = COLOR.r;
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	vec3 base = mix(colour, edge_colour, pearl * pow(1.0 - facing, 1.6));
	float m = metal;
	float r = rough;
	vec3 n = NORMAL;
	if (slope_box.z > 0.0) {
		vec4 s = texture(slope, vec2((at.z - slope_box.x) * slope_box.z, (slope_box.y - at.y) * slope_box.w));
		vec3 own = normalize(side);
		float on = smoothstep(0.35, 0.6, abs(own.x)) * smoothstep(0.5, 0.95, s.a) * (1.0 - smoothstep(0.025, 0.045, abs(abs(at.x) - s.b * 1.5)));
		vec2 lean = (s.rg - 0.5) * 1.9;
		vec3 there = vec3(sign(own.x) * sqrt(max(1.0 - dot(lean, lean), 0.0)), lean.x, -lean.y);
		n = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(mix(own, there, on), 0.0)).xyz);
	}
	vec3 cn = n;
	// Flakes: tiny mirrors tipped at random. They fade out before they are too small to draw.
	float size = 1400.0;
	float px = length(fwidth(at)) * size;
	float seen = flake * clamp(1.6 - px, 0.0, 1.0);
	if (seen > 0.01) {
		vec3 h = hash3(floor(at * size)) - 0.5;
		n = normalize(n + h * 0.42 * seen);
		base *= 1.0 + (h.x + 0.1) * 0.7 * seen;
	}
	if (weave > 0.01) {
		// Twill: bundles of fibre crossing two over, two under.
		vec3 a = abs(side);
		vec2 q = (a.y > a.x && a.y > a.z) ? at.xz : (a.x > a.z ? at.zy : at.xy);
		q *= 250.0;
		float t = step(2.0, mod(floor(q.x) + floor(q.y), 4.0));
		float blur = clamp(1.5 - length(fwidth(q)) * 0.8, 0.0, 1.0);
		base = mix(vec3(0.018), mix(vec3(0.009), vec3(0.045), t), blur);
		m = mix(0.3, mix(0.2, 0.6, t), blur);
		r = 0.42;
	}
	float grime = 0.0;
	if (dirt > 0.01) {
		float low = 1.0 - smoothstep(0.15, 0.95, at.y);
		float rag = noise(at * 5.0) * 0.6 + noise(at * 21.0) * 0.4;
		grime = clamp(dirt * (low * 1.7 + 0.12) * (0.45 + rag) - (1.0 - dirt) * rag * 0.35, 0.0, 0.94);
	}
	float drops = 0.0;
	if (rain > 0.01) {
		// Beads on flat panels, streaks on upright ones.
		vec3 p = at * vec3(95.0, mix(95.0, 34.0, 1.0 - abs(side.y)), 95.0);
		vec3 c = floor(p);
		vec3 h = hash3(c);
		float d = length(fract(p) - 0.5 - (h - 0.5) * 0.4);
		float big = 0.18 + 0.24 * h.y;
		float fade = clamp(1.5 - length(fwidth(p)) * 0.9, 0.0, 1.0);
		drops = step(h.z, rain * 0.6) * smoothstep(big, big - 0.13, d) * fade;
		vec3 tip = (hash3(c + 7.0) - 0.5) * 0.5 * drops * rain;
		n = normalize(n + tip);
		cn = normalize(cn + tip);
	}
	ALBEDO = mix(base, dirt_colour, grime) * mix(0.35, 1.0, ao);
	METALLIC = m * (1.0 - grime);
	ROUGHNESS = mix(mix(r, 0.95, grime), r * 0.8, wet);
	SPECULAR = 0.5;
	NORMAL = n;
	coat_normal = cn;
	float shell = coat * (1.0 - grime * 0.95);
	// Under the open sky alone the engine's own clear coat does; on the road the coat mirrors the surroundings.
	CLEARCOAT = shell * (1.0 - car_env_on);
	CLEARCOAT_ROUGHNESS = coat_rough;
	if (car_env_on > 0.5) {
		vec3 under = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, n), 0.0)).xyz;
		vec3 over = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, cn), 0.0)).xyz;
		float f = 0.04 + 0.96 * pow(1.0 - clamp(dot(cn, VIEW), 0.0, 1.0), 5.0);
		RADIANCE = vec4(textureLod(car_env, under, ROUGHNESS * 5.0).rgb * (1.0 - f * shell), 1.0);
		EMISSION = textureLod(car_env, over, coat_rough * 5.0).rgb * f * shell * mix(0.3, 1.0, ao);
	}
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
}

float lobe(vec3 n, vec3 h, float nl, float nv, float alpha) {
	float a2 = alpha * alpha;
	float nh = clamp(dot(n, h), 0.0, 1.0);
	float d = nh * nh * (a2 - 1.0) + 1.0;
	float v = 0.5 / (mix(2.0 * nl * nv, nl + nv, alpha) + 0.0001);
	return a2 / (PI * d * d) * v;
}

// Colour and flakes below, a sharp clear coat above: two highlights, as on real paint.
void light() {
	vec3 h = normalize(LIGHT + VIEW);
	float lh = clamp(dot(LIGHT, h), 0.0, 1.0);
	float bend = pow(1.0 - lh, 5.0);
	float shell = coat * (1.0 - dirt * 0.4);
	float f = (0.04 + 0.96 * bend) * shell;
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	vec3 sun = LIGHT_COLOR * ATTENUATION;
	DIFFUSE_LIGHT += nl / PI * sun * (1.0 - f);
	vec3 f0 = mix(vec3(0.04), ALBEDO, METALLIC);
	vec3 fresnel = f0 + (1.0 - f0) * bend;
	float nv = clamp(dot(NORMAL, VIEW), 0.001, 1.0);
	SPECULAR_LIGHT += lobe(NORMAL, h, nl, nv, max(ROUGHNESS * ROUGHNESS, 0.02)) * nl * fresnel * sun * SPECULAR_AMOUNT * (1.0 - f);
	float cl = clamp(dot(coat_normal, LIGHT), 0.0, 1.0);
	float cv = clamp(dot(coat_normal, VIEW), 0.001, 1.0);
	SPECULAR_LIGHT += lobe(coat_normal, h, cl, cv, max(coat_rough * coat_rough, 0.022)) * cl * f * sun * SPECULAR_AMOUNT;
}
