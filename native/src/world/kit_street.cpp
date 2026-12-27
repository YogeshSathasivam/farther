// Gardens and street furniture for the building kit.
#include "kit_parts.h"

#include <algorithm>

namespace kit {

static Paint glow(Color c, uint8_t power) {
	Paint p(PLAIN, c);
	p.mode = GLOW;
	p.a = power;
	return p;
}

static Paint cut(uint8_t pattern, Color c) {
	Paint p(PLAIN, c);
	p.a = pattern;
	return p;
}

static void card(Mesher &m, const Vector3 &foot, const Vector3 &r, const Vector3 &up, float w, float h, const Paint &p, float u = 0.0f) {
	m.quad(foot - r * (w * 0.5f), foot + r * (w * 0.5f), foot + r * (w * 0.5f) + up * h, foot - r * (w * 0.5f) + up * h, Vector2(u, 0), Vector2(u + 1, 0), Vector2(u + 1, 1), Vector2(u, 1), p, 0.7f, 1.0f);
}

void hedge(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float h) {
	if (s.lod > 1 || u1 - u0 < 0.2f || n1 - n0 < 0.2f) {
		return;
	}
	Keep keep_26(s, false);
	Paint p(HEDGE);
	std::vector<Vector2> plan = { Vector2(u0, n1), Vector2(u1, n1), Vector2(u1, n0), Vector2(u0, n0) };
	if (s.lod == 1) {
		s.m.box(w, u0, 0, n0, u1, h, n1, p, OPEN, 0.5f, 1.0f);
		return;
	}
	s.m.moulding(w, plan, true, -0.05f, { Vector2(-0.05f, 0), Vector2(0.03f, 0.3f) }, p, 0.55f);
	s.m.moulding(w, plan, true, -0.05f, { Vector2(0.03f, 0.3f), Vector2(0.04f, h - 0.12f), Vector2(-0.06f, h) }, p, 0.95f);
	s.m.deck(w, u0 + 0.05f, n0 + 0.05f, u1 - 0.05f, n1 - 0.05f, h - 0.05f, p);
	// Loose twigs along the top and corners, so that it does not end in a ruler's edge.
	float len = std::fmax(u1 - u0, n1 - n0);
	bool along = u1 - u0 >= n1 - n0;
	int n = (int)(len / 0.3f);
	for (int k = 0; k < n; k++) {
		float t = (k + s.rng.f()) / n;
		float u = along ? u0 + (u1 - u0) * t : s.rng.f(u0, u1);
		float z = along ? s.rng.f(n0, n1) : n0 + (n1 - n0) * t;
		float g = s.rng.f() * 3.14f;
		Vector3 r = w.r * std::cos(g) + w.n * std::sin(g);
		float size = s.rng.f(0.24f, 0.4f);
		card(s.cut, w.at(u, h - 0.05f - size * 0.45f, z), r, w.up, size, size, cut(LEAVES, Color(0.4f, 0.4f, 0.4f)), (float)s.rng.i(4));
	}
	s.solid_box(w, u0, 0, n0, u1, h, n1);
}

void bush(Site &s, const Vector3 &at, float r, bool flowers) {
	if (s.lod > 0) {
		return;
	}
	Keep keep_56(s, true);
	int n = r > 0.4f ? 9 : 5;
	for (int k = 0; k < n; k++) {
		float g = 6.2832f * k / n + s.rng.f(), a = s.rng.f() * 0.6f;
		Vector3 d(std::cos(g), 0, std::sin(g));
		Vector3 side(-d.z, 0, d.x);
		Vector3 up = (Vector3(0, 1, 0) + d * a).normalized();
		float size = r * s.rng.f(1.5f, 2.0f);
		card(s.cut, at + d * (r * 0.3f) - Vector3(0, r * 0.12f, 0), side, up, size, size, cut(LEAVES, Color(0.5f, 0.5f, 0.45f)), (float)s.rng.i(4));
	}
	if (flowers) {
		static const uint32_t petals[] = { 0xc83048, 0xe8d8e4, 0xd8a830, 0x8a50a8, 0xe07898 };
		Paint p = cut(FLOWERS, hex(s.rng.pick(petals)));
		for (int k = 0; k < 3; k++) {
			float g = s.rng.f() * 3.14f;
			Vector3 q(std::cos(g), 0, std::sin(g));
			s.cut.quad(at - q * r + Vector3(0, r * 0.4f, 0), at + q * r + Vector3(0, r * 0.4f, 0), at + q * r + Vector3(0, r * 1.5f, 0), at - q * r + Vector3(0, r * 1.5f, 0), Vector2(k, 0), Vector2(k + r * 2, 0), Vector2(k + r * 2, 0.4f), Vector2(k, 0.4f), p);
		}
	}
}

// Kinds: 0 pickets, 1 close boards, 2 iron bars, 3 chain link, 4 post and rail.
void fence(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float h, int kind, Color c, bool solid) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_82(s, false);
	Vector3 a = w.at(u0, 0, n0), b = w.at(u1, 0, n1);
	Vector3 r = b - a;
	float len = r.length();
	if (len < 0.3f) {
		return;
	}
	r = r / len;
	Frame f{ a, r, w.up, r.cross(w.up) };
	Paint post(kind == 1 || kind == 4 ? BARN : PLAIN, c, kind == 2 || kind == 3 ? METAL : MATT);
	if (kind == 1 || kind == 4) {
		post.tint = c;
	}
	if (kind == 1) {
		s.m.panel(f, 0, 0.04f, len, h, post, 0.02f, 0.65f, 1.0f);
		Frame q = f.moved(len, 0).turned(2);
		s.m.panel(q, 0, 0.04f, len, h, post, 0.02f, 0.65f, 1.0f);
	} else if (kind == 4) {
		for (int k = 0; k < 3; k++) {
			float v = h * (0.3f + 0.32f * k);
			s.m.box(f, 0, v - 0.05f, -0.02f, len, v + 0.05f, 0.02f, post, FRONT | BACK | TOP);
		}
	} else {
		Paint p = cut(kind == 0 ? PICKET : kind == 2 ? BARS : CHAIN, c);
		s.cut.quad(f.at(0, 0.03f), f.at(len, 0.03f), f.at(len, h), f.at(0, h), Vector2(0, 0), Vector2(len, 0), Vector2(len, h), Vector2(0, h), p);
	}
	if (s.near()) {
		Keep keep(s, true);
		int n = std::max(1, (int)std::round(len / (kind == 3 ? 3.0f : 2.2f)));
		float t = kind == 2 || kind == 3 ? 0.03f : 0.05f;
		for (int k = 0; k <= n; k++) {
			float u = len * k / n;
			s.m.box(f, u - t, 0, -t, u + t, h + 0.06f, t, post, OPEN);
		}
		if (kind == 2) {
			s.m.box(f, 0, h - 0.08f, -0.015f, len, h - 0.04f, 0.015f, post, FRONT | BACK | TOP | BOTTOM);
		}
	}
	if (solid) {
		s.solid_box(f, 0, 0, -0.05f, len, h, 0.05f);
	}
}

void low_wall(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float h, const Paint &pt, const Paint &cope) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_129(s, false);
	s.m.box(w, u0, -0.1f, n0, u1, h, n1, pt, SIDES | (s.lod ? TOP : 0), 0.6f, 1.0f);
	if (s.near()) {
		Keep keep(s, true);
		s.m.box(w, u0 - 0.03f, h, n0 - 0.03f, u1 + 0.03f, h + 0.06f, n1 + 0.03f, cope, ALL);
	}
	s.solid_box(w, u0, 0, n0, u1, h, n1);
}

void parked_line(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float width, Color c) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_142(s, false);
	Paint p(YARD, c);
	p.mode = PAINTED;
	Vector3 a = w.at(u0, 0, n0), b = w.at(u1, 0, n1);
	Vector3 r = (b - a);
	float len = r.length();
	r = r / std::fmax(len, 0.01f);
	Vector3 t = w.up.cross(r) * (width * 0.5f);
	// Seen from above, left of the way it runs is t.
	s.m.quad(a - t, b - t, b + t, a + t, Vector2(0, 0), Vector2(len, 0), Vector2(len, width), Vector2(0, width), p);
}

void letters(Site &s, const Frame &w, float u, float v, float h, int number) {
	sign(s, w, u - h * 4.0f, v, u + h * 4.0f, v + h, 0.06f, number);
}

