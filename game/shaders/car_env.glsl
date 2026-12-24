#[compute]
#version 450
// Turns one square camera picture into one side of a cube picture, and makes
// its smaller, softer copies. Run once per side and size (see car_probe.gd).
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(set = 0, binding = 0) uniform sampler2D view;
layout(rgba16f, set = 1, binding = 0) uniform restrict writeonly image2D side;
layout(push_constant, std430) uniform Params {
	vec4 right; // the camera's own directions, w: which side of the cube (0..5)
	vec4 up; // w: size of this copy in pixels
	vec4 back; // w: how far to blur, as a share of the picture
} p;

vec3 direction(int f, vec2 a) {
	if (f == 0) return vec3(1.0, -a.y, -a.x);
	if (f == 1) return vec3(-1.0, -a.y, a.x);
	if (f == 2) return vec3(a.x, 1.0, a.y);
	if (f == 3) return vec3(a.x, -1.0, -a.y);
	if (f == 4) return vec3(a.x, -a.y, 1.0);
	return vec3(-a.x, -a.y, -1.0);
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	if (float(at.x) >= p.up.w || float(at.y) >= p.up.w) {
		return;
	}
	vec2 a = (vec2(at) + 0.5) / p.up.w * 2.0 - 1.0;
	vec3 d = direction(int(p.right.w), a);
	float depth = -dot(d, p.back.xyz);
	vec2 uv = vec2(dot(d, p.right.xyz), -dot(d, p.up.xyz)) / max(depth, 0.0001) * 0.5 + 0.5;
	vec3 sum = vec3(0.0);
	for (int y = -1; y <= 2; y++) {
		for (int x = -1; x <= 2; x++) {
			vec2 q = uv + (vec2(x, y) - 0.5) * p.back.w;
			sum += min(textureLod(view, clamp(q, vec2(0.004), vec2(0.996)), 0.0).rgb, vec3(24.0));
		}
	}
	imageStore(side, at, vec4(sum / 16.0, 1.0));
}
