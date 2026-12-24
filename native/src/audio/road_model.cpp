#include "road_model.h"

using namespace dsp;

namespace {
// Noise with less and less energy going up, like nearly everything in nature.
inline float pinkish(OnePole &a, OnePole &b, float white) {
	return a.lp(white) * 1.6f + b.lp(white) * 3.2f + white * 0.22f;
}
} // namespace

// --- Tyres ---------------------------------------------------------------

TyreModel::TyreModel(const SynthShared *p_shared, float p_sr, float p_tread, float p_weight, uint32_t p_seed) :
		sr(p_sr), dt(1.0f / p_sr), cdt(STEP / p_sr), tread(p_tread), weight(p_weight), rng(p_seed) {
	shared = p_shared;
	for (Ear &e : ear) {
		e.pink1.set(900.0f, sr);
		e.pink2.set(120.0f, sr);
		e.wall.set(700.0f, 0.65f, sr);
	}
	for (Squeal &q : squeal) {
		q.phase = rng.uni();
		q.phase2 = rng.uni();
	}
	thump_soft.set(260.0f, sr);
	knock.set(340.0f, 1.4f, sr);
	splash.set(900.0f, 0.6f, sr);
}

void TyreModel::control() {
	events([&](int kind, float a, float b) {
		if (kind == THUMP) {
			// A wheel meeting a bump: the tyre thuds and the suspension knocks.
			thump_env = std::min(thump_env * 0.5f + a, 1.2f);
			thump_phase = 0.0f;
			thump_hz = rng.range(58.0f, 78.0f) / std::sqrt(weight);
			thump_pan = b;
			knock_env = std::min(knock_env + a * a * 0.9f, 1.0f);
			knock.set(rng.range(260.0f, 420.0f), 1.3f, sr);
		} else if (kind == SPLASH) {
			splash_env = std::min(splash_env + a, 1.2f);
		}
	});
	const float quick = closing(0.05f, cdt), slow = closing(0.12f, cdt);
	auto follow = [&](float &v, int p, float c) { v += (shared->get(p) - v) * c; };
	follow(speed, SPEED, quick);
	follow(tarmac, TARMAC, quick);
	follow(gravel, GRAVEL, quick);
	follow(grass, GRASS, quick);
	follow(sand, SAND, quick);
	follow(snow, SNOW, quick);
	follow(wet, WET, slow);
	follow(scrape, SCRAPE, quick);
	follow(inside, INSIDE, slow);
	follow(gain, GAIN, slow);
	follow(puddle, PUDDLE, slow);

	float v = clamp(speed / 40.0f, 0.0f, 1.6f);
	float moving = smooth(0.4f, 3.0f, speed);
	// The surface is never the same from one stretch to the next.
	float t0 = texture[0].step(rng, 0.7f + speed * 0.05f, cdt);
	float t1 = texture[1].step(rng, 1.3f + speed * 0.12f, cdt);
	float t2 = texture[2].step(rng, 6.0f + speed * 0.5f, cdt);
	float hard = tarmac * (1.0f - 0.7f * snow);
	float loud = std::pow(v, 1.15f);
	g_rumble = hard * loud * (0.50f + 0.2f * t0 + 0.12f * t2) * (0.9f + 0.25f * weight) + (gravel * 0.75f + grass * 0.55f + sand * 0.45f + snow * 0.4f) * std::pow(v, 0.8f) * (0.8f + 0.45f * t2) * 0.9f;
	g_roar = hard * loud * (0.85f + 0.22f * t1) * (1.0f - 0.25f * wet);
	g_tread = hard * loud * (0.07f + 0.42f * tread) * (1.0f + 0.3f * t0);
	g_hiss = hard * wet * std::pow(v, 0.9f) * (0.34f + 0.10f * t1) + puddle * std::min(v * 1.5f, 1.0f) * 0.5f;
	g_crunch = gravel * moving * std::pow(v, 0.65f) * (0.42f + 0.18f * t2) * (1.0f + 0.8f * scrape);
	g_swish = grass * moving * std::pow(v, 0.8f) * (0.40f + 0.20f * t1) * (1.0f + 0.6f * scrape);
	g_sand = (sand * 0.55f + snow * 0.42f) * moving * std::pow(v, 0.7f) * (0.8f + 0.3f * t1) * (1.0f + 0.6f * scrape);

	float roar_hz = 520.0f + 360.0f * std::min(v, 1.0f) + 60.0f * t0;
	float tread_hz = clamp(speed / lerp(0.030f, 0.058f, tread), 60.0f, 1500.0f);
	for (int i = 0; i < 2; i++) {
		Ear &e = ear[i];
		float skew = i == 0 ? 0.97f : 1.04f;
		e.rumble.set((95.0f + 45.0f * v) * skew / std::sqrt(weight), 0.75f, sr);
		e.roar.set(roar_hz * skew, 0.65f, sr);
		e.tread.set(tread_hz * (i == 0 ? 1.0f : 1.012f), 7.0f, sr);
		e.hiss.set((2300.0f + 900.0f * std::min(v, 1.0f)) * skew, 0.45f, sr);
		e.crunch.set((820.0f + 420.0f * v + 160.0f * t2) * skew, 0.42f, sr);
		e.swish.set((720.0f + 560.0f * v + 160.0f * t1) * skew, 0.45f, sr);
		e.soft_sand.set((420.0f + 420.0f * v) * skew, 0.6f, sr);
		e.wall.set(lerp(1100.0f, 620.0f, inside), 0.65f, sr);
	}

	// Stones, twigs and lumps of snow: many small knocks, each with its own note.
	float per_second = moving * (gravel * (14.0f + 6.5f * speed) + grass * 1.2f * std::min(speed, 20.0f) * 0.4f + snow * (5.0f + 1.6f * speed));
	grain_chance = std::min(per_second * cdt, 0.95f);
	grain_level = clamp(0.25f + speed / 28.0f, 0.0f, 1.0f);
	grain_low = snow > gravel ? 240.0f : 480.0f;
	grain_high = snow > gravel ? 850.0f : 2600.0f;
	if (rng.uni() < grain_chance) {
		Grain &g = grain[next_grain];
		next_grain = (next_grain + 1) % GRAINS;
		float u = rng.uni();
		bool arch = rng.uni() < 0.07f; // one that hits the inside of the wheel arch
		float hz = arch ? rng.range(260.0f, 620.0f) : grain_low * std::pow(grain_high / grain_low, u);
		g.f.set(hz, arch ? 4.0f : 2.2f, sr);
		g.env = grain_level * (arch ? 1.7f : 1.0f) * std::pow(rng.uni(), 2.0f) * 2.2f;
		g.k = std::exp(-dt / (arch ? 0.018f : rng.range(0.0025f, 0.007f)));
		g.pan = rng.white() * 0.8f;
	}

	for (int i = 0; i < 2; i++) {
		Squeal &q = squeal[i];
		float slip = shared->get(i == 0 ? SLIP_FRONT : SLIP_REAR);
		float dry = (1.0f - 0.9f * wet) * (1.0f - snow);
		// It starts as a scrub, then sings, and roars rather than sings when sliding fast.
		float want = smooth(1.6f, 6.0f, slip) * dry;
		q.level += (want - q.level) * closing(want > q.level ? 0.05f : 0.10f, cdt);
		q.press.step(rng, 7.0f, cdt);
		float catching = clamp(0.62f + 0.75f * q.press.y, 0.0f, 1.3f);
		q.pressure += (catching - q.pressure) * closing(0.02f, cdt);
		float wobble = q.pitch.step(rng, 2.6f, cdt) * 0.085f + q.quick.step(rng, 26.0f, cdt) * 0.022f;
		float hz = (i == 0 ? 655.0f : 540.0f) / std::pow(weight, 0.45f) * (1.0f + 0.16f * smooth(2.0f, 12.0f, slip) + wobble);
		q.inc = hz * dt;
		q.inc2 = hz * 1.017f * dt * (1.0f + 0.01f * q.press.y);
		q.ring[0].set(hz, 10.0f, sr);
		q.ring[1].set(hz * 2.01f, 12.0f, sr);
		q.ring[2].set(hz * 3.03f, 11.0f, sr);
		float fast = smooth(6.0f, 16.0f, slip);
		q.g[0] = 1.0f;
		q.g[1] = 0.85f - 0.25f * fast;
		q.g[2] = 0.45f - 0.15f * fast;
		q.scrub.set(780.0f + 25.0f * std::min(slip, 14.0f), 0.55f, sr);
		q.g_scrub = smooth(0.7f, 4.0f, slip) * (0.10f + 0.20f * fast) * (0.4f + 0.6f * dry) * (0.8f + 0.4f * q.press.y);
	}
}

