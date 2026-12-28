// The colour of grassland at a place, shared by the ground and by the grass that
// stands on it, so that the two always match.

float turf_hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float turf_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(turf_hash(i), turf_hash(i + vec2(1.0, 0.0)), f.x), mix(turf_hash(i + vec2(0.0, 1.0)), turf_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// wo: place in the world; moist: 0 dry .. 1 wet; n_big: slow drift, 0..1.
// green: 1 where it is lush (used to choose the ground texture too).
vec3 turf_color(vec3 wo, float moist, float n_big, vec3 season, out float green) {
	season = mix(vec3(1.0), season, 0.5); // grass turns less than leaves do
	float n_mid = turf_noise(wo.xz * 0.045 + 7.0);
	float n_small = turf_noise(wo.xz * 0.31 + 90.0);
	green = smoothstep(0.22, 0.5, moist + (n_big - 0.5) * 0.3 + (n_mid - 0.5) * 0.12);
	vec3 lush = mix(vec3(0.118, 0.145, 0.045), vec3(0.068, 0.108, 0.034), n_big) * season;
	vec3 dry = mix(vec3(0.27, 0.235, 0.105), vec3(0.2, 0.2, 0.075), n_big) * mix(vec3(1.0), season, 0.5);
	vec3 c = mix(dry, lush, green);
	// Straw and thin turf in patches.
	c = mix(c, dry * vec3(0.75, 0.8, 0.7), smoothstep(0.5, 0.78, n_small * 0.6 + n_mid * 0.4) * 0.45);
	// Higher up: tawny moor grass, dark heather, and green only in the hollows and wet flushes.
	float high = smoothstep(190.0, 480.0, wo.y + (n_mid - 0.5) * 160.0);
	if (high > 0.0) {
		float n_wide = turf_noise(wo.xz * 0.0065 + 51.0);
		float streak = turf_noise(vec2(wo.x * 0.021 + wo.z * 0.013, wo.y * 0.055));
		vec3 moor = mix(vec3(0.19, 0.155, 0.08), vec3(0.115, 0.115, 0.05), n_wide);
		moor = mix(moor, vec3(0.072, 0.052, 0.04), smoothstep(0.52, 0.7, n_mid * 0.55 + streak * 0.45) * 0.8);
		moor = mix(moor, vec3(0.075, 0.1, 0.035), smoothstep(0.58, 0.74, n_wide * 0.4 + (1.0 - streak) * 0.6) * 0.75);
		c = mix(c, moor * mix(vec3(1.0), season, 0.4), high);
	}
	return c * (0.88 + 0.24 * n_small);
}

// What a field is used for, from its own number: 0 pasture, 1 wheat, 2 rape, 3 maize,
// 4 ploughed or potatoes, 5 vines, 6 orchard. The generator has the same list (world_terrain.h).
int crop_of(float t) {
	return t < 0.3 ? 0 : (t < 0.5 ? 1 : (t < 0.62 ? 2 : (t < 0.74 ? 3 : (t < 0.84 ? 4 : (t < 0.92 ? 5 : 6)))));
}

// Its colour and height in spring, summer, autumn and winter. w: how tall it stands, as a share of its best.
vec4 crop_look(int crop, float season) {
	int s = int(season + 0.5);
	const vec4 EARTH = vec4(0.135, 0.1, 0.066, 0.0);
	if (crop == 1) {
		return s == 0 ? vec4(0.092, 0.142, 0.045, 0.4) : (s == 1 ? vec4(0.44, 0.335, 0.13, 1.0) : (s == 2 ? vec4(0.31, 0.25, 0.135, 0.2) : vec4(0.105, 0.128, 0.052, 0.14)));
	}
	if (crop == 2) {
		return s == 0 ? vec4(0.6, 0.5, 0.03, 1.0) : (s == 1 ? vec4(0.24, 0.225, 0.09, 1.0) : (s == 2 ? vec4(0.095, 0.132, 0.05, 0.2) : vec4(0.088, 0.118, 0.048, 0.15)));
	}
	if (crop == 3) {
		return s == 0 ? mix(EARTH, vec4(0.095, 0.145, 0.05, 0.14), 0.45) : (s == 1 ? vec4(0.08, 0.103, 0.042, 1.0) : (s == 2 ? vec4(0.32, 0.25, 0.115, 0.95) : vec4(0.24, 0.19, 0.11, 0.08)));
	}
	return s == 1 ? vec4(0.084, 0.108, 0.048, 1.0) : EARTH;
}

// The field's own directions: x along the rows, y across them (metres).
vec2 field_axes(vec2 p) {
	return vec2(p.x * 0.906 - p.y * 0.423, p.x * 0.423 + p.y * 0.906);
}