void bench(Mesher &m, const Frame &w, int look) {
	Paint wood(look == 2 ? PLAIN : BOARDS, look == 2 ? hex(0x4a5054) : hex(0x9a6a40));
	Paint leg(PLAIN, look == 1 ? hex(0x8a8a86) : hex(0x20262a), look == 1 ? MATT : METAL);
	float half = 0.9f;
	for (int k = 0; k < 4; k++) {
		float n = -0.2f + 0.125f * k;
		m.box(w, -half, 0.43f, n, half, 0.465f, n + 0.105f, wood, ALL);
	}
	if (look != 1) {
		for (int k = 0; k < 3; k++) {
			float v = 0.56f + 0.13f * k, n = -0.24f - 0.03f * k;
			m.box(w, -half, v, n - 0.03f, half, v + 0.1f, n, wood, ALL);
		}
	}
	for (float u : { -half + 0.18f, half - 0.18f }) {
		m.box(w, u - 0.03f, 0, -0.18f, u + 0.03f, 0.43f, -0.12f, leg, SIDES);
		m.box(w, u - 0.03f, 0, 0.2f, u + 0.03f, 0.43f, 0.26f, leg, SIDES);
		if (look != 1) {
			m.box(w, u - 0.025f, 0.43f, -0.31f, u + 0.025f, 0.94f, -0.25f, leg, ALL);
			m.box(w, u - 0.025f, 0.62f, -0.25f, u + 0.025f, 0.66f, 0.24f, leg, ALL);
			m.box(w, u - 0.02f, 0.43f, 0.2f, u + 0.02f, 0.63f, 0.24f, leg, SIDES);
		}
	}
}

void bollard(Mesher &m, const Vector3 &at, int look) {
	Paint p(PLAIN, look == 0 ? hex(0x1c2022) : look == 1 ? hex(0xa8aaa8) : hex(0xb0aca4), look == 1 ? METAL : GLOSS);
	if (look == 2) {
		m.lathe(at, { Vector2(0.2f, 0), Vector2(0.19f, 0.42f), Vector2(0.12f, 0.55f), Vector2(0, 0.58f) }, 10, Paint(CONCRETE, hex(0xc0bab0)));
		return;
	}
	m.lathe(at, { Vector2(0.075f, 0), Vector2(0.06f, 0.1f), Vector2(0.055f, 0.8f), Vector2(0.075f, 0.82f), Vector2(0.075f, 0.88f), Vector2(0.045f, 0.95f), Vector2(0, 0.97f) }, 8, p);
	m.lathe(at + Vector3(0, 0.68f, 0), { Vector2(0.061f, 0), Vector2(0.061f, 0.07f) }, 8, Paint(PLAIN, hex(0xe8e8e8)));
}

void planter(Site &s, const Frame &w, float len, float deep, float h, const Paint &pt) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_197(s, false);
	float a = -len * 0.5f, b = -deep * 0.5f;
	s.m.box(w, a, 0, b, -a, h, -b, pt, SIDES, 0.7f, 1.0f);
	s.m.box(w, a - 0.03f, h, b - 0.03f, -a + 0.03f, h + 0.05f, -b + 0.03f, pt.shaded(1.1f), ALL);
	if (s.near()) {
		Keep keep(s, true);
		s.m.deck(w, a + 0.06f, b + 0.06f, -a - 0.06f, -b - 0.06f, h + 0.052f, Paint(GRASS, Color(0.2f, 0.16f, 0.12f)));
		int n = std::max(1, (int)(len / 0.55f));
		for (int k = 0; k < n; k++) {
			float out = s.rng.f(-0.1f, 0.1f), size = s.rng.f(0.28f, 0.42f); // never two dice in one call
			bush(s, w.at(a + len * (k + 0.5f) / n, h, out), size, s.rng.chance(0.5f));
		}
		s.solid_box(w, a, 0, b, -a, h, -b);
	}
}

// Looks: 0 plain modern arm, 1 old lantern, 2 swan neck, 3 two arms for wide streets, 4 low post for paths.
void street_lamp(Out &o, const Frame &w, int look, float h, float reach, int lod) {
	Mesher &m = o.solid;
	Paint iron(PLAIN, look == 1 || look == 2 ? hex(0x16211c) : hex(0x6c7276), look == 1 || look == 2 ? GLOSS : METAL);
	Paint lamp = glow(look == 1 || look == 2 ? hex(0xffd7a0) : hex(0xffe4c0), 230);
	int k = lod == 0 ? 8 : 4;
	Vector3 foot = w.at(0, 0, 0);
	if (look == 1) {
		if (lod == 0) {
			m.lathe(foot, { Vector2(0.17f, 0), Vector2(0.17f, 0.12f), Vector2(0.12f, 0.2f), Vector2(0.12f, 0.75f), Vector2(0.085f, 0.85f), Vector2(0.06f, 1.0f), Vector2(0.045f, h - 0.75f), Vector2(0.075f, h - 0.7f), Vector2(0.04f, h - 0.6f), Vector2(0.1f, h - 0.55f) }, 10, iron);
			m.rod(w.at(-0.32f, h - 0.95f), w.at(0.32f, h - 0.95f), 0.014f, 0.014f, 5, iron, true);
			// Four panes leaning out, and a little roof.
			m.lathe(w.at(0, h - 0.55f), { Vector2(0.11f, 0), Vector2(0.21f, 0.42f) }, 4, lamp, 0.785f, 0.785f + 6.2832f);
			m.lathe(w.at(0, h - 0.13f), { Vector2(0.25f, -0.01f), Vector2(0.24f, 0.03f), Vector2(0.08f, 0.17f), Vector2(0.05f, 0.24f), Vector2(0, 0.3f) }, 4, iron, 0.785f, 0.785f + 6.2832f);
		} else {
			m.rod(foot, w.at(0, h - 0.55f), 0.07f, 0.045f, 4, iron);
			m.lathe(w.at(0, h - 0.55f), { Vector2(0.11f, 0), Vector2(0.21f, 0.42f), Vector2(0, 0.6f) }, 4, lamp);
		}
		return;
	}
	if (look == 4) {
		m.rod(foot, w.at(0, h - 0.25f), 0.05f, 0.045f, k, iron);
		m.lathe(w.at(0, h - 0.25f), { Vector2(0.09f, 0), Vector2(0.09f, 0.2f) }, k, lamp);
		m.lathe(w.at(0, h - 0.05f), { Vector2(0.2f, 0), Vector2(0.18f, 0.05f), Vector2(0, 0.08f) }, k + 2, iron);
		m.lathe(w.at(0, h - 0.052f), { Vector2(0.0f, 0), Vector2(0.2f, 0) }, k + 2, iron);
		return;
	}
	m.rod(foot, w.at(0, 1.1f), lod ? 0.09f : 0.1f, lod ? 0.08f : 0.1f, k, iron);
	m.rod(w.at(0, 1.1f), w.at(0, h - 0.4f), 0.075f, 0.05f, k, iron);
	if (lod == 0) {
		m.lathe(foot, { Vector2(0.17f, 0), Vector2(0.17f, 0.03f), Vector2(0.1f, 0.05f) }, 10, iron);
		m.box(w, -0.05f, 0.55f, 0.09f, 0.05f, 0.95f, 0.112f, iron.shaded(0.8f), FRONT | LEFT | RIGHT | TOP);
	}
	for (int side = 0; side < (look == 3 ? 2 : 1); side++) {
		Frame f = side ? w.turned(2) : w;
		std::vector<Vector3> path;
		if (look == 2) {
			path = { f.at(0, h - 0.4f), f.at(0, h + 0.1f, 0.05f), f.at(0, h + 0.38f, 0.3f), f.at(0, h + 0.42f, 0.65f), f.at(0, h + 0.25f, 0.95f), f.at(0, h + 0.05f, 1.02f) };
			reach = 1.02f;
		} else {
			path = { f.at(0, h - 0.4f), f.at(0, h - 0.08f, 0.1f), f.at(0, h, 0.35f), f.at(0, h + 0.05f, reach - 0.3f) };
		}
		for (size_t j = 0; j + 1 < path.size(); j++) {
			if (lod && look != 2 && j == 1) {
				continue;
			}
			m.rod(path[j], path[j + 1], 0.045f, 0.04f, lod ? 3 : 6, iron);
		}
		if (look == 2) {
			Vector3 c = path.back();
			m.lathe(c - Vector3(0, 0.16f, 0), { Vector2(0.24f, 0), Vector2(0.2f, 0.06f), Vector2(0.08f, 0.16f), Vector2(0.03f, 0.2f) }, lod ? 5 : 10, iron);
			m.lathe(c - Vector3(0, 0.16f, 0), { Vector2(0.0f, -0.07f), Vector2(0.14f, -0.04f), Vector2(0.22f, 0.0f) }, lod ? 5 : 10, lamp);
		} else {
			// A flat head with the light underneath.
			m.box(f, -0.13f, h + 0.02f, reach - 0.35f, 0.13f, h + 0.1f, reach + 0.3f, iron, ALL);
			m.quad(f.at(-0.1f, h + 0.015f, reach - 0.25f), f.at(0.1f, h + 0.015f, reach - 0.25f), f.at(0.1f, h + 0.015f, reach + 0.25f), f.at(-0.1f, h + 0.015f, reach + 0.25f), lamp);
		}
	}
}

void lamp_low(Site &s, const Vector3 &at, float h, int look) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_276(s, false);
	Frame f{ at, s.f.r, s.f.up, s.f.n };
	street_lamp(s.out, f, look, h, 1.2f, s.lod);
	s.light(at + Vector3(0, h - 0.2f, 0), Color(1.0f, 0.82f, 0.58f), 12.0f);
	s.solid_box(f, -0.08f, 0, -0.08f, 0.08f, h, 0.08f);
}

