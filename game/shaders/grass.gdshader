shader_type spatial;
// Grass blades. Each instance is a tuft; the wind runs across them in waves
// and they thin out with distance.
render_mode cull_disabled;
global uniform vec3 world_origin;
global uniform vec3 wind_vector;
global uniform vec3 season_tint;
global uniform float snow_cover;
global uniform float wetness;

uniform float fade_start = 45.0;
uniform float fade_end = 75.0;

varying vec3 tint;
varying float height_t;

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

void vertex() {
	// Custom data: moisture, crop colour (0 = wild grass), random, nearness to a road.
	float moist = INSTANCE_CUSTOM.x;
	float crop = INSTANCE_CUSTOM.y;
	float rnd = INSTANCE_CUSTOM.z;
	height_t = COLOR.r;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 wo = origin + world_origin;
	float dist = length(origin - CAMERA_POSITION_WORLD);
	// Thin out: each tuft has its own distance at which it is gone.
	float limit = mix(fade_start, fade_end, rnd);
	float keep = 1.0 - smoothstep(limit * 0.8, limit, dist);
	keep *= 1.0 - snow_cover * 0.6;
	// Shorter beside the road, like a mown verge.
	VERTEX.y *= keep * (crop > 0.01 ? 1.0 : 0.6) * mix(1.0, 0.4, smoothstep(0.05, 0.6, INSTANCE_CUSTOM.w));
	VERTEX.xz *= mix(0.4, 1.0, keep);
	// Wind: a slow wave across the land, plus quick local shivers.
	float strength = length(wind_vector.xz);
	vec2 wdir = normalize(wind_vector.xz + vec2(0.0001));
	float wave = sin(dot(wo.xz, wdir) * 0.14 - TIME * (1.2 + strength * 0.12)) * 0.5 + 0.5;
	wave *= noise(wo.xz * 0.05 + TIME * 0.1);
	float lean = (0.06 + 0.035 * strength * wave + 0.012 * strength) * height_t * height_t;
	float shiver = sin(TIME * (3.0 + rnd * 2.0) + rnd * 40.0 + COLOR.g * 9.0) * 0.012 * strength * height_t;
	vec3 offs = vec3(wdir.x, 0.0, wdir.y) * lean + vec3(shiver, 0.0, shiver * 0.6);
	offs.y = -lean * 0.3;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(offs * keep, 0.0)).xyz;

	// Same colours as the ground under it, so the two read as one.
	float n_big = noise(wo.xz * 0.012) * 0.5 + noise(wo.xz * 0.0244 + 17.0) * 0.3 + noise(wo.xz * 0.0492 + 41.0) * 0.2;
	float lush = smoothstep(0.22, 0.5, moist + (n_big - 0.5) * 0.3);
	vec3 green = mix(vec3(0.105, 0.165, 0.04), vec3(0.06, 0.135, 0.03), n_big) * season_tint;
	vec3 dry = mix(vec3(0.27, 0.235, 0.105), vec3(0.2, 0.2, 0.075), n_big) * mix(vec3(1.0), season_tint, 0.5);
	vec3 c = mix(dry, green, lush);
	if (crop > 0.01) {
		float t = (crop - 0.5) * 2.0;
		c = mix(vec3(0.11, 0.2, 0.045), vec3(0.42, 0.34, 0.12), smoothstep(0.35, 0.75, t));
	}
	c *= 0.85 + 0.3 * rnd;
	// Dark at the root, light at the tip, and a dry straw tip on some blades.
	c *= mix(0.5, 1.05, height_t);
	c = mix(c, vec3(0.3, 0.26, 0.12), smoothstep(0.6, 1.0, height_t) * step(0.7, COLOR.g) * 0.3 * (crop > 0.01 ? 0.3 : 1.0));
	c = mix(c, vec3(0.84, 0.86, 0.9), snow_cover * smoothstep(0.2, 0.9, height_t));
	tint = c * (1.0 - 0.25 * wetness);
	// Light it like the ground it stands on, not like thousands of tiny walls.
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.75));
}

void fragment() {
	ALBEDO = tint;
	ROUGHNESS = mix(1.0, 0.6, wetness);
	SPECULAR = 0.04 + 0.2 * wetness;
	BACKLIGHT = tint * 0.35;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	AO = mix(0.5, 1.0, height_t);
	AO_LIGHT_AFFECT = 0.4;
}
