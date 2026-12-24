// Small signal-processing building blocks shared by every generated sound.
// Plain C++ with no Godot types, so the sound thread never touches the engine.
#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace dsp {

constexpr float TAU = 6.28318530718f;

inline float clamp(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
inline float lerp(float a, float b, float t) { return a + (b - a) * t; }
inline float smooth(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0f, 1.0f);
	return t * t * (3.0f - 2.0f * t);
}
inline float db(float v) { return std::pow(10.0f, v / 20.0f); }
// How much of a one-pole smoother's gap closes in one step of dt seconds.
inline float closing(float seconds, float dt) { return 1.0f - std::exp(-dt / std::max(seconds, 1e-6f)); }

// The sine of a number of whole turns, for turns >= 0. Within 0.00001 of the real one, and just as quick
// everywhere: the maths library on Windows is many times slower than the one on a Mac.
inline float sine(float turns) {
	float x = turns - (float)(int32_t)turns; // 0..1
	x = x > 0.75f ? x - 1.0f : (x > 0.25f ? 0.5f - x : x); // folded to a quarter turn either side of zero
	float a = x * TAU, b = a * a;
	return a * (1.0f + b * (-1.66666667e-1f + b * (8.33333333e-3f + b * (-1.98412698e-4f + b * 2.75573192e-6f))));
}

struct Rng {
	uint32_t s = 0x9E3779B9u;
	explicit Rng(uint32_t seed = 1) { s = seed * 2654435761u + 0x9E3779B9u; }
	uint32_t next() {
		s ^= s << 13;
		s ^= s >> 17;
		s ^= s << 5;
		return s;
	}
	float white() { return (float)(int32_t)next() * (1.0f / 2147483648.0f); } // -1..1
	float uni() { return (float)(next() >> 8) * (1.0f / 16777216.0f); } // 0..1
	float range(float a, float b) { return a + (b - a) * uni(); }
};

struct OnePole {
	float y = 0.0f, a = 1.0f;
	void set(float hz, float sr) { a = 1.0f - std::exp(-TAU * std::min(hz, sr * 0.45f) / sr); }
	float lp(float x) {
		y += a * (x - y);
		return y;
	}
	float hp(float x) { return x - lp(x); }
};

// State-variable filter that stays stable while its frequency moves.
struct Svf {
	float ic1 = 0.0f, ic2 = 0.0f, a1 = 0.0f, a2 = 0.0f, a3 = 0.0f, k = 1.0f;
	float low = 0.0f, band = 0.0f, high = 0.0f;
	void set(float hz, float q, float sr) {
		float g = std::tan(3.14159265f * clamp(hz, 5.0f, sr * 0.45f) / sr);
		k = 1.0f / q;
		a1 = 1.0f / (1.0f + g * (g + k));
		a2 = g * a1;
		a3 = g * a2;
	}
	void tick(float x) {
		float v3 = x - ic2;
		float v1 = a1 * ic1 + a2 * v3;
		float v2 = ic2 + a2 * ic1 + a3 * v3;
		ic1 = 2.0f * v1 - ic1;
		ic2 = 2.0f * v2 - ic2;
		low = v2;
		band = v1 * k; // peak gain of one
		high = x - k * v1 - v2;
	}
	float lp(float x) {
		tick(x);
		return low;
	}
	float bp(float x) {
		tick(x);
		return band;
	}
	float hp(float x) {
		tick(x);
		return high;
	}
};

struct Delay {
	std::vector<float> buf;
	uint32_t mask = 0, w = 0;
	void size(int samples) {
		uint32_t n = 16;
		while ((int)n < samples + 4) {
			n <<= 1;
		}
		buf.assign(n, 0.0f);
		mask = n - 1;
	}
	void write(float x) {
		buf[w & mask] = x;
		w++;
	}
	float read(float samples) const { // samples >= 1 behind the last write
		int i = (int)samples;
		float f = samples - (float)i;
		float a = buf[(w - (uint32_t)i) & mask], b = buf[(w - (uint32_t)i - 1) & mask];
		return a + (b - a) * f;
	}
};

// A value that wanders about at random, never jumping. Used wherever a steady level would sound like a machine.
struct Wander {
	float y = 0.0f, z = 0.0f, target = 0.0f, left = 0.0f;
	// speed is how many new directions per second; result stays within about -1..1.
	float step(Rng &rng, float speed, float dt) {
		left -= dt * speed;
		if (left <= 0.0f) {
			left += rng.range(0.5f, 1.5f);
			target = rng.white();
		}
		float c = 1.0f - std::exp(-dt * speed * 3.0f);
		z += (target - z) * c;
		y += (z - y) * c;
		return y;
	}
};

// tanh-like limiter that leaves quiet sounds alone.
inline float soft(float x) {
	x = clamp(x, -3.0f, 3.0f);
	return x * (27.0f + x * x) / (27.0f + 9.0f * x * x);
}

} // namespace dsp
