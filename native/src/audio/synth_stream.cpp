#include "synth_stream.h"

#include <godot_cpp/classes/audio_server.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>

#include <chrono>
#if defined(__SSE2__)
#include <xmmintrin.h>
#endif

using namespace godot;

void SynthPlayback::_start(double) {
	done.store(0);
	active.store(true);
}

void SynthPlayback::_stop() {
	active.store(false);
}

bool SynthPlayback::_is_playing() const {
	return active.load();
}

double SynthPlayback::_get_playback_position() const {
	return (double)done.load() / rate;
}

int32_t SynthPlayback::_mix(AudioFrame *buffer, float, int32_t frames) {
	if (!active.load() || model == nullptr) {
		for (int32_t i = 0; i < frames; i++) {
			buffer[i].left = buffer[i].right = 0.0f;
		}
		return 0;
	}
#if defined(__SSE2__)
	// Fading sounds become numbers too small to matter that are very slow to work with: treat them as zero.
	unsigned int before = _mm_getcsr();
	_mm_setcsr(before | 0x8040);
#endif
	auto t0 = std::chrono::steady_clock::now();
	static_assert(sizeof(AudioFrame) == 2 * sizeof(float), "AudioFrame is two floats");
	model->render(reinterpret_cast<float *>(buffer), frames);
	uint64_t ns = (uint64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(std::chrono::steady_clock::now() - t0).count();
#if defined(__SSE2__)
	_mm_setcsr(before);
#endif
	shared->spent_nsec.fetch_add(ns, std::memory_order_relaxed);
	shared->made_frames.fetch_add((uint64_t)frames, std::memory_order_relaxed);
	if (ns > shared->longest_nsec.load(std::memory_order_relaxed)) {
		shared->longest_nsec.store(ns, std::memory_order_relaxed);
	}
	done.fetch_add((uint64_t)frames, std::memory_order_relaxed);
	return frames;
}

namespace {
float num(const Dictionary &d, const char *key, float fallback) {
	Variant v = d.get(key, Variant());
	if (v.get_type() != Variant::FLOAT && v.get_type() != Variant::INT) {
		return fallback;
	}
	float f = (float)(double)v;
	return std::isfinite(f) ? f : fallback;
}

float num(const Dictionary &d, const char *key, float fallback, float lo, float hi) {
	return dsp::clamp(num(d, key, fallback), lo, hi);
}
} // namespace

EngineSound SynthStream::read_engine(const Dictionary &d) {
	EngineSound s;
	int cylinders = (int)num(d, "cylinders", 4.0f);
	const char *usual = cylinders <= 3 ? "i3" : (cylinders == 5 ? "i5" : (cylinders == 6 ? "i6" : (cylinders == 8 ? "v8_cross" : (cylinders == 10 ? "v10" : (cylinders >= 12 ? "v12" : "i4")))));
	s.layout = String(d.get("layout", usual)).utf8().get_data();
	String fuel = d.get("fuel", "petrol");
	s.electric = fuel == "electric" || s.layout == "electric";
	s.diesel = fuel == "diesel";
	s.idle = num(d, "idle", s.idle, 300.0f, 2500.0f);
	s.redline = num(d, "redline", s.redline, 1500.0f, 20000.0f);
	if (s.diesel) {
		s.clatter = 0.6f;
		s.bright = 0.3f;
		s.mech = 0.6f;
	}
	s.level = num(d, "level", s.level, 0.0f, 4.0f);
	s.exhaust = num(d, "exhaust", s.exhaust, 0.0f, 3.0f);
	s.intake = num(d, "intake", s.intake, 0.0f, 3.0f);
	s.mech = num(d, "mech", s.mech, 0.0f, 3.0f);
	s.pipe = num(d, "pipe", s.pipe, 0.3f, 9.0f);
	s.muffle = num(d, "muffle", s.muffle, 0.0f, 1.0f);
	s.bright = num(d, "bright", s.bright, 0.0f, 1.0f);
	s.drive = num(d, "drive", s.drive, 0.0f, 2.0f);
	s.airbox = num(d, "airbox", s.airbox, 50.0f, 800.0f);
	s.roughness = num(d, "roughness", s.roughness, 0.0f, 1.0f);
	s.uneven = num(d, "uneven", s.uneven, 0.0f, 1.0f);
	s.clatter = num(d, "clatter", s.clatter, 0.0f, 2.0f);
	s.crackle = num(d, "crackle", s.crackle, 0.0f, 1.0f);
	s.turbo = num(d, "turbo", s.turbo, 0.0f, 2.0f);
	s.blowoff = num(d, "blowoff", s.blowoff, 0.0f, 2.0f);
	s.cabin = num(d, "cabin", s.cabin, 30.0f, 200.0f);
	s.insulation = num(d, "insulation", s.insulation, 0.0f, 1.0f);
	s.mesh = num(d, "mesh", s.mesh, 2.0f, 30.0f);
	s.whine = num(d, "whine", s.whine, 0.0f, 2.0f);
	s.hum = num(d, "hum", s.hum, 0.0f, 2.0f);
	Variant body = d.get("body", Variant());
	if (body.get_type() == Variant::ARRAY || body.get_type() == Variant::PACKED_FLOAT32_ARRAY) {
		PackedFloat32Array b = body;
		for (int i = 0; i < 3 && i < b.size(); i++) {
			s.body[i] = dsp::clamp(b[i], 30.0f, 4000.0f);
		}
	}
	return s;
}

void SynthStream::setup(const String &p_kind, const Dictionary &p_sound) {
	kind = p_kind;
	engine = read_engine(p_sound);
	tread = num(p_sound, "tread", 0.1f, 0.0f, 1.0f);
	weight = num(p_sound, "weight", 1.0f, 0.5f, 4.0f);
	sleek = num(p_sound, "sleek", 0.5f, 0.0f, 1.0f);
	offline.reset();
}

std::unique_ptr<SynthModel> SynthStream::make(float p_rate) const {
	if (kind == "tyres") {
		return std::make_unique<TyreModel>(shared.get(), p_rate, tread, weight);
	}
	if (kind == "wind") {
		return std::make_unique<WindModel>(shared.get(), p_rate, sleek);
	}
	if (kind == "rain") {
		return std::make_unique<RainModel>(shared.get(), p_rate);
	}
	return std::make_unique<EngineModel>(engine, shared.get(), p_rate);
}

void SynthStream::set_param(int64_t p_param, double p_value) {
	if (p_param >= 0 && p_param < SynthShared::PARAMS && std::isfinite(p_value)) {
		shared->set((int)p_param, (float)p_value);
	}
}

void SynthStream::send(int64_t p_event, double p_a, double p_b) {
	shared->send((int)p_event, (float)p_a, (float)p_b);
}

PackedVector2Array SynthStream::render(int64_t frames, double p_rate) {
	if (offline == nullptr || offline_rate != p_rate) {
		offline = make((float)p_rate);
		offline_rate = p_rate;
	}
	std::vector<float> buffer((size_t)std::max<int64_t>(frames, 0) * 2);
	offline->render(buffer.data(), (int)frames);
	PackedVector2Array out;
	out.resize(frames);
	Vector2 *w = out.ptrw();
	for (int64_t i = 0; i < frames; i++) {
		w[i] = Vector2(buffer[(size_t)i * 2], buffer[(size_t)i * 2 + 1]);
	}
	return out;
}

Dictionary SynthStream::get_cost() const {
	Dictionary d;
	double made = (double)shared->made_frames.load();
	double rate = AudioServer::get_singleton()->get_mix_rate();
	d["seconds"] = made / rate;
	d["share"] = made > 0.0 ? (double)shared->spent_nsec.load() * 1e-9 / (made / rate) : 0.0;
	d["longest_ms"] = (double)shared->longest_nsec.load() * 1e-6;
	return d;
}

Ref<AudioStreamPlayback> SynthStream::_instantiate_playback() const {
	Ref<SynthPlayback> p;
	p.instantiate();
	p->shared = shared;
	p->rate = AudioServer::get_singleton()->get_mix_rate();
	p->model = make(p->rate);
	return p;
}

void SynthStream::_bind_methods() {
	ClassDB::bind_method(D_METHOD("setup", "kind", "sound"), &SynthStream::setup);
	ClassDB::bind_method(D_METHOD("set_param", "param", "value"), &SynthStream::set_param);
	ClassDB::bind_method(D_METHOD("send", "event", "a", "b"), &SynthStream::send, DEFVAL(0.0), DEFVAL(0.0));
	ClassDB::bind_method(D_METHOD("render", "frames", "sample_rate"), &SynthStream::render);
	ClassDB::bind_method(D_METHOD("get_cost"), &SynthStream::get_cost);
#define NUMBER(m_name, m_value) ClassDB::bind_integer_constant(get_class_static(), "", m_name, (int64_t)(m_value))
	NUMBER("ENGINE_RPM", EngineModel::RPM);
	NUMBER("ENGINE_THROTTLE", EngineModel::THROTTLE);
	NUMBER("ENGINE_BOOST", EngineModel::BOOST);
	NUMBER("ENGINE_INSIDE", EngineModel::INSIDE);
	NUMBER("ENGINE_FRONT", EngineModel::FRONT);
	NUMBER("ENGINE_RUNNING", EngineModel::RUNNING);
	NUMBER("ENGINE_GAIN", EngineModel::GAIN);
	NUMBER("ENGINE_BLIP", EngineModel::BLIP);
	NUMBER("ENGINE_START", EngineModel::START);
	NUMBER("ENGINE_SHIFT_POP", EngineModel::SHIFT_POP);
	NUMBER("TYRE_SPEED", TyreModel::SPEED);
	NUMBER("TYRE_TARMAC", TyreModel::TARMAC);
	NUMBER("TYRE_GRAVEL", TyreModel::GRAVEL);
	NUMBER("TYRE_GRASS", TyreModel::GRASS);
	NUMBER("TYRE_SAND", TyreModel::SAND);
	NUMBER("TYRE_SNOW", TyreModel::SNOW);
	NUMBER("TYRE_WET", TyreModel::WET);
	NUMBER("TYRE_SLIP_FRONT", TyreModel::SLIP_FRONT);
	NUMBER("TYRE_SLIP_REAR", TyreModel::SLIP_REAR);
	NUMBER("TYRE_SCRAPE", TyreModel::SCRAPE);
	NUMBER("TYRE_INSIDE", TyreModel::INSIDE);
	NUMBER("TYRE_GAIN", TyreModel::GAIN);
	NUMBER("TYRE_PUDDLE", TyreModel::PUDDLE);
	NUMBER("TYRE_THUMP", TyreModel::THUMP);
	NUMBER("TYRE_SPLASH", TyreModel::SPLASH);
	NUMBER("WIND_SPEED", WindModel::SPEED);
	NUMBER("WIND_STORM", WindModel::STORM);
	NUMBER("WIND_INSIDE", WindModel::INSIDE);
	NUMBER("WIND_GAIN", WindModel::GAIN);
	NUMBER("RAIN_AMOUNT", RainModel::AMOUNT);
	NUMBER("RAIN_INSIDE", RainModel::INSIDE);
	NUMBER("RAIN_SPEED", RainModel::SPEED);
	NUMBER("RAIN_GAIN", RainModel::GAIN);
#undef NUMBER
}
