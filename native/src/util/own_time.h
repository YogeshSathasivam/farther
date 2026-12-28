#pragma once

#include <godot_cpp/classes/object.hpp>

// How long the thread that asks has really been at work. A clock on the wall also counts the time in which other
// programs had the processor; the tests of smooth loading must not blame the game for those.
class OwnTime : public godot::Object {
	GDCLASS(OwnTime, godot::Object)

protected:
	static void _bind_methods();

public:
	static int64_t usec();
	// How long the main thread has waited for the threads that make the land.
	static int64_t waited();
};