void flagpole(Site &s, const Vector3 &at, float h, Color a, Color b) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_287(s, false);
	Paint p(PLAIN, hex(0xe0e2e2), METAL);
	s.m.rod(at, at + Vector3(0, h, 0), 0.06f, 0.035f, s.lod ? 3 : 7, p, true);
	Vector3 r = s.f.r, side = s.f.n;
	float w = h * 0.24f, t = h * 0.15f;
	int n = s.lod ? 1 : 6;
	auto wave = [&](float u) { return side * (std::sin(u * 7.0f) * 0.14f * u) - Vector3(0, u * u * t * 0.3f, 0); };
	for (int k = 0; k < n; k++) {
		float u0 = (float)k / n, u1 = (float)(k + 1) / n;
		for (int q = 0; q < 3; q++) {
			float v0 = h - 0.1f - t * (q + 1) / 3.0f, v1 = h - 0.1f - t * q / 3.0f;
			Paint c(PLAIN, q == 1 ? b : a);
			Vector3 A = at + r * (w * u0) + wave(u0), B = at + r * (w * u1) + wave(u1);
			s.m.both(A + Vector3(0, v0, 0), B + Vector3(0, v0, 0), B + Vector3(0, v1, 0), A + Vector3(0, v1, 0), c);
		}
	}
	s.solid_box(Frame{ at, s.f.r, s.f.up, s.f.n }, -0.07f, 0, -0.07f, 0.07f, 3.0f, 0.07f);
}

void bus_flag(Site &s, const Vector3 &at, float yaw) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_310(s, false);
	Frame f = Frame{ at, Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1) }.spun(yaw);
	Paint post(PLAIN, hex(0x3a4a5c), GLOSS);
	s.m.rod(at, f.at(0, 2.9f), 0.045f, 0.045f, s.lod ? 3 : 8, post, true);
	Paint blue(PLAIN, hex(0x1b4f9c), GLOSS), white(PLAIN, hex(0xf4f4f0), GLOSS);
	s.m.box(f, 0.03f, 2.25f, -0.02f, 0.55f, 2.85f, 0.02f, blue, ALL);
	for (int k = 0; k < 2; k++) {
		// A small picture of a bus on both faces.
		Frame q = k ? Frame{ f.at(0.58f, 0, 0), -f.r, f.up, -f.n } : f;
		s.m.panel(q, 0.14f, 2.42f, 0.46f, 2.7f, white, 0.024f);
		s.m.panel(q, 0.17f, 2.54f, 0.43f, 2.66f, blue, 0.026f);
		s.m.panel(q, 0.17f, 2.38f, 0.23f, 2.44f, white, 0.025f);
		s.m.panel(q, 0.37f, 2.38f, 0.43f, 2.44f, white, 0.025f);
	}
	if (s.near()) {
		Keep keep(s, true);
		s.m.box(f, -0.17f, 1.2f, 0.03f, 0.17f, 1.75f, 0.07f, white, ALL);
		Paint ad(PLAIN);
		ad.mode = ADVERT;
		ad.a = 15;
		s.m.quad(f.at(-0.15f, 1.22f, 0.075f), f.at(0.15f, 1.22f, 0.075f), f.at(0.15f, 1.73f, 0.075f), f.at(-0.15f, 1.73f, 0.075f), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), ad);
	}
	s.solid_box(f, -0.05f, 0, -0.05f, 0.05f, 2.9f, 0.05f);
}

void bus_shelter(Site &s, const Frame &w, float len) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_339(s, false);
	Mesher &m = s.m;
	Paint metal(PLAIN, hex(0x3a4046), METAL);
	float a = -len * 0.5f, b = len * 0.5f, back = -0.75f, front = 0.65f, h = 2.35f;
	m.box(w, a - 0.1f, h, back - 0.1f, b + 0.1f, h + 0.12f, front + 0.15f, metal, ALL);
	Paint glass(PLAIN, hex(0xa8c0bc));
	int n = std::max(2, (int)std::round(len / 1.35f));
	for (int k = 0; k <= n; k++) {
		float u = a + len * k / n;
		m.box(w, u - 0.035f, 0, back - 0.035f, u + 0.035f, h, back + 0.035f, metal, SIDES);
	}
	if (s.near()) {
		Keep keep(s, true);
		for (int k = 0; k < n; k++) {
			float u = a + len * k / n;
			s.out.glass.quad(w.at(u + 0.04f, 0.2f, back), w.at(u + len / n - 0.04f, 0.2f, back), w.at(u + len / n - 0.04f, h - 0.1f, back), w.at(u + 0.04f, h - 0.1f, back), glass);
			m.box(w, u, 1.35f, back - 0.02f, u + len / n, 1.39f, back + 0.02f, metal, FRONT | BACK | TOP);
		}
		// End panel with a poster lit from inside.
		m.box(w, b - 0.08f, 0.25f, back, b + 0.08f, 2.1f, back + 1.2f, metal, ALL);
		Paint ad(PLAIN);
		ad.mode = ADVERT;
		ad.a = (uint8_t)(8 + s.rng.i(6));
		Frame r{ w.at(b + 0.085f, 0, back + 1.2f), -w.n, w.up, w.r }, l{ w.at(b - 0.085f, 0, back), w.n, w.up, -w.r };
		for (const Frame &f : { r, l }) {
			m.quad(f.at(0.06f, 0.32f), f.at(1.14f, 0.32f), f.at(1.14f, 2.04f), f.at(0.06f, 2.04f), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), ad, 1, 1, Vector2(1, 1));
		}
		// A seat along the back.
		m.box(w, a + 0.3f, 0.5f, back + 0.12f, b - 0.6f, 0.55f, back + 0.42f, Paint(PLAIN, hex(0xb03a30), GLOSS), ALL);
		m.quad(w.at(a + 0.2f, h - 0.005f, back + 0.4f), w.at(b - 0.2f, h - 0.005f, back + 0.4f), w.at(b - 0.2f, h - 0.005f, back + 0.52f), w.at(a + 0.2f, h - 0.005f, back + 0.52f), glow(hex(0xf0f4ff), 160));
	}
	s.light(w.at(0, h - 0.15f, 0), Color(0.9f, 0.95f, 1.0f), 5.0f);
	s.solid_box(w, a, 0, back - 0.05f, b, h, back + 0.05f);
	s.solid_box(w, b - 0.08f, 0, back, b + 0.08f, h, back + 1.2f);
}

void bicycle_stand(Site &s, const Frame &w, int n) {
	if (s.lod > 0) {
		return;
	}
	Keep keep_379(s, true);
	Paint p(PLAIN, hex(0xa8acb0), METAL);
	for (int k = 0; k < n; k++) {
		float u = (k - (n - 1) * 0.5f) * 0.9f;
		s.m.rod(w.at(u, 0, -0.35f), w.at(u, 0.75f, -0.35f), 0.022f, 0.022f, 6, p);
		s.m.rod(w.at(u, 0.75f, -0.36f), w.at(u, 0.75f, 0.36f), 0.022f, 0.022f, 6, p);
		s.m.rod(w.at(u, 0.75f, 0.35f), w.at(u, 0, 0.35f), 0.022f, 0.022f, 6, p);
		if (s.rng.chance(0.6f)) {
			s.prop(P_BICYCLE, w.at(u + 0.14f, 0, 0), yaw_of(w.r));
		}
	}
}

void post_box(Mesher &m, const Frame &w, int look) {
	static const uint32_t colours[] = { 0xb5251c, 0xe0b020, 0x1f4a8a, 0xb5251c, 0xe0b020, 0x2a6a4a };
	Paint p(PLAIN, hex(colours[look % 6]), GLOSS), dark(PLAIN, hex(0x101214));
	if (look % 2 == 0) {
		m.lathe(w.at(0, 0), { Vector2(0.25f, 0), Vector2(0.25f, 0.14f) }, 14, dark);
		m.lathe(w.at(0, 0), { Vector2(0.235f, 0.14f), Vector2(0.235f, 1.35f), Vector2(0.28f, 1.38f), Vector2(0.28f, 1.44f), Vector2(0.2f, 1.53f), Vector2(0, 1.57f) }, 14, p);
		m.box(w, -0.13f, 1.14f, 0.2f, 0.13f, 1.18f, 0.245f, dark, FRONT);
		m.box(w, -0.1f, 0.85f, 0.2f, 0.1f, 1.08f, 0.243f, Paint(PLAIN, hex(0xf0f0ec)), FRONT);
	} else {
		m.box(w, -0.05f, 0, -0.05f, 0.05f, 0.75f, 0.05f, dark, SIDES);
		m.box(w, -0.25f, 0.7f, -0.18f, 0.25f, 1.4f, 0.18f, p, ALL);
		m.moulding(w, { Vector2(-0.25f, 0.18f), Vector2(0.25f, 0.18f), Vector2(0.25f, -0.18f), Vector2(-0.25f, -0.18f) }, true, 1.4f, { Vector2(0.03f, 0), Vector2(-0.18f, 0.1f) }, p);
		m.box(w, -0.18f, 1.22f, 0.18f, 0.18f, 1.27f, 0.185f, dark, FRONT);
		m.box(w, -0.16f, 0.85f, 0.18f, 0.16f, 1.12f, 0.184f, Paint(PLAIN, hex(0xf0f0ec)), FRONT);
	}
}

