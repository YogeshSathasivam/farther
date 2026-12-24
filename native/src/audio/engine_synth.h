// Engine sound generated from revs and load, so every engine speed is covered
// without recorded samples.
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>

namespace godot {

class EngineSynth : public RefCounted {
	GDCLASS(EngineSynth, RefCounted)

public:
	void setup(int64_t p_cylinders, double p_roughness, bool p_electric, double p_pitch);
	PackedVector2Array render(int64_t frames, double sample_rate, double rpm, double load, double boost);

protected:
	static void _bind_methods();

private:
	int cylinders = 4;
	double roughness = 0.5, pitch = 1.0;
	bool electric = false;
	double phase = 0.0, phase2 = 0.0;
	double cur_rpm = 800.0, cur_load = 0.0;
	double lp1 = 0.0, lp2 = 0.0, noise_lp = 0.0, hp = 0.0, hp_prev = 0.0;
	uint32_t rng = 0x12345u;
	double cyl_gain[12] = { 1.0, 0.93, 1.05, 0.9, 1.02, 0.96, 1.04, 0.92, 1.0, 0.95, 1.03, 0.94 };
};

} // namespace godot
