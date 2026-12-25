// Every movement the people know, written as rules rather than recordings: where each foot meets the ground and for how
// long, how the hips ride over it, and how the trunk and arms answer. Angles in degrees, lengths in leg lengths.
#include "people_rig.h"

#include <algorithm>
#include <cmath>
#include <initializer_list>

namespace people {

static constexpr float TAU = 6.2831853f;

static float cyc(float p) { return std::cos(TAU * p); }
static float smooth(float a, float b, float x) {
	const float t = std::clamp((x - a) / (b - a), 0.0f, 1.0f);
	return t * t * (3.0f - 2.0f * t);
}

struct Key {
	float t, v;
};

// A smooth curve through keys that never overshoots them. With loop, it closes on itself after 1.
static float curve(std::initializer_list<Key> keys, float t, bool loop = false) {
	const Key *k = keys.begin();
	const int n = (int)keys.size();
	auto at = [&](int i) -> Key {
		if (i >= 0 && i < n) {
			return k[i];
		}
		if (loop) {
			const int w = i < 0 ? -1 : 1;
			Key q = k[(i % n + n) % n];
			q.t += (float)w;
			return q;
		}
		return i < 0 ? k[0] : k[n - 1];
	};
	int i = -1;
	while (i + 1 < n && k[i + 1].t <= t) {
		i++;
	}
	const Key a = at(i), b = at(i + 1);
	if (b.t - a.t < 1e-6f) {
		return a.v;
	}
	const Key z = at(i - 1), c = at(i + 2);
	auto slope = [](const Key &p, const Key &q, const Key &r) {
		const float d0 = q.t - p.t > 1e-6f ? (q.v - p.v) / (q.t - p.t) : 0.0f;
		const float d1 = r.t - q.t > 1e-6f ? (r.v - q.v) / (r.t - q.t) : 0.0f;
		return d0 * d1 <= 0.0f ? 0.0f : 2.0f * d0 * d1 / (d0 + d1);
	};
	const float h = b.t - a.t, u = (t - a.t) / h;
	const float ma = slope(z, a, b) * h, mb = slope(a, b, c) * h;
	const float u2 = u * u, u3 = u2 * u;
	return a.v * (2 * u3 - 3 * u2 + 1) + ma * (u3 - 2 * u2 + u) + b.v * (-2 * u3 + 3 * u2) + mb * (u3 - u2);
}

// --- Joints by their everyday names. s: 0 left, 1 right ---

static void shoulder(Pose &p, int s, float forward, float out, float inward) {
	const float k = s ? 1.0f : -1.0f;
	p.rot[UARM_L + s * ARM] = rx(forward) * rz(k * out) * ry(k * inward);
}
static void elbow(Pose &p, int s, float bend) { p.rot[FARM_L + s * ARM] = rx(bend); }
// palm: 0 faces the thigh, 90 faces back or down. curl: towards the palm. up: thumb side towards the forearm.
static void wrist(Pose &p, int s, float palm, float curl, float up) {
	const float k = s ? 1.0f : -1.0f;
	p.rot[HAND_L + s * ARM] = ry(k * palm) * rz(-k * curl) * rx(up);
}
static void fingers(Pose &p, int s, float base, float tips, float thumb_in, float thumb_curl) {
	const float k = s ? 1.0f : -1.0f;
	p.rot[FING_L + s * ARM] = rz(-k * base);
	p.rot[TIPS_L + s * ARM] = rz(-k * tips);
	p.rot[THUMB_L + s * ARM] = rz(-k * thumb_curl) * rx(-thumb_in);
}
static void collar(Pose &p, int s, float up, float forward) {
	const float k = s ? 1.0f : -1.0f;
	p.rot[CLAV_L + s * ARM] = rz(k * up) * ry(k * forward);
}
// Bends the whole trunk: forward, to the right, and turned to the left.
static void trunk(Pose &p, float forward, float side, float turn) {
	p.rot[SPINE1] = ry(turn * 0.3f) * rz(-side * 0.35f) * rx(-forward * 0.3f);
	p.rot[SPINE2] = ry(turn * 0.35f) * rz(-side * 0.35f) * rx(-forward * 0.4f);
	p.rot[CHEST] = ry(turn * 0.35f) * rz(-side * 0.3f) * rx(-forward * 0.3f);
}
static void head(Pose &p, float down, float side, float turn) {
	p.rot[NECK] = ry(turn * 0.4f) * rz(-side * 0.5f) * rx(-down * 0.5f);
	p.rot[HEAD] = ry(turn * 0.6f) * rz(-side * 0.5f) * rx(-down * 0.5f);
}
static void relaxed_hands(Pose &p) {
	for (int s = 0; s < 2; s++) {
		// The thumb lies along the forefinger, and the back of the hand looks outward.
		wrist(p, s, 15.0f, 8.0f, 0.0f);
		fingers(p, s, 32.0f, 38.0f, 24.0f, 18.0f);
	}
}
static void feet(Pose &p, int s, float x, float z, float out) {
	const float k = s ? 1.0f : -1.0f;
	p.ball[s] = Vector3(k * x, 0.0f, z);
	p.foot[s] = ry(-k * out);
}
// A foot standing on its ball with the heel up.
static void heel_up(Pose &p, int s, float deg) {
	p.foot[s] = p.foot[s] * rx(-deg);
	p.rot[TOE_L + s * LEG] = rx(deg);
}

// --- Walking and running ---

struct Gait {
	float seconds, stride, duty;
	float ahead; // how far before the hips the foot lands
	float strike, push; // foot angle on landing and on leaving
	float width, toe_out;
	float low, bob, sway, yaw, list;
	float lean, stoop, twist;
	float arm, arm_mid, out, bend, bend_more;
	float head_down;
	float lift = 0.0f; // extra height of the swinging foot, for running
	bool run = false;
	float wobble = 0.0f; // unevenness, for the old
};

static Pose step(const Gait &g, float t) {
	Pose p;
	for (int s = 0; s < 2; s++) {
		const float k = s ? 1.0f : -1.0f;
		float q = t + (s ? 0.5f : 0.0f);
		q -= std::floor(q);
		const float d = g.duty;
		const float w = (q - d) / (1.0f - d); // through the swing
		float pitch, z, y, toe;
		if (q < d) {
			const float u = q / d;
			if (g.run) {
				pitch = u < 0.5f ? g.strike * (1.0f - smooth(0.0f, 0.22f, u)) : -g.push * std::pow(smooth(0.5f, 1.06f, u), 1.1f);
			} else {
				pitch = u < 0.5f ? g.strike * (1.0f - smooth(0.0f, 0.17f, u)) : -g.push * curve({ { 0.5f, 0.0f }, { 0.64f, 0.05f }, { 0.8f, 0.31f }, { 0.92f, 0.72f }, { 1.0f, 1.0f } }, u);
			}
			z = -g.ahead + g.stride * q;
			y = 0.0f;
			toe = pitch < 0.0f ? -pitch : 0.0f;
			if (pitch > 0.0f) {
				y = 0.21f * std::sin(pitch * 0.0174533f);
				z += 0.21f * (1.0f - std::cos(pitch * 0.0174533f));
			}
		} else {
			const float a = -g.ahead + g.stride * d, b = -g.ahead + 0.21f * (1.0f - std::cos(g.strike * 0.0174533f));
			const float m = g.stride * (1.0f - d);
			const float w2 = w * w, w3 = w2 * w;
			z = a * (2 * w3 - 3 * w2 + 1) + m * 0.85f * (w3 - 2 * w2 + w) + b * (-2 * w3 + 3 * w2) + m * 0.55f * (w3 - w2);
			const float end = 0.21f * std::sin(g.strike * 0.0174533f);
			if (g.run) {
				y = curve({ { 0.0f, 0.0f }, { 0.2f, 0.16f + g.lift * 0.5f }, { 0.42f, 0.16f + g.lift }, { 0.7f, 0.1f + g.lift * 0.4f }, { 0.9f, 0.05f }, { 1.0f, end } }, w);
				pitch = curve({ { 0.0f, -g.push }, { 0.2f, -g.push - 22.0f }, { 0.45f, -g.push - 8.0f }, { 0.72f, -12.0f }, { 0.9f, g.strike + 4.0f }, { 1.0f, g.strike } }, w);
			} else {
				y = curve({ { 0.0f, 0.0f }, { 0.22f, 0.062f }, { 0.5f, 0.046f }, { 0.78f, 0.05f }, { 1.0f, end } }, w) + g.lift * std::sin(w * 3.14159f);
				pitch = curve({ { 0.0f, -g.push }, { 0.12f, -g.push * 1.04f }, { 0.5f, -g.push * 0.24f }, { 0.78f, g.strike * 0.75f }, { 0.9f, g.strike * 1.08f }, { 1.0f, g.strike } }, w);
			}
			toe = std::max(0.0f, g.push * (1.0f - smooth(0.0f, 0.3f, w)));
		}
		const float swing_in = q > d ? std::sin(w * 3.14159f) * 0.012f : 0.0f; // the passing foot comes close by the other
		p.ball[s] = Vector3(k * (g.width - swing_in), y, z);
		p.foot[s] = ry(-k * (g.toe_out + (q > d ? 3.0f * std::sin(w * 3.14159f) : 0.0f))) * rx(pitch);
		p.rot[TOE_L + s * LEG] = rx(toe);
	}
	const float side = std::sin(TAU * (t - 0.06f));
	const float turn = cyc(t - 0.01f);
	const float mid = g.run ? g.duty * 0.5f : 0.02f;
	p.root = Vector3(-g.sway * side, -g.low - g.bob * cyc(2.0f * (t - mid)) + g.wobble * 0.006f * cyc(t), 0.008f * cyc(2.0f * (t - 0.12f)));
	p.rot[PELVIS] = ry(-g.yaw * turn) * rz(-g.list * std::sin(TAU * (t - 0.02f))) * rx(-g.lean * 0.4f - 2.0f);
	const float chest_turn = (g.yaw + g.twist) * cyc(t - 0.03f);
	const float nod = cyc(2.0f * (t - 0.08f));
	trunk(p, g.lean * 0.6f + g.stoop + 1.1f * nod, -g.list * 0.95f * std::sin(TAU * (t - 0.05f)) + g.wobble * side, chest_turn);
	head(p, g.head_down - (g.lean + g.stoop) * 0.85f - 0.9f * nod, g.wobble * -0.5f * side, -g.twist * cyc(t - 0.03f));
	for (int s = 0; s < 2; s++) {
		const float k = s ? -1.0f : 1.0f; // the arm goes with the other leg
		const float swing = -k * cyc(t - 0.035f);
		const float late = -k * cyc(t - 0.09f);
		shoulder(p, s, g.arm_mid + g.arm * swing * (swing > 0.0f ? 0.92f : 1.08f), g.out + 1.2f * swing, 6.0f + 5.0f * swing);
		elbow(p, s, g.bend + g.bend_more * (0.5f + 0.5f * late));
		wrist(p, s, g.run ? 8.0f : 18.0f - 6.0f * late, g.run ? 4.0f : 7.0f + 3.0f * late, 3.0f * late);
		if (g.run) {
			fingers(p, s, 48.0f, 62.0f, 14.0f, 20.0f);
		} else {
			fingers(p, s, 32.0f + 3.0f * late, 38.0f, 24.0f, 18.0f);
		}
		collar(p, s, 0.6f * nod, 2.5f * swing);
	}
	return p;
}

static Clip walk(const Gait &g, int frames) {
	Clip c;
	c.seconds = g.seconds;
	c.stride = g.stride;
	for (int i = 0; i < frames; i++) {
		c.frames.push_back(step(g, (float)i / frames));
	}
	return c;
}

// --- Standing and sitting ---

struct Stance {
	float width = 0.115f, out_l = 9.0f, out_r = 11.0f, ahead_l = 0.0f, ahead_r = 0.0f;
	float low = 0.012f, shift = 0.0f, list = 0.0f, stoop = 1.5f, knee = 0.0f;
	float out = 7.0f, bend = 13.0f, head = 2.0f;
};

static Clip standing(const Stance &a, float seconds, float look) {
	Clip c;
	c.seconds = seconds;
	const int n = (int)(seconds * 12.0f);
	for (int i = 0; i < n; i++) {
		const float t = (float)i / n;
		Pose p;
		const float breath = cyc(t * std::round(seconds / 3.6f));
		const float slow = std::sin(TAU * t), slow2 = std::sin(TAU * 2.0f * t + 1.0f), slow3 = std::sin(TAU * 3.0f * t + 2.2f);
		const float sway = 0.010f * slow + 0.005f * slow2;
		feet(p, 0, a.width, -a.ahead_l, a.out_l);
		feet(p, 1, a.width, -a.ahead_r, a.out_r);
		p.knee_out[0] = p.knee_out[1] = a.knee;
		p.root = Vector3(a.shift + sway, -a.low - 0.002f * slow2, 0.006f * slow3);
		p.rot[PELVIS] = rz(a.list + 0.6f * slow) * ry(1.5f * slow2) * rx(-1.0f);
		trunk(p, a.stoop + 0.8f * breath + 0.5f * slow3, a.list * 0.95f + 0.6f * slow, -1.0f * slow2);
		head(p, a.head - a.stoop * 0.7f - 0.6f * breath + 1.2f * slow3, -0.8f * slow + a.list * 0.15f, look * (curve({ { 0.0f, 0.0f }, { 0.12f, 0.0f }, { 0.2f, 1.0f }, { 0.42f, 0.9f }, { 0.52f, -0.75f }, { 0.76f, -0.9f }, { 0.86f, 0.0f }, { 1.0f, 0.0f } }, t)) + 2.0f * slow2);
		for (int s = 0; s < 2; s++) {
			const float k = s ? 1.0f : -1.0f;
			shoulder(p, s, 1.0f + 1.0f * slow3 * k - a.stoop * 0.3f, a.out + 0.5f * breath, 9.0f);
			elbow(p, s, a.bend + 1.5f * slow2 * k);
			collar(p, s, 0.9f * breath - 0.5f, 1.0f);
		}
		relaxed_hands(p);
		c.frames.push_back(p);
	}
	return c;
}

static Clip sitting(float height, float forward, float tilt, float knees, float feet_pitch) {
	Clip c;
	c.seconds = 9.0f;
	const int n = 100;
	for (int i = 0; i < n; i++) {
		const float t = (float)i / n;
		const float breath = cyc(t * 2.0f), slow = std::sin(TAU * t), slow2 = std::sin(TAU * 2.0f * t + 1.0f);
		Pose p;
		feet(p, 0, knees, -forward - 0.02f, 7.0f);
		feet(p, 1, knees, -forward + 0.03f, 9.0f);
		if (feet_pitch != 0.0f) {
			for (int s = 0; s < 2; s++) {
				p.foot[s] = p.foot[s] * rx(feet_pitch);
			}
		}
		p.root = Vector3(0.0f, height, 0.0f);
		p.rot[PELVIS] = rx(tilt) * rz(0.3f * slow);
		trunk(p, tilt * 0.55f + 4.0f + 0.7f * breath, 0.8f * slow, 1.2f * slow2);
		head(p, -tilt * 0.35f - 2.0f - 0.6f * breath, -0.6f * slow, 3.0f * slow2);
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, 16.0f + 0.6f * breath, 8.0f, 14.0f);
			elbow(p, s, 62.0f);
			wrist(p, s, 66.0f, 2.0f, 0.0f);
			fingers(p, s, 12.0f, 22.0f, 2.0f, 6.0f);
			collar(p, s, 0.8f * breath, 0.0f);
		}
		c.frames.push_back(p);
	}
	return c;
}

