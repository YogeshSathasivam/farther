#include "sound_forge.h"

#include "engine_model.h"
#include "road_model.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>

#include <vector>

using namespace godot;
using namespace dsp;

namespace {

constexpr float SR = 44100.0f;

// A stereo recording being put together.
struct Take {
	std::vector<float> l, r;
	bool loop = false;
	explicit Take(float seconds) : l((size_t)(seconds * SR), 0.0f), r((size_t)(seconds * SR), 0.0f) {}
	int size() const { return (int)l.size(); }
	void add(int i, float v, float pan = 0.0f) {
		if (loop) {
			i = ((i % size()) + size()) % size(); // sounds that run past the end carry on at the start
		}
		if (i >= 0 && i < size()) {
			l[(size_t)i] += v * (1.0f - pan);
			r[(size_t)i] += v * (1.0f + pan);
		}
	}
	void peak(float level) {
		float top = 1e-6f;
		for (int i = 0; i < size(); i++) {
			top = std::max(top, std::max(std::fabs(l[(size_t)i]), std::fabs(r[(size_t)i])));
		}
		for (int i = 0; i < size(); i++) {
			l[(size_t)i] *= level / top;
			r[(size_t)i] *= level / top;
		}
	}
	// Starts and ends at silence, so nothing clicks.
	void ease(float in, float out) {
		int a = (int)(in * SR), b = (int)(out * SR);
		for (int i = 0; i < a && i < size(); i++) {
			float g = 0.5f - 0.5f * std::cos(3.14159f * i / a);
			l[(size_t)i] *= g;
			r[(size_t)i] *= g;
		}
		for (int i = 0; i < b && i < size(); i++) {
			float g = 0.5f - 0.5f * std::cos(3.14159f * i / b);
			l[(size_t)(size() - 1 - i)] *= g;
			r[(size_t)(size() - 1 - i)] *= g;
		}
	}
	void soften(float hz) {
		OnePole a, b;
		a.set(hz, SR);
		b.set(hz, SR);
		for (int i = 0; i < size(); i++) {
			l[(size_t)i] = a.lp(l[(size_t)i]);
			r[(size_t)i] = b.lp(r[(size_t)i]);
		}
	}
	// A plain room: eight echo paths feeding each other, losing treble on every pass.
	void room(float seconds, float wet, float tone, float scale = 1.0f) {
		static const float len[8] = { 0.0297f, 0.0371f, 0.0411f, 0.0437f, 0.0533f, 0.0617f, 0.0683f, 0.0797f };
		Delay d[8];
		OnePole damp[8];
		float g[8];
		for (int k = 0; k < 8; k++) {
			d[k].size((int)(len[k] * scale * SR) + 8);
			damp[k].set(tone, SR);
			g[k] = std::pow(0.001f, len[k] * scale / seconds);
		}
		std::vector<float> dl = l, dr = r;
		int passes = loop ? 2 : 1; // a loop is run once to fill the room, then again for real
		for (int p = 0; p < passes; p++) {
			for (int i = 0; i < size(); i++) {
				float o[8], sum = 0.0f;
				for (int k = 0; k < 8; k++) {
					o[k] = damp[k].lp(d[k].read(len[k] * scale * SR)) * g[k];
					sum += o[k];
				}
				for (int k = 0; k < 8; k++) {
					d[k].write(o[k] - sum * 0.25f + ((k & 1) ? dr[(size_t)i] : dl[(size_t)i]));
				}
				if (p == passes - 1) {
					l[(size_t)i] = dl[(size_t)i] + (o[0] - o[2] + o[4] - o[6]) * wet;
					r[(size_t)i] = dr[(size_t)i] + (o[1] - o[3] + o[5] - o[7]) * wet;
				}
			}
		}
	}
};

// Blends the extra end of a free-running recording into its start so it repeats without a seam.
Take seamless(const Take &t, float fade_seconds) {
	int fade = (int)(fade_seconds * SR);
	Take out((t.size() - fade) / SR);
	out.loop = true;
	int n = out.size();
	for (int i = 0; i < n; i++) {
		out.l[(size_t)i] = t.l[(size_t)i];
		out.r[(size_t)i] = t.r[(size_t)i];
	}
	for (int i = 0; i < fade && n + i < t.size(); i++) {
		float u = (float)i / fade, a = std::sqrt(u), b = std::sqrt(1.0f - u);
		out.l[(size_t)i] = t.l[(size_t)i] * a + t.l[(size_t)(n + i)] * b;
		out.r[(size_t)i] = t.r[(size_t)i] * a + t.r[(size_t)(n + i)] * b;
	}
	return out;
}

// A struck object: a handful of notes that die away, high ones first.
void strike(Take &t, float at, const float *hz, int count, float decay, float level, float pan, Rng &rng, float knock = 0.0f) {
	int start = (int)(at * SR);
	for (int k = 0; k < count; k++) {
		float f = hz[k] * rng.range(0.97f, 1.03f), d = decay / (1.0f + 0.35f * k), a = level * rng.range(0.6f, 1.0f) / (1.0f + 0.5f * k);
		int n = (int)(d * 7.0f * SR);
		float ph = rng.uni() * 0.1f;
		for (int i = 0; i < n; i++) {
			float s = i / SR;
			t.add(start + i, std::sin(TAU * (f * s + ph)) * std::exp(-s / d) * a * std::min(1.0f, s / 0.0008f), pan);
		}
	}
	if (knock > 0.0f) {
		Svf f;
		f.set(hz[0] * 3.0f, 0.7f, SR);
		int n = (int)(0.05f * SR);
		for (int i = 0; i < n; i++) {
			t.add(start + i, f.bp(rng.white()) * std::exp(-i / SR / 0.009f) * knock, pan);
		}
	}
}

// Noise through a filter that slides from one pitch to another.
template <class E>
void breath(Take &t, float at, float seconds, float hz0, float hz1, float q, float level, Rng &rng, E &&shape, float width = 0.4f) {
	Svf a, b;
	int n = (int)(seconds * SR), start = (int)(at * SR);
	for (int i = 0; i < n; i++) {
		float u = (float)i / n;
		if ((i & 31) == 0) {
			float hz = hz0 * std::pow(hz1 / hz0, u);
			a.set(hz, q, SR);
			b.set(hz * 1.07f, q, SR);
		}
		float g = shape(u) * level, m = rng.white();
		float x = a.bp(m + rng.white() * width) * g, y = b.bp(m + rng.white() * width) * g;
		t.add(start + i, x, -1.0f);
		t.add(start + i, y, 1.0f);
	}
}

// A soft musical note.
void note(Take &t, float at, float hz, float attack, float decay, float level, float pan, float edge = 0.15f) {
	int n = (int)((attack + decay * 7.0f) * SR), start = (int)(at * SR);
	for (int i = 0; i < n; i++) {
		float s = i / SR;
		float env = (s < attack ? 0.5f - 0.5f * std::cos(3.14159f * s / attack) : std::exp(-(s - attack) / decay));
		float v = std::sin(TAU * hz * s) + edge * std::sin(TAU * hz * 2.0f * s) * std::exp(-s / (decay * 0.6f)) + edge * 0.35f * std::sin(TAU * hz * 3.0f * s) * std::exp(-s / (decay * 0.35f));
		t.add(start + i, v * env * level, pan);
	}
}

// --- Knocks --------------------------------------------------------------

Take thud() {
	Take t(0.6f);
	Rng rng(3);
	const float panel[4] = { 86.0f, 143.0f, 231.0f, 377.0f };
	strike(t, 0.0f, panel, 4, 0.060f, 0.8f, 0.0f, rng, 0.35f);
	t.soften(1500.0f);
	t.room(0.25f, 0.10f, 1800.0f, 0.5f);
	t.ease(0.0004f, 0.1f);
	t.peak(0.7f);
	return t;
}

Take crunch() {
	Take t(1.3f);
	Rng rng(5);
	const float body[4] = { 62.0f, 104.0f, 171.0f, 290.0f };
	strike(t, 0.0f, body, 4, 0.095f, 1.0f, 0.0f, rng, 0.5f);
	// Metal folding: a cluster of dull blows, close together at first.
	float at = 0.008f;
	for (int k = 0; k < 13; k++) {
		const float sheet[4] = { rng.range(190.0f, 420.0f), rng.range(450.0f, 800.0f), rng.range(800.0f, 1300.0f), rng.range(1300.0f, 1900.0f) };
		strike(t, at, sheet, 4, rng.range(0.012f, 0.040f), 0.42f * std::exp(-at * 4.5f), rng.white() * 0.5f, rng, 0.45f * std::exp(-at * 5.0f));
		at += rng.range(0.006f, 0.05f) * (1.0f + at * 3.0f);
	}
	breath(t, 0.0f, 0.5f, 900.0f, 300.0f, 0.6f, 0.55f, rng, [](float u) { return std::exp(-u * 7.0f) * std::min(1.0f, u * 200.0f); });
	// A few bits landing.
	for (int k = 0; k < 9; k++) {
		const float bit[2] = { rng.range(1500.0f, 2600.0f), rng.range(2700.0f, 4200.0f) };
		strike(t, rng.range(0.18f, 0.85f), bit, 2, 0.006f, 0.05f, rng.white() * 0.8f, rng);
	}
	t.soften(5200.0f);
	t.room(0.6f, 0.16f, 2200.0f, 0.8f);
	t.ease(0.0004f, 0.25f);
	t.peak(0.9f);
	return t;
}

Take shift() {
	// The gearbox taking up the slack, felt through the floor, with a small click from the lever.
	Take t(0.32f);
	Rng rng(9);
	const float box[3] = { 92.0f, 164.0f, 310.0f };
	strike(t, 0.012f, box, 3, 0.026f, 0.6f, 0.05f, rng, 0.16f);
	const float lever[3] = { 540.0f, 1120.0f, 1900.0f };
	strike(t, 0.0f, lever, 3, 0.005f, 0.20f, 0.12f, rng, 0.10f);
	strike(t, 0.046f, lever, 3, 0.004f, 0.10f, 0.12f, rng, 0.05f);
	t.soften(2600.0f);
	t.ease(0.0004f, 0.08f);
	t.peak(0.6f);
	return t;
}

Take grind() {
	Take t(0.55f);
	Rng rng(15);
	Svf a, b, c;
	a.set(420.0f, 2.5f, SR);
	b.set(930.0f, 3.0f, SR);
	c.set(1650.0f, 3.0f, SR);
	Wander w;
	float ph = 0.0f;
	for (int i = 0; i < t.size(); i++) {
		float u = (float)i / t.size();
		ph += (96.0f + 26.0f * w.step(rng, 18.0f, 1.0f / SR)) / SR;
		float tooth = std::pow(0.5f + 0.5f * std::sin(TAU * ph), 5.0f);
		float n = rng.white() * tooth;
		float s = a.bp(n) + b.bp(n) * 0.7f + c.bp(n) * 0.35f;
		t.add(i, s * std::min(1.0f, u * 25.0f) * std::pow(1.0f - u, 0.7f));
	}
	t.soften(2600.0f);
	t.ease(0.004f, 0.12f);
	t.peak(0.6f);
	return t;
}

Take handbrake(bool on) {
	Take t(on ? 0.62f : 0.36f);
	Rng rng(on ? 21 : 22);
	if (on) {
		for (int k = 0; k < 6; k++) { // the ratchet
			const float pawl[3] = { 760.0f + 25.0f * k, 1480.0f, 2350.0f };
			strike(t, 0.02f + 0.052f * k + 0.004f * k * k * 0.2f, pawl, 3, 0.0045f, 0.30f + 0.04f * k, 0.1f, rng, 0.12f);
		}
		const float stop[3] = { 120.0f, 205.0f, 420.0f };
		strike(t, 0.37f, stop, 3, 0.022f, 0.45f, 0.05f, rng, 0.1f);
	} else {
		const float button[2] = { 900.0f, 1700.0f };
		strike(t, 0.0f, button, 2, 0.004f, 0.3f, 0.1f, rng, 0.1f);
		const float drop[3] = { 110.0f, 190.0f, 380.0f };
		strike(t, 0.10f, drop, 3, 0.028f, 0.6f, 0.05f, rng, 0.15f);
	}
	t.soften(3200.0f);
	t.ease(0.0004f, 0.08f);
	t.peak(0.5f);
	return t;
}

// --- Air brakes and doors, and the warning while going backwards ----------

// Pressed air let out through a small valve: it starts at once, and dies away as the pressure falls.
void let_out(Take &t, float at, float seconds, float level, float pitch, Rng &rng) {
	auto fall = [](float u) { return std::min(1.0f, u * 70.0f) * std::pow(1.0f - u, 1.6f) * std::exp(-u * 1.8f); };
	breath(t, at, seconds, 5200.0f * pitch, 3100.0f * pitch, 0.9f, 0.55f * level, rng, fall, 0.5f);
	breath(t, at, seconds, 2300.0f * pitch, 1500.0f * pitch, 0.8f, 0.42f * level, rng, fall, 0.3f);
	breath(t, at, seconds * 0.5f, 700.0f * pitch, 380.0f * pitch, 0.8f, 0.30f * level, rng, fall);
}

Take air_out(bool parked) {
	Take t(parked ? 1.7f : 0.75f);
	Rng rng(parked ? 24 : 23);
	const float valve[3] = { 210.0f, 540.0f, 1240.0f };
	strike(t, 0.0f, valve, 3, 0.008f, parked ? 0.45f : 0.22f, 0.1f, rng, 0.12f);
	let_out(t, 0.004f, parked ? 1.5f : 0.6f, 1.0f, parked ? 0.85f : 1.0f, rng);
	t.soften(9000.0f);
	t.ease(0.0006f, 0.12f);
	t.peak(parked ? 0.6f : 0.42f);
	return t;
}

Take door_air() {
	// The valve, the door sliding along on its arms, and the rubber meeting the frame.
	Take t(1.9f);
	Rng rng(25);
	const float valve[3] = { 240.0f, 610.0f, 1400.0f };
	strike(t, 0.0f, valve, 3, 0.007f, 0.32f, 0.0f, rng, 0.1f);
	let_out(t, 0.005f, 0.55f, 0.9f, 1.05f, rng);
	breath(t, 0.12f, 1.25f, 420.0f, 560.0f, 0.8f, 0.10f, rng, [](float u) { return std::pow(std::sin(3.14159f * u), 0.6f); });
	const float frame[3] = { 74.0f, 142.0f, 330.0f };
	strike(t, 1.36f, frame, 3, 0.035f, 0.55f, 0.0f, rng, 0.14f);
	let_out(t, 1.42f, 0.4f, 0.4f, 1.15f, rng);
	t.soften(8000.0f);
	t.ease(0.0006f, 0.1f);
	t.peak(0.5f);
	return t;
}

Take car_door(bool shut) {
	// The latch, then the panel and its seal.
	Take t(0.42f);
	Rng rng(shut ? 26 : 27);
	const float latch[3] = { 620.0f, 1350.0f, 2300.0f };
	strike(t, 0.0f, latch, 3, 0.005f, shut ? 0.18f : 0.4f, 0.05f, rng, 0.1f);
	const float panel[3] = { 82.0f, 151.0f, 296.0f };
	strike(t, shut ? 0.008f : 0.03f, panel, 3, shut ? 0.040f : 0.016f, shut ? 0.8f : 0.16f, 0.0f, rng, 0.2f);
	t.soften(3000.0f);
	t.ease(0.0004f, 0.08f);
	t.peak(shut ? 0.6f : 0.3f);
	return t;
}

Take beeper() {
	// Half a second on, half a second off, at 1000 Hz. Whoever plays it sets the pitch.
	Take t(1.0f);
	t.loop = true;
	int on = (int)(0.5f * SR);
	for (int i = 0; i < on; i++) {
		float s = i / SR;
		float g = std::min(1.0f, std::min(s / 0.004f, (0.5f - s) / 0.006f));
		float v = std::sin(TAU * 1000.0f * s) + 0.30f * std::sin(TAU * 2000.0f * s + 0.8f) + 0.22f * std::sin(TAU * 3000.0f * s + 1.9f);
		t.add(i, v * std::max(g, 0.0f));
	}
	t.peak(0.4f);
	return t;
}

Take relay(bool high) {
	Take t(0.09f);
	Rng rng(high ? 31 : 32);
	float k = high ? 1.0f : 0.80f;
	const float modes[4] = { 410.0f * k, 1180.0f * k, 1980.0f * k, 3150.0f * k };
	strike(t, 0.0f, modes, 4, 0.0075f, 0.5f, -0.05f, rng, 0.18f);
	strike(t, 0.0065f, modes, 4, 0.004f, 0.15f, -0.05f, rng, 0.06f); // the contact bounces once
	t.soften(3800.0f);
	t.ease(0.0004f, 0.03f);
	t.peak(high ? 0.42f : 0.38f);
	return t;
}

// One wipe across the glass: rubber dragging, with a soft slap as the blade turns over.
void wipe(Take &t, float at, float seconds, bool back, Rng &rng) {
	breath(t, at, seconds, back ? 780.0f : 560.0f, back ? 540.0f : 820.0f, 0.8f, 0.50f, rng, [](float u) { return std::pow(std::sin(3.14159f * u), 0.7f) * (0.8f + 0.2f * std::sin(u * 40.0f)); });
	breath(t, at, seconds, 1900.0f, 2300.0f, 0.6f, 0.07f, rng, [](float u) { return std::sin(3.14159f * u); });
	int n = (int)(seconds * SR), start = (int)(at * SR);
	for (int i = 0; i < n; i++) { // the motor
		float s = i / SR, u = (float)i / n;
		t.add(start + i, (std::sin(TAU * 118.0f * s) * 0.022f + std::sin(TAU * 236.0f * s) * 0.012f) * std::sin(3.14159f * u));
	}
	const float slap[3] = { 128.0f, 236.0f, 470.0f };
	strike(t, at + seconds * 0.96f, slap, 3, 0.018f, 0.16f, back ? -0.3f : 0.3f, rng, 0.05f);
}

Take wiper_once() {
	Take t(0.72f);
	Rng rng(41);
	wipe(t, 0.0f, 0.6f, false, rng);
	t.ease(0.004f, 0.05f);
	t.peak(0.35f);
	return t;
}

Take wiper_loop() {
	Take t(1.5f);
	t.loop = true;
	Rng rng(42);
	wipe(t, 0.02f, 0.62f, false, rng);
	wipe(t, 0.74f, 0.62f, true, rng);
	t.peak(0.35f);
	return t;
}

// --- Horn ----------------------------------------------------------------

// Two disc horns a third apart. Whole numbers of cycles in a second, so it loops cleanly.
Take horn(const int *hz, int count, float centre, float top) {
	Take t(1.0f);
	t.loop = true;
	for (int v = 0; v < count; v++) {
		for (int k = 1; k * hz[v] < 7000; k++) {
			float f = (float)(k * hz[v]);
			float a = 1.0f / (1.0f + std::pow(f / centre, 1.7f)) * (1.0f + 0.7f * std::exp(-std::pow((f - top) / (top * 0.35f), 2.0f)));
			float ph = k * k * 0.37f + v; // spread the harmonics out so the wave has no needle-sharp peaks
			float pan = (v % 2 == 0 ? -0.22f : 0.22f) + 0.1f * std::sin(k * 2.1f + v);
			for (int i = 0; i < t.size(); i++) {
				t.add(i, std::sin(TAU * std::fmod(f * i / SR, 1.0f) + ph) * a, pan);
			}
		}
	}
	t.peak(0.55f);
	return t;
}

// --- Work: doors, tills and couplings -------------------------------------

Take request() {
	// Somebody wants something: three soft notes going up.
	Take t(1.6f);
	const float hz[] = { 523.3f, 659.3f, 880.0f };
	for (int k = 0; k < 3; k++) {
		note(t, 0.11f * k, hz[k], 0.005f, 0.13f + 0.05f * k, 0.42f, -0.2f + 0.2f * k, 0.2f);
	}
	t.room(0.9f, 0.18f, 3400.0f);
	t.ease(0.0f, 0.3f);
	t.peak(0.5f);
	return t;
}

Take cash() {
	// A drawer, and a few coins.
	Take t(1.5f);
	Rng rng(61);
	const float coin[] = { 3150.0f, 4720.0f, 6880.0f };
	const float drawer[] = { 210.0f, 430.0f };
	strike(t, 0.0f, drawer, 2, 0.03f, 0.35f, 0.0f, rng, 0.3f);
	for (int k = 0; k < 6; k++) {
		strike(t, 0.06f + 0.052f * k + rng.uni() * 0.02f, coin, 3, rng.range(0.035f, 0.09f), 0.16f, rng.white() * 0.4f, rng, 0.05f);
	}
	note(t, 0.10f, 1318.5f, 0.003f, 0.24f, 0.22f, 0.1f, 0.1f);
	note(t, 0.19f, 1760.0f, 0.003f, 0.30f, 0.20f, -0.1f, 0.1f);
	t.room(0.7f, 0.14f, 4200.0f);
	t.ease(0.0f, 0.3f);
	t.peak(0.5f);
	return t;
}

Take meter() {
	Take t(0.08f);
	Rng rng(62);
	const float hz[] = { 1900.0f, 3300.0f };
	strike(t, 0.0f, hz, 2, 0.004f, 0.4f, 0.0f, rng, 0.3f);
	t.ease(0.0005f, 0.02f);
	t.peak(0.2f);
	return t;
}

Take load_open() {
	Take t(0.5f);
	Rng rng(63);
	const float latch[] = { 640.0f, 1210.0f, 2300.0f };
	strike(t, 0.0f, latch, 3, 0.011f, 0.5f, 0.1f, rng, 0.5f);
	strike(t, 0.045f, latch, 3, 0.008f, 0.3f, 0.1f, rng, 0.3f);
	breath(t, 0.05f, 0.35f, 500.0f, 900.0f, 0.6f, 0.12f, rng, [](float u) { return std::sin(3.14159f * u); });
	t.ease(0.0005f, 0.1f);
	t.peak(0.45f);
	return t;
}

Take load_shut() {
	// The dull weight of the door, then the latch.
	Take t(0.7f);
	Rng rng(64);
	const float body[] = { 74.0f, 131.0f, 205.0f };
	const float latch[] = { 520.0f, 1050.0f, 1900.0f };
	breath(t, 0.0f, 0.09f, 700.0f, 300.0f, 0.6f, 0.15f, rng, [](float u) { return u; });
	strike(t, 0.09f, body, 3, 0.055f, 0.8f, 0.05f, rng, 0.7f);
	strike(t, 0.098f, latch, 3, 0.012f, 0.22f, 0.1f, rng, 0.3f);
	t.room(0.35f, 0.10f, 1800.0f, 0.6f);
	t.ease(0.0005f, 0.15f);
	t.peak(0.7f);
	return t;
}

Take bell() {
	// Somebody would like to get off.
	Take t(1.6f);
	note(t, 0.0f, 1174.7f, 0.002f, 0.30f, 0.5f, 0.1f, 0.35f);
	note(t, 0.0f, 2960.0f, 0.001f, 0.09f, 0.16f, 0.1f, 0.0f);
	t.room(0.6f, 0.14f, 3600.0f);
	t.ease(0.0f, 0.3f);
	t.peak(0.45f);
	return t;
}

Take ticket() {
	// A small printer.
	Take t(0.6f);
	Rng rng(66);
	const float pin[] = { 1450.0f, 2600.0f };
	for (int k = 0; k < 9; k++) {
		strike(t, 0.034f * k, pin, 2, 0.006f, 0.25f, 0.15f, rng, 0.25f);
	}
	breath(t, 0.34f, 0.12f, 2600.0f, 4200.0f, 0.6f, 0.3f, rng, [](float u) { return std::sin(3.14159f * u); });
	t.ease(0.0005f, 0.05f);
	t.peak(0.32f);
	return t;
}

Take air() {
	// Brakes that work with air, let go.
	Take t(0.9f);
	Rng rng(67);
	breath(t, 0.0f, 0.8f, 6200.0f, 2200.0f, 0.4f, 0.6f, rng, [](float u) { return std::min(1.0f, u * 90.0f) * std::exp(-u * 5.5f); }, 0.7f);
	t.ease(0.0f, 0.2f);
	t.peak(0.5f);
	return t;
}

Take hitch() {
	// The jaw of the coupling, and the plate taking the weight.
	Take t(1.3f);
	Rng rng(68);
	const float plate[] = { 58.0f, 143.0f, 262.0f, 487.0f };
	const float jaw[] = { 390.0f, 910.0f, 1730.0f, 2650.0f };
	breath(t, 0.0f, 0.22f, 300.0f, 800.0f, 0.9f, 0.25f, rng, [](float u) { return u * u; });
	strike(t, 0.20f, plate, 4, 0.09f, 0.9f, 0.0f, rng, 0.8f);
	strike(t, 0.27f, jaw, 4, 0.05f, 0.35f, -0.1f, rng, 0.4f);
	strike(t, 0.42f, jaw, 4, 0.03f, 0.18f, 0.12f, rng, 0.2f);
	t.room(0.8f, 0.14f, 2000.0f);
	t.ease(0.0f, 0.25f);
	t.peak(0.8f);
	return t;
}

Take pump() {
	// The motor of a pump and what runs through the hose.
	Take t(2.4f);
	Rng rng(69);
	for (int i = 0; i < t.size(); i++) {
		float s = i / SR;
		t.add(i, (std::sin(TAU * 50.0f * s) * 0.20f + std::sin(TAU * 100.0f * s) * 0.16f + std::sin(TAU * 150.0f * s) * 0.05f) * (1.0f + 0.12f * std::sin(TAU * 2.5f * s)), 0.0f);
	}
	breath(t, 0.0f, 2.4f, 620.0f, 620.0f, 0.7f, 0.16f, rng, [](float) { return 1.0f; });
	Take out = seamless(t, 0.4f);
	out.peak(0.35f);
	return out;
}

// --- Messages and menus --------------------------------------------------

Take chime() {
	Take t(1.7f);
	note(t, 0.0f, 659.3f, 0.006f, 0.20f, 0.5f, -0.15f, 0.12f);
	note(t, 0.13f, 987.8f, 0.006f, 0.26f, 0.42f, 0.15f, 0.10f);
	t.room(1.1f, 0.20f, 3200.0f);
	t.ease(0.0f, 0.3f);
	t.peak(0.5f);
	return t;
}

Take ui_move() {
	Take t(0.09f);
	Rng rng(51);
	note(t, 0.0f, 620.0f, 0.0015f, 0.010f, 0.5f, 0.0f, 0.25f);
	breath(t, 0.0f, 0.02f, 1800.0f, 900.0f, 0.8f, 0.25f, rng, [](float u) { return (1.0f - u) * std::min(1.0f, u * 12.0f); });
	t.soften(4200.0f);
	t.ease(0.0005f, 0.02f);
	t.peak(0.22f);
	return t;
}

Take ui_select() {
	Take t(0.7f);
	Rng rng(52);
	note(t, 0.0f, 130.8f, 0.003f, 0.035f, 0.55f, 0.0f, 0.3f);
	note(t, 0.0f, 523.3f, 0.003f, 0.055f, 0.34f, -0.12f, 0.2f);
	note(t, 0.045f, 784.0f, 0.003f, 0.080f, 0.30f, 0.12f, 0.15f);
	breath(t, 0.0f, 0.05f, 1500.0f, 700.0f, 0.7f, 0.22f, rng, [](float u) { return (1.0f - u) * std::min(1.0f, u * 20.0f); });
	t.room(0.5f, 0.14f, 3000.0f, 0.7f);
	t.ease(0.0005f, 0.2f);
	t.peak(0.36f);
	return t;
}

Take ui_back() {
	Take t(0.55f);
	Rng rng(53);
	note(t, 0.0f, 587.3f, 0.003f, 0.040f, 0.32f, 0.1f, 0.18f);
	note(t, 0.05f, 392.0f, 0.004f, 0.065f, 0.36f, -0.1f, 0.18f);
	breath(t, 0.0f, 0.05f, 900.0f, 450.0f, 0.7f, 0.2f, rng, [](float u) { return (1.0f - u) * std::min(1.0f, u * 20.0f); });
	t.room(0.45f, 0.12f, 2600.0f, 0.7f);
	t.ease(0.0005f, 0.2f);
	t.peak(0.30f);
	return t;
}

Take ui_start() {
	// Off you go: a rush of air, a deep hit and an open chord hanging behind it.
	Take t(2.6f);
	Rng rng(54);
	breath(t, 0.0f, 0.42f, 260.0f, 1500.0f, 0.8f, 0.50f, rng, [](float u) { return u * u * (u > 0.93f ? (1.0f - u) / 0.07f : 1.0f); }, 1.0f);
	int start = (int)(0.38f * SR);
	for (int i = 0; i < (int)(0.9f * SR); i++) {
		float s = i / SR;
		float ph = 46.0f * s + 1.7f * (1.0f - std::exp(-s / 0.035f));
		t.add(start + i, std::sin(TAU * ph) * std::exp(-s / 0.17f) * std::min(1.0f, s / 0.003f) * 0.95f);
	}
	const float chord[5] = { 146.8f, 220.0f, 293.7f, 370.0f, 554.4f };
	for (int k = 0; k < 5; k++) {
		note(t, 0.38f + 0.012f * k, chord[k], 0.012f, 0.42f, 0.24f / (1.0f + 0.28f * k), (k % 2 == 0 ? -0.35f : 0.35f) * (k * 0.25f), 0.25f);
	}
	t.room(1.7f, 0.26f, 2600.0f);
	t.ease(0.002f, 0.6f);
	t.peak(0.62f);
	return t;
}

// --- Out in the open -----------------------------------------------------

Take thunder() {
	Take t(8.0f);
	Rng rng(61);
	float at = 0.0f;
	// The bolt is kilometres long, so its sound arrives in waves.
	for (int k = 0; k < 16; k++) {
		float level = (k == 0 ? 1.0f : rng.range(0.25f, 0.85f)) * std::exp(-at * 0.45f);
		float bright = 420.0f * std::exp(-at * 0.55f) + 70.0f;
		float length = rng.range(0.7f, 1.9f);
		breath(t, at, length, bright, bright * 0.5f, 0.5f, level, rng, [](float u) { return std::min(1.0f, u * 16.0f) * std::exp(-u * 4.0f); }, 0.9f);
		at += rng.range(0.08f, 0.62f);
	}
	breath(t, 0.0f, 0.5f, 1300.0f, 300.0f, 0.5f, 0.30f, rng, [](float u) { return std::min(1.0f, u * 60.0f) * std::exp(-u * 7.0f); }, 0.9f);
	t.room(3.2f, 0.22f, 700.0f, 1.6f);
	t.ease(0.004f, 1.8f);
	t.peak(0.85f);
	return t;
}

// One chirp sliding between two pitches.
void chirp(Take &t, float at, float seconds, float hz0, float hz1, float level, float pan, float bow = 0.0f) {
	int n = (int)(seconds * SR), start = (int)(at * SR);
	float ph = 0.0f;
	for (int i = 0; i < n; i++) {
		float u = (float)i / n;
		ph += (lerp(hz0, hz1, u) + bow * std::sin(3.14159f * u)) / SR;
		float env = std::pow(std::sin(3.14159f * u), 1.4f);
		t.add(start + i, (std::sin(TAU * ph) + 0.08f * std::sin(TAU * 2.0f * ph)) * env * level, pan);
	}
}

Take birds() {
	Take t(26.0f);
	t.loop = true;
	Rng rng(71);
	// A blackbird near by: slow, low, fluting phrases with long rests.
	for (float at = 0.6f; at < 24.0f; at += rng.range(4.2f, 7.5f)) {
		float x = at, base = rng.range(1750.0f, 2150.0f);
		int notes = 4 + (int)(rng.uni() * 4.0f);
		for (int k = 0; k < notes; k++) {
			float d = rng.range(0.09f, 0.24f), f = base * rng.range(0.85f, 1.3f);
			chirp(t, x, d, f, f * rng.range(0.85f, 1.15f), rng.range(0.35f, 0.6f), -0.45f, rng.range(-160.0f, 220.0f));
			x += d + rng.range(0.03f, 0.11f);
		}
	}
	// Small birds farther off.
	for (float at = 2.0f; at < 25.0f; at += rng.range(3.5f, 8.0f)) {
		float hi = rng.range(3300.0f, 3900.0f), x = at, pan = rng.range(0.2f, 0.8f);
		int pairs = 3 + (int)(rng.uni() * 3.0f);
		for (int k = 0; k < pairs; k++) {
			chirp(t, x, 0.10f, hi, hi * 0.985f, 0.13f, pan);
			chirp(t, x + 0.14f, 0.12f, hi * 0.80f, hi * 0.79f, 0.12f, pan);
			x += 0.30f;
		}
	}
	for (float at = 1.2f; at < 25.5f; at += rng.range(1.1f, 3.6f)) {
		int bursts = 1 + (int)(rng.uni() * 3.0f);
		float pan = rng.white() * 0.8f, f = rng.range(2700.0f, 3600.0f);
		for (int k = 0; k < bursts; k++) {
			chirp(t, at + 0.11f * k, 0.05f, f * 1.12f, f * 0.9f, 0.10f, pan);
		}
	}
	// A wood pigeon somewhere behind.
	for (float at = 7.0f; at < 24.0f; at += 11.5f) {
		const float coo[5] = { 0.22f, 0.42f, 0.36f, 0.18f, 0.24f };
		float x = at;
		for (int k = 0; k < 5; k++) {
			chirp(t, x, coo[k], 455.0f, 440.0f, 0.22f, 0.5f, 26.0f);
			x += coo[k] + 0.07f;
		}
	}
	t.soften(4200.0f);
	t.room(1.6f, 0.30f, 2600.0f, 1.5f);
	t.peak(0.5f);
	return t;
}

Take crickets() {
	Take t(8.0f);
	t.loop = true;
	Rng rng(81);
	for (int v = 0; v < 6; v++) {
		float f = rng.range(3500.0f, 4300.0f), pan = rng.white() * 0.9f, loud = rng.range(0.15f, 0.7f);
		float every = 8.0f / (float)(9 + (int)(rng.uni() * 7.0f)), offset = rng.uni() * every;
		for (float at = offset; at < 8.0f - 0.01f + offset * 0.0f; at += every) {
			for (int k = 0; k < 4; k++) {
				chirp(t, at + 0.031f * k, 0.022f, f, f * 0.99f, loud * (0.7f + 0.1f * k), pan);
			}
		}
	}
	t.soften(3600.0f);
	t.room(0.9f, 0.25f, 3000.0f, 1.5f);
	t.peak(0.4f);
	return t;
}

// --- Other traffic -------------------------------------------------------

// An engine held at one speed for a whole number of turns.
Take traffic_engine(const EngineSound &sound, float rpm, float throttle) {
	SynthShared shared;
	shared.set(EngineModel::RPM, rpm);
	shared.set(EngineModel::THROTTLE, throttle);
	shared.set(EngineModel::RUNNING, 1.0f);
	shared.set(EngineModel::GAIN, 1.0f);
	EngineModel model(sound, &shared, SR, 23);
	float turn = 120.0f / rpm;
	float seconds = turn * std::round(3.0f / turn);
	Take t(seconds + 0.25f);
	std::vector<float> buffer((size_t)t.size() * 2);
	std::vector<float> warm((size_t)(SR * 0.7f) * 2);
	model.render(warm.data(), (int)(SR * 0.7f));
	model.render(buffer.data(), t.size());
	for (int i = 0; i < t.size(); i++) {
		t.l[(size_t)i] = t.r[(size_t)i] = (buffer[(size_t)i * 2] + buffer[(size_t)i * 2 + 1]) * 0.5f;
	}
	Take out = seamless(t, 0.25f);
	out.peak(0.6f);
	return out;
}

Take traffic_petrol() {
	EngineSound s;
	s.muffle = 0.75f;
	s.roughness = 0.4f;
	return traffic_engine(s, 2000.0f, 0.4f);
}

Take traffic_diesel() {
	EngineSound s;
	s.layout = "i6";
	s.diesel = true;
	s.clatter = 0.55f;
	s.mech = 0.6f;
	s.pipe = 3.6f;
	s.bright = 0.25f;
	s.muffle = 0.7f;
	s.redline = 3200.0f;
	s.idle = 650.0f;
	s.body[0] = 80.0f;
	s.body[1] = 190.0f;
	s.body[2] = 430.0f;
	return traffic_engine(s, 1500.0f, 0.6f);
}

// Somebody else's tyres going by, at a middling speed.
Take traffic_tyres() {
	SynthShared shared;
	shared.set(TyreModel::SPEED, 22.0f);
	shared.set(TyreModel::TARMAC, 1.0f);
	shared.set(TyreModel::GAIN, 1.0f);
	TyreModel model(&shared, SR, 0.25f, 1.1f, 29);
	Take t(4.4f);
	std::vector<float> buffer((size_t)t.size() * 2);
	std::vector<float> warm((size_t)SR * 2);
	model.render(warm.data(), (int)SR);
	model.render(buffer.data(), t.size());
	Svf top;
	top.set(950.0f, 0.5f, SR);
	for (int i = 0; i < t.size(); i++) {
		float s = buffer[(size_t)i * 2];
		t.l[(size_t)i] = t.r[(size_t)i] = s * 0.5f + top.bp(s) * 1.6f;
	}
	Take out = seamless(t, 0.4f);
	out.peak(0.6f);
	return out;
}

// --- Trains --------------------------------------------------------------

// Steel wheels on steel rails: a deep roar and a hiss, swelling as one bogie after another goes by.
Take rail_roll() {
	Take t(4.6f);
	Rng rng(141);
	Svf low, body, hiss;
	low.set(95.0f, 0.7f, SR);
	body.set(430.0f, 0.8f, SR);
	hiss.set(2300.0f, 0.6f, SR);
	Wander drift;
	for (int i = -(int)SR; i < t.size(); i++) {
		const float s = i / SR, w = rng.white();
		const float slow = drift.step(rng, 1.4f, 1.0f / SR);
		// Two bogies close together, a gap, and the next car.
		const float beat = s * 1.25f - std::floor(s * 1.25f);
		const float pass = std::exp(-std::pow((beat - 0.24f) / 0.07f, 2.0f)) + std::exp(-std::pow((beat - 0.46f) / 0.07f, 2.0f));
		const float v = low.bp(w) * 2.4f + body.bp(w) * (0.75f + 0.55f * pass) + hiss.bp(w) * (0.20f + 0.16f * pass);
		if (i >= 0) {
			t.l[(size_t)i] = t.r[(size_t)i] = v * (1.0f + 0.12f * slow);
		}
	}
	Take out = seamless(t, 0.6f); // four seconds: five cars exactly
	out.peak(0.6f);
	return out;
}

// The motors of an electric train: a few pure tones that belong together. Played faster and slower with the speed.
Take rail_motor() {
	Take t(1.0f);
	t.loop = true;
	const float hz[6] = { 180.0f, 360.0f, 540.0f, 1080.0f, 1260.0f, 2160.0f }, level[6] = { 0.5f, 0.42f, 0.22f, 0.12f, 0.09f, 0.03f };
	for (int i = 0; i < t.size(); i++) {
		const float s = i / SR;
		float v = 0.0f;
		for (int k = 0; k < 6; k++) {
			v += sine(hz[k] * s + 0.03f * sine(4.0f * s + k * 0.2f) + k * 0.17f) * level[k];
		}
		t.l[(size_t)i] = t.r[(size_t)i] = v;
	}
	t.peak(0.4f);
	return t;
}

// The big slow engine of a goods locomotive, with its fans.
Take rail_diesel() {
	Take t(4.4f);
	Rng rng(177);
	Svf boom, body, fan;
	boom.set(62.0f, 1.6f, SR);
	body.set(210.0f, 1.1f, SR);
	fan.set(1100.0f, 0.7f, SR);
	float puff = 0.0f, size = 1.0f;
	double turn = 0.0;
	for (int i = -(int)SR; i < t.size(); i++) {
		turn += (48.0 + 0.6 * std::sin(i / SR * 1.7)) / SR; // so many strokes a second
		if (turn >= 1.0) {
			turn -= 1.0;
			size = rng.range(0.75f, 1.1f);
			puff = 1.0f;
		}
		puff *= std::exp(-1.0f / (0.0045f * SR));
		const float w = rng.white(), kick = puff * size;
		const float v = boom.bp(kick) * 3.0f + body.bp(kick * (1.0f + 0.5f * w)) * 1.4f + fan.bp(w) * 0.09f;
		if (i >= 0) {
			t.l[(size_t)i] = t.r[(size_t)i] = soft(v * 1.4f);
		}
	}
	Take out = seamless(t, 0.4f);
	double mean = 0.0;
	for (float v : out.l) {
		mean += v / out.l.size();
	}
	for (int i = 0; i < out.size(); i++) {
		out.l[(size_t)i] = out.r[(size_t)i] = out.l[(size_t)i] - (float)mean; // the strokes push one way only
	}
	out.peak(0.6f);
	return out;
}

// The bell of a level crossing: two strokes in a second.
Take rail_bell() {
	Take t(1.0f);
	t.loop = true;
	for (int k = 0; k < 2; k++) {
		const float hz[5] = { 1046.0f, 2510.0f, 2893.0f, 4120.0f, 5480.0f }, level[5] = { 0.6f, 0.5f, 0.22f, 0.16f, 0.08f }, fade[5] = { 0.30f, 0.20f, 0.14f, 0.09f, 0.05f };
		const int start = (int)(k * 0.5f * SR);
		for (int i = 0; i < (int)(1.4f * SR); i++) {
			const float s = i / SR;
			float v = 0.0f;
			for (int q = 0; q < 5; q++) {
				v += sine(hz[q] * s + q * 0.13f) * level[q] * std::exp(-s / fade[q]);
			}
			t.add(start + i, v * std::min(s * 900.0f, 1.0f) * (1.0f - smooth(1.1f, 1.4f, s)));
		}
	}
	t.peak(0.5f);
	return t;
}

// --- Menu music ----------------------------------------------------------

// Slow, quiet chords with a few soft notes drifting over them; a little over a minute, then round again.
Take ambience() {
	const float bar = 16.0f;
	Take t(bar * 4.0f);
	t.loop = true;
	Rng rng(91);
	auto hz = [](float key) { return 440.0f * std::pow(2.0f, (key - 69.0f) / 12.0f); };
	const float chords[4][5] = {
		{ 38, 50, 57, 64, 66 }, // D with an added ninth
		{ 35, 47, 57, 62, 66 }, // B minor seventh
		{ 31, 50, 55, 59, 66 }, // G major seventh
		{ 33, 45, 57, 59, 64 }, // A, open
	};
	for (int c = 0; c < 4; c++) {
		for (int k = 0; k < 5; k++) {
			float base = hz(chords[c][k]);
			float level = (k == 0 ? 0.15f : 0.17f) / (1.0f + 0.12f * k);
			for (int v = 0; v < 3; v++) { // three slightly different copies make it shimmer
				float f = base * (1.0f + (v - 1) * (k == 0 ? 0.0003f : 0.0013f)), pan = (v - 1) * 0.55f;
				float ph[6];
				for (float &p : ph) {
					p = rng.uni();
				}
				int start = (int)(c * bar * SR), n = (int)((bar + 7.0f) * SR);
				float breathe = rng.range(0.05f, 0.11f), off = rng.uni();
				for (int i = 0; i < n; i++) {
					float s = i / SR;
					float env = smooth(0.0f, 5.5f, s) * (1.0f - smooth(bar - 1.0f, bar + 7.0f, s));
					float open = 0.5f + 0.5f * sine(breathe * s + off);
					float x = 0.0f;
					for (int h = 1; h <= 6; h++) {
						if (h > 1 && f * h > 1800.0f) {
							break;
						}
						float a = 1.0f / (h * h) * (h > 1 ? 0.35f + 0.65f * open : 1.0f);
						x += sine(f * h * s + ph[h - 1]) * a;
					}
					t.add(start + i, x * env * level * 0.33f, pan);
				}
			}
		}
	}
	const float scale[7] = { 74, 76, 78, 81, 83, 86, 88 };
	int step = 2;
	for (float at = 3.0f; at < bar * 4.0f - 1.0f; at += (rng.uni() < 0.4f ? 1.0f : 2.0f) * (rng.uni() < 0.35f ? 1.75f : 0.875f)) {
		step = (int)clamp((float)step + std::round(rng.white() * 2.2f), 0.0f, 6.0f);
		float level = rng.range(0.035f, 0.075f), pan = rng.white() * 0.5f, f = hz(scale[step]);
		note(t, at, f, 0.018f, 0.55f, level, pan, 0.10f);
		note(t, at + 0.656f, f, 0.03f, 0.50f, level * 0.38f, -pan, 0.05f);
		note(t, at + 1.312f, f, 0.04f, 0.45f, level * 0.16f, pan, 0.03f);
	}
	t.room(4.5f, 0.35f, 2200.0f, 1.8f);
	t.soften(3500.0f);
	t.peak(0.42f);
	return t;
}

struct Entry {
	const char *name;
	Take (*make)();
};

const int CAR_HORN[2] = { 415, 520 };
const int TRUCK_HORN[3] = { 233, 294, 349 };

const int RAIL_HORN[3] = { 311, 370, 466 };

const Entry ENTRIES[] = {
	{ "ui_move", ui_move },
	{ "ui_select", ui_select },
	{ "ui_back", ui_back },
	{ "ui_start", ui_start },
	{ "thud", thud },
	{ "crunch", crunch },
	{ "shift", shift },
	{ "grind", grind },
	{ "handbrake_on", [] { return handbrake(true); } },
	{ "handbrake_off", [] { return handbrake(false); } },
	{ "air_out", [] { return air_out(false); } },
	{ "air_park", [] { return air_out(true); } },
	{ "door_air", door_air },
	{ "door_open", [] { return car_door(false); } },
	{ "door_shut", [] { return car_door(true); } },
	{ "beeper", beeper },
	{ "tick", [] { return relay(true); } },
	{ "tock", [] { return relay(false); } },
	{ "wiper", wiper_once },
	{ "wiper_loop", wiper_loop },
	{ "horn", [] { return horn(CAR_HORN, 2, 700.0f, 1900.0f); } },
	{ "horn_truck", [] { return horn(TRUCK_HORN, 3, 520.0f, 1300.0f); } },
	{ "chime", chime },
	{ "request", request },
	{ "cash", cash },
	{ "meter", meter },
	{ "load_open", load_open },
	{ "load_shut", load_shut },
	{ "bell", bell },
	{ "ticket", ticket },
	{ "air", air },
	{ "hitch", hitch },
	{ "pump", pump },
	{ "thunder", thunder },
	{ "birds", birds },
	{ "crickets", crickets },
	{ "traffic_tyres", traffic_tyres },
	{ "traffic_petrol", traffic_petrol },
	{ "traffic_diesel", traffic_diesel },
	{ "rail_horn", [] { return horn(RAIL_HORN, 3, 620.0f, 1500.0f); } },
	{ "rail_roll", rail_roll },
	{ "rail_motor", rail_motor },
	{ "rail_diesel", rail_diesel },
	{ "rail_bell", rail_bell },
	{ "ambience", ambience },
};

} // namespace

