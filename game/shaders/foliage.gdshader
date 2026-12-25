shader_type spatial;
// A whole plant: leaves and needles on branch cards, and its bark. UV2.x is the layer
// of bark, or below zero for leaves.
// Sways in the wind; sunlight shines through the leaves. A second picture says
// which way each leaf tilts and how much light gets in to it.
render_mode cull_disabled, depth_draw_opaque;
#include "res://game/shaders/car_box.gdshaderinc"
#include "res://game/shaders/tree_fade.gdshaderinc"
global uniform vec3 wind_vector;
global uniform vec3 season_tint;
global uniform float season_now; // 0 spring, 1 summer, 2 autumn, 3 winter
global uniform float snow_cover;
global uniform float wetness;
global uniform vec3 world_origin;
global uniform vec3 eye_pos;
global uniform float tree_swap; // trees further than this are drawn as pictures instead

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D detail_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray bark_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 to_bare = vec2(0.0); // from its own leaves on the sheet to the leafless twigs
uniform bool evergreen = false;
uniform bool swaps = false; // has a far-away picture to change over to
uniform vec3 tint = vec3(1.0);
uniform float alpha_cut = 0.4;
uniform int bake = 0; // 1 colour only, 2 surface direction, 3 and 4 the same in winter; for making the far-away pictures
uniform float sway_scale = 1.0;
uniform float small_until = 0.0; // undergrowth shrinks away towards this distance

varying float shade;
varying vec3 car_at;
varying vec3 world_n;
varying vec3 vary; // brightness, warmth, dryness of this one tree
varying flat float fade;
varying vec2 piece; // for the hand-over
varying float pale;
varying flat float bark_layer;
varying flat float leafless;

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

