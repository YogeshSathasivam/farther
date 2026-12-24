// What every live sound source has in common: numbers set by the game on one
// thread, sound rendered on another, with no locks between them.
#pragma once

#include <atomic>
#include <cstdint>

struct SynthShared {
	static constexpr int PARAMS = 48;
	static constexpr int EVENTS = 32;
	std::atomic<float> p[PARAMS];
	struct Event {
		std::atomic<int> kind{ 0 };
		std::atomic<float> a{ 0.0f }, b{ 0.0f };
	} ring[EVENTS];
	std::atomic<uint32_t> written{ 0 };
	std::atomic<uint64_t> spent_nsec{ 0 }, made_frames{ 0 }, longest_nsec{ 0 };

	SynthShared() {
		for (auto &v : p) {
			v.store(0.0f, std::memory_order_relaxed);
		}
	}
	float get(int i) const { return p[i].load(std::memory_order_relaxed); }
	void set(int i, float v) { p[i].store(v, std::memory_order_relaxed); }
	void send(int kind, float a, float b) {
		uint32_t w = written.load(std::memory_order_relaxed);
		Event &e = ring[w % EVENTS];
		e.kind.store(kind, std::memory_order_relaxed);
		e.a.store(a, std::memory_order_relaxed);
		e.b.store(b, std::memory_order_relaxed);
		written.store(w + 1, std::memory_order_release);
	}
};

class SynthModel {
public:
	virtual ~SynthModel() = default;
	// Fills interleaved left and right samples.
	virtual void render(float *out, int frames) = 0;

protected:
	const SynthShared *shared = nullptr;
	uint32_t seen = 0;
	template <class F>
	void events(F &&handle) {
		uint32_t w = shared->written.load(std::memory_order_acquire);
		if (w - seen > SynthShared::EVENTS) {
			seen = w - SynthShared::EVENTS;
		}
		for (; seen != w; seen++) {
			const SynthShared::Event &e = shared->ring[seen % SynthShared::EVENTS];
			handle(e.kind.load(std::memory_order_relaxed), e.a.load(std::memory_order_relaxed), e.b.load(std::memory_order_relaxed));
		}
	}
};
