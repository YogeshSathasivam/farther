#include "engine_model.h"

using namespace dsp;

EngineModel::EngineModel(const EngineSound &p_sound, const SynthShared *p_shared, float p_sr, uint32_t p_seed) :
		snd(p_sound), sr(p_sr), dt(1.0f / p_sr), cdt(STEP / p_sr), rng(p_seed) {
	shared = p_shared;

	// Which cylinder fires when, and which side of the engine it is on.
	const std::string &l = snd.layout;
	cylinders = 4;
	banks = 1;
	const char *sides = nullptr;
	if (l == "i3") {
		cylinders = 3;
	} else if (l == "i6") {
		cylinders = 6;
	} else if (l == "i5") {
		cylinders = 5;
	} else if (l == "v6" || l == "boxer6") {
		cylinders = 6;
		sides = "LRLRLR";
	} else if (l == "v8_cross") {
		// Evenly spaced overall, but each side gets its pulses at 90, 180 and 270
		// degrees: that unevenness is the burble.
		cylinders = 8;
		sides = "LRLLRLRR";
	} else if (l == "v8_flat") {
		cylinders = 8;
		sides = "LRLRLRLR";
	} else if (l == "v10") {
		cylinders = 10;
		sides = "LRLRLRLRLR";
	} else if (l == "v12") {
		cylinders = 12;
		sides = "LRLRLRLRLRLR";
	} else if (l == "boxer4") {
		sides = "LRLR";
	}
	banks = sides != nullptr ? 2 : 1;
	Rng build(cylinders * 31 + (int)snd.pipe * 7 + 5);
	for (int i = 0; i < cylinders; i++) {
		trigger[i] = (float)i / cylinders + build.white() * 0.0022f * snd.uneven * 2.0f;
		if (trigger[i] < 0.0f) {
			trigger[i] = 0.0f;
		}
		bank_of[i] = sides != nullptr && sides[i] == 'R' ? 1 : 0;
		cyl_gain[i] = 1.0f + build.white() * 0.34f * snd.uneven;
		runner[i] = build.uni() * 0.0011f * snd.uneven * sr; // some pipes to the join are longer
		wait[i] = -1.0f;
	}
	for (int b = 0; b < 2; b++) {
		Bank &k = bank[b];
		float longer = b == 0 ? 1.0f : 1.0f + 0.13f * snd.uneven;
		float speed_of_sound = 520.0f; // hot gas
		k.length = std::max(2.0f * snd.pipe * longer / speed_of_sound * sr, 32.0f);
		k.length2 = std::max(2.0f * snd.pipe * 0.21f * longer / 420.0f * sr, 16.0f);
		k.pipe.size((int)k.length + 64);
		k.chamber.size((int)k.length2 * 2 + 64);
		k.reflect.set(lerp(1500.0f, 650.0f, snd.muffle), sr);
		k.dc.set(9.0f, sr);
		k.rad.set(430.0f, sr);
		k.hiss.set(1500.0f, 0.6f, sr);
		for (int i = 0; i < 3; i++) {
			k.ring[i].set(snd.body[i] * (b == 0 ? 1.0f : 1.0f + 0.05f * snd.uneven), 2.2f + 0.6f * i, sr);
		}
	}
	air_ring[0].set(snd.airbox, 2.6f, sr);
	air_ring[1].set(snd.airbox * 2.45f, 2.8f, sr);
	air_ring[2].set(snd.airbox * 4.9f, 2.2f, sr);
	air_noise.set(snd.airbox * 5.5f, 0.7f, sr);
	air_dc.set(30.0f, sr);
	air_lp.set(2600.0f, sr);
	tick_ring[0].set(1250.0f, 3.0f, sr);
	tick_ring[1].set(2900.0f, 2.5f, sr);
	block[0].set(690.0f, 5.0f, sr);
	block[1].set(1320.0f, 6.0f, sr);
	block[2].set(2240.0f, 6.0f, sr);
	knock_soft.set(2600.0f, sr);
	knock_noise.set(1700.0f, 0.9f, sr);
	chain.set(900.0f, 0.8f, sr);
	tick_k = std::exp(-dt / 0.0011f);
	knock_k = std::exp(-dt / 0.0016f);
	valve_k = std::exp(-dt / 0.11f);
	starter_band.set(1150.0f, 2.0f, sr);
	ground.size((int)(0.012f * sr));
	cab_boom.set(snd.cabin, 2.4f, sr);
	cab_mid.set(snd.cabin * 2.7f, 1.6f, sr);
	cab_mech.set(1500.0f, 0.7f, sr);
	front_soft.set(1900.0f, 0.7f, sr);
	shelf_l.set(28.0f, sr);
	shelf_r.set(28.0f, sr);
	out_l.set(9000.0f, sr);
	out_r.set(9000.0f, sr);
	ev_noise.set(1200.0f, 0.8f, sr);
	ev_low.set(90.0f, 0.8f, sr);
	for (int i = 0; i < PARTIALS; i++) {
		ep[i] = build.uni();
		epan[i] = build.white() * 0.35f;
	}
	settle();
}