// A fright: shoulders up, hands up, weight thrown back, then settling.
static Clip startle() {
	Clip c;
	c.seconds = 1.5f;
	c.loop = false;
	for (int i = 0; i < 46; i++) {
		const float t = i / 45.0f * 1.5f;
		const float a = curve({ { 0.0f, 0.0f }, { 0.12f, 1.0f }, { 0.45f, 0.85f }, { 1.5f, 0.0f } }, t);
		Pose p;
		feet(p, 0, 0.115f, 0.16f * smooth(0.05f, 0.3f, t) * 0.0f, 9.0f);
		feet(p, 1, 0.115f, 0.0f, 11.0f);
		p.root = Vector3(0.0f, -0.012f - 0.075f * a, 0.055f * a);
		p.rot[PELVIS] = rx(5.0f * a);
		trunk(p, -4.0f * a + 1.5f, 0.0f, 0.0f);
		head(p, 5.0f * a, 0.0f, 0.0f);
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, 40.0f * a + 1.0f, 7.0f + 20.0f * a, 9.0f + 22.0f * a);
			elbow(p, s, 13.0f + 92.0f * a);
			wrist(p, s, 28.0f + 40.0f * a, 6.0f - 32.0f * a, 0.0f);
			fingers(p, s, 22.0f - 16.0f * a, 26.0f - 14.0f * a, 6.0f - 20.0f * a, 8.0f);
			collar(p, s, 15.0f * a, 4.0f * a);
		}
		c.frames.push_back(p);
	}
	return c;
}

