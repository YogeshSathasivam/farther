shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;
// One square of the land: cover, shaded hills, contour lines, and water with a shore that stays smooth
// however close one looks, because it is worked out here from the height.
#include "map_common.gdshaderinc"

uniform sampler2D ground : filter_linear, repeat_disable; // height over base, light, water over the ground, farmland
uniform sampler2D cover : filter_linear, repeat_disable; // forest, sand, rock, snow
uniform float base = 0.0;
uniform float shown = 1.0;
uniform float steps = 128.0;
uniform float contour = 0.0; // metres between lines, 0 for none
uniform float contour_strength = 0.0;
uniform float relief = 1.0;

uniform vec4 grass : source_color;
uniform vec4 forest : source_color;
uniform vec4 field_a : source_color;
uniform vec4 field_b : source_color;
uniform vec4 sand : source_color;
uniform vec4 rock : source_color;
uniform vec4 snow : source_color;
uniform vec4 water : source_color;
uniform vec4 deep : source_color;
uniform vec4 shore : source_color;
uniform vec4 shade : source_color; // of slopes away from the light, how strong in a
uniform vec4 glow : source_color; // and towards it
uniform vec4 line_colour : source_color;

varying float depth;

void vertex() {
	depth = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
}

// Smooth in both directions: four soft samples stand for sixteen.
vec4 smooth_sample(sampler2D t, vec2 at, float size) {
	vec2 p = at - 0.5;
	vec2 f = fract(p);
	p = floor(p) + 0.5;
	vec2 f2 = f * f;
	vec2 f3 = f2 * f;
	vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
	vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
	vec2 w3 = f3 / 6.0;
	vec2 w2 = 1.0 - w0 - w1 - w3;
	vec2 g0 = w0 + w1;
	vec2 g1 = w2 + w3;
	vec2 a = (p - 1.0 + w1 / g0) / size;
	vec2 b = (p + 1.0 + w3 / g1) / size;
	return (textureLod(t, vec2(a.x, a.y), 0.0) * g0.x + textureLod(t, vec2(b.x, a.y), 0.0) * g1.x) * g0.y + (textureLod(t, vec2(a.x, b.y), 0.0) * g0.x + textureLod(t, vec2(b.x, b.y), 0.0) * g1.x) * g1.y;
}

void fragment() {
	float size = steps + 3.0;
	vec2 at = UV * steps + 1.5; // the first row lies outside the square
	vec4 g = smooth_sample(ground, at, size);
	vec4 c = smooth_sample(cover, at, size);
	float h = g.r + base;
	vec3 col = grass.rgb;
	float farm = smoothstep(0.02, 0.3, g.a);
	col = mix(col, mix(field_a.rgb, field_b.rgb, clamp((g.a - 0.3) / 0.7, 0.0, 1.0)), farm);
	col = mix(col, forest.rgb, smoothstep(0.12, 0.62, c.r));
	col = mix(col, sand.rgb, smoothstep(0.1, 0.9, c.g));
	col = mix(col, rock.rgb, smoothstep(0.15, 0.85, c.b) * 0.8);
	col = mix(col, snow.rgb, smoothstep(0.2, 0.75, c.a));
	float lit = g.g * relief;
	col = mix(col, shade.rgb, clamp(-lit * 1.15, 0.0, 1.0) * shade.a);
	col = mix(col, glow.rgb, clamp(lit, 0.0, 1.0) * glow.a);
	if (contour > 0.0) {
		float k = h / contour;
		float w = fwidth(k);
		float near = abs(fract(k - 0.5) - 0.5) / max(w, 0.00001);
		float fifth = abs(fract(k / 5.0 - 0.5) - 0.5) * 5.0 / max(w, 0.00001);
		// How steep it is hereabouts decides which lines there is room for: on slopes only every fifth.
		vec2 low = clamp(at - 5.0, 0.5, size - 0.5);
		vec2 high = clamp(at + 5.0, 0.5, size - 0.5);
		vec2 rise = vec2(textureLod(ground, vec2(high.x, at.y) / size, 0.0).r - textureLod(ground, vec2(low.x, at.y) / size, 0.0).r,
			textureLod(ground, vec2(at.x, high.y) / size, 0.0).r - textureLod(ground, vec2(at.x, low.y) / size, 0.0).r) / (high - low);
		float close = length(rise) * length(fwidth(at)) * 0.707 / contour / unit; // lines to a point
		float thin = clamp(1.1 * unit - near, 0.0, 1.0) * 0.6 * (1.0 - smoothstep(0.09, 0.15, close));
		float thick = clamp(1.6 * unit - fifth, 0.0, 1.0) * (1.0 - smoothstep(0.5, 0.9, close));
		col = mix(col, line_colour.rgb, max(thin, thick) * line_colour.a * contour_strength * step(g.b, -1.0));
	}
	float px = max(fwidth(g.b), 0.0001);
	float wet = clamp(g.b / px + 0.5, 0.0, 1.0);
	vec3 sea = mix(water.rgb, deep.rgb, 1.0 - exp(-max(g.b, 0.0) / 22.0));
	float edge = clamp(1.0 - abs(g.b) / (px * 1.3 * unit), 0.0, 1.0);
	col = mix(col, sea, wet);
	col = mix(col, shore.rgb, edge * shore.a);
	ALBEDO = mix(col, haze.rgb, hazy(depth));
	ALPHA = shown;
}
