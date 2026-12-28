shader_type spatial;
// Grass, corn, weeds and flowers. Each instance is a tuft of three painted
// cards; the wind runs across them in waves, wheels press them flat, and they
// thin out with distance.
render_mode cull_disabled;
#include "res://game/shaders/turf.gdshaderinc"
#include "res://game/shaders/car_box.gdshaderinc"
global uniform vec3 world_origin;
global uniform vec3 wind_vector;
global uniform vec3 season_tint;
global uniform float season_now;
global uniform float snow_cover;
global uniform float wetness;

uniform float fade_start = 45.0;
uniform float fade_end = 75.0;
uniform sampler2D cards : filter_linear_mipmap, repeat_disable;
// Where wheels stand and where they were a moment ago, in pairs (x, y, z, strength).
uniform vec4 pushers[8];
// Other vehicles close by, two values each: place and half the width; heading (x, z), half the length, floor.
uniform vec4 others[8];
uniform int other_count = 0;
varying vec3 car_at;
uniform float push_reach = 0.0; // 0 when no wheel is near the grass

varying vec3 tint;
varying float height_t;
varying flat float straw;
varying vec3 card_n;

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
	// Custom data: moisture, crop colour (0 = wild grass), random, nearness to a road.
	float moist = INSTANCE_CUSTOM.x;
	float crop = INSTANCE_CUSTOM.y;
	float rnd = INSTANCE_CUSTOM.z;
	height_t = COLOR.r;
	// Which of the five pictures: corn and dry ground have seed heads, lush ground weeds and flowers, the last is maize.
	float pick = fract(rnd * 17.31);
	float cell = 0.0;
	int use = crop > 0.01 ? crop_of((crop - 0.5) * 2.0) : 0;
	vec4 look = crop > 0.01 ? crop_look(use, season_now) : vec4(0.0, 0.0, 0.0, 1.0);
	if (crop > 0.01) {
		cell = use == 1 ? 1.0 : (use == 3 ? 4.0 : (season_now < 0.5 && use == 2 ? 3.0 : 2.0));
		// Wheels leave a pair of bare tracks through a field every eighteen metres.
	} else if (pick > 0.82) {
		cell = moist > 0.4 ? (pick > 0.945 ? 3.0 : 2.0) : 1.0;
	} else if (pick > 0.62) {
		cell = 1.0;
	}
	UV.x = (UV.x + cell) * 0.2;
	straw = crop;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 wo = origin + world_origin;
	float dist = length(origin - CAMERA_POSITION_WORLD);
	// Thin out: each tuft has its own distance at which it is gone.
	float limit = mix(fade_start, fade_end, rnd);
	float keep = 1.0 - smoothstep(limit * 0.8, limit, dist);
	// Snow buries the grass, all but a few tall stalks.
	if (fract(rnd * 7.77) < snow_cover * 1.15) {
		keep *= smoothstep(0.93, 0.95, fract(rnd * 7.77 + 0.5));
	}
	if (crop > 0.01) {
		vec2 along = field_axes(wo.xz);
		float lane = abs(abs(mod(along.y, 18.0) - 9.0) - 0.95);
		keep *= smoothstep(0.28, 0.42, lane) * look.w;
		if (use >= 3) {
			// Maize and potatoes stand in rows with earth between.
			keep *= smoothstep(0.52, 0.3, abs(fract(along.y / 0.9) - 0.5));
		}
	}
	// Tall stalks right before the lens would hide everything, unless the view is from inside the car.
	vec3 eye = in_car(CAMERA_POSITION_WORLD);
	if (dist < 3.0 && (abs(eye.x) > car_half.x || abs(eye.z) > car_half.z)) {
		keep *= mix(0.25, 1.0, smoothstep(1.0, 2.6, length(origin.xz - CAMERA_POSITION_WORLD.xz)));
	}
	// Shorter beside the road, like a mown verge.
	VERTEX.y *= keep * (crop > 0.01 ? 1.0 : 0.85) * mix(1.0, 0.5, smoothstep(0.05, 0.6, INSTANCE_CUSTOM.w));
	// Mown and stunted tufts are smaller all round, not squashed.
	VERTEX.xz *= mix(0.4, 1.0, keep) * mix(1.0, 0.62, smoothstep(0.05, 0.6, INSTANCE_CUSTOM.w));
	if (keep <= 0.01) {
		VERTEX = vec3(0.0);
	}
	vec3 pressed = vec3(0.0);
	if (push_reach > 0.0 && dist < push_reach) {
		for (int i = 0; i < 4; i++) {
			vec4 a = pushers[i * 2];
			vec4 b = pushers[i * 2 + 1];
			vec2 ab = b.xz - a.xz;
			float t = clamp(dot(origin.xz - a.xz, ab) / max(dot(ab, ab), 0.0001), 0.0, 1.0);
			vec2 away = origin.xz - a.xz - ab * t;
			float d = length(away);
			// Flat under the tyre, rising again along the track behind it.
			float k = (1.0 - smoothstep(0.2, 0.62, d)) * mix(a.w, b.w, t) * step(abs(origin.y - a.y), 1.5);
			if (k > pressed.y) {
				pressed = vec3(away.x / max(d, 0.05), k, away.y / max(d, 0.05));
			}
		}
		VERTEX.y *= 1.0 - 0.86 * pressed.y;
	}
	// Wind: a slow wave across the land, plus quick local shivers.
	float strength = length(wind_vector.xz);
	vec2 wdir = normalize(wind_vector.xz + vec2(0.0001));
	float wave = sin(dot(wo.xz, wdir) * 0.14 - TIME * (1.2 + strength * 0.12)) * 0.5 + 0.5;
	wave *= noise(wo.xz * 0.05 + TIME * 0.1);
	float lean = (0.06 + 0.035 * strength * wave + 0.012 * strength) * height_t * height_t;
	float shiver = sin(TIME * (3.0 + rnd * 2.0) + rnd * 40.0 + COLOR.g * 9.0) * 0.012 * strength * height_t;
	vec3 offs = vec3(wdir.x, 0.0, wdir.y) * lean + vec3(shiver, 0.0, shiver * 0.6);
	offs.y = -lean * 0.3;
	offs = mix(offs, vec3(pressed.x, 0.0, pressed.z) * height_t * 0.35, pressed.y);
	VERTEX += offs * keep * mat3(MODEL_MATRIX) / vec3(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), dot(MODEL_MATRIX[1].xyz, MODEL_MATRIX[1].xyz), dot(MODEL_MATRIX[2].xyz, MODEL_MATRIX[2].xyz));
	// Nothing stands up through a vehicle: it lies flat under the floor and comes up again behind.
	vec3 tip = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	car_at = in_car(tip);
	float down = under_floor(car_at, car_half.xyz);
	for (int i = 0; i < other_count; i++) {
		vec4 a = others[i * 2];
		vec4 b = others[i * 2 + 1];
		vec3 d = tip - a.xyz;
		down = max(down, under_floor(vec3(d.x * b.y - d.z * b.x, d.y, d.x * b.x + d.z * b.y), vec3(a.w, b.w, b.z)));
	}
	if (down > 0.0) {
		VERTEX.y -= down / max(MODEL_MATRIX[1].y, 0.01);
		car_at = in_car((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
	}

	// Same colours as the ground under it, so the two read as one.
	float n_big = noise(wo.xz * 0.012) * 0.5 + noise(wo.xz * 0.0244 + 17.0) * 0.3 + noise(wo.xz * 0.0492 + 41.0) * 0.2;
	float green;
	vec3 c = turf_color(wo, moist, n_big, season_tint, green);
	// On sand the tufts are pale and bleached, not dark.
	float sandy = 1.0 - smoothstep(0.03, 0.16, moist);
	c = mix(c, vec3(0.42, 0.35, 0.2), sandy);
	vec3 ground = mix(c, vec3(0.5, 0.42, 0.28), sandy);
	if (crop > 0.01) {
		c = look.rgb;
		ground = mix(vec3(0.135, 0.1, 0.066), c, 0.5);
	}
	c *= 0.8 + 0.4 * rnd;
	// Meadow grass is never one green: some tufts are yellowed, some bluish.
	c *= mix(vec3(1.16, 1.02, 0.8), vec3(0.88, 1.0, 1.08), fract(rnd * 5.7));
	// Dark at the root, light at the tip.
	c = mix(ground * 0.82, c * 1.22, smoothstep(0.0, 0.6, height_t));
	c = mix(c, vec3(0.84, 0.86, 0.9), snow_cover * smoothstep(0.2, 0.9, height_t));
	tint = c * (1.0 - 0.25 * wetness);
	card_n = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Light it like the ground it stands on, not like thousands of tiny walls.
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.8));
}