void phone_box(Site &s, const Frame &w, int look) {
	if (s.lod > 0) {
		return;
	}
	Keep keep_413(s, true);
	static const uint32_t colours[] = { 0x8a1f1a, 0x4a5a64, 0x2a5a8a, 0x3a6a5a, 0x50565a, 0x1f5a7a };
	Paint p(PLAIN, hex(colours[look % 6]), GLOSS);
	float a = 0.45f, h = 2.3f;
	s.m.box(w, -a, 0, -a, a, 0.12f, a, p.shaded(0.6f), ALL);
	for (float u : { -a, a - 0.08f }) {
		for (float n : { -a, a - 0.08f }) {
			s.m.box(w, u, 0.12f, n, u + 0.08f, h, n + 0.08f, p, SIDES);
		}
	}
	s.m.box(w, -a - 0.04f, h, -a - 0.04f, a + 0.04f, h + 0.22f, a + 0.04f, p, ALL);
	std::vector<Vector2> plan = { Vector2(-a, a), Vector2(a, a), Vector2(a, -a), Vector2(-a, -a) };
	s.m.moulding(w, plan, true, h + 0.22f, { Vector2(0, 0), Vector2(-0.2f, 0.12f), Vector2(-a, 0.16f) }, p);
	Paint glass(PLAIN, hex(0xb0c4c0));
	for (int k = 0; k < 4; k++) {
		Frame f = side_of(w, -a, -a, a, a, k);
		s.out.glass.quad(f.at(0.08f, 0.5f, -0.04f), f.at(a * 2 - 0.08f, 0.5f, -0.04f), f.at(a * 2 - 0.08f, h - 0.05f, -0.04f), f.at(0.08f, h - 0.05f, -0.04f), glass);
		s.m.box(f, 0.08f, 0.12f, -0.06f, a * 2 - 0.08f, 0.5f, -0.02f, p, FRONT | BACK | TOP);
		for (int j = 1; j < 6; j++) {
			float v = 0.5f + (h - 0.55f) * j / 6.0f;
			s.m.box(f, 0.08f, v - 0.012f, -0.05f, a * 2 - 0.08f, v + 0.012f, -0.03f, p, FRONT | BACK);
		}
	}
	s.m.box(w, -0.2f, 1.0f, -a + 0.08f, 0.2f, 1.65f, -a + 0.25f, Paint(PLAIN, hex(0x24282c)), ALL);
	s.m.quad(w.at(-0.2f, h - 0.01f, -0.2f), w.at(0.2f, h - 0.01f, -0.2f), w.at(0.2f, h - 0.01f, 0.2f), w.at(-0.2f, h - 0.01f, 0.2f), glow(hex(0xfff0d0), 170));
	s.solid_box(w, -a, 0, -a, a, h, a);
}

void kiosk(Site &s, const Frame &w, int look) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_445(s, false);
	Mesher &m = s.m;
	static const uint32_t colours[] = { 0x1f3a30, 0x2a3a5a, 0x5a2420, 0x3a3a3a };
	Paint p(PLAIN, hex(colours[look % 4]), GLOSS);
	float a = 1.3f, b = 0.9f, h = 2.45f;
	m.box(w, -a, 0, -b, a, 0.95f, b, p, SIDES, 0.7f, 1.0f);
	m.box(w, -a, 0.95f, -b, a, h, b - 0.25f, p, LEFT | RIGHT | BACK);
	for (float u : { -a, a - 0.1f }) {
		m.box(w, u, 0.95f, b - 0.3f, u + 0.1f, h, b, p, SIDES);
	}
	Paint inside(PLAIN);
	inside.mode = SHOP;
	inside.a = 13;
	m.quad(w.at(-a + 0.1f, 0.95f, b - 0.15f), w.at(a - 0.1f, 0.95f, b - 0.15f), w.at(a - 0.1f, h, b - 0.15f), w.at(-a + 0.1f, h, b - 0.15f), Vector2(0.1f, 0.95f), Vector2(a * 2 - 0.1f, 0.95f), Vector2(a * 2 - 0.1f, h), Vector2(0.1f, h), inside, 1, 1, Vector2(a * 2, h));
	m.box(w, -a - 0.05f, 0.95f, b - 0.1f, a + 0.05f, 1.0f, b + 0.25f, Paint(BOARDS, hex(0xa07a50)), ALL);
	m.box(w, -a - 0.2f, h, -b - 0.2f, a + 0.2f, h + 0.3f, b + 0.2f, p, ALL);
	sign(s, w, -1.0f, h + 0.03f, 1.0f, h + 0.28f, b + 0.21f, 52 + look % 4);
	awning(s, w, -a, a, h, 1.0f, hex(0x9a2a24), true);
	if (s.near()) {
		Keep keep(s, true);
		// Newspapers and flowers on the counter.
		for (int k = 0; k < 5; k++) {
			float u = -a + 0.3f + 0.5f * k;
			m.box(w, u, 1.0f, b - 0.05f, u + 0.32f, 1.04f + 0.02f * (k % 3), b + 0.2f, Paint(PLAIN, k % 2 ? hex(0xe8e4d8) : hex(0xc8c4b8)), OPEN);
		}
	}
	s.solid_box(w, -a, 0, -b, a, h, b);
	s.light(w.at(0, 2.2f, b + 0.4f), Color(1.0f, 0.85f, 0.62f), 5.0f);
}

void billboard(Site &s, const Frame &w, float len, float h, float up, int number) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_479(s, false);
	Mesher &m = s.m;
	Paint steel(PLAIN, hex(0x3c4246), METAL);
	float a = -len * 0.5f;
	m.box(w, a - 0.12f, up - 0.12f, -0.16f, -a + 0.12f, up + h + 0.12f, 0.0f, steel, ALL);
	Paint ad(PLAIN);
	ad.mode = ADVERT;
	ad.a = (uint8_t)number;
	m.quad(w.at(a, up, 0.012f), w.at(-a, up, 0.012f), w.at(-a, up + h, 0.012f), w.at(a, up + h, 0.012f), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), ad);
	for (float u : { a * 0.6f, -a * 0.6f }) {
		m.box(w, u - 0.09f, -0.2f, -0.34f, u + 0.09f, up + h * 0.8f, -0.16f, steel, SIDES);
		s.solid_box(w, u - 0.09f, 0, -0.34f, u + 0.09f, up + h, -0.16f);
	}
	if (s.near()) {
		Keep keep(s, true);
		for (float u : { a * 0.55f, -a * 0.55f }) {
			m.rod(w.at(u, up - 0.1f, 0), w.at(u, up - 0.25f, 0.8f), 0.02f, 0.02f, 4, steel);
			m.box(w, u - 0.2f, up - 0.3f, 0.75f, u + 0.2f, up - 0.2f, 0.9f, steel, SIDES | BOTTOM);
			m.deck(w, u - 0.17f, 0.77f, u + 0.17f, 0.88f, up - 0.195f, glow(hex(0xfff2dc), 200));
		}
	}
}

void advert_pillar(Site &s, const Frame &w, int number) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_506(s, false);
	Paint p(PLAIN, hex(0x23332c), GLOSS);
	int n = s.lod ? 6 : 14;
	s.m.lathe(w.at(0, 0), { Vector2(0.68f, 0), Vector2(0.68f, 0.3f), Vector2(0.62f, 0.36f) }, n, p);
	Paint ad(PLAIN);
	ad.mode = ADVERT;
	for (int k = 0; k < n; k++) {
		float g0 = 6.2832f * k / n, g1 = 6.2832f * (k + 1) / n;
		int part = k * 3 / n;
		float t0 = (float)(k * 3 % n) / n, t1 = t0 + 3.0f / n;
		ad.a = (uint8_t)(8 + (number + part) % 6);
		Vector3 a(std::sin(g0) * 0.6f, 0, std::cos(g0) * 0.6f), b(std::sin(g1) * 0.6f, 0, std::cos(g1) * 0.6f);
		Vector3 o = w.at(0, 0);
		s.m.quad(o + a + Vector3(0, 0.36f, 0), o + b + Vector3(0, 0.36f, 0), o + b + Vector3(0, 2.7f, 0), o + a + Vector3(0, 2.7f, 0), Vector2(t0, 1), Vector2(std::fmin(t1, 1.0f), 1), Vector2(std::fmin(t1, 1.0f), 0), Vector2(t0, 0), ad);
	}
	s.m.lathe(w.at(0, 2.7f), { Vector2(0.62f, 0), Vector2(0.78f, 0.08f), Vector2(0.78f, 0.2f), Vector2(0.55f, 0.42f), Vector2(0.2f, 0.66f), Vector2(0.06f, 0.75f), Vector2(0, 0.95f) }, n, p);
	s.solid_box(w, -0.6f, 0, -0.6f, 0.6f, 3.0f, 0.6f);
}

