#include "engine_synth.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;

void EngineSynth::setup(int64_t p_cylinders, double p_roughness, bool p_electric, double p_pitch) {
	cylinders = (int)std::clamp<int64_t>(p_cylinders, 1, 12);
	roughness = p_roughness;
	electric = p_electric;
	pitch = p_pitch;
}

PackedVector2Array EngineSynth::render(int64_t frames, double sample_rate, double rpm, double load, double boost) {
	PackedVector2Array out;
	out.resize(frames);
	Vector2 *w = out.ptrw();
	const double TAU = 6.283185307179586;
	for (int64_t i = 0; i < frames; i++) {
		// Glide towards the target so gear changes do not click.
		cur_rpm += (rpm - cur_rpm) * 0.0015;
		cur_load += (load - cur_load) * 0.002;
		rng = rng * 1664525u + 1013904223u;
		double noise = (double)((rng >> 8) & 0xffff) / 32768.0 - 1.0;
		double s;
		if (electric) {
			double f = cur_rpm / 60.0 * 4.0 * pitch;
			phase += f / sample_rate;
			phase2 += f * 2.71 / sample_rate;
			phase -= std::floor(phase);
			phase2 -= std::floor(phase2);
			double amp = 0.05 + 0.25 * std::fabs(cur_load) * std::min(1.0, cur_rpm / 3000.0);
			s = (std::sin(phase * TAU) * 0.6 + std::sin(phase2 * TAU) * 0.25) * amp;
			noise_lp += (noise - noise_lp) * 0.3;
			s += noise_lp * 0.01 * std::min(1.0, cur_rpm / 6000.0);
		} else {
			// One full engine cycle is two crank turns; each cylinder fires once in it.
			double cycle_hz = cur_rpm / 120.0 * pitch;
			phase += cycle_hz / sample_rate;
			if (phase >= 1.0) {
				phase -= 1.0;
			}
			double cp = phase * cylinders;
			int cyl = (int)cp % cylinders;
			double t = cp - std::floor(cp);
			// A firing pulse: sharp rise, exponential decay, with a ring from the exhaust.
			double sharp = 5.0 + 9.0 * cur_load;
			double pulse = std::exp(-t * sharp) * std::sin(t * TAU * (1.5 + 1.2 * cur_load));
			pulse += 0.35 * std::exp(-t * 3.0) * std::sin(t * TAU * 0.5);
			double gain = 1.0 + (cyl_gain[cyl] - 1.0) * roughness * 2.0;
			s = pulse * gain;
			noise_lp += (noise - noise_lp) * (0.08 + 0.25 * cur_load);
			s += noise_lp * (0.10 + 0.35 * cur_load) * (0.5 + 0.5 * std::exp(-t * 4.0));
			// Open the tone up under load and at high revs.
			double cutoff = std::min(0.9, 0.035 + cur_rpm / 7000.0 * (0.18 + 0.5 * cur_load));
			lp1 += (s - lp1) * cutoff;
			lp2 += (lp1 - lp2) * cutoff;
			s = lp2 * (0.35 + 0.65 * cur_load) * 1.6;
			if (boost > 0.02) {
				phase2 += (2500.0 + 9000.0 * boost) / sample_rate;
				phase2 -= std::floor(phase2);
				s += std::sin(phase2 * TAU) * 0.012 * boost;
			}
		}
		// Remove any DC offset, then soft clip.
		hp = 0.995 * (hp + s - hp_prev);
		hp_prev = s;
		double v = std::tanh(hp * 1.4);
		w[i] = Vector2((float)v, (float)v);
	}
	return out;
}

void EngineSynth::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "cylinders", "roughness", "electric", "pitch"), &EngineSynth::setup);
	ClassDB::bind_method(D_METHOD("render", "frames", "sample_rate", "rpm", "load", "boost"), &EngineSynth::render);
}
