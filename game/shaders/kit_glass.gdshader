shader_type spatial;
// Clear glass you see the street through: shelters, phone boxes, balcony fronts. Also falling water.
render_mode cull_disabled, depth_draw_never;

//FADE

global uniform float wetness;
uniform float night = 0.0;

#ifdef FADE
instance uniform float fade = 1.0;
#endif

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

void fragment() {
	float edge = pow(1.0 - clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 4.0);
	// Drops on it when it rains.
	vec2 g = UV * 38.0;
	float drop = smoothstep(0.32, 0.18, length(fract(g) - 0.5)) * step(0.72, hash(floor(g))) * wetness * clamp(1.0 - fwidth(g.x), 0.0, 1.0);
	ALBEDO = COLOR.rgb * 0.5;
	METALLIC = 0.0;
	ROUGHNESS = 0.05;
	SPECULAR = 0.6;
	ALPHA = clamp(0.14 + 0.6 * edge + drop * 0.35, 0.0, 0.85);
#ifdef FADE
	ALPHA *= abs(fade);
#endif
}