void hydrant(Mesher &m, const Vector3 &at, Color c) {
	Paint p(PLAIN, c, GLOSS);
	m.lathe(at, { Vector2(0.15f, 0), Vector2(0.15f, 0.05f), Vector2(0.1f, 0.07f), Vector2(0.1f, 0.5f), Vector2(0.13f, 0.52f), Vector2(0.13f, 0.57f), Vector2(0.09f, 0.66f), Vector2(0.03f, 0.72f), Vector2(0, 0.74f) }, 9, p);
	m.rod(at + Vector3(-0.18f, 0.4f, 0), at + Vector3(0.18f, 0.4f, 0), 0.05f, 0.05f, 7, p, true);
}

void cabinet(Mesher &m, const Frame &w, Color c) {
	Paint p(PLAIN, c, GLOSS);
	m.box(w, -0.55f, 0, -0.2f, 0.55f, 0.08f, 0.2f, Paint(CONCRETE, hex(0xa8a49c)), OPEN);
	m.box(w, -0.52f, 0.08f, -0.18f, 0.52f, 1.2f, 0.18f, p, OPEN, 0.8f, 1.0f);
	m.box(w, -0.55f, 1.2f, -0.21f, 0.55f, 1.25f, 0.21f, p, ALL);
	m.panel(w, -0.006f, 0.12f, 0.006f, 1.16f, p.shaded(0.3f), 0.182f);
	m.panel(w, 0.05f, 0.6f, 0.08f, 0.75f, p.shaded(0.4f), 0.183f);
}

static void ring(Mesher &m, const Vector3 &c, const Vector3 &a, const Vector3 &b, float r, float thick, int n, const Paint &p) {
	for (int k = 0; k < n; k++) {
		float g0 = 6.2832f * k / n, g1 = 6.2832f * (k + 1) / n;
		m.rod(c + a * (std::cos(g0) * r) + b * (std::sin(g0) * r), c + a * (std::cos(g1) * r) + b * (std::sin(g1) * r), thick, thick, 4, p);
	}
}

void prop_mesh(Mesher &m, Mesher &c, int kind) {
	Frame w{ Vector3(), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1) };
	Paint steel(PLAIN, hex(0xa8acb0), METAL), black(PLAIN, hex(0x1c2022), GLOSS);
	switch (kind) {
		case P_BIN: {
			Paint p(PLAIN, hex(0x23332c), GLOSS);
			m.lathe(Vector3(), { Vector2(0.2f, 0), Vector2(0.24f, 0.08f), Vector2(0.24f, 0.82f), Vector2(0.27f, 0.84f), Vector2(0.27f, 0.88f) }, 12, p);
			m.lathe(Vector3(0, 0.88f, 0), { Vector2(0.2f, 0), Vector2(0.2f, 0.12f) }, 12, black);
			m.lathe(Vector3(0, 1.0f, 0), { Vector2(0.27f, 0), Vector2(0.25f, 0.06f), Vector2(0.12f, 0.12f), Vector2(0, 0.13f) }, 12, p);
			m.lathe(Vector3(0, 0.62f, 0), { Vector2(0.243f, 0), Vector2(0.243f, 0.04f) }, 12, Paint(PLAIN, hex(0xc8a850), METAL));
			break;
		}
		case P_CHAIR: {
			Paint p(PLAIN, hex(0x3a4a42), GLOSS), seat(BOARDS, hex(0xa87848));
			for (int k = 0; k < 3; k++) {
				m.box(w, -0.2f, 0.44f, -0.2f + 0.14f * k, 0.2f, 0.46f, -0.08f + 0.14f * k, seat, ALL);
				m.box(w, -0.2f, 0.6f + 0.1f * k, -0.24f, 0.2f, 0.67f + 0.1f * k, -0.22f, seat, ALL);
			}
			for (float u : { -0.19f, 0.19f }) {
				m.rod(w.at(u, 0, 0.2f), w.at(u, 0.45f, -0.2f), 0.012f, 0.012f, 5, p);
				m.rod(w.at(u, 0, -0.22f), w.at(u, 0.45f, 0.18f), 0.012f, 0.012f, 5, p);
				m.rod(w.at(u, 0.45f, -0.2f), w.at(u, 0.9f, -0.25f), 0.012f, 0.012f, 5, p);
			}
			break;
		}
		case P_TABLE: {
			m.lathe(Vector3(0, 0.7f, 0), { Vector2(0, -0.02f), Vector2(0.33f, -0.02f), Vector2(0.33f, 0.02f), Vector2(0, 0.02f) }, 16, Paint(PLAIN, hex(0xd8d4c8), GLOSS));
			m.rod(w.at(0, 0.03f), w.at(0, 0.7f), 0.025f, 0.025f, 7, black);
			m.lathe(Vector3(), { Vector2(0.22f, 0), Vector2(0.21f, 0.025f), Vector2(0.03f, 0.05f) }, 12, black);
			break;
		}
		case P_BOARD: {
			// A board that folds, chalked with today's dishes.
			Paint wood(BOARDS, hex(0x6a4428)), slate(PLAIN, hex(0x1a1f1e));
			for (int k = 0; k < 2; k++) {
				Frame f = k ? w.turned(2) : w;
				Vector3 a = f.at(-0.3f, 0, 0.26f), b = f.at(0.3f, 0, 0.26f), t0 = f.at(0.3f, 1.0f, 0.02f), t1 = f.at(-0.3f, 1.0f, 0.02f);
				m.both(a, b, t0, t1, wood);
				Vector3 n = (b - a).cross(t1 - a).normalized() * 0.008f;
				m.quad(a.lerp(t0, 0.09f) + n, b.lerp(t1, 0.09f) + n, t0.lerp(a, 0.09f) + n, t1.lerp(b, 0.09f) + n, slate);
				for (int j = 0; j < 5; j++) {
					float v = 0.75f - 0.13f * j, z = 0.26f - 0.24f * v;
					float half = 0.2f - 0.03f * (j % 3);
					Vector3 p = f.at(-half, v, z) + n * 1.6f, q = f.at(half, v, z) + n * 1.6f, up = (t1 - a).normalized() * (j == 0 ? 0.05f : 0.018f);
					m.quad(p, q, q + up, p + up, Paint(PLAIN, j == 0 ? hex(0xe8c860) : hex(0xd8d8d0)));
				}
			}
			break;
		}
		case P_WHEELIE: {
			Paint p(PLAIN, hex(0x2c3a34), GLOSS);
			for (int k = 0; k < 4; k++) {
				Frame a = side_of(w, -0.22f, -0.26f, 0.22f, 0.26f, k), b = side_of(w, -0.28f, -0.33f, 0.28f, 0.35f, k);
				float la = k % 2 ? 0.52f : 0.44f, lb = k % 2 ? 0.68f : 0.56f;
				m.quad(a.at(0, 0.08f), a.at(la, 0.08f), b.at(lb, 0.95f), b.at(0, 0.95f), p);
			}
			m.box(w, -0.3f, 0.95f, -0.36f, 0.3f, 1.02f, 0.38f, p.shaded(1.3f), ALL);
			m.box(w, -0.25f, 0.92f, -0.42f, 0.25f, 0.96f, -0.36f, p, ALL);
			for (float u : { -0.24f, 0.2f }) {
				m.rod(w.at(u, 0.1f, -0.24f), w.at(u + 0.05f, 0.1f, -0.24f), 0.1f, 0.1f, 10, black, true);
			}
			break;
		}
		case P_BICYCLE: {
			Paint p(PLAIN, hex(0x2a5a78), GLOSS), tyre(PLAIN, hex(0x141414));
			Vector3 r(0, 0, 1), up(0, 1, 0);
			for (float z : { -0.52f, 0.52f }) {
				ring(m, Vector3(0, 0.34f, z), r, up, 0.33f, 0.016f, 14, tyre);
				for (int k = 0; k < 4; k++) {
					float g = 0.785f * k;
					Vector3 d = (r * std::cos(g) + up * std::sin(g)) * 0.32f;
					m.rod(Vector3(0, 0.34f, z) - d, Vector3(0, 0.34f, z) + d, 0.002f, 0.002f, 3, steel);
				}
			}
			Vector3 crank(0, 0.3f, -0.06f), seat(0, 0.82f, -0.2f), head(0, 0.78f, 0.36f), low(0, 0.62f, 0.4f), rear(0, 0.34f, -0.52f), front(0, 0.34f, 0.52f);
			m.rod(crank, seat, 0.016f, 0.016f, 5, p);
			m.rod(seat, head, 0.016f, 0.016f, 5, p);
			m.rod(crank, low, 0.018f, 0.018f, 5, p);
			m.rod(rear, crank, 0.011f, 0.011f, 5, p);
			m.rod(rear, seat, 0.01f, 0.01f, 5, p);
			m.rod(front, head, 0.013f, 0.013f, 5, p);
			m.rod(head, Vector3(0, 0.98f, 0.33f), 0.012f, 0.012f, 5, steel);
			m.rod(Vector3(-0.26f, 1.0f, 0.3f), Vector3(0.26f, 1.0f, 0.3f), 0.012f, 0.012f, 5, black);
			m.box(w, -0.07f, 0.9f, -0.34f, 0.07f, 0.95f, -0.08f, black, ALL);
			m.rod(seat, Vector3(0, 0.92f, -0.22f), 0.012f, 0.012f, 5, steel);
			ring(m, crank, r, up, 0.09f, 0.008f, 9, steel);
			break;
		}
		case P_POT:
			m.lathe(Vector3(), { Vector2(0.17f, 0), Vector2(0.24f, 0.4f), Vector2(0.27f, 0.41f), Vector2(0.27f, 0.47f), Vector2(0.21f, 0.47f), Vector2(0, 0.43f) }, 12, Paint(PLAIN, hex(0xa8623e)));
			for (int k = 0; k < 6; k++) {
				float g = 1.05f * k;
				Vector3 d(std::cos(g), 0, std::sin(g)), side(-d.z, 0, d.x);
				card(c, Vector3(0, 0.36f, 0) + d * 0.08f, side, (Vector3(0, 1, 0) + d * (0.2f + 0.1f * (k % 3))).normalized(), 0.62f, 0.7f, cut(LEAVES, Color(0.5f, 0.5f, 0.45f)), (float)(k % 4));
			}
			break;
		case P_CRATE:
			m.box(w, -0.3f, 0, -0.2f, 0.3f, 0.28f, 0.2f, Paint(BOARDS, hex(0xb89468)), OPEN);
			m.box(w, -0.27f, 0.22f, -0.17f, 0.27f, 0.32f, 0.17f, Paint(PLAIN, hex(0xc86a28)), OPEN);
			break;
		case P_PARASOL: {
			m.rod(w.at(0, 0), w.at(0, 2.5f), 0.022f, 0.02f, 7, Paint(BOARDS, hex(0xb08050)));
			m.lathe(Vector3(), { Vector2(0.26f, 0), Vector2(0.24f, 0.09f), Vector2(0.05f, 0.12f) }, 10, Paint(CONCRETE, hex(0xa8a49c)));
			Paint a(PLAIN, hex(0xe8e0cc));
			for (int k = 0; k < 8; k++) {
				float g0 = 0.7854f * k, g1 = 0.7854f * (k + 1);
				Vector3 p(std::sin(g0) * 1.3f, 2.15f, std::cos(g0) * 1.3f), q(std::sin(g1) * 1.3f, 2.15f, std::cos(g1) * 1.3f), t(0, 2.55f, 0);
				m.tri(p, q, t, Vector2(0, 0), Vector2(1, 0), Vector2(0.5f, 1.3f), a);
				m.tri(q, p, t, Vector2(0, 0), Vector2(1, 0), Vector2(0.5f, 1.3f), a.shaded(0.7f));
				m.both(p - Vector3(0, 0.16f, 0), q - Vector3(0, 0.16f, 0), q, p, a.shaded(0.95f));
			}
			break;
		}
		case P_CONE:
			m.box(w, -0.18f, 0, -0.18f, 0.18f, 0.04f, 0.18f, Paint(PLAIN, hex(0xc84a18)), OPEN);
			m.lathe(Vector3(0, 0.04f, 0), { Vector2(0.13f, 0), Vector2(0.09f, 0.22f) }, 12, Paint(PLAIN, hex(0xe0561c)));
			m.lathe(Vector3(0, 0.04f, 0), { Vector2(0.09f, 0.22f), Vector2(0.065f, 0.36f) }, 12, Paint(PLAIN, hex(0xf2f2ee)));
			m.lathe(Vector3(0, 0.04f, 0), { Vector2(0.065f, 0.36f), Vector2(0.03f, 0.58f), Vector2(0, 0.58f) }, 12, Paint(PLAIN, hex(0xe0561c)));
			break;
		case P_STOOL:
			m.lathe(Vector3(0, 0.7f, 0), { Vector2(0, -0.03f), Vector2(0.17f, -0.03f), Vector2(0.17f, 0.02f), Vector2(0, 0.03f) }, 12, Paint(BOARDS, hex(0xa87848)));
			for (int k = 0; k < 4; k++) {
				float g = 0.785f + 1.571f * k;
				m.rod(Vector3(std::cos(g) * 0.2f, 0, std::sin(g) * 0.2f), Vector3(std::cos(g) * 0.11f, 0.68f, std::sin(g) * 0.11f), 0.013f, 0.013f, 5, black);
			}
			break;
		case P_NEWS:
			m.box(w, -0.22f, 0.3f, -0.18f, 0.22f, 1.05f, 0.18f, Paint(PLAIN, hex(0x2a4f7a), GLOSS), ALL);
			m.box(w, -0.03f, 0, -0.1f, 0.03f, 0.3f, 0.1f, black, SIDES);
			m.panel(w, -0.17f, 0.55f, 0.17f, 0.95f, Paint(PLAIN, hex(0xe8e8e0)), 0.185f);
			break;
	}
}

