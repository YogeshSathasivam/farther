shader_type spatial;
// The land. Vertex data from the world generator says how much rock, sand,
// snow, bare earth, farmland, moisture and road each point has. Scanned
// ground textures give the detail; colours are steered per area so the same
// textures serve every region.
#include "res://game/shaders/turf.gdshaderinc"
global uniform vec3 world_origin;
global uniform float wetness;
global uniform float snow_cover;
global uniform vec3 season_tint;
global uniform float season_now;

uniform bool use_textures = false;
uniform sampler2DArray tex_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray tex_normal : filter_linear_mipmap_anisotropic, repeat_enable;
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
varying flat float field; // the number of the field, the same across each triangle
varying vec2 moist_trees;
varying vec4 land; // height over water (0: 1 m below, 1: 5 m above), red rock country, dunes, sea cliffs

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
	field = clamp((UV.y - 0.25) / 0.75, 0.0, 1.0);
	moist_trees = UV2;
	land = CUSTOM0;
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
	float lush;
	vec3 turf = turf_color(wp, moist_trees.x, n_big, season_tint, lush);
	tint[0] = turf;
	tint[1] = turf;
	float farm = smoothstep(0.02, 0.2, road_farm.y);
	// Each field has its own crop, sown in rows, with a pair of wheel tracks every so often.
	int crop = crop_of(field);
	float bare = 0.0;
	if (farm > 0.0) {
		vec2 along = field_axes(wp.xz);
		float width = fwidth(along.y);
		vec3 field_col = turf * mix(vec3(0.95, 1.0, 0.9), vec3(1.1, 1.05, 0.9), fract(field * 37.0));
		if (crop >= 1 && crop <= 4) {
			vec4 look = crop_look(crop, season_now);
			float row = 0.5 + 0.5 * sin(along.y * TAU / 0.9);
			float seen = 1.0 - smoothstep(0.2, 0.6, width);
			field_col = look.rgb * mix(1.0, 0.8 + 0.4 * row, seen * 0.8) * (0.88 + 0.24 * n_mid);
			float lane = abs(abs(mod(along.y, 18.0) - 9.0) - 0.95);
			float track = (1.0 - smoothstep(0.25, 0.4 + width, lane)) * (1.0 - smoothstep(0.5, 3.0, width) * 0.6);
			field_col = mix(field_col, vec3(0.14, 0.108, 0.07), track * 0.8);
			bare = max(track * 0.8, 1.0 - smoothstep(0.0, 0.3, look.w));
			lush = mix(lush, crop == 1 && season_now > 0.5 && season_now < 2.5 ? 0.0 : 1.0, farm);
		} else if (crop == 5) {
			// Earth under the vines, grass between them.
			float row = abs(fract(along.y / 3.0) - 0.5);
			bare = smoothstep(0.32, 0.42, row) * (1.0 - smoothstep(0.8, 2.5, width) * 0.5);
			field_col = mix(field_col, vec3(0.19, 0.14, 0.09), bare);
		}
		bare *= farm;
		tint[0] = mix(tint[0], field_col, farm);
		tint[1] = mix(tint[1], field_col, farm);
	}
	tint[2] = vec3(0.07, 0.058, 0.032) * (0.8 + 0.4 * n_mid);
	// Beyond the last trees that are drawn, woods are the colour of their crowns.
	float canopy = smoothstep(1100.0, 1700.0, dist);
	tint[2] = mix(tint[2], vec3(0.026, 0.042, 0.018) * season_tint * (0.75 + 0.5 * n_mid), canopy);
	float strata = 0.82 + 0.18 * noise(vec2(wp.y * 0.35 + n_mid * 2.0, 0.5));
	tint[3] = mix(vec3(0.2, 0.19, 0.18), vec3(0.3, 0.27, 0.235), n_mid) * strata;
	tint[4] = mix(vec3(0.5, 0.42, 0.29), vec3(0.6, 0.5, 0.33), n_big);
	tint[5] = vec3(0.82, 0.85, 0.9);
	tint[6] = vec3(0.16, 0.12, 0.08) * (0.8 + 0.4 * n_mid);
	tint[7] = vec3(0.205, 0.188, 0.162) * (0.8 + 0.4 * n_mid);

	w[0] = lush;
	w[1] = 1.0 - lush;
	for (int i = 2; i < 8; i++) {
		w[i] = 0.0;
	}
	float cover[6];
	cover[0] = clamp(moist_trees.y * 0.85, 0.0, 0.8) * (1.0 - farm) * mix(smoothstep(0.25, 0.6, n_mid * 0.6 + n_fine * 0.4), 1.15, canopy); // forest floor, in patches
	cover[4] = max(splat.a, bare * 0.85); // bare earth
	cover[2] = splat.g; // sand
	cover[1] = splat.r; // rock
	float road = road_farm.x;
	// Gravel beside the road, about a metre wide, giving way raggedly to the verge.
	cover[5] = smoothstep(0.74, 0.98, road + (n_fine - 0.5) * 0.3 + (n_mid - 0.5) * 0.2) * 0.95;
	// Shingle in places between the tide marks.
	float shore = land.x * 6.0 - 1.0;
	if (splat.g > 0.1 && shore < 2.5) {
		cover[5] = max(cover[5], splat.g * smoothstep(0.56, 0.7, noise(wp.xz * 0.017 + 5.0) + (n_mid - 0.5) * 0.3) * smoothstep(0.1, 0.5, shore) * (1.0 - smoothstep(1.1, 1.7, shore)) * 0.85);
	}
	// Mountain snow lies in the hollows and slides off what is steep, with a crisp edge.
	// By summer much of it has melted, first of all beside the roads.
	float melt = season_now < 0.5 ? 0.06 : (season_now < 1.5 ? 0.3 : (season_now < 2.5 ? 0.16 : 0.0));
	melt += smoothstep(0.0, 0.7, road) * 0.25;
	float lying = smoothstep(0.36, 0.6, splat.b * 1.15 - melt + (n_mid - 0.5) * 0.6 + (n_fine - 0.5) * 0.3 - smoothstep(0.09, 0.32, 1.0 - n.y) * 0.95);
	float snow = max(lying, snow_cover * smoothstep(0.5, 0.8, n.y + (n_fine - 0.5) * 0.2) * (1.0 - splat.g * 0.5));
	// Rock breaks through in ragged shapes rather than as an even mist.
	float moor = smoothstep(190.0, 480.0, wp.y);
	cover[1] = smoothstep(0.25, 0.62, splat.r + (n_mid - 0.5) * 0.5 + (n_fine - 0.5) * 0.25 + moor * smoothstep(0.03, 0.22, 1.0 - n.y) * (noise(wp.xz * 0.05 + 3.0) * 0.75 - 0.12));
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
	vec3 nrm = vec3(0.0); // how the fine relief tilts the surface, in world directions
	float rough = 0.0;
	float ao = 1.0;
	if (use_textures) {
		nrm = vec3(0.0);
		ao = 0.0;
		vec2 uv = wp.xz;
		vec2 dx = dFdx(uv);
		vec2 dy = dFdy(uv);
		// Steep ground is textured from the side so it does not stretch.
		vec3 an = abs(n);
		float side = smoothstep(0.45, 0.7, max(an.x, an.z));
		vec2 uv_side = an.x > an.z ? wp.zy : wp.xy;
		vec2 sdx = dFdx(uv_side);
		vec2 sdy = dFdy(uv_side);
		vec3 lc[8];
		vec3 ln[8];
		vec2 lm[8]; // roughness, shade
		float top = 0.0;
		for (int i = 0; i < 8; i++) {
			if (w[i] < 0.02) {
				w[i] = 0.0;
				continue;
			}
			float layer = float(i);
			float s = 1.0 / TILE[i];
			bool upright = i == 3 && side > 0.5;
			vec2 u = (upright ? uv_side : uv) * s;
			vec2 gx = (upright ? sdx : dx) * s;
			vec2 gy = (upright ? sdy : dy) * s;
			vec3 mean = max(layer_mean[i], vec3(0.01));
			// The same picture very large breaks up the repeats and carries on into the distance.
			vec3 a = textureGrad(tex_albedo, vec3(u * 0.13 + 0.31, layer), gx * 0.13, gy * 0.13).rgb / mean;
			a = mix(vec3(1.0), a, i == 3 ? 1.0 : 0.75);
			vec3 nm = vec3(0.5, 0.5, 1.0);
			if (i == 3) {
				nm = textureGrad(tex_normal, vec3(u * 0.13 + 0.31, layer), gx * 0.13, gy * 0.13).rgb;
				nm.xy = (nm.xy - 0.5) * 1.8 + 0.5;
			}
			if (near > 0.0) {
				vec3 fine = textureGrad(tex_albedo, vec3(u, layer), gx, gy).rgb / mean;
				a = mix(a, fine * mix(vec3(1.0), a, 0.55), near);
				nm.xy = nm.xy * (i == 3 ? 1.0 : 1.0 - near) + (textureGrad(tex_normal, vec3(u, layer), gx, gy).xy - (i == 3 ? 0.5 : 0.0)) * near;
			}
			a = clamp(a, 0.0, 3.0);
			float lum = dot(a, vec3(0.3333));
			lc[i] = tint[i] * mix(vec3(lum), a, 0.55);
			vec2 slope = nm.xy * 2.0 - 1.0;
			ln[i] = upright ? (an.x > an.z ? vec3(0.0, slope.y, slope.x) : vec3(slope.x, slope.y, 0.0)) : vec3(slope.x, 0.0, -slope.y);
			// Hollows between stones and blades are darker and rougher.
			lm[i] = vec2(mix(0.95, 0.8, clamp(lum * 0.5, 0.0, 1.0)), mix(1.0, smoothstep(0.1, 0.95, lum), near * 0.6));
			// Where two grounds meet, the stones of one stand up through the hollows of the other.
			w[i] *= mix(1.0, 0.35 + lum * 0.75, near);
			top = max(top, w[i]);
		}
		float total = 0.0;
		float bite = mix(0.15, 0.6, near) * top;
		vec3 bump = vec3(0.0);
		for (int i = 0; i < 8; i++) {
			float k = max(w[i] - bite, 0.0);
			if (k <= 0.0) {
				continue;
			}
			col += lc[i] * k;
			bump += ln[i] * k;
			rough += lm[i].x * k;
			ao += lm[i].y * k;
			total += k;
		}
		col /= total;
		rough /= total;
		ao /= total;
		nrm = bump / total;
		col *= 0.84 + 0.32 * n_mid;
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
		nrm *= 1.0 - square * 0.8;
	}

	// The road itself, where no road mesh is drawn far away.
	col = mix(col, vec3(0.07, 0.07, 0.075), smoothstep(0.93, 0.995, road) * smoothstep(1800.0, 2300.0, dist));

	// Banks and beaches are soaked just above the water, and the ground under it is silt and stones.
	float over = land.x * 6.0 - 1.0 + (n_mid - 0.5) * 0.25;
	float soaked = 1.0 - smoothstep(0.05, 0.4, over);
	col = mix(col, vec3(0.13, 0.115, 0.085) * (0.7 + 0.6 * n_fine), (1.0 - smoothstep(-0.15, 0.12, over)) * 0.75 * (1.0 - splat.g * 0.8));
	// The tide has left a broken line of weed and driftwood.
	// (Only where the beach slopes: on a flat one the line would be a field.)
	float line = (1.0 - smoothstep(0.01, 0.05, abs(shore - 0.75 - (noise(wp.xz * 0.06 + 11.0) - 0.5) * 0.35))) * smoothstep(0.03, 0.08, sqrt(max(1.0 - n.y * n.y, 0.0)));
	col = mix(col, vec3(0.075, 0.06, 0.038), line * smoothstep(0.45, 0.7, noise(wp.xz * 4.3 + 3.0) * 0.6 + noise(wp.xz * 0.9) * 0.4) * splat.g * 0.6 * (1.0 - snow) * (1.0 - smoothstep(60.0, 220.0, dist)));
	float wet = max(wetness, soaked) * (1.0 - snow);
	col *= 1.0 - 0.35 * wet;
	ALBEDO = col;
	ROUGHNESS = mix(rough, 0.5, wet * 0.6);
	SPECULAR = 0.2;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	// Fine surface relief from the textures, laid over the shape of the land.
	vec3 nw = normalize(n + nrm * 0.95);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}