// A leap to the right (the game mirrors where the body goes by turning it): down, off, over and landing.
static Clip leap() {
	Clip c;
	c.seconds = 0.95f;
	c.loop = false;
	for (int i = 0; i < 40; i++) {
		const float t = i / 39.0f;
		Pose p;
		const float down = curve({ { 0.0f, 0.0f }, { 0.14f, 1.0f }, { 0.3f, 0.0f }, { 0.58f, 0.0f }, { 0.72f, 1.2f }, { 1.0f, 0.1f } }, t);
		const float air = curve({ { 0.0f, 0.0f }, { 0.2f, 0.0f }, { 0.42f, 1.0f }, { 0.62f, 0.0f }, { 1.0f, 0.0f } }, t);
		const float arms = curve({ { 0.0f, 0.0f }, { 0.12f, 0.4f }, { 0.4f, 1.0f }, { 0.7f, 0.7f }, { 1.0f, 0.1f } }, t);
		feet(p, 0, 0.14f, 0.30f * curve({ { 0.0f, 0.0f }, { 0.25f, 0.6f }, { 0.4f, 1.0f }, { 0.75f, 0.3f }, { 1.0f, 0.1f } }, t), 9.0f);
		feet(p, 1, 0.14f, -0.26f * curve({ { 0.0f, 0.0f }, { 0.2f, 0.4f }, { 0.4f, 1.0f }, { 0.7f, 0.9f }, { 1.0f, 0.1f } }, t), 11.0f);
		p.ball[0].y = 0.22f * air;
		p.ball[1].y = 0.17f * air;
		p.foot[0] = p.foot[0] * rx(-46.0f * curve({ { 0.0f, 0.0f }, { 0.25f, 0.8f }, { 0.4f, 1.0f }, { 0.62f, 0.3f }, { 0.8f, 0.0f }, { 1.0f, 0.0f } }, t));
		p.root = Vector3(0.0f, -0.02f - 0.15f * down + 0.10f * air, 0.0f);
		p.rot[PELVIS] = rx(-10.0f * down - 6.0f * arms);
		trunk(p, 9.0f * down + 6.0f * arms, 0.0f, 6.0f * arms);
		head(p, -8.0f * arms, 0.0f, -4.0f * arms);
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, (s ? 46.0f : 20.0f) * arms, 8.0f + (s ? 26.0f : 48.0f) * arms, 9.0f);
			elbow(p, s, 14.0f + 44.0f * arms);
			wrist(p, s, 30.0f, 6.0f - 22.0f * arms, 0.0f);
			fingers(p, s, 14.0f, 14.0f, -8.0f, 6.0f);
			collar(p, s, 9.0f * arms, 0.0f);
		}
		c.frames.push_back(p);
	}
	return c;
}

