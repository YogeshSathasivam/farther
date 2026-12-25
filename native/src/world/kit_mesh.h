// The building kit's workshop: puts together one mesh out of walls, boxes, roofs and panes.
// Everything is measured in metres. A Frame is a corner with three directions: right and up along a
// wall as seen from outside, and out of it, so every part of a building is laid out as on a drawing.
#pragma once

#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cmath>
#include <cstdint>
#include <vector>

namespace kit {

using godot::Color;
using godot::Vector2;
using godot::Vector3;

// Layers of the texture sheet, in the order of LAYERS in tools/art/build_buildings.py.
enum Layer : uint8_t {
	BRICK_RED, BRICK_OLD, BRICK_YELLOW, BRICK_PAINTED, BRICK_BROWN, RENDER, RENDER_ROUGH, SANDSTONE,
	RUBBLE, RUBBLE_WARM, STONE_OLD, CONCRETE, CONCRETE_SLAB, STONE_PANEL, CLADDING, CORRUGATED,
	TIMBER_DARK, CLAPBOARD, BOARDS, BARN, SHUTTER, SLATE, CLAY, TILE,
	SHINGLE, THATCH, FELT, PAVING, SEAM, COBBLE, BLOCKS, ASPHALT,
	GRAVEL, YARD, GRASS, GRANITE, ASHLAR, WOOD, PLAIN, HEDGE,
};

// What the shader does with a face (game/shaders/kit.gdshader).
enum Mode : uint8_t {
	SOLID = 0, // a texture; `a` is a Finish
	PANE = 1, // the glass of one window; `a` is a window kind and frame colour
	GRID = 2, // a wall with its windows drawn on; as PANE
	SHOP = 3, // the glass of a shop; `a` is what is inside
	SIGN = 4, // a shop sign; `a` is its number
	GLOW = 5, // a lamp; `a` is how bright, 0 to 255
	ADVERT = 6, // a poster or billboard; `a` is its number
	PAINTED = 7, // lines on the ground
};

enum Finish : uint8_t { MATT = 0, GLOSS = 1, METAL = 2, WATER = 3, DARK_GLASS = 4, GOLD = 5, WORN = 6 };

// Patterns of the see-through material (game/shaders/kit_cut.gdshader).
enum Cut : uint8_t { BARS = 0, CHAIN = 1, RAILS = 2, WROUGHT = 3, NET = 4, PICKET = 5, LEAVES = 6, LATTICE = 7, FLOWERS = 8, MESH = 9 };

struct Paint {
	uint8_t layer = PLAIN;
	uint8_t mode = SOLID;
	uint8_t a = 0;
	uint8_t seed = 0;
	Color tint = Color(0.5f, 0.5f, 0.5f);
	Paint() {}
	Paint(uint8_t p_layer) : layer(p_layer) {}
	Paint(uint8_t p_layer, Color p_tint, uint8_t p_finish = 0) : layer(p_layer), a(p_finish), tint(p_tint) {}
	Paint shaded(float k) const {
		Paint p = *this;
		p.tint = Color(tint.r * k, tint.g * k, tint.b * k);
		return p;
	}
};

// A colour as written in a paint chart (0xRRGGBB), ready to tint a neutral layer.
inline Color hex(uint32_t c, float k = 1.0f) {
	auto lin = [](float v) { return v <= 0.04045f ? v / 12.92f : std::pow((v + 0.055f) / 1.055f, 2.4f); };
	return Color(lin(((c >> 16) & 255) / 255.0f) * k, lin(((c >> 8) & 255) / 255.0f) * k, lin((c & 255) / 255.0f) * k);
}

struct Rng {
	uint64_t s;
	explicit Rng(uint64_t seed) : s(seed) {}
	uint64_t next() {
		s += 0x9E3779B97F4A7C15ull;
		uint64_t z = s;
		z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
		z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
		return z ^ (z >> 31);
	}
	float f() { return (float)(next() >> 40) / 16777216.0f; }
	float f(float a, float b) { return a + (b - a) * f(); }
	int i(int n) { return n <= 1 ? 0 : (int)(next() >> 33) % n; }
	bool chance(float p) { return f() < p; }
	template <typename T, size_t N>
	const T &pick(const T (&list)[N]) { return list[i((int)N)]; }
};

struct Frame {
	Vector3 o, r, up, n;
	Vector3 at(float u, float v, float out = 0.0f) const { return o + r * u + up * v + n * out; }
	Frame moved(float u, float v, float out = 0.0f) const { return { at(u, v, out), r, up, n }; }
	// Turned about its up direction: 1 a quarter turn to face its right, 2 its back, 3 its left.
	Frame turned(int quarters) const {
		switch (quarters & 3) {
			case 1: return { o, -n, up, r };
			case 2: return { o, -r, up, -n };
			case 3: return { o, n, up, -r };
		}
		return *this;
	}
	Frame spun(float angle) const {
		float c = std::cos(angle), s = std::sin(angle);
		return { o, r * c - n * s, up, n * c + r * s };
	}
};

// Faces of a box, to leave out those that never show.
enum Side { FRONT = 1, RIGHT = 2, BACK = 4, LEFT = 8, TOP = 16, BOTTOM = 32, SIDES = 15, ALL = 63, OPEN = 31 };

class Mesher {
public:
	std::vector<Vector3> pos, nrm;
	std::vector<Vector2> uv, uv2;
	std::vector<uint8_t> col; // rgba
	std::vector<uint8_t> cus; // layer, mode, a, seed
	std::vector<int32_t> idx;
	uint8_t seed = 0; // of the building now being made