void fragment() {
	if (inside_car(car_at)) {
		discard;
	}
	vec4 t = texture(cards, UV);
	// A card seen along its edge, or from high above, gives itself away as flat: let it dissolve.
	float square_on = abs(dot(normalize(card_n), VIEW));
	if (t.a < mix(1.01, 0.4, smoothstep(0.06, 0.3, square_on))) {
		discard;
	}
	// The picture gives brightness; what is not green in it has its own colour.
	vec3 col = tint * t.r * 2.1;
	vec3 petal = t.b > 0.7 ? vec3(0.85, 0.86, 0.88) : (t.b > 0.35 ? vec3(0.85, 0.62, 0.05) : (t.b < 0.12 ? vec3(0.62, 0.2, 0.5) : vec3(0.42, 0.33, 0.16)));
	if (straw > 0.01) {
		petal = straw > 0.75 && straw <= 0.81 ? vec3(0.8, 0.62, 0.02) : (crop_of((straw - 0.5) * 2.0) == 3 ? vec3(0.4, 0.33, 0.13) : tint * 1.5);
	}
	col = mix(col, petal * t.r * 1.25, t.g * (1.0 - snow_cover));
	ALBEDO = col;
	// Blades stand up: hardly any of the sky is mirrored towards the eye, even when they are wet.
	ROUGHNESS = mix(0.85, 0.7, wetness);
	SPECULAR = 0.1;
	BACKLIGHT = col * vec3(1.0, 1.0, 0.5) * 0.7 * height_t;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	AO = mix(0.65, 1.0, height_t);
	AO_LIGHT_AFFECT = 0.45;
}
