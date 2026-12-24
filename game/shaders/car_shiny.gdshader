shader_type spatial;
// Chrome, bright metal and gloss plastic on a car: mirrors what stands around the car.
global uniform samplerCube car_env; // (car_probe.gd)
global uniform float car_env_on;

uniform vec3 colour : source_color = vec3(0.8);
uniform float rough : hint_range(0.0, 1.0) = 0.1;
uniform float metal : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	ALBEDO = colour * COLOR.rgb;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = 0.55;
	if (car_env_on > 0.5) {
		vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
		RADIANCE = vec4(textureLod(car_env, r, rough * 5.0).rgb * COLOR.r, 1.0);
	}
}