	size_t triangles() const { return idx.size() / 3; }

	int vert(const Vector3 &p, const Vector3 &n, const Vector2 &t, const Vector2 &t2, const Paint &pt, float ao) {
		pos.push_back(p);
		nrm.push_back(n);
		uv.push_back(t);
		uv2.push_back(t2);
		auto b = [](float v) { return (uint8_t)std::fmin(std::fmax(v * 255.0f + 0.5f, 0.0f), 255.0f); };
		col.insert(col.end(), { b(pt.tint.r), b(pt.tint.g), b(pt.tint.b), b(ao) });
		cus.insert(cus.end(), { pt.layer, pt.mode, pt.a, pt.seed ? pt.seed : seed });
		return (int)pos.size() - 1;
	}

	// Corners as seen from outside: bottom left, bottom right, top right, top left.
	void quad(const Vector3 &a, const Vector3 &b, const Vector3 &c, const Vector3 &d, Vector2 ta, Vector2 tb, Vector2 tc, Vector2 td, const Paint &pt, float ao_low = 1.0f, float ao_high = 1.0f, Vector2 t2 = Vector2()) {
		Vector3 n = (b - a).cross(d - a);
		if (n.length_squared() < 1e-12f) {
			n = (c - b).cross(d - b);
		}
		n = n.normalized();
		int i = vert(a, n, ta, t2, pt, ao_low);
		vert(b, n, tb, t2, pt, ao_low);
		vert(c, n, tc, t2, pt, ao_high);
		vert(d, n, td, t2, pt, ao_high);
		face(i, i + 1, i + 2, i + 3);
	}
	// The same with the texture laid by size: u along the foot, v up the side.
	void quad(const Vector3 &a, const Vector3 &b, const Vector3 &c, const Vector3 &d, const Paint &pt, float ao_low = 1.0f, float ao_high = 1.0f, Vector2 from = Vector2()) {
		Vector3 r = b - a;
		float w = r.length();
		r = w > 1e-6f ? r / w : (c - d).normalized();
		Vector3 n = r.cross(d - a).normalized();
		if (n.length_squared() < 0.5f) {
			n = r.cross(c - b).normalized();
		}
		Vector3 u = n.cross(r);
		auto t = [&](const Vector3 &p) { return from + Vector2((p - a).dot(r), (p - a).dot(u)); };
		quad(a, b, c, d, t(a), t(b), t(c), t(d), pt, ao_low, ao_high);
	}
	void both(const Vector3 &a, const Vector3 &b, const Vector3 &c, const Vector3 &d, const Paint &pt, float ao = 1.0f) {
		// The same two triangles from either side, or a bent sheet would show its own back.
		Vector3 r = (b - a).normalized(), u = (b - a).cross(d - a).normalized().cross(r);
		auto t = [&](const Vector3 &p) { return Vector2((p - a).dot(r), (p - a).dot(u)); };
		quad(a, b, c, d, t(a), t(b), t(c), t(d), pt, ao, ao);
		quad(a, d, c, b, t(a), t(d), t(c), t(b), pt, ao, ao);
	}
	void tri(const Vector3 &a, const Vector3 &b, const Vector3 &c, Vector2 ta, Vector2 tb, Vector2 tc, const Paint &pt, float ao = 1.0f) {
		Vector3 n = (b - a).cross(c - a).normalized();
		int i = vert(a, n, ta, Vector2(), pt, ao);
		vert(b, n, tb, Vector2(), pt, ao);
		vert(c, n, tc, Vector2(), pt, ao);
		idx.insert(idx.end(), { i, i + 2, i + 1 });
	}
	void face(int a, int b, int c, int d) { idx.insert(idx.end(), { a, c, b, a, d, c }); }

