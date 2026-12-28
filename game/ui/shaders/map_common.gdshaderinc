// Shared by everything the map painter draws: the zoom and the haze towards the far edge of a tilted view.
uniform float mpp = 1.0; // metres in one picture point, when seen straight from above
uniform float unit = 1.0; // picture points in one interface point
uniform bool flat_view = true; // from above, without perspective
uniform vec4 haze : source_color = vec4(0.8, 0.85, 0.9, 1.0);
uniform float haze_from = 1.0e9;
uniform float haze_to = 2.0e9;

float hazy(float depth) {
	return flat_view ? 0.0 : smoothstep(haze_from, haze_to, depth);
}