void scaffolding(Site &s, const Frame &w, float len, float h) {
	if (s.lod > 0) {
		return;
	}
	Keep keep_685(s, true);
	Paint tube(PLAIN, hex(0x9a9ea0), METAL), plank(BARN, Color(0.6f, 0.55f, 0.5f));
	int n = std::max(1, (int)std::round(len / 2.1f)), m = (int)(h / 2.0f);
	for (int i = 0; i <= n; i++) {
		float u = len * i / n;
		for (float z : { 0.25f, 1.25f }) {
			s.m.rod(w.at(u, 0, z), w.at(u, h + 1.0f, z), 0.025f, 0.025f, 5, tube);
		}
		for (int j = 1; j <= m; j++) {
			s.m.rod(w.at(u, j * 2.0f - 0.05f, 0.05f), w.at(u, j * 2.0f - 0.05f, 1.35f), 0.022f, 0.022f, 4, tube);
		}
		if (i < n && i % 2 == 0) {
			s.m.rod(w.at(u, 0, 1.27f), w.at(len * (i + 1) / n, h, 1.27f), 0.02f, 0.02f, 4, tube);
		}
	}
	for (int j = 1; j <= m; j++) {
		float v = j * 2.0f;
		s.m.box(w, 0, v, 0.28f, len, v + 0.05f, 1.22f, plank, ALL);
		for (float r : { 0.5f, 1.0f }) {
			s.m.rod(w.at(-0.1f, v + r, 1.28f), w.at(len + 0.1f, v + r, 1.28f), 0.022f, 0.022f, 4, tube);
		}
		s.m.box(w, 0, v + 0.05f, 1.2f, len, v + 0.2f, 1.23f, plank, FRONT | BACK | TOP);
	}
	if (s.rng.chance(0.6f)) {
		Paint net = cut(NET, s.rng.chance(0.5f) ? hex(0x4a6a52) : hex(0x9ca2a6));
		s.cut.quad(w.at(0, 2.0f, 1.32f), w.at(len, 2.0f, 1.32f), w.at(len, h + 0.9f, 1.32f), w.at(0, h + 0.9f, 1.32f), Vector2(0, 0), Vector2(len, 0), Vector2(len, h), Vector2(0, h), net);
	}
	for (int i = 0; i <= n; i++) {
		float u = len * i / n;
		s.solid_box(w, u - 0.05f, 0, 0.2f, u + 0.05f, 2.5f, 1.3f);
	}
}

} // namespace kit

// --- A street ----------------------------------------------------------------

