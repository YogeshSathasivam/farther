shader_type canvas_item;
// The logo being drawn: a light runs up the F and along its arm, the letters come down from the road as it passes,
// and at the end the sun comes up. Two texture reads for a spot, no state. At t = 1 it is logo.svg exactly.

uniform sampler2D when : filter_linear, repeat_disable; // logo_when.png, from tools/art/make_logo.py
uniform float t : hint_range(0.0, 1.0) = 1.0;
uniform vec3 light : source_color = vec3(1.0, 0.62, 0.2);

const float SUN_FROM = 0.70;
const float SUN_HIGH = 0.21; // height of the sun, as a share of the logo's

void fragment() {
	vec2 m = texture(when, UV).rg;
	float sun = step(0.5, m.g);
	float down = 1.0 - smoothstep(SUN_FROM, 0.97, t);
	vec2 at = UV - vec2(0.0, down * SUN_HIGH * sun);
	vec4 c = textureGrad(TEXTURE, at, dFdx(UV), dFdy(UV)); // the jump at the edge of the sun's place must not blur it
	c.a *= mix(smoothstep(0.0, 0.05, t - m.r), step(0.0, at.y), sun);
	float fresh = (1.0 - sun) * exp(-max(t - m.r, 0.0) * 9.0) * (1.0 - smoothstep(0.75, 1.0, t));
	c.rgb = mix(c.rgb, light, fresh);
	COLOR = c;
}
