shader_type spatial;
// Road surface: scanned asphalt or gravel, with painted lines, worn wheel
// tracks, patches, rain water and snow, and an earth shoulder.
// UV is (metres from the centre line, metres along the road).
global uniform vec3 world_origin;
global uniform float wetness;
global uniform float snow_cover;
uniform bool junction = false;
// The middles of nearby towns and cities (world x, world z, radius): the verge is sealed there.
uniform vec4 town_squares[6];
uniform bool use_textures = false;
uniform sampler2D asphalt_a_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_a_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_a_arm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_b_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_b_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 asphalt_a_mean = vec3(0.3);
uniform vec3 asphalt_b_mean = vec3(0.3);
uniform vec3 gravel_mean = vec3(0.3);

varying vec3 wp;
varying vec4 vc;
// Lanes each way, their width, the strip in the middle and the parking strip at the edge,
// in metres. No lanes: an open road with one each way. Below 0: bare asphalt; below -1: paint.
// Ten more: a junction over which a street of so many lanes runs straight on.
// A last number of -1 is a motorway, -2 a slip road and -3 one that still lies against the motorway.
varying flat vec4 plan;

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

// Normal maps are stored as two channels; the third is worked out.
vec3 unpack(vec4 t) {
	vec2 xy = t.rg * 2.0 - 1.0;
	return vec3(xy, sqrt(max(1.0 - dot(xy, xy), 0.0)));
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + world_origin;
	vc = COLOR;
	plan = CUSTOM0;
}

