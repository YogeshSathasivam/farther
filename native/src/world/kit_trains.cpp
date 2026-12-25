// The cars of trains: a passenger unit that drives from either end, a goods locomotive and four kinds of wagon.
// All of our own drawing. A car stands with its front towards -z, its middle over (0, 0) and the top of the rails
// at y = 0. Drawn by game/shaders/train.gdshader, which reads the same marks as the building kit's, and more:

#include "building_kit.h"

#include <algorithm>
#include <cmath>
#include <functional>

using namespace godot;

namespace kit {

enum TrainMode : uint8_t {
	T_SOLID = 0, // `a` is a Finish
	T_WINDOW = 1, // dark glass by day, a lit saloon by night
	T_HEAD = 2, // a white lamp at the leading end
	T_TAIL = 3, // a red one at the trailing end
	T_LIVERY = 4, // `a` 0 the first colour of the train, 1 the second, 2 the colour of this car's load
	T_RIBBED = 5, // the load's colour on pressed steel
};
enum CarKind { C_CAB, C_SALOON, C_LOCO, C_CONTAINER, C_TANK, C_HOPPER, C_FLAT, C_COUNT };
static const float LENGTH[C_COUNT] = { 24.0f, 22.0f, 19.0f, 14.2f, 14.2f, 14.2f, 14.2f }; // from coupling to coupling
static const float PIVOT[C_COUNT] = { 8.3f, 7.8f, 5.6f, 4.6f, 4.8f, 4.9f, 4.6f }; // from the middle to each bogie

static Paint marked(uint8_t mode, uint8_t a = 0, Color c = Color(0.5f, 0.5f, 0.5f)) {
	Paint p(PLAIN, c, a);
	p.mode = mode;
	return p;
}

// One cross-section of a body: where it stands, how much of its width and height it has, and how far it leans back
// towards the roof.
struct Ring {
	float z, wide, high, lean;
};

// A skin over rings of one outline, smooth all over. outline: from the foot of the right side over the roof to the
// foot of the left. paint(ring, point) colours the piece after both.
static void skin(Mesher &m, const std::vector<Vector2> &outline, const std::vector<Ring> &rings, const std::function<Paint(int, int)> &paint) {
	const int n = (int)outline.size(), k = (int)rings.size();
	const float foot = outline.front().y;
	float top = foot;
	for (const Vector2 &p : outline) {
		top = std::fmax(top, p.y);
	}
	auto at = [&](int j, int i) {
		const Ring &r = rings[j];
		const float up = outline[i].y - foot;
		return Vector3(outline[i].x * r.wide, foot + up * r.high, r.z + r.lean * up / (top - foot));
	};
	std::vector<Vector3> pos(n * k), nrm(n * k);
	for (int j = 0; j < k; j++) {
		for (int i = 0; i < n; i++) {
			pos[j * n + i] = at(j, i);
			const Vector3 a = at(j, std::min(i + 1, n - 1)) - at(j, std::max(i - 1, 0)), b = at(std::min(j + 1, k - 1), i) - at(std::max(j - 1, 0), i);
			nrm[j * n + i] = b.cross(a).normalized();
			if (nrm[j * n + i].dot(Vector3(outline[i].x, outline[i].y - (foot + top) * 0.5f, 0)) < 0.0f) {
				nrm[j * n + i] = -nrm[j * n + i];
			}
		}
	}
	for (int j = 0; j + 1 < k; j++) {
		for (int i = 0; i + 1 < n; i++) {
			const Paint p = paint(j, i);
			int v[4];
			const int c[4] = { j * n + i, (j + 1) * n + i, (j + 1) * n + i + 1, j * n + i + 1 };
			for (int q = 0; q < 4; q++) {
				v[q] = m.vert(pos[c[q]], nrm[c[q]], Vector2(pos[c[q]].z, pos[c[q]].y), Vector2(), p, 1.0f);
			}
			// Seen from outside, right side: towards the back, then up.
			const Vector3 f = (pos[c[1]] - pos[c[0]]).cross(pos[c[3]] - pos[c[0]]);
			if (f.dot(nrm[c[0]] + nrm[c[2]]) > 0.0f) {
				m.face(v[0], v[1], v[2], v[3]);
			} else {
				m.face(v[0], v[3], v[2], v[1]);
			}
		}
	}
}

// The flat end of such a skin.
static void close_end(Mesher &m, const std::vector<Vector2> &outline, const Ring &r, bool front, const Paint &pt) {
	const float foot = outline.front().y;
	float top = foot;
	for (const Vector2 &p : outline) {
		top = std::fmax(top, p.y);
	}
	auto at = [&](const Vector2 &p) { return Vector3(p.x * r.wide, foot + (p.y - foot) * r.high, r.z + r.lean * (p.y - foot) / (top - foot)); };
	const Vector3 mid = at(Vector2(0, (foot + top) * 0.5f));
	for (size_t i = 0; i < outline.size(); i++) {
		const Vector3 a = at(outline[i]), b = at(outline[(i + 1) % outline.size()]);
		const bool turn = ((a - mid).cross(b - mid).z > 0.0f) == front;
		m.tri(mid, turn ? b : a, turn ? a : b, Vector2(mid.x, mid.y), Vector2(), Vector2(), pt);
	}
}

static std::vector<Vector2> both_sides(const std::vector<Vector2> &half) {
	std::vector<Vector2> all = half;
	for (size_t i = half.size(); i-- > 0;) {
		if (half[i].x > 0.001f) {
			all.push_back(Vector2(-half[i].x, half[i].y));
		}
	}
	return all;
}

static const Frame CAR{ Vector3(), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1) };

