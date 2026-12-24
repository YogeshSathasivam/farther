shader_type spatial;
// The inside of a tunnel and the stone front round its mouth.
//
// COLOR.r: 0 lining, 1 stone front, 0.5 walkway and apron. COLOR.g: how deep
// inside (0 at the mouth, 1 where no daylight reaches). COLOR.b: 1 on a lamp.
// UV: metres along, metres round the wall from the floor up.
render_mode cull_disabled;

uniform sampler2DArray walls_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray walls_nm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform float wetness;
global uniform float snow_cover;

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

void vertex() {
	vc = COLOR;
}

void fragment() {
	vec2 uv = UV;
	float grime = noise(uv * vec2(0.35, 0.9)) * 0.55 + noise(uv * vec2(2.1, 5.0)) * 0.3 + noise(uv * 17.0) * 0.15;
	if (vc.r > 0.75) {
		// Dressed stone, streaked by rain.
		vec3 uvs = vec3(uv / 2.6, 4.0);
		vec3 c = texture(walls_tex, uvs).rgb * vec3(2.9, 2.75, 2.5);
		c *= mix(1.05, 0.62, smoothstep(0.35, 0.8, noise(uv * vec2(1.6, 0.16)) * 0.7 + grime * 0.3));
		c = mix(c, vec3(0.86, 0.88, 0.92), snow_cover * smoothstep(0.6, 0.85, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y));
		ALBEDO = c * mix(1.0, 0.65, wetness);
		ROUGHNESS = mix(0.9, 0.5, wetness);
		NORMAL_MAP = texture(walls_nm, uvs).rgb;
		NORMAL_MAP_DEPTH = 0.8;
	} else if (vc.b > 0.5) {
		ALBEDO = vec3(0.6);
		EMISSION = vec3(1.0, 0.86, 0.62) * 5.0;
	} else {
		float deep = vc.g;
		// Rings of concrete, painted pale to shoulder height and tiled below that.
		float ring = fract(uv.x / 6.0);
		float joint = smoothstep(0.012, 0.004, min(ring, 1.0 - ring));
		vec3 c = mix(vec3(0.3, 0.285, 0.26), vec3(0.15, 0.142, 0.13), grime);
		float rough = 0.92;
		if (vc.r < 0.25) {
			float tiled = smoothstep(2.72, 2.7, uv.y);
			vec2 t = uv / vec2(0.6, 0.3);
			vec2 cell = floor(t);
			vec2 g = fract(t);
			float grout = max(smoothstep(0.025, 0.01, min(g.x, 1.0 - g.x)), smoothstep(0.05, 0.02, min(g.y, 1.0 - g.y)));
			grout *= 1.0 - smoothstep(0.02, 0.12, fwidth(t.x) + fwidth(t.y) * 0.5);
			vec3 tile = vec3(0.6, 0.58, 0.51) * (0.92 + 0.12 * hash(cell));
			// A dark band to steer by, and traffic dirt thickest low down.
			tile = mix(tile, vec3(0.08, 0.17, 0.2), step(abs(uv.y - 2.4), 0.15));
			tile *= mix(1.0, 0.42, clamp(grime * 0.75 * (1.35 - uv.y * 0.32) + 0.12, 0.0, 1.0));
			c = mix(c, mix(tile, vec3(0.17), grout), tiled);
			rough = mix(rough, 0.32 + 0.35 * grime, tiled);
			// Damp runs down from the joints overhead.
			float damp = smoothstep(0.62, 0.8, noise(vec2(uv.x * 0.9, 3.0)) * 0.75 + noise(uv * vec2(3.0, 0.5)) * 0.25);
			c *= 1.0 - 0.45 * damp;
			rough = mix(rough, 0.25, damp * 0.6);
		} else {
			c = mix(vec3(0.33), vec3(0.2), grime);
			// Hazard edge along the walkway.
			c = mix(c, vec3(0.55, 0.5, 0.36), step(uv.y, 0.09) * 0.5);
		}
		c = mix(c, c * 0.35, joint * 0.8);
		ALBEDO = c;
		ROUGHNESS = rough;
		SPECULAR = 0.45;
		// No open sky in here: only what the lamps throw back.
		AO = mix(1.0, 0.03, deep);
		AO_LIGHT_AFFECT = 0.0;
		EMISSION = c * vec3(1.0, 0.86, 0.66) * 0.1 * deep;
	}
}

void light() {
	// Sunlight cannot reach far in, even where the shadow map has ended.
	float reach = LIGHT_IS_DIRECTIONAL ? 1.0 - smoothstep(0.55, 1.0, vc.g * step(vc.r, 0.75)) : 1.0;
	float nl = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	vec3 h = normalize(LIGHT + VIEW);
	float shine = pow(clamp(dot(NORMAL, h), 0.0, 1.0), mix(90.0, 6.0, ROUGHNESS)) * mix(0.9, 0.05, ROUGHNESS);
	DIFFUSE_LIGHT += nl * ATTENUATION * LIGHT_COLOR / PI * reach;
	SPECULAR_LIGHT += nl * shine * ATTENUATION * LIGHT_COLOR * SPECULAR_AMOUNT * reach * 0.3;
}
