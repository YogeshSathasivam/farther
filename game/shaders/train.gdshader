shader_type spatial;
// The cars of trains (native/src/world/kit_trains.cpp). One material for all of them; the colours of a train and
// whether its lamps are lit are set on each car.
//
// CUSTOM0: texture layer (not used), mode, a (what it means depends on the mode), a number. UV: metres.
render_mode cull_back;

const int SOLID = 0, WINDOW = 1, HEAD = 2, TAIL = 3, LIVERY = 4, RIBBED = 5;
const int GLOSS = 1, METAL = 2, DARK_GLASS = 4;

uniform float night = 0.0; // 0 by day, 1 when it is dark
instance uniform vec4 first : source_color = vec4(0.75, 0.76, 0.78, 1.0);
instance uniform vec4 second : source_color = vec4(0.08, 0.2, 0.36, 1.0);
instance uniform vec4 load_colour : source_color = vec4(0.5, 0.2, 0.12, 1.0);
instance uniform vec2 lamps = vec2(0.0); // x: 1 white in front, 2 red in front; y: the same behind
instance uniform float dust = 0.35; // how much of the road it has on it
instance uniform float fade = 1.0;

global uniform float wetness;
global uniform float snow_cover;

varying flat vec4 info;
varying vec3 at;
varying vec3 normal_here;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	info = floor(CUSTOM0 * 255.0 + 0.5);
	at = VERTEX;
	normal_here = NORMAL;
}

void fragment() {
	if (fade < 1.0) {
		float dots = fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715))));
		if (dots > fade) {
			discard;
		}
	}
	int mode = int(info.y), a = int(info.z);
	vec3 albedo = COLOR.rgb;
	float rough = 0.62, metal = 0.0, coat = 0.0;
	vec3 glow = vec3(0.0);
	vec3 n = normal_here;
	float grime = dust * (0.35 + 0.65 * noise(at.zy * vec2(1.7, 3.1))) * smoothstep(3.6, 0.6, at.y);
	if (mode == SOLID) {
		if (a == GLOSS) {
			rough = 0.3;
		} else if (a == METAL) {
			rough = 0.4;
			metal = 0.7;
		} else if (a == DARK_GLASS) {
			rough = 0.06;
			grime *= 0.25;
		}
	} else if (mode == WINDOW) {
		// Behind the glass: rows of seats and heads of light, seen dimly by day and bright by night.
		vec2 p = vec2(at.z, at.y);
		float seat = smoothstep(0.32, 0.28, abs(fract(p.x / 0.86) - 0.5)) * step(p.y, 1.96 + 0.05 * sin(floor(p.x / 0.86) * 2.4));
		float strip = smoothstep(2.28, 2.38, p.y);
		vec3 inside = mix(vec3(0.86, 0.80, 0.70), vec3(0.10, 0.14, 0.24), seat * 0.85) + strip * vec3(0.5, 0.48, 0.42);
		albedo = mix(vec3(0.012, 0.015, 0.018), inside * 0.05, 0.7);
		glow = inside * night * 1.5;
		rough = 0.05;
		grime = 0.0;
	} else if (mode == HEAD || mode == TAIL) {
		float end = a == 1 ? lamps.y : lamps.x;
		float on = mode == HEAD ? step(0.5, end) * step(end, 1.5) : step(1.5, end);
		albedo = mode == HEAD ? vec3(0.55) : vec3(0.22, 0.01, 0.01);
		glow = (mode == HEAD ? vec3(1.0, 0.95, 0.84) * mix(3.0, 14.0, night) : vec3(1.0, 0.05, 0.02) * mix(1.6, 5.0, night)) * on;
		rough = 0.15;
		grime = 0.0;
	} else {
		albedo = a == 0 ? first.rgb : (a == 1 ? second.rgb : load_colour.rgb);
		rough = 0.34;
		if (mode == RIBBED) {
			// Pressed steel: folds a foot apart, on the sides that stand upright.
			float along = abs(n.x) > 0.5 ? at.z : at.x;
			float w = fract(along / 0.28);
			float px = fwidth(along) / 0.28;
			float slope = (smoothstep(0.0, 0.18, w) - smoothstep(0.18, 0.36, w)) - (smoothstep(0.5, 0.68, w) - smoothstep(0.68, 0.86, w));
			slope *= clamp(1.0 - px * 2.0, 0.0, 1.0) * step(abs(n.y), 0.5);
			n = normalize(n + (abs(n.x) > 0.5 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0)) * slope * 0.7);
			albedo *= 1.0 - 0.18 * abs(slope);
			rough = 0.55;
			float rust = smoothstep(0.68, 0.86, noise(at.zy * 2.3 + info.w) * 0.6 + noise(at.zy * 9.0) * 0.4);
			albedo = mix(albedo, vec3(0.16, 0.07, 0.035), rust * 0.6);
		}
	}
	albedo = mix(albedo, vec3(0.115, 0.095, 0.075), clamp(grime, 0.0, 0.85));
	rough = mix(rough, 0.85, clamp(grime, 0.0, 1.0));
	// Rain leaves it shining, snow lies on its roofs.
	rough = mix(rough, rough * 0.45, wetness * 0.8);
	float snow = snow_cover * smoothstep(0.55, 0.85, n.y) * 0.85;
	if (mode != HEAD && mode != TAIL && mode != WINDOW) {
		albedo = mix(albedo, vec3(0.82, 0.85, 0.9), snow);
		rough = mix(rough, 0.8, snow);
		metal *= 1.0 - snow;
	}
	ALBEDO = albedo;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = glow;
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(n, 0.0)).xyz) * (FRONT_FACING ? 1.0 : -1.0);
}