// Four wheels in their frame, z from the middle of the car.
static void bogie(Mesher &m, float z, float base, float radius, int lod) {
	const Paint iron(PLAIN, hex(0x25272a)), tread(PLAIN, hex(0x7c7a76), METAL), box(PLAIN, hex(0x34373a));
	const Frame f = CAR.moved(0, 0, z);
	if (lod > 1) {
		m.box(f, -1.0f, 0.05f, -base * 0.5f - radius, 1.0f, 0.85f, base * 0.5f + radius, iron, SIDES);
		return;
	}
	for (float side : { -1.0f, 1.0f }) {
		m.box(f, side * 1.12f - 0.07f, 0.42f, -base * 0.5f - 0.45f, side * 1.12f + 0.07f, 0.72f, base * 0.5f + 0.45f, iron, ALL);
		for (float axle : { -base * 0.5f, base * 0.5f }) {
			const float in = side * 0.69f, out = side * 0.83f;
			m.rod(f.at(in, radius, axle), f.at(out, radius, axle), radius, radius, lod ? 8 : 20, tread, true);
			if (lod == 0) {
				m.rod(f.at(side * 0.665f, radius, axle), f.at(in, radius, axle), radius + 0.028f, radius + 0.028f, 20, tread);
				m.rod(f.at(out, radius, axle), f.at(side * 0.84f, radius, axle), radius * 0.78f, radius * 0.74f, 20, iron, true);
				m.box(f, side * 1.12f - 0.1f, radius - 0.15f, axle - 0.16f, side * 1.12f + 0.12f, radius + 0.2f, axle + 0.16f, box, ALL);
				// Springs.
				m.rod(f.at(side * 1.12f, 0.68f, axle * 0.45f), f.at(side * 1.12f, 0.95f, axle * 0.45f), 0.11f, 0.11f, 10, box);
			}
		}
	}
	if (lod == 0) {
		m.box(f, -1.05f, 0.45f, -0.28f, 1.05f, 0.78f, 0.28f, iron, ALL);
	}
}

static void buffers(Mesher &m, float z, float dir) {
	const Paint iron(PLAIN, hex(0x2a2c2e), METAL);
	for (float u : { -0.87f, 0.87f }) {
		m.rod(CAR.at(u, 1.05f, z), CAR.at(u, 1.05f, z + dir * 0.42f), 0.09f, 0.09f, 10, iron);
		m.rod(CAR.at(u, 1.05f, z + dir * 0.42f), CAR.at(u, 1.05f, z + dir * 0.47f), 0.23f, 0.23f, 16, iron, true);
	}
	m.box(CAR, -0.12f, 0.85f, std::fmin(z, z + dir * 0.62f), 0.12f, 1.05f, std::fmax(z, z + dir * 0.62f), iron, ALL);
}

// --- The passenger unit -------------------------------------------------------