void TyreModel::render(float *out, int frames) {
	const float thump_k = std::exp(-dt / 0.055f), knock_k = std::exp(-dt / 0.022f), splash_k = std::exp(-dt / 0.22f);
	for (int i = 0; i < frames; i++) {
		if (left <= 0) {
			control();
			left = STEP;
		}
		left--;
		float o[2];
		float shared_noise = rng.white();
		for (int c = 0; c < 2; c++) {
			Ear &e = ear[c];
			float w = shared_noise * 0.45f + rng.white() * 0.85f;
			float p = pinkish(e.pink1, e.pink2, w);
			float s = e.rumble.bp(p) * g_rumble * 0.62f;
			s += e.roar.bp(p) * g_roar * 0.75f;
			s += e.tread.bp(p) * g_tread * 0.9f;
			s += e.hiss.bp(w) * g_hiss * 0.42f;
			s += e.crunch.bp(w * 0.35f + p * 0.65f) * g_crunch * 1.1f;
			s += e.swish.bp(w * 0.25f + p * 0.75f) * g_swish * 0.70f;
			s += e.soft_sand.bp(p) * g_sand * 0.8f;
			o[c] = s;
		}
		for (Grain &g : grain) {
			if (g.env > 0.0005f) {
				float s = g.f.bp(rng.white() * g.env) * 0.30f;
				g.env *= g.k;
				o[0] += s * (1.0f - g.pan);
				o[1] += s * (1.0f + g.pan);
			}
		}
		for (int k = 0; k < 2; k++) {
			Squeal &q = squeal[k];
			if (q.level < 0.001f && q.g_scrub < 0.001f) {
				continue;
			}
			q.phase += q.inc;
			q.phase -= std::floor(q.phase);
			q.phase2 += q.inc2;
			q.phase2 -= std::floor(q.phase2);
			float n = rng.white();
			// Stick, stretch, let go: a lopsided wave. Most of the sound is noise caught by the ringing tyre.
			float stick = std::sin(q.phase * TAU + 0.7f * std::sin(q.phase * TAU)) + 0.7f * std::sin(q.phase2 * TAU + 0.5f * std::sin(q.phase2 * TAU));
			q.grip += (n - q.grip) * 0.012f; // the rubber chatters as it slides
			stick *= 1.0f + clamp(q.grip * 7.0f, -0.8f, 1.2f);
			float push = stick * 0.15f + n * 1.0f;
			float tone = q.ring[0].bp(push) * q.g[0] + q.ring[1].bp(push) * q.g[1] + q.ring[2].bp(push) * q.g[2];
			float s = soft(tone * 1.5f) * q.level * q.pressure * 0.42f + q.scrub.bp(n) * q.g_scrub;
			float lean = k == 0 ? 0.12f : -0.12f;
			o[0] += s * (1.0f + lean);
			o[1] += s * (1.0f - lean);
		}
		float thump = 0.0f;
		if (thump_env > 0.0005f) {
			thump_phase += thump_hz * dt * (1.0f + 0.7f * thump_env);
			thump = thump_soft.lp(std::sin(thump_phase * TAU) * thump_env) * 0.75f;
			thump_env *= thump_k;
			thump += knock.bp(rng.white()) * knock_env * 0.30f;
			knock_env *= knock_k;
		}
		if (splash_env > 0.0005f) {
			float s = splash.bp(rng.white()) * splash_env * 0.35f;
			o[0] += s;
			o[1] += s;
			splash_env *= splash_k;
		}
		for (int c = 0; c < 2; c++) {
			float s = o[c];
			// From the driver's seat the road is felt more than heard.
			float muffled = ear[c].wall.lp(s) * 0.95f + s * 0.07f;
			s += (muffled - s) * inside;
			s += thump * (0.55f + 0.45f * inside) * (c == 0 ? 1.0f - 0.35f * thump_pan : 1.0f + 0.35f * thump_pan);
			out[i * 2 + c] = soft(s * gain);
		}
	}
}