// A step to one side and back to standing: k is -1 to the left, 1 to the right. The body moves over by 0.55 legs.
static Clip side_step(float k) {
	Clip c;
	c.seconds = 0.62f;
	c.loop = false;
	const int lead = k > 0.0f ? 1 : 0;
	for (int i = 0; i < 26; i++) {
		const float t = i / 25.0f;
		const float over = 0.55f * smooth(0.0f, 1.0f, t); // how far the body has come
		const float go = 0.55f * smooth(0.02f, 0.5f, t), follow = 0.55f * smooth(0.45f, 0.98f, t);
		Pose p;
		feet(p, 0, 0.115f, 0.0f, 9.0f);
		feet(p, 1, 0.115f, 0.0f, 11.0f);
		p.ball[lead].x += k * (go - over);
		p.ball[1 - lead].x += k * (follow - over);
		p.ball[lead].y = 0.08f * std::sin(3.14159f * std::clamp((t - 0.02f) / 0.48f, 0.0f, 1.0f));
		p.ball[1 - lead].y = 0.07f * std::sin(3.14159f * std::clamp((t - 0.45f) / 0.53f, 0.0f, 1.0f));
		p.root = Vector3(0.0f, -0.03f - 0.05f * std::sin(3.14159f * t), 0.0f);
		p.rot[PELVIS] = rz(-k * 4.0f * std::sin(3.14159f * t));
		trunk(p, 4.0f, k * 3.0f * std::sin(3.14159f * t), 0.0f);
		const float a = std::sin(3.14159f * t);
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, 8.0f * a, 8.0f + 16.0f * a, 9.0f);
			elbow(p, s, 14.0f + 26.0f * a);
		}
		relaxed_hands(p);
		c.frames.push_back(p);
	}
	return c;
}

// --- Over the top: arms and head doing something else ---

static const int BOTH_ARMS[] = { CLAV_L, UARM_L, FARM_L, HAND_L, FING_L, TIPS_L, THUMB_L, CLAV_R, UARM_R, FARM_R, HAND_R, FING_R, TIPS_R, THUMB_R };

static void take_arm(Over &o, int s, float share = 1.0f) {
	for (int k = 0; k < 7; k++) {
		o.share[BOTH_ARMS[k + s * 7]] = share;
	}
}