static void saloon(Mesher &m, bool cab, int lod) {
	const std::vector<Vector2> half = lod < 2 ? std::vector<Vector2>{ Vector2(1.24f, 0.32f), Vector2(1.36f, 0.62f), Vector2(1.42f, 1.15f), Vector2(1.42f, 1.42f), Vector2(1.415f, 2.55f), Vector2(1.38f, 2.86f), Vector2(1.24f, 3.24f), Vector2(0.95f, 3.55f), Vector2(0.5f, 3.74f), Vector2(0.0f, 3.79f) }
											  : std::vector<Vector2>{ Vector2(1.3f, 0.32f), Vector2(1.42f, 1.15f), Vector2(1.41f, 2.6f), Vector2(1.1f, 3.45f), Vector2(0.0f, 3.79f) };
	const std::vector<Vector2> outline = both_sides(half);
	const int crown = (int)half.size() - 1;
	const Paint main = marked(T_LIVERY, 0), second = marked(T_LIVERY, 1), glass = marked(T_SOLID, DARK_GLASS, hex(0x0c1014)), roof(PLAIN, hex(0x8b9094)), under(PLAIN, hex(0x23262a)), dark(PLAIN, hex(0x15171a));
	const float len = cab ? 24.0f : 22.0f, back = len * 0.5f - 0.32f, front = cab ? -12.0f : -back;
	std::vector<Ring> rings;
	if (cab) {
		if (lod < 2) {
			rings = { { front, 0.60f, 0.40f, 0.12f }, { front + 0.10f, 0.70f, 0.47f, 0.16f }, { front + 0.34f, 0.79f, 0.55f, 0.22f }, { front + 0.8f, 0.865f, 0.64f, 0.3f }, { front + 1.5f, 0.92f, 0.755f, 0.35f }, { front + 2.3f, 0.965f, 0.875f, 0.3f }, { front + 3.2f, 0.99f, 0.96f, 0.15f }, { front + 4.2f, 1.0f, 1.0f, 0.0f } };
		} else {
			rings = { { front, 0.65f, 0.45f, 0.2f }, { front + 1.5f, 0.92f, 0.755f, 0.35f }, { front + 4.2f, 1.0f, 1.0f, 0.0f } };
		}
	} else {
		rings = { { front, 1, 1, 0 } };
	}
	const int nose = (int)rings.size() - 1;
	const float side0 = rings.back().z;
	rings.push_back({ back, 1, 1, 0 });
	const int waist = lod < 2 ? 3 : 1, cheek = lod < 2 ? 5 : 2;
	skin(m, outline, rings, [&](int j, int i) {
		const int k = std::min(i, (int)outline.size() - 2 - i); // pieces from the foot, whichever side
		if (j < nose) {
			// The screen, and the mask round it.
			if (k >= crown - (lod < 2 ? 4 : 2) && j >= (lod < 2 ? 2 : 0) && j <= (lod < 2 ? 4 : 0)) {
				return glass;
			}
			return k >= cheek - 1 && j <= (lod < 2 ? 5 : 1) ? dark : (k < 1 ? under : (k < waist ? second : main));
		}
		return k < (lod < 2 ? 1 : 0) ? under : (k < waist ? second : (k < cheek ? main : roof));
	});
	close_end(m, outline, rings.front(), true, cab ? second : dark);
	close_end(m, outline, rings.back(), false, dark);
	// The saloon's windows: one dark band, with panes in it that light up.
	const float w0 = side0 + (cab ? 0.35f : 0.6f), w1 = back - 0.6f;
	for (float side : { -1.0f, 1.0f }) {
		// Frame of a side: right along the car as seen from outside.
		const Frame w = side > 0 ? Frame{ Vector3(1.42f, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0) } : Frame{ Vector3(-1.42f, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0) };
		auto along = [&](float z) { return side > 0 ? -z : z; };
		auto panel = [&](float z0, float z1, float v0, float v1, float out, const Paint &pt) { m.panel(w, std::fmin(along(z0), along(z1)), v0, std::fmax(along(z0), along(z1)), v1, pt, out); };
		panel(w0, w1, 1.44f, 2.5f, 0.008f, glass);
		const float mid = (w0 + w1) * 0.5f, doors[2] = { mid - 5.2f, mid + 5.2f };
		if (lod > 1) {
			panel(w0 + 0.3f, w1 - 0.3f, 1.54f, 2.4f, 0.02f, marked(T_WINDOW));
			continue;
		}
		const float bay = 1.72f;
		const int n = (int)((w1 - w0 - 0.3f) / bay);
		for (int k = 0; k < n; k++) {
			const float z = w0 + 0.15f + (w1 - w0 - 0.3f) * (k + 0.5f) / n;
			if (std::fabs(z - doors[0]) > 1.45f && std::fabs(z - doors[1]) > 1.45f) {
				panel(z - 0.76f, z + 0.76f, 1.53f, 2.41f, 0.014f, marked(T_WINDOW, (uint8_t)k));
			}
		}
		for (float z : doors) {
			panel(z - 0.86f, z + 0.86f, 0.64f, 2.72f, 0.016f, dark);
			for (float e : { -0.41f, 0.41f }) {
				panel(z + e - 0.385f, z + e + 0.385f, 0.68f, 2.68f, 0.024f, second);
				panel(z + e - 0.25f, z + e + 0.25f, 1.35f, 2.42f, 0.03f, marked(T_WINDOW, 3));
			}
			if (lod == 0) {
				panel(z - 0.9f, z + 0.9f, 2.74f, 2.79f, 0.02f, Paint(PLAIN, hex(0xd8d23a)));
				m.box(w, along(z) - 0.8f, 0.56f, -0.05f, along(z) + 0.8f, 0.62f, 0.16f, Paint(PLAIN, hex(0x9a9ea0), METAL), ALL);
			}
		}
		if (cab && lod == 0) {
			// The driver's own window and door.
			panel(side0 - 1.35f, side0 - 0.45f, 1.55f, 2.35f, -0.005f, glass);
		}
	}
	if (cab) {
		for (float u : { -0.55f, 0.55f }) {
			m.box(CAR, u - 0.21f, 0.98f, front - 0.02f, u + 0.21f, 1.12f, front + 0.2f, marked(T_HEAD), ALL);
			m.box(CAR, u - 0.21f, 0.82f, front - 0.02f, u + 0.21f, 0.91f, front + 0.2f, marked(T_TAIL), ALL);
		}
		m.box(CAR, -0.16f, 0.5f, front - 0.25f, 0.16f, 0.74f, front + 0.3f, dark, ALL);
		m.box(CAR, -1.0f, 0.18f, front + 0.25f, 1.0f, 0.4f, front + 1.1f, under, ALL);
	}
	if (lod < 2) {
		// Boxes under the floor and on the roof, and the bellows between two cars.
		m.box(CAR, -1.15f, 0.3f, -4.6f, 1.15f, 0.7f, 4.8f, under, ALL);
		m.box(CAR, -0.85f, 3.62f, 2.0f, 0.85f, 3.98f, 7.2f, Paint(PLAIN, hex(0x7d8286)), OPEN);
		m.box(CAR, -0.85f, 3.62f, -5.6f, 0.85f, 3.94f, -2.4f, Paint(PLAIN, hex(0x7d8286)), OPEN);
		if (lod == 0) {
			for (float z : { 3.0f, 4.6f, 6.2f }) {
				m.rod(CAR.at(0, 3.98f, z), CAR.at(0, 4.0f, z), 0.52f, 0.52f, 20, dark, true);
			}
		}
	}
	for (float e : { -1.0f, 1.0f }) {
		if (e < 0.0f && cab) {
			continue;
		}
		m.box(CAR, -0.72f, 0.95f, std::fmin(e * back, e * (len * 0.5f)), 0.72f, 3.3f, std::fmax(e * back, e * (len * 0.5f)), Paint(PLAIN, hex(0x2c2e31)), SIDES | TOP);
	}
	for (float z : { -PIVOT[cab ? C_CAB : C_SALOON], PIVOT[cab ? C_CAB : C_SALOON] }) {
		bogie(m, z, 2.4f, 0.43f, lod);
	}
}

