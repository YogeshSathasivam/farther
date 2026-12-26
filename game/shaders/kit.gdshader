shader_type spatial;
// Every solid thing the building kit makes (native/src/world/kit_*.cpp): walls, roofs, paving, and
// the windows, shops, signs and lamps in them. One material for all of it, so a whole piece of town is one draw.
//
// CUSTOM0: texture layer, mode, a (what it means depends on the mode), a number for the building.
// UV: metres. UV2: for windows the size of a bay and a storey, for shops and signs their own size.
// COLOR: tint at half strength, and how shut in the place is.
render_mode cull_back;

//FADE

const int SOLID = 0, PANE = 1, GRID = 2, SHOP = 3, SIGN = 4, GLOW = 5, ADVERT = 6, PAINTED = 7;
const int GLOSS = 1, METAL = 2, WATER = 3, DARK_GLASS = 4, GOLD = 5, WORN = 6;
const int L_SHUTTER = 20, L_GRASS = 34, L_PLAIN = 38, L_HEDGE = 39;

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : filter_linear_mipmap_anisotropic, repeat_enable; // normal x and y, roughness
uniform sampler2DArray rooms_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray shops_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray signs_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray adverts_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 layers[40]; // metres a copy covers, metal, roughness, brightness
uniform vec4 kinds[128]; // four for each kind of window: BuildingKit.window_table()
uniform float night = 0.0; // 0 by day, 1 when it is dark
uniform float clock = 12.0; // hours

global uniform vec3 world_origin;
global uniform float wetness;
global uniform float snow_cover;

#ifdef FADE
instance uniform float fade = 1.0; // how much of it is there; below 0 it is on its way out
#endif

varying flat vec4 info;
varying vec3 world_n;
varying vec3 world_p;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	info = floor(CUSTOM0 * 255.0 + 0.5);
	vec3 t = cross(vec3(0.0, 1.0, 0.0), NORMAL);
	if (dot(t, t) < 0.0004) {
		t = vec3(1.0, 0.0, 0.0);
	}
	TANGENT = normalize(t);
	BINORMAL = normalize(cross(NORMAL, TANGENT));
	world_n = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	world_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + world_origin;
}

// How much of a pixel px wide at distance d from the middle of a bar is covered by it.
float bar(float d, float half_w, float px) {
	return clamp((min(d + px * 0.5, half_w) - max(d - px * 0.5, -half_w)) / px, 0.0, 1.0);
}

float rect(vec2 d, vec2 half_size, vec2 px) {
	return bar(d.x, half_size.x, px.x) * bar(d.y, half_size.y, px.y);
}

// Where a line of sight that enters a room at `at` (-1..1) going `way` meets a wall: place, and depth 0..1.
vec3 look_in(vec2 at, vec3 way, vec2 size, float depth) {
	vec3 w = way / vec3(size * 0.5, depth);
	vec2 to = (sign(w.xy) - at) / (w.xy + sign(w.xy) * 1e-5);
	float t = min(min(to.x, to.y), 1.0 / max(w.z, 1e-4));
	return vec3(at + w.xy * t, clamp(w.z * t, 0.0, 1.0));
}

vec2 on_picture(vec3 hit) {
	vec2 q = hit.xy / (1.0 + hit.z);
	return vec2(0.5 + 0.5 * q.x, 0.5 - 0.5 * q.y);
}

// Whether the light in a room is on at this hour. Each has habits of its own.
float light_on(float room, float r1, float r2, float r3, float share) {
	float h = clock < 4.0 ? clock + 24.0 : clock;
	float on = 16.0 + r1 * 4.0, off = 21.6 + r2 * r2 * 5.5;
	float up = 5.6 + r2 * 2.0;
	float early = step(up, h) * step(h, up + 1.4) * step(r3, share * 0.6);
	if (room > 0.5 && room < 1.5) { // offices
		on = 6.5 + r1 * 1.5;
		off = r3 < share * 0.22 ? 30.0 : 17.0 + r2 * 3.6;
		early = 0.0;
	} else if (room > 4.5) { // works and stairs
		on = 5.0;
		off = 32.0;
	} else if (room > 3.5) { // wards
		on = 5.0;
		off = 22.0 + r2 * 8.0;
	} else if (room > 2.5) { // schools
		off = 17.5 + r2;
	}
	return max(step(on, h) * step(h, off) * step(r3, share), early) * smoothstep(0.0, 0.12, night - r1 * 0.55);
}

