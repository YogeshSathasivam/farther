shader_type spatial;
// The dark under a vehicle in its pictures for the menus: the same as contact_shadow.gdshader draws on the road, on a
// flat plane and as a layer of black, for a picture without a background.
render_mode unshaded, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 body = vec4(0.9, 2.2, 0.16, 1.4); // half width, half length, clearance, height
uniform vec4 tyre = vec4(0.75, 0.11, 0.33, 0.0); // half track, half width, radius, how many axles
uniform vec4 axles = vec4(-1.3, 1.3, 0.0, 0.0);
uniform float middle = 0.0; // where the middle of the body lies

varying vec2 p;

void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float under_tyre(vec2 at) {
	vec2 d = max(abs(p - at) - vec2(tyre.y * 0.85, tyre.z * 0.24), 0.0);
	float away = length(d * vec2(1.0, 0.8));
	float reach = tyre.z * 0.42;
	return 1.0 - away / sqrt(away * away + reach * reach);
}

void fragment() {
	vec2 out_by = abs(p - vec2(0.0, middle)) - body.xy;
	float h = body.z;
	vec2 plate = 0.5 - 0.5 * out_by / sqrt(out_by * out_by + h * h);
	float away = length(max(out_by, 0.0));
	float tall = min(body.w, 1.6) * 0.5;
	float ends = smoothstep(0.8, 0.3, away);
	float wall = (1.0 - away / sqrt(away * away + tall * tall)) * 0.42 * ends;
	float hidden = max(plate.x * plate.y * 0.96, wall);
	float dark = 0.0;
	for (int i = 0; i < int(tyre.w); i++) {
		dark = max(dark, max(under_tyre(vec2(-tyre.x, axles[i])), under_tyre(vec2(tyre.x, axles[i]))));
	}
	ALBEDO = vec3(0.0);
	// Gone before the picture ends, or it would be cut off in a straight line.
	vec2 edge = min(SCREEN_UV, 1.0 - SCREEN_UV);
	float room = smoothstep(0.0, 0.07, edge.y) * smoothstep(0.0, 0.04, edge.x);
	ALPHA = (1.0 - (1.0 - hidden) * (1.0 - dark * 0.86)) * ends * room;
}
