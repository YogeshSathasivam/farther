shader_type canvas_item;
// Fades everything on the small map out towards its rim, whatever way the map is turned.
uniform vec2 middle = vec2(0.0);
uniform float radius = 100.0;
varying vec2 at;

void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	COLOR.a *= 1.0 - smoothstep(radius * 0.86, radius, distance(at, middle));
}
