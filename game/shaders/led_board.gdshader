shader_type spatial;
// A board of little lamps: one dot for each pixel of the picture, melting together with distance.
uniform sampler2D dots : source_color, filter_nearest, repeat_enable;
uniform vec3 glass : source_color = vec3(0.006, 0.006, 0.007);
uniform float energy = 2.4;

void fragment() {
	vec2 grid = vec2(textureSize(dots, 0));
	vec2 p = UV * grid;
	vec2 cell = fract(p) - 0.5;
	float wide = max(length(fwidth(p)), 0.0001);
	float round_ = 1.0 - smoothstep(0.40 - wide * 0.5, 0.40 + wide * 0.5, length(cell));
	float shape = mix(round_, 0.5, smoothstep(0.6, 1.4, wide));
	vec3 lit = texture(dots, (floor(p) + 0.5) / grid).rgb;
	ALBEDO = glass + vec3(0.012) * round_ * (1.0 - smoothstep(0.3, 0.7, wide));
	ROUGHNESS = 0.18;
	SPECULAR = 0.35;
	EMISSION = lit * shape * energy;
}
