shader_type spatial;
// Reflective sheeting, as on road signs, cones and marker posts: it throws light back to where it came from, so
// whoever sits behind the headlamps sees it shine from nearly any distance, and nobody else does.
// Headlamps.shine_from() keeps the place of the player's lamps in the two shader globals.

global uniform vec4 headlamp_at; // where they are, and how strong; 0 when they are off
global uniform vec4 headlamp_to; // which way they point, and 1 on full beam
uniform vec3 colour : source_color = vec3(0.9);
uniform float rough = 0.45;
uniform float shine = 1.0;

varying vec3 place;

void vertex() {
	place = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	ALBEDO = colour;
	ROUGHNESS = rough;
	if (headlamp_at.w > 0.0) {
		vec3 way = place - headlamp_at.xyz;
		float far = length(way);
		float reach = mix(170.0, 380.0, headlamp_to.w);
		float lit = smoothstep(0.70, 0.93, dot(way / max(far, 0.01), headlamp_to.xyz)); // from 45 to 20 degrees aside
		lit *= smoothstep(reach, reach * 0.35, far) * smoothstep(0.35, 0.75, dot(NORMAL, VIEW));
		EMISSION = colour * (shine * lit * headlamp_at.w * mix(0.16, 0.24, headlamp_to.w));
	}
}
