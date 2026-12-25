#pragma once
#include <godot_cpp/classes/object.hpp>

// Godot gives macOS a mouse arrow with one picture dot to each point, which is blurred on a fine screen.
// While set above 1, arrows made by this program count as having that many dots to a point.
class SharpCursor : public godot::Object {
	GDCLASS(SharpCursor, godot::Object)

protected:
	static void _bind_methods();

public:
	// Returns false where it can do nothing (every system but macOS); the picture must then be plain size.
	static bool set_dots_per_point(double dots);
};
