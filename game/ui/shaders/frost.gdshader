shader_type canvas_item;
// What is behind a menu, softened and darkened.
uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float amount = 0.72;
uniform float blur = 3.0;
uniform vec4 ink : source_color = vec4(0.016, 0.020, 0.027, 1.0);

void fragment() {
	vec3 c = textureLod(screen, SCREEN_UV, blur).rgb;
	vec2 o = SCREEN_PIXEL_SIZE * exp2(blur);
	c += textureLod(screen, SCREEN_UV + o * vec2(1.0, 0.6), blur).rgb;
	c += textureLod(screen, SCREEN_UV + o * vec2(-0.6, 1.0), blur).rgb;
	c += textureLod(screen, SCREEN_UV + o * vec2(-1.0, -0.6), blur).rgb;
	c += textureLod(screen, SCREEN_UV + o * vec2(0.6, -1.0), blur).rgb;
	c *= 0.2;
	float g = dot(c, vec3(0.3, 0.55, 0.15));
	c = mix(vec3(g), c, 0.75);
	COLOR = vec4(mix(c, ink.rgb, amount), COLOR.a);
}