// --- Wind ----------------------------------------------------------------

WindModel::WindModel(const SynthShared *p_shared, float p_sr, float p_sleek, uint32_t p_seed) :
		sr(p_sr), dt(1.0f / p_sr), cdt(STEP / p_sr), sleek(p_sleek), rng(p_seed) {
	shared = p_shared;
	for (Ear &e : ear) {
		e.pink1.set(900.0f, sr);
		e.pink2.set(120.0f, sr);
	}
}

void WindModel::control() {
	const float c = closing(0.15f, cdt);
	speed += (shared->get(SPEED) - speed) * c;
	storm += (shared->get(STORM) - storm) * closing(0.8f, cdt);
	inside += (shared->get(INSIDE) - inside) * c;
	gain += (shared->get(GAIN) - gain) * c;
	float v = clamp(speed / 50.0f, 0.0f, 1.6f);
	float power = std::pow(v, 1.9f) * lerp(1.25f, 0.8f, sleek);
	float slow_gust = slow.step(rng, 0.35f, cdt);
	float hp = howl_pitch.step(rng, 0.5f, cdt);
	for (int i = 0; i < 2; i++) {
		Ear &e = ear[i];
		float gust = e.gust.step(rng, 1.4f + v * 2.0f, cdt);
		float flutter = e.flutter.step(rng, 11.0f, cdt);
		float swell = 1.0f + (0.18f + 0.5f * storm) * gust + 0.25f * storm * slow_gust;
		e.g_buffet = power * (0.55f + 0.35f * flutter * (0.4f + 0.6f * storm)) * swell + storm * storm * 0.30f * std::max(0.1f, 0.6f + gust);
		e.g_rush = power * 0.62f * swell;
		e.g_air = power * std::min(v, 1.0f) * 0.20f * swell;
		e.g_howl = storm * std::max(0.0f, 0.35f + 0.65f * slow_gust) * 0.16f;
		e.buffet.set(75.0f + 40.0f * v, 0.7f, sr);
		e.rush.set((330.0f + 420.0f * v) * (1.0f + 0.10f * gust) * (i == 0 ? 0.96f : 1.04f), 0.55f, sr);
		e.air.set(1700.0f + 900.0f * v, 0.5f, sr);
		e.howl.set((330.0f + 90.0f * hp) * (i == 0 ? 1.0f : 1.06f), 5.0f, sr);
		e.wall.set(lerp(3200.0f, 750.0f, inside), 0.6f, sr);
	}
}

