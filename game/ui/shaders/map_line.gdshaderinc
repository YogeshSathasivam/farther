// Roads, rails, rivers and the route. The mesh is only the middle of each line; its width comes from
// the zoom here, and its edge is softened over one picture point, so lines stay sharp at any size.
#include "map_common.gdshaderinc"

uniform bool casing = false; // the darker rim, drawn before the line itself
uniform vec4 colours[16] : source_color;
uniform float least[16]; // half width in interface points below which a line does not shrink
uniform float rim[16]; // how far the rim stands out, in interface points
uniform float shown[16]; // 0 to 1
uniform float gone = -1.0; // the part of the route already driven, metres
uniform vec4 gone_colour : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform float dash = 16.0; // metres

varying vec2 off; // picture points from the middle of the line, across and past its end
varying float reach; // half the width of the line, picture points
varying float along;
varying float depth;
varying flat int kind;
varying flat int pattern;

void vertex() {
	kind = int(COLOR.r * 255.0 + 0.5);
	pattern = int(COLOR.g * 255.0 + 0.5);
	depth = -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z;
	float metre = flat_view ? 1.0 / mpp : abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y * 0.5 / max(depth, 1.0);
	reach = max(UV.x * metre, least[kind] * unit) + (casing ? rim[kind] * unit : 0.0);
	if (shown[kind] <= 0.001 || (casing && rim[kind] <= 0.0)) {
		reach = 0.0;
	}
	float wide = reach > 0.0 ? reach + 1.0 : 0.0;
	VERTEX += vec3(CUSTOM0.x, 0.0, CUSTOM0.y) * wide / metre;
	off = UV2 * wide;
	along = UV.y;
}

void fragment() {
	float d = length(off);
	float soft = max(fwidth(d), 0.0001);
	float a = clamp((reach - d) / soft + 0.5, 0.0, 1.0) * clamp(reach * 2.0, 0.0, 1.0) * shown[kind];
	vec4 c = colours[kind];
	if (kind == 14 && along < gone) {
		c = gone_colour;
	}
	if (pattern == 1) {
		// In a tunnel: a broken rim round a faint road.
		a *= casing ? step(fract(along / dash), 0.55) : 0.45;
	} else if (pattern == 2) {
		a *= step(fract(along / 9.0), 0.4);
	} else if (pattern == 3 && !casing) {
		a *= step(fract(along / dash), 0.5);
	}
	ALBEDO = mix(c.rgb, haze.rgb, hazy(depth));
	ALPHA = a * c.a;
}
