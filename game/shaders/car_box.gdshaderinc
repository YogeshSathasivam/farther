// Keeps what grows out of the player's vehicle. The three rows turn a place in the scene into one in the
// vehicle's own axes, seen from the middle of its body; car_half is half its width, its floor, half its
// length and its roof. All of it is zero while there is no vehicle. Filled in by scatter.gd in every frame.
global uniform vec4 car_row_x;
global uniform vec4 car_row_y;
global uniform vec4 car_row_z;
global uniform vec4 car_half;

vec3 in_car(vec3 place) {
	vec4 p = vec4(place, 1.0);
	return vec3(dot(car_row_x, p), dot(car_row_y, p), dot(car_row_z, p));
}

// How far a plant's tip must come down to lie under the floor; it starts to bend a hand's breadth outside.
// Only what grows from the ground the vehicle stands on: not the grass on a hill over a tunnel, or on a bank above.
float under_floor(vec3 at, vec3 half_size) {
	if (at.y > half_size.y + 3.0) {
		return 0.0;
	}
	float out_by = max(max(abs(at.x) - half_size.x, abs(at.z) - half_size.z), 0.0);
	return out_by < 0.4 && half_size.x > 0.0 ? max(at.y - (half_size.y - 0.04 + out_by * 3.0), 0.0) : 0.0;
}

// What still reaches through a wall from outside is not drawn.
bool inside_car(vec3 at) {
	return abs(at.x) < car_half.x - 0.02 && abs(at.z) < car_half.z - 0.02 && at.y > car_half.y && at.y < car_half.w;
}
