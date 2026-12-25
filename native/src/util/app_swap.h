#pragma once
#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/string.hpp>

// For the updater on a Mac: makes two folders change places in one step. The system does it whole or not at all,
// so losing power half way leaves either the old game or the new one, never a mixture and never nothing.
// Only the Mac has any of this; on other systems the answers are "no".
class AppSwap : public godot::Object {
	GDCLASS(AppSwap, godot::Object)

protected:
	static void _bind_methods();

public:
	// Whether folders inside this one can change places: tried out with two empty ones.
	static bool possible_in(const godot::String &folder);
	// Whether the player may move and replace this folder.
	static bool may_replace(const godot::String &folder);
	// Waits until everything in a folder has really reached the disk.
	static bool settle(const godot::String &folder);
	// Swaps now. Returns 0, or the system's error number.
	static int swap(const godot::String &a, const godot::String &b);
	// Swaps as the very last thing before the program ends, when nothing reads the game's files any more, and then
	// writes the error number (0 when it worked) into note. Empty names call it off.
	static void swap_at_end(const godot::String &a, const godot::String &b, const godot::String &note);
	// Called by the library as it is put away.
	static void the_end();
};
