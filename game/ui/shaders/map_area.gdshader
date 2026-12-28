shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;
// Blocks, parks, yards and squares.
#include "map_common.gdshaderinc"

uniform vec4 colours[24] : source_color;
uniform float shown = 1.0;
varying flat int kind;
varying float depth;

void vertex() {
	kind = int(COLOR.r * 255.0 + 0.5);
	depth = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
}

void fragment() {
	vec4 c = colours[kind];
	ALBEDO = mix(c.rgb, haze.rgb, hazy(depth));
	ALPHA = c.a * shown;
}