	// A flat piece of a wall, in the wall's own measure so that neighbouring pieces match.
	void panel(const Frame &w, float u0, float v0, float u1, float v1, const Paint &pt, float out = 0.0f, float ao_low = 1.0f, float ao_high = 1.0f) {
		if (u1 - u0 < 1e-3f || v1 - v0 < 1e-3f) {
			return;
		}
		quad(w.at(u0, v0, out), w.at(u1, v0, out), w.at(u1, v1, out), w.at(u0, v1, out), Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1), pt, ao_low, ao_high);
	}
	// Level ground or roof: u right, z out, seen from above.
	void deck(const Frame &w, float u0, float n0, float u1, float n1, float v, const Paint &pt, float ao = 1.0f) {
		if (u1 - u0 < 1e-3f || n1 - n0 < 1e-3f) {
			return;
		}
		quad(w.at(u0, v, n1), w.at(u1, v, n1), w.at(u1, v, n0), w.at(u0, v, n0), Vector2(u0, -n1), Vector2(u1, -n1), Vector2(u1, -n0), Vector2(u0, -n0), pt, ao, ao);
	}

	void box(const Frame &w, float u0, float v0, float n0, float u1, float v1, float n1, const Paint &pt, int sides = OPEN, float ao_low = 1.0f, float ao_high = 1.0f) {
		if (u1 < u0) {
			std::swap(u0, u1);
		}
		float dn = n1 - n0;
		if (sides & FRONT) {
			panel(w, u0, v0, u1, v1, pt, n1, ao_low, ao_high);
		}
		if (sides & BACK) {
			quad(w.at(u1, v0, n0), w.at(u0, v0, n0), w.at(u0, v1, n0), w.at(u1, v1, n0), Vector2(-u1, v0), Vector2(-u0, v0), Vector2(-u0, v1), Vector2(-u1, v1), pt, ao_low, ao_high);
		}
		if (sides & RIGHT) {
			quad(w.at(u1, v0, n1), w.at(u1, v0, n0), w.at(u1, v1, n0), w.at(u1, v1, n1), Vector2(0, v0), Vector2(dn, v0), Vector2(dn, v1), Vector2(0, v1), pt, ao_low, ao_high);
		}
		if (sides & LEFT) {
			quad(w.at(u0, v0, n0), w.at(u0, v0, n1), w.at(u0, v1, n1), w.at(u0, v1, n0), Vector2(-dn, v0), Vector2(0, v0), Vector2(0, v1), Vector2(-dn, v1), pt, ao_low, ao_high);
		}
		if (sides & TOP) {
			quad(w.at(u0, v1, n1), w.at(u1, v1, n1), w.at(u1, v1, n0), w.at(u0, v1, n0), Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, dn), Vector2(u0, dn), pt, ao_high, ao_high);
		}
		if (sides & BOTTOM) {
			quad(w.at(u0, v0, n0), w.at(u1, v0, n0), w.at(u1, v0, n1), w.at(u0, v0, n1), Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, dn), Vector2(u0, dn), pt, ao_low * 0.7f, ao_low * 0.7f);
		}
	}

	// A round bar or tapering post between two points.
	void rod(const Vector3 &a, const Vector3 &b, float ra, float rb, int sides, const Paint &pt, bool cap = false, float ao = 1.0f) {
		Vector3 d = (b - a).normalized();
		Vector3 s = std::fabs(d.y) < 0.9f ? d.cross(Vector3(0, 1, 0)).normalized() : Vector3(1, 0, 0);
		Vector3 t = s.cross(d);
		float len = (b - a).length();
		int first = (int)pos.size();
		for (int k = 0; k <= sides; k++) {
			float g = (float)k / sides * 6.2831853f;
			Vector3 n = s * std::cos(g) + t * std::sin(g);
			float u = g * std::fmax(ra, rb);
			vert(a + n * ra, n, Vector2(u, 0), Vector2(), pt, ao);
			vert(b + n * rb, n, Vector2(u, len), Vector2(), pt, 1.0f);
		}
		for (int k = 0; k < sides; k++) {
			int i = first + k * 2;
			face(i + 2, i, i + 1, i + 3);
		}
		if (cap) {
			int c = vert(b, d, Vector2(), Vector2(), pt, 1.0f);
			for (int k = 0; k <= sides; k++) {
				float g = (float)k / sides * 6.2831853f;
				vert(b + (s * std::cos(g) + t * std::sin(g)) * rb, d, Vector2(std::cos(g) * rb, std::sin(g) * rb), Vector2(), pt, 1.0f);
			}
			for (int k = 0; k < sides; k++) {
				idx.insert(idx.end(), { c, c + 1 + k, c + 2 + k });
			}
		}
	}

	// Turned on a lathe: rings of (radius, height) about an upright line. smooth shares the light round it.
	void lathe(const Vector3 &foot, const std::vector<Vector2> &rings, int sides, const Paint &pt, float from = 0.0f, float to = 6.2831853f) {
		for (size_t j = 0; j + 1 < rings.size(); j++) {
			Vector2 p = rings[j], q = rings[j + 1];
			Vector2 slope = Vector2(q.y - p.y, p.x - q.x).normalized();
			int first = (int)pos.size();
			for (int k = 0; k <= sides; k++) {
				float g = from + (to - from) * k / sides;
				Vector3 d(std::sin(g), 0, std::cos(g));
				Vector3 n = (d * slope.x + Vector3(0, slope.y, 0)).normalized();
				float u = g * std::fmax(std::fmax(p.x, q.x), 0.05f);
				vert(foot + d * p.x + Vector3(0, p.y, 0), n, Vector2(u, p.y), Vector2(), pt, 1.0f);
				vert(foot + d * q.x + Vector3(0, q.y, 0), n, Vector2(u, q.y + (q.x < p.x ? p.x - q.x : 0.0f)), Vector2(), pt, 1.0f);
			}
			for (int k = 0; k < sides; k++) {
				int i = first + k * 2;
				face(i, i + 2, i + 3, i + 1);
			}
		}
	}

	// A moulding (cornice, plinth, gutter) carried round a building. plan runs so that each side, seen from
	// outside, goes from left to right; profile goes from its foot upwards as (out, up).
	void moulding(const Frame &w, const std::vector<Vector2> &plan, bool closed, float v, const std::vector<Vector2> &profile, const Paint &pt, float ao = 1.0f) {
		int n = (int)plan.size();
		int edges = closed ? n : n - 1;
		auto out_of = [&](int e) {
			Vector2 d = (plan[(e + 1) % n] - plan[e]).normalized();
			return Vector2(-d.y, d.x); // plan is (right, out); this is outwards
		};
		std::vector<Vector2> mitre(n);
		for (int i = 0; i < n; i++) {
			bool first = !closed && i == 0, last = !closed && i == n - 1;
			Vector2 a = first ? out_of(0) : out_of((i + n - 1) % n);
			Vector2 b = last ? a : out_of(i);
			Vector2 m = a + b;
			mitre[i] = m / std::fmax(m.length_squared() * 0.5f, 0.3f);
		}
		float up = 0.0f;
		if (profile[0].x > 0.012f && v + profile[0].y > 1.0f && profile[1].y > profile[0].y) {
			// Whatever stands out from a wall over one's head has an underside, or one looks up into it.
			for (int e = 0; e < edges; e++) {
				int f = (e + 1) % n;
				Vector2 a = plan[e] - mitre[e] * 0.01f, b = plan[f] - mitre[f] * 0.01f, c = plan[f] + mitre[f] * profile[0].x, d = plan[e] + mitre[e] * profile[0].x;
				quad(w.at(a.x, v + profile[0].y, a.y), w.at(b.x, v + profile[0].y, b.y), w.at(c.x, v + profile[0].y, c.y), w.at(d.x, v + profile[0].y, d.y), pt, ao * 0.7f, ao * 0.7f);
			}
		}
		for (size_t j = 0; j + 1 < profile.size(); j++) {
			Vector2 p = profile[j], q = profile[j + 1];
			float step = (q - p).length();
			for (int e = 0; e < edges; e++) {
				int f = (e + 1) % n;
				Vector2 a = plan[e] + mitre[e] * p.x, b = plan[f] + mitre[f] * p.x, c = plan[f] + mitre[f] * q.x, d = plan[e] + mitre[e] * q.x;
				float len = (plan[f] - plan[e]).length();
				quad(w.at(a.x, v + p.y, a.y), w.at(b.x, v + p.y, b.y), w.at(c.x, v + q.y, c.y), w.at(d.x, v + q.y, d.y), Vector2(0, up), Vector2(len, up), Vector2(len, up + step), Vector2(0, up + step), pt, ao, ao);
			}
			up += step;
		}
		if (!closed) {
			// The cut ends.
			for (int s = 0; s < 2; s++) {
				int i = s ? n - 1 : 0;
				Vector2 o = mitre[i];
				for (size_t j = 1; j + 1 < profile.size(); j++) {
					Vector3 a = w.at(plan[i].x + o.x * profile[0].x, v + profile[0].y, plan[i].y + o.y * profile[0].x);
					Vector3 b = w.at(plan[i].x + o.x * profile[j].x, v + profile[j].y, plan[i].y + o.y * profile[j].x);
					Vector3 c = w.at(plan[i].x + o.x * profile[j + 1].x, v + profile[j + 1].y, plan[i].y + o.y * profile[j + 1].x);
					if (s) {
						tri(a, c, b, profile[0], profile[j + 1], profile[j], pt, ao);
					} else {
						tri(a, b, c, profile[0], profile[j], profile[j + 1], pt, ao);
					}
				}
			}
		}
	}
};

} // namespace kit