void EngineModel::settle() {
	rpm1 = rpm2 = shared->get(RPM);
	load = last_throttle = shared->get(THROTTLE);
	boost = shared->get(BOOST);
	inside = shared->get(INSIDE);
	front = shared->get(FRONT);
	gain = shared->get(GAIN);
	speed = shared->get(SPEED);
	alive = shared->get(RUNNING);
	control();
	dphase = dphase_to;
	level_now = level_to;
}

// Everything that changes slowly is worked out here, a few thousand times a second.
void EngineModel::control() {
	events([&](int kind, float a, float b) {
		if (kind == START) {
			since_start = 0.0f;
			crank_time = snd.electric ? 0.0f : (snd.diesel ? 0.85f : 0.6f) * rng.range(0.9f, 1.15f);
		} else if (kind == SHIFT_POP && !snd.electric) {
			bank[rng.next() & 1 && banks > 1 ? 1 : 0].snap += a * 1.4f;
			(void)b;
		}
	});
	since_start += cdt;

	float want_rpm = shared->get(RPM);
	float throttle = clamp(shared->get(THROTTLE), 0.0f, 1.0f);
	bool running = shared->get(RUNNING) > 0.5f;
	bool cranking = since_start < crank_time;
	float flare = 0.0f;
	if (cranking) {
		float turn = since_start * 5.2f;
		want_rpm = std::min(since_start * 900.0f, snd.diesel ? 190.0f : 250.0f) * (1.0f + 0.16f * std::sin(TAU * turn));
	} else if (since_start < crank_time + 1.6f && !snd.electric) {
		// It catches, runs up, and settles to its idle.
		float t = since_start - crank_time;
		flare = std::exp(-t * 3.2f) * smooth(0.0f, 0.12f, t);
		want_rpm = std::max(want_rpm, snd.idle * (1.0f + (snd.diesel ? 0.55f : 1.0f) * flare));
		if (t < 0.12f) {
			want_rpm = lerp(260.0f, want_rpm, t / 0.12f);
		}
	}
	// A real idle hunts a little.
	float near_idle = 1.0f - smooth(snd.idle * 1.05f, snd.idle * 1.6f, want_rpm);
	want_rpm *= 1.0f + idle_drift.step(rng, 2.2f, cdt) * 0.014f * near_idle * (0.4f + snd.roughness);
	want_rpm *= 1.0f + load_drift.y * 0.0022f; // and nothing turns perfectly evenly
	float c = closing(0.016f, cdt);
	rpm1 += (want_rpm - rpm1) * c;
	rpm2 += (rpm1 - rpm2) * c;
	float rpm = std::max(rpm2, 0.0f);
	dphase_to = rpm / 120.0f * dt;

	inside += (shared->get(INSIDE) - inside) * closing(0.09f, cdt);
	front += (shared->get(FRONT) - front) * closing(0.09f, cdt);
	gain += (shared->get(GAIN) - gain) * closing(0.08f, cdt);
	speed += (shared->get(SPEED) - speed) * closing(0.1f, cdt);
	boost += (clamp(shared->get(BOOST), 0.0f, 1.0f) - boost) * closing(0.05f, cdt);
	alive += ((running && !cranking && rpm > 60.0f ? 1.0f : 0.0f) - alive) * closing(running ? 0.03f : 0.12f, cdt);

	float blip = shared->get(BLIP);
	throttle = std::max(throttle, blip);
	throttle = std::max(throttle, flare * 0.4f);
	// Lifting off suddenly with a lot of turbo pressure opens the dump valve.
	if (throttle < 0.12f && last_throttle > 0.4f) {
		lifted = 0.0f;
		if (snd.blowoff > 0.0f && boost > 0.25f && valve_env < 0.15f) {
			valve_env = 1.0f;
			valve_level = snd.blowoff * boost;
			flutter = rng.range(0.0f, 1.0f);
		}
		last_throttle = throttle;
	}
	last_throttle += (throttle - last_throttle) * closing(throttle > last_throttle ? 0.02f : 0.09f, cdt);
	lifted += cdt;
	load += (throttle - load) * closing(throttle > load ? 0.035f : 0.055f, cdt);

	// The rev limiter cuts the fuel in short bursts.
	if (rpm > snd.redline * 0.996f && throttle > 0.4f && !snd.electric) {
		if (limiter <= 0.0f) {
			limiter = 0.085f;
		}
	}
	limiter -= cdt;
	cut = limiter > 0.035f;

	float r = clamp(rpm / snd.redline, 0.0f, 1.15f);
	float ld = clamp(load + load_drift.step(rng, 4.0f, cdt) * 0.07f * (1.0f - 0.7f * load), 0.0f, 1.0f);

	level_to = gain * snd.level * 0.42f; // leaves room, so full throttle is never squashed
	if (snd.electric) {
		// Gear teeth and magnets passing: each is a pure tone, so they are kept quiet, drift
		// a little and rise and fall as they cross the resonances of the body.
		static const float order[PARTIALS] = { 1.0f, 2.0f, 4.0f, 0.0f, 0.0f, 0.0f, 24.0f };
		static const float share[PARTIALS] = { 0.55f, 0.42f, 0.16f, 0.40f, 0.17f, 0.10f, 0.055f };
		float turns = rpm / 60.0f;
		float effort = 0.22f + 0.78f * std::pow(load, 0.7f);
		float awake = smooth(30.0f, 900.0f, rpm);
		for (int i = 0; i < PARTIALS; i++) {
			float o = order[i];
			if (i == 3) {
				o = snd.mesh;
			} else if (i == 4) {
				o = snd.mesh * 1.503f;
			} else if (i == 5) {
				o = snd.mesh * 2.0f;
			}
			float hz = turns * o;
			float wob = i < 4 ? tone_drift[i].step(rng, 3.0f + i, cdt) : tone_drift[i - 3].y;
			ei[i] = hz * (1.0f + wob * 0.0025f) * dt;
			// Ears are most sensitive at 2 to 5 kHz: nothing tonal is allowed to sit there loudly.
			float ear = 1.0f / (1.0f + std::pow(hz / 1300.0f, 2.2f));
			float body = 0.45f + 0.55f * (std::exp(-std::pow((hz - 210.0f) / 130.0f, 2.0f)) + std::exp(-std::pow((hz - 560.0f) / 210.0f, 2.0f)) + 0.8f * std::exp(-std::pow((hz - 1150.0f) / 300.0f, 2.0f)));
			float audible = smooth(18.0f, 60.0f, hz);
			float mix = i < 3 ? snd.hum : snd.whine;
			ea_to[i] = share[i] * mix * effort * awake * ear * body * audible * (1.0f + 0.35f * wob) * 0.24f * alive;
		}
		ev_noise.set(300.0f + 900.0f * r, 0.7f, sr);
		ev_noise_amp = (0.03f + 0.10f * load) * awake * alive;
		ev_low.set(60.0f + 90.0f * r, 0.9f, sr);
		ev_low_amp = snd.hum * (0.03f + 0.20f * load) * awake * alive;
		// Waking up: a soft swell instead of a starter motor.
		if (since_start < 1.5f) {
			ev_low_amp += snd.hum * 0.35f * std::sin(3.14159f * since_start / 1.5f);
		}
		cab_l.set(lerp(2600.0f, 1500.0f, snd.insulation), 0.6f, sr);
		cab_r.set(lerp(2600.0f, 1500.0f, snd.insulation), 0.6f, sr);
		return;
	}

	// The pressure let out of a cylinder: a sudden rise and a slower fall. More load
	// makes the rise steeper, which is what makes a hard-worked engine sound bright.
	float rise = lerp(0.00080f, lerp(0.00050f, 0.00018f, snd.bright), std::pow(ld, 0.6f));
	float fall = lerp(0.0042f, 0.0019f, std::sqrt(clamp(r, 0.0f, 1.0f))) * (snd.diesel ? 1.25f : 1.0f);
	rise = std::min(rise, fall * 0.6f);
	slow_k = std::exp(-dt / fall);
	fast_k = std::exp(-dt / rise);
	snap_k = std::exp(-dt / 0.0009f);
	float peak_at = std::log(fall / rise) * fall * rise / (fall - rise);
	pulse_norm = 1.0f / (std::exp(-peak_at / fall) - std::exp(-peak_at / rise));
	smooth_a = 1.0f - std::exp(-dt / (0.00009f + 0.00012f * (1.0f - snd.bright)));
	float push = 0.22f + 0.78f * std::pow(ld, 0.75f) + 0.30f * near_idle * (1.0f - ld);
	if (cut) {
		push = 0.07f;
	}
	amp = push * (0.62f + 0.55f * r) * alive;
	air_k = std::exp(-dt / lerp(0.005f, 0.0022f, r));
	turb = (0.15f + 0.50f * ld) * (0.35f + 0.65f * r);
	bend = snd.drive * (0.7f + 1.2f * ld);
	openness = clamp(1.0f - snd.muffle + 0.22f * ld * r, 0.0f, 1.0f);
	float box = lerp(1000.0f, 7000.0f, std::pow(openness, 1.6f)) * (0.85f + 0.45f * ld);
	for (int b = 0; b < banks; b++) {
		bank[b].box1.set(box, sr);
		bank[b].box2.set(box * 1.6f, sr);
		bank[b].hiss.set(700.0f + 1500.0f * r, 0.6f, sr);
	}

	// Heat builds up in the exhaust when working hard; lifting off then lets it pop.
	heat += (ld * r - heat) * closing(ld * r > heat ? 0.7f : 1.3f, cdt);

	in_slow_k = std::exp(-dt / lerp(0.0055f, 0.0024f, r));
	in_fast_k = std::exp(-dt / 0.0011f);
	in_amp = (0.10f + 0.90f * std::pow(ld, 0.9f)) * (0.45f + 0.75f * r) * alive;
	throttle_air = (0.012f + 0.10f * ld) * r * alive;

	float wheel_speed = smooth(0.0f, 1.0f, boost);
	turbo_inc = (2400.0f + 5400.0f * wheel_speed) * (0.72f + 0.33f * r) * (1.0f + 0.004f * tone_drift[0].step(rng, 6.0f, cdt)) * dt;
	turbo_amp = snd.turbo * wheel_speed * (0.35f + 0.65f * ld) * alive;
	turbo_band.set((2400.0f + 5400.0f * wheel_speed) * (0.72f + 0.33f * r), 6.0f, sr);
	float open = valve_env;
	valve_band.set(900.0f + 1900.0f * open, 0.8f, sr);

	starter_amp += ((cranking ? 1.0f : 0.0f) - starter_amp) * closing(0.02f, cdt);

	float wall = lerp(1500.0f, 420.0f, snd.insulation) * (0.8f + 0.5f * ld);
	cab_l.set(wall, 0.62f, sr);
	cab_r.set(wall * 1.07f, 0.62f, sr);
	chain.set(500.0f + 900.0f * r, 0.7f, sr);
}

