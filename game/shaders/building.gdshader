shader_type spatial;
// Walls, roofs and paving of buildings. One material covers every wall
// texture (picked per vertex from a sheet of layers) and draws the windows
// and doors itself, so a whole street is a single mesh.
//
// CUSTOM0: x texture layer, y wall length in metres, z storeys (0 = no
// windows), w a random number for the building, plus 1 on the street front.
// UV: metres along the wall, metres above the ground floor.
render_mode cull_back;

uniform sampler2DArray albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray arm_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float night = 0.0; // 1 when the lights are on
uniform float tex_size = 2.6; // metres one copy of a texture covers
uniform float shop_fronts = 0.0;
global uniform float wetness;
global uniform float snow_cover;

varying vec4 info;
varying vec3 world_normal;

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

void vertex() {
	info = CUSTOM0;
	vec3 t = cross(vec3(0.0, 1.0, 0.0), NORMAL);
	if (dot(t, t) < 0.0001) {
		t = vec3(1.0, 0.0, 0.0);
	}
	TANGENT = normalize(t);
	BINORMAL = normalize(cross(NORMAL, TANGENT));
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// 1 inside a box given by its centre and half size, with soft edges one pixel wide.
float box(vec2 p, vec2 centre, vec2 half_size, vec2 px) {
	vec2 d = half_size - abs(p - centre);
	return clamp(d.x / px.x + 0.5, 0.0, 1.0) * clamp(d.y / px.y + 0.5, 0.0, 1.0);
}

void fragment() {
	vec3 uvw = vec3(UV / tex_size, info.x);
	vec3 albedo = texture(albedo_tex, uvw).rgb;
	if (info.z < 0.5 && info.w > 1.25) {
		// Paving and tarmac: the stone's pattern with most of its colour taken out.
		float grey = dot(albedo, vec3(0.3, 0.55, 0.15));
		albedo = mix(albedo, vec3(grey), info.w > 1.75 ? 0.95 : 0.6);
	}
	albedo *= COLOR.rgb * 2.0; // tints are stored at half strength so they can brighten
	vec3 arm = texture(arm_tex, uvw).rgb;
	vec3 nmap = texture(normal_tex, uvw).rgb;
	float rough = arm.g;
	float metal = arm.b * step(1.5, info.x) * step(info.x, 2.5) * step(info.z, 0.5) * 0.0;
	float ao = arm.r;
	vec3 glow = vec3(0.0);
	float flat_n = 0.0;

	float storeys = info.z;
	if (storeys > 0.5 && UV.y > 0.0) {
		float seed = fract(info.w);
		bool front = info.w >= 1.0;
		float len = max(info.y, 1.0);
		float bay = mix(2.5, 3.3, seed);
		float nb = max(1.0, floor(len / bay));
		float cell_w = len / nb;
		float cu = UV.x / cell_w;
		float cell = floor(cu);
		float storey_h = 3.0;
		float level = floor(UV.y / storey_h);
		if (level < storeys && len > 2.2) {
			vec2 p = vec2((cu - cell) * cell_w, UV.y - level * storey_h); // metres within this bay and storey
			vec2 px = max(fwidth(vec2(UV.x, UV.y)), vec2(0.0005));
			float r = hash(vec3(cell, level, seed * 97.0 + info.x));
			// The opening: a window, or on the ground floor a door or a shop front.
			vec2 centre = vec2(cell_w * 0.5, 1.6);
			vec2 half_size = vec2(mix(0.5, 0.62, fract(seed * 7.0)), mix(0.62, 0.72, fract(seed * 13.0)));
			float is_door = 0.0;
			if (level < 0.5) {
				bool door_bay = front && abs(cell - floor(nb * 0.5)) < 0.5;
				if (shop_fronts > 0.5 && front && !door_bay) {
					centre = vec2(cell_w * 0.5, 1.45);
					half_size = vec2(cell_w * 0.5 - 0.22, 1.1);
				} else if (door_bay) {
					centre = vec2(cell_w * 0.5, 1.05);
					half_size = vec2(0.5, 1.05);
					is_door = 1.0;
				}
			}
			// A few blank bays on the sides and back.
			float present = (front || r > 0.18) ? 1.0 : 0.0;
			float open = box(p, centre, half_size, px) * present;
			float surround = box(p, centre, half_size + vec2(0.09), px) * present;
			float pane = box(p, centre, half_size - vec2(0.06), px) * present;
			// Glazing bars: one down the middle, one across on taller windows.
			float bars = 1.0 - clamp((abs(p.x - centre.x) - 0.022) / px.x + 0.5, 0.0, 1.0);
			bars = max(bars, 1.0 - clamp((abs(p.y - centre.y - half_size.y * 0.25) - 0.022) / px.y + 0.5, 0.0, 1.0));
			if (half_size.x > 0.9) {
				bars = 1.0 - clamp((abs(fract(p.x / 1.4) - 0.5) * 1.4 - 0.03) / px.x + 0.5, 0.0, 1.0);
			}
			float glass = pane * (1.0 - bars) * (1.0 - is_door);
			float door = pane * is_door;
			vec3 frame_colour = fract(seed * 5.0) < 0.6 ? vec3(0.82, 0.81, 0.78) : vec3(0.12, 0.13, 0.14);
			// A sill under the window and a shadow line beneath the lintel give it depth.
			float sill = box(p, vec2(centre.x, centre.y - half_size.y - 0.1), vec2(half_size.x + 0.14, 0.045), px) * present * (1.0 - is_door);
			albedo = mix(albedo, albedo * 0.62 + vec3(0.2), sill * 0.8);
			albedo = mix(albedo, albedo * 0.55, (surround - open) * 0.9);
			albedo = mix(albedo, frame_colour, open);
			float inset = smoothstep(0.0, 0.16, centre.y + half_size.y - 0.06 - p.y) * smoothstep(0.0, 0.1, p.x - (centre.x - half_size.x + 0.06));
			// Glass: dark by day with a pale blind in some, lit from inside at night in some.
			float blind = step(0.72, r) * smoothstep(centre.y + half_size.y * (0.2 - fract(r * 9.0)), centre.y + half_size.y, p.y);
			vec3 glass_colour = mix(vec3(0.035, 0.045, 0.055), vec3(0.5, 0.48, 0.44), blind * 0.8) * mix(0.45, 1.0, inset);
			albedo = mix(albedo, glass_colour, glass);
			vec3 door_colour = mix(vec3(0.16, 0.08, 0.05), vec3(0.06, 0.13, 0.2), step(0.5, fract(seed * 3.0))) * mix(0.6, 1.0, inset);
			albedo = mix(albedo, door_colour, door);
			rough = mix(rough, 0.06, glass * (1.0 - blind));
			rough = mix(rough, 0.45, max(door, (open - pane)));
			ao = mix(ao, 1.0, open);
			flat_n = open;
			// A darker plinth at the foot and a pale band at each floor line break up tall walls.
			float plinth = (1.0 - clamp((p.y - 0.5) / px.y + 0.5, 0.0, 1.0)) * step(level, 0.5) * (1.0 - surround);
			albedo = mix(albedo, albedo * 0.68, plinth * 0.85);
			float band = (1.0 - clamp((p.y - 0.14) / px.y + 0.5, 0.0, 1.0)) * step(0.5, level) * clamp(1.0 - px.y * 4.0, 0.0, 1.0);
			albedo = mix(albedo, albedo * 1.16 + vec3(0.025), band * 0.8);
			float lit_share = level < 0.5 && shop_fronts > 0.5 ? 0.75 : 0.36;
			float lit = step(r, lit_share) * night;
			vec3 lamp = mix(vec3(1.0, 0.72, 0.42), vec3(0.85, 0.9, 1.0), step(0.86, fract(r * 31.0)));
			glow = lamp * lit * glass * mix(0.55, 1.6, fract(r * 17.0)) * mix(1.0, 0.45, blind);
		}
	}

	// Rain darkens and shines; snow settles on anything facing up.
	albedo *= mix(1.0, 0.78, wetness * (1.0 - flat_n));
	rough = mix(rough, rough * 0.55, wetness * (1.0 - flat_n) * 0.7);
	float snow = snow_cover * smoothstep(0.35, 0.75, world_normal.y);
	albedo = mix(albedo, vec3(0.9, 0.92, 0.95), snow);
	rough = mix(rough, 0.85, snow);

	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.5;
	AO = ao;
	NORMAL_MAP = mix(nmap, vec3(0.5, 0.5, 1.0), max(flat_n, snow));
	EMISSION = glow * 0.6;
}
