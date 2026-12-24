shader_type spatial;
// Runways, aprons, race tracks, kerbs and gravel traps.
//
// UV: metres across from the middle line, metres along. UV2.x: what it is
// (0 runway, 1 race track, 2 concrete apron, 3 kerb, 4 gravel, 5 plain asphalt),
// UV2.y: half its width.
global uniform vec3 world_origin;
global uniform float wetness;
global uniform float snow_cover;

uniform sampler2D asphalt_a_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_a_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_b_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_b_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_normal : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wp;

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

// 1 inside [a, b], with a soft pixel-wide edge.
float band(float x, float a, float b) {
	float w = fwidth(x) + 0.004;
	return smoothstep(a - w, a, x) * (1.0 - smoothstep(b, b + w, x));
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz + world_origin;
}

void fragment() {
	float lat = UV.x;
	float along = UV.y;
	float a = abs(lat);
	float kind = UV2.x;
	float n = noise(wp.xz * 0.31) * 0.6 + noise(wp.xz * 1.7) * 0.4;
	float fine = noise(wp.xz * 9.0);
	vec2 tuv = wp.xz / 3.1;
	vec3 c = mix(texture(asphalt_a_albedo, tuv).rgb, texture(asphalt_b_albedo, tuv * 0.83 + 0.4).rgb, smoothstep(0.35, 0.65, n));
	c = mix(vec3(dot(c, vec3(0.3333))), c, 0.35) * 0.62;
	vec2 nm = texture(asphalt_a_normal, tuv).rg * 2.0 - 1.0;
	float rough = 0.86;
	float paint = 0.0;
	vec3 paint_col = vec3(0.68);
	if (kind > 1.5 && kind < 2.5) {
		c *= 1.6;
	}
	float worn = smoothstep(0.2, 0.55, fine * 0.55 + n * 0.45);
	if (kind < 0.5) {
		// Runway: centre dashes, edges, thresholds and aiming marks, blackened where aircraft touch down.
		c *= 0.8 + 0.25 * n;
		float q = abs(along);
		paint = band(a, 0.0, 0.23) * step(fract(along / 50.0 + 0.2), 0.6) * step(q, 318.0);
		paint = max(paint, band(a, 14.0, 14.6));
		paint = max(paint, band(q, 346.0, 372.0) * step(a, 13.2) * step(1.2, a) * band(fract((a - 1.2) / 2.4) * 2.4, 0.0, 1.25));
		paint = max(paint, band(q, 250.0, 282.0) * band(a, 4.0, 7.2));
		float rubber = smoothstep(150.0, 235.0, q) * (1.0 - smoothstep(300.0, 340.0, q)) * exp(-pow((a - 2.2) / 2.0, 2.0));
		rubber *= 0.55 + 0.45 * noise(vec2(lat * 3.0, along * 0.03));
		c *= 1.0 - 0.6 * rubber;
		worn *= 1.0 - 0.5 * rubber;
	} else if (kind < 1.5) {
		// Race track: smooth and dark, a rubbered line, white edges.
		c *= vec3(0.72, 0.72, 0.75);
		float line = exp(-pow((lat - 2.4 * sin(along * 0.021)) / 2.1, 2.0));
		c *= 1.0 - 0.3 * line * (0.7 + 0.3 * noise(vec2(lat * 2.0, along * 0.05)));
		rough = mix(rough, 0.68, line);
		paint = band(a, UV2.y - 0.32, UV2.y - 0.14);
		// The start: a chequered band and grid boxes behind it (along is measured from the line).
		if (abs(along) < 1.0) {
			paint = max(paint, step(a, UV2.y - 0.4) * step(0.5, fract((floor(lat / 0.5) + floor(along / 0.5)) * 0.5)));
		}
		float back = -along - 4.0;
		if (back > 0.0 && back < 96.0) {
			float slot = floor(back / 8.0);
			float mine = mod(slot, 2.0) < 0.5 ? 1.0 : -1.0;
			float f = back - slot * 8.0;
			float x = lat * mine - 2.6;
			paint = max(paint, max(band(f, 0.0, 0.14) * step(abs(x), 1.2), band(abs(x), 1.08, 1.2) * step(f, 1.1)));
		}
	} else if (kind < 2.5) {
		// Concrete in slabs, stained where aircraft and lorries stand.
		c = mix(vec3(dot(c, vec3(0.333))) * vec3(1.05, 1.0, 0.93), vec3(0.27, 0.26, 0.235), 0.72) * (0.82 + 0.35 * n);
		vec2 s = abs(fract(vec2(lat, along) / 6.0) - 0.5) * 6.0;
		float joint = max(band(s.x, 2.96, 3.1), band(s.y, 2.96, 3.1));
		c *= 1.0 - 0.55 * joint;
		c *= 0.93 + 0.14 * hash(floor(vec2(lat, along) / 6.0));
		c *= 1.0 - 0.55 * smoothstep(0.72, 0.86, noise(vec2(lat, along) * 0.42 + 7.0));
	} else if (kind < 3.5) {
		vec3 red = vec3(0.5, 0.035, 0.03);
		c = mix(red, vec3(0.72), step(0.5, fract(along / 3.0)));
		c *= mix(1.0, 0.55, smoothstep(0.35, 0.85, fine * 0.4 + n * 0.6));
		nm *= 0.3;
		rough = 0.6;
	} else if (kind < 4.5) {
		c = texture(gravel_albedo, wp.xz / 2.2).rgb;
		c = mix(vec3(dot(c, vec3(0.3333))), c, 0.45) * vec3(1.42, 1.36, 1.25);
		nm = texture(gravel_normal, wp.xz / 2.2).rg * 2.0 - 1.0;
		rough = 0.95;
	} else {
		c *= 0.85 + 0.25 * n;
	}
	c = mix(c, paint_col, paint * worn * 0.9);
	rough = mix(rough, 0.6, paint);
	float snow = snow_cover * smoothstep(0.2, 0.5, snow_cover + n * 0.4 - 0.2);
	float wet = wetness * (1.0 - snow);
	float puddle = smoothstep(0.6, 0.9, wet * (0.5 + 0.75 * noise(wp.xz * 0.12))) * step(kind, 2.5);
	c *= 1.0 - 0.45 * wet;
	ALBEDO = mix(c, vec3(0.84, 0.86, 0.9), snow);
	ROUGHNESS = mix(mix(mix(rough, 0.3, wet * 0.75), 0.03, puddle), 0.8, snow);
	SPECULAR = 0.4;
	nm *= (1.0 - puddle) * (1.0 - snow * 0.8);
	vec3 tx = normalize((VIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
	vec3 tz = normalize((VIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
	NORMAL = normalize(NORMAL + tx * nm.x - tz * nm.y);
}