// One cylinder lets go. late is how many samples ago it should have happened.
void EngineModel::fire(int cyl, float late) {
	Bank &k = bank[bank_of[cyl]];
	// No two firings are alike, least of all at idle or when the fuel is off.
	float spread = (0.045f + 0.17f * (1.0f - load) * (1.0f - load)) * (0.35f + 1.5f * snd.roughness);
	float a = amp * cyl_gain[cyl] * std::max(0.1f, 1.0f + spread * (rng.white() + rng.white()));
	if (snd.roughness > 0.5f && load < 0.12f && rng.uni() < 0.05f * snd.roughness) {
		a *= 0.45f; // a lazy one
	}
	a *= pulse_norm;
	k.slow += a * std::pow(slow_k, late);
	k.fast += a * std::pow(fast_k, late);
	k.air += a * 0.8f;
	// Unburnt fuel popping in the hot pipe after lifting off.
	if (snd.crackle > 0.0f && lifted < 1.4f && heat > 0.12f && load < 0.15f && rpm2 > snd.redline * 0.32f) {
		float chance = snd.crackle * heat * (1.0f - lifted / 1.4f) * 0.55f;
		if (rng.uni() < chance) {
			float pop = rng.range(0.25f, 1.0f) * snd.crackle;
			k.snap += pop * 1.5f;
			k.air += pop * 1.2f;
		}
	}
	if (snd.clatter > 0.0f) {
		knock_hit += snd.clatter * alive * rng.range(0.55f, 1.25f) * (0.75f + 0.45f * load) * (cut ? 0.2f : 1.0f);
		knock_env = std::min(knock_env + 1.0f, 1.5f);
	}
}

