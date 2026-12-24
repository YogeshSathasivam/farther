shader_type spatial;
render_mode specular_schlick_ggx;
// Wet tarmac: a mirrored view of the scene, broken up by roughness and standing water.

uniform sampler2D mirror : source_color, filter_linear, repeat_disable;
uniform sampler2D grain : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tarmac : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float wet = 1.0;
uniform float strength = 1.0;
uniform vec3 far_colour : source_color = vec3(0.03, 0.02, 0.016);
uniform vec3 dawn_colour : source_color = vec3(1.0, 0.42, 0.12);
uniform float power = 1.0;
uniform vec2 car = vec2(0.9, 2.2); // half the width and length of what stands on it

varying vec3 world;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world.xz;
	float dist = length(world - CAMERA_POSITION_WORLD);
	vec3 n = texture(grain, p * 0.42).xyz * 2.0 - 1.0;
	vec3 stone = texture(tarmac, p * 0.42).rgb;
	float puddle = smoothstep(0.42, 0.66, noise(p * 0.33 + 3.7) * 0.65 + noise(p * 1.1) * 0.35) * wet;
	float fade = clamp(1.0 - dist / 55.0, 0.0, 1.0);

	// Painted lines: the road runs on past the car to the horizon.
	float px = fwidth(p.x) + 0.004;
	float edge = 1.0 - smoothstep(0.07, 0.07 + px, abs(abs(p.x) - 3.3));
	float dash_z = abs(fract(p.y / 9.0) - 0.5) * 9.0;
	float worn = 0.55 + 0.45 * noise(p * 7.0);
	float paint = edge * worn * (1.0 - smoothstep(45.0, 90.0, dist));

	float bump = mix(0.030, 0.0035, puddle) * mix(0.25, 1.0, fade);
	vec2 uv = vec2(SCREEN_UV.x, 1.0 - SCREEN_UV.y) + n.xy * bump * vec2(0.5, 1.4);
	float blur = mix(0.010, 0.0014, puddle) * (0.35 + 0.65 * fade);
	vec3 sum = vec3(0.0);
	float turn = hash(FRAGCOORD.xy) * TAU;
	for (int i = 0; i < 10; i++) {
		float a = turn + float(i) * 2.399963;
		float r = sqrt((float(i) + 0.5) / 10.0) * blur;
		sum += texture(mirror, uv + vec2(cos(a) * 0.55, sin(a) * 1.6) * r).rgb;
	}
	sum /= 10.0;
	float facing = clamp(dot(normalize(VIEW), normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz)), 0.0, 1.0);
	float fresnel = mix(0.16, 1.0, pow(1.0 - facing, 3.0));
	float amount = fresnel * mix(0.5, 1.0, puddle) * strength;

	// Little light reaches the ground under the car.
	vec2 q = abs(p) - (car - 0.35);
	float gap = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
	float shade = mix(0.03, 1.0, smoothstep(-0.25, 0.75, gap));

	ALBEDO = mix(stone * 0.085, vec3(0.20), paint * 0.7) * mix(1.0, 0.45, puddle) * shade;
	ROUGHNESS = mix(0.62, 0.16, puddle);
	SPECULAR = 0.0; // the mirrored view already holds every lamp
	NORMAL_MAP = mix(n * 0.5 + 0.5, vec3(0.5, 0.5, 1.0), puddle * 0.9);
	NORMAL_MAP_DEPTH = 0.5;
	vec3 glow = sum * amount;
	float ahead = pow(max(dot(normalize(world.xz - CAMERA_POSITION_WORLD.xz), vec2(0.0, 1.0)) * 0.5 + 0.5, 0.0), 7.0);
	vec3 horizon = mix(vec3(0.004, 0.007, 0.012), dawn_colour * 0.16, ahead) * power;
	EMISSION = mix(glow, horizon, smoothstep(60.0, 260.0, dist));
	ALBEDO *= 1.0 - smoothstep(60.0, 200.0, dist);
}