namespace kit {

enum District { COUNTRY = 0, VILLAGE = 1, TOWN_CENTRE = 2, CITY_CENTRE = 3, OLD_QUARTER = 4, APARTMENTS = 5, SUBURB = 6, INDUSTRY = 7, FARM = 8 };

static uint64_t mix(uint64_t a, uint64_t b) {
	uint64_t z = a ^ (b * 0x9E3779B97F4A7C15ull + 0x632BE59BD9B4E019ull);
	z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
	z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
	return z ^ (z >> 31);
}

static void wire(Site &s, const Vector3 &a, const Vector3 &b, float sag) {
	const int n = s.lod ? 3 : 8;
	Paint p(PLAIN, hex(0x101214));
	Vector3 from = a;
	for (int k = 1; k <= n; k++) {
		float t = (float)k / n;
		Vector3 to = a.lerp(b, t) - Vector3(0, sag * 4.0f * t * (1.0f - t), 0);
		s.m.rod(from, to, 0.013f, 0.013f, 3, p);
		from = to;
	}
}

void furnish_street(Site &s, const StreetSide &st) {
	size_t count = st.kerb.size();
	if (count < 2) {
		return;
	}
	std::vector<float> at(count);
	at[0] = st.s0;
	for (size_t i = 1; i < count; i++) {
		at[i] = at[i - 1] + (st.kerb[i] - st.kerb[i - 1]).length();
	}
	float s1 = at.back();
	// The drives of houses that come out here: nothing stands in their way.
	std::vector<float> ways;
	for (size_t k = 0; k + 5 < s.out.drives.size(); k += 6) {
		const Vector3 p(s.out.drives[k + 3], 0, s.out.drives[k + 5]);
		float best = st.pave + 3.0f, where = -1.0f;
		for (size_t i = 1; i < count; i++) {
			Vector3 a = st.kerb[i - 1], b = st.kerb[i];
			a.y = b.y = 0;
			const float len2 = std::fmax((b - a).length_squared(), 1e-6f), g = std::fmin(std::fmax((p - a).dot(b - a) / len2, 0.0f), 1.0f), far = (a + (b - a) * g - p).length();
			if (far < best) {
				best = far;
				where = at[i - 1] + (at[i] - at[i - 1]) * g;
			}
		}
		if (where >= 0.0f) {
			ways.push_back(where);
		}
	}
	auto way_free = [&](float x, float room) {
		for (float w : ways) {
			if (std::fabs(x - w) < 1.6f + room) {
				return false;
			}
		}
		return true;
	};
	auto free_at = [&](float x, float room) {
		if (!way_free(x, std::fmax(room, 0.2f))) {
			return false;
		}
		if (x < 9.0f + room || x > st.length - 9.0f - room) {
			return false;
		}
		for (size_t k = 0; k + 1 < st.clear.size(); k += 2) {
			if (x > st.clear[k] - room && x < st.clear[k + 1] + room) {
				return false;
			}
		}
		return true;
	};
	// A frame on the kerb: out points back at the road, so that right runs along it.
	auto frame = [&](float x, float in) {
		size_t i = 1;
		while (i + 1 < count && at[i] < x) {
			i++;
		}
		float t = (x - at[i - 1]) / std::fmax(at[i] - at[i - 1], 0.01f);
		Vector3 p = st.kerb[i - 1].lerp(st.kerb[i], t), a = st.away[i - 1].lerp(st.away[i], t).normalized();
		Vector3 n = -a;
		return Frame{ p + a * in, Vector3(0, 1, 0).cross(n), Vector3(0, 1, 0), n };
	};
	bool centre = st.district == TOWN_CENTRE || st.district == CITY_CENTRE;
	bool old = st.district == OLD_QUARTER || st.district == VILLAGE;
	bool homes = st.district == SUBURB || st.district == APARTMENTS;
	Rng whole(mix(st.seed, 77));
	int look = st.district == INDUSTRY ? 0 : old ? (s.style == 4 ? 0 : 1) : homes ? (s.style == 4 || s.style == 3 ? 0 : 2) : s.style == 4 ? 0 : whole.chance(0.5f) ? 2 : 0;
	float high = look == 1 ? 4.6f : look == 2 ? 6.0f : centre ? 8.5f : 7.5f;
	float gap = look == 1 ? 24.0f : 30.0f;
	bool avenue = st.pave > 2.7f && (centre || homes) && whole.chance(0.55f);
	int tree_kind = s.style == 3 ? 3 : 1;
	if (s.lod < 2 && st.district >= 2 && st.district <= 4) {
		// Paved on from the back of the pavement to the walls, so that no bare earth shows between.
		Paint slabs(PAVING, Color(0.82f, 0.86f, 0.92f));
		float in = st.pave - 0.06f, out = st.pave + 2.7f;
		for (size_t i = 1; i < count; i++) {
			float a = std::fmax(at[i - 1], 9.0f), b = std::fmin(at[i], st.length - 9.0f);
			if (b - a < 0.2f || !free_at((a + b) * 0.5f, (b - a) * 0.5f)) {
				continue;
			}
			Frame p = frame(a, in), q = frame(b, in), p2 = frame(a, out), q2 = frame(b, out);
			Vector3 low(0, -0.012f, 0), lower(0, -0.07f, 0);
			Vector3 c0 = p.o + low, c1 = q.o + low, c2 = q2.o + lower, c3 = p2.o + lower;
			if ((c1 - c0).cross(c3 - c0).y < 0.0f) {
				s.m.quad(c1, c0, c3, c2, Vector2(b, in), Vector2(a, in), Vector2(a, out), Vector2(b, out), slabs);
			} else {
				s.m.quad(c0, c1, c2, c3, Vector2(a, in), Vector2(b, in), Vector2(b, out), Vector2(a, out), slabs);
			}
		}
	}
	// Lamps, spread evenly over the length of the street, so that a short one has its own as well. The row of each
	// side begins at the other end, so that there is one at every corner of a crossing, and one that would stand in somebody's way moves along a little.
	float low = 4.0f, top = st.length - 4.0f; // between the junctions
	for (size_t k = 0; k + 1 < st.clear.size(); k += 2) {
		if (st.clear[k] <= 0.0f) {
			low = std::fmax(low, st.clear[k + 1]);
		}
		if (st.clear[k + 1] >= st.length) {
			top = std::fmin(top, st.clear[k]);
		}
	}
	float room = top - low;
	int lamps = room < 1.0f ? 0 : std::max(1, (int)std::round(room / gap));
	std::vector<float> posts;
	for (int k = 0; k < lamps; k++) {
		float x = -1.0f;
		for (float nudge : { 0.0f, 3.0f, -3.0f, 6.0f, -6.0f, 9.0f, -9.0f }) {
			float from = std::fmin(1.5f, room * 0.2f) + room * k / lamps;
			float to = (st.side > 0 ? low + from : top - from) + nudge;
			if (free_at(to, -4.0f)) {
				x = to;
				break;
			}
		}
		if (x > 0.0f) {
			posts.push_back(x);
		}
		if (x < st.s0 || x >= s1) {
			continue;
		}
		Frame w = frame(x, 0.45f);
		Color warm = look == 1 || look == 2 ? Color(1.0f, 0.68f, 0.36f) : Color(1.0f, 0.8f, 0.56f);
		{
			// The light on the road, seen from far away.
			Frame a = frame(x - 6.0f, 0.45f), b = frame(x + 6.0f, 0.45f);
			Vector3 along = (b.o - a.o) * 0.5f, c = w.at(0, 0.03f, look == 1 ? 0.6f : 2.2f);
			if (along.dot(w.r) < 0.0f) {
				along = -along;
			}
			float wide = look == 1 ? 8.0f : 13.0f;
			along = along.normalized() * wide;
			Vector3 out = w.n * wide;
			Paint light(PLAIN, warm);
			light.mode = GLOW;
			s.out.glass.quad(c - along + out, c + along + out, c + along - out, c - along - out, Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1), light);
		}
		if (s.lod > 1) {
			continue;
		}
		street_lamp(s.out, w, look, high, 1.7f, s.lod);
		s.light(w.at(0, high - 0.3f, look == 1 ? 0.0f : 1.3f), look == 1 || look == 2 ? Color(1.0f, 0.78f, 0.5f) : Color(1.0f, 0.87f, 0.68f), high * 2.6f);
		s.solid_box(w, -0.09f, 0, -0.09f, 0.09f, high, 0.09f);
		if (whole.chance(0.0f) && s.near() && centre && look != 1) {
			Keep keep(s, true);
			break;
		}
	}
	if (s.lod > 1) {
		return;
	}
	Keep keep_843(s, false);
	// Overhead wires on poles along one side.
	bool wires = st.side > 0 && (st.district == VILLAGE || st.district == SUBURB || st.district == FARM || st.district == INDUSTRY) && s.style != 1 && s.style != 4 && whole.chance(0.55f);
	if (wires) {
		const float span = 36.0f;
		Paint wood(BARN, Color(0.5f, 0.4f, 0.32f));
		for (int k = (int)std::floor((st.s0 - 12.0f) / span); k * span + 12.0f < s1; k++) {
			float x = k * span + 12.0f, next = x + span;
			if (x < st.s0) {
				continue;
			}
			bool here = x > 8.0f && x < st.length - 8.0f && free_at(x, 0.5f);
			if (!here) {
				continue;
			}
			Frame w = frame(x, std::fmax(st.pave - 0.25f, 0.6f));
			s.m.rod(w.at(0, -0.5f), w.at(0, 8.2f), 0.14f, 0.1f, s.lod ? 4 : 8, wood);
			s.m.box(w, -0.05f, 7.5f, -0.9f, 0.05f, 7.62f, 0.9f, wood, ALL);
			s.solid_box(w, -0.13f, 0, -0.13f, 0.13f, 8.0f, 0.13f);
			if (s.near()) {
				Keep keep(s, true);
				for (float n : { -0.8f, -0.3f, 0.3f, 0.8f }) {
					s.m.rod(w.at(0, 7.62f, n), w.at(0, 7.78f, n), 0.035f, 0.045f, 6, Paint(PLAIN, hex(0x5a3a2a), GLOSS), true);
				}
				if (k % 5 == 0) {
					s.m.rod(w.at(0.0f, 6.0f, -0.32f), w.at(0, 6.9f, -0.32f), 0.2f, 0.2f, 10, Paint(PLAIN, hex(0x8a9094), METAL), true);
				}
			}
			if (next < st.length - 8.0f && next <= s1 + span) {
				// The next pole may stand on the next piece: carried on in a straight line it is near enough.
				Frame q = next <= s1 ? frame(next, std::fmax(st.pave - 0.25f, 0.6f)) : w.moved(w.r.dot(st.kerb.back() - st.kerb.front()) > 0 ? span : -span, 0);
				if (next <= s1) {
					for (float n : { -0.8f, -0.3f, 0.3f, 0.8f }) {
						wire(s, w.at(0, 7.78f, n), q.at(0, 7.78f, n), 0.5f);
					}
				}
			}
		}
	}
	if (st.district == COUNTRY || st.district == FARM) {
		return;
	}
	// Everything else has a slot of its own every eight metres.
	const float slot = 8.0f;
	for (int k = (int)std::floor(st.s0 / slot); k * slot < s1; k++) {
		Rng r(mix(st.seed, (uint64_t)(k * 2 + (st.side > 0 ? 1 : 0)) + 1000));
		float x = k * slot + r.f(1.5f, 6.5f);
		if (x < st.s0 || x >= s1 || !free_at(x, 1.6f)) {
			continue;
		}
		float lamp = 99.0f;
		for (float p : posts) {
			lamp = std::fmin(lamp, std::fabs(x - p));
		}
		if (lamp < 1.6f) {
			x += 2.4f;
			if (x >= s1 || !free_at(x, 1.6f)) {
				continue;
			}
		}
		bool view = false;
		for (size_t q = 0; q + 1 < st.view.size(); q += 2) {
			view = view || (x > st.view[q] - 2.0f && x < st.view[q + 1] + 2.0f);
		}
		if (avenue && k % 2 == 0 && !view) {
			Frame w = frame(x, 0.95f);
			s.tree(w.at(0, 0, 0), r.f(0.34f, 0.48f), tree_kind);
			if (s.near()) {
				Keep keep(s, true);
				// An iron grating round its foot.
				s.m.box(w, -0.7f, 0.005f, -0.7f, 0.7f, 0.02f, 0.7f, Paint(SHUTTER, hex(0x2a2c2c), METAL), TOP);
				s.m.box(w, -0.3f, 0.02f, -0.3f, 0.3f, 0.03f, 0.3f, Paint(GRASS, Color(0.25f, 0.2f, 0.15f)), TOP);
			}
			s.solid_box(w, -0.14f, 0, -0.14f, 0.14f, 3.0f, 0.14f);
			continue;
		}
		if (!s.near()) {
			continue;
		}
		float t = r.f();
		Frame w = frame(x, 0.55f);
		if (centre || old) {
			if (t < 0.13f) {
				s.prop(P_BIN, w.at(0, 0, 0), yaw_of(w.n));
			} else if (t < 0.2f && st.pave > 2.4f) {
				Frame b = frame(x, 0.95f).turned(2);
				bench(s.m, b, s.style == 4 ? 2 : 0);
				s.seat(b);
				s.solid_box(b, -0.9f, 0, -0.28f, 0.9f, 0.9f, 0.25f);
			} else if (t < 0.32f) {
				for (int j = -2; j <= 2; j++) {
					Vector3 p = frame(x + j * 1.5f, 0.4f).o;
					bollard(s.m, p, s.style == 4 ? 1 : s.style == 1 || s.style == 3 ? 2 : 0);
					s.solid_box(Frame{ p, w.r, w.up, w.n }, -0.08f, 0, -0.08f, 0.08f, 0.95f, 0.08f);
				}
			} else if (t < 0.38f && st.pave > 2.6f) {
				planter(s, frame(x, 0.9f), 2.0f, 0.7f, 0.5f, s.style == 4 ? Paint(CONCRETE, hex(0xb8b8b4)) : Paint(BOARDS, hex(0x4a5a4a)));
			} else if (t < 0.42f) {
				Frame b = frame(x, 0.6f).turned(2);
				post_box(s.m, b, s.style);
				s.solid_box(b, -0.25f, 0, -0.25f, 0.25f, 1.5f, 0.25f);
			} else if (t < 0.45f && st.pave > 2.8f && !view) {
				phone_box(s, frame(x, 0.95f).turned(2), s.style);
			} else if (t < 0.52f) {
				bicycle_stand(s, frame(x, 0.75f), 4);
			} else if (t < 0.55f) {
				Vector3 p = w.o;
				static const uint32_t c[] = { 0xb03024, 0xb03024, 0xc8a020, 0xb03024, 0x8a9498, 0x2a5a8a };
				hydrant(s.m, p, hex(c[s.style % 6]));
				s.solid_box(Frame{ p, w.r, w.up, w.n }, -0.14f, 0, -0.14f, 0.14f, 0.75f, 0.14f);
			} else if (t < 0.58f && st.pave > 4.0f && !view) {
				advert_pillar(s, frame(x, 1.3f), r.i(6));
			} else if (t < 0.6f && st.pave > 4.5f && !view) {
				kiosk(s, frame(x, 1.6f).turned(2), r.i(4));
			} else if (t < 0.65f && s.style == 4) {
				s.prop(P_NEWS, w.o, yaw_of(-w.n));
			}
		} else {
			if (t < 0.05f) {
				Frame b = w.turned(2);
				post_box(s.m, b, s.style);
				s.solid_box(b, -0.25f, 0, -0.25f, 0.25f, 1.5f, 0.25f);
			} else if (t < 0.13f) {
				Frame b = frame(x, std::fmax(st.pave - 0.3f, 0.5f));
				cabinet(s.m, b, hex(0x3a5a48));
				s.solid_box(b, -0.55f, 0, -0.2f, 0.55f, 1.25f, 0.2f);
			} else if (t < 0.17f) {
				Vector3 p = w.o;
				hydrant(s.m, p, hex(0xb03024));
				s.solid_box(Frame{ p, w.r, w.up, w.n }, -0.14f, 0, -0.14f, 0.14f, 0.75f, 0.14f);
			} else if (t < 0.22f) {
				s.prop(P_BIN, w.o, 0);
			} else if (t < 0.27f && st.district == INDUSTRY && !view) {
				billboard(s, frame(x, st.pave + 0.6f), 5.0f, 2.5f, 1.8f, r.i(8));
			}
		}
		// Small things in the middle of the gap, at the kerb too: a sign on a post, a meter, a bin, bicycles.
		if (centre || old || homes) {
			Rng q(mix(st.seed, (uint64_t)(k * 2 + (st.side > 0 ? 1 : 0)) + 90000));
			float x2 = x + 3.6f, near_lamp = 99.0f;
			for (float p : posts) {
				near_lamp = std::fmin(near_lamp, std::fabs(x2 - p));
			}
			if (x2 < s1 && near_lamp > 1.4f && free_at(x2, 1.2f)) {
				Frame e = frame(x2, 0.42f);
				float g = q.f();
				Paint post(PLAIN, hex(0x7c8286), METAL);
				if (g < (homes ? 0.12f : 0.2f)) {
					s.m.rod(e.at(0, 0, 0), e.at(0, 2.5f, 0), 0.03f, 0.03f, 6, post);
					s.m.rod(e.at(-0.012f, 2.25f, 0), e.at(0.012f, 2.25f, 0), 0.24f, 0.24f, 14, Paint(PLAIN, q.chance(0.5f) ? hex(0x1c4a9a) : hex(0xb02a24), GLOSS), true);
					s.solid_box(e, -0.05f, 0, -0.05f, 0.05f, 2.5f, 0.05f);
				} else if (g < 0.34f && !homes) {
					s.m.rod(e.at(0, 0, 0), e.at(0, 1.05f, 0), 0.03f, 0.03f, 6, post);
					s.m.box(e, -0.11f, 1.02f, -0.07f, 0.11f, 1.42f, 0.07f, Paint(PLAIN, hex(0x3a4248), GLOSS), ALL);
					s.solid_box(e, -0.08f, 0, -0.08f, 0.08f, 1.4f, 0.08f);
				} else if (g < 0.46f && !homes) {
					s.prop(P_BICYCLE, frame(x2, 0.5f).o, yaw_of(e.r));
				} else if (g < (homes ? 0.22f : 0.56f)) {
					s.prop(P_BIN, e.o, yaw_of(e.n));
				} else if (g < 0.64f && centre) {
					Frame c = frame(x2, 0.55f);
					cabinet(s.m, c, hex(0x4a5458));
					s.solid_box(c, -0.55f, 0, -0.2f, 0.55f, 1.25f, 0.2f);
				}
			}
		}
		// Covers in the ground.
		if (r.chance(0.35f)) {
			Frame c = frame(x + 1.2f, st.pave * 0.5f);
			s.m.box(c, -0.3f, 0, -0.22f, 0.3f, 0.012f, 0.22f, Paint(SHUTTER, hex(0x4a4c4c), WORN), TOP);
		}
	}
}

} // namespace kit
