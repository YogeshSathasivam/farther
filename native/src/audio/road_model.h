// Tyres, wind and rain, made live so they never repeat and follow the car closely.
#pragma once

#include "dsp.h"
#include "synth_model.h"

class TyreModel : public SynthModel {
public:
	enum Param { SPEED, TARMAC, GRAVEL, GRASS, SAND, SNOW, WET, SLIP_FRONT, SLIP_REAR, SCRAPE, INSIDE, GAIN, PUDDLE };
	enum Event { THUMP = 1, SPLASH };
	// tread: 0 smooth road tyre .. 1 blocky off-road tyre. weight: 1 for a normal car, more is deeper.
	TyreModel(const SynthShared *p_shared, float p_sr, float p_tread, float p_weight, uint32_t p_seed = 11);
	void render(float *out, int frames) override;

private:
	static constexpr int STEP = 32;
	static constexpr int GRAINS = 10;
	void control();

	float sr, dt, cdt, tread, weight;
	dsp::Rng rng;
	int left = 0;
	float speed = 0, tarmac = 0, gravel = 0, grass = 0, sand = 0, snow = 0, wet = 0, scrape = 0, inside = 0, gain = 0, puddle = 0;

	// One set per ear, fed with different noise, so the road sounds wide.
	struct Ear {
		dsp::OnePole pink1, pink2;
		dsp::Svf rumble, roar, tread, hiss, crunch, swish, soft_sand, wall;
	} ear[2];
	float g_rumble = 0, g_roar = 0, g_tread = 0, g_hiss = 0, g_crunch = 0, g_swish = 0, g_sand = 0;
	dsp::Wander texture[4];

	struct Grain {
		dsp::Svf f;
		float env = 0, k = 0, pan = 0;
	} grain[GRAINS];
	int next_grain = 0;
	float grain_chance = 0, grain_level = 0, grain_low = 500, grain_high = 2500;

	// A squealing tyre sticks and lets go hundreds of times a second. One voice per axle.
	struct Squeal {
		float level = 0, pressure = 0, phase = 0, inc = 0, phase2 = 0, inc2 = 0, grip = 0;
		dsp::Wander pitch, quick, press;
		dsp::Svf ring[3], scrub;
		float g[3] = {}, g_scrub = 0;
	} squeal[2];

	float thump_env = 0, thump_phase = 0, thump_hz = 60, thump_pan = 0, knock_env = 0, splash_env = 0;
	dsp::Svf knock, splash;
	dsp::OnePole thump_soft;
};

class WindModel : public SynthModel {
public:
	enum Param { SPEED, STORM, INSIDE, GAIN };
	WindModel(const SynthShared *p_shared, float p_sr, float p_sleek, uint32_t p_seed = 13);
	void render(float *out, int frames) override;

private:
	static constexpr int STEP = 32;
	void control();
	float sr, dt, cdt, sleek;
	dsp::Rng rng;
	int left = 0;
	float speed = 0, storm = 0, inside = 0, gain = 0;
	struct Ear {
		dsp::OnePole pink1, pink2;
		dsp::Svf buffet, rush, air, howl, wall;
		dsp::Wander gust, flutter;
		float g_buffet = 0, g_rush = 0, g_air = 0, g_howl = 0;
	} ear[2];
	dsp::Wander slow, howl_pitch;
};

class RainModel : public SynthModel {
public:
	enum Param { AMOUNT, INSIDE, SPEED, GAIN };
	RainModel(const SynthShared *p_shared, float p_sr, uint32_t p_seed = 17);
	void render(float *out, int frames) override;

private:
	static constexpr int STEP = 32;
	static constexpr int DROPS = 24;
	void control();
	float sr, dt, cdt;
	dsp::Rng rng;
	int left = 0, next_drop = 0;
	float amount = 0, inside = 0, speed = 0, gain = 0, chance = 0, g_hiss = 0, g_low = 0, g_drop = 0;
	struct Ear {
		dsp::Svf hiss, low, wall;
		dsp::OnePole top;
	} ear[2];
	struct Drop {
		dsp::Svf f;
		float env = 0, k = 0, pan = 0;
	} drop[DROPS];
	dsp::Wander shower;
};
