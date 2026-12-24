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
}

void fragment() {
	float lat = UV.x;
	float along = UV.y;
	float hw = UV2.x;
	float cls = UV2.y;
	float a = abs(lat);
	float dist = length(VERTEX);
	float near = clamp(1.0 - dist / 110.0, 0.0, 1.0);
	float n = noise(wp.xz * 1.3);
	float nf = mix(0.5, noise(wp.xz * 19.0), near);
	float nl = noise(wp.xz * 0.07);
	float npatch = noise(wp.xz * 0.023 + 7.0);
	float gravel_road = junction ? 0.0 : step(1.5, cls);

	// Wheel tracks: polished darker on asphalt, compacted on gravel.
	float lane = hw * 0.5;
	float track = 0.0;
	if (!junction) {
		float t = abs(a - (gravel_road > 0.5 ? 0.0 : lane));
		track = (1.0 - smoothstep(0.22, 0.6, abs(t - 0.8))) * 0.5;
	}

	vec3 asphalt = vec3(0.058) * (0.85 + 0.3 * n) * (0.8 + 0.4 * nf);
	vec3 gravel = vec3(0.27, 0.235, 0.19) * (0.7 + 0.6 * nf) * (0.85 + 0.3 * n);
	vec3 nm = vec3(0.0, 0.0, 1.0);
	float rough_asphalt = 0.86;
	float ao = 1.0;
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
		asphalt = vec3(0.052, 0.052, 0.055) * clamp(ta, 0.0, 3.0);
		rough_asphalt = mix(0.9, arm.g, near);
		ao = mix(1.0, arm.r, near);
		nm = na;
		if (gravel_road > 0.5) {
			vec2 uvg = wp.xz / 2.6;
			gravel = vec3(0.25, 0.22, 0.18) * clamp(texture(gravel_albedo, uvg).rgb / gravel_mean, 0.0, 3.0);
			nm = unpack(texture(gravel_normal, uvg));
		}
		nm = mix(vec3(0.0, 0.0, 1.0), nm, near);
	}
	asphalt *= (0.82 + 0.36 * nl) * (1.0 - 0.25 * track);
	float rut = (1.0 - smoothstep(0.2, 0.6, abs(a - 0.8))) * 0.2;
	gravel *= 1.0 - rut;
	// Tar-sealed cracks here and there.
	float cn = noise(wp.xz * 0.9 + 31.0);
	float crack = smoothstep(0.492, 0.5, cn) * (1.0 - smoothstep(0.5, 0.508, cn));
	asphalt = mix(asphalt, vec3(0.018), crack * 0.75 * near * (0.4 + 0.6 * old));

	// Painted lines, worn where tyres cross them.
	float aa = fwidth(lat) * 1.1 + 0.001;
	float line_fade = junction ? 0.0 : vc.r * clamp(1.0 - fwidth(lat) / 0.5, 0.0, 1.0);
	float edge = 1.0 - smoothstep(0.06, 0.06 + aa, abs(a - (hw - 0.24)));
	float period = cls < 0.5 ? 12.0 : 9.0;
	float ph = fract(along / period);
	float da = fwidth(along) / period;
	float dash = smoothstep(0.0, da, ph) * (1.0 - smoothstep(3.0 / period, 3.0 / period + da, ph));
	dash = mix(dash, 0.25, clamp(da * 4.0, 0.0, 1.0));
	float centre = (1.0 - smoothstep(0.06, 0.06 + aa, a)) * dash;
	float paint = max(edge * (cls < 0.5 ? 1.0 : 0.8), centre) * line_fade * (1.0 - gravel_road);
	float wear = smoothstep(0.2, 0.62, n * 0.6 + nf * 0.5 - old * 0.25);
	paint *= 0.55 + 0.45 * wear;

	vec3 surface = mix(mix(asphalt, vec3(0.6, 0.6, 0.57) * (0.9 + 0.2 * nf), paint), gravel, gravel_road);

	// Shoulder: gravel thinning out into earth.
	float edge_noise = (nf - 0.5) * 0.2 + (n - 0.5) * 0.12;
	float on_road = 1.0 - smoothstep(hw - 0.05, hw + 0.05, a + edge_noise);
	float out_t = clamp((a - hw) / 1.6, 0.0, 1.0);
	vec3 shoulder = mix(vec3(0.24, 0.215, 0.18), vec3(0.16, 0.135, 0.1), out_t) * (0.75 + 0.5 * nf);
	float square = 0.0;
	for (int i = 0; i < 6; i++) {
		vec4 t = town_squares[i];
		if (t.z > 0.5) {
			square = max(square, 1.0 - smoothstep(t.z - 1.5, t.z, length(wp.xz - t.xy)));
		}
	}
	shoulder = mix(shoulder, asphalt, square);
	vec3 col = mix(shoulder, surface, on_road);

	float snow = snow_cover * (1.0 - 0.75 * track * on_road) * smoothstep(0.2, 0.5, snow_cover + n * 0.4 - (on_road * 0.25));
	float wet = wetness * (1.0 - snow);
	// Water sits in the wheel tracks and low spots first.
	float puddle = smoothstep(0.55, 0.9, wet * (0.55 + 0.6 * nl + 0.5 * track)) * on_road * (1.0 - gravel_road);
	col *= 1.0 - 0.45 * wet;
	col = mix(col, vec3(0.84, 0.86, 0.9), snow);
	ALBEDO = col;
	float rough = mix(0.95, mix(rough_asphalt, 0.6, paint), on_road * (1.0 - gravel_road));
	rough = mix(rough, 0.3, wet * 0.75 * on_road);
	rough = mix(rough, 0.03, puddle);
	ROUGHNESS = mix(rough, 0.8, snow);
	SPECULAR = 0.4;
	AO = ao;
	AO_LIGHT_AFFECT = 0.2;
	if (use_textures) {
		// Relief from the scan, flattened where water or snow fills it. The
		// texture is laid out along world X and Z.
		nm.xy *= (1.0 - puddle) * (1.0 - snow * 0.8) * on_road;
		vec3 tx = normalize((VIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
		vec3 tz = normalize((VIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
		NORMAL = normalize(NORMAL * nm.z + tx * nm.x - tz * nm.y);
	}
}
