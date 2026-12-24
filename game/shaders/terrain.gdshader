shader_type spatial;
// The land. Vertex data from the world generator says how much rock, sand,
// snow, bare earth, farmland, moisture and road each point has. Scanned
// ground textures give the detail; colours are steered per area so the same
// textures serve every region.
global uniform vec3 world_origin;
global uniform float wetness;
global uniform float snow_cover;
global uniform vec3 season_tint;

uniform bool use_textures = false;
uniform sampler2DArray tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray tex_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray tex_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 layer_mean[8];
uniform float detail_distance = 70.0;
// The middles of nearby towns and cities (world x, world z, radius): open asphalt squares where the streets meet.
uniform vec4 town_squares[6];

// Layers: 0 grass, 1 dry grass, 2 forest floor, 3 rock, 4 sand, 5 snow, 6 earth, 7 gravel
const float TILE[8] = float[8](2.6, 2.4, 3.2, 7.0, 3.4, 4.5, 3.0, 2.6);

varying vec3 wp;
varying vec3 wn;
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
	wn = NORMAL;
	splat = COLOR;
	road_farm = UV;
	moist_trees = UV2;
}

void fragment() {
	float dist = length(VERTEX);
	vec3 n = normalize(wn);
	float n_big = fbm(wp.xz * 0.012);
	float n_mid = fbm(wp.xz * 0.11);
	float near = clamp(1.0 - dist / detail_distance, 0.0, 1.0);
	float n_fine = mix(0.5, fbm(wp.xz * 1.9), near);

	// How much of each layer, and the colour each should have here.
	float w[8];
	vec3 tint[8];
	float lush = smoothstep(0.22, 0.5, moist_trees.x + (n_big - 0.5) * 0.3 + (n_mid - 0.5) * 0.12);
	float farm = smoothstep(0.02, 0.2, road_farm.y);
	float crop = clamp((road_farm.y - 0.25) / 0.75, 0.0, 1.0);
	vec3 season = season_tint;
	tint[0] = mix(vec3(0.105, 0.165, 0.04), vec3(0.06, 0.135, 0.03), n_big) * season;
	tint[1] = mix(vec3(0.27, 0.235, 0.105), vec3(0.2, 0.2, 0.075), n_big) * mix(vec3(1.0), season, 0.5);
	// Each field has its own crop.
	vec3 crop_col = mix(vec3(0.11, 0.2, 0.045), vec3(0.42, 0.34, 0.12), smoothstep(0.35, 0.75, crop));
	float rows = 0.9 + 0.1 * sin(wp.x * 2.2 + wp.z * 1.3) * near;
	tint[0] = mix(tint[0], crop_col * rows, farm);
	tint[1] = mix(tint[1], crop_col * rows, farm);
	lush = mix(lush, 1.0 - smoothstep(0.35, 0.75, crop), farm);
	tint[2] = vec3(0.07, 0.058, 0.032) * (0.8 + 0.4 * n_mid);
	float strata = 0.82 + 0.18 * noise(vec2(wp.y * 0.35 + n_mid * 2.0, 0.5));
	tint[3] = mix(vec3(0.2, 0.19, 0.18), vec3(0.3, 0.27, 0.235), n_mid) * strata;
	tint[4] = mix(vec3(0.5, 0.42, 0.29), vec3(0.6, 0.5, 0.33), n_big);
	tint[5] = vec3(0.82, 0.85, 0.9);
	tint[6] = vec3(0.16, 0.12, 0.08) * (0.8 + 0.4 * n_mid);
	tint[7] = vec3(0.27, 0.245, 0.21);

	w[0] = lush;
	w[1] = 1.0 - lush;
	for (int i = 2; i < 8; i++) {
		w[i] = 0.0;
	}
	float cover[6];
	cover[0] = clamp(moist_trees.y * 0.85, 0.0, 0.8) * (1.0 - farm) * smoothstep(0.25, 0.6, n_mid * 0.6 + n_fine * 0.4); // forest floor, in patches
	cover[4] = max(splat.a, farm * smoothstep(0.88, 0.95, crop)); // bare earth
	cover[2] = splat.g; // sand
	cover[1] = splat.r; // rock
	float road = road_farm.x;
	cover[5] = smoothstep(0.55, 0.85, road + (n_fine - 0.5) * 0.3) * 0.9; // gravel shoulder, about a metre and a half wide
	float snow = max(splat.b, snow_cover * smoothstep(0.5, 0.8, n.y + (n_fine - 0.5) * 0.2) * (1.0 - splat.g * 0.5));
	cover[3] = snow;
	// Applied in this order, each over the ones before.
	const int ORDER[6] = int[6](2, 6, 4, 3, 7, 5);
	const int COVER_OF[6] = int[6](0, 4, 2, 1, 5, 3);
	for (int k = 0; k < 6; k++) {
		float c = clamp(cover[COVER_OF[k]], 0.0, 1.0);
		for (int i = 0; i < 8; i++) {
			w[i] *= 1.0 - c;
		}
		w[ORDER[k]] += c;
	}

	vec3 col = vec3(0.0);
	vec3 nrm = vec3(0.0, 0.0, 1.0);
	float rough = 0.0;
	float ao = 1.0;
	if (use_textures) {
		nrm = vec3(0.0);
		ao = 0.0;
		vec2 uv = wp.xz;
		vec2 dx = dFdx(uv);
		vec2 dy = dFdy(uv);
		// Rock on steep ground is textured from the side so it does not stretch.
		vec3 an = abs(n);
		float side = smoothstep(0.45, 0.75, max(an.x, an.z));
		vec2 uv_side = an.x > an.z ? wp.zy : wp.xy;
		vec2 sdx = dFdx(uv_side);
		vec2 sdy = dFdy(uv_side);
		for (int i = 0; i < 8; i++) {
			if (w[i] < 0.004) {
				continue;
			}
			float layer = float(i);
			float s = 1.0 / TILE[i];
			vec3 a_far = textureGrad(tex_albedo, vec3(uv * s * 0.09, layer), dx * s * 0.09, dy * s * 0.09).rgb;
			vec3 a = a_far;
			vec3 nm = vec3(0.5, 0.5, 1.0);
			vec3 arm = vec3(1.0, 0.9, 0.0);
			if (near > 0.0) {
				vec2 u = uv * s;
				vec2 gx = dx * s;
				vec2 gy = dy * s;
				if (i == 3 && side > 0.0) {
					vec3 a_s = textureGrad(tex_albedo, vec3(uv_side * s, layer), sdx * s, sdy * s).rgb;
					vec3 a_t = textureGrad(tex_albedo, vec3(u, layer), gx, gy).rgb;
					a = mix(a_far, mix(a_t, a_s, side), near);
				} else {
					a = mix(a_far, textureGrad(tex_albedo, vec3(u, layer), gx, gy).rgb, near);
				}
				nm = textureGrad(tex_normal, vec3(u, layer), gx, gy).rgb;
				arm = textureGrad(tex_arm, vec3(u, layer), gx, gy).rgb;
			}
			vec3 detail = clamp(a / max(layer_mean[i], vec3(0.01)), 0.0, 3.0);
			float lum = dot(detail, vec3(0.3333));
			detail = mix(vec3(lum), detail, 0.55);
			col += tint[i] * detail * w[i];
			nrm += mix(vec3(0.0, 0.0, 1.0), nm * 2.0 - 1.0, near) * w[i];
			rough += mix(0.9, arm.g, near) * w[i];
			ao += mix(1.0, arm.r, near * 0.8) * w[i];
		}
		col *= 0.9 + 0.2 * n_mid;
	} else {
		for (int i = 0; i < 8; i++) {
			col += tint[i] * w[i];
			rough += (i == 3 ? 0.8 : 0.95) * w[i];
		}
		col *= (0.75 + 0.5 * n_mid) * (0.8 + 0.4 * n_fine);
	}

	// Town squares: asphalt between the pavements where streets meet, rather than a gravel apron.
	float square = 0.0;
	for (int i = 0; i < 6; i++) {
		vec4 t = town_squares[i];
		if (t.z > 0.5) {
			float d = length(wp.xz - t.xy);
			square = max(square, 1.0 - smoothstep(t.z - 1.5, t.z + (n_fine - 0.5) * 1.2, d));
		}
	}
	if (square > 0.001) {
		float blot = fbm(wp.xz * 0.35 + 9.0);
		float seam = smoothstep(0.492, 0.5, noise(wp.xz * 0.8 + 31.0)) * (1.0 - smoothstep(0.5, 0.508, noise(wp.xz * 0.8 + 31.0)));
		vec3 tar = vec3(0.05, 0.05, 0.052) * (0.8 + 0.35 * n_fine) * (0.85 + 0.3 * blot);
		tar = mix(tar, vec3(0.02), seam * 0.7 * near);
		tar = mix(tar, vec3(0.86, 0.88, 0.92), snow * 0.9);
		col = mix(col, tar, square);
		rough = mix(rough, 0.86, square);
		ao = mix(ao, 0.85, square);
		nrm = mix(nrm, vec3(0.0, 0.0, 1.0), square * 0.8);
	}

	// The road itself, where no road mesh is drawn far away.
	col = mix(col, vec3(0.07, 0.07, 0.075), smoothstep(0.93, 0.995, road) * smoothstep(1800.0, 2300.0, dist));

	float wet = wetness * (1.0 - snow);
	col *= 1.0 - 0.35 * wet;
	ALBEDO = col;
	ROUGHNESS = mix(rough, 0.5, wet * 0.6);
	SPECULAR = 0.2;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	// Fine surface relief from the textures, laid over the shape of the land.
	vec3 nw = normalize(vec3(n.x + nrm.x * 0.9, n.y * max(nrm.z, 0.3), n.z - nrm.y * 0.9));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}
