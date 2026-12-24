// Live generated sound as an ordinary Godot audio stream. The sound card's own
// thread makes the samples, so a slow frame in the game can never cause a gap.
#pragma once

#include "engine_model.h"
#include "road_model.h"
#include "synth_model.h"

#include <godot_cpp/classes/audio_frame.hpp>
#include <godot_cpp/classes/audio_stream.hpp>
#include <godot_cpp/classes/audio_stream_playback.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>

#include <memory>

namespace godot {

class SynthPlayback : public AudioStreamPlayback {
	GDCLASS(SynthPlayback, AudioStreamPlayback)

public:
	std::shared_ptr<SynthShared> shared;
	std::unique_ptr<SynthModel> model;
	float rate = 44100.0f;

	void _start(double from_pos) override;
	void _stop() override;
	bool _is_playing() const override;
	int32_t _get_loop_count() const override { return 0; }
	double _get_playback_position() const override;
	void _seek(double) override {}
	int32_t _mix(AudioFrame *buffer, float rate_scale, int32_t frames) override;

protected:
	static void _bind_methods() {}

private:
	std::atomic<bool> active{ false };
	std::atomic<uint64_t> done{ 0 };
};

class SynthStream : public AudioStream {
	GDCLASS(SynthStream, AudioStream)

public:
	SynthStream() : shared(std::make_shared<SynthShared>()) {}
	// kind is "engine", "tyres", "wind" or "rain". Unknown or missing entries in sound fall back to sensible values.
	void setup(const String &p_kind, const Dictionary &p_sound);
	void set_param(int64_t p_param, double p_value);
	void send(int64_t p_event, double p_a, double p_b);
	// Makes sound directly, for writing files and for measuring.
	PackedVector2Array render(int64_t frames, double p_rate);
	// Share of one processor core used so far, and the longest single call in milliseconds.
	Dictionary get_cost() const;

	Ref<AudioStreamPlayback> _instantiate_playback() const override;
	String _get_stream_name() const override { return kind; }
	double _get_length() const override { return 0.0; }
	bool _is_monophonic() const override { return true; }

	static EngineSound read_engine(const Dictionary &d);

protected:
	static void _bind_methods();

private:
	std::unique_ptr<SynthModel> make(float p_rate) const;
	std::shared_ptr<SynthShared> shared;
	std::unique_ptr<SynthModel> offline;
	double offline_rate = 0.0;
	String kind = "engine";
	EngineSound engine;
	float tread = 0.1f, weight = 1.0f, sleek = 0.5f;
};

} // namespace godot
