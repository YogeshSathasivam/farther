shader_type spatial;
// The lines between doors, bonnet and wings of traffic. They are thinner than a pixel from a few metres on and would
// break into dashes, so they are never drawn thinner than about a pixel: they get fainter instead.
// The normal holds the way out from the middle of the line, the vertex colour 1 on its rim (tools/art/vehicles/body.py).
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

const float HALF = 0.0034; // half the real width, metres

varying float share;

void vertex() {
	vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	float pixel = 2.0 * -(MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).z / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
	float wide = max(HALF, 0.62 * pixel);
	share = HALF / wide;
	VERTEX += normalize(NORMAL) * (wide - HALF) * step(0.5, COLOR.r);
	VERTEX += (eye - VERTEX) * 0.0015; // clear of the paint it lies on
}

void fragment() {
	ALBEDO = vec3(0.004);
	ALPHA = 0.92 * share;
}
