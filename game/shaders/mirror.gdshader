shader_type spatial;
// A driving mirror. With a rear view to show it samples that; otherwise it only reflects the sky.
// All three mirrors share one picture: each shows the part its place on the car looks at.

render_mode specular_disabled; // lamps must not glare in it

uniform sampler2D rear : filter_linear, repeat_disable;
uniform float live = 0.0;
uniform vec2 span = vec2(0.55, 0.17); // half the picture, as slopes from straight back
uniform vec3 middle_left;
uniform vec3 middle_right;
uniform vec3 middle_inside;

varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	bool door = abs(at.x) > 0.55;
	vec3 c = door ? (at.x < 0.0 ? middle_left : middle_right) : middle_inside;
	vec2 slope = (at.xy - c.xy) * 2.6;
	if (door) {
		slope.x += sign(at.x) * 0.25;
		slope.y -= 0.03;
	}
	vec2 uv = vec2(0.5 - slope.x / span.x * 0.5, 0.5 - slope.y / span.y * 0.5);
	ALBEDO = mix(vec3(0.34, 0.36, 0.39), vec3(0.0), live);
	METALLIC = 1.0 - live;
	ROUGHNESS = mix(0.05, 1.0, live);
	SPECULAR = mix(0.5, 0.1, live);
	// Read only once drawn: before that the picture holds whatever was in that memory, and even nought times
	// "not a number" is not a number, which the glow then spreads as a white blot.
	EMISSION = vec3(0.0);
	if (live > 0.5) {
		EMISSION = clamp(texture(rear, uv).rgb, vec3(0.0), vec3(64.0)) * 0.88;
	}
}