void EngineModel::combustion(float &l, float &r) {
	phase += dphase;
	while (next_cyl < cylinders && phase >= trigger[next_cyl]) {
		float late = dphase > 0.0f ? std::min((phase - trigger[next_cyl]) / dphase, 1.0f) : 0.0f;
		float jitter = (rng.white() * 0.5f + 0.5f) * 0.00022f * snd.roughness * sr;
		wait[next_cyl] = runner[next_cyl] + jitter - late + 1.0f;
		// Elsewhere in the cycle another cylinder is breathing in and its valves are closing.
		in_slow += in_amp * (1.0f + 0.12f * rng.white());
		in_fast += in_amp;
		tick_env += (0.6f + 0.4f * rng.uni()) * (next_cyl & 1 ? 0.8f : 1.0f);
		next_cyl++;
	}
	if (phase >= 1.0f) {
		phase -= 1.0f;
		next_cyl = 0;
	}
	for (int i = 0; i < cylinders; i++) {
		if (wait[i] > 0.0f) {
			wait[i] -= 1.0f;
			if (wait[i] <= 0.0f) {
				fire(i, -wait[i]);
				wait[i] = -1.0f;
			}
		}
	}

	// Exhaust: pulses run down the pipe, partly bounce back from its end and go round again.
	float side[2] = { 0.0f, 0.0f };
	for (int b = 0; b < banks; b++) {
		Bank &k = bank[b];
		float raw = k.slow - k.fast + k.snap;
		k.slow *= slow_k;
		k.fast *= fast_k;
		k.snap *= snap_k;
		k.air *= air_k;
		k.smoothed += (raw - k.smoothed) * smooth_a;
		float x = k.dc.hp(k.smoothed);
		// Fast gas is noisy gas: the hiss breathes with each pulse.
		x += k.hiss.bp(rng.white()) * (k.air * 0.8f + amp * 0.10f) * turb;
		float back = k.reflect.lp(k.pipe.read(k.length));
		float y = x - 0.52f * back;
		k.pipe.write(y);
		// Loud waves steepen as they travel, which adds growl.
		float g = bend;
		y = soft(y * (1.0f + g) + g * 0.35f * y * y) / (1.0f + 0.6f * g);
		k.chamber.write(y);
		float m = y + 0.42f * k.chamber.read(k.length2) - 0.30f * k.chamber.read(k.length2 * 1.63f);
		m = k.box2.lp(k.box1.lp(m));
		float ring = 0.0f;
		for (int i = 0; i < 3; i++) {
			ring += k.ring[i].bp(m) * snd.body_gain[i];
		}
		m = m * 0.55f + ring;
		// A pipe end radiates changes in flow, so high notes carry better than low ones.
		side[b] = m * 0.16f + k.rad.hp(m) * 1.9f;
	}
	float ex_l, ex_r;
	if (banks == 2) {
		ex_l = side[0] * 0.82f + side[1] * 0.38f;
		ex_r = side[1] * 0.82f + side[0] * 0.38f;
	} else {
		ex_l = ex_r = side[0];
	}

	// Intake: the airbox booms and the throttle hisses.
	float gulp = in_slow - in_fast;
	in_slow *= in_slow_k;
	in_fast *= in_fast_k;
	gulp = air_dc.hp(gulp);
	float air = air_ring[0].bp(gulp) * 1.0f + air_ring[1].bp(gulp) * 0.75f + air_ring[2].bp(gulp) * 0.45f;
	air += air_noise.bp(rng.white()) * (throttle_air * (1.0f + std::fabs(gulp) * 1.5f));
	air = air_lp.lp(air) * snd.intake;

	// The block: valve gear, chain, and the knock of a diesel.
	float n = rng.white();
	tick_env *= tick_k;
	float metal = (tick_ring[0].bp(n * tick_env) * 0.9f + tick_ring[1].bp(n * tick_env) * 0.55f) * 0.5f * alive;
	metal += chain.bp(n) * 0.09f * std::min(rpm2 / 3000.0f, 1.6f) * alive;
	float block_sound = 0.0f;
	if (snd.clatter > 0.0f) {
		float hit = knock_soft.lp(knock_hit * 9.0f);
		knock_hit = 0.0f;
		knock_env *= knock_k;
		block_sound = block[0].bp(hit) * 1.0f + block[1].bp(hit) * 0.75f + block[2].bp(hit) * 0.4f;
		block_sound += knock_noise.bp(n) * knock_env * 0.16f * snd.clatter * alive;
	}
	metal = (metal + block_sound) * snd.mech;

	float whistle = 0.0f;
	if (snd.turbo > 0.0f) {
		turbo_phase += turbo_inc;
		turbo_phase -= std::floor(turbo_phase);
		whistle = (std::sin(turbo_phase * TAU) * 0.006f + turbo_band.bp(n) * 0.055f) * turbo_amp;
	}
	if (valve_env > 0.002f) {
		valve_env *= valve_k;
		flutter += 24.0f * dt;
		float chop = 0.72f + 0.28f * std::sin(TAU * flutter);
		whistle += valve_band.bp(rng.white()) * valve_env * chop * valve_level * 0.22f;
	}

	if (starter_amp > 0.001f) {
		starter_phase += dphase * 60.0f;
		starter_phase -= std::floor(starter_phase);
		float churn = 0.65f + 0.35f * std::sin(TAU * since_start * 5.2f);
		float gear = std::sin(starter_phase * TAU) * 0.35f + std::sin(starter_phase * TAU * 2.0f) * 0.14f;
		metal += (gear + starter_band.bp(rng.white()) * 0.55f) * starter_amp * churn * 0.13f;
	}

	// Outside: everything in the open, with one bounce off the ground for each ear.
	float ex_mid = (ex_l + ex_r) * 0.5f;
	ground.write(ex_mid + air * 0.4f);
	float near_engine = front;
	float ex_gain = snd.exhaust * (1.0f - 0.45f * near_engine);
	float air_gain = 0.55f + 0.75f * near_engine, metal_gain = 0.45f + 0.5f * near_engine;
	float soft_metal = metal * metal_gain;
	float ol = ex_l * ex_gain + ground.read(0.0021f * sr) * 0.26f * ex_gain + air * air_gain * 1.05f + soft_metal * 0.9f + whistle * 0.9f;
	float or_ = ex_r * ex_gain + ground.read(0.0034f * sr) * 0.26f * ex_gain + air * air_gain * 0.90f + soft_metal * 1.1f + whistle * 1.1f;

	// Inside: the shell takes the top off, the air in the cabin adds its own boom.
	float il = 0.0f, ir = 0.0f;
	if (inside > 0.001f) {
		float hum = ex_mid * snd.exhaust * 0.8f + air * 0.8f + block_sound * snd.mech * 0.25f;
		float boom = cab_boom.bp(hum) * 0.75f + cab_mid.bp(hum) * 0.4f;
		float through = cab_mech.lp(metal) * (0.55f - 0.35f * snd.insulation);
		il = cab_l.lp(ex_l * snd.exhaust * 0.75f + air * 1.25f) + boom + through + whistle * (0.55f - 0.3f * snd.insulation);
		ir = cab_r.lp(ex_r * snd.exhaust * 0.75f + air * 1.15f) + boom + through + whistle * (0.55f - 0.3f * snd.insulation);
	}
	l = ol + (il - ol) * inside;
	r = or_ + (ir - or_) * inside;
}

