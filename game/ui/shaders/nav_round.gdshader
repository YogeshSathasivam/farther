shader_type canvas_item;
// The round map: it darkens a little towards the edge, a thin rim lit from above lies round it, and a soft shadow
// under it lifts it off the road. The control is larger than the map by pad on every side, for the shadow.

uniform float across = 208.0; // of the rim, in the canvas's own points
uniform float pad = 16.0;
uniform float one = 1.0; // the size of one point of the display's words and signs

void fragment() {
	vec2 p = (UV - 0.5) * (across + 2.0 * pad);
	float r = across * 0.5;
	float d = length(p);
	float soft = max(fwidth(p.x), 0.01); // d itself does not change across the very middle
	vec3 c = texture(TEXTURE, clamp(p / across + 0.5, 0.0, 1.0)).rgb;
	// Towards the edge the map sinks into the dark, where the marks of the compass stand.
	float sink = smoothstep(r - 34.0 * one, r - 3.0 * one, d);
	c = mix(c, vec3(0.018, 0.022, 0.03), sink * sink * 0.62);
	float rim = 2.6 * one;
	float up = clamp(0.5 - p.y / max(d, 1.0) * 0.5, 0.0, 1.0);
	vec3 metal = mix(vec3(0.10, 0.11, 0.125), vec3(0.62, 0.64, 0.67), up * up);
	float on_rim = smoothstep(r - rim - soft, r - rim, d);
	c = mix(c, metal, on_rim);
	// A dark hair line inside the rim, so that it stands off the map.
	c *= 1.0 - 0.55 * smoothstep(r - rim - 1.6 * one, r - rim - soft, d) * (1.0 - on_rim);
	float inside = 1.0 - smoothstep(r - soft, r, d);
	float under = length(p - vec2(0.0, 3.0 * one));
	float shade = 0.42 * pow(1.0 - clamp((under - r + 5.0 * one) / (pad + 2.0 * one), 0.0, 1.0), 2.0);
	COLOR = vec4(mix(vec3(0.0), c, inside), COLOR.a * max(inside, shade));
}