PackedStringArray SoundForge::get_names() {
	PackedStringArray names;
	for (const Entry &e : ENTRIES) {
		names.push_back(e.name);
	}
	return names;
}

Dictionary SoundForge::make(const String &name) {
	Dictionary d;
	for (const Entry &e : ENTRIES) {
		if (name != e.name) {
			continue;
		}
		Take t = e.make();
		bool stereo = !name.begins_with("traffic_") && !name.begins_with("rail_"); // those are placed in the world, one point each
		PackedByteArray data;
		data.resize(t.size() * (stereo ? 4 : 2));
		int16_t *w = reinterpret_cast<int16_t *>(data.ptrw());
		Rng rng(99);
		for (int i = 0; i < t.size(); i++) {
			float dither = rng.uni() - rng.uni();
			*w++ = (int16_t)std::lrint(clamp(t.l[(size_t)i], -0.999f, 0.999f) * 32700.0f + dither * 0.5f);
			if (stereo) {
				*w++ = (int16_t)std::lrint(clamp(t.r[(size_t)i], -0.999f, 0.999f) * 32700.0f + dither * 0.5f);
			}
		}
		d["data"] = data;
		d["rate"] = (int)SR;
		d["stereo"] = stereo;
		d["loop"] = t.loop;
		break;
	}
	return d;
}

void SoundForge::_bind_methods() {
	ClassDB::bind_static_method("SoundForge", D_METHOD("get_names"), &SoundForge::get_names);
	ClassDB::bind_static_method("SoundForge", D_METHOD("make", "name"), &SoundForge::make);
}
