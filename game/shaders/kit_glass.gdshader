shader_type spatial;
// Clear glass you see the street through: shelters, phone boxes, balcony fronts. Also falling water, and the
// pools of light under lamps too far away to have a real light.
render_mode cull_disabled, depth_draw_never;

//FADE

global uniform float wetness;
uniform float night = 0.0;
uniform vec4 lamps[14]; // those with a real light: place, strength

#ifdef FADE
instance uniform float fade = 1.0;
#endif

const float GLOW = 5.0; // Mode in kit_mesh.h
varying flat float pool;

void vertex() {
	pool = abs(CUSTOM0.g * 255.0 - GLOW) < 0.5 ? 1.0 : 0.0;
	if (pool > 0.5) {
		// Drawn a little nearer than it is, so that it lies on the road instead of in it.
		vec4 at = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
		POSITION = night < 0.02 ? vec4(2.0, 2.0, 2.0, 1.0) : PROJECTION_MATRIX * vec4(at.xyz * 0.985, 1.0);
	}
}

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
	if (pool > 0.5) {
		float r = length(UV);
		float light = pow(clamp(1.0 - r, 0.0, 1.0), 1.9);
		EMISSION = COLOR.rgb * 0.42;
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
		// Where a real light shines there is no need for this one.
		vec2 at = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
		float real = 0.0;
		for (int i = 0; i < 14; i++) {
			real = max(real, lamps[i].w * (1.0 - smoothstep(7.0, 13.0, distance(at, lamps[i].xz))));
		}
		ALPHA = light * 0.45 * night * (1.0 - real);
	}
#ifdef FADE
	ALPHA *= abs(fade);
#endif
}
