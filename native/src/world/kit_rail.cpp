// Railways out of the building kit: the tracks with their ballast and sleepers, the platforms and the yard of a
// station, and the gear of a level crossing. Heights are from the top of the rails unless said otherwise.

#include "building_kit.h"

#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;

namespace kit {

static const float TRACK = 2.1f; // from the middle of the line to the middle of each track
static const float GAUGE = 0.755f; // from there to the middle of a rail
static const float BALLAST = -0.2f; // height of the stones between the sleepers

static Paint lamp(Color c, uint8_t power) {
	Paint p(PLAIN, c);
	p.mode = GLOW;
	p.a = power;
	return p;
}

// One point of a line: where it is, right of it, and how far along.
struct Row {
	Vector3 o, right, ahead;
	float s = 0.0f;
	bool bridge = false, road = false;
	Vector3 at(float lat, float up) const { return o + right * lat + Vector3(0, up, 0); }
};

// A strip between two rows, from one place across the line to another, seen from above or from outside.
static void strip(Mesher &m, const Row &a, const Row &b, Vector2 p, Vector2 q, Vector2 p1, Vector2 q1, const Paint &pt, float ao) {
	const float w = (q - p).length();
	m.quad(a.at(p.x, p.y), a.at(q.x, q.y), b.at(q1.x, q1.y), b.at(p1.x, p1.y), Vector2(p.x, a.s), Vector2(p.x + w, a.s), Vector2(p.x + w, b.s), Vector2(p.x, b.s), pt, ao, ao);
}

static void lay_track(Out &out, const std::vector<Row> &rows, int lod) {
	Mesher &m = out.solid;
	const Paint stones(GRAVEL, Color(0.27f, 0.265f, 0.26f)), steel(PLAIN, hex(0xb4b0aa), METAL), rust(PLAIN, hex(0x46382f)), far_stones(GRAVEL, Color(0.25f, 0.245f, 0.24f));
	for (size_t i = 0; i + 1 < rows.size(); i++) {
		const Row &a = rows[i], &b = rows[i + 1];
		auto foot = [](const Row &r) { return r.bridge ? Vector2(4.98f, BALLAST - 0.03f) : Vector2(5.1f, -0.92f); };
		const float edge = 3.95f;
		strip(m, a, b, { -edge, BALLAST }, { edge, BALLAST }, { -edge, BALLAST }, { edge, BALLAST }, lod ? far_stones : stones, 1.0f);
		const Vector2 fa = foot(a), fb = foot(b);
		strip(m, a, b, { -fa.x, fa.y }, { -edge, BALLAST }, { -fb.x, fb.y }, { -edge, BALLAST }, stones, 0.85f);
		strip(m, a, b, { edge, BALLAST }, fa, { edge, BALLAST }, fb, stones, 0.85f);
		if (lod > 1) {
			continue;
		}
		for (float track : { -TRACK, TRACK }) {
			for (float side : { -GAUGE, GAUGE }) {
				const float c = track + side, h = lod ? 0.055f : 0.036f;
				strip(m, a, b, { c - h, 0.0f }, { c + h, 0.0f }, { c - h, 0.0f }, { c + h, 0.0f }, steel, 1.0f);
				if (lod == 0) {
					strip(m, a, b, { c - h, BALLAST }, { c - h, 0.0f }, { c - h, BALLAST }, { c - h, 0.0f }, rust, 0.8f);
					strip(m, a, b, { c + h, 0.0f }, { c + h, BALLAST }, { c + h, 0.0f }, { c + h, BALLAST }, rust, 0.8f);
				}
			}
		}
		if (a.road && b.road && lod == 0) {
			// The grooves for the wheels, in the road.
			const Paint groove(PLAIN, hex(0x15161a));
			for (float track : { -TRACK, TRACK }) {
				for (float side : { -1.0f, 1.0f }) {
					const float c = track + side * (GAUGE - 0.085f);
					strip(m, a, b, { c - 0.045f, 0.004f }, { c + 0.045f, 0.004f }, { c - 0.045f, 0.004f }, { c + 0.045f, 0.004f }, groove, 1.0f);
				}
			}
		}
		if (lod == 1) {
			// Seen from afar the sleepers are a darker band under each track.
			const Paint band(CONCRETE, Color(0.40f, 0.39f, 0.37f));
			for (float track : { -TRACK, TRACK }) {
				strip(m, a, b, { track - 1.2f, BALLAST + 0.03f }, { track + 1.2f, BALLAST + 0.03f }, { track - 1.2f, BALLAST + 0.03f }, { track + 1.2f, BALLAST + 0.03f }, band, 1.0f);
			}
		}
	}
	if (lod > 0) {
		return;
	}
	// Sleepers, counted from the beginning of the line, so that those of the next piece go on evenly.
	const float GAP = 0.65f;
	const Paint concrete(CONCRETE, hex(0x9a958a));
	size_t i = 0;
	for (int k = (int)std::ceil(rows.front().s / GAP); k * GAP < rows.back().s; k++) {
		const float s = k * GAP;
		while (i + 2 < rows.size() && rows[i + 1].s < s) {
			i++;
		}
		const Row &a = rows[i], &b = rows[i + 1];
		if (a.road && b.road) {
			continue;
		}
		const float t = (s - a.s) / (b.s - a.s);
		Frame f;
		f.o = a.o.lerp(b.o, t);
		f.r = a.right.lerp(b.right, t).normalized();
		f.n = -(b.o - a.o).normalized();
		f.r = (f.r - f.n * f.r.dot(f.n)).normalized();
		f.up = f.n.cross(f.r);
		for (float track : { -TRACK, TRACK }) {
			m.box(f, track - 1.25f, BALLAST - 0.02f, -0.13f, track + 1.25f, BALLAST + 0.045f, 0.13f, concrete, FRONT | BACK | TOP, 0.75f, 1.0f);
		}
	}
}

// Steps up along u (or down, when dir is -1) from v0 to v1, w wide about n.
static float flight(Site &s, const Frame &L, float u, float n, float w, float v0, float v1, float dir, const Paint &pt) {
	const int count = std::max(1, (int)std::ceil((v1 - v0) / 0.17f));
	const float rise = (v1 - v0) / count, run = 0.29f, end = u + dir * run * count;
	if (s.lod == 0) {
		Keep keep(s, true);
		for (int k = 0; k < count; k++) {
			const float a = u + dir * run * k, b = a + dir * run;
			s.m.box(L, std::fmin(a, b), v0 + rise * k - 0.12f, n - w * 0.5f, std::fmax(a, b), v0 + rise * (k + 1), n + w * 0.5f, pt, ALL);
		}
	} else {
		const Vector3 a = L.at(u, v0, n - w * 0.5f), b = L.at(u, v0, n + w * 0.5f), c = L.at(end, v1, n + w * 0.5f), d = L.at(end, v1, n - w * 0.5f);
		s.m.both(a, b, c, d, pt);
	}
	// A slope to walk or roll on.
	const Vector3 a = L.at(u, v0, n - w * 0.5f), b = L.at(u, v0, n + w * 0.5f), c = L.at(end, v1, n + w * 0.5f), d = L.at(end, v1, n - w * 0.5f);
	for (const Vector3 &p : { a, b, c, a, c, d }) {
		s.out.faces.push_back(p);
	}
	return end;
}

// The bars beside a sloping flight.
static void sloping_rail(Site &s, const Vector3 &a, const Vector3 &b, const Paint &pt) {
	const Vector3 h(0, 1.05f, 0), low(0, 0.55f, 0);
	s.m.rod(a + h, b + h, 0.03f, 0.03f, 6, pt);
	s.m.rod(a + low, b + low, 0.02f, 0.02f, 5, pt);
	const int n = std::max(1, (int)((b - a).length() / 1.5f));
	for (int k = 0; k <= n; k++) {
		const Vector3 p = a.lerp(b, (float)k / n);
		s.m.rod(p, p + h, 0.022f, 0.022f, 5, pt, true);
	}
}

// How one gets from the paving behind the building, a metre lower, up to the platform: a landing as high as the
// platform, steps down from it to the building, and a gentle slope beside the platform for wheels.
static const float WAY_UP = 4.0f; // half the width of the landing
static void way_up(Site &s, const Frame &L, float edge, float top, const Paint &slab, const Paint &face, const Paint &steel) {
	Mesher &m = s.m;
	const float low = -0.08f, out = edge + 2.6f, ground = -0.17f; // the paving, the front of the landing, the yard before the paving
	m.box(L, -WAY_UP, -1.0f, edge, WAY_UP, top, out, face, FRONT | LEFT | RIGHT, 0.7f, 1.0f);
	s.ground(L, -WAY_UP, edge, WAY_UP, out, top, slab);
	s.solid_box(L, -WAY_UP, -1.0f, edge, WAY_UP, top, out);
	const int count = 5;
	const float rise = (top - low) / count, run = 0.34f, foot = out + run * count;
	if (s.lod == 0) {
		Keep keep(s, true);
		for (int k = 0; k < count; k++) {
			m.box(L, -WAY_UP, -0.6f, out, WAY_UP, low + rise * (k + 1), foot - run * k, face, FRONT | LEFT | RIGHT | TOP);
		}
	} else {
		m.both(L.at(-WAY_UP, top, out), L.at(WAY_UP, top, out), L.at(WAY_UP, low, foot), L.at(-WAY_UP, low, foot), face);
	}
	m.deck(L, -28.0f, edge, 28.0f, 12.6f, low, slab);
	auto walk = [&](const Vector3 &a, const Vector3 &b, const Vector3 &c, const Vector3 &d) {
		for (const Vector3 &p : { a, b, c, a, c, d }) {
			s.out.faces.push_back(p);
		}
	};
	walk(L.at(-WAY_UP, top, out), L.at(WAY_UP, top, out), L.at(WAY_UP, low, foot), L.at(-WAY_UP, low, foot));
	walk(L.at(-28.0f, low, edge), L.at(28.0f, low, edge), L.at(28.0f, low, 12.6f), L.at(-28.0f, low, 12.6f));
	// The slope, one in thirteen.
	const float end = WAY_UP + (top - low) * 13.0f, n0 = edge, n1 = edge + 1.8f;
	const Vector3 a = L.at(WAY_UP, top, n0), b = L.at(WAY_UP, top, n1), c = L.at(end, low, n1), d = L.at(end, low, n0);
	m.both(a, b, c, d, slab);
	m.both(b, L.at(WAY_UP, ground, n1), L.at(end, ground, n1), c, face);
	walk(a, b, c, d);
	if (s.lod > 1) {
		return;
	}
	Keep keep(s, false);
	sloping_rail(s, L.at(WAY_UP, top, n1 - 0.06f), L.at(end, low, n1 - 0.06f), steel);
	sloping_rail(s, L.at(WAY_UP, top, n1), L.at(WAY_UP, top, out), steel);
	sloping_rail(s, L.at(-WAY_UP + 0.06f, top, edge), L.at(-WAY_UP + 0.06f, top, out), steel);
	for (float u : { -WAY_UP + 0.06f, 0.0f, WAY_UP - 0.06f }) {
		sloping_rail(s, L.at(u, top, out), L.at(u, low, foot), steel);
	}
}

// All of a station but its building: the lot's middle is the middle of the platforms at the top of the rails, its
// front the side the settlement is on. extra: which way along the platforms the road is, 1 to the right or -1 to
// the left, and whether there is a bridge from one to the other.
void build_platforms(Site &s) {
	const float gate = s.extra.empty() || s.extra[0] > 0.0f ? 1.0f : -1.0f;
	const bool bridge = s.extra.size() > 1 && s.extra[1] > 0.5f;
	const Frame &L = s.f;
	Mesher &m = s.m;
	const float half = 75.0f, top = 0.76f, e0 = 3.65f, e1 = 8.15f;
	const Paint slab(PAVING, Color(0.60f, 0.60f, 0.58f)), face(CONCRETE, hex(0x9c988e)), white(PLAIN, hex(0xf0eee6)), yellow(PAVING, hex(0xd8b64a)), steel(PLAIN, hex(0x3b444a), METAL);
	for (int k = 0; k < 2; k++) {
		const Frame P = k ? L.turned(2) : L; // its own side is always at positive n
		m.box(P, -half, -1.6f, e0, half, top, e1, face, FRONT | BACK | LEFT | RIGHT, 0.7f, 1.0f);
		m.box(P, -half, top - 0.14f, e0 - 0.09f, half, top + 0.004f, e0 + 0.28f, white, BACK | TOP | BOTTOM);
		m.deck(P, -half, e0 + 0.7f, half, e0 + 1.1f, top + 0.006f, yellow);
		if (k == 0) {
			way_up(s, P, e1, top, slab, face, steel);
		}
		s.solid_box(P, -half, -1.6f, e0, half, top, e1);
		s.ground(P, -half, e0, half, e1, top, slab);
		// A ramp down at each end.
		for (float end : { -1.0f, 1.0f }) {
			const float a = end * half, b = end * (half + 7.0f);
			Vector3 p = P.at(a, top, e0 + 0.4f), q = P.at(a, top, e1), r = P.at(b, -0.5f, e1), t = P.at(b, -0.5f, e0 + 0.4f);
			if (end > 0.0f) {
				m.quad(p, q, r, t, slab);
			} else {
				m.quad(q, p, t, r, slab);
			}
			m.both(P.at(a, -1.2f, e0 + 0.4f), P.at(b, -1.2f, e0 + 0.4f), t, p, face);
			m.both(P.at(a, -1.2f, e1), P.at(b, -1.2f, e1), r, q, face);
			for (const Vector3 &v : { p, q, r, p, r, t }) {
				s.out.faces.push_back(v);
			}
		}
		if (s.lod > 1) {
			continue;
		}
		Keep keep(s, false);
		const Frame T = P.moved(0, top, 0);
		// The fence at the back, open to the building on the side of the settlement.
		const Color green = hex(0x3c4a46);
		if (k == 0) {
			fence(s, T, -half, e1 - 0.12f, -29.0f, e1 - 0.12f, 1.3f, 3, green);
			fence(s, T, 29.0f, e1 - 0.12f, half, e1 - 0.12f, 1.3f, 3, green);
			// Bars where it stands above the paving, but for the way up.
			for (float side : { -1.0f, 1.0f }) {
				const float a = std::fmin(side * WAY_UP, side * 29.0f), b = std::fmax(side * WAY_UP, side * 29.0f);
				sloping_rail(s, T.at(a, 0, e1 - 0.1f), T.at(b, 0, e1 - 0.1f), steel);
				s.solid_box(T, a, 0, e1 - 0.14f, b, 1.05f, e1 - 0.06f);
			}
		} else {
			fence(s, T, -half, e1 - 0.12f, half, e1 - 0.12f, 1.3f, 3, green);
		}
		// A roof on posts over the middle, and shelters further out.
		const float c0 = -22.0f, c1 = 22.0f, back = e1 - 0.55f;
		const Paint roof(PLAIN, hex(0x7d888d), METAL);
		for (float u = c0 + 2.0f; u <= c1 - 1.9f; u += 8.0f) {
			m.box(T, u - 0.09f, 0, back - 0.09f, u + 0.09f, 3.35f, back + 0.09f, steel, SIDES);
			m.quad(T.at(u - 0.06f, 3.05f, back), T.at(u - 0.06f, 3.62f, e0 + 0.7f), T.at(u + 0.06f, 3.62f, e0 + 0.7f), T.at(u + 0.06f, 3.05f, back), steel);
			m.box(T, u - 0.05f, 3.1f, e0 + 0.75f, u + 0.05f, 3.3f, back, steel, ALL);
			s.solid_box(T, u - 0.09f, 0, back - 0.09f, u + 0.09f, 3.3f, back + 0.09f);
		}
		m.quad(T.at(c0, 3.34f, e1 - 0.2f), T.at(c1, 3.34f, e1 - 0.2f), T.at(c1, 3.72f, e0 + 0.45f), T.at(c0, 3.72f, e0 + 0.45f), roof);
		m.quad(T.at(c1, 3.28f, e1 - 0.2f), T.at(c0, 3.28f, e1 - 0.2f), T.at(c0, 3.66f, e0 + 0.45f), T.at(c1, 3.66f, e0 + 0.45f), Paint(CLADDING, hex(0xd8dcdc)), 0.8f, 0.8f);
		m.box(T, c0, 3.27f, e1 - 0.21f, c1, 3.36f, e1 - 0.17f, steel, FRONT | BACK | LEFT | RIGHT | TOP | BOTTOM);
		for (float u : { c0, c1 }) {
			m.both(T.at(u, 3.27f, e1 - 0.2f), T.at(u, 3.65f, e0 + 0.45f), T.at(u, 3.74f, e0 + 0.45f), T.at(u, 3.36f, e1 - 0.2f), steel);
		}
		m.box(T, c0, 3.5f, e0 + 0.42f, c1, 3.8f, e0 + 0.47f, steel, FRONT | BACK | LEFT | RIGHT | TOP);
		m.quad(T.at(c1 - 1.0f, 3.44f, e0 + 2.1f), T.at(c0 + 1.0f, 3.44f, e0 + 2.1f), T.at(c0 + 1.0f, 3.46f, e0 + 1.95f), T.at(c1 - 1.0f, 3.46f, e0 + 1.95f), lamp(hex(0xfff6e4), 170));
		for (float u : { -15.0f, 0.0f, 15.0f }) {
			s.light(T.at(u, 3.4f, e0 + 2.0f), Color(1.0f, 0.95f, 0.86f), 12.0f);
		}
		// A clock under the roof that can be read from both ends.
		m.rod(T.at(3.0f, 3.3f, e0 + 2.6f), T.at(3.0f, 3.05f, e0 + 2.6f), 0.03f, 0.03f, 6, steel);
		clock_face(s, T.moved(3.0f, 2.72f, e0 + 2.6f).turned(1), 0.3f);
		clock_face(s, T.moved(3.0f, 2.72f, e0 + 2.6f).turned(3), 0.3f);
		for (float u : { -52.0f, 52.0f }) {
			bus_shelter(s, T.moved(u, 0, e1 - 0.75f).turned(2), 4.2f);
		}
		for (float u : { -68.0f, -40.0f, 40.0f, 68.0f }) {
			lamp_low(s, T.at(u, 0, e1 - 0.45f), 4.6f, 2);
		}
		if (s.near()) {
			Keep near(s, true);
			for (float u : { -18.0f, -6.0f, 6.0f, 18.0f }) {
				const Frame b = T.moved(u, 0, e1 - 1.35f).turned(2);
				bench(m, b, 2);
				s.seat(b);
				s.solid_box(b, -0.9f, 0, -0.3f, 0.9f, 0.5f, 0.3f);
			}
			for (float u : { -11.0f, 13.0f }) {
				s.prop(P_BIN, T.at(u, 0, e1 - 1.2f), 0.0f);
			}
			// A screen that says which trains come, and a ticket machine.
			for (float u : { -26.0f, 26.0f }) {
				m.rod(T.at(u, 0, e1 - 0.7f), T.at(u, 2.3f, e1 - 0.7f), 0.05f, 0.05f, 8, steel);
				m.box(T.moved(u, 2.3f, e1 - 0.7f), -0.7f, 0, -0.08f, 0.7f, 0.62f, 0.08f, Paint(PLAIN, hex(0x1d3c66), GLOSS), ALL);
				m.panel(T.moved(u, 2.3f, e1 - 0.7f).turned(2), -0.62f, 0.07f, 0.62f, 0.55f, lamp(hex(0x9ec4ff), 60), 0.085f);
			}
			m.box(T, -27.9f, 0, e1 - 0.75f, -27.1f, 1.75f, e1 - 0.2f, Paint(PLAIN, hex(0x2a5a86), GLOSS), OPEN);
			s.solid_box(T, -27.9f, 0, e1 - 0.75f, -27.1f, 1.75f, e1 - 0.2f);
		}
	}
	if (bridge) {
		// The way across, at the end that is further from the road.
		const float u = -gate * 58.0f, dir = -gate, deck = 5.9f, n = 7.0f, w = 1.9f, len = dir * 0.29f * std::ceil((deck - top) / 0.17f);
		const Paint tread(CONCRETE_SLAB, hex(0x8e8c86)), body(CLADDING, hex(0x5a6a72)), rail(PLAIN, hex(0x2f3c42), METAL);
		for (int k = 0; k < 2; k++) {
			const Frame P = k ? L.turned(2) : L;
			const float go = k ? -dir : dir, from = k ? -u : u, end = from + (k ? -len : len);
			flight(s, P, from, n, w, top, deck, go, tread);
			for (float side : { -1.0f, 1.0f }) {
				const float q = n + side * w * 0.5f;
				if (s.lod < 2) {
					Keep keep(s, false);
					sloping_rail(s, P.at(from, top, q), P.at(end, deck, q), rail);
				}
				// The beam that carries the steps.
				const Vector3 a = P.at(from, top - 0.1f, q), b = P.at(end, deck - 0.1f, q), up(0, 0.42f, 0);
				m.both(a - up, b - up, b + up * 0.2f, a + up * 0.2f, body);
			}
			// The landing on its legs.
			const float l0 = std::fmin(end, end + go * 2.1f), l1 = std::fmax(end, end + go * 2.1f);
			for (float c : { l0 + 0.15f, l1 - 0.15f }) {
				for (float q : { n - 0.8f, n + 0.8f }) {
					m.box(P, c - 0.11f, top, q - 0.11f, c + 0.11f, deck - 0.3f, q + 0.11f, body, SIDES);
				}
			}
			s.solid_box(P, l0, top, n - 0.95f, l1, deck - 0.3f, n + 0.95f);
			if (k == 0) {
				m.box(P, l0, deck - 0.35f, -n - 0.95f, l1, deck, n + 0.95f, body, ALL);
				m.deck(P, l0 + 0.05f, -n - 0.9f, l1 - 0.05f, n + 0.9f, deck + 0.01f, tread);
				s.solid_box(P, l0, deck - 0.35f, -n - 0.95f, l1, deck, n + 0.95f);
				// Sides of the bridge, higher over the tracks, and closed on the side away from the steps.
				for (float x : { l0, l1 }) {
					const bool shut = (x == l0) == (go < 0.0f);
					const float reach = shut ? n + 0.95f : n - 0.95f;
					m.box(P, x - 0.04f, deck, -reach, x + 0.04f, deck + 1.35f, reach, body, ALL);
					s.solid_box(P, x - 0.05f, deck, -reach, x + 0.05f, deck + 1.35f, reach);
				}
				for (float q : { -n - 0.95f, n + 0.95f }) {
					m.box(P, l0, deck, q - 0.04f, l1, deck + 1.35f, q + 0.04f, body, ALL);
				}
			}
		}
	}
	// The yard before the building: the drive, the spaces and the lamps. Its ground is level, 0.25 below the rails.
	if (s.lod > 1) {
		return;
	}
	const Frame Y = L.moved(0, -0.25f, 0);
	const Paint tarmac(ASPHALT, Color(0.62f, 0.62f, 0.63f)), kerb(CONCRETE, hex(0xb0aca0));
	const float a = -78.0f, b = 78.0f;
	m.deck(Y, a, 32.4f, b, 52.0f, 0.02f, tarmac);
	// The way to it from the road, where the lane is.
	const float g0 = gate * 78.0f, g1 = gate * 125.0f;
	m.deck(Y, std::fmin(g0, g1), 37.0f, std::fmax(g0, g1), 44.0f, 0.02f, tarmac);
	Keep keep(s, false);
	m.box(Y, -28.0f, 0, 30.2f, 28.0f, 0.13f, 32.4f, paving_of(s), OPEN);
	m.box(Y, -28.0f, 0, 32.4f, 28.0f, 0.13f, 32.55f, kerb, OPEN);
	// Where taxis wait: a bay at the kerb, and the sign that says so. See WorldGen::station_rank.
	const float t0 = gate * 17.0f - 9.0f, t1 = t0 + 18.0f;
	taxi_sign(s, Y.moved(gate * 17.0f, 0.13f, 31.9f));
	parked_line(s, Y.moved(0, 0.03f, 0), t0, 32.7f, t0, 35.0f);
	parked_line(s, Y.moved(0, 0.03f, 0), t1, 32.7f, t1, 35.0f);
	parked_line(s, Y.moved(0, 0.03f, 0), t0, 35.0f, t1, 35.0f);
	const int spaces = 44;
	for (int k = 0; k <= spaces; k++) {
		const float u = (k - spaces * 0.5f) * 2.6f;
		parked_line(s, Y.moved(0, 0.03f, 0), u, 46.8f, u, 51.6f);
		if (k < spaces && k % 3 != 1) {
			const Vector3 p = Y.at(u + 1.3f, 0.02f, 49.2f);
			const float yaw = yaw_of(L.n) + (k % 2 ? 3.14159265f : 0.0f);
			s.out.cars.insert(s.out.cars.end(), { p.x, p.y, p.z, yaw, std::fmod(k * 0.618f, 1.0f), std::fmod(k * 0.377f + 0.2f, 1.0f) });
		}
	}
	for (float u : { -62.0f, -36.0f, 36.0f, 62.0f }) {
		lamp_low(s, Y.at(u, 0, 45.9f), 5.4f, 2);
	}
	hedge(s, Y, a, 52.6f, b, 53.4f, 1.0f);
	// Grass between the platform and the yard, on both sides of the building, with a path to the bicycles.
	const Paint lawn(GRASS, Color(0.34f, 0.55f, 0.36f));
	for (float side : { -1.0f, 1.0f }) {
		const float from = side * 28.0f, to = side * 78.0f;
		m.deck(Y, std::fmin(from, to), 8.2f, std::fmax(from, to), 32.4f, 0.015f, lawn);
		hedge(s, Y, std::fmin(side * 30.0f, side * 76.0f), 31.4f, std::fmax(side * 30.0f, side * 76.0f), 32.1f, 0.8f);
		for (float u : { 47.0f, 58.0f, 69.0f }) {
			bush(s, Y.at(side * u, 0.0f, 14.0f + std::fmod(u * 1.7f, 9.0f)), 0.9f, false);
		}
	}
	m.box(Y, -44.5f, 0, 24.6f, -28.0f, 0.09f, 29.4f, paving_of(s), OPEN);
	if (s.near()) {
		bicycle_stand(s, Y.moved(-38.0f, 0.09f, 27.0f), 10);
	}
}

// The gear of a level crossing. The frame stands at the foot of the post and faces the traffic that must stop.
// part 0: the post with its sign and the dark lamps; 1: the arm, along +x from its hinge; 2 and 3: the left and right
// lamp when lit; 4: the lamps on the arm.
static void crossing_part(Mesher &m, int part, float length) {
	const Frame f{ Vector3(), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1) };
	const Paint grey(PLAIN, hex(0x8e9498), METAL), dark(PLAIN, hex(0x14171a)), white(PLAIN, hex(0xf2f0ea), GLOSS), red(PLAIN, hex(0xb01a1c), GLOSS);
	if (part == 0) {
		m.box(f, -0.5f, -0.6f, -0.45f, 0.5f, 0.06f, 0.45f, Paint(CONCRETE, hex(0xa6a296)), OPEN);
		m.box(f, -0.24f, 0.06f, -0.62f, 0.24f, 1.18f, -0.14f, Paint(PLAIN, hex(0xc9ccca), GLOSS), OPEN);
		m.rod(f.at(0, 0.06f, 0.1f), f.at(0, 3.55f, 0.1f), 0.07f, 0.07f, 12, grey, true);
		// The two arms of the cross.
		for (float a : { 0.62f, -0.62f }) {
			Frame c = f.moved(0, 3.05f, 0.2f + (a > 0 ? 0.0f : 0.02f));
			c.r = Vector3(std::cos(a), std::sin(a), 0);
			c.up = Vector3(-std::sin(a), std::cos(a), 0);
			m.box(c, -0.68f, -0.085f, 0, 0.68f, 0.085f, 0.02f, white, ALL);
			for (float e : { -1.0f, 1.0f }) {
				m.panel(c, std::fmin(e * 0.4f, e * 0.68f), -0.085f, std::fmax(e * 0.4f, e * 0.68f), 0.085f, red, 0.022f);
			}
		}
		// The board with the two lamps, each under a hood.
		m.box(f, -0.46f, 2.08f, 0.17f, 0.46f, 2.52f, 0.22f, dark, ALL);
		for (float u : { -0.24f, 0.24f }) {
			m.rod(f.at(u, 2.3f, 0.21f), f.at(u, 2.3f, 0.29f), 0.15f, 0.15f, 16, dark, true);
			m.rod(f.at(u, 2.3f, 0.29f), f.at(u, 2.3f, 0.296f), 0.125f, 0.125f, 16, Paint(PLAIN, hex(0x3c0808), GLOSS), true);
			const int n = 8;
			for (int k = 0; k < n; k++) {
				const float g0 = 0.35f + (3.14159f - 0.7f) * k / n, g1 = 0.35f + (3.14159f - 0.7f) * (k + 1) / n;
				const Vector3 a = f.at(u + std::cos(g0) * 0.155f, 2.3f + std::sin(g0) * 0.155f, 0.22f), b = f.at(u + std::cos(g1) * 0.155f, 2.3f + std::sin(g1) * 0.155f, 0.22f), o(0, 0, 0.26f);
				m.both(a, b, b + o, a + o, dark);
			}
		}
		m.lathe(f.at(0, 3.56f, 0.1f), { Vector2(0.15f, 0.0f), Vector2(0.14f, 0.07f), Vector2(0.09f, 0.13f), Vector2(0.0f, 0.15f) }, 12, grey); // the bell
	} else if (part == 1) {
		const int n = std::max(3, (int)std::round(length / 0.62f));
		for (int k = 0; k < n; k++) {
			const float a = 0.3f + (length - 0.3f) * k / n, b = 0.3f + (length - 0.3f) * (k + 1) / n, h = 0.075f - 0.03f * k / n;
			m.box(f, a, -h, -0.02f, b, h, 0.02f, k % 2 ? white : red, k == n - 1 ? ALL : (ALL & ~(LEFT | RIGHT)));
		}
		m.box(f, -0.75f, -0.09f, -0.05f, 0.3f, 0.09f, 0.05f, grey, ALL);
		m.box(f, -0.95f, -0.2f, -0.16f, -0.62f, 0.2f, 0.16f, dark, ALL); // the weight at its other end
		m.rod(f.at(0, 0, -0.2f), f.at(0, 0, 0.12f), 0.07f, 0.07f, 10, grey, true);
		for (float t : { 0.45f, 0.72f, 0.97f }) {
			m.box(f, length * t - 0.05f, 0.05f, -0.05f, length * t + 0.05f, 0.17f, 0.05f, dark, ALL);
		}
	} else if (part == 2 || part == 3) {
		const float u = part == 2 ? -0.24f : 0.24f;
		m.rod(f.at(u, 2.3f, 0.29f), f.at(u, 2.3f, 0.302f), 0.128f, 0.128f, 16, lamp(hex(0xff0a04), 60), true);
	} else {
		for (float t : { 0.45f, 0.72f, 0.97f }) {
			m.box(f, length * t - 0.045f, 0.06f, -0.055f, length * t + 0.045f, 0.16f, 0.055f, lamp(hex(0xff0a04), 50), ALL);
		}
	}
}

} // namespace kit

