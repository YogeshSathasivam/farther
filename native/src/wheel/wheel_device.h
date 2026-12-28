// Steering wheel input and force feedback through SDL. One instance owns one
// opened device. All calls are made from the main thread.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/string.hpp>

struct SDL_Joystick;
struct SDL_Haptic;

namespace godot {

class WheelDevice : public RefCounted {
	GDCLASS(WheelDevice, RefCounted)

public:
	WheelDevice();
	~WheelDevice();

	bool init();
	Array list_devices();
	bool open(int64_t instance_id);
	void close();
	bool is_open() const { return joystick != nullptr; }
	bool poll();
	PackedFloat32Array get_axes() const;
	PackedByteArray get_buttons() const;
	int64_t get_hat(int64_t index) const;
	Dictionary get_info() const;
	String get_error() const { return last_error; }

	bool ffb_available() const { return haptic != nullptr; }
	void ffb_set_force(double value);
	void ffb_set_damper(double value);
	void ffb_set_friction(double value);
	void ffb_set_spring(double value, double centre);
	void ffb_set_gain(double value);
	void ffb_stop();
	void set_rev_leds(int64_t count);
	bool can_set_range() const;
	bool set_range(double degrees);
	double get_range() const { return range_deg; }
	int64_t get_ffb_writes() const { return ffb_writes; }

protected:
	static void _bind_methods();

private:
	SDL_Joystick *joystick = nullptr;
	SDL_Haptic *haptic = nullptr;
	String last_error;
	uint32_t features = 0;
	int fx_constant = -1, fx_damper = -1, fx_friction = -1, fx_spring = -1;
	int last_force = 0, last_damper = -1, last_friction = -1, last_spring = -1, last_centre = 0;
	int last_leds = -1;
	double range_deg = 0.0; // from lock to lock as last set by us, 0 if only the player knows
	int64_t ffb_writes = 0;
	uint16_t vendor = 0, product = 0;

	void set_condition(int &effect, int &last, uint32_t type, double value, double centre);
};

} // namespace godot
