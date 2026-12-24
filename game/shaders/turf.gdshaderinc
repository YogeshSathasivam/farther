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
