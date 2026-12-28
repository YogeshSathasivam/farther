shader_type canvas_item;
render_mode unshaded, blend_disabled;
// Draws the solid clouds of the whole sky, seen from the ground, into a square
// picture. Drawn a tile at a time, so every ray can afford enough steps to be
// free of grain.

#include "res://game/shaders/clouds.gdshaderinc"

uniform int cloud_steps = 28;

void fragment() {
	vec3 dir = dome_dir(FRAGCOORD.xy * SCREEN_PIXEL_SIZE);
	vec4 c = vec4(0.0);
	if (dir.y > 0.004) {
		vec3 sun = normalize(sun_dir);
		float night = 1.0 - smoothstep(-0.22, -0.02, sun.y);
		vec3 sun_col;
		vec3 lit;
		vec3 ambient;
		vec3 night_col;
		sky_colors(dir, dir, sun, normalize(moon_dir), sun_col, lit, ambient, night_col);
		vec3 sky_light = ambient * mix(0.95, 0.3, cloud_dark) + night_col * night;
		sky_light *= mix(1.0, 0.6, night); // or they shine over a land that lies in the dark
		vec3 sun_light = lit * mix(1.15, 0.35, cloud_dark);
		c = clouds(dir, sun, sun_light, sky_light, cloud_steps, 0.5);
	}
	COLOR = c;
}