// --- The goods locomotive -------------------------------------------------------

static void locomotive(Mesher &m, int lod) {
	const std::vector<Vector2> half = { Vector2(1.40f, 0.95f), Vector2(1.47f, 1.12f), Vector2(1.47f, 1.75f), Vector2(1.47f, 2.35f), Vector2(1.43f, 3.1f), Vector2(1.22f, 3.62f), Vector2(0.72f, 3.92f), Vector2(0.0f, 3.98f) };
	const std::vector<Vector2> outline = both_sides(half);
	const Paint main = marked(T_LIVERY, 0), second = marked(T_LIVERY, 1), dark(PLAIN, hex(0x17191c)), roof(PLAIN, hex(0x5c6063)), glass = marked(T_SOLID, DARK_GLASS, hex(0x0c1014)), iron(PLAIN, hex(0x2a2d30)), grille(PLAIN, hex(0x33373a));
	const float end = 8.95f;
	std::vector<Ring> rings = { { -end, 0.93f, 0.985f, 1.0f }, { -end + 0.12f, 0.985f, 1.0f, 1.0f }, { -end + 0.5f, 1.0f, 1.0f, 0.85f }, { -end + 2.4f, 1.0f, 1.0f, 0.0f }, { end - 2.4f, 1.0f, 1.0f, 0.0f }, { end - 0.5f, 1.0f, 1.0f, -0.85f }, { end - 0.12f, 0.985f, 1.0f, -1.0f }, { end, 0.93f, 0.985f, -1.0f } };
	skin(m, outline, rings, [&](int j, int i) {
		const int k = std::min(i, (int)outline.size() - 2 - i);
		if (k >= 5) {
			return roof;
		}
		return k < 2 ? second : (j == 3 ? main : (k < 3 ? main : (j < 2 || j > 4 ? second : main)));
	});
	close_end(m, outline, rings.front(), true, second);
	close_end(m, outline, rings.back(), false, second);
	// The frame it stands on.
	m.box(CAR, -1.42f, 0.78f, -9.0f, 1.42f, 0.98f, 9.0f, iron, ALL);
	m.box(CAR, -1.2f, 0.28f, -2.6f, 1.2f, 0.8f, 2.6f, Paint(PLAIN, hex(0x3a3d40)), ALL);
	for (float e : { -1.0f, 1.0f }) {
		// The screens lean with the end; its lamps are under them.
		const float y0 = 2.42f, y1 = 3.3f, span = 3.98f - 0.95f;
		auto lean = [&](float y) { return e * (end + 0.012f) - e * (y - 0.95f) / span; };
		for (float u : { -0.62f, 0.62f }) {
			const float a = u - 0.53f, b = u + 0.53f;
			const Vector3 p(a, y0, lean(y0)), q(b, y0, lean(y0)), r(b * 0.97f, y1, lean(y1)), s(a * 0.97f, y1, lean(y1));
			if (e > 0) {
				m.quad(p, q, r, s, glass);
			} else {
				m.quad(q, p, s, r, glass);
			}
		}
		const Frame f = e > 0 ? CAR : CAR.turned(2);
		for (float u : { -0.95f, 0.95f }) {
			m.box(f, u - 0.17f, 1.5f, end - 0.35f, u + 0.17f, 1.64f, end - 0.14f, marked(T_HEAD, e > 0 ? 1 : 0), ALL);
			m.box(f, u - 0.17f, 1.34f, end - 0.35f, u + 0.17f, 1.43f, end - 0.09f, marked(T_TAIL, e > 0 ? 1 : 0), ALL);
		}
		if (lod < 2) {
			m.box(f, -0.17f, 3.55f, end - 1.2f, 0.17f, 3.7f, end - 0.86f, marked(T_HEAD, e > 0 ? 1 : 0), ALL);
			buffers(m, e * 9.0f, e);
			// The plough, and yellow rails for whoever climbs up.
			m.box(f, -1.3f, 0.22f, end - 0.1f, 1.3f, 0.72f, end + 0.1f, Paint(PLAIN, hex(0xd8c22c)), ALL);
		}
	}
	for (float side : { -1.0f, 1.0f }) {
		const Frame w = side > 0 ? Frame{ Vector3(1.47f, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0), Vector3(1, 0, 0) } : Frame{ Vector3(-1.47f, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(-1, 0, 0) };
		if (lod > 1) {
			m.panel(w, -4.5f, 1.3f, 4.5f, 2.3f, grille, 0.012f);
			continue;
		}
		for (int k = 0; k < 6; k++) {
			const float a = -5.1f + 1.72f * k;
			m.panel(w, a, 1.25f, a + 1.5f, 2.32f, grille, 0.01f);
			for (int q = 0; q < (lod ? 0 : 8); q++) {
				m.box(w, a + 0.03f, 1.3f + 0.125f * q, 0.005f, a + 1.47f, 1.345f + 0.125f * q, 0.035f, iron, FRONT | TOP | BOTTOM);
			}
		}
		for (float z : { -6.6f, 6.6f }) {
			m.panel(w, z - 0.36f, 1.05f, z + 0.36f, 2.33f, second.shaded(1.0f), 0.012f);
			const Vector3 lift(-side * 0.02f, 0, 0);
			m.quad(w.at(z - 0.3f, 2.4f, 0.004f), w.at(z + 0.3f, 2.4f, 0.004f), w.at(z + 0.3f, 3.02f, 0.004f) + lift, w.at(z - 0.3f, 3.02f, 0.004f) + lift, glass);
			if (lod == 0) {
				for (float u : { z - 0.46f, z + 0.46f }) {
					m.rod(w.at(u, 1.0f, 0.06f), w.at(u, 2.3f, 0.06f), 0.018f, 0.018f, 6, Paint(PLAIN, hex(0xe0dcd0)));
				}
				for (float v : { 0.35f, 0.62f }) {
					m.box(w, z - 0.3f, v, -0.18f, z + 0.3f, v + 0.04f, 0.02f, iron, ALL);
				}
			}
		}
	}
	if (lod < 2) {
		for (float z : { -3.4f, 0.0f, 3.4f }) {
			m.rod(CAR.at(0, 3.93f, z), CAR.at(0, 4.08f, z), 0.72f, 0.68f, lod ? 10 : 24, Paint(PLAIN, hex(0x3c4043)), true);
			m.rod(CAR.at(0, 4.08f, z), CAR.at(0, 4.085f, z), 0.58f, 0.58f, lod ? 10 : 24, dark, true);
		}
		m.box(CAR, -0.4f, 3.9f, 1.4f, 0.4f, 4.12f, 2.0f, dark, OPEN);
	}
	for (float z : { -PIVOT[C_LOCO], PIVOT[C_LOCO] }) {
		bogie(m, z, 2.7f, 0.52f, lod);
	}
}

// --- Wagons ---------------------------------------------------------------------

// The low frame that most wagons have in common.
static void underframe(Mesher &m, int lod, float top) {
	const Paint steel(PLAIN, hex(0x6a3c30)), iron(PLAIN, hex(0x2d2f31));
	const float half = 6.6f;
	for (float u : { -1.05f, 1.05f }) {
		m.box(CAR, u - 0.09f, top - 0.42f, -half, u + 0.09f, top, half, steel, ALL);
	}
	m.box(CAR, -1.3f, top - 0.4f, -half - 0.08f, 1.3f, top + 0.02f, -half + 0.12f, steel, ALL);
	m.box(CAR, -1.3f, top - 0.4f, half - 0.12f, 1.3f, top + 0.02f, half + 0.08f, steel, ALL);
	if (lod < 2) {
		for (float z = -5.0f; z < 5.1f; z += 2.5f) {
			m.box(CAR, -1.05f, top - 0.3f, z - 0.08f, 1.05f, top - 0.04f, z + 0.08f, steel, FRONT | BACK | TOP | BOTTOM);
		}
		m.box(CAR, -0.5f, top - 0.75f, -1.1f, 0.5f, top - 0.35f, 0.9f, iron, ALL);
		buffers(m, -half - 0.05f, -1.0f);
		buffers(m, half + 0.05f, 1.0f);
	}
	for (float z : { -4.6f, 4.6f }) {
		bogie(m, z, 1.8f, 0.46f, lod);
	}
}

static void container(Mesher &m, float z, float len, int lod, const Paint &pt) {
	const float w = 1.22f, y0 = 1.02f, y1 = 3.62f;
	m.box(CAR, -w, y0, z - len * 0.5f, w, y1, z + len * 0.5f, pt, ALL);
	if (lod < 2) {
		// The posts at its corners, and the bars that hold its doors.
		const Paint post = marked(T_LIVERY, 2);
		for (float u : { -w, w }) {
			for (float e : { z - len * 0.5f, z + len * 0.5f }) {
				m.box(CAR, u - 0.05f, y0 - 0.02f, e - 0.06f, u + 0.05f, y1 + 0.02f, e + 0.06f, post, ALL);
			}
			m.box(CAR, u - 0.03f, y1 - 0.1f, z - len * 0.5f, u + 0.03f, y1 + 0.015f, z + len * 0.5f, post, ALL);
			m.box(CAR, u - 0.03f, y0 - 0.02f, z - len * 0.5f, u + 0.03f, y0 + 0.13f, z + len * 0.5f, post, ALL);
		}
		if (lod == 0) {
			for (float u : { -0.95f, -0.3f, 0.3f, 0.95f }) {
				m.rod(CAR.at(u, y0 + 0.1f, z + len * 0.5f + 0.045f), CAR.at(u, y1 - 0.1f, z + len * 0.5f + 0.045f), 0.02f, 0.02f, 6, Paint(PLAIN, hex(0xb8b8b4), METAL));
			}
		}
	}
}

static void wagon(Mesher &m, int kind, int load, int lod) {
	const Paint deck(PLAIN, hex(0x4b4844)), steel(PLAIN, hex(0x6a3c30)), iron(PLAIN, hex(0x303336));
	if (kind == C_CONTAINER) {
		underframe(m, lod, 1.0f);
		const Paint skin_paint = marked(T_RIBBED, 2);
		if (load == 0) {
			container(m, 0.0f, 12.2f, lod, skin_paint);
		} else {
			container(m, -3.15f, 6.06f, lod, skin_paint);
			container(m, 3.15f, 6.06f, lod, marked(T_RIBBED, 1));
		}
		return;
	}
	if (kind == C_TANK) {
		underframe(m, lod, 1.0f);
		const float r = 1.36f, y = 2.42f, half = 6.15f;
		const Paint shell = marked(T_LIVERY, 2);
		const int sides = lod == 0 ? 32 : (lod == 1 ? 14 : 8);
		// The barrel lies on its side; its ends are gently domed.
		const std::vector<Vector2> line = { Vector2(-half - 0.34f, 0.0f), Vector2(-half - 0.29f, 0.45f), Vector2(-half - 0.16f, 0.95f), Vector2(-half, 1.25f), Vector2(-half + 0.18f, r), Vector2(half - 0.18f, r), Vector2(half, 1.25f), Vector2(half + 0.16f, 0.95f), Vector2(half + 0.29f, 0.45f), Vector2(half + 0.34f, 0.0f) };
		for (size_t j = 0; j + 1 < line.size(); j++) {
			const Vector2 p = line[j], q = line[j + 1];
			const Vector2 slope = Vector2(p.y - q.y, q.x - p.x).normalized(); // along z, outwards
			const int first = (int)m.pos.size();
			for (int k = 0; k <= sides; k++) {
				const float g = 6.2831853f * k / sides;
				const Vector3 o(std::sin(g), std::cos(g), 0);
				const Vector3 n = (o * slope.y + Vector3(0, 0, slope.x)).normalized();
				m.vert(Vector3(0, y, p.x) + o * p.y, n, Vector2(p.x, g * r), Vector2(), shell, 1.0f);
				m.vert(Vector3(0, y, q.x) + o * q.y, n, Vector2(q.x, g * r), Vector2(), shell, 1.0f);
			}
			for (int k = 0; k < sides; k++) {
				const int i = first + k * 2;
				m.face(i, i + 1, i + 3, i + 2);
			}
		}
		if (lod < 2) {
			for (float z : { -4.7f, 4.7f }) {
				m.box(CAR, -1.0f, 0.95f, z - 0.25f, 1.0f, 1.55f, z + 0.25f, steel, SIDES);
			}
			m.rod(CAR.at(0, y + r - 0.05f, 0), CAR.at(0, y + r + 0.2f, 0), 0.34f, 0.34f, lod ? 8 : 18, iron, true);
			m.box(CAR, -0.45f, y + r + 0.02f, -3.6f, 0.45f, y + r + 0.07f, 3.6f, Paint(PLAIN, hex(0x8c9092), METAL), ALL);
			if (lod == 0) {
				for (float u : { 1.42f, 1.62f }) {
					m.rod(CAR.at(u - 0.05f, 1.0f, 0.7f), CAR.at(u - 0.05f, y + 0.6f, 0.7f), 0.018f, 0.018f, 6, iron);
				}
				for (int k = 0; k < 7; k++) {
					m.rod(CAR.at(1.37f, 1.15f + 0.28f * k, 0.7f), CAR.at(1.57f, 1.15f + 0.28f * k, 0.7f), 0.014f, 0.014f, 5, iron);
				}
				m.box(CAR, -1.375f, 2.0f, -2.3f, -1.352f, 2.6f, -1.5f, Paint(PLAIN, hex(0xe88a1a)), ALL);
				m.box(CAR, 1.352f, 2.0f, -2.3f, 1.375f, 2.6f, -1.5f, Paint(PLAIN, hex(0xe88a1a)), ALL);
			}
		}
		return;
	}
	if (kind == C_HOPPER) {
		underframe(m, lod, 1.0f);
		const Paint body = marked(T_LIVERY, 2), stones(PLAIN, load ? hex(0x2b2a2a) : hex(0x9c8f7c));
		// Upright sides, and a floor that slopes to the doors in the middle.
		const float z1 = 6.4f, w = 1.42f, y0 = 1.65f, y1 = 3.45f;
		for (float side : { -1.0f, 1.0f }) {
			const float u = side * w;
			m.both(Vector3(u, y0, -z1), Vector3(u, y0, z1), Vector3(u, y1, z1), Vector3(u, y1, -z1), body);
			m.both(Vector3(side * 0.72f, 0.95f, -3.4f), Vector3(side * 0.72f, 0.95f, 3.4f), Vector3(u, y0, z1), Vector3(u, y0, -z1), body, 0.8f);
			m.box(CAR, u - 0.06f, y1 - 0.06f, -z1 - 0.05f, u + 0.06f, y1 + 0.07f, z1 + 0.05f, body, ALL);
			for (int k = 0; k < (lod < 2 ? 9 : 0); k++) {
				const float z = -z1 + 2 * z1 * k / 8.0f;
				m.box(CAR, std::fmin(u, u + side * 0.09f), y0, z - 0.05f, std::fmax(u, u + side * 0.09f), y1, z + 0.05f, body, ALL);
			}
		}
		for (float e : { -1.0f, 1.0f }) {
			m.both(Vector3(-w, y0, e * z1), Vector3(w, y0, e * z1), Vector3(w, y1, e * z1), Vector3(-w, y1, e * z1), body);
			m.both(Vector3(-0.72f, 0.95f, e * 3.4f), Vector3(0.72f, 0.95f, e * 3.4f), Vector3(w, y0, e * z1), Vector3(-w, y0, e * z1), body, 0.8f);
			m.box(CAR, -w, y1 - 0.06f, std::fmin(e * z1 - 0.05f, e * z1 + 0.05f), w, y1 + 0.07f, std::fmax(e * z1 - 0.05f, e * z1 + 0.05f), body, ALL);
		}
		// What it carries, heaped in three places.
		const int n = lod < 2 ? 18 : 3;
		auto heap = [&](float u, float z) { return y1 - 0.32f + 0.34f * (0.5f + 0.5f * std::cos(z * 1.45f)) * (1.0f - u * u) + 0.03f * std::sin(z * 7.0f + u * 5.0f); };
		for (int k = 0; k < n; k++) {
			for (int q = 0; q < 4; q++) {
				const float a = -z1 + 2 * z1 * k / n, b = -z1 + 2 * z1 * (k + 1) / n, c = -1.0f + 0.5f * q, d = c + 0.5f;
				m.quad(Vector3(c * w, heap(c, b), b), Vector3(d * w, heap(d, b), b), Vector3(d * w, heap(d, a), a), Vector3(c * w, heap(c, a), a), stones);
			}
		}
		return;
	}
	underframe(m, lod, 1.0f);
	m.box(CAR, -1.36f, 0.98f, -6.65f, 1.36f, 1.1f, 6.65f, deck, ALL);
	if (lod < 2) {
		for (float side : { -1.0f, 1.0f }) {
			for (int k = 0; k < 7; k++) {
				const float z = -5.7f + 1.9f * k, u = side * 1.34f;
				m.box(CAR, u - 0.05f, 1.1f, z - 0.06f, u + 0.05f, load == 0 ? 2.75f : 1.75f, z + 0.06f, iron, ALL);
			}
		}
	}
	if (load == 0) {
		// Logs.
		const Paint bark(PLAIN, hex(0x5d4733)), wood(PLAIN, hex(0xb99467));
		for (float z : { -3.2f, 3.2f }) {
			for (int row = 0; row < 4; row++) {
				for (int k = 0; k < 6 - row % 2; k++) {
					const float r = 0.2f + 0.018f * ((k * 7 + row * 3) % 4), u = -1.05f + 0.42f * k + (row % 2 ? 0.21f : 0.0f), y = 1.32f + 0.37f * row;
					if (lod > 1 && (row < 3 || k % 2)) {
						continue;
					}
					m.rod(Vector3(u, y, z - 2.9f), Vector3(u, y, z + 2.9f), r, r * 0.93f, lod ? 5 : 9, bark);
					if (lod < 2) {
						m.rod(Vector3(u, y, z + 2.9f), Vector3(u, y, z + 2.905f), r * 0.93f, r * 0.93f, lod ? 5 : 9, wood, true);
						m.rod(Vector3(u, y, z - 2.9f), Vector3(u, y, z - 2.905f), r, r, lod ? 5 : 9, wood, true);
					}
				}
			}
		}
		if (lod > 1) {
			m.box(CAR, -1.25f, 1.1f, -6.1f, 1.25f, 2.4f, 6.1f, bark, SIDES);
		}
	} else {
		// Coils of steel in their cradles.
		const Paint coil(PLAIN, hex(0x9aa0a4), METAL);
		for (int k = 0; k < 5; k++) {
			const float z = -5.0f + 2.5f * k, r = 0.72f;
			m.rod(Vector3(-0.72f, 1.12f + r, z), Vector3(0.72f, 1.12f + r, z), r, r, lod ? 10 : 28, coil, true);
			m.rod(Vector3(0.72f, 1.12f + r, z), Vector3(-0.72f, 1.12f + r, z), r, r, lod ? 10 : 28, coil, true);
			if (lod == 0) {
				for (float side : { -1.0f, 1.0f }) {
					m.rod(Vector3(side * 0.722f, 1.12f + r, z), Vector3(side * 0.73f, 1.12f + r, z), 0.27f, 0.27f, 18, Paint(PLAIN, hex(0x101214)), true);
				}
				m.box(CAR, -0.85f, 1.1f, z - 0.8f, 0.85f, 1.3f, z - 0.45f, Paint(BOARDS, hex(0x7a5c3c)), ALL);
				m.box(CAR, -0.85f, 1.1f, z + 0.45f, 0.85f, 1.3f, z + 0.8f, Paint(BOARDS, hex(0x7a5c3c)), ALL);
			}
		}
	}
}

static void build_car(Mesher &m, int kind, int load, int lod) {
	if (kind == C_CAB || kind == C_SALOON) {
		saloon(m, kind == C_CAB, lod);
	} else if (kind == C_LOCO) {
		locomotive(m, lod);
	} else {
		wagon(m, kind, load, lod);
	}
}

} // namespace kit

using namespace kit;

namespace godot {

Dictionary kit_pack(const Out &o); // building_kit.cpp

// One car of a train. kind: 0 driving end and saloon, 1 saloon, 2 locomotive, 3 containers, 4 tank, 5 hopper, 6 flat;
// load: 0 or 1, what it carries.
Dictionary BuildingKit::build_rail_car(int kind, int load, int lod) const {
	Out out;
	kind = std::clamp(kind, 0, (int)C_COUNT - 1);
	out.solid.seed = 1;
	build_car(out.solid, kind, load, lod);
	Dictionary d = kit_pack(out);
	d["length"] = LENGTH[kind];
	d["pivot"] = PIVOT[kind];
	return d;
}

} // namespace godot