void WindModel::render(float *out, int frames) {
	for (int i = 0; i < frames; i++) {
		if (left <= 0) {
			control();
			left = STEP;
		}
		left--;
		float both = rng.white();
		for (int c = 0; c < 2; c++) {
			Ear &e = ear[c];
			float w = both * 0.35f + rng.white() * 0.9f;
			float p = pinkish(e.pink1, e.pink2, w);
			float s = e.buffet.bp(p) * e.g_buffet * 0.55f + e.rush.bp(p) * e.g_rush * 0.62f + e.air.bp(w) * e.g_air * 0.35f + e.howl.bp(p) * e.g_howl;
			float muffled = e.wall.lp(s) * 0.62f;
			s = e.wall.low * (1.0f - inside) + muffled * inside;
			out[i * 2 + c] = soft(s * gain);
		}
	}
}

// --- Rain ----------------------------------------------------------------

RainModel::RainModel(const SynthShared *p_shared, float p_sr, uint32_t p_seed) :
		sr(p_sr), dt(1.0f / p_sr), cdt(STEP / p_sr), rng(p_seed) {
	shared = p_shared;
}

void RainModel::control() {
	const float c = closing(0.25f, cdt);
	amount += (shared->get(AMOUNT) - amount) * c;
	inside += (shared->get(INSIDE) - inside) * closing(0.12f, cdt);
	speed += (shared->get(SPEED) - speed) * c;
	gain += (shared->get(GAIN) - gain) * c;
	float swell = 1.0f + 0.14f * shower.step(rng, 0.5f, cdt);
	g_hiss = std::pow(amount, 1.2f) * lerp(0.30f, 0.05f, inside) * swell;
	g_low = amount * lerp(0.10f, 0.32f, inside) * swell;
	g_drop = std::sqrt(amount) * lerp(0.30f, 0.62f, inside);
	// On the roof you hear single drops; driving fast throws more of them at the glass.
	chance = amount * lerp(90.0f, 170.0f + 4.0f * std::min(speed, 40.0f), inside) * cdt;
	for (int i = 0; i < 2; i++) {
		Ear &e = ear[i];
		e.hiss.set(i == 0 ? 2500.0f : 2900.0f, 0.35f, sr);
		e.top.set(6500.0f, sr);
		e.low.set(lerp(620.0f, 330.0f, inside) * (i == 0 ? 1.0f : 1.08f), 0.55f, sr);
	}
	if (rng.uni() < chance) {
		Drop &d = drop[next_drop];
		next_drop = (next_drop + 1) % DROPS;
		// Outside: small splashes. Inside: the roof panel answers with a dull knock.
		float hz = inside > 0.5f ? rng.range(240.0f, 900.0f) : rng.range(900.0f, 3400.0f);
		float size = std::pow(rng.uni(), 3.0f);
		d.f.set(hz * (1.2f - 0.5f * size), inside > 0.5f ? 3.0f : 1.6f, sr);
		d.env = 0.25f + 1.5f * size;
		d.k = std::exp(-dt / (inside > 0.5f ? rng.range(0.004f, 0.011f) : rng.range(0.002f, 0.006f)));
		d.pan = rng.white();
	}
}

void RainModel::render(float *out, int frames) {
	for (int i = 0; i < frames; i++) {
		if (left <= 0) {
			control();
			left = STEP;
		}
		left--;
		float o[2];
		for (int c = 0; c < 2; c++) {
			Ear &e = ear[c];
			float w = rng.white();
			o[c] = e.top.lp(e.hiss.bp(w)) * g_hiss * 0.5f + e.low.bp(w) * g_low * 0.7f;
		}
		for (Drop &d : drop) {
			if (d.env > 0.0005f) {
				float s = d.f.bp(rng.white() * d.env) * g_drop * 0.42f;
				d.env *= d.k;
				o[0] += s * (1.0f - 0.8f * d.pan);
				o[1] += s * (1.0f + 0.8f * d.pan);
			}
		}
		out[i * 2] = soft(o[0] * gain);
		out[i * 2 + 1] = soft(o[1] * gain);
	}
}
