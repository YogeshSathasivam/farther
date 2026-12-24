shader_type canvas_item;
// The picture of the map with rounded corners, a thin light edge and the far end fading into the sky.

uniform vec2 box = vec2(380.0, 300.0); // in the canvas's own points
uniform float radius = 16.0;
uniform float edge = 1.4;
uniform vec4 edge_colour : source_color = vec4(1.0, 1.0, 1.0, 0.22);

void fragment() {
	vec2 p = abs((UV - 0.5) * box) - box * 0.5 + radius;
	float d = length(max(p, 0.0)) + min(max(p.x, p.y), 0.0) - radius;
	float soft = max(fwidth(d), 0.0001);
	vec3 c = texture(TEXTURE, UV).rgb;
	float rim = smoothstep(-edge - soft, -edge, d) * edge_colour.a;
	COLOR = vec4(mix(c, edge_colour.rgb, rim), COLOR.a * (1.0 - smoothstep(-soft, 0.0, d)));
}