template <typename F>
static Over over(float seconds, int frames, F make, bool loop = true) {
	Over o;
	o.seconds = seconds;
	o.loop = loop;
	for (int i = 0; i < frames; i++) {
		Pose p;
		make(p, (float)i / (loop ? frames : std::max(frames - 1, 1)));
		o.frames.push_back(p);
	}
	return o;
}

Library::Library() {
	//                      seconds stride duty  ahead strike push width toe  low    bob     sway   yaw  list lean stoop twist arm  mid  out  bend more head
	clips[C_WALK_SLOW] = walk({ 1.24f, 1.32f, 0.645f, 0.345f, 15.0f, 48.0f, 0.075f, 8.0f, 0.042f, 0.015f, 0.026f, 3.5f, 3.2f, 1.0f, 2.0f, 3.0f, 12.0f, -1.0f, 7.0f, 13.0f, 9.0f, 5.0f }, 48);
	clips[C_WALK] = walk({ 1.06f, 1.66f, 0.62f, 0.415f, 21.0f, 56.0f, 0.068f, 7.0f, 0.056f, 0.021f, 0.023f, 5.0f, 4.0f, 2.0f, 1.0f, 4.5f, 20.0f, -2.0f, 7.0f, 14.0f, 17.0f, 3.0f }, 48);
	clips[C_WALK_FAST] = walk({ 0.93f, 1.94f, 0.6f, 0.475f, 25.0f, 60.0f, 0.06f, 6.0f, 0.074f, 0.026f, 0.02f, 7.5f, 4.6f, 4.0f, 1.0f, 6.0f, 27.0f, -2.0f, 7.5f, 19.0f, 24.0f, 2.0f }, 48);
	clips[C_WALK_F] = walk({ 1.02f, 1.6f, 0.62f, 0.4f, 20.0f, 58.0f, 0.045f, 5.0f, 0.052f, 0.02f, 0.021f, 6.0f, 5.6f, 1.0f, 0.0f, 4.0f, 19.0f, -4.0f, 9.0f, 15.0f, 13.0f, 1.0f }, 48);
	clips[C_WALK_F_FAST] = walk({ 0.89f, 1.88f, 0.6f, 0.46f, 24.0f, 62.0f, 0.042f, 5.0f, 0.07f, 0.024f, 0.018f, 8.0f, 6.2f, 3.0f, 0.0f, 5.5f, 25.0f, -4.0f, 9.0f, 20.0f, 20.0f, 1.0f }, 48);
	clips[C_WALK_OLD] = walk({ 1.18f, 0.98f, 0.69f, 0.27f, 7.0f, 30.0f, 0.095f, 14.0f, 0.05f, 0.009f, 0.032f, 3.0f, 2.6f, 4.0f, 15.0f, 2.0f, 8.0f, 4.0f, 9.0f, 26.0f, 6.0f, 7.0f, 0.0f, false, 1.0f }, 48);
	clips[C_WALK_CHILD] = walk({ 0.78f, 1.72f, 0.6f, 0.42f, 17.0f, 56.0f, 0.075f, 5.0f, 0.06f, 0.03f, 0.024f, 6.0f, 4.0f, 2.0f, 0.0f, 6.0f, 27.0f, 0.0f, 11.0f, 16.0f, 22.0f, 0.0f }, 40);
	clips[C_JOG] = walk({ 0.72f, 2.35f, 0.38f, 0.30f, 9.0f, 52.0f, 0.04f, 5.0f, 0.085f, 0.04f, 0.012f, 7.0f, 4.0f, 7.0f, 2.0f, 9.0f, 30.0f, -6.0f, 9.0f, 82.0f, 16.0f, 2.0f, 0.07f, true }, 40);
	clips[C_RUN] = walk({ 0.62f, 3.5f, 0.30f, 0.33f, 6.0f, 58.0f, 0.03f, 4.0f, 0.1f, 0.045f, 0.01f, 9.0f, 4.0f, 11.0f, 2.0f, 11.0f, 46.0f, -4.0f, 10.0f, 88.0f, 22.0f, 2.0f, 0.18f, true }, 40);

	Stance a;
	clips[C_STAND] = standing(a, 8.0f, 0.0f);
	a.width = 0.085f;
	a.out = 9.0f;
	a.shift = -0.035f;
	a.list = -2.6f;
	a.ahead_r = 0.07f;
	a.out_r = 20.0f;
	a.low = 0.02f;
	a.stoop = 0.5f;
	clips[C_STAND_F] = standing(a, 9.0f, 0.0f);
	Stance o;
	o.width = 0.12f;
	o.low = 0.05f;
	o.stoop = 15.0f;
	o.head = 6.0f;
	o.bend = 26.0f;
	o.out = 9.0f;
	clips[C_STAND_OLD] = standing(o, 9.0f, 0.0f);
	Stance b;
	b.width = 0.13f;
	b.shift = 0.062f;
	b.list = 4.2f;
	b.ahead_l = 0.10f;
	b.out_l = 24.0f;
	b.low = 0.026f;
	b.knee = 0.12f;
	clips[C_SHIFT] = standing(b, 10.0f, 0.0f);
	Stance l;
	clips[C_LOOK] = standing(l, 7.0f, 48.0f);
	clips[C_SIT] = sitting(-0.475f, 0.47f, 12.0f, 0.11f, 0.0f);
	clips[C_SIT_CAR] = sitting(-0.70f, 0.72f, 24.0f, 0.10f, 22.0f);
	clips[C_SIT_BUS] = sitting(-0.47f, 0.44f, 10.0f, 0.10f, 0.0f);
	clips[C_STARTLE] = startle();
	clips[C_JUMP] = leap();
	clips[C_STEP_SIDE_L] = side_step(-1.0f);
	clips[C_STEP_SIDE_R] = side_step(1.0f);
	{
		Clip c;
		Pose p;
		feet(p, 0, 0.13f, -0.12f, 10.0f);
		feet(p, 1, 0.13f, 0.14f, 10.0f);
		heel_up(p, 1, 40.0f);
		p.root = Vector3(0.0f, -0.38f, 0.02f);
		p.rot[PELVIS] = rx(-24.0f);
		trunk(p, 22.0f, 0.0f, 0.0f);
		head(p, -18.0f, 0.0f, 0.0f);
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, 40.0f, 8.0f, 8.0f);
			elbow(p, s, 40.0f);
		}
		relaxed_hands(p);
		c.frames.push_back(p);
		clips[C_CROUCH] = c;
	}

	overs[O_NONE].frames.resize(1);
	overs[O_PHONE_EAR] = over(6.0f, 36, [](Pose &p, float t) {
		const float w = std::sin(TAU * t), w2 = std::sin(TAU * 2.0f * t);
		// Worked out so that the palm lies along the cheek, the elbow at the height of the chest.
		shoulder(p, 1, 74.0f + 1.0f * w, 1.0f, 25.0f);
		elbow(p, 1, 141.0f);
		wrist(p, 1, 3.0f, -3.0f, -11.0f);
		fingers(p, 1, 30.0f, 38.0f, 4.0f, 12.0f);
		collar(p, 1, 1.0f, -5.0f);
		head(p, 3.0f + 2.5f * w2, 6.0f, 4.0f * w);
	});
	take_arm(overs[O_PHONE_EAR], 1);
	overs[O_PHONE_EAR].share[HEAD] = overs[O_PHONE_EAR].share[NECK] = 0.7f;
	overs[O_PHONE_READ] = over(7.0f, 40, [](Pose &p, float t) {
		const float w = std::sin(TAU * t), tap = std::max(0.0f, std::sin(TAU * 7.0f * t)) * (w > 0.0f ? 1.0f : 0.0f);
		shoulder(p, 1, 24.0f, 5.0f, 34.0f);
		elbow(p, 1, 96.0f + 1.5f * w);
		wrist(p, 1, -52.0f, 10.0f, 4.0f);
		fingers(p, 1, 26.0f, 38.0f, -4.0f, 16.0f + 14.0f * tap);
		collar(p, 1, 1.0f, 3.0f);
		head(p, 27.0f + 1.5f * w, 0.0f, -3.0f);
		trunk(p, 5.0f, 0.0f, 0.0f);
	});
	take_arm(overs[O_PHONE_READ], 1);
	overs[O_PHONE_READ].share[HEAD] = overs[O_PHONE_READ].share[NECK] = 0.95f;
	overs[O_PHONE_READ].share[CHEST] = 0.5f;
	overs[O_UMBRELLA] = over(4.0f, 24, [](Pose &p, float t) {
		const float w = std::sin(TAU * t);
		shoulder(p, 1, 18.0f + 1.0f * w, 8.0f, 24.0f);
		elbow(p, 1, 112.0f - 1.5f * w);
		wrist(p, 1, 0.0f, 4.0f, -10.0f);
		fingers(p, 1, 74.0f, 82.0f, 18.0f, 40.0f);
		collar(p, 1, 2.0f, 3.0f);
	});
	take_arm(overs[O_UMBRELLA], 1);
	overs[O_BAG] = over(4.0f, 2, [](Pose &p, float) {
		shoulder(p, 0, 2.0f, 9.0f, 8.0f);
		elbow(p, 0, 8.0f);
		wrist(p, 0, 20.0f, 4.0f, 0.0f);
		fingers(p, 0, 66.0f, 80.0f, 14.0f, 36.0f);
		collar(p, 0, -1.5f, 0.0f);
	});
	take_arm(overs[O_BAG], 0, 0.75f);
	// The stick goes down with the opposite foot: it swings with the arm but stays upright.
	overs[O_STICK] = over(1.0f, 24, [](Pose &p, float t) {
		const float swing = cyc(t - 0.02f);
		shoulder(p, 1, 11.0f + 11.0f * swing, 8.0f, 10.0f);
		elbow(p, 1, 38.0f - 6.0f * swing);
		wrist(p, 1, 30.0f, 4.0f, 34.0f - 5.0f * swing);
		fingers(p, 1, 68.0f, 78.0f, 10.0f, 34.0f);
		collar(p, 1, 3.0f, 0.0f);
	});
	take_arm(overs[O_STICK], 1);
	overs[O_STICK].with_step = true;
	overs[O_PRAM] = over(4.0f, 2, [](Pose &p, float) {
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, 22.0f, 7.0f, 10.0f);
			elbow(p, s, 62.0f);
			wrist(p, s, 78.0f, -8.0f, 0.0f);
			fingers(p, s, 62.0f, 76.0f, 10.0f, 34.0f);
			collar(p, s, 0.0f, 4.0f);
		}
	});
	take_arm(overs[O_PRAM], 0);
	take_arm(overs[O_PRAM], 1);
	overs[O_POCKETS] = over(5.0f, 20, [](Pose &p, float t) {
		const float w = std::sin(TAU * t);
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, -11.0f + 0.6f * w, 17.0f, 12.0f);
			elbow(p, s, 44.0f);
			wrist(p, s, 24.0f, 14.0f, -6.0f);
			fingers(p, s, 24.0f, 24.0f, 2.0f, 6.0f);
			collar(p, s, 2.5f, 1.0f);
		}
	});
	take_arm(overs[O_POCKETS], 0);
	take_arm(overs[O_POCKETS], 1);
	overs[O_CROSSED] = over(6.0f, 30, [](Pose &p, float t) {
		// Worked out too: the right forearm lies over the left one, each hand at the other elbow.
		const float w = 0.6f * std::sin(TAU * t * 2.0f);
		shoulder(p, 0, 33.0f + w, 1.0f, 89.0f);
		elbow(p, 0, 70.0f);
		wrist(p, 0, -29.0f, 17.0f, 1.0f);
		shoulder(p, 1, 35.5f + w, 1.0f, 78.0f);
		elbow(p, 1, 71.0f);
		wrist(p, 1, -27.0f, 28.0f, 20.0f);
		for (int s = 0; s < 2; s++) {
			fingers(p, s, 26.0f, 30.0f, 0.0f, 6.0f);
			collar(p, s, 2.0f, 6.0f);
		}
	});
	take_arm(overs[O_CROSSED], 0);
	take_arm(overs[O_CROSSED], 1);
	overs[O_TALK] = over(5.4f, 64, [](Pose &p, float t) {
		// Beats of the hand that come in bursts, the way speech does.
		const float burst = smooth(0.05f, 0.15f, t) - smooth(0.42f, 0.55f, t) + 0.7f * (smooth(0.62f, 0.7f, t) - smooth(0.88f, 0.98f, t));
		const float beat = std::sin(TAU * 6.0f * t), beat2 = std::sin(TAU * 4.0f * t + 0.7f);
		shoulder(p, 1, 8.0f + 18.0f * burst + 4.0f * beat * burst, 9.0f + 6.0f * burst, 16.0f + 8.0f * burst);
		elbow(p, 1, 24.0f + 62.0f * burst + 11.0f * beat * burst);
		wrist(p, 1, 28.0f - 62.0f * burst + 12.0f * beat2 * burst, 4.0f - 14.0f * burst * beat, 6.0f * burst);
		fingers(p, 1, 20.0f - 8.0f * burst, 24.0f - 6.0f * burst, 4.0f - 14.0f * burst, 6.0f);
		shoulder(p, 0, 3.0f + 8.0f * burst, 8.0f + 3.0f * burst, 14.0f);
		elbow(p, 0, 18.0f + 40.0f * burst - 8.0f * beat2 * burst);
		wrist(p, 0, 28.0f - 40.0f * burst, 6.0f, 0.0f);
		fingers(p, 0, 22.0f, 26.0f, 2.0f, 6.0f);
		collar(p, 1, 2.0f * burst, 2.0f * burst);
		collar(p, 0, 1.0f * burst, 0.0f);
		head(p, 2.0f + 3.5f * beat * burst * 0.5f, 2.0f * beat2, 4.0f * std::sin(TAU * t));
		trunk(p, 2.0f + 1.5f * burst, 0.0f, 2.0f * std::sin(TAU * t));
	});
	take_arm(overs[O_TALK], 0);
	take_arm(overs[O_TALK], 1);
	overs[O_TALK].share[HEAD] = overs[O_TALK].share[NECK] = 0.8f;
	overs[O_TALK].share[CHEST] = overs[O_TALK].share[SPINE2] = 0.4f;
	overs[O_TALK_B] = over(6.2f, 72, [](Pose &p, float t) {
		const float burst = smooth(0.1f, 0.22f, t) - smooth(0.34f, 0.46f, t) + smooth(0.56f, 0.64f, t) - smooth(0.8f, 0.93f, t);
		const float open = 0.5f + 0.5f * std::sin(TAU * 3.0f * t), beat = std::sin(TAU * 7.0f * t);
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, 4.0f + 14.0f * burst + 2.0f * beat * burst, 8.0f + 9.0f * burst * open, 14.0f + 6.0f * burst - 16.0f * burst * open);
			elbow(p, s, 20.0f + 66.0f * burst + 7.0f * beat * burst);
			wrist(p, s, 26.0f - 72.0f * burst * (0.6f + 0.4f * open), 4.0f - 8.0f * burst, 0.0f);
			fingers(p, s, 20.0f - 8.0f * burst, 24.0f - 10.0f * burst, 2.0f - 10.0f * burst, 6.0f);
			collar(p, s, 3.0f * burst * open, 0.0f);
		}
		head(p, 1.0f + 2.0f * beat * burst, -3.0f * std::sin(TAU * t), 5.0f * std::sin(TAU * 2.0f * t));
	});
	take_arm(overs[O_TALK_B], 0);
	take_arm(overs[O_TALK_B], 1);
	overs[O_TALK_B].share[HEAD] = overs[O_TALK_B].share[NECK] = 0.8f;
	overs[O_LISTEN] = over(6.0f, 60, [](Pose &p, float t) {
		// Now and then a small nod.
		const float nod = std::max(0.0f, std::sin(TAU * 8.0f * t)) * (smooth(0.2f, 0.25f, t) - smooth(0.42f, 0.5f, t) + smooth(0.7f, 0.74f, t) - smooth(0.82f, 0.9f, t));
		head(p, 2.0f + 6.5f * nod, 4.0f + 2.0f * std::sin(TAU * t), 2.0f * std::sin(TAU * t + 1.0f));
	});
	overs[O_LISTEN].share[HEAD] = overs[O_LISTEN].share[NECK] = 0.9f;
	overs[O_WAVE] = over(1.1f, 24, [](Pose &p, float t) {
		const float w = std::sin(TAU * t), l = std::sin(TAU * (t - 0.12f));
		shoulder(p, 1, 62.0f, 62.0f + 3.0f * w, -46.0f + 5.0f * w);
		elbow(p, 1, 96.0f - 15.0f * w);
		wrist(p, 1, 62.0f, -6.0f + 10.0f * l, 12.0f * l);
		fingers(p, 1, 4.0f, 7.0f, -12.0f, 2.0f);
		collar(p, 1, 12.0f, 0.0f);
	});
	take_arm(overs[O_WAVE], 1);
	overs[O_HAIL] = over(2.4f, 36, [](Pose &p, float t) {
		const float w = std::sin(TAU * t), w2 = std::sin(TAU * 2.0f * t);
		shoulder(p, 1, 128.0f + 3.0f * w, 28.0f + 3.0f * w2, 8.0f);
		elbow(p, 1, 20.0f + 7.0f * w2);
		wrist(p, 1, 60.0f, -12.0f + 9.0f * w2, 0.0f);
		fingers(p, 1, 6.0f, 9.0f, -10.0f, 2.0f);
		collar(p, 1, 17.0f, 5.0f);
		trunk(p, 2.0f, -4.0f, 4.0f);
	});
	take_arm(overs[O_HAIL], 1);
	overs[O_HAIL].share[CHEST] = overs[O_HAIL].share[SPINE2] = 0.6f;
	overs[O_POLE] = over(5.0f, 20, [](Pose &p, float t) {
		const float w = std::sin(TAU * t);
		shoulder(p, 1, 74.0f + w, 24.0f, 16.0f);
		elbow(p, 1, 66.0f + 2.0f * w);
		wrist(p, 1, 0.0f, 0.0f, -4.0f);
		fingers(p, 1, 72.0f, 80.0f, 16.0f, 40.0f);
		collar(p, 1, 7.0f, 3.0f);
	});
	take_arm(overs[O_POLE], 1);
	overs[O_LAP] = over(6.0f, 2, [](Pose &p, float) {
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, 13.0f, 7.0f, 30.0f);
			elbow(p, s, 70.0f);
			wrist(p, s, 74.0f, 6.0f, 0.0f);
			fingers(p, s, 20.0f, 26.0f, 2.0f, 8.0f);
		}
	});
	take_arm(overs[O_LAP], 0);
	take_arm(overs[O_LAP], 1);
	overs[O_HANDS_UP] = over(2.0f, 12, [](Pose &p, float t) {
		const float w = std::sin(TAU * t);
		for (int s = 0; s < 2; s++) {
			shoulder(p, s, 58.0f, 34.0f + 2.0f * w, 2.0f);
			elbow(p, s, 74.0f);
			wrist(p, s, 62.0f, -26.0f, 0.0f);
			fingers(p, s, 4.0f, 8.0f, -14.0f, 2.0f);
			collar(p, s, 9.0f, 0.0f);
		}
	});
	take_arm(overs[O_HANDS_UP], 0);
	take_arm(overs[O_HANDS_UP], 1);
	overs[O_POINT] = over(3.0f, 18, [](Pose &p, float t) {
		const float w = std::sin(TAU * t);
		shoulder(p, 1, 72.0f + 2.0f * w, 26.0f, 6.0f);
		elbow(p, 1, 16.0f);
		wrist(p, 1, 70.0f, 0.0f, 0.0f);
		fingers(p, 1, 16.0f, 34.0f, 2.0f, 22.0f);
		collar(p, 1, 8.0f, 4.0f);
	});
	take_arm(overs[O_POINT], 1);
	// Hand in hand: a child's arm goes up to it, and the grown-up's hangs down.
	overs[O_HAND_HELD] = over(1.0f, 24, [](Pose &p, float t) {
		shoulder(p, 0, 6.0f + 9.0f * cyc(t), 17.0f, 4.0f);
		elbow(p, 0, 12.0f);
		wrist(p, 0, 30.0f, 6.0f, 0.0f);
		fingers(p, 0, 46.0f, 52.0f, 8.0f, 24.0f);
	});
	take_arm(overs[O_HAND_HELD], 0);
	overs[O_HAND_HELD].with_step = true;
	overs[O_CLASP] = over(6.0f, 2, [](Pose &p, float) {
		// Hands folded low in front.
		shoulder(p, 0, 10.0f, 4.0f, 42.0f);
		elbow(p, 0, 48.0f);
		wrist(p, 0, 40.0f, 14.0f, 0.0f);
		shoulder(p, 1, 13.0f, 4.0f, 42.0f);
		elbow(p, 1, 50.0f);
		wrist(p, 1, 48.0f, 8.0f, 0.0f);
		for (int s = 0; s < 2; s++) {
			fingers(p, s, 34.0f, 40.0f, 4.0f, 14.0f);
		}
	});
	take_arm(overs[O_CLASP], 0);
	take_arm(overs[O_CLASP], 1);
	// A dog's lead: the left forearm a little forward.
	overs[O_LEAD] = over(4.0f, 24, [](Pose &p, float t) {
		const float w = std::sin(TAU * t);
		shoulder(p, 0, 12.0f + 2.0f * w, 10.0f, 12.0f);
		elbow(p, 0, 46.0f + 4.0f * w);
		wrist(p, 0, 54.0f, 6.0f, -6.0f);
		fingers(p, 0, 70.0f, 80.0f, 14.0f, 38.0f);
	});
	take_arm(overs[O_LEAD], 0);
}

const Library &library() {
	static const Library lib;
	return lib;
}

} // namespace people