void vertex() {
	shade = COLOR.a;
	pale = COLOR.b;
	bark_layer = UV2.x;
	bool bark = UV2.x > -0.5;
	leafless = 0.0;
	vec3 origin = MODEL_MATRIX[3].xyz;
	fade = 0.0;
	float dist = distance(origin, eye_pos);
	bool gone = false;
	car_at = vec3(1e4);
	if (bake == 0) {
		if (swaps) {
			// Shadows change over sooner: the picture of a tree throws nearly the same one.
			fade = clamp((dist - (IN_SHADOW_PASS ? min(tree_swap, 36.0) : tree_swap)) / 12.0 + 0.5, 0.0, 1.0);
			gone = fade >= 1.0;
		} else if (small_until > 0.0) {
			// Each plant goes at a distance of its own.
			float end = small_until * (0.7 + 0.3 * INSTANCE_CUSTOM.x);
			float keep = 1.0 - smoothstep(end * 0.82, end, dist);
			gone = keep <= 0.02;
			VERTEX *= keep;
		}
	}
	if (gone) {
		VERTEX = vec3(0.0, -100000.0, 0.0);
	} else {
		vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec2 place = origin.xz + world_origin.xz;
		float r1 = fract(INSTANCE_CUSTOM.x * 7.13 + INSTANCE_CUSTOM.y);
		float r2 = fract(INSTANCE_CUSTOM.x * 3.7 + INSTANCE_CUSTOM.y * 11.9);
		// Neighbouring trees are related: colour drifts over a stand, and a few trees stand out.
		float stand = sin(place.x * 0.013) * sin(place.y * 0.017 + 1.3) * 0.5;
		vary = vec3(0.82 + 0.34 * r1, clamp(r2 - 0.5 + stand * 0.6, -0.7, 0.7), smoothstep(0.93, 1.0, r2));
		if (bake > 0) {
			vary = vec3(1.0, 0.0, 0.0);
		}
		if (!bark && !evergreen && (bake > 2 || (bake == 0 && season_now > 2.5 && r2 < 0.93))) {
			UV += to_bare;
			leafless = 1.0;
		}
		float t = TIME;
		float strength = length(wind_vector.xz) * sway_scale;
		vec2 wdir = normalize(wind_vector.xz + vec2(0.0001));
		// The whole tree leans and rocks; branches bob; leaves flutter.
		float h = max(VERTEX.y, 0.0);
		float gust = sin(t * 0.9 + place.x * 0.05 + place.y * 0.07) * 0.5 + sin(t * 0.37 + place.x * 0.013) * 0.5;
		float bend = h * h * 0.00045 * strength * (1.0 + 0.7 * gust);
		vec3 offs = vec3(wdir.x, 0.0, wdir.y) * bend;
		float branch = COLOR.r * strength * 0.022;
		float ph = bark ? 0.0 : COLOR.g;
		offs.y += sin(t * 1.7 + ph * 6.28 + place.x) * branch * (bark ? 0.0 : 1.0);
		offs.xz += wdir * sin(t * 1.3 + ph * 9.0 + h) * branch * (bark ? 0.0 : 0.8);
		if (!bark) {
			float flutter = COLOR.b * COLOR.r * strength * 0.005;
			offs += vec3(sin(t * 7.0 + h * 3.1 + ph * 20.0), sin(t * 8.3 + wpos.z * 2.7), cos(t * 6.1 + h * 3.3)) * flutter;
		}
		// Back into the tree's own frame (it is only turned and scaled).
		piece = tree_piece(wpos, origin, eye_pos, tree_swap);
		VERTEX += offs * mat3(MODEL_MATRIX) / dot(MODEL_MATRIX[1].xyz, MODEL_MATRIX[1].xyz);
		car_at = in_car((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz);
		if (small_until > 0.0) {
			float down = under_floor(car_at, car_half.xyz);
			VERTEX.y -= down / max(MODEL_MATRIX[1].y, 0.01);
			car_at.y -= down;
		}
	}
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	if (bake == 0 && inside_car(car_at)) {
		discard;
	}
	bool bark = bark_layer > -0.5;
	vec4 tex;
	if (bark) {
		tex = texture(bark_tex, vec3(UV, bark_layer));
	} else {
		tex = texture(leaf_tex, UV);
		if (tex.a < alpha_cut) {
			discard;
		}
	}
	if (fade > 0.0) {
		// Hand over to the far-away picture a few leaves at a time.
		float grain = tree_grain(piece);
		if (grain < fade) {
			discard;
		}
	}
	vec3 col = tex.rgb;
	float snow = 0.0;
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	if (bark) {
		col *= vec3(0.62, 0.6, 0.58) * mix(0.85, 1.1, vary.x);
		// Birch: white bark with dark flecks, darker at the foot.
		float fleck = smoothstep(0.62, 0.8, hash(floor(vec2(UV.x * 7.0, UV.y * 26.0))) * (0.6 + 0.6 * tex.g / 0.25));
		col = mix(col, mix(vec3(0.34, 0.32, 0.285) * (0.55 + tex.g * 1.8), vec3(0.06, 0.055, 0.05), fleck * 0.85), pale * smoothstep(0.5, 0.95, shade));
		// Moss and damp low on the trunk, on one side.
		float moss = (1.0 - smoothstep(0.5, 1.0, shade)) * smoothstep(-0.2, 0.8, world_n.x + world_n.y);
		col = mix(col, vec3(0.045, 0.06, 0.02) * (0.6 + tex.g * 3.0), moss * 0.6);
		ROUGHNESS = mix(0.92, 0.6, wetness);
		SPECULAR = 0.25;
		AO = mix(0.55, 1.0, shade);
		AO_LIGHT_AFFECT = 0.3;
		col *= mix(1.0, 0.6, wetness);
		snow = snow_cover * smoothstep(0.3, 0.8, world_n.y) * 0.6;
	} else {
		vec3 detail = texture(detail_tex, UV).rgb;
		vec2 leaf = detail.rg * 2.0 - 1.0;
		float lit = shade * mix(0.55, 1.0, detail.b);
		// Every tree its own green; broadleaves follow the season.
		vec3 warm = mix(vec3(0.86, 0.97, 1.02), vec3(1.12, 1.02, 0.8), vary.y + 0.5);
		vec3 seasonal = evergreen ? mix(vec3(1.0), season_tint, 0.15) : season_tint;
		col *= leafless > 0.5 ? vec3(vary.x) : tint * warm * vary.x * seasonal;
		if (!evergreen && leafless < 0.5) {
			col = mix(col, col.ggg * vec3(1.5, 1.05, 0.35), vary.z * 0.6);
		}
		col *= mix(0.72, 1.0, lit);
		// Crown shape, then the tilt of the leaf itself.
		n = normalize(n + TANGENT * leaf.x * 0.75 + BINORMAL * leaf.y * 0.75);
		// A leaf seen is a leaf that faces us: without this the far side of the crown mirrors the sky.
		float away = dot(n, VIEW);
		if (away < 0.2) {
			n = normalize(n + VIEW * (0.2 - away));
		}
		ROUGHNESS = mix(0.66, 0.52, wetness);
		SPECULAR = 0.22 * lit;
		BACKLIGHT = col * vec3(1.1, 1.2, 0.5) * lit;
		snow = snow_cover * smoothstep(-0.1, 0.6, world_n.y) * (evergreen ? 0.8 : 0.45) * smoothstep(0.35, 0.8, lit);
		AO = lit;
		AO_LIGHT_AFFECT = 0.25;
	}
	col = mix(col, vec3(0.86, 0.88, 0.92), snow);
	NORMAL = n;
	if (bake == 1 || bake == 3) {
		ALBEDO = vec3(0.0);
		// The far-away picture keeps the shade inside the crown in its colour.
		EMISSION = col * mix(0.5, 1.0, bark ? 1.0 : shade);
		BACKLIGHT = vec3(0.0);
		SPECULAR = 0.0;
	} else if (bake > 0) {
		ALBEDO = vec3(0.0);
		// Direction as seen from the front: x right, y up, z towards the viewer.
		EMISSION = n * 0.5 + 0.5;
		BACKLIGHT = vec3(0.0);
		SPECULAR = 0.0;
	} else {
		ALBEDO = col;
	}
}