void fragment() {
	float lat = UV.x;
	float along = UV.y;
	float hw = UV2.x;
	float cls = UV2.y;
	float a = abs(lat);
	bool over = plan.x > 9.5;
	float lanes = over ? plan.x - 10.0 : plan.x;
	bool bare = junction || over || plan.x < -0.5;
	bool fast = plan.w < -0.5;
	bool street = plan.x > 0.5 && !fast;
	float dist = length(VERTEX);
	float near = clamp(1.0 - dist / 110.0, 0.0, 1.0);
	float n = noise(wp.xz * 1.3);
	float nf = mix(0.5, noise(wp.xz * 19.0), near);
	float nl = noise(wp.xz * 0.07);
	float npatch = noise(wp.xz * 0.023 + 7.0);
	float gravel_road = bare || fast ? 0.0 : step(1.5, cls);

	// Wheel tracks: polished darker on asphalt, compacted on gravel.
	float lane = hw * 0.5;
	float in_lane = a; // metres from the inner edge of the lane
	if (street) {
		lane = plan.y * 0.5;
		in_lane = a < plan.z * 0.5 ? 100.0 : mod(a - plan.z * 0.5, plan.y);
		if (a > hw) {
			in_lane = 100.0;
		}
	} else if (fast) {
		// A slip road is measured from the middle of its one lane.
		lane = plan.y * 0.5;
		float from = plan.w > -1.5 ? a - plan.z * 0.5 : lat + lane;
		in_lane = from < 0.0 || from > plan.x * plan.y ? 100.0 : mod(from, plan.y);
	}
	float track = 0.0;
	if (!bare) {
		float t = abs(in_lane - (gravel_road > 0.5 ? 0.0 : lane));
		track = (1.0 - smoothstep(0.22, 0.6, abs(t - 0.8))) * 0.5;
	}

	vec3 asphalt = vec3(0.058) * (0.85 + 0.3 * n) * (0.8 + 0.4 * nf);
	vec3 gravel = vec3(0.27, 0.235, 0.19) * (0.7 + 0.6 * nf) * (0.85 + 0.3 * n);
	vec3 nm = vec3(0.0, 0.0, 1.0);
	float rough_asphalt = 0.86;
	float ao = 1.0;
	float stones = nf * 2.0; // how far each spot stands up out of the surface
	float gloss = 0.0; // tar and polish
	vec3 verge = vec3(0.205, 0.188, 0.162) * (0.7 + 0.6 * nf);
	vec3 verge_n = vec3(0.0, 0.0, 1.0);
	// Older, cracked surface in patches.
	float old = smoothstep(0.55, 0.7, npatch + (n - 0.5) * 0.15);
	if (use_textures) {
		vec2 uv = wp.xz / 3.5;
		vec3 ta = texture(asphalt_a_albedo, uv).rgb / asphalt_a_mean;
		vec3 na = unpack(texture(asphalt_a_normal, uv));
		vec3 arm = texture(asphalt_a_arm, uv).rgb;
		vec3 far = texture(asphalt_a_albedo, uv * 0.13).rgb / asphalt_a_mean;
		ta *= mix(vec3(1.0), far, 0.5);
		if (old > 0.0 && gravel_road < 0.5) {
			vec2 uvb = wp.xz / 4.5 + 0.37;
			vec3 tb = texture(asphalt_b_albedo, uvb).rgb / asphalt_b_mean;
			vec3 nb = unpack(texture(asphalt_b_normal, uvb));
			ta = mix(ta, tb * 1.25, old);
			na = mix(na, nb, old);
		}
		ta = clamp(ta, 0.0, 3.0);
		ta = mix(vec3(dot(ta, vec3(0.3333))), ta, 0.45);
		stones = ta.g;
		asphalt = vec3(0.066, 0.067, 0.071) * ta;
		rough_asphalt = mix(0.9, arm.g, near);
		ao = mix(1.0, arm.r, near);
		nm = na;
		if (gravel_road > 0.5) {
			vec2 uvg = wp.xz / 2.6;
			gravel = vec3(0.25, 0.22, 0.18) * clamp(texture(gravel_albedo, uvg).rgb / gravel_mean, 0.0, 3.0);
			nm = unpack(texture(gravel_normal, uvg));
		}
		nm = mix(vec3(0.0, 0.0, 1.0), nm, near);
		if (a > hw - 0.45 || fast) {
			vec2 uvg = wp.xz / 2.6;
			vec3 tg = clamp(texture(gravel_albedo, uvg).rgb / gravel_mean, 0.0, 3.0);
			verge = vec3(0.205, 0.188, 0.162) * mix(vec3(dot(tg, vec3(0.3333))), tg, 0.55);
			verge_n = mix(vec3(0.0, 0.0, 1.0), unpack(texture(gravel_normal, uvg)), near);
		}
	}
	asphalt *= (0.8 + 0.4 * nl) * (0.92 + 0.16 * n);
	if (!bare && gravel_road < 0.5) {
		// Tyres polish two tracks in each lane; oil darkens the strip between them.
		asphalt *= 1.0 - 0.2 * track;
		gloss = track * 0.35;
		float oil = (1.0 - smoothstep(0.1, 0.5, abs(in_lane - lane))) * noise(vec2(lat * 3.0, along * 0.21));
		asphalt *= 1.0 - 0.22 * oil;
		// Mended places: a neat rectangle of newer, darker asphalt with a tar seam round it.
		float cell = floor(along / 34.0);
		float pr = hash(vec2(cell, floor(wp.x * 0.0004) + 3.0));
		if (pr > 0.72) {
			float side = pr > 0.86 ? 1.0 : -1.0;
			float mid = (cell + 0.3 + 0.4 * fract(pr * 13.0)) * 34.0;
			vec2 half_size = vec2(0.5 + 0.9 * fract(pr * 37.0), 1.2 + 4.5 * fract(pr * 71.0));
			vec2 q = abs(vec2(lat - side * hw * (0.35 + 0.25 * fract(pr * 91.0)), along - mid)) - half_size;
			q += (n - 0.5) * 0.05;
			float d = max(q.x, q.y);
			float aw = fwidth(d) + 0.004;
			float inside = 1.0 - smoothstep(0.0, aw, d);
			float seam = (1.0 - smoothstep(0.02, 0.03 + aw, abs(d))) * clamp(0.08 / aw, 0.0, 1.0);
			asphalt = mix(asphalt, vec3(0.042, 0.042, 0.045) * (0.75 + 0.25 * stones), inside * 0.85);
			asphalt = mix(asphalt, vec3(0.012), seam * 0.8);
			gloss = max(gloss, seam * 0.8);
			old *= 1.0 - inside;
		}
		// Cracks right across, sealed with tar.
		float cc = floor(along / 11.0);
		float cr = hash(vec2(cc, 9.0));
		if (cr > 0.72) {
			float at = (cc + 0.2 + 0.6 * fract(cr * 23.0)) * 11.0 + (noise(vec2(lat * 1.4, cc)) - 0.5) * 1.1 + (noise(vec2(lat * 7.0, cc)) - 0.5) * 0.14;
			float d = abs(along - at);
			float aw = fwidth(along) + 0.004;
			float tar = (1.0 - smoothstep(0.022, 0.028 + aw, d)) * clamp(0.05 / aw, 0.0, 1.0) * step(cr * 7.0 - 4.0, a + 1.0);
			asphalt = mix(asphalt, vec3(0.012), tar * 0.85);
			gloss = max(gloss, tar * 0.8);
		}
		// The seam where the two halves were laid, just off the centre line.
		float js = (1.0 - smoothstep(0.008, 0.012 + fwidth(lat), abs(lat - 0.17 + (n - 0.5) * 0.05))) * clamp(0.03 / (fwidth(lat) + 0.001), 0.0, 1.0);
		asphalt *= 1.0 - 0.5 * js;
	}
	float rut = (1.0 - smoothstep(0.2, 0.6, abs(a - 0.8))) * 0.2;
	gravel *= 1.0 - rut;
	// A web of fine cracks where the surface is old.
	float cn = noise(wp.xz * 0.9 + 31.0);
	float crack = smoothstep(0.488, 0.5, cn) * (1.0 - smoothstep(0.5, 0.512, cn));
	float cn2 = noise(wp.xz * 3.1 + 11.0);
	crack = max(crack, smoothstep(0.47, 0.5, cn2) * (1.0 - smoothstep(0.5, 0.53, cn2)) * old);
	asphalt = mix(asphalt, vec3(0.014), crack * near * (0.08 + 0.3 * old));

	// Painted lines, worn where tyres cross them.
	float aa = fwidth(lat) * 1.1 + 0.001;
	float line_fade = bare && !over ? 0.0 : (over ? 0.85 : vc.r) * clamp(1.0 - fwidth(lat) / 0.5, 0.0, 1.0);
	float edge = 1.0 - smoothstep(0.06, 0.06 + aa, abs(a - (hw - 0.24)));
	float period = cls < 0.5 ? 12.0 : 9.0;
	float ph = fract(along / period);
	float da = fwidth(along) / period;
	float dash = smoothstep(0.0, da, ph) * (1.0 - smoothstep(3.0 / period, 3.0 / period + da, ph));
	dash = mix(dash, 0.25, clamp(da * 4.0, 0.0, 1.0));
	float centre = (1.0 - smoothstep(0.06, 0.06 + aa, a)) * dash;
	if (street) {
		edge = 0.0;
		if (plan.z > 0.5) {
			centre = 0.0; // an island stands there
		} else if (lanes > 1.5 && !over) {
			centre = 1.0 - smoothstep(0.05, 0.05 + aa, abs(a - 0.11)); // two unbroken lines
		} else if (plan.y < 2.75) {
			centre = 0.0; // too narrow for a line
		}
		for (float k = 1.0; k < lanes - 0.5; k += 1.0) {
			centre = max(centre, (1.0 - smoothstep(0.05, 0.05 + aa, abs(a - plan.z * 0.5 - k * plan.y))) * dash);
		}
		if (plan.w > 0.5) {
			// Places to park: a line along them and one between each two.
			float tick = abs(fract(along / 5.8 + 0.5) - 0.5) * 5.8;
			float at = fwidth(along) * 1.1 + 0.001;
			edge = 0.8 * max((1.0 - smoothstep(0.045, 0.045 + aa, abs(a - hw - 0.05))) * step(0.35, fract(along / 1.45)),
					(1.0 - smoothstep(0.045, 0.045 + at, tick)) * step(hw, a) * clamp(0.09 / at, 0.0, 1.0));
		}
	}
	if (fast) {
		// Long dashes between the lanes, and an unbroken line at each side of them.
		float mp = fract(along / 18.0);
		float md = fwidth(along) / 18.0;
		float long_dash = mix(smoothstep(0.0, md, mp) * (1.0 - smoothstep(0.333, 0.333 + md, mp)), 0.333, clamp(md * 4.0, 0.0, 1.0));
		centre = 0.0;
		if (plan.w > -1.5) {
			float run = a - plan.z * 0.5;
			edge = max(1.0 - smoothstep(0.075, 0.075 + aa, abs(run - 0.12)), 1.0 - smoothstep(0.1, 0.1 + aa, abs(run - plan.x * plan.y - 0.1)));
			for (float k = 1.0; k < plan.x - 0.5; k += 1.0) {
				centre = max(centre, (1.0 - smoothstep(0.075, 0.075 + aa, abs(run - k * plan.y))) * long_dash);
			}
		} else {
			edge = 1.0 - smoothstep(0.075, 0.075 + aa, abs(lat - lane - 0.1));
			float inner_line = 1.0 - smoothstep(0.1, 0.1 + aa, abs(lat + lane + 0.1));
			float room = cls - lane; // paving left over between it and the motorway
			if (plan.w < -2.5 && room < 0.6) {
				// Side by side: short thick dashes, to be crossed.
				float sp = fract(along / 6.0);
				float sd = fwidth(along) / 6.0;
				inner_line *= mix(smoothstep(0.0, sd, sp) * (1.0 - smoothstep(0.5, 0.5 + sd, sp)), 0.5, clamp(sd * 4.0, 0.0, 1.0));
			}
			edge = max(edge, inner_line);
			if (plan.w < -2.5 && lat < -lane - 0.35 && room > 0.6) {
				// The nose between the two is hatched.
				float hp = fract((along + lat * 1.4) / 4.5);
				float hd = fwidth(along + lat * 1.4) / 4.5;
				centre = mix(smoothstep(0.0, hd, hp) * (1.0 - smoothstep(0.22, 0.22 + hd, hp)), 0.22, clamp(hd * 4.0, 0.0, 1.0));
			}
		}
	}
	float paint = max(edge * (cls < 0.5 || street || fast ? 1.0 : 0.8), centre) * line_fade * (1.0 - gravel_road);
	if (plan.x < -1.5) {
		paint = 1.0;
	}
	// Stones show through first; thin where wheels cross it and where the road is old.
	float wear = smoothstep(0.25, 0.75, n * 0.5 + (1.6 - stones) * 0.45 - old * 0.2 + 0.12);
	paint *= mix(0.8, wear, near * 0.75) * (1.0 - crack * 0.6);

	vec3 surface = mix(mix(asphalt, vec3(0.6, 0.6, 0.57) * (0.9 + 0.2 * nf), paint), gravel, gravel_road);

	// The edge of the asphalt has crumbled away unevenly; gravel lies against it and strays onto it.
	float ragged = (noise(wp.xz * 0.6 + 5.0) - 0.5) * 0.22 + (noise(wp.xz * 2.7) - 0.5) * 0.2 + (nf - 0.5) * 0.07;
	// On a bridge and in a tunnel there is no earth beside the road: it is paved from wall to wall.
	float walled = max(vc.g, smoothstep(0.0, 0.3, 1.0 - vc.a)) * (1.0 - gravel_road);
	float firm = max(vc.b, walled);
	float inner = hw - 0.02 + ragged * (1.0 - firm) + (street ? plan.w + 1.0 : 0.0);
	if (fast) {
		inner = a + (vc.b - 0.9) * 0.4 + ragged * 0.3 * (1.0 - walled); // the mesh itself says where the paving ends
	}
	float on_road = 1.0 - smoothstep(-0.02, 0.02 + fwidth(a), a - inner);
	float verge_lum = dot(verge, vec3(0.3333)) / 0.185;
	float strewn = smoothstep(1.25, 1.5, verge_lum + (a - inner) * 2.2 + (n - 0.5) * 0.5) * step(hw - 0.45, a) * (1.0 - firm) * (fast ? 0.0 : 1.0);
	on_road *= 1.0 - strewn * 0.9;
	float lip = smoothstep(-0.09, 0.0, a - inner) * on_road;
	surface *= 1.0 - 0.45 * lip * (1.0 - firm);
	vec3 shoulder = verge * (0.85 + 0.3 * n) * mix(0.55, 1.0, smoothstep(0.0, 0.1, a - inner));
	float square = 0.0;
	for (int i = 0; i < 6; i++) {
		vec4 t = town_squares[i];
		if (t.z > 0.5) {
			square = max(square, 1.0 - smoothstep(t.z - 1.5, t.z, length(wp.xz - t.xy)));
		}
	}
	shoulder = mix(shoulder, asphalt, square);
	shoulder = mix(shoulder, asphalt * 1.12, walled);
	vec3 col = mix(shoulder, surface, on_road);

	float deep = 1.0 - vc.a; // inside a tunnel: dry, and no light from the sky
	float snow = snow_cover * (1.0 - deep) * (1.0 - 0.75 * track * on_road) * smoothstep(0.2, 0.5, snow_cover + n * 0.4 - (on_road * 0.25));
	float wet = wetness * (1.0 - snow) * (1.0 - 0.85 * deep);
	// Water sits in the wheel tracks and low spots first.
	float puddle = smoothstep(0.55, 0.9, wet * (0.55 + 0.6 * nl + 0.5 * track)) * on_road * (1.0 - gravel_road);
	col *= 1.0 - 0.45 * wet;
	col = mix(col, vec3(0.84, 0.86, 0.9), snow);
	ALBEDO = col;
	float rough = mix(0.95, mix(rough_asphalt * (1.0 - 0.3 * gloss), 0.6, paint), on_road * (1.0 - gravel_road));
	rough = mix(rough, 0.3, wet * 0.75 * on_road);
	rough = mix(rough, 0.03, puddle);
	ROUGHNESS = mix(rough, 0.8, snow);
	SPECULAR = mix(0.25, 0.42, max(on_road, walled));
	AO = ao * mix(1.0, 0.04, deep);
	AO_LIGHT_AFFECT = 0.2 * (1.0 - deep);
	EMISSION = col * vec3(1.0, 0.86, 0.66) * 0.07 * deep;
	if (use_textures) {
		// Relief from the scan, flattened where water or snow fills it. The
		// texture is laid out along world X and Z.
		nm = mix(verge_n, nm, max(on_road, walled));
		nm.xy *= (1.0 - puddle) * (1.0 - snow * 0.8);
		vec3 tx = normalize((VIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
		vec3 tz = normalize((VIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
		NORMAL = normalize(NORMAL * nm.z + tx * nm.x - tz * nm.y);
	}
}
