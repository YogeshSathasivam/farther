shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_always, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;
// Buildings: plain blocks with a fine edge, lower than in life so that they do not hide the road.
#include "map_common.gdshaderinc"

uniform vec4 colours[12] : source_color;
uniform vec4 edge_colour : source_color = vec4(0.6, 0.6, 0.6, 1.0);
uniform float shown = 1.0;
uniform float tall = 0.4;
varying flat int kind;
varying flat float tone;
varying float light;
varying float up;
varying float depth;

void vertex() {
	kind = int(COLOR.r * 255.0 + 0.5);
	tone = COLOR.g;
	VERTEX.y *= tall * shown;
	depth = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
	vec3 n = NORMAL;
	light = n.y > 0.5 ? 1.0 : 0.82 + 0.1 * dot(n.xz, vec2(-0.75, -0.66));
	up = n.y;
}

void fragment() {
	vec3 c = colours[kind].rgb * (0.94 + 0.08 * tone) * light;
	vec2 in_px = (UV2 - abs(UV)) / max(fwidth(UV), vec2(0.0001));
	float line = 1.0 - clamp(min(in_px.x, in_px.y) - 0.6 * unit, 0.0, 1.0);
	float size = min(UV2.x, UV2.y) / max(max(fwidth(UV.x), fwidth(UV.y)), 0.0001);
	c = mix(c, edge_colour.rgb, line * edge_colour.a * smoothstep(2.0, 7.0, size / unit) * step(0.5, up));
	ALBEDO = mix(c, haze.rgb, hazy(depth));
	ALPHA = shown;
}
