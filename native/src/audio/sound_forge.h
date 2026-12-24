// Makes the short sounds and the background loops once, when the game starts:
// knocks, clicks, the horn, menu sounds, birds and passing traffic.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

namespace godot {

class SoundForge : public RefCounted {
	GDCLASS(SoundForge, RefCounted)

public:
	static PackedStringArray get_names();
	// {"data": 16-bit samples, "rate", "stereo", "loop"}, or empty when there is no such sound.
	static Dictionary make(const String &name);

protected:
	static void _bind_methods();
};

} // namespace godot
