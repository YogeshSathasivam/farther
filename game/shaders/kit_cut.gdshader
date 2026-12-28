shader_type spatial;
// Things with holes in them, for the building kit: railings, fences, netting, leaves.
// CUSTOM0: z is the pattern (Cut in native/src/world/kit_mesh.h). UV: metres, or 0 to 1 for a leaf card.
render_mode cull_disabled;

//FADE

uniform sampler2D leaves_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform float wetness;
global uniform float snow_cover;
global uniform vec3 season_tint;
global uniform vec3 wind_vector;

#ifdef FADE
instance uniform float fade = 1.0;
#endif

varying flat float pattern;
varying vec3 world_n;

const int BARS = 0, CHAIN = 1, RAILS = 2, WROUGHT = 3, NET = 4, PICKET = 5, LEAVES = 6, LATTICE = 7, FLOWERS = 8, MESH = 9;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

void vertex() {
	pattern = floor(CUSTOM0.z * 255.0 + 0.5);
	world_n = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	if (pattern > 5.5 && pattern < 6.5) {
		vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		VERTEX += wind_vector * 0.006 * UV.y * sin(TIME * 2.1 + w.x * 1.7 + w.z * 1.3);
	}
}

float bar(float d, float half_w, float px) {
	return clamp((min(d + px * 0.5, half_w) - max(d - px * 0.5, -half_w)) / px, 0.0, 1.0);
}

float every(float x, float step_w, float half_w, float px) {
	return bar(abs(fract(x / step_w) - 0.5) * step_w, half_w, px);
}

float ring(vec2 p, float r, float half_w, float px) {
	return bar(abs(length(p) - r), half_w, px);
}

// Four branches to a sheet, two by two; the whole part of UV.x says which.
vec4 leaf_at(vec2 uv) {
	float which = mod(floor(uv.x), 4.0);
	vec2 q = vec2(uv.x - floor(uv.x), 1.0 - clamp(uv.y, 0.0, 1.0));
	return textureGrad(leaves_tex, (q + vec2(mod(which, 2.0), floor(which * 0.5))) * 0.5, dFdx(uv) * 0.5, dFdy(uv) * 0.5);
}

void fragment() {
	// The grain stands still. It used to jump sixty times a second for the smoothing over time to even out; without that
	// every far fence flickered.
	float dots = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
#ifdef FADE
	if (fade >= 0.0 ? dots > fade : dots <= -fade) {
		discard;
	}
#endif
	vec2 px = max(fwidth(UV), vec2(0.0004));
	int kind = int(pattern);
	vec3 albedo = COLOR.rgb;
	float cover = 1.0, rough = 0.5, metal = 0.2;
	vec3 through = vec3(0.0);
	if (kind == BARS) {
		cover = max(every(UV.x, 0.11, 0.007, px.x), bar(abs(UV.y - 0.09), 0.013, px.y));
	} else if (kind == CHAIN || kind == MESH) {
		vec2 d = vec2(UV.x + UV.y, UV.x - UV.y);
		float w = px.x + px.y;
		cover = max(every(d.x, 0.075, 0.0028, w), every(d.y, 0.075, 0.0028, w));
		rough = 0.45;
		metal = 0.6;
	} else if (kind == WROUGHT) {
		float cell = 0.24;
		vec2 p = vec2((fract(UV.x / cell) - 0.5) * cell, UV.y);
		cover = max(every(UV.x + cell * 0.5, cell, 0.007, px.x), bar(abs(UV.y - 0.08), 0.012, px.y));
		cover = max(cover, bar(abs(UV.y - 0.86), 0.008, px.y));
		cover = max(cover, max(ring(p - vec2(0.0, 0.3), 0.095, 0.006, px.x), ring(p - vec2(0.0, 0.62), 0.095, 0.006, px.x)));
		cover = max(cover, max(ring(p - vec2(0.045, 0.46), 0.05, 0.005, px.x), ring(p - vec2(-0.045, 0.46), 0.05, 0.005, px.x)));
		cover = max(cover, every(UV.x, cell * 0.5, 0.005, px.x) * step(0.86, UV.y));
	} else if (kind == PICKET) {
		float x = (fract(UV.x / 0.13) - 0.5) * 0.13;
		float tip = 0.93 - abs(x) * 0.9;
		cover = bar(abs(x), 0.042, px.x) * step(UV.y, tip);
		cover = max(cover, max(bar(abs(UV.y - 0.25), 0.035, px.y), bar(abs(UV.y - 0.68), 0.035, px.y)));
		albedo *= 0.85 + 0.25 * hash(vec2(floor(UV.x / 0.13), 3.0));
		rough = 0.75;
		metal = 0.0;
	} else if (kind == NET) {
		// Sheets of netting two metres high and three wide, laced to the poles: nearly flat, a little slack in
		// the middle of each, and only just see-through.
		vec2 sheet = vec2(3.0, 2.0);
		vec2 id = floor(UV / sheet), in_it = fract(UV / sheet);
		float seam = max(every(UV.x + sheet.x * 0.5, sheet.x, 0.03, px.x), every(UV.y + sheet.y * 0.5, sheet.y, 0.03, px.y));
		cover = mix(0.86, 1.0, seam);
		float slack = sin(in_it.x * 3.1416) * sin(in_it.y * 3.1416);
		albedo *= (0.84 + 0.1 * hash(id + 5.0) + 0.05 * slack * sin(UV.x * 5.0 + hash(id) * 6.0)) * (1.0 - 0.25 * seam);
		rough = 0.9;
		metal = 0.0;
		through = albedo * 0.5;
	} else if (kind == LATTICE || kind == RAILS) {
		cover = max(every(UV.x + UV.y, 0.14, 0.012, px.x + px.y), every(UV.x - UV.y, 0.14, 0.012, px.x + px.y));
	} else if (kind == LEAVES) {
		vec4 t = leaf_at(UV);
		cover = t.a;
		albedo = t.rgb * COLOR.rgb * 2.0 * season_tint;
		rough = 0.65;
		metal = 0.0;
		through = albedo * 0.6;
	} else if (kind == FLOWERS) {
		// Many small heads among leaves.
		vec2 g = UV / 0.05;
		vec2 id = floor(g);
		vec2 o = vec2(hash(id), hash(id + 7.0)) * 0.5 - 0.25;
		float d = length(fract(g) - 0.5 - o);
		float r = hash(id + 13.0);
		float top = 0.36 - 0.1 * hash(vec2(floor(UV.x * 14.0), 2.0));
		cover = step(d, 0.42) * step(0.12, r) * step(UV.y, top);
		albedo = r > 0.5 ? COLOR.rgb * (0.7 + 0.5 * hash(id + 3.0)) : vec3(0.05, 0.11, 0.03);
		rough = 0.8;
		metal = 0.0;
		through = albedo * 0.4;
	}
	bool leaf = kind == LEAVES || kind == FLOWERS || kind == PICKET;
	if (cover < (leaf ? 0.45 : max(dots, 0.02))) {
		discard;
	}
	float snow = snow_cover * smoothstep(0.2, 0.8, UV.y) * (leaf ? 0.6 : 0.0);
	ALBEDO = mix(albedo * (0.6 + 0.4 * COLOR.a) * mix(1.0, 0.8, wetness), vec3(0.86, 0.89, 0.93), snow);
	ROUGHNESS = mix(rough, rough * 0.6, wetness);
	METALLIC = metal;
	SPECULAR = 0.35;
	BACKLIGHT = through;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