void EngineModel::motor(float &l, float &r) {
	float a = 0.0f, b = 0.0f;
	for (int i = 0; i < PARTIALS; i++) {
		ep[i] += ei[i];
		ep[i] -= std::floor(ep[i]);
		ea[i] += (ea_to[i] - ea[i]) * 0.002f;
		float s = std::sin(ep[i] * TAU);
		s = (s + 0.18f * s * s * s) * ea[i];
		a += s * (1.0f - epan[i]);
		b += s * (1.0f + epan[i]);
	}
	float rush = ev_noise.bp(rng.white()) * ev_noise_amp;
	float low = ev_low.bp(rng.white()) * ev_low_amp;
	a += rush + low;
	b += rush * 0.9f + low;
	if (inside > 0.001f) {
		float ia = cab_l.lp(a) * 0.8f + cab_boom.bp(a + b) * 0.25f, ib = cab_r.lp(b) * 0.8f + cab_boom.band * 0.25f;
		a += (ia - a) * inside;
		b += (ib - b) * inside;
	}
	l = a;
	r = b;
}

void EngineModel::render(float *out, int frames) {
	for (int i = 0; i < frames; i++) {
		if (left <= 0) {
			control();
			left = STEP;
		}
		left--;
		dphase += (dphase_to - dphase) * 0.06f;
		level_now += (level_to - level_now) * 0.004f;
		float l = 0.0f, r = 0.0f;
		if (snd.electric) {
			motor(l, r);
		} else {
			combustion(l, r);
		}
		l = out_l.lp(shelf_l.hp(l)) * level_now;
		r = out_r.lp(shelf_r.hp(r)) * level_now;
		out[i * 2] = soft(l);
		out[i * 2 + 1] = soft(r);
	}
}
