shader_type spatial;
// Only ever drawn into shadows: the plain walls of a building, pulled in a little so that the windows, which
// lie back from the face of the wall in the detailed one, are not left in the dark.
render_mode cull_disabled, unshaded;

void vertex() {
	VERTEX -= NORMAL * 0.22;
}