void fragment() {
#ifdef FADE
	{
		// The coming piece and the going one share the dots between them.
		float dots = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (fade >= 0.0 ? dots > fade : dots <= -fade) {
			discard;
		}
	}
#endif
	int layer = int(info.x), mode = int(info.y), a = int(info.z);
	float seed = info.w;
	vec3 n_world = normalize(world_n);
	float dist = length(VERTEX);
	vec2 dux = dFdx(UV), duy = dFdy(UV);
	vec2 px = max(sqrt(dux * dux + duy * duy), vec2(0.0004));
	vec3 tint = COLOR.rgb * 2.0;
	float ao = COLOR.a;
	vec4 lay = layers[layer];

	vec2 tuv = UV / lay.x;
	vec3 uvw = vec3(tuv.x + seed * 0.37, -tuv.y, info.x);
	vec3 albedo = vec3(0.0), nmap = vec3(0.5, 0.5, 1.0), glow = vec3(0.0);
	float rough = 0.7, metal = 0.0, wall = 1.0, spec = 0.5;
	float mirror = 0.0; // how much of this is a sheet of glass
	bool textured = mode == SOLID || mode == GRID || mode == PAINTED;
	if (textured) {
		albedo = textureGrad(albedo_tex, uvw, vec2(dux.x, -dux.y) / lay.x, vec2(duy.x, -duy.y) / lay.x).rgb;
		vec3 s = textureGrad(normal_tex, uvw, vec2(dux.x, -dux.y) / lay.x, vec2(duy.x, -duy.y) / lay.x).rgb;
		nmap = vec3(s.xy, 1.0);
		rough = s.z;
		metal = lay.y;
	}
	vec3 view = -VIEW; // from the eye onwards
	vec3 up = normalize(BINORMAL), right = normalize(TANGENT);
	vec3 into = vec3(dot(view, right), dot(view, up), max(dot(VIEW, NORMAL), 0.08));

	if (mode == SOLID || mode == GRID) {
		albedo *= tint;
		int finish = mode == GRID ? 0 : a;
		if (finish == GLOSS) {
			rough = 0.32;
		} else if (finish == METAL) {
			rough = 0.38;
			metal = 0.55;
		} else if (finish == GOLD) {
			rough = 0.25;
			metal = 1.0;
		} else if (finish == DARK_GLASS) {
			rough = 0.05;
			nmap = vec3(0.5, 0.5, 1.0);
			wall = 0.0;
		} else if (finish == WATER) {
			rough = 0.03;
			wall = 0.0;
			vec2 q = world_p.xz * 1.7;
			float t = TIME * 0.7;
			nmap = vec3(0.5 + 0.03 * vec2(sin(q.x * 2.1 + t) + sin(q.y * 3.3 - t * 1.3), sin(q.y * 2.7 + t * 0.9) + sin(q.x * 3.9 + t * 1.1)), 1.0);
		}
		if (finish != WATER && finish != DARK_GLASS) {
			// Years of weather: broad stains, dirt near the ground, runs down from the top.
			float broad = noise(world_p * 0.23 + seed);
			float runs = noise(vec3(world_p.xz * 5.3, world_p.y * 0.35 + seed)) * noise(vec3(world_p.xz * 1.1, world_p.y * 0.5 + seed));
			float upright = 1.0 - abs(n_world.y);
			float dirt = (broad * 0.22 + smoothstep(0.3, 0.8, runs) * 0.16 * upright) * (finish == 0 ? 1.0 : 0.45);
			albedo *= 1.08 - dirt;
			albedo = mix(albedo, albedo * vec3(0.86, 0.88, 0.82), smoothstep(0.55, 0.9, broad) * 0.5);
		}
		if (layer == L_GRASS || layer == L_HEDGE) {
			spec = 0.2;
		}
	} else if (mode == PAINTED) {
		// Paint on tarmac, worn away in places.
		float worn = noise(world_p * 7.0) * 0.6 + noise(world_p * 29.0) * 0.4;
		float broad = noise(world_p * 0.9);
		albedo = mix(tint * (0.85 + 0.3 * worn), vec3(0.075) * (0.7 + 0.6 * worn), smoothstep(0.62, 0.86, worn * 0.7 + broad * 0.4));
		rough = 0.6;
	}

	if (mode == PANE || mode == GRID) {
		int kind = a & 63, frame_no = a >> 6;
		vec4 k0 = kinds[kind * 4], k1 = kinds[kind * 4 + 1], k2 = kinds[kind * 4 + 2], k3 = kinds[kind * 4 + 3];
		vec2 cell_size = max(UV2, vec2(0.1));
		vec2 cell = floor(UV / cell_size + 0.0001);
		vec2 p = UV - cell * cell_size; // metres from the lower left of this bay
		vec2 size = vec2(k0.x > 0.0 ? min(k0.x, cell_size.x - 0.3) : cell_size.x, k0.y > 0.0 ? min(k0.y, cell_size.y - 0.12 - k0.z) : cell_size.y);
		vec2 centre = vec2(cell_size.x * 0.5, k0.z + size.y * 0.5);
		vec2 half_size = size * 0.5;
		float r1 = hash(vec3(cell, seed + 0.5)), r2 = hash(vec3(cell.yx + 17.0, seed + 3.5)), r3 = hash(vec3(cell + 41.0, seed * 1.7 + 9.5)), r4 = fract(r1 * 37.0 + r2 * 11.0);
		float near = 1.0 - smoothstep(130.0, 260.0, dist);
		float open = 1.0, seen = 1.0;
		vec2 q = p;
		if (mode == GRID) {
			open = rect(p - centre, half_size, px);
			// The glass sits back in the wall, so from the side the wall's thickness shows.
			q = p + into.xy / into.z * k0.w * near;
			seen = rect(q - centre, half_size, px) * open;
		}
		vec2 e = half_size - abs(q - centre); // metres in from the edge of the opening
		float frame = 1.0 - clamp((e.x - k1.w) / px.x + 0.5, 0.0, 1.0) * clamp((e.y - k1.w) / px.y + 0.5, 0.0, 1.0);
		vec2 inner = q - centre + half_size;
		float across = 0.0;
		if (k1.x > 1.5) {
			float w = size.x / k1.x;
			float d = abs(inner.x - w * clamp(round(inner.x / w), 1.0, k1.x - 1.0));
			across = bar(d, k1.z * 0.5, px.x);
		}
		if (k1.y > 1.5) {
			float w = size.y / k1.y;
			float d = abs(inner.y - w * clamp(round(inner.y / w), 1.0, k1.y - 1.0));
			across = max(across, bar(d, k1.z * 0.5, px.y));
		}
		float sash_top = 0.0;
		if (k3.z > 0.5 && k3.z < 1.5) {
			across = max(across, bar(abs(inner.y - half_size.y), 0.03, px.y));
			sash_top = step(half_size.y, inner.y);
		}
		frame = max(frame, across);
		vec3 frames[4] = { vec3(0.78, 0.77, 0.73), vec3(0.085, 0.09, 0.097), vec3(0.16, 0.085, 0.04), vec3(0.62, 0.55, 0.42) };
		vec3 frame_colour = frames[frame_no] * (0.92 + 0.12 * r2);

		// The room behind.
		int room = int(k2.x);
		float firsts[7] = { 0.0, 10.0, 14.0, 16.0, 18.0, 20.0, 22.0 };
		float counts[7] = { 10.0, 4.0, 2.0, 2.0, 2.0, 2.0, 2.0 };
		float picture = firsts[room] + floor(r4 * counts[room] * 0.999);
		vec2 room_size = max(cell_size, vec2(3.4, 2.7));
		vec2 at = vec2((q.x - cell_size.x * 0.5) / (room_size.x * 0.5), clamp(q.y + (cell_size.y < 2.4 ? 0.8 : 0.0), 0.0, room_size.y) / (room_size.y * 0.5) - 1.0);
		at = clamp(at, vec2(-0.999), vec2(0.999));
		vec3 hit = look_in(at, into, room_size, 4.0);
		vec2 where = on_picture(hit);
		where.x = r2 > 0.5 ? where.x : 1.0 - where.x; // half of them the other way round
		vec3 inside = textureLod(rooms_tex, vec3(where, picture), clamp(log2(px.x * 512.0 / room_size.x), 0.0, 7.0)).rgb;
		inside = mix(inside, vec3(dot(inside, vec3(0.3, 0.55, 0.15))), 0.15);

		// Curtains at the sides, blinds from above, thin nets.
		vec2 c = q + into.xy / into.z * 0.1;
		float cx = abs(c.x - centre.x) / half_size.x;
		float curtain = step(r3, k2.z) * smoothstep(0.0, px.x / half_size.x + 0.02, cx - mix(0.45, 0.8, fract(r1 * 13.0)));
		float drawn = step(fract(r3 * 7.0), 0.12 + 0.35 * night) * step(r3, k2.z); // pulled to
		curtain = max(curtain, drawn);
		float folds = 0.78 + 0.22 * sin(c.x * 58.0 + sin(c.y * 3.0) * 0.6) * near;
		vec3 cloths[5] = { vec3(0.62, 0.57, 0.48), vec3(0.32, 0.36, 0.38), vec3(0.42, 0.18, 0.13), vec3(0.52, 0.5, 0.46), vec3(0.2, 0.28, 0.24) };
		vec3 cloth = cloths[int(fract(r2 * 19.0) * 4.99)] * folds;
		float blind = step(1.0 - k2.w, fract(r1 * 7.0 + r3)) * step(centre.y + half_size.y - size.y * mix(0.2, 0.95, fract(r2 * 5.0)), q.y);
		float slats = mix(1.0, 0.82 + 0.25 * smoothstep(0.2, 0.8, fract(q.y / 0.05)), clamp(1.0 - px.y * 30.0, 0.0, 1.0));
		vec3 blind_colour = mix(vec3(0.62, 0.6, 0.55), vec3(0.4, 0.42, 0.44), step(0.6, fract(r1 * 23.0))) * slats;

		float solid_foot = k3.x > 0.0 ? 1.0 - clamp((p.y - k3.x) / px.y + 0.5, 0.0, 1.0) : 0.0; // panel at the foot of a glass wall

		// By day a room is dimmer than the street, but there is something to be seen in it.
		float daylight = 1.0 - night;
		vec3 behind = inside * mix(mix(0.13, 0.3, daylight), mix(0.05, 0.12, daylight), k3.y);
		vec3 lit_from_behind = inside * 1.5;
		behind = mix(behind, cloth * mix(0.42, 0.85, daylight), curtain);
		lit_from_behind = mix(lit_from_behind, cloth * 0.75, curtain);
		behind = mix(behind, blind_colour * mix(0.5, 0.9, daylight), blind);
		// Thin white nets, in some homes.
		float net = room == 0 ? step(0.62, fract(r1 * 41.0)) * (1.0 - blind) * (1.0 - curtain) * 0.6 : 0.0;
		behind = mix(behind, vec3(0.5, 0.5, 0.48) * (0.85 + 0.15 * sin(c.x * 74.0) * near), net * mix(0.4, 1.0, daylight));
		lit_from_behind = mix(lit_from_behind, blind_colour * 0.6, blind);
		// Shade under the head and at the side of the opening.
		float shade = smoothstep(0.0, 0.3, centre.y + half_size.y - q.y) * 0.35 + 0.65;
		behind *= shade * (1.0 - 0.2 * sash_top);
		vec3 body = mix(behind, vec3(0.012, 0.016, 0.02), k3.y * 0.55);
		vec3 panel = mix(vec3(0.05, 0.065, 0.075), COLOR.rgb * 1.6, 0.4);
		body = mix(body, panel, solid_foot);

		float glass = seen * (1.0 - frame);
		vec3 here = mix(body, frame_colour, frame);
		float here_rough = mix(mix(0.045, 0.3, max(curtain, blind) * 0.0), 0.42, frame);
		// Reveal: wall seen edge on between the opening and the glass.
		vec3 edge = (mode == GRID ? albedo * 0.6 : vec3(0.3));
		here = mix(edge, here, seen / max(open, 0.001));
		if (mode == PANE) {
			albedo = here;
			rough = here_rough;
			wall = 0.0;
		} else {
			// A sill and a shadow line, as the near one has in the round.
			float has = k0.y > 0.0 ? 1.0 : 0.0;
			float sill = rect(p - vec2(centre.x, k0.z - 0.04), vec2(half_size.x + 0.07, 0.045), px) * has;
			albedo = mix(albedo, albedo * 0.5 + 0.24, sill * 0.7 * step(float(frame_no), 0.5));
			albedo *= 1.0 - 0.35 * rect(p - vec2(centre.x, k0.z - 0.14), vec2(half_size.x + 0.07, 0.05), px) * has;
			albedo = mix(albedo, here, open);
			rough = mix(rough, mix(0.8, here_rough, seen), open);
			nmap = mix(nmap, vec3(0.5, 0.5, 1.0), open);
			wall = 1.0 - open;
		}
		metal = mix(metal, 0.0, open);
		// Coated glass mirrors the sky more than plain glass does.
		float coat = k3.y * glass * (1.0 - solid_foot * 0.3);
		albedo = mix(albedo, vec3(0.42, 0.5, 0.56) * mix(1.0, 0.75, k3.y), coat * 0.75);
		metal = mix(metal, 0.85, coat * 0.8);
		// No two panes hang quite true.
		vec2 pane = floor(inner / max(size / max(k1.xy, vec2(1.0)), vec2(0.3)));
		vec2 lean = (vec2(hash(vec3(cell + pane * 0.37, seed)), hash(vec3(cell.yx + pane * 0.61, seed + 5.0))) - 0.5) * 0.018 * near;
		nmap.xy += lean * glass;
		mirror = glass * (1.0 - coat);

		float on = light_on(k2.x, r1, r2, r3, k2.y);
		vec3 lamp = mix(vec3(1.0, 0.74, 0.46), vec3(1.0, 0.88, 0.7), fract(r2 * 31.0));
		if (room == 1 || room == 4 || room == 5) {
			lamp = mix(vec3(1.0, 0.93, 0.82), vec3(0.86, 0.94, 1.0), fract(r2 * 7.0));
		}
		// Now and then a television.
		float tv = room == 0 ? step(0.93, fract(r1 * 53.0)) : 0.0;
		lamp = mix(lamp, vec3(0.35, 0.55, 1.0) * (0.55 + 0.35 * noise(vec3(TIME * 2.3, r1 * 90.0, 1.0))), tv);
		float strong = mix(0.5, 1.35, fract(r1 * 17.0));
		if (room == 1) {
			// Offices: some fully lit, many with only the corridor or one desk on.
			strong = mix(0.1, 0.62, fract(r1 * 17.0) * fract(r1 * 17.0));
		}
		glow = lit_from_behind * lamp * on * glass * (1.0 - solid_foot) * strong * mix(1.0, 0.75, k3.y);
		ao = mix(ao, 1.0, open);
	} else if (mode == SHOP) {
		vec2 size = max(UV2, vec2(1.0));
		float parts = max(1.0, floor(size.x / 8.5 + 0.5));
		float wide = size.x / parts;
		float part = floor(UV.x / wide);
		float r1 = hash(vec3(part, 3.0, seed + 0.5)), r2 = hash(vec3(part, 7.0, seed + 1.5));
		vec2 at = clamp(vec2((UV.x / wide - part) * 2.0 - 1.0, UV.y / size.y * 2.0 - 1.0), vec2(-0.999), vec2(0.999));
		vec3 hit = look_in(at, into, vec2(wide, size.y), 5.0);
		vec3 inside = textureLod(shops_tex, vec3(on_picture(hit), info.z), clamp(log2(px.x * 1024.0 / wide), 0.0, 7.0)).rgb;
		float h = clock < 4.0 ? clock + 24.0 : clock;
		bool late = a == 0 || a == 7 || a == 8 || a == 12 || a == 14;
		float shut = (late ? 23.0 : 18.0) + r1 * (late ? 5.0 : 2.5);
		float trading = step(7.0 + r2, h) * step(h, shut);
		float lights = max(trading, a == 14 ? 1.0 : step(0.35, r2) * 0.22);
		// Goods in the window, an arm's length behind the glass.
		if (a < 14) {
			vec2 g = UV + into.xy / into.z * 0.45;
			float shelf = 0.62;
			float step_w = a == 1 ? 0.95 : 0.27;
			float no = floor(g.x / step_w);
			float h1 = hash(vec3(no, 5.0, seed)), h2 = hash(vec3(no, 11.0, seed + 2.0)), h3 = hash(vec3(no, 23.0, seed + 4.0));
			// Three or four alike stand together.
			float set = hash(vec3(floor(no * 0.28), 31.0, seed + 1.0)), sort = hash(vec3(floor(no * 0.28), 37.0, seed + 3.0));
			float tall = step_w > 0.9 ? 1.45 + 0.2 * h1 : 0.13 + 0.3 * sort * sort + 0.03 * h1;
			vec2 o = vec2((fract(g.x / step_w) - 0.5) * step_w, g.y - shelf);
			float up = clamp(o.y / tall, 0.0, 1.0);
			float half_w = step_w * (step_w > 0.9 ? 0.2 : 0.24 + 0.16 * h2);
			// Dummies are narrow at the neck; the rest are bottles, boxes, and bowls and bunches.
			if (step_w > 0.9) {
				half_w *= 0.55 + 0.45 * smoothstep(tall, tall * 0.8, o.y) + 0.25 * smoothstep(0.5, 0.0, o.y);
			} else if (set < 0.35) {
				half_w *= 0.3 + 0.38 * smoothstep(0.78, 0.6, up);
			} else if (set > 0.7) {
				half_w *= sqrt(max(1.0 - (up - 0.45) * (up - 0.45) * 2.6, 0.0));
			}
			float there = step(h3, late ? 0.3 : 0.82) * rect(vec2(o.x, o.y - tall * 0.5), vec2(half_w, tall * 0.5), px);
			there *= 1.0 - smoothstep(60.0, 110.0, dist);
			vec3 hue = 0.5 + 0.5 * cos(6.2832 * (sort * 2.0 + h1 * 0.12 + vec3(0.0, 0.1, 0.22)));
			vec3 goods = mix(vec3(0.62, 0.53, 0.42), hue * vec3(0.72, 0.6, 0.5), 0.7) * (0.6 + 0.4 * up) * (1.0 - 0.5 * o.x * o.x / (half_w * half_w + 1e-4));
			if (step_w < 0.9) {
				goods = mix(goods, vec3(0.86, 0.82, 0.72), 0.8 * step(set, 0.7) * step(0.22, up) * step(up, 0.46)); // a label
			}
			inside = mix(inside, goods, there);
			// The board they stand on.
			inside = mix(inside, vec3(0.46, 0.4, 0.33), rect(vec2(0.0, g.y - shelf + 0.05), vec2(1.0, 0.05), px));
		}
		albedo = inside * 0.24;
		glow = inside * vec3(1.0, 0.94, 0.86) * lights * mix(0.3, 1.25, night);
		rough = 0.04;
		wall = 0.0;
		mirror = 1.0;
		// Some pull a shutter down when they close.
		if (trading < 0.5 && r2 < 0.3 && a != 14 && a != 15) {
			vec3 s = texture(albedo_tex, vec3(UV / layers[L_SHUTTER].x, float(L_SHUTTER))).rgb;
			albedo = s * mix(vec3(0.7), COLOR.rgb * 2.0, 0.4);
			glow = vec3(0.0);
			mirror = 0.0;
			rough = 0.5;
			nmap = vec3(texture(normal_tex, vec3(UV / layers[L_SHUTTER].x, float(L_SHUTTER))).xy, 1.0);
		}
		// Reflections waver a little across the pane.
		nmap.xy += (vec2(noise(vec3(UV * 0.9, seed)), noise(vec3(UV * 0.9, seed + 9.0))) - 0.5) * 0.012;
	} else if (mode == SIGN) {
		vec2 uv = UV;
		float wide = UV2.x / max(UV2.y, 0.01) / 8.0;
		if (wide > 1.0) {
			uv.x = clamp((uv.x - 0.5) * wide + 0.5, 0.002, 0.998);
		} else {
			uv.y = clamp((uv.y - 0.5) / max(wide, 0.05) + 0.5, 0.02, 0.98);
		}
		albedo = texture(signs_tex, vec3(uv, info.z)).rgb;
		rough = 0.45;
		wall = 0.0;
		float h = clock < 4.0 ? clock + 24.0 : clock;
		float on = a >= 64 ? 1.0 : step(fract(seed * 0.377), 0.75) * step(h, 22.5 + 4.0 * fract(seed * 0.71));
		on = a >= 124 ? 1.0 : on;
		glow = albedo * on * (a >= 124 ? mix(0.6, 1.2, night) : night) * 0.9;
	} else if (mode == ADVERT) {
		albedo = texture(adverts_tex, vec3(UV, info.z)).rgb;
		rough = 0.35;
		wall = 0.0;
		glow = albedo * night * (a < 8 ? 0.45 : 0.9);
	} else if (mode == GLOW) {
		albedo = mix(vec3(0.72), tint * 0.5, 0.4);
		rough = 0.3;
		wall = 0.0;
		glow = tint * 0.5 * (info.z / 255.0) * 7.0 * smoothstep(0.02, 0.35, night);
	}

	if (mirror > 0.0) {
		// Glass gives back the sky, but low down only the houses over the way: guess at their roofs.
		vec3 back = (INV_VIEW_MATRIX * vec4(reflect(view, NORMAL), 0.0)).xyz;
		float around = atan(back.x, back.z) * 6.0;
		float roofs = clamp((10.5 - UV.y) / 19.0, -0.05, 0.6) + (hash(vec3(floor(around), seed, 3.0)) - 0.5) * 0.12;
		float sky = smoothstep(-0.015, 0.015, back.y / max(length(back.xz), 0.01) - roofs);
		spec = mix(spec, mix(0.42, 1.0, sky), mirror);
		albedo = mix(albedo, albedo + vec3(0.02, 0.018, 0.016) * (1.0 - sky), mirror);
	}

	// Rain darkens stone, shines on the ground and stands in the low places.
	float level = smoothstep(0.75, 0.97, n_world.y);
	float soak = wetness * wall;
	albedo *= mix(1.0, mix(0.8, 0.62, level), soak * (1.0 - metal));
	float puddle = smoothstep(0.5, 0.68, noise(vec3(world_p.xz * 0.33, 4.0))) * level * (layer == L_GRASS ? 0.0 : 1.0);
	rough = mix(rough, mix(rough * 0.6, 0.06, puddle), soak * mix(0.55, 0.95, level));
	nmap = mix(nmap, vec3(0.5, 0.5, 1.0), puddle * soak * 0.92);
	// Snow lies on whatever faces up.
	float cover = snow_cover * smoothstep(0.35, 0.7, n_world.y + (noise(world_p * 2.2) - 0.5) * 0.25) * (mode == SOLID || mode == PAINTED ? 1.0 : 0.0);
	cover *= a == WATER && mode == SOLID ? 0.0 : 1.0;
	albedo = mix(albedo, vec3(0.86, 0.89, 0.93), cover);
	rough = mix(rough, 0.8, cover);
	metal *= 1.0 - cover;
	nmap = mix(nmap, vec3(0.5, 0.5, 1.0), cover * 0.8);

	ALBEDO = albedo * mix(0.75, 1.0, ao);
	ROUGHNESS = clamp(rough, 0.03, 1.0);
	METALLIC = metal;
	SPECULAR = spec;
	AO = ao;
	AO_LIGHT_AFFECT = 0.25;
	NORMAL_MAP = nmap;
	EMISSION = glow;
}
