shader_type spatial;
// The land. Vertex data from the world generator says how much rock, sand,
// snow, bare earth, farmland, moisture and road each point has.
global uniform vec3 world_origin;
global uniform float wetness;
global uniform float snow_cover;

varying vec3 wp;
varying vec4 splat;
varying vec2 road_farm;
varying vec2 moist_trees;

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

float fbm(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.03 + 17.0) * 0.3 + noise(p * 4.1 + 41.0) * 0.2;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + world_origin;
	splat = COLOR;
	road_farm = UV;
	moist_trees = UV2;
}

void fragment() {
	float dist = length(VERTEX);
	float n_big = fbm(wp.xz * 0.012);
	float n_mid = fbm(wp.xz * 0.11);
	float n_fine = fbm(wp.xz * 1.9) * clamp(1.0 - dist / 160.0, 0.0, 1.0) + 0.5 * clamp(dist / 160.0, 0.0, 1.0);

	vec3 grass_dry = vec3(0.26, 0.25, 0.11);
	vec3 grass_lush = vec3(0.09, 0.19, 0.045);
	float lush = clamp(moist_trees.x * 1.25 - 0.1 + (n_big - 0.5) * 0.5, 0.0, 1.0);
	vec3 col = mix(grass_dry, grass_lush, lush) * (0.75 + 0.5 * n_mid) * (0.8 + 0.4 * n_fine);

	// Farmland: each field has its own crop colour.
	float farm = smoothstep(0.02, 0.2, road_farm.y);
	float tint = clamp((road_farm.y - 0.25) / 0.75, 0.0, 1.0);
	vec3 crop = mix(vec3(0.16, 0.24, 0.07), vec3(0.46, 0.38, 0.14), smoothstep(0.35, 0.75, tint));
	crop = mix(crop, vec3(0.22, 0.15, 0.09), smoothstep(0.88, 0.95, tint));
	float rows = 0.9 + 0.1 * sin(wp.x * 2.2 + wp.z * 1.3) * clamp(1.0 - dist / 120.0, 0.0, 1.0);
	col = mix(col, crop * rows * (0.85 + 0.3 * n_mid), farm);

	// Forest floor darkens under trees.
	col = mix(col, vec3(0.06, 0.085, 0.035) * (0.7 + 0.6 * n_mid), clamp(moist_trees.y * 0.75, 0.0, 0.7));
	vec3 dirt = vec3(0.19, 0.14, 0.09) * (0.7 + 0.6 * n_fine);
	col = mix(col, dirt, splat.a);
	vec3 sand = vec3(0.56, 0.47, 0.31) * (0.85 + 0.3 * n_mid);
	col = mix(col, sand, splat.g);
	float strata = 0.8 + 0.2 * noise(vec2(wp.y * 0.35 + n_mid * 2.0, 0.5));
	vec3 rock = mix(vec3(0.23, 0.215, 0.2), vec3(0.34, 0.31, 0.27), n_mid) * strata * (0.75 + 0.5 * n_fine);
	col = mix(col, rock, splat.r);
	float snow = max(splat.b, snow_cover * smoothstep(0.55, 0.8, NORMAL.y) * (1.0 - splat.g * 0.5));
	col = mix(col, vec3(0.86, 0.88, 0.92), snow);

	// Earth shoulder beside roads, and the road itself where no road mesh is drawn far away.
	float road = road_farm.x;
	col = mix(col, vec3(0.16, 0.135, 0.1) * (0.75 + 0.5 * n_fine), smoothstep(0.35, 0.95, road) * 0.8);
	col = mix(col, vec3(0.07, 0.07, 0.075), smoothstep(0.93, 0.995, road) * smoothstep(1800.0, 2300.0, dist));

	float wet = wetness * (1.0 - snow);
	col *= 1.0 - 0.3 * wet;
	ALBEDO = col;
	ROUGHNESS = mix(mix(0.95, 0.7, splat.r * 0.5), 0.55, wet * 0.6);
	SPECULAR = 0.3;
}
