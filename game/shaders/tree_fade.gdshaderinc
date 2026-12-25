// How a tree and its far-away picture hand over to one another: in pieces about as large as a leaf, which belong to the
// tree. A pattern bound to the screen showed as dots standing still while the leaves slid through behind them.
// Both must be given the same origin, eye and size, so that a piece is always drawn by exactly one of them.

// In vertex(): where a point lies on the tree as the eye sees it, counted in pieces.
vec2 tree_piece(vec3 world, vec3 origin, vec3 eye, float swap) {
	vec2 to = normalize(eye.xz - origin.xz + vec2(0.0, 0.0001));
	vec3 d = world - origin;
	return vec2(d.x * to.y - d.z * to.x, d.y) / max(swap * 0.0026, 0.08);
}

// In fragment(): an even number from 0 to 1 for the piece.
float tree_grain(vec2 piece) {
	float row = floor(piece.y);
	piece.x += fract(row * 0.618) + 0.3 * sin(piece.y * 2.1);
	vec3 p = fract(vec3(floor(piece.x), row, floor(piece.x)) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}
