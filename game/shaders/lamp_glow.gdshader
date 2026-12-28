// What the eye makes of a lamp that points at it: a small glow, never smaller than a few hairs' breadth of the view, so
// that a car's lamps are seen from far off. Every corner of a square has the lamp's place in VERTEX, the way it points
// in NORMAL, the corner in UV and the colour in COLOR.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, ambient_light_disabled;

uniform float power = 1.0; // less when it is light outside
uniform float mist = 0.0; // how much of the light each metre of air takes

varying float bright;

void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float far = length(at);
	vec3 way = at / max(far, 0.01);
	float facing = dot(normalize(mat3(MODELVIEW_MATRIX) * NORMAL), -way);
	// Close by, the lamp itself and the picture's own bloom are enough.
	bright = power * smoothstep(0.1, 0.95, facing) * mix(0.25, 1.0, smoothstep(12.0, 90.0, far)) * exp(-mist * far) * (1.0 - smoothstep(850.0, 1000.0, far));
	float size = max(0.17, far * 0.0046) * (0.6 + 0.4 * COLOR.a);
	at -= way * min(0.35, far * 0.1);
	at.xy += (UV * 2.0 - 1.0) * size;
	POSITION = bright > 0.002 ? PROJECTION_MATRIX * vec4(at, 1.0) : vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = dot(q, q);
	ALBEDO = COLOR.rgb * bright * COLOR.a * max(1.0 - r, 0.0) * (3.0 * exp(-14.0 * r) + 0.45 * exp(-3.5 * r));
}
