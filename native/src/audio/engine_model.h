// The sound of an engine worked out from what makes it: cylinders firing at
// their real crank angles into pipes that ring, air being drawn in, and metal
// parts ticking over. Electric cars get gear and inverter sounds instead.
#pragma once

#include "dsp.h"
#include "synth_model.h"

#include <string>

// How one vehicle's engine is built. Every value has a default that sounds sane.
struct EngineSound {
	std::string layout = "i4"; // i3 i4 i6 v6 v8_cross v8_flat v10 v12 boxer4 boxer6 electric
	bool diesel = false, electric = false;
	float idle = 850.0f, redline = 6500.0f;
	float level = 1.0f; // overall, to match vehicles with each other
	float exhaust = 1.0f, intake = 0.5f, mech = 0.4f; // balance of the layers
	float pipe = 2.6f; // metres from engine to the far end: longer is deeper
	float muffle = 0.55f; // 0 open race pipe .. 1 very quiet
	float bright = 0.5f; // how sharp the pulses are under load
	float drive = 0.4f; // growl: how far loud pulses are bent out of shape
	float body[3] = { 110.0f, 260.0f, 620.0f }; // where the exhaust system rings
	float body_gain[3] = { 0.9f, 0.7f, 0.4f };
	float airbox = 165.0f; // the note of the air intake
	float roughness = 0.4f; // difference from one firing to the next
	float uneven = 0.3f; // difference between cylinders and between the two banks
	float clatter = 0.0f; // diesel knock
	float crackle = 0.0f; // pops when lifting off
	float turbo = 0.0f, blowoff = 0.0f;
	float cabin = 78.0f; // the note the closed cabin booms at
	float insulation = 0.6f; // how much the cabin keeps out
	float mesh = 8.0f, whine = 0.5f, hum = 0.5f; // electric only
};

class EngineModel : public SynthModel {
public:
	enum Param { RPM, THROTTLE, BOOST, INSIDE, FRONT, RUNNING, SHIFTING, GAIN, SPEED, BLIP };
	enum Event { START = 1, LIFT_OFF, SHIFT_POP };

	EngineModel(const EngineSound &p_sound, const SynthShared *p_shared, float p_sr, uint32_t p_seed = 7);
	void render(float *out, int frames) override;
	void settle(); // jump straight to the current settings, for offline renders

private:
	static constexpr int MAX_CYL = 12;
	static constexpr int STEP = 16; // samples between updates of slow values

	struct Bank {
		float slow = 0.0f, fast = 0.0f, snap = 0.0f; // decaying parts of the pressure pulses
		float smoothed = 0.0f, air = 0.0f;
		dsp::Delay pipe, chamber;
		dsp::OnePole reflect, dc, box1, box2, rad;
		dsp::Svf ring[3], hiss;
		float length = 0.0f, length2 = 0.0f; // samples there and back
	};

	void control();
	void fire(int cyl, float late);
	void combustion(float &l, float &r);
	void motor(float &l, float &r);

	EngineSound snd;
	float sr, dt, cdt;
	dsp::Rng rng;

	int cylinders = 4, banks = 1;
	float trigger[MAX_CYL] = {}, cyl_gain[MAX_CYL] = {}, runner[MAX_CYL] = {}, wait[MAX_CYL] = {};
	int bank_of[MAX_CYL] = {};
	int next_cyl = 0;

	float phase = 0.0f, dphase = 0.0f, dphase_to = 0.0f;
	float rpm1 = 0.0f, rpm2 = 0.0f, load = 0.0f, boost = 0.0f, inside = 0.0f, front = 0.0f, gain = 0.0f, speed = 0.0f, alive = 0.0f;
	float last_throttle = 0.0f, heat = 0.0f, lifted = 9.0f;
	float limiter = 0.0f;
	bool cut = false;
	float since_start = 99.0f, crank_time = 0.0f;
	float amp = 0.0f, slow_k = 0.0f, fast_k = 0.0f, snap_k = 0.0f, smooth_a = 1.0f, air_k = 0.0f, pulse_norm = 1.0f, turb = 0.0f;
	float bend = 0.0f, openness = 0.5f, level_now = 0.0f, level_to = 0.0f;
	int left = 0;

	Bank bank[2];
	float in_slow = 0.0f, in_fast = 0.0f, in_slow_k = 0.0f, in_fast_k = 0.0f, in_amp = 0.0f, throttle_air = 0.0f;
	dsp::Svf air_ring[3], air_noise;
	dsp::OnePole air_dc, air_lp;
	float tick_env = 0.0f, tick_k = 0.0f, knock_env = 0.0f, knock_k = 0.0f, knock_hit = 0.0f;
	dsp::Svf tick_ring[2], block[3], chain, knock_noise;
	dsp::OnePole knock_soft;
	float turbo_phase = 0.0f, turbo_inc = 0.0f, turbo_amp = 0.0f, valve_env = 0.0f, valve_k = 0.0f, valve_level = 0.0f, flutter = 0.0f;
	dsp::Svf turbo_band, valve_band;
	float starter_phase = 0.0f, starter_amp = 0.0f;
	dsp::Svf starter_band;
	dsp::Delay ground;
	dsp::Svf cab_l, cab_r, cab_boom, cab_mid, cab_mech, front_soft;
	dsp::OnePole shelf_l, shelf_r, out_l, out_r;
	dsp::Wander idle_drift, load_drift, tone_drift[4];

	// Electric drive.
	static constexpr int PARTIALS = 7;
	float ep[PARTIALS] = {}, ei[PARTIALS] = {}, ea[PARTIALS] = {}, ea_to[PARTIALS] = {}, epan[PARTIALS] = {};
	dsp::Svf ev_noise, ev_low;
	float ev_noise_amp = 0.0f, ev_low_amp = 0.0f;
};