using namespace kit;

namespace godot {

Dictionary kit_pack(const Out &o); // building_kit.cpp

// A piece of a line from get_rail, from its point i0 to i1, placed round (ox, oz). roads: stretches where a road
// lies over the tracks, as metres along the line, from and to by turns.
Dictionary BuildingKit::build_track(const Dictionary &line, int i0, int i1, int lod, double ox, double oz, const PackedFloat32Array &roads) const {
	Out out;
	const PackedFloat64Array pts = line["points"];
	const PackedFloat32Array ys = line["y"], along = line["s"];
	const PackedByteArray bridge = line["bridge"];
	const int n = (int)ys.size();
	i0 = std::clamp(i0, 0, n - 1);
	i1 = std::clamp(i1, 0, n - 1);
	const int step = lod == 0 ? 1 : (lod == 1 ? 2 : 4);
	std::vector<Row> rows;
	for (int i = i0; i < i1 + step; i += step) {
		const int k = std::min(i, i1), a = std::max(k - 1, 0), b = std::min(k + 1, n - 1);
		Row r;
		r.o = Vector3((float)(pts[k * 2] - ox), ys[k], (float)(pts[k * 2 + 1] - oz));
		r.ahead = Vector3((float)(pts[b * 2] - pts[a * 2]), 0, (float)(pts[b * 2 + 1] - pts[a * 2 + 1])).normalized();
		r.right = Vector3(-r.ahead.z, 0, r.ahead.x);
		r.s = along[k];
		r.bridge = bridge[k] != 0;
		if (rows.empty() || r.s > rows.back().s + 0.01f) {
			// A row of its own where a road begins or ends.
			if (lod == 0 && !rows.empty()) {
				const Row p = rows.back();
				for (int64_t q = 0; q < roads.size(); q++) {
					if (roads[q] > p.s + 0.05f && roads[q] < r.s - 0.05f) {
						const float t = (roads[q] - p.s) / (r.s - p.s);
						Row c = r;
						c.o = p.o.lerp(r.o, t);
						c.right = p.right.lerp(r.right, t).normalized();
						c.s = roads[q];
						rows.push_back(c);
					}
				}
			}
			rows.push_back(r);
		}
	}
	for (Row &r : rows) {
		for (int64_t q = 0; q + 1 < roads.size(); q += 2) {
			r.road = r.road || (r.s > roads[q] - 0.03f && r.s < roads[q + 1] + 0.03f);
		}
	}
	if (rows.size() >= 2) {
		lay_track(out, rows, lod);
		if (lod == 0) {
			// To drive on: the top of the stones, level with the sleepers, and the slopes beside it.
			for (size_t i = 0; i + 1 < rows.size(); i++) {
				const Row &a = rows[i], &b = rows[i + 1];
				if (a.road && b.road) {
					continue;
				}
				const float lat[4] = { -5.1f, -3.95f, 3.95f, 5.1f }, up[4] = { -0.92f, -0.12f, -0.12f, -0.92f };
				for (int k = 0; k < 3; k++) {
					const Vector3 p = a.at(lat[k], a.bridge ? -0.2f : up[k]), q = a.at(lat[k + 1], a.bridge ? -0.2f : up[k + 1]), r = b.at(lat[k + 1], b.bridge ? -0.2f : up[k + 1]), t = b.at(lat[k], b.bridge ? -0.2f : up[k]);
					for (const Vector3 &v : { p, q, r, p, r, t }) {
						out.faces.push_back(v);
					}
				}
			}
		}
	}
	return kit_pack(out);
}

Dictionary BuildingKit::build_crossing_part(int part, double length) const {
	Out out;
	out.solid.seed = 1;
	crossing_part(out.solid, part, (float)length);
	return kit_pack(out);
}

} // namespace godot
