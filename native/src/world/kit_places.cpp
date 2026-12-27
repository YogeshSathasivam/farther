// Places with a job: schools, halls, stations, works, yards, parks and stops.
#include "kit_parts.h"

#include <algorithm>

namespace kit {

const char *USE_NAMES[U_COUNT] = {
	"house", "semi", "terrace", "flats", "shop", "office", "tower", "school", "church", "hospital", "station", "hotel", "hall",
	"stadium", "factory", "warehouse", "barn", "park", "square", "car_park", "fuel", "bus_stop", "bus_depot", "taxi_rank",
	"depot", "parking", "cafe", "services", "farmhouse",
	"lodge", "pits", "shed", "platforms",
};

static Paint glow(Color c, uint8_t power) {
	Paint p(PLAIN, c);
	p.mode = GLOW;
	p.a = power;
	return p;
}

static const Color WHITE_LINE(0.36f, 0.36f, 0.34f), YELLOW_LINE(0.42f, 0.3f, 0.05f), BLUE_LINE(0.05f, 0.14f, 0.36f);

// Parking places side by side, from u0 on; each opens towards out.
static void spaces(Site &s, float u0, float n0, int count, float wide, float deep) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_26(s, false);
	Frame g = s.f.moved(0, 0.036f, 0);
	for (int k = 0; k <= count; k++) {
		parked_line(s, g, u0 + wide * k, n0, u0 + wide * k, n0 + deep);
	}
}

static Facade plain_facade(Site &s, int win) {
	Facade f;
	f.win = (uint8_t)win;
	f.frame = F_DARK;
	f.sill = false;
	f.trim = Paint(PLAIN, hex(0x3a3e42), METAL);
	(void)s;
	return f;
}

// A plain block with windows all round and a flat roof. Its front looks out of the frame.
static float slab(Site &s, const Frame &w, float u0, float n0, float u1, float n1, int floors, float height, float bay, const Facade &f, float v0 = 0.15f, int plant = 0) {
	float top = v0 + floors * height + 0.25f;
	int near = s.lod;
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(w, u0, n0, u1, n1, k);
		float len = k % 2 ? n1 - n0 : u1 - u0;
		wall(s, q, len, v0, floors, height, bay, f, 0.6f);
		s.m.panel(q, 0, top - 0.25f, len, top, f.wall);
	}
	s.lod = near;
	flat_roof(s, w, u0, n0, u1, n1, top, 0.7f, f.wall, f.trim);
	roof_plant(s, w, u0 + 0.6f, n0 + 0.6f, u1 - 0.6f, n1 - 0.6f, top + 0.02f, plant);
	s.solid_box(w, u0, 0, n0, u1, top, n1);
	return top;
}

static void yard(Site &s, const Paint &pt) {
	s.ground(s.f, -s.w * 0.5f, -s.d * 0.5f, s.w * 0.5f, s.d * 0.5f, 0.03f, pt);
}

// Along the front of a lot, but for the way in from u0 to u1. A paved lot is level and its street seldom is: only at the
// way in does one meet the other (see settle in world_town.cpp).
static void front_hedge(Site &s, float u0, float u1) {
	float a = s.w * 0.5f - 0.3f, b = s.d * 0.5f;
	hedge(s, s.f, -a, b - 0.75f, u0, b - 0.15f, 0.95f);
	hedge(s, s.f, u1, b - 0.75f, a, b - 0.15f, 0.95f);
}

static void name_board(Site &s, float u, float n, int number, Color c) {
	// A board on two legs beside the way in.
	if (s.lod > 1) {
		return;
	}
	Keep keep_69(s, false);
	Frame w = s.f.moved(u, 0, n);
	Paint p(PLAIN, c, GLOSS);
	s.m.box(w, -1.9f, 0.7f, -0.05f, 1.9f, 1.75f, 0.05f, p, ALL);
	for (float x : { -1.7f, 1.7f }) {
		s.m.box(w, x - 0.05f, 0, -0.05f, x + 0.05f, 1.8f, 0.05f, p.shaded(0.6f), OPEN);
	}
	sign(s, w, -1.8f, 1.0f, 1.8f, 1.45f, 0.06f, number);
	s.solid_box(w, -1.9f, 0, -0.06f, 1.9f, 1.8f, 0.06f);
}

void clock_face(Site &s, const Frame &w, float r) {
	Paint face = glow(hex(0xfff4d8), 60), dark(PLAIN, hex(0x14181a));
	Vector3 c = w.at(0, 0, 0);
	s.m.rod(c, c + w.n * 0.06f, r * 1.12f, r * 1.12f, s.lod ? 8 : 24, dark, true);
	s.m.rod(c + w.n * 0.06f, c + w.n * 0.09f, r, r, s.lod ? 8 : 24, face, true);
	if (!s.near()) {
		return;
	}
	Keep keep_88(s, true);
	for (int k = 0; k < 12; k++) {
		float g = 0.5236f * k;
		Frame q{ c, w.r * std::cos(g) + w.up * std::sin(g), w.up * std::cos(g) - w.r * std::sin(g), w.n };
		s.m.panel(q, -0.02f * r - 0.015f, r * 0.78f, 0.02f * r + 0.015f, r * 0.95f, dark, 0.095f);
	}
	for (int k = 0; k < 2; k++) {
		float g = k ? 0.9f : 4.1f;
		Frame q{ c, w.r * std::cos(g) + w.up * std::sin(g), w.up * std::cos(g) - w.r * std::sin(g), w.n };
		s.m.panel(q, -0.035f * r, -0.1f * r, 0.035f * r, r * (k ? 0.52f : 0.82f), dark, 0.1f + 0.005f * k);
	}
}

static void column(Site &s, const Vector3 &foot, float r, float h, const Paint &pt) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_105(s, false);
	s.m.lathe(foot, { Vector2(r * 1.45f, 0), Vector2(r * 1.45f, 0.16f), Vector2(r * 1.2f, 0.3f), Vector2(r, 0.4f), Vector2(r * 0.97f, h * 0.4f), Vector2(r * 0.82f, h - 0.4f), Vector2(r * 1.2f, h - 0.25f), Vector2(r * 1.35f, h) }, s.lod ? 7 : 18, pt);
	s.solid_box(Frame{ foot, s.f.r, s.f.up, s.f.n }, -r, 0, -r, r, h, r);
}

// --- School ------------------------------------------------------------------

void build_school(Site &s) {
	Rng &r = s.rng;
	int manner = 0;
	Facade f = city_look(s, manner);
	f.win = W_SCHOOL;
	f.shutters = 0;
	f.flowers = 0;
	f.surround = manner == 2 ? 0 : 2;
	float w = s.w, d = s.d, street = d * 0.5f;
	float bd = std::fmin(11.0f, d * 0.3f), front = std::fmin(9.0f, d * 0.2f);
	float n1 = street - front, n0 = n1 - bd;
	s.face = n1;
	float u0 = -w * 0.5f + 2.0f, u1 = std::fmin(u0 + w * 0.72f, w * 0.5f - 2.0f);
	yard(s, Paint(ASPHALT, Color(0.62f, 0.62f, 0.62f)));
	float top = slab(s, s.f, u0, n0, u1, n1, 2, 3.5f, 2.9f, f);
	// A wing at the back.
	float back = std::fmax(n0 - d * 0.32f, -street + 2.0f);
	slab(s, s.f, u0, back, u0 + bd, n0, 2, 3.5f, 2.9f, f);
	// The hall: taller, with high windows.
	Facade hall = f;
	hall.win = W_CASEMENT_WIDE;
	slab(s, s.f, u1 - bd * 1.4f, back + 2.0f, u1, n0, 1, 6.2f, 3.0f, hall);
	// The way in.
	float mid = u0 + (u1 - u0) * 0.42f;
	Frame q = side_of(s.f, u0, n0, u1, n1, 0);
	Color bright = cloth_colour(r);
	if (s.lod < 2) {
		Keep keep(s, false);
		float c = mid - u0;
		s.m.box(q, c - 3.2f, 0, 0, c + 3.2f, top + 0.6f, 0.7f, Paint(RENDER, bright, 0), OPEN | BACK, 0.7f, 1);
		Opening way{ c - 1.3f, 0.02f, c + 1.3f, 2.5f };
		one_window(s, q, way, -0.72f, W_TALL, F_DARK, 9);
		s.m.box(q, c - 2.6f, 2.9f, 0.7f, c + 2.6f, 3.1f, 2.6f, f.trim, ALL);
		sign(s, q, c - 2.8f, 3.4f, c + 2.8f, 4.1f, 0.72f, 64 + (s.seed & 3));
		s.door(q, c);
		s.light(q.at(c, 2.7f, 1.8f), Color(1.0f, 0.95f, 0.85f), 8.0f);
	}
	// Lawn in front, a fence with a gate, a flag, the playground behind.
	s.paving(-w * 0.5f, n1 + 1.8f, mid - 2.0f, street, 0.06f, Paint(GRASS, Color(0.42f, 0.8f, 0.55f)));
	s.paving(mid + 2.0f, n1 + 1.8f, w * 0.5f, street, 0.06f, Paint(GRASS, Color(0.42f, 0.8f, 0.55f)));
	Color iron = hex(0x24402f);
	fence(s, s.f, -w * 0.5f + 0.1f, street - 0.15f, mid - 2.0f, street - 0.15f, 1.5f, 2, iron);
	fence(s, s.f, mid + 2.0f, street - 0.15f, w * 0.5f - 0.1f, street - 0.15f, 1.5f, 2, iron);
	fence(s, s.f, -w * 0.5f + 0.1f, -street + 0.1f, w * 0.5f - 0.1f, -street + 0.1f, 1.8f, 3, hex(0x4a5a52));
	fence(s, s.f, -w * 0.5f + 0.1f, street, -w * 0.5f + 0.1f, -street, 1.8f, 3, hex(0x4a5a52));
	fence(s, s.f, w * 0.5f - 0.1f, -street, w * 0.5f - 0.1f, street, 1.8f, 3, hex(0x4a5a52));
	flagpole(s, s.f.at(mid + 4.5f, 0, street - 3.0f), 8.0f, bright, hex(0xf0f0ea));
	name_board(s, mid - 5.0f, street - 1.4f, 64 + (s.seed & 3), hex(0x1f3a5a));
	for (int k = 0; k < 3; k++) {
		s.tree(s.f.at(-w * 0.42f + w * 0.3f * k, 0, street - 4.0f), r.f(0.35f, 0.5f), 1);
	}
	if (s.lod < 2) {
		Keep keep(s, false);
		// A court with hoops.
		Frame g = s.f.moved((u0 + bd + u1 - bd * 1.4f) * 0.5f, 0.036f, (back + n0) * 0.5f - 1.0f);
		float a = std::fmin((u1 - bd * 1.4f - u0 - bd) * 0.5f - 1.5f, 11.0f), b = std::fmin((n0 - back) * 0.5f - 1.5f, 6.5f);
		if (a > 4.0f && b > 3.0f) {
			parked_line(s, g, -a, -b, a, -b, 0.08f, YELLOW_LINE);
			parked_line(s, g, -a, b, a, b, 0.08f, YELLOW_LINE);
			parked_line(s, g, -a, -b, -a, b, 0.08f, YELLOW_LINE);
			parked_line(s, g, a, -b, a, b, 0.08f, YELLOW_LINE);
			parked_line(s, g, 0, -b, 0, b, 0.08f, YELLOW_LINE);
			for (float e : { -1.0f, 1.0f }) {
				Vector3 p = g.at(e * (a + 0.3f), 0, 0);
				Paint post(PLAIN, hex(0x3a5a8a), GLOSS);
				s.m.rod(p, p + Vector3(0, 3.1f, 0), 0.06f, 0.06f, 7, post);
				Frame h{ p, -g.n * e, g.up, -g.r * e };
				s.m.box(h, -0.9f, 2.9f, 0.05f, 0.9f, 4.0f, 0.1f, Paint(PLAIN, hex(0xf0f0ea), GLOSS), ALL);
				s.solid_box(h, -0.08f, 0, -0.08f, 0.08f, 3, 0.08f);
			}
		}
		bicycle_stand(s, s.f.moved(u1 - 6.0f, 0.03f, n1 + 1.2f), 6);
	}
}

// --- Church ------------------------------------------------------------------

static void tall_windows(Site &s, const Frame &w, float len, int n, float v0, float v1, float half, const Paint &wall_paint, const Paint &trim) {
	std::vector<Opening> holes;
	for (int k = 0; k < n; k++) {
		float u = len * (k + 0.5f) / n;
		holes.push_back({ u - half, v0, u + half, v1 });
	}
	for (const Opening &o : holes) {
		// Pointed or round head made of short straight pieces.
		int parts = s.near() ? 6 : 2;
		float in = s.near() ? 0.02f : 0.015f;
		Paint glass(PLAIN);
		glass.mode = PANE;
		glass.a = (uint8_t)(W_TALL | (F_DARK << 6));
		float c = (o.u0 + o.u1) * 0.5f;
		Vector2 cell(half * 2.0f, 8.0f);
		s.m.quad(w.at(o.u0, v0, in), w.at(o.u1, v0, in), w.at(o.u1, v1, in), w.at(o.u0, v1, in), Vector2(half * 2 * 4, 8), Vector2(half * 2 * 5, 8), Vector2(half * 2 * 5, 8 + v1 - v0), Vector2(half * 2 * 4, 8 + v1 - v0), glass, 1, 1, cell);
		for (int j = 0; j < parts; j++) {
			float g0 = 3.14159f * j / parts, g1 = 3.14159f * (j + 1) / parts;
			auto arch = [&](float g, float k) { return Vector2(c + std::cos(g) * half * k, v1 + std::pow(std::sin(g), 0.8f) * half * 1.5f * k); };
			Vector2 a = arch(g0, 1), b = arch(g1, 1), a2 = arch(g0, 1.28f), b2 = arch(g1, 1.28f);
			s.m.tri(w.at(c, v1, in), w.at(a.x, a.y, in), w.at(b.x, b.y, in), Vector2(half, v1), a, b, Paint(PLAIN, hex(0x1a2026), DARK_GLASS));
			if (s.near()) {
				Keep keep(s, true);
				s.m.quad(w.at(a.x, a.y, 0.09f), w.at(a2.x, a2.y, 0.09f), w.at(b2.x, b2.y, 0.09f), w.at(b.x, b.y, 0.09f), trim);
				s.m.quad(w.at(b.x, b.y, 0.0f), w.at(a.x, a.y, 0.0f), w.at(a.x, a.y, 0.09f), w.at(b.x, b.y, 0.09f), trim, 0.6f, 0.8f);
				s.m.quad(w.at(a2.x, a2.y, 0.0f), w.at(b2.x, b2.y, 0.0f), w.at(b2.x, b2.y, 0.09f), w.at(a2.x, a2.y, 0.09f), trim, 0.8f, 0.8f);
			}
		}
		if (s.near()) {
			Keep keep(s, true);
			s.m.box(w, o.u0 - 0.22f * half - 0.05f, v0, 0, o.u0, v1, 0.09f, trim, SIDES);
			s.m.box(w, o.u1, v0, 0, o.u1 + 0.22f * half + 0.05f, v1, 0.09f, trim, SIDES);
			s.m.box(w, o.u0 - 0.25f, v0 - 0.16f, 0, o.u1 + 0.25f, v0, 0.16f, trim, FRONT | LEFT | RIGHT | TOP | BOTTOM);
			s.m.box(w, c - 0.04f, v0, 0, c + 0.04f, v1 + half * 1.3f, 0.06f, trim, SIDES);
		}
	}
	(void)wall_paint;
}

void build_church(Site &s) {
	Rng &r = s.rng;
	Mesher &m = s.m;
	const Frame &G = s.f; // the churchyard
	Roof roof;
	home_look(s, roof, true);
	Paint wall_paint = s.style == 1 || s.style == 3 ? Paint(s.style == 1 ? RUBBLE_WARM : RENDER_ROUGH, s.style == 1 ? Color(0.52f, 0.5f, 0.48f) : hex(0xf4eede)) : s.style == 5 ? Paint(CLAPBOARD, hex(0xf2f0ea)) : s.style == 2 ? Paint(RENDER, hex(0xf4f0e6)) : s.style == 4 ? Paint(BRICK_YELLOW) : Paint(r.chance(0.5f) ? STONE_OLD : RUBBLE);
	Paint trim(CONCRETE, hex(0xcfc6b2));
	if (s.style == 5) {
		trim = Paint(PLAIN, hex(0xf4f2ea), GLOSS);
	}
	bool domed = s.style == 1 || s.style == 3;
	if (roof.top.layer == SEAM || roof.top.layer == TILE) {
		roof.top = Paint(SLATE, Color(0.58f, 0.66f, 0.82f));
	}
	float wide = std::fmin(s.w * (domed ? 0.46f : 0.55f), r.f(9.5f, 12.0f)), len = r.f(20.0f, 28.0f);
	float tw = wide * 0.52f, n1 = s.d * 0.5f - 3.5f - tw * 0.6f;
	len = std::fmax(std::fmin(len, n1 + s.d * 0.5f - wide * 0.42f), 10.0f);
	float n0 = n1 - len;
	const Frame L = domed ? G.moved(-tw * 0.45f, 0.0f, 0.0f) : G; // with a tower at its side
	float h = r.f(6.5f, 8.5f);
	float hw = wide * 0.5f;
	// The nave, with buttresses.
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, -hw, n0, hw, n1, k);
		float l = k % 2 ? len : wide;
		m.panel(q, 0, -0.5f, l, h, wall_paint, 0, 0.6f, 1);
		if (k % 2) {
			int n = std::max(2, (int)(len / 4.4f));
			if (s.lod < 2) {
				Keep keep(s, false);
				tall_windows(s, q, l, n, 2.2f, h - 2.4f, 0.55f, wall_paint, trim);
				for (int j = 0; j <= n && s.style != 5; j++) {
					float u = std::fmin(std::fmax(l * j / n, 0.35f), l - 0.35f);
					m.box(q, u - 0.32f, 0, 0, u + 0.32f, h * 0.5f, 1.0f, wall_paint, SIDES, 0.7f, 1);
					m.quad(q.at(u - 0.32f, h * 0.5f, 1.0f), q.at(u + 0.32f, h * 0.5f, 1.0f), q.at(u + 0.32f, h * 0.72f, 0.0f), q.at(u - 0.32f, h * 0.72f, 0.0f), trim);
					m.tri(q.at(u + 0.32f, h * 0.5f, 1.0f), q.at(u + 0.32f, h * 0.5f, 0), q.at(u + 0.32f, h * 0.72f, 0), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), wall_paint);
					m.tri(q.at(u - 0.32f, h * 0.5f, 0), q.at(u - 0.32f, h * 0.5f, 1.0f), q.at(u - 0.32f, h * 0.72f, 0), Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), wall_paint);
				}
			}
		}
	}
	roof.eave = 0.35f;
	roof.verge = 0.15f;
	roof.pitch = domed ? 0.45f : 1.05f;
	roof.edge = trim;
	float ridge = gable_roof(s, L, -hw, n0, hw, n1, h, false, roof, wall_paint);
	s.solid_box(L, -hw, 0, n0, hw, h, n1);
	// The choir at the far end: half round.
	m.lathe(L.at(0, 0, n0), { Vector2(hw * 0.72f, -0.4f), Vector2(hw * 0.72f, h * 0.8f) }, s.lod ? 8 : 20, wall_paint, 1.5708f + yaw_of(L.n), 4.7124f + yaw_of(L.n));
	m.lathe(L.at(0, h * 0.8f, n0), { Vector2(hw * 0.7f, 0), Vector2(hw * 0.8f, 0), Vector2(0, hw * (domed ? 0.45f : 0.8f)) }, s.lod ? 8 : 20, roof.top, 1.5708f + yaw_of(L.n), 4.7124f + yaw_of(L.n));
	// The tower, over the way in or beside it.
	float c = domed ? hw + tw * 0.5f - 0.2f : 0.0f;
	float t1 = n1 + tw * 0.6f, t0 = t1 - tw, th = ridge + r.f(4.0f, 8.0f);
	float ta = c - tw * 0.5f, tb = c + tw * 0.5f;
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, ta, t0, tb, t1, k);
		m.panel(q, 0, -0.5f, tw, th, wall_paint, 0, 0.6f, 1);
		if (s.lod < 2) {
			Keep keep(s, false);
			// Openings where the bells hang.
			for (int j = 0; j < 2; j++) {
				float u = tw * (0.3f + 0.4f * j);
				m.panel(q, u - tw * 0.11f, th - 3.6f, u + tw * 0.11f, th - 1.3f, Paint(SHUTTER, hex(0x3a3630)), 0.015f);
				if (s.near()) {
					Keep keep(s, true);
					m.box(q, u - tw * 0.11f - 0.12f, th - 3.75f, 0, u + tw * 0.11f + 0.12f, th - 3.6f, 0.12f, trim, ALL);
					m.box(q, u - tw * 0.11f - 0.12f, th - 1.3f, 0, u + tw * 0.11f + 0.12f, th - 1.1f, 0.1f, trim, ALL);
				}
			}
			// Slits that light the stairs.
			for (float v = 4.6f; v < th - 7.6f; v += 3.4f) {
				m.box(q, tw * 0.5f - 0.34f, v - 0.12f, 0, tw * 0.5f + 0.34f, v + 1.62f, 0.06f, trim, OPEN);
				m.panel(q, tw * 0.5f - 0.17f, v, tw * 0.5f + 0.17f, v + 1.5f, Paint(PLAIN, hex(0x1a2430), DARK_GLASS), 0.07f);
			}
			if (k != 2) {
				clock_face(s, q.moved(tw * 0.5f, th - 5.1f, 0), tw * 0.17f);
			}
			if (s.style != 5) {
				for (float u : { 0.0f, tw - 0.5f }) {
					m.box(q, u, -0.4f, 0, u + 0.5f, th * 0.7f, 0.28f, trim.shaded(0.92f), FRONT | LEFT | RIGHT | TOP, 0.7f, 1);
				}
			}
		}
	}
	if (s.lod < 2) {
		Keep keep(s, false);
		std::vector<Vector2> plan = plan_of(ta, t0, tb, t1);
		m.moulding(L, plan, true, th - 0.3f, { Vector2(0, 0), Vector2(0.12f, 0.05f), Vector2(0.28f, 0.25f), Vector2(0.28f, 0.42f), Vector2(0, 0.46f) }, trim);
		m.moulding(L, plan, true, th - 4.3f, { Vector2(0, 0), Vector2(0.12f, 0.05f), Vector2(0.12f, 0.2f), Vector2(0, 0.25f) }, trim);
	}
	Vector3 cap = L.at(c, th + 0.1f, (t0 + t1) * 0.5f);
	float turn = yaw_of(L.n);
	if (domed) {
		// A small drum and a dome.
		m.deck(L, ta, t0, tb, t1, th, trim);
		m.lathe(cap, { Vector2(tw * 0.4f, 0), Vector2(tw * 0.4f, 1.5f), Vector2(tw * 0.46f, 1.55f), Vector2(tw * 0.46f, 1.75f) }, s.lod ? 8 : 20, wall_paint);
		m.lathe(cap + Vector3(0, 1.75f, 0), { Vector2(tw * 0.42f, 0), Vector2(tw * 0.4f, tw * 0.14f), Vector2(tw * 0.3f, tw * 0.3f), Vector2(tw * 0.15f, tw * 0.4f), Vector2(0, tw * 0.44f) }, s.lod ? 8 : 20, s.style == 3 ? Paint(PLAIN, hex(0x3a7a8a), GLOSS) : roof.top);
		cap.y += 1.75f + tw * 0.44f;
	} else {
		float sp = s.style == 2 ? 8.0f : r.f(6.0f, 13.0f);
		if (s.style == 2) {
			// An onion.
			Paint green(SEAM, hex(0x5a8a78));
			m.lathe(cap, { Vector2(0, 0), Vector2(tw * 0.62f, 0), Vector2(tw * 0.42f, 0.8f), Vector2(tw * 0.36f, 1.3f), Vector2(tw * 0.5f, 2.1f), Vector2(tw * 0.55f, 2.9f), Vector2(tw * 0.42f, 3.9f), Vector2(tw * 0.18f, 4.8f), Vector2(tw * 0.07f, 5.8f), Vector2(0.03f, sp) }, s.lod ? 8 : 16, green);
		} else {
			m.lathe(cap, { Vector2(0, 0), Vector2(tw * 0.7f, 0), Vector2(tw * 0.52f, sp * 0.14f) }, 4, roof.top, 0.7854f + turn, 7.0686f + turn);
			m.lathe(cap + Vector3(0, sp * 0.1f, 0), { Vector2(tw * 0.5f, 0), Vector2(0.03f, sp) }, 8, roof.top, turn, 6.2832f + turn);
			cap.y += sp * 0.1f;
		}
		cap.y += sp;
	}
	// A weather vane.
	Paint gold(PLAIN, hex(0xd8b050), GOLD);
	m.rod(cap - Vector3(0, 0.2f, 0), cap + Vector3(0, 1.4f, 0), 0.05f, 0.03f, 5, gold);
	m.lathe(cap + Vector3(0, 0.25f, 0), { Vector2(0.02f, -0.16f), Vector2(0.16f, 0), Vector2(0.02f, 0.16f) }, 8, gold);
	if (s.near()) {
		Keep keep(s, true);
		m.both(cap + Vector3(-0.5f, 1.0f, 0), cap + Vector3(0.5f, 1.0f, 0), cap + Vector3(0.35f, 1.35f, 0), cap + Vector3(-0.3f, 1.2f, 0), gold);
	}
	s.solid_box(L, ta, 0, t0, tb, th, t1);
	if (domed && s.lod < 2) {
		Keep keep(s, false);
		// A round window over the door, and a string course under the gable.
		Frame g = side_of(L, -hw, n0, hw, n1, 0);
		Vector3 eye = g.at(hw, h * 0.78f, 0.02f);
		int around = s.near() ? 20 : 10;
		for (int k = 0; k < around; k++) {
			float g0 = 6.2832f * k / around, g1 = 6.2832f * (k + 1) / around;
			auto rim = [&](float t, float rad, float out) { return eye + g.r * (std::cos(t) * rad) + Vector3(0, std::sin(t) * rad, 0) + g.n * out; };
			m.tri(eye, rim(g0, 0.85f, 0), rim(g1, 0.85f, 0), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Paint(PLAIN, hex(0x1a2430), DARK_GLASS));
			m.quad(rim(g0, 0.83f, 0.1f), rim(g0, 1.12f, 0.1f), rim(g1, 1.12f, 0.1f), rim(g1, 0.83f, 0.1f), trim);
			m.quad(rim(g0, 1.12f, 0.1f), rim(g0, 1.12f, -0.02f), rim(g1, 1.12f, -0.02f), rim(g1, 1.12f, 0.1f), trim.shaded(0.8f));
		}
		m.box(g, 0, h - 0.12f, 0, hw * 2, h + 0.12f, 0.12f, trim, OPEN | BOTTOM);
		// A niche high in the gable, a sill course, and a tall window with a pilaster to each side of the door.
		float low = 3.8f;
		m.box(g, 0.5f, low - 0.1f, 0, hw * 2 - 0.5f, low + 0.12f, 0.1f, trim, OPEN | BOTTOM);
		for (float e : { -1.0f, 1.0f }) {
			float u = hw + e * hw * 0.64f, half = 0.48f, v0 = 1.1f, v1 = 2.9f;
			m.panel(g, u - half, v0, u + half, v1, Paint(PLAIN, hex(0x1a2430), DARK_GLASS), 0.02f);
			int parts = s.near() ? 10 : 4;
			Vector3 c = g.at(u, v1, 0.02f);
			for (int k = 0; k < parts; k++) {
				float g0 = 3.1416f * k / parts, g1 = 3.1416f * (k + 1) / parts;
				auto arch = [&](float t, float rad, float out) { return c + g.r * (std::cos(t) * rad) + Vector3(0, std::sin(t) * rad, 0) + g.n * out; };
				m.tri(c, arch(g0, half, 0), arch(g1, half, 0), Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Paint(PLAIN, hex(0x1a2430), DARK_GLASS));
				m.quad(arch(g0, half, 0.09f), arch(g0, half + 0.24f, 0.09f), arch(g1, half + 0.24f, 0.09f), arch(g1, half, 0.09f), trim);
			}
			m.box(g, u - half - 0.24f, v0, 0, u - half, v1, 0.11f, trim, OPEN);
			m.box(g, u + half, v0, 0, u + half + 0.24f, v1, 0.11f, trim, OPEN);
			m.box(g, u - half - 0.34f, v0 - 0.2f, 0, u + half + 0.34f, v0, 0.2f, trim, ALL);
			float p = hw + e * 1.75f;
			m.box(g, p - 0.22f, 0, 0, p + 0.22f, h, 0.12f, trim.shaded(0.96f), SIDES);
			m.box(g, p - 0.32f, h - 0.42f, 0, p + 0.32f, h - 0.12f, 0.2f, trim, ALL);
			m.box(g, p - 0.3f, 0, 0, p + 0.3f, 0.6f, 0.18f, trim.shaded(0.9f), OPEN);
		}
		float rise = ridge - h;
		if (rise > 1.8f) {
			float a = h + rise * 0.22f, b = h + rise * 0.62f;
			m.box(g, hw - 0.52f, a - 0.12f, 0, hw + 0.52f, a, 0.22f, trim, ALL);
			m.panel(g, hw - 0.3f, a, hw + 0.3f, b, Paint(SHUTTER, hex(0x3a3630)), 0.03f);
			m.box(g, hw - 0.48f, a, 0, hw - 0.3f, b, 0.12f, trim, OPEN);
			m.box(g, hw + 0.3f, a, 0, hw + 0.48f, b, 0.12f, trim, OPEN);
			m.box(g, hw - 0.52f, b, 0, hw + 0.52f, b + 0.14f, 0.18f, trim, ALL);
		}
		m.box(g, 0, -0.4f, 0, hw * 2, 0.55f, 0.16f, trim.shaded(0.85f), OPEN, 0.65f, 0.95f);
		m.box(g, 0, 0, 0, 0.5f, h, 0.14f, trim.shaded(0.94f), SIDES);
		m.box(g, hw * 2 - 0.5f, 0, 0, hw * 2, h, 0.14f, trim.shaded(0.94f), SIDES);
	}
	// Doors, a path, a low wall, old trees.
	Frame q = side_of(L, domed ? -hw : ta, t0, domed ? hw : tb, domed ? n1 : t1, 0);
	float dc = domed ? hw : tw * 0.5f;
	if (s.lod < 2) {
		Keep keep(s, false);
		Opening way{ dc - 0.95f, 0.02f, dc + 0.95f, 2.9f };
		m.box(q, way.u0 - 0.35f, 0, 0, way.u1 + 0.35f, 3.35f, 0.3f, trim, OPEN);
		m.panel(q, way.u0, 0.02f, way.u1, way.v1, Paint(BARN, hex(0x7a4a2a, 1.5f)), 0.31f);
		if (s.near()) {
			Keep keep(s, true);
			for (float v : { 0.5f, 1.4f, 2.3f }) {
				m.box(q, way.u0 + 0.05f, v, 0.31f, way.u1 - 0.05f, v + 0.08f, 0.33f, Paint(PLAIN, hex(0x1a1a1a), METAL), FRONT | TOP);
			}
			m.panel(q, dc - 0.01f, 0.02f, dc + 0.01f, way.v1, Paint(PLAIN, hex(0x100c08)), 0.32f);
		}
		steps(s, q, dc, 3.4f, 0.17f, trim);
		s.door(q, dc);
		s.light(q.at(dc, 3.8f, 1.2f), Color(1.0f, 0.8f, 0.55f), 9.0f);
	}
	float street = s.d * 0.5f;
	Vector3 dp = q.at(dc, 0, 0);
	float du = (dp - G.o).dot(G.r), dn = (dp - G.o).dot(G.n);
	s.face = dn;
	s.paving(du - 1.4f, dn, du + 1.4f, street, 0.03f, s.style == 1 || s.style == 3 ? Paint(COBBLE) : Paint(GRAVEL));
	Paint cope;
	Paint gw = s.style == 5 ? Paint(RUBBLE) : garden_wall_of(s, cope);
	if (s.style == 5) {
		cope = trim;
	}
	low_wall(s, G, -s.w * 0.5f + 0.1f, street - 0.4f, du - 1.6f, street - 0.1f, 0.9f, gw, cope);
	low_wall(s, G, du + 1.6f, street - 0.4f, s.w * 0.5f - 0.1f, street - 0.1f, 0.9f, gw, cope);
	for (int k = 0; k < 5; k++) {
		float u = (k % 2 ? 1 : -1) * s.w * r.f(0.36f, 0.44f);
		s.tree(G.at(u, 0, street - 5.0f - s.d * 0.2f * k), r.f(0.4f, 0.65f), s.style == 1 || s.style == 3 ? 3 : 0);
	}
	if (s.near()) {
		Keep keep(s, true);
		Frame b = G.moved(du + 3.0f, 0.0f, street - 2.4f);
		bench(s.out.loose, b, 0);
		s.seat(b);
	}
}

// --- Town hall ---------------------------------------------------------------

void build_hall(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	Paint stone = s.style == 0 || s.style == 4 ? Paint(ASHLAR) : s.style == 1 || s.style == 3 ? Paint(SANDSTONE, Color(0.55f, 0.52f, 0.46f)) : Paint(RENDER, s.style == 5 ? hex(0xe8d8b0) : hex(0xf0e4c4));
	Paint trim(CONCRETE, hex(0xdcd4c2));
	Facade f;
	f.wall = stone;
	f.trim = trim;
	f.win = W_SASH;
	f.surround = 3;
	float w = std::fmin(s.w - 4.0f, 34.0f), d = std::fmin(s.d - 12.0f, 17.0f);
	d = std::fmax(d, 9.0f);
	float n1 = s.d * 0.5f - std::fmin(9.0f, s.d * 0.3f), n0 = n1 - d, hu = w * 0.5f;
	float v0 = 1.05f, storey_h = 4.1f, top = v0 + 2 * storey_h + 0.7f;
	s.face = n1 + 5.6f; // the steps before it stand on level ground
	s.paving(-s.w * 0.5f, -s.d * 0.5f, s.w * 0.5f, s.d * 0.5f, 0.03f, paving_of(s));
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, -hu, n0, hu, n1, k);
		float len = k % 2 ? d : w;
		wall(s, q, len, v0, 2, storey_h, 3.1f, f, 0.0f);
		m.panel(q, 0, top - 0.7f, len, top, stone);
	}
	std::vector<Vector2> plan = plan_of(-hu, n0, hu, n1);
	m.moulding(L, plan, true, 0, { Vector2(0.18f, -0.4f), Vector2(0.18f, v0 - 0.12f), Vector2(0, v0) }, trim.shaded(0.85f), 0.8f);
	if (s.lod < 2) {
		Keep keep(s, false);
		m.moulding(L, plan, true, v0 + storey_h - 0.2f, { Vector2(0, 0), Vector2(0.12f, 0.04f), Vector2(0.12f, 0.26f), Vector2(0, 0.3f) }, trim);
		m.moulding(L, plan, true, top - 0.55f, { Vector2(0, 0), Vector2(0.12f, 0.05f), Vector2(0.14f, 0.2f), Vector2(0.4f, 0.3f), Vector2(0.55f, 0.4f), Vector2(0.58f, 0.58f), Vector2(0, 0.66f) }, trim);
	}
	flat_roof(s, L, -hu, n0, hu, n1, top, 1.0f, stone, trim, Paint(SEAM, hex(0x7a9086)));
	s.solid_box(L, -hu, 0, n0, hu, top, n1);
	// The porch: steps, columns, and a gable over them.
	float ph = std::fmin(w * 0.22f, 6.5f), pd = 3.4f;
	Frame q = side_of(L, -hu, n0, hu, n1, 0);
	m.box(q, hu - ph, 0, 0, hu + ph, v0, pd, trim.shaded(0.9f), OPEN, 0.8f, 1);
	int treads = 6;
	for (int k = 0; k < treads && s.lod < 2; k++) {
		float v = v0 * (treads - k) / (treads + 1.0f) + 0.0f;
		m.box(q, hu - ph - 0.3f, 0, pd + 0.34f * k, hu + ph + 0.3f, v, pd + 0.34f * (k + 1), trim, FRONT | LEFT | RIGHT | TOP, 0.85f, 1);
	}
	s.solid_box(q, hu - ph, 0, 0, hu + ph, v0, pd + 1.0f);
	float ch = storey_h * 2.0f - 0.8f;
	int cols = 6;
	for (int k = 0; k < cols; k++) {
		column(s, q.at(hu - ph + 0.45f + (ph * 2 - 0.9f) * k / (cols - 1), v0, pd - 0.5f), 0.34f, ch, Paint(RENDER, hex(0xe6decb)));
	}
	m.box(q, hu - ph - 0.1f, v0 + ch, 0, hu + ph + 0.1f, v0 + ch + 0.9f, pd, trim, OPEN | BOTTOM);
	Roof cap;
	cap.top = Paint(SEAM, hex(0x7a9086));
	cap.pitch = 0.42f;
	cap.eave = 0.35f;
	cap.verge = 0.3f;
	cap.edge = trim;
	cap.gutters = false;
	gable_roof(s, L, -ph - 0.1f, n1, ph + 0.1f, n1 + pd, v0 + ch + 0.9f, false, cap, trim);
	sign(s, q, hu - ph + 0.5f, v0 + ch + 0.2f, hu + ph - 0.5f, v0 + ch + 0.2f + (ph * 2 - 1.0f) / 16.0f + 0.2f, pd + 0.02f, 76 + (s.seed & 3));
	if (s.lod < 2) {
		Keep keep(s, false);
		for (int k = 0; k < 3; k++) {
			float u = hu + (k - 1) * ph * 0.62f;
			Opening o{ u - 0.8f, v0, u + 0.8f, v0 + 3.0f };
			m.panel(q, o.u0 - 0.2f, v0, o.u1 + 0.2f, o.v1 + 0.2f, trim, 0.03f);
			m.panel(q, o.u0, v0, o.u1, o.v1, Paint(BARN, hex(0x5a3a24, 1.6f)), 0.05f);
			m.panel(q, u - 0.012f, v0, u + 0.012f, o.v1, Paint(PLAIN, hex(0x0c0a08)), 0.055f);
		}
		s.door(q, hu);
		s.light(q.at(hu, 5.0f, 2.4f), Color(1.0f, 0.85f, 0.62f), 13.0f);
	}
	// A dome over the middle, or the clock tower.
	if (s.seed % 5 < 2) {
		float c = (n0 + n1) * 0.5f, rad = std::fmin(d * 0.36f, 6.0f);
		Paint skin(SEAM, hex(0x6a9a86));
		int sides = s.lod == 0 ? 24 : s.lod == 1 ? 12 : 8;
		m.lathe(L.at(0, top, c), { Vector2(rad * 1.2f, 0), Vector2(rad * 1.2f, 1.6f), Vector2(rad, 1.7f), Vector2(rad, 5.2f), Vector2(rad * 1.12f, 5.5f), Vector2(rad * 1.12f, 5.9f) }, sides, stone);
		if (s.lod < 2) {
			Keep keep(s, false);
			for (int k = 0; k < 12; k++) {
				float g = 6.2831853f * k / 12.0f;
				Vector3 at = L.at(std::sin(g) * (rad + 0.25f), top + 1.7f, c + std::cos(g) * (rad + 0.25f));
				m.rod(at, at + Vector3(0, 3.5f, 0), 0.24f, 0.2f, s.lod ? 5 : 9, trim);
			}
		}
		dome(s, L.at(0, top + 5.9f, c), rad * 1.05f, skin, trim, true);
	} else {
	float tw = std::fmin(d * 0.36f, 5.4f), c = (n0 + n1) * 0.5f, tv = top + 0.2f, th = r.f(8.0f, 12.0f);
	for (int k = 0; k < 4; k++) {
		Frame e = side_of(L, -tw * 0.5f, c - tw * 0.5f, tw * 0.5f, c + tw * 0.5f, k);
		m.panel(e, 0, tv, tw, tv + th, stone);
		if (s.lod < 2) {
			Keep keep(s, false);
			clock_face(s, e.moved(tw * 0.5f, tv + th - tw * 0.55f, 0), tw * 0.33f);
			m.panel(e, tw * 0.3f, tv + 1.4f, tw * 0.7f, tv + th - tw * 1.15f, Paint(SHUTTER, hex(0x4a4640)), 0.02f);
			for (float u : { 0.0f, tw - 0.45f }) {
				m.box(e, u, tv, 0, u + 0.45f, tv + th, 0.14f, trim, SIDES);
			}
		}
	}
	std::vector<Vector2> tp = plan_of(-tw * 0.5f, c - tw * 0.5f, tw * 0.5f, c + tw * 0.5f);
	m.moulding(L, tp, true, tv + th - 0.1f, { Vector2(0.14f, 0), Vector2(0.45f, 0.35f), Vector2(0.45f, 0.6f), Vector2(-0.3f, 0.75f) }, trim);
	Vector3 k0 = L.at(0, tv + th + 0.6f, c);
	Paint copper(SEAM, hex(0x6a9a86));
	m.lathe(k0, { Vector2(tw * 0.42f, 0), Vector2(tw * 0.42f, 1.8f) }, s.lod ? 6 : 14, trim);
	m.lathe(k0 + Vector3(0, 1.8f, 0), { Vector2(0, 0), Vector2(tw * 0.48f, 0), Vector2(tw * 0.44f, tw * 0.16f), Vector2(tw * 0.3f, tw * 0.36f), Vector2(tw * 0.1f, tw * 0.5f), Vector2(0.05f, tw * 0.95f) }, s.lod ? 8 : 18, copper);
	}
	flagpole(s, L.at(-ph - 3.0f, 0, n1 + pd + 1.0f), 9.0f, hex(0x1f3f7a), hex(0xf0d870));
	flagpole(s, L.at(ph + 3.0f, 0, n1 + pd + 1.0f), 9.0f, hex(0x8a2a24), hex(0xf0f0ea));
	for (float u : { -w * 0.36f, w * 0.36f }) {
		planter(s, L.moved(u, 0.03f, n1 + 3.0f), 4.0f, 1.2f, 0.5f, trim);
		lamp_low(s, L.at(u, 0.03f, n1 + 5.5f), 4.2f, 1);
	}
}

// --- Hospital ----------------------------------------------------------------

static void big_h(Site &s, const Frame &w, float h, Color ground) {
	s.m.box(w, -h * 0.5f, 0, 0, h * 0.5f, h, 0.15f, Paint(PLAIN, ground, GLOSS), OPEN | BOTTOM);
	Paint white = glow(hex(0xf6f8ff), 90);
	s.m.panel(w, -h * 0.3f, h * 0.18f, -h * 0.16f, h * 0.82f, white, 0.155f);
	s.m.panel(w, h * 0.16f, h * 0.18f, h * 0.3f, h * 0.82f, white, 0.155f);
	s.m.panel(w, -h * 0.16f, h * 0.43f, h * 0.16f, h * 0.57f, white, 0.155f);
}

void build_hospital(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Facade f = plain_facade(s, W_WARD);
	f.wall = r.chance(0.5f) ? Paint(STONE_PANEL, hex(0xe4e2dc)) : Paint(CLADDING, hex(0xdfe4e6));
	Facade low = f;
	low.wall = Paint(BRICK_YELLOW);
	low.win = W_MODERN;
	float street = s.d * 0.5f, w = s.w;
	yard(s, Paint(ASPHALT, Color(0.6f, 0.6f, 0.6f)));
	front_hedge(s, -8.5f, 8.5f);
	float n1 = street - std::fmin(16.0f, s.d * 0.28f), n0 = -street + 3.0f, hu = w * 0.5f - 3.0f;
	slab(s, L, -hu, n0, hu, n1, 2, 3.9f, 3.3f, low);
	// Two ward blocks standing on it.
	float deep = std::fmin(16.0f, (n1 - n0) * 0.55f), v = 2 * 3.9f + 0.4f;
	int up = 4 + r.i(4);
	Frame a = L.moved(0, v, 0);
	float back = n0 + 1.5f;
	size_t boxes = s.out.boxes.size();
	float top = slab(s, a, -hu * 0.9f, back, hu * 0.42f, back + deep, up, 3.6f, 3.1f, f, 0.0f);
	slab(s, a, hu * 0.42f + 0.01f, back - 0.6f, hu * 0.42f + 7.0f, std::fmin(back + deep + 1.2f, n1 - 1.0f), up + 1, 3.6f, 3.6f, plain_facade(s, W_CURTAIN), 0.0f);
	(void)boxes;
	big_h(s, L.moved(-hu * 0.7f, v + top - 3.8f, back + deep), 3.0f, hex(0x1a56a8));
	// Landing place for a helicopter.
	if (s.lod < 2) {
		Keep keep(s, false);
		Vector3 h = L.at(-hu * 0.45f, v + top + 1.4f, back + deep * 0.5f);
		float rad = std::fmin(deep * 0.48f, 7.0f);
		s.m.lathe(h, { Vector2(rad * 0.3f, -1.4f), Vector2(rad, -0.4f), Vector2(rad, 0.0f), Vector2(0, 0.0f) }, s.lod ? 10 : 24, Paint(CONCRETE, hex(0x7a8486)));
		Frame g{ h + Vector3(0, 0.02f, 0), L.r, L.up, L.n };
		for (float u : { -1.0f, 1.0f }) {
			parked_line(s, g, u * rad * 0.28f, -rad * 0.42f, u * rad * 0.28f, rad * 0.42f, rad * 0.12f, Color(0.4f, 0.4f, 0.4f));
		}
		parked_line(s, g, -rad * 0.28f, 0, rad * 0.28f, 0, rad * 0.12f, Color(0.4f, 0.4f, 0.4f));
	}
	Frame q = side_of(L, -hu, n0, hu, n1, 0);
	if (s.lod < 2) {
		Keep keep(s, false);
		Paint white(PLAIN, hex(0xe8ecee), GLOSS);
		// Main way in: a glass hall under a wide roof.
		float c = hu * 0.95f;
		Shopfront p;
		p.inside = 14;
		p.look = 2;
		p.sign = 68 + (s.seed & 3);
		p.height = 4.4f;
		p.paint = hex(0x1f5a8a);
		Frame g = q.moved(c - 6.0f, 0, 2.6f);
		shopfront(s, g, 0, 12.0f, p, white);
		s.m.box(g, 0, 0, -2.6f, 12.0f, 4.4f, -0.02f, white, LEFT | RIGHT);
		s.m.box(g, -0.6f, 4.4f, -2.6f, 12.6f, 4.75f, 2.4f, white, ALL);
		s.solid_box(g, 0, 0, -2.6f, 12.0f, 4.5f, 0);
		s.light(g.at(6.0f, 3.9f, 1.4f), Color(0.9f, 0.96f, 1.0f), 13.0f);
		// Where ambulances stop.
		float e = hu * 0.28f;
		s.m.box(q, e - 5.0f, 3.9f, 0, e + 5.0f, 4.7f, 6.5f, Paint(PLAIN, hex(0xb8281e), GLOSS), ALL);
		sign(s, q, e - 3.6f, 3.95f, e + 3.6f, 4.65f, 6.52f, 118);
		for (float u : { e - 4.7f, e + 4.7f }) {
			s.m.rod(q.at(u, 0, 6.1f), q.at(u, 3.9f, 6.1f), 0.12f, 0.12f, 10, white);
			s.solid_box(q, u - 0.12f, 0, 5.98f, u + 0.12f, 3.9f, 6.22f);
		}
		for (int k = 0; k < 2; k++) {
			roller_door(s, q, { e - 3.4f + 3.6f * k, 0.05f, e - 0.2f + 3.6f * k, 3.2f }, hex(0xc8d0d4));
		}
		s.m.quad(q.at(e - 1.5f, 3.88f, 2.6f), q.at(e + 1.5f, 3.88f, 2.6f), q.at(e + 1.5f, 3.88f, 3.0f), q.at(e - 1.5f, 3.88f, 3.0f), glow(hex(0xf0f6ff), 210));
		s.light(q.at(e, 3.6f, 3.0f), Color(0.92f, 0.96f, 1.0f), 10.0f);
	}
	name_board(s, w * 0.5f - 5.0f, street - 1.5f, 68 + (s.seed & 3), hex(0x1a56a8));
	int n = (int)((w - 14.0f) / 2.6f);
	spaces(s, -w * 0.5f + 7.0f, street - 6.0f, n, 2.6f, 5.0f);
	for (int k = 0; k < 4; k++) {
		s.tree(L.at(-w * 0.5f + 3.0f + (w - 6.0f) * k / 3.0f, 0, street - 1.6f), r.f(0.3f, 0.42f), 1);
		lamp_low(s, L.at(-w * 0.4f + w * 0.8f * k / 3.0f, 0.03f, street - 8.0f), 6.0f, 0);
	}
}

// --- Railway station ---------------------------------------------------------

void build_station(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	int manner = 0;
	Facade f = city_look(s, manner);
	if (s.style == 0 || s.style == 4) {
		f.wall = Paint(BRICK_RED);
	}
	f.shutters = 0;
	f.win = W_SASH;
	f.surround = manner == 2 ? 0 : 1;
	float w = s.w, street = s.d * 0.5f;
	float bw = std::fmin(w - 6.0f, 46.0f), hu = bw * 0.5f;
	bool rails = s.d > 34.0f;
	float bd = std::fmin(11.0f, s.d * 0.35f), n1 = street - std::fmin(12.0f, s.d * 0.26f), n0 = n1 - bd;
	yard(s, Paint(ASPHALT, Color(0.62f, 0.62f, 0.62f)));
	front_hedge(s, -8.5f, 8.5f);
	m.box(L, -w * 0.5f, 0, n0 - 5.0f, w * 0.5f, 0.12f, n1 + 4.0f, paving_of(s), OPEN);
	// Two wings and a high hall between them.
	float mid = std::fmin(8.0f, hu * 0.42f);
	Roof roof;
	home_look(s, roof, true);
	roof.eave = 0.6f;
	if (roof.top.layer == SEAM) {
		roof.top = Paint(SLATE, Color(0.58f, 0.66f, 0.82f));
	}
	for (int k = 0; k < 2; k++) {
		float u0 = k ? mid : -hu, u1 = k ? hu : -mid;
		for (int e = 0; e < 4; e++) {
			Frame q = side_of(L, u0, n0, u1, n1, e);
			wall(s, q, e % 2 ? bd : u1 - u0, 0.12f, 1, 4.6f, 3.2f, f, 0.4f, e == (k ? 3 : 1));
		}
		hip_roof(s, L, u0, n0, u1, n1, 4.72f, roof);
		s.solid_box(L, u0, 0, n0, u1, 4.8f, n1);
	}
	float hh = 9.5f, h1 = n1 + 1.2f, h0 = n0 - 0.4f;
	for (int e = 0; e < 4; e++) {
		Frame q = side_of(L, -mid, h0, mid, h1, e);
		float len = e % 2 ? h1 - h0 : mid * 2;
		m.panel(q, 0, -0.3f, len, hh, f.wall, 0, 0.65f, 1);
		if (e % 2 == 0) {
			// A great round window over the doors.
			Vector3 c = q.at(mid, 5.3f, 0.02f);
			float rad = mid * 0.62f;
			int n = s.lod ? 8 : 20;
			for (int k = 0; k < n; k++) {
				float g0 = 3.14159f * k / n, g1 = 3.14159f * (k + 1) / n;
				Vector3 p = c + q.r * (std::cos(g0) * rad) + q.up * (std::sin(g0) * rad), t = c + q.r * (std::cos(g1) * rad) + q.up * (std::sin(g1) * rad);
				m.tri(c, p, t, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Paint(PLAIN, hex(0x26333c), DARK_GLASS));
				if (s.lod < 2) {
					Keep keep(s, false);
					Vector3 o = q.n * 0.12f;
					m.quad(p + o, p + (p - c) * 0.1f + o, t + (t - c) * 0.1f + o, t + o, f.trim);
				}
			}
			if (s.lod < 2) {
				// Its bars, each as long as the arch leaves it.
				const Paint bar(PLAIN, hex(0xd8d4c8), METAL);
				for (int k = -3; k <= 3; k++) {
					const float x = rad * 0.25f * k;
					m.box(q, mid + x - 0.05f, 5.3f, 0.02f, mid + x + 0.05f, 5.3f + std::sqrt(rad * rad - x * x), 0.1f, bar, OPEN);
				}
				for (int k = 1; k <= 2; k++) {
					const float y = rad * 0.33f * k, x = std::sqrt(rad * rad - y * y);
					m.box(q, mid - x, 5.3f + y - 0.05f, 0.02f, mid + x, 5.3f + y + 0.05f, 0.09f, bar, OPEN);
				}
			}
			m.box(q, mid - rad - 0.1f, 5.15f, 0, mid + rad + 0.1f, 5.4f, 0.16f, f.trim, ALL);
		}
		if (e % 2 == 0 && s.lod < 2) {
			Keep keep(s, false);
			// Doors to the street, and to the platforms behind.
			for (int k = 0; k < 3; k++) {
				float c = mid + (k - 1) * mid * 0.6f;
				one_window(s, q, { c - 1.1f, 0.13f, c + 1.1f, 3.3f }, -0.02f, W_TALL, F_DARK, (uint8_t)(3 + k));
				m.box(q, c - 1.3f, 0.12f, 0, c - 1.1f, 3.5f, 0.2f, f.trim, OPEN);
				m.box(q, c + 1.1f, 0.12f, 0, c + 1.3f, 3.5f, 0.2f, f.trim, OPEN);
				s.door(q, c);
			}
			m.box(q, 0.3f, 3.5f, 0, mid * 2 - 0.3f, 3.75f, 3.2f, Paint(PLAIN, hex(0x2c3a34), METAL), ALL);
			if (e == 2) {
				continue;
			}
			// On the edge of the roof over the doors, which would hide it from the street if it hung on the wall behind.
			m.box(q, mid - 4.1f, 3.7f, 2.96f, mid + 4.1f, 4.8f, 3.06f, Paint(PLAIN, hex(0x2c3a34), METAL), ALL);
			sign(s, q.moved(0, 0, 3.06f), mid - 4.0f, 3.76f, mid + 4.0f, 4.72f, 0.03f, 72 + (s.seed & 3));
			clock_face(s, q.moved(mid, 5.3f + mid * 0.62f * 0.5f, 0.12f), 0.85f);
			s.light(q.at(mid, 3.3f, 1.8f), Color(1.0f, 0.88f, 0.66f), 13.0f);
		}
	}
	Roof high = roof;
	high.pitch = 0.5f;
	high.edge = f.trim;
	gable_roof(s, L, -mid, h0, mid, h1, hh, false, high, f.wall);
	s.solid_box(L, -mid, 0, h0, mid, hh, h1);
	// Platforms under their own roofs, and rails between.
	if (rails) {
		float p0 = n0 - 6.0f, back = -street + 0.5f;
		Paint platform(CONCRETE_SLAB, hex(0xb0aca4)), edge(PLAIN, hex(0xe8e4d8)), steel(PLAIN, hex(0x9a8a7c), METAL);
		int tracks = std::max(1, std::min(3, (int)((p0 - back) / 9.0f)));
		for (int t = 0; t < tracks; t++) {
			float c = p0 - 2.2f - 9.0f * t;
			m.box(L, -w * 0.5f, 0, c - 1.8f, w * 0.5f, 0.05f, c + 1.8f, Paint(GRAVEL, Color(0.36f, 0.33f, 0.3f)), TOP);
			if (s.lod < 2) {
				Keep keep(s, false);
				if (s.near()) {
					Keep keep(s, true);
					for (float u = -w * 0.5f + 0.3f; u < w * 0.5f; u += 0.7f) {
						m.box(L, u, 0.05f, c - 1.25f, u + 0.24f, 0.12f, c + 1.25f, Paint(CONCRETE, hex(0x8a867c)), OPEN);
					}
				}
				for (float e : { -0.75f, 0.72f }) {
					m.box(L, -w * 0.5f, 0.12f, c + e, w * 0.5f, 0.26f, c + e + 0.07f, steel, FRONT | BACK | TOP);
				}
			}
			// The platform beyond this pair of rails.
			float a = c - 1.8f, b = std::fmax(a - 5.4f, back);
			if (a - b < 2.0f) {
				continue;
			}
			m.box(L, -w * 0.5f + 1.0f, 0, b, w * 0.5f - 1.0f, 0.95f, a, platform, OPEN, 0.7f, 1);
			m.box(L, -w * 0.5f + 1.0f, 0.95f, a - 0.35f, w * 0.5f - 1.0f, 0.96f, a - 0.25f, edge, TOP);
			s.solid_box(L, -w * 0.5f + 1.0f, 0, b, w * 0.5f - 1.0f, 0.95f, a);
			if (s.lod < 2) {
				Keep keep(s, false);
				float cn = (a + b) * 0.5f;
				Paint green(PLAIN, hex(0x2a4a3c), GLOSS);
				for (float u = -w * 0.36f; u < w * 0.37f; u += 6.0f) {
					m.rod(L.at(u, 0.95f, cn), L.at(u, 4.6f, cn), 0.1f, 0.08f, 8, green);
				}
				m.box(L, -w * 0.4f, 4.6f, cn - 2.3f, w * 0.4f, 4.8f, cn + 2.3f, green, ALL);
				if (s.near()) {
					Keep keep(s, true);
					// No seat() for these: the way over is across the rails.
					bench(s.out.loose, L.moved(-w * 0.2f, 0.95f, cn + 0.4f), 0);
					bench(s.out.loose, L.moved(w * 0.2f, 0.95f, cn + 0.4f), 0);
				}
				s.m.quad(L.at(-w * 0.35f, 4.58f, cn - 0.1f), L.at(w * 0.35f, 4.58f, cn - 0.1f), L.at(w * 0.35f, 4.58f, cn + 0.1f), L.at(-w * 0.35f, 4.58f, cn + 0.1f), glow(hex(0xfff0d8), 120));
			}
		}
		fence(s, L, -w * 0.5f + 0.2f, back - 0.2f, w * 0.5f - 0.2f, back - 0.2f, 1.8f, 3, hex(0x4a5650));
	}
	for (float u : { -hu * 0.8f, hu * 0.8f }) {
		lamp_low(s, L.at(u, 0.12f, n1 + 3.4f), 4.4f, manner == 2 ? 0 : 1);
		planter(s, L.moved(u * 0.75f, 0.12f, n1 + 2.6f), 3.0f, 0.8f, 0.5f, f.trim);
	}
	bicycle_stand(s, L.moved(-hu * 0.45f, 0.12f, n1 + 1.4f), 8);
	int n = (int)((w - 16.0f) / 2.6f);
	if (street - n1 > 10.0f) {
		spaces(s, -w * 0.5f + 8.0f, street - 5.4f, n, 2.6f, 4.8f);
	}
}

// --- Stadium -----------------------------------------------------------------

void build_stadium(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	yard(s, Paint(STONE_PANEL, hex(0x94948e)));
	float a = s.w * 0.5f - 9.0f, b = s.d * 0.5f - 9.0f;
	int n = s.lod == 0 ? 56 : s.lod == 1 ? 32 : 20;
	Color team = cloth_colour(r);
	Paint seats(CORRUGATED, team), seats2(CORRUGATED, hex(0xd8dce0)), shell(CLADDING, hex(0xc8ced2)), concrete(CONCRETE, hex(0xa8a69e));
	auto ring = [&](int k, float in, float v) {
		// A rectangle with well rounded corners.
		float g = 6.2832f * k / n, c = std::cos(g), t = std::sin(g), p = 0.5f;
		float x = (c < 0 ? -1 : 1) * std::pow(std::fabs(c), p) * (a - in), z = (t < 0 ? -1 : 1) * std::pow(std::fabs(t), p) * (b - in);
		return L.at(x, v, -z);
	};
	struct Row { float in, v; };
	float deep = std::fmin(std::fmin(a, b) * 0.5f, 26.0f);
	float high = deep * 0.62f + 4.0f;
	for (int k = 0; k < n; k++) {
		int j = k + 1;
		// Outside: a glass foot, a pale shell, then the lit rim of the roof.
		Paint glass(PLAIN, hex(0x20282e), DARK_GLASS);
		m.quad(ring(k, 1.5f, 0), ring(j, 1.5f, 0), ring(j, 1.5f, 4.5f), ring(k, 1.5f, 4.5f), k % 4 == 0 ? concrete : glass, 0.7f, 0.9f);
		m.quad(ring(j, 0, 4.5f), ring(k, 0, 4.5f), ring(k, 1.5f, 4.5f), ring(j, 1.5f, 4.5f), concrete, 0.6f, 0.6f);
		m.quad(ring(k, 0, 4.5f), ring(j, 0, 4.5f), ring(j, -1.2f, high), ring(k, -1.2f, high), k % 2 ? shell : shell.shaded(0.9f));
		m.quad(ring(k, -1.2f, high), ring(j, -1.2f, high), ring(j, -1.2f, high + 0.5f), ring(k, -1.2f, high + 0.5f), glow(hex(0xd8e8ff), 70));
		// Inside: two tiers of seats.
		float m0 = deep * 0.48f;
		m.quad(ring(j, deep, 1.0f), ring(k, deep, 1.0f), ring(k, deep, 0), ring(j, deep, 0), concrete);
		m.quad(ring(k, deep, 1.0f), ring(k, m0, high * 0.42f), ring(j, m0, high * 0.42f), ring(j, deep, 1.0f), k % 7 == 3 ? seats2 : seats);
		m.quad(ring(k, m0, high * 0.42f), ring(k, m0, high * 0.52f), ring(j, m0, high * 0.52f), ring(j, m0, high * 0.42f), concrete, 0.6f, 0.8f);
		m.quad(ring(k, m0, high * 0.52f), ring(k, 1.0f, high * 0.95f), ring(j, 1.0f, high * 0.95f), ring(j, m0, high * 0.52f), k % 5 == 1 ? seats2 : seats);
		// The back of the last row, up to the roof.
		m.quad(ring(j, 1.0f, high * 0.95f), ring(k, 1.0f, high * 0.95f), ring(k, -1.2f, high + 0.3f), ring(j, -1.2f, high + 0.3f), concrete, 0.5f, 0.5f);
		// Roof over the seats.
		float e = deep * 0.72f;
		m.quad(ring(k, -1.2f, high + 0.5f), ring(j, -1.2f, high + 0.5f), ring(j, e, high + 2.6f), ring(k, e, high + 2.6f), Paint(SEAM, hex(0xc4cacc)));
		m.quad(ring(k, -1.2f, high + 0.3f), ring(k, e, high + 2.2f), ring(j, e, high + 2.2f), ring(j, -1.2f, high + 0.3f), Paint(SEAM, hex(0x8a9094)), 0.6f, 0.6f);
		m.quad(ring(j, e, high + 2.2f), ring(k, e, high + 2.2f), ring(k, e, high + 2.6f), ring(j, e, high + 2.6f), glow(hex(0xf4f8ff), 200));
		if (s.lod == 0 && k % 2 == 0) {
			Keep keep(s, true);
			m.rod(ring(k, 0.2f, 4.5f), ring(k, -1.4f, high + 0.4f), 0.16f, 0.16f, 6, Paint(PLAIN, hex(0xe8ecee), GLOSS));
			m.rod(ring(k, -1.4f, high + 0.4f), ring(k, e, high + 3.2f), 0.14f, 0.1f, 5, Paint(PLAIN, hex(0xe8ecee), GLOSS));
		}
		Vector3 p = ring(k, 1.0f, 0), q = ring(j, 1.0f, 0);
		Vector3 d = q - p;
		float len = d.length();
		if (len > 0.1f) {
			Frame w{ p, d / len, L.up, (d / len).cross(L.up) };
			s.solid_box(w, 0, 0, -1.0f, len, high, 0);
		}
	}
	// The pitch, as long as the ground allows: on a deep lot the goals stand at the front and back.
	Frame P = b > a ? L.turned(1) : L;
	float pu = std::fmax(a, b) - deep - 1.0f, pn = std::fmin(a, b) - deep - 1.0f;
	int stripes = s.lod > 1 ? 1 : 12;
	for (int k = 0; k < stripes; k++) {
		m.deck(P, -pu + pu * 2 * k / stripes, -pn, -pu + pu * 2 * (k + 1) / stripes, pn, 0.08f, Paint(GRASS, k % 2 ? Color(0.27f, 0.45f, 0.3f) : Color(0.34f, 0.55f, 0.36f)));
	}
	if (s.lod < 2) {
		Keep keep(s, false);
		Frame g = P.moved(0, 0.09f);
		float u = pu * 0.92f, t = pn * 0.9f;
		for (float e : { -1.0f, 1.0f }) {
			parked_line(s, g, -u, t * e, u, t * e, 0.14f);
			parked_line(s, g, u * e, -t, u * e, t, 0.14f);
			parked_line(s, g, u * e, -t * 0.5f, u * e * 0.72f, -t * 0.5f, 0.14f);
			parked_line(s, g, u * e, t * 0.5f, u * e * 0.72f, t * 0.5f, 0.14f);
			parked_line(s, g, u * e * 0.72f, -t * 0.5f, u * e * 0.72f, t * 0.5f, 0.14f);
			Paint post(PLAIN, hex(0xf4f4f4), GLOSS);
			m.rod(g.at(u * e, 0, -3.6f), g.at(u * e, 2.4f, -3.6f), 0.07f, 0.07f, 6, post);
			m.rod(g.at(u * e, 0, 3.6f), g.at(u * e, 2.4f, 3.6f), 0.07f, 0.07f, 6, post);
			m.rod(g.at(u * e, 2.4f, -3.6f), g.at(u * e, 2.4f, 3.6f), 0.07f, 0.07f, 6, post);
		}
		parked_line(s, g, 0, -t, 0, t, 0.14f);
		for (int k = 0; k < 20; k++) {
			float g0 = 0.31416f * k, g1 = 0.31416f * (k + 1), rad = t * 0.26f;
			parked_line(s, g, std::cos(g0) * rad, std::sin(g0) * rad, std::cos(g1) * rad, std::sin(g1) * rad, 0.14f);
		}
	}
	Frame q = L.moved(0, 0, b + 1.4f);
	sign(s, q, -12.0f, high * 0.55f, 12.0f, high * 0.55f + 3.0f, 0.4f, 80 + r.i(4));
	for (int k = 0; k < 4; k++) {
		lamp_low(s, L.at((k % 2 ? 1 : -1) * (s.w * 0.5f - 2.0f), 0.03f, (k / 2 ? 1 : -1) * (s.d * 0.5f - 2.0f)), 8.0f, 3);
	}
}

// --- Works, warehouses and yards ---------------------------------------------

// A big shed: concrete foot, metal walls, a low roof hidden by its edge. Returns the height of its walls.
static void big_shed(Site &s, float u0, float n0, float u1, float n1, float h, const Paint &skin, Color stripe, bool offices) {
	const Frame &L = s.f;
	Mesher &m = s.m;
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, u0, n0, u1, n1, k);
		float len = k % 2 ? n1 - n0 : u1 - u0;
		m.panel(q, 0, -0.4f, len, 1.1f, Paint(CONCRETE, hex(0x9c9a94)), 0.02f, 0.6f, 0.9f);
		m.panel(q, 0, 1.1f, len, h, skin, 0, 0.9f, 1);
		m.panel(q, 0, h - 1.5f, len, h - 0.7f, Paint(PLAIN, stripe, GLOSS), 0.02f);
		if (s.lod < 2) {
			Keep keep(s, false);
			for (float u = 0.0f; u <= len + 0.1f; u += std::fmax(len / std::round(len / 6.0f), 3.0f)) {
				m.box(q, u - 0.09f, 0, 0, u + 0.09f, h, 0.07f, skin.shaded(0.75f), SIDES);
			}
			if (s.near()) {
				Keep keep(s, true);
				for (float u = 3.0f; u < len; u += 12.0f) {
					m.rod(q.at(u, 0, 0.14f), q.at(u, h, 0.14f), 0.07f, 0.07f, 6, Paint(PLAIN, hex(0x5a6064), GLOSS));
				}
			}
		}
	}
	Roof roof;
	roof.top = Paint(SEAM, hex(0x9aa0a2));
	roof.pitch = 0.09f;
	roof.eave = roof.verge = 0.1f;
	roof.edge = Paint(PLAIN, stripe, GLOSS);
	roof.gutters = false;
	gable_roof(s, L, u0, n0, u1, n1, h, u1 - u0 > n1 - n0, roof, skin);
	if (s.lod < 2) {
		Keep keep(s, false);
		// Strips of glass and vents on the roof.
		int n = (int)((u1 - u0) / 9.0f);
		for (int k = 0; k < n; k++) {
			float u = u0 + (u1 - u0) * (k + 0.5f) / n;
			Vector3 p = L.at(u, h + (u1 - u0 > n1 - n0 ? (n1 - n0) : (u1 - u0)) * 0.045f + 0.1f, (n0 + n1) * 0.5f);
			m.lathe(p, { Vector2(0.45f, -0.4f), Vector2(0.45f, 0.5f), Vector2(0.7f, 0.55f), Vector2(0.5f, 0.85f), Vector2(0, 0.9f) }, s.lod ? 6 : 12, Paint(PLAIN, hex(0xa8aeb0), METAL));
		}
	}
	s.solid_box(L, u0, 0, n0, u1, h, n1);
	(void)offices;
}

// Raised doors for lorries, with rubber round them, a leveller plate and lines on the ground.
static void dock(Site &s, const Frame &q, float c, int number) {
	Mesher &m = s.m;
	Paint rubber(PLAIN, hex(0x15171a)), yellow(PLAIN, hex(0xe0a818), GLOSS);
	float sill = 1.15f;
	roller_door(s, q, { c - 1.35f, sill, c + 1.35f, sill + 2.9f }, hex(0xd4d8da));
	if (s.lod > 1) {
		return;
	}
	Keep keep_865(s, false);
	m.box(q, c - 1.75f, sill, 0, c - 1.3f, sill + 3.3f, 0.45f, rubber, OPEN);
	m.box(q, c + 1.3f, sill, 0, c + 1.75f, sill + 3.3f, 0.45f, rubber, OPEN);
	m.box(q, c - 1.75f, sill + 2.85f, 0, c + 1.75f, sill + 3.5f, 0.5f, rubber, ALL);
	m.box(q, c - 1.05f, sill - 0.12f, 0, c + 1.05f, sill, 0.4f, Paint(PLAIN, hex(0x6a7074), METAL), ALL);
	for (float u : { c - 1.4f, c + 1.2f }) {
		m.box(q, u, 0.55f, 0, u + 0.2f, 1.0f, 0.28f, rubber, ALL);
	}
	if (s.near()) {
		Keep keep(s, true);
		m.box(q, c - 1.85f, sill, 0.45f, c - 1.75f, sill + 1.6f, 0.47f, yellow, FRONT | LEFT);
		m.box(q, c + 1.75f, sill, 0.45f, c + 1.85f, sill + 1.6f, 0.47f, yellow, FRONT | RIGHT);
		// A red and green lamp for the driver.
		m.box(q, c + 2.0f, 2.4f, 0, c + 2.25f, 2.95f, 0.14f, rubber, ALL);
		m.panel(q, c + 2.05f, 2.7f, c + 2.2f, 2.88f, glow(hex(0x30e060), 120), 0.145f);
		m.panel(q, c + 2.05f, 2.45f, c + 2.2f, 2.63f, Paint(PLAIN, hex(0x5a1410)), 0.145f);
		// Its number.
		Paint white(PLAIN, hex(0xf0f0ec));
		m.panel(q, c - 0.45f, sill + 3.6f, c + 0.45f, sill + 4.3f, Paint(PLAIN, hex(0x1a3a6a), GLOSS), 0.03f);
		int digits = number > 9 ? 2 : 1;
		static const uint8_t seg[10] = { 0x77, 0x24, 0x5d, 0x6d, 0x2e, 0x6b, 0x7b, 0x25, 0x7f, 0x6f };
		for (int e = 0; e < digits; e++) {
			int n = digits == 2 ? (e ? number % 10 : number / 10) : number;
			float x = c + (digits == 2 ? (e ? 0.2f : -0.2f) : 0.0f), y = sill + 3.95f, a = 0.12f, b = 0.22f, t = 0.035f;
			uint8_t g = seg[n];
			if (g & 1) m.panel(q, x - a, y + b - t, x + a, y + b + t, white, 0.04f);
			if (g & 2) m.panel(q, x - a - t, y, x - a + t, y + b, white, 0.04f);
			if (g & 4) m.panel(q, x + a - t, y, x + a + t, y + b, white, 0.04f);
			if (g & 8) m.panel(q, x - a, y - t, x + a, y + t, white, 0.04f);
			if (g & 16) m.panel(q, x - a - t, y - b, x - a + t, y, white, 0.04f);
			if (g & 32) m.panel(q, x + a - t, y - b, x + a + t, y, white, 0.04f);
			if (g & 64) m.panel(q, x - a, y - b - t, x + a, y - b + t, white, 0.04f);
		}
	}
	s.solid_box(q, c - 1.75f, 0.5f, 0, c + 1.75f, 4.6f, 0.45f);
	s.light(q.at(c, 4.9f, 0.8f), Color(1.0f, 0.95f, 0.85f), 7.0f);
	m.box(q, c - 0.3f, 5.6f, 0, c + 0.3f, 5.75f, 0.5f, rubber, ALL);
	m.quad(q.at(c - 0.25f, 5.595f, 0.1f), q.at(c + 0.25f, 5.595f, 0.1f), q.at(c + 0.25f, 5.595f, 0.45f), q.at(c - 0.25f, 5.595f, 0.45f), glow(hex(0xfff4e0), 220));
}

static Paint skin_of(Site &s, Color &stripe) {
	static const uint32_t skins[] = { 0xc8ced0, 0xb4bcc0, 0x8a949a, 0xd8d8d2, 0x5a6870 };
	static const uint32_t stripes[] = { 0x1f4f8a, 0xb03a24, 0x2a6a4a, 0xd08a1c, 0x34383c, 0x4a3a7a };
	stripe = hex(s.rng.pick(stripes));
	return Paint(CLADDING, hex(s.rng.pick(skins)));
}

// Offices built on to the corner of a shed.
static void shed_offices(Site &s, float u0, float u1, float n1, int sign_no, Color stripe) {
	Facade f = plain_facade(s, W_RIBBON);
	f.wall = Paint(STONE_PANEL, hex(0xb0b2b0));
	float d = 5.0f;
	slab(s, s.f, u0, n1 - 0.3f, u1, n1 + d, 2, 3.4f, 3.0f, f);
	if (s.lod > 1) {
		return;
	}
	Keep keep_921(s, false);
	Frame q = side_of(s.f, u0, n1, u1, n1 + d, 0);
	float c = (u1 - u0) * 0.5f;
	one_window(s, q, { c - 1.1f, 0.1f, c + 1.1f, 2.5f }, -0.03f, W_TALL, F_DARK, 6);
	s.m.box(q, c - 1.8f, 2.7f, 0, c + 1.8f, 2.9f, 1.6f, Paint(PLAIN, stripe, GLOSS), ALL);
	float len = std::fmin((u1 - u0) * 0.8f, 8.0f);
	sign(s, q, c - len * 0.5f, 7.0f, c + len * 0.5f, 7.0f + len / 8.0f, 0.1f, sign_no);
	s.door(q, c);
	s.light(q.at(c, 2.6f, 1.0f), Color(1.0f, 0.95f, 0.85f), 7.0f);
}

static void yard_fence(Site &s, float gate0, float gate1) {
	Color c = hex(0x5a666a);
	float a = s.w * 0.5f - 0.2f, b = s.d * 0.5f - 0.2f;
	fence(s, s.f, -a, b, gate0, b, 2.2f, 3, c);
	fence(s, s.f, gate1, b, a, b, 2.2f, 3, c);
	fence(s, s.f, a, b, a, -b, 2.2f, 3, c);
	fence(s, s.f, -a, -b, -a, b, 2.2f, 3, c);
	fence(s, s.f, a, -b, -a, -b, 2.2f, 3, c);
	if (s.lod < 2) {
		Keep keep(s, false);
		Paint post(PLAIN, hex(0xe0a818), GLOSS);
		for (float u : { gate0, gate1 }) {
			s.m.box(s.f, u - 0.1f, 0, b - 0.1f, u + 0.1f, 2.5f, b + 0.1f, post, OPEN);
		}
	}
}

// An old store of brick by the docks or the railway: gables in a row with a hoist in each, or teeth of a saw, and a tank.
static void brick_store(Site &s, float u0, float n0, float u1, float n1) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	Facade f = plain_facade(s, W_FACTORY);
	f.wall = Paint(r.chance(0.6f) ? BRICK_OLD : BRICK_BROWN, Color(0.56f, 0.52f, 0.48f));
	f.trim = Paint(CONCRETE, hex(0xc4bca8));
	f.frame = F_DARK;
	const float w = u1 - u0, d = n1 - n0, low = 4.9f, storey_h = 3.2f;
	const int floors = 1 + r.i(3), bays = std::max(1, (int)std::round(w / 11.0f));
	const float top = low + floors * storey_h + 0.4f, part = w / bays;
	const bool saw = r.chance(0.35f);
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, u0, n0, u1, n1, k);
		float len = k % 2 ? d : w;
		m.panel(q, 0, -0.4f, len, low, f.wall, 0, 0.65f, 1.0f);
		wall(s, q, len, low, floors, storey_h, 3.7f, f);
		m.panel(q, 0, top - 0.4f, len, top, f.wall);
		if (s.lod < 2) {
			Keep keep(s, false);
			m.box(q, 0, low - 0.35f, 0, len, low - 0.1f, 0.12f, f.trim, OPEN | BOTTOM);
			for (float u = 0.0f; u <= len + 0.1f; u += len / std::max(1.0f, std::round(len / 7.4f))) {
				m.box(q, u - 0.3f, 0, 0, u + 0.3f, top, 0.2f, f.wall.shaded(0.92f), SIDES, 0.7f, 1.0f);
			}
		}
	}
	Roof roof;
	roof.top = Paint(SLATE, Color(0.5f, 0.52f, 0.56f));
	roof.pitch = 0.8f;
	roof.eave = roof.verge = 0.05f;
	roof.gutters = false;
	Frame front = side_of(L, u0, n0, u1, n1, 0);
	for (int k = 0; k < bays; k++) {
		float a = u0 + part * k, b = a + part;
		if (saw) {
			Frame turned = L.turned(3);
			// Each tooth leans to the left, with glass on its steep side.
			float up = 2.8f;
			m.quad(L.at(a, top, n1), L.at(b, top + up, n1), L.at(b, top + up, n0), L.at(a, top, n0), Paint(CORRUGATED, hex(0x7a7670)));
			m.tri(L.at(a, top, n1), L.at(b, top, n1), L.at(b, top + up, n1), Vector2(0, 0), Vector2(part, 0), Vector2(part, up), f.wall);
			m.tri(L.at(b, top, n0), L.at(a, top, n0), L.at(b, top + up, n0), Vector2(0, 0), Vector2(part, 0), Vector2(0, up), f.wall);
			Paint glass(PLAIN);
			glass.mode = PANE;
			glass.a = (uint8_t)(W_STRIP | (F_DARK << 6));
			m.quad(L.at(b, top, n1), L.at(b, top, n0), L.at(b, top + up, n0), L.at(b, top + up, n1), Vector2(0, 0), Vector2(d, 0), Vector2(d, up), Vector2(0, up), glass, 1, 1, Vector2(1.4f, up));
			(void)turned;
			continue;
		}
		gable_roof(s, L, a, n0, b, n1, top, false, roof, f.wall);
		if (s.lod < 2) {
			// Doors one over the other, and the beam of the hoist.
			Keep keep(s, false);
			float c = part * (k + 0.5f);
			for (int j = 0; j < floors; j++) {
				float v = low + j * storey_h + 0.1f;
				m.box(front, c - 0.9f, v, 0, c + 0.9f, v + 2.3f, 0.06f, Paint(BARN, hex(0x3a5648, 1.5f)), OPEN);
				m.box(front, c - 1.05f, v - 0.16f, 0, c + 1.05f, v, 0.35f, f.trim, ALL);
			}
			m.box(front, c - 0.12f, top + part * 0.28f, 0, c + 0.12f, top + part * 0.28f + 0.26f, 1.3f, Paint(PLAIN, hex(0x24282a), METAL), ALL);
		}
	}
	bool tank = r.chance(0.6f);
	if (tank) {
		// A water tank on legs, over all the roofs.
		Vector3 p = L.at(u1 - 4.5f, top, n0 + 4.5f);
		float up = part * 0.4f + 2.5f;
		Paint iron(PLAIN, hex(0x3c3632), METAL);
		for (int k = 0; k < 4; k++) {
			Vector3 leg = p + L.r * (k & 1 ? 1.3f : -1.3f) + L.n * (k & 2 ? 1.3f : -1.3f);
			m.rod(leg, leg + Vector3(0, up, 0), 0.11f, 0.11f, 4, iron);
		}
		m.lathe(p + Vector3(0, up, 0), { Vector2(0.1f, 0), Vector2(1.9f, 0.02f), Vector2(1.9f, 3.0f), Vector2(2.05f, 3.05f), Vector2(0.05f, 4.1f) }, s.lod == 0 ? 16 : s.lod == 1 ? 9 : 6, Paint(BOARDS, hex(0x6a5240, 1.2f)));
	}
	s.solid_box(L, u0, 0, n0, u1, top, n1);
}

void build_warehouse(Site &s) {
	Rng &r = s.rng;
	Color stripe;
	Paint skin = skin_of(s, stripe);
	yard(s, Paint(YARD, hex(0x8e8e8a)).shaded(0.72f));
	float hu = s.w * 0.5f - std::fmin(3.0f, s.w * 0.06f);
	float n1 = s.d * 0.5f - std::fmin(15.0f, s.d * 0.38f), n0 = -s.d * 0.5f + 1.0f;
	float h = r.f(7.0f, 10.0f);
	bool brick = r.chance(0.5f);
	if (brick) {
		brick_store(s, -hu, n0, hu, n1);
	} else {
		big_shed(s, -hu, n0, hu, n1, h, skin, stripe, true);
	}
	float office = std::fmin(hu * 0.6f, 11.0f);
	shed_offices(s, -hu + 0.5f, -hu + 0.5f + office, n1, 88 + (s.seed & 3), stripe);
	Frame q = side_of(s.f, -hu, n0, hu, n1, 0);
	int n = 0;
	for (float u = office + 4.0f; u < hu * 2 - 2.4f && n < 8; u += 5.0f) {
		if (n % 3 == 2) {
			roller_door(s, q, { u - 2.0f, 0.05f, u + 2.0f, 4.4f }, stripe);
		} else {
			dock(s, q, u, n + 1);
		}
		n++;
	}
	yard_fence(s, office * 0.2f, office * 0.2f + 9.0f > s.w * 0.5f ? s.w * 0.5f - 0.5f : office * 0.2f + 9.0f);
	spaces(s, -s.w * 0.5f + 1.5f, s.d * 0.5f - 5.6f, std::max(1, (int)((s.w * 0.5f + office * 0.2f - 3.0f) / 2.6f)), 2.6f, 4.8f);
}

void build_factory(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	if (r.chance(0.35f) && s.w > 16.0f) {
		build_warehouse(s);
		return;
	}
	yard(s, Paint(YARD, hex(0x8a8882)).shaded(0.72f));
	// Old works: brick walls, tall windows and a roof like the teeth of a saw.
	Facade f = plain_facade(s, W_FACTORY);
	f.wall = s.style == 3 ? Paint(RENDER_ROUGH, hex(0xd8c4a0)) : Paint(r.chance(0.5f) ? BRICK_OLD : BRICK_BROWN, Color(0.55f, 0.53f, 0.5f));
	float hu = s.w * 0.5f - 2.0f, n1 = s.d * 0.5f - std::fmin(9.0f, s.d * 0.3f), n0 = -s.d * 0.5f + 1.5f, h = 6.2f;
	float w = hu * 2, d = n1 - n0;
	Paint coping(CONCRETE, hex(0xb8b2a4));
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, -hu, n0, hu, n1, k);
		float len = k % 2 ? d : w;
		int n = std::max(1, (int)(len / 4.2f));
		float bay = len / n;
		m.panel(q, 0, -0.4f, len, 1.3f, f.wall, 0, 0.6f, 0.9f);
		m.panel(q, 0, 4.9f, len, h, f.wall);
		for (int i = 0; i < n; i++) {
			float a = bay * i, b = a + bay;
			Opening o{ a + 0.7f, 1.3f, b - 0.7f, 4.9f };
			m.panel(q, a, 1.3f, o.u0, 4.9f, f.wall);
			m.panel(q, o.u1, 1.3f, b, 4.9f, f.wall);
			if (k == 0 && i % 4 == 1) {
				m.panel(q, o.u0, 1.3f, o.u1, 4.9f, f.wall, -0.02f);
				roller_door(s, q, { o.u0 + 0.05f, 0.02f, o.u1 - 0.05f, 4.4f }, hex(0x2f5a4a));
			} else if (s.lod < 2) {
				Keep keep(s, false);
				float in = s.near() ? 0.18f : -0.01f;
				if (s.near()) {
					Keep keep(s, true);
					reveal(s, q, o, in, f.wall);
					m.box(q, o.u0 - 0.1f, 1.2f, 0, o.u1 + 0.1f, 1.3f, 0.1f, coping, ALL);
				}
				one_window(s, q, o, in, W_FACTORY, F_DARK, (uint8_t)(i + k * 9));
			} else {
				m.panel(q, o.u0, 1.3f, o.u1, 4.9f, Paint(PLAIN, hex(0x3a464c), DARK_GLASS));
			}
			if (s.lod < 2) {
				Keep keep(s, false);
				m.box(q, a - 0.25f, 0, 0, a + 0.25f, h, 0.16f, f.wall.shaded(0.94f), SIDES, 0.7f, 1);
			}
		}
	}
	m.moulding(L, plan_of(-hu, n0, hu, n1), true, h, { Vector2(0.1f, -0.15f), Vector2(0.16f, 0.12f), Vector2(-0.3f, 0.16f) }, coping);
	int teeth = std::max(2, (int)(w / 7.0f));
	for (int k = 0; k < teeth; k++) {
		float a = -hu + w * k / teeth, b = -hu + w * (k + 1) / teeth, up = 2.6f;
		m.quad(L.at(a, h, n1), L.at(b, h + up, n1), L.at(b, h + up, n0), L.at(a, h, n0), Paint(CORRUGATED, hex(0x7a7670)));
		m.tri(L.at(a, h, n1), L.at(b, h, n1), L.at(b, h + up, n1), Vector2(0, 0), Vector2(6, 0), Vector2(6, 2.6f), f.wall);
		m.tri(L.at(b, h, n0), L.at(a, h, n0), L.at(b, h + up, n0), Vector2(0, 0), Vector2(6, 0), Vector2(0, 2.6f), f.wall);
		Paint glass(PLAIN);
		glass.mode = PANE;
		glass.a = (uint8_t)(W_STRIP | (F_DARK << 6));
		m.quad(L.at(b, h, n1), L.at(b, h, n0), L.at(b, h + up, n0), L.at(b, h + up, n1), Vector2(0, 0), Vector2(d, 0), Vector2(d, up), Vector2(0, up), glass, 1, 1, Vector2(1.4f, up));
	}
	s.solid_box(L, -hu, 0, n0, hu, h + 1.0f, n1);
	if (r.chance(0.7f)) {
		// A tall brick stack.
		float t = r.f(20.0f, 32.0f);
		Vector3 p = L.at(hu - 3.0f, 0, n0 + 3.0f);
		m.lathe(p, { Vector2(1.5f, 0), Vector2(1.45f, 2.0f), Vector2(1.0f, t - 1.2f), Vector2(1.25f, t - 0.8f), Vector2(1.25f, t), Vector2(0.8f, t), Vector2(0.8f, t - 1.0f) }, s.lod ? 8 : 20, f.wall);
	}
	Frame q = side_of(L, -hu, n0, hu, n1, 0);
	float len = std::fmin(w * 0.6f, 14.0f);
	if (s.lod < 2) {
		Keep keep(s, false);
		sign(s, q, hu - len * 0.5f, 5.0f, hu + len * 0.5f, 5.0f + std::fmin(len / 10.0f, 1.0f), 0.18f, 84 + r.i(4));
		// Tanks and pipes at the side.
		for (int k = 0; k < 3; k++) {
			Vector3 p = L.at(-hu + 2.5f + 3.2f * k, 0, n1 + 3.0f);
			if (k < 2 && s.d > 24.0f) {
				float t = 3.2f + k;
				m.lathe(p, { Vector2(1.2f, 0), Vector2(1.2f, t), Vector2(0.7f, t + 0.4f), Vector2(0, t + 0.5f) }, s.lod ? 8 : 18, Paint(SEAM, hex(0xc4c8c4)));
				s.solid_box(Frame{ p, L.r, L.up, L.n }, -1.2f, 0, -1.2f, 1.2f, t, 1.2f);
			}
		}
	}
	yard_fence(s, 0.0f, std::fmin(9.0f, s.w * 0.5f - 0.5f));
	s.light(q.at(hu, 5.6f, 1.0f), Color(1.0f, 0.88f, 0.7f), 14.0f);
}

void build_depot(Site &s) {
	Rng &r = s.rng;
	Color stripe;
	Paint skin = skin_of(s, stripe);
	yard(s, Paint(YARD, hex(0x86878a)).shaded(0.72f));
	float hu = s.w * 0.5f - 4.0f;
	std::vector<float> at;
	float face = -s.d * 0.5f + std::fmax(s.d * 0.38f, 18.0f);
	if (!s.extra.empty()) {
		face = -1e9f;
		for (size_t k = 0; k + 5 < s.extra.size(); k += 6) {
			at.push_back(s.extra[k]);
			face = std::fmax(face, s.extra[k + 2]);
		}
	} else {
		int n = std::max(3, (int)((hu * 2 - 14.0f) / 4.6f));
		for (int k = 0; k < n; k++) {
			at.push_back(hu - 3.0f - 4.6f * (n - 1 - k));
		}
	}
	float n0 = -s.d * 0.5f + 1.5f, h = 10.5f;
	big_shed(s, -hu, n0, hu, face, h, skin, stripe, true);
	Frame q = side_of(s.f, -hu, n0, hu, face, 0);
	float first = 1e9f;
	int number = 1;
	std::sort(at.begin(), at.end());
	for (float u : at) {
		dock(s, q, u + hu, number++);
		first = std::fmin(first, u);
	}
	int sign_no = 88 + (s.seed & 3);
	if (first + hu > 9.0f) {
		shed_offices(s, -hu + 0.4f, std::fmin(first - 2.6f, -hu + 13.0f), face, sign_no, stripe);
	}
	float len = 14.0f;
	if (s.lod < 2) {
		Keep keep(s, false);
		sign(s, q, hu * 1.15f - len * 0.5f, h - 3.2f, hu * 1.15f + len * 0.5f, h - 3.2f + len / 9.0f, 0.12f, sign_no);
		Frame g = s.f.moved(0, 0.036f);
		// Lanes to back into, hatching between, and a one-way arrow.
		for (float u : at) {
			for (float e : { -1.75f, 1.75f }) {
				parked_line(s, g, u + e, face + 0.6f, u + e, face + 17.0f, 0.12f, YELLOW_LINE);
			}
			parked_line(s, g, u - 1.75f, face + 17.0f, u + 1.75f, face + 17.0f, 0.12f, YELLOW_LINE);
			if (s.near()) {
				Keep keep(s, true);
				Paint rail(PLAIN, hex(0xe0a818), GLOSS);
				for (float e : { -1.55f, 1.55f }) {
					s.m.box(s.f, u + e - 0.08f, 0.03f, face + 0.4f, u + e + 0.08f, 0.22f, face + 4.0f, rail, OPEN);
				}
			}
		}
		// Places for trailers along the street side.
		float street = s.d * 0.5f;
		if (street - face > 38.0f) {
			for (float u = -s.w * 0.5f + 16.0f; u < s.w * 0.5f - 4.0f; u += 3.6f) {
				parked_line(s, g, u, street - 15.0f, u, street - 2.0f, 0.12f);
			}
		}
	}
	// Gate, hut and barrier.
	float gate = -s.w * 0.5f + 2.5f;
	yard_fence(s, gate, gate + 10.0f);
	if (s.lod < 2) {
		Keep keep(s, false);
		Frame hut = s.f.moved(gate + 11.6f, 0, s.d * 0.5f - 4.0f);
		Paint p(PLAIN, hex(0xe4e6e4), GLOSS);
		s.m.box(hut, -1.2f, 0, -1.4f, 1.2f, 1.0f, 1.4f, p, SIDES);
		s.m.box(hut, -1.15f, 1.0f, -1.35f, 1.15f, 2.1f, 1.35f, Paint(PLAIN, hex(0x1c242a), DARK_GLASS), SIDES);
		s.m.box(hut, -1.4f, 2.1f, -1.6f, 1.4f, 2.4f, 1.6f, Paint(PLAIN, stripe, GLOSS), ALL);
		s.solid_box(hut, -1.2f, 0, -1.4f, 1.2f, 2.4f, 1.4f);
		s.light(hut.at(0, 2.6f, 0), Color(1.0f, 0.95f, 0.85f), 7.0f);
		// The arm stands open.
		Vector3 b = hut.at(-1.6f, 0, 0);
		s.m.box(Frame{ b, s.f.r, s.f.up, s.f.n }, -0.15f, 0, -0.15f, 0.15f, 1.1f, 0.15f, Paint(PLAIN, hex(0xe0a818), GLOSS), OPEN);
		for (int k = 0; k < 6; k++) {
			s.m.rod(b + Vector3(0, 1.0f + 0.7f * k, 0), b + Vector3(0, 1.7f + 0.7f * k, 0), 0.05f, 0.05f, 6, Paint(PLAIN, k % 2 ? hex(0xf0f0ec) : hex(0xc02a20), GLOSS));
		}
		for (int k = 0; k < 4; k++) {
			lamp_low(s, s.f.at(-s.w * 0.5f + 1.0f + (s.w - 2.0f) * k / 3.0f, 0.03f, s.d * 0.5f - 1.0f), 10.0f, 3);
		}
	}
}

void build_bus_depot(Site &s) {
	Rng &r = s.rng;
	yard(s, Paint(ASPHALT, Color(0.6f, 0.6f, 0.6f)));
	Color stripe;
	Paint skin = skin_of(s, stripe);
	float hu = s.w * 0.5f - 3.0f, n0 = -s.d * 0.5f + 1.5f, n1 = n0 + std::fmin(s.d * 0.42f, 26.0f), h = 7.5f;
	big_shed(s, -hu, n0, hu, n1, h, skin, stripe, false);
	Frame q = side_of(s.f, -hu, n0, hu, n1, 0);
	float office = std::fmin(hu * 0.5f, 12.0f);
	shed_offices(s, -hu + 0.4f, -hu + office, n1, 100 + (s.seed & 3), stripe);
	// Big doors, most of them open to a dark hall.
	int n = (int)((hu * 2 - office - 3.0f) / 5.6f);
	for (int k = 0; k < n; k++) {
		float c = office + 3.6f + 5.6f * k;
		bool open = r.chance(0.5f);
		if (open) {
			s.m.panel(q, c - 2.1f, 0.03f, c + 2.1f, 4.8f, Paint(PLAIN, Color(0.006f, 0.007f, 0.008f)), 0.03f);
			s.m.panel(q, c - 2.1f, 4.1f, c + 2.1f, 4.8f, Paint(SHUTTER, stripe, GLOSS), 0.05f);
			s.m.quad(q.at(c - 1.4f, 4.05f, 0.06f), q.at(c + 1.4f, 4.05f, 0.06f), q.at(c + 1.4f, 4.12f, 0.06f), q.at(c - 1.4f, 4.12f, 0.06f), glow(hex(0xf4f8ff), 200));
		} else {
			roller_door(s, q, { c - 2.1f, 0.03f, c + 2.1f, 4.8f }, stripe);
		}
	}
	if (s.lod < 2) {
		Keep keep(s, false);
		sign(s, q, hu * 1.1f - 6.0f, h - 1.6f, hu * 1.1f + 6.0f, h - 0.4f, 0.12f, 100 + (s.seed & 3));
		// Slanting places for buses, with a wash and a shelter.
		Frame g = s.f.moved(0, 0.036f);
		float street = s.d * 0.5f;
		for (float u = -s.w * 0.5f + 16.0f; u < s.w * 0.5f - 6.0f; u += 4.2f) {
			parked_line(s, g, u, street - 14.5f, u + 3.0f, street - 2.0f, 0.12f);
		}
		for (int k = 0; k < 3; k++) {
			// The first one stands beside the way in, not in it.
			const float from = -s.w * 0.5f + 14.4f, to = s.w * 0.4f;
			lamp_low(s, s.f.at(from + (to - from) * 0.5f * k, 0.03f, street - 1.0f), 9.0f, 3);
		}
	}
	yard_fence(s, -s.w * 0.5f + 2.5f, -s.w * 0.5f + 13.0f);
}

// --- Parking -----------------------------------------------------------------

void build_car_park(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	if (s.w < 22.0f || s.d < 20.0f) {
		build_parking(s);
		return;
	}
	yard(s, Paint(ASPHALT, Color(0.62f, 0.62f, 0.62f)));
	// Several floors, open at the sides.
	float hu = s.w * 0.5f - 1.5f, n1 = s.d * 0.5f - 3.0f, n0 = -s.d * 0.5f + 1.5f;
	int floors = 4 + r.i(3);
	float h = 3.0f;
	Paint slab_paint(CONCRETE, hex(0xb4b2ac)), dark(PLAIN, Color(0.012f, 0.013f, 0.014f));
	bool fins = r.chance(0.6f);
	Color accent = cloth_colour(r);
	for (int j = 0; j <= floors; j++) {
		float v = j * h;
		if (j > 0) {
			m.box(L, -hu, v - 0.35f, n0, hu, v, n1, slab_paint, ALL);
		}
		if (j == floors || s.lod > 1) {
			continue;
		}
		if (s.near()) {
			Keep keep(s, true);
			for (float n = n0 + 6.0f; n < n1 - 3.0f; n += 8.0f) {
				m.box(L, -hu + 1.0f, v + h - 0.42f, n, hu - 1.0f, v + h - 0.38f, n + 0.2f, glow(hex(0xf4f4e8), 110), BOTTOM);
			}
		}
	}
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, -hu, n0, hu, n1, k);
		float len = k % 2 ? n1 - n0 : hu * 2;
		for (int j = 0; j < floors; j++) {
			float v = j * h;
			if (s.lod > 1) {
				m.panel(q, 0, v, len, v + h - 0.35f, dark);
				continue;
			}
			if (j > 0 || k != 0) {
				m.box(q, 0, v, -0.15f, len, v + 1.05f, 0, slab_paint, FRONT | BACK | TOP);
			}
			// A little way in it is too dark to see further.
			// From both sides: past a corner one looks at the back of the one round it.
			const float in = -std::fmin(9.0f, len * 0.3f);
			m.both(q.at(0.5f, v, in), q.at(len - 0.5f, v, in), q.at(len - 0.5f, v + h - 0.35f, in), q.at(0.5f, v + h - 0.35f, in), dark);
		}
		if (s.lod < 2) {
			Keep keep(s, false);
			int n = std::max(2, (int)(len / 7.5f));
			for (int i = 0; i <= n; i++) {
				float u = std::fmin(std::fmax(len * i / n, 0.25f), len - 0.25f);
				m.box(q, u - 0.25f, 0, -0.6f, u + 0.25f, floors * h, 0.05f, slab_paint, SIDES);
			}
			if (fins) {
				Paint fin(PLAIN, accent, GLOSS);
				float step = s.near() ? 0.45f : 1.8f;
				for (float u = 0.4f; u < len; u += step) {
					float a = h + 0.2f + 0.6f * std::sin(u * 0.35f + s.seed), b = floors * h - 0.4f + 0.5f * std::sin(u * 0.21f);
					m.box(q, u, a, 0.12f, u + (s.near() ? 0.06f : 0.3f), b, 0.32f, fin, SIDES);
				}
			}
			s.solid_box(q, k == 0 ? 11.0f : 0.0f, 0, -0.2f, len, floors * h, 0.0f);
		}
	}
	float top = floors * h;
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, -hu, n0, hu, n1, k);
		m.box(q, 0, top, -0.2f, k % 2 ? n1 - n0 : hu * 2, top + 1.1f, 0, slab_paint, FRONT | BACK | TOP);
	}
	// Stairs and lifts in a tower of glass at the corner.
	Facade f = plain_facade(s, W_CURTAIN);
	f.wall = Paint(PLAIN, hex(0x9aa0a4), METAL);
	float t = std::fmin(5.0f, hu * 0.4f);
	for (int k = 0; k < 4; k++) {
		wall(s, side_of(L, hu - t, n1 - t, hu + 0.6f, n1 + 0.8f, k), k % 2 ? t + 0.8f : t + 0.6f, 0, floors + 1, h, 1.8f, f);
	}
	m.deck(L, hu - t, n1 - t, hu + 0.6f, n1 + 0.8f, top + h, Paint(FELT));
	s.solid_box(L, hu - t, 0, n1 - t, hu + 0.6f, top + h, n1 + 0.8f);
	Frame q = side_of(L, -hu, n0, hu, n1, 0);
	if (s.lod < 2) {
		Keep keep(s, false);
		Frame p = q.moved(hu * 2 - t * 0.5f, top + 0.4f, 0.8f);
		m.box(p, -1.0f, 0, 0, 1.0f, 2.0f, 0.12f, Paint(PLAIN, hex(0x1a4f9c), GLOSS), ALL);
		Paint white = glow(hex(0xf6f8ff), 80);
		m.panel(p, -0.5f, 0.3f, -0.2f, 1.7f, white, 0.125f);
		m.panel(p, -0.2f, 1.45f, 0.45f, 1.7f, white, 0.125f);
		m.panel(p, -0.2f, 0.85f, 0.45f, 1.1f, white, 0.125f);
		m.panel(p, 0.25f, 1.1f, 0.5f, 1.45f, white, 0.125f);
		// Ways in and out with a height bar.
		Paint bar(PLAIN, hex(0xe0a818), GLOSS);
		m.box(q, 1.0f, 2.25f, 0.2f, 10.4f, 2.45f, 0.35f, bar, ALL);
		sign(s, q, 2.7f, 2.6f, 8.7f, 3.3f, 0.06f, 112 + (s.seed & 3));
		m.box(q, 5.4f, 0, -0.5f, 6.0f, 2.6f, 0.2f, slab_paint, OPEN);
		s.solid_box(q, 5.4f, 0, -0.5f, 6.0f, 2.6f, 0.2f);
	}
	s.light(q.at(5.7f, 2.4f, 0.8f), Color(1.0f, 0.95f, 0.85f), 9.0f);
}

void build_parking(Site &s) {
	Rng &r = s.rng;
	yard(s, Paint(ASPHALT, Color(0.62f, 0.62f, 0.62f)));
	front_hedge(s, -s.w * 0.5f, -s.w * 0.5f + 14.5f);
	Frame g = s.f.moved(0, 0.036f);
	if (!s.extra.empty()) {
		for (size_t k = 0; k + 5 < s.extra.size(); k += 6) {
			// Each place is a frame of its own, open at the way out.
			float x = s.extra[k], y = s.extra[k + 2], a = s.extra[k + 3], w = s.extra[k + 4] * 0.5f, d = s.extra[k + 5] * 0.5f;
			Frame q = g.moved(x, 0, y).spun(a);
			parked_line(s, q, -w, -d, -w, d);
			parked_line(s, q, w, -d, w, d);
			parked_line(s, q, -w, -d, w, -d);
		}
	} else {
		for (float n = -s.d * 0.5f + 1.0f; n + 5.0f < s.d * 0.5f - 1.0f; n += 11.5f) {
			int c = (int)((s.w - 8.0f) / 2.6f);
			spaces(s, -s.w * 0.5f + 1.5f, n, c, 2.6f, 4.9f);
		}
	}
	float b = s.d * 0.5f;
	hedge(s, s.f, -s.w * 0.5f + 0.2f, -b + 0.1f, s.w * 0.5f - 0.2f, -b + 0.8f, 1.1f);
	for (int k = 0; k < 4; k++) {
		s.tree(s.f.at(-s.w * 0.5f + 1.2f + (s.w - 2.4f) * k / 3.0f, 0, -b + 0.6f), r.f(0.28f, 0.4f), 1);
	}
	lamp_low(s, s.f.at(-s.w * 0.5f + 0.5f, 0.03f, 0), 6.0f, 0);
	lamp_low(s, s.f.at(s.w * 0.5f - 0.5f, 0.03f, 0), 6.0f, 0);
	if (s.lod < 2) {
		Keep keep(s, false);
		// Sign and ticket machine.
		Vector3 p = s.f.at(-s.w * 0.5f + 1.0f, 0.03f, b - 1.0f);
		Frame q{ p, s.f.r, s.f.up, s.f.n };
		s.m.rod(p, p + Vector3(0, 2.8f, 0), 0.04f, 0.04f, 7, Paint(PLAIN, hex(0x8a9094), METAL));
		s.m.box(q, -0.35f, 2.1f, 0.05f, 0.35f, 2.8f, 0.09f, Paint(PLAIN, hex(0x1a4f9c), GLOSS), ALL);
		Paint white(PLAIN, hex(0xf4f6f8), GLOSS);
		s.m.panel(q, -0.16f, 2.2f, -0.07f, 2.7f, white, 0.095f);
		s.m.panel(q, -0.07f, 2.61f, 0.16f, 2.7f, white, 0.095f);
		s.m.panel(q, -0.07f, 2.4f, 0.16f, 2.49f, white, 0.095f);
		s.m.panel(q, 0.09f, 2.49f, 0.18f, 2.61f, white, 0.095f);
		s.m.box(q, 0.7f, 0, -0.2f, 1.2f, 1.6f, 0.2f, Paint(PLAIN, hex(0x34506a), GLOSS), OPEN);
		s.m.panel(q, 0.8f, 1.15f, 1.1f, 1.4f, glow(hex(0x9ad0ff), 90), 0.205f);
		s.solid_box(q, 0.7f, 0, -0.2f, 1.2f, 1.6f, 0.2f);
	}
}

// --- Petrol station ----------------------------------------------------------

static void pump(Site &s, const Frame &w, Color c) {
	Mesher &m = s.m;
	Paint body(PLAIN, c, GLOSS), white(PLAIN, hex(0xe8eaea), GLOSS), black(PLAIN, hex(0x101214), GLOSS);
	m.box(w, -0.5f, 0.14f, -0.28f, 0.5f, 1.35f, 0.28f, white, SIDES, 0.8f, 1);
	m.box(w, -0.52f, 1.35f, -0.3f, 0.52f, 2.05f, 0.3f, body, OPEN);
	for (int k = 0; k < 2; k++) {
		Frame q = w.turned(k * 2);
		m.panel(q, -0.36f, 1.45f, 0.36f, 1.85f, black, 0.305f);
		m.panel(q, -0.3f, 1.65f, 0.3f, 1.8f, glow(hex(0xb8ffb0), 60), 0.31f);
		m.panel(q, -0.3f, 1.5f, 0.05f, 1.6f, glow(hex(0xffd890), 60), 0.31f);
		if (s.near()) {
			Keep keep(s, true);
			for (int j = 0; j < 3; j++) {
				static const uint32_t hoses[] = { 0x1a1a1a, 0x2a7a3a, 0xc89018 };
				float u = -0.32f + 0.32f * j;
				Paint h(PLAIN, hex(hoses[j]));
				m.box(q, u - 0.06f, 0.95f, 0.28f, u + 0.06f, 1.25f, 0.4f, h, ALL);
				m.rod(q.at(u, 0.95f, 0.36f), q.at(u + 0.08f, 0.45f, 0.44f), 0.018f, 0.018f, 5, black);
				m.rod(q.at(u + 0.08f, 0.45f, 0.44f), q.at(u + 0.13f, 1.3f, 0.3f), 0.018f, 0.018f, 5, black);
			}
		}
	}
	s.solid_box(w, -0.5f, 0, -0.28f, 0.5f, 2.05f, 0.28f);
}

static void charger(Site &s, const Frame &w) {
	Mesher &m = s.m;
	Paint white(PLAIN, hex(0xeef0f0), GLOSS), green(PLAIN, hex(0x1f8a5a), GLOSS), black(PLAIN, hex(0x101214), GLOSS);
	m.box(w, -0.4f, 0, -0.2f, 0.4f, 2.1f, 0.2f, white, OPEN, 0.8f, 1);
	m.panel(w, -0.4f, 1.75f, 0.4f, 2.1f, green, 0.205f);
	m.panel(w, -0.22f, 1.25f, 0.22f, 1.6f, glow(hex(0x8ad8ff), 80), 0.205f);
	m.box(w, -0.42f, 0.0f, 0.2f, 0.42f, 0.03f, 0.23f, glow(hex(0x40f0a0), 90), FRONT);
	if (s.near()) {
		Keep keep(s, true);
		m.box(w, 0.2f, 0.75f, 0.2f, 0.34f, 1.05f, 0.33f, black, ALL);
		m.rod(w.at(0.27f, 0.75f, 0.28f), w.at(0.1f, 0.22f, 0.4f), 0.025f, 0.025f, 5, black);
		m.rod(w.at(0.1f, 0.22f, 0.4f), w.at(-0.3f, 1.0f, 0.22f), 0.025f, 0.025f, 5, black);
	}
	s.solid_box(w, -0.4f, 0, -0.2f, 0.4f, 2.1f, 0.2f);
}

void build_fuel(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	static const uint32_t brands[] = { 0xc8321e, 0x1f6a3c, 0x1f4a9a, 0xe08a18 };
	int brand = s.seed & 3;
	Color c = hex(brands[brand]);
	yard(s, Paint(YARD, hex(0x8c8c88)).shaded(0.72f));
	front_hedge(s, -std::fmax(9.5f, s.w * 0.31f), std::fmax(9.5f, s.w * 0.31f));
	float street = s.d * 0.5f;
	// The shop at the back.
	float sw = std::fmin(s.w * 0.55f, 17.0f), sd = std::fmin(9.0f, s.d * 0.32f), n0 = -street + 0.8f, n1 = n0 + sd;
	Paint wall_paint(CLADDING, hex(0xd8dcdc));
	Shopfront p;
	p.inside = 12;
	p.look = 2;
	p.sign = 92 + brand;
	p.paint = c;
	p.height = 3.7f;
	Frame q = side_of(L, -sw * 0.5f, n0, sw * 0.5f, n1, 0);
	shopfront(s, q, 0, sw, p, wall_paint);
	for (int k = 1; k < 4; k++) {
		m.panel(side_of(L, -sw * 0.5f, n0, sw * 0.5f, n1, k), 0, 0, k % 2 ? sd : sw, 3.7f, wall_paint, 0, 0.7f, 1);
	}
	flat_roof(s, L, -sw * 0.5f, n0, sw * 0.5f, n1, 3.7f, 0.5f, Paint(PLAIN, c, GLOSS), Paint(PLAIN, hex(0xe8eaea), GLOSS));
	roof_plant(s, L, -sw * 0.5f + 0.4f, n0 + 0.4f, sw * 0.5f - 0.4f, n1 - 0.4f, 3.72f, 0);
	s.solid_box(L, -sw * 0.5f, 0, n0, sw * 0.5f, 3.7f, n1);
	m.box(L, -sw * 0.5f - 0.5f, 0, n1, sw * 0.5f + 0.5f, 0.13f, n1 + 1.6f, Paint(PAVING), OPEN);
	s.light(q.at(sw * 0.5f, 3.0f, 1.6f), Color(1.0f, 0.96f, 0.9f), 10.0f);
	// The roof over the pumps.
	float cn = std::fmin(n1 + 9.5f, (n1 + street) * 0.5f + 1.0f), cw = std::fmin(s.w - 9.0f, 24.0f) * 0.5f, cd = std::fmin((street - n1) * 0.34f, 5.0f), h = 5.1f;
	Paint white(PLAIN, hex(0xeceeee), GLOSS);
	m.box(L, -cw, h, cn - cd, cw, h + 0.95f, cn + cd, white, SIDES | TOP | BOTTOM);
	std::vector<Vector2> plan = plan_of(-cw, cn - cd, cw, cn + cd);
	m.moulding(L, plan, true, h + 0.2f, { Vector2(0.02f, 0), Vector2(0.02f, 0.55f) }, Paint(PLAIN, c, GLOSS));
	m.moulding(L, plan, true, h + 0.08f, { Vector2(0.03f, 0), Vector2(0.03f, 0.09f) }, glow(hex(brands[brand]), 150));
	int isles = std::max(2, (int)(cw * 2 / 7.5f));
	for (int k = 0; k < isles; k++) {
		float u = -cw + cw * 2 * (k + 0.5f) / isles;
		Frame i = L.moved(u, 0, cn);
		m.box(i, -0.6f, 0, -cd * 0.72f, 0.6f, 0.16f, cd * 0.72f, Paint(CONCRETE, hex(0xb4b2ac)), OPEN);
		s.solid_box(i, -0.6f, 0, -cd * 0.72f, 0.6f, 0.16f, cd * 0.72f);
		m.box(i, -0.17f, 0.16f, -0.17f, 0.17f, h, 0.17f, white, SIDES);
		s.solid_box(i, -0.17f, 0, -0.17f, 0.17f, h, 0.17f);
		if (s.lod < 2) {
			Keep keep(s, false);
			for (float e : { -0.42f, 0.42f }) {
				pump(s, i.moved(0, 0.0f, cd * e).turned(1), c);
			}
			for (float e : { -0.55f, 0.55f }) {
				for (float g : { -1.6f, 1.6f }) {
					m.quad(i.at(g - 0.45f, h - 0.01f, cd * e - 0.3f), i.at(g + 0.45f, h - 0.01f, cd * e - 0.3f), i.at(g + 0.45f, h - 0.01f, cd * e + 0.3f), i.at(g - 0.45f, h - 0.01f, cd * e + 0.3f), glow(hex(0xf8faff), 235));
				}
			}
			s.light(i.at(0, h - 0.4f, 0), Color(0.96f, 0.98f, 1.0f), 13.0f);
			if (s.near()) {
				Keep keep(s, true);
				s.prop(P_BIN, i.at(0, 0.16f, cd * 0.08f + 0.3f), 0);
			}
		}
	}
	sign(s, L.moved(0, 0, cn + cd), -3.6f, h + 0.1f, 3.6f, h + 0.9f, 0.05f, 92 + brand);
	// Chargers at the side.
	float side = s.w * 0.5f - 2.0f;
	for (int k = 0; k < 3; k++) {
		float n = n1 - 1.0f + 3.0f * k;
		if (n > street - 5.0f || side - cw < 2.0f) {
			break;
		}
		charger(s, L.moved(side + 1.0f, 0.03f, n).turned(3));
		if (s.lod < 2) {
			Keep keep(s, false);
			Frame g = L.moved(0, 0.036f);
			parked_line(s, g, side - 4.6f, n - 1.4f, side + 0.4f, n - 1.4f, 0.1f, Color(0.05f, 0.3f, 0.14f));
			parked_line(s, g, side - 4.6f, n + 1.4f, side + 0.4f, n + 1.4f, 0.1f, Color(0.05f, 0.3f, 0.14f));
		}
	}
	// The sign by the road with the prices.
	Frame t = L.moved(-s.w * 0.5f + 1.6f, 0, street - 1.2f);
	m.box(t, -1.1f, 0, -0.22f, 1.1f, 6.0f, 0.22f, white, OPEN);
	m.box(t, -1.12f, 4.6f, -0.24f, 1.12f, 6.0f, 0.24f, Paint(PLAIN, c, GLOSS), OPEN);
	s.solid_box(t, -1.1f, 0, -0.22f, 1.1f, 6.0f, 0.22f);
	if (s.lod < 2) {
		Keep keep(s, false);
		for (int k = 0; k < 2; k++) {
			Frame e = k ? t.turned(2) : t;
			sign(s, e, -1.05f, 5.1f, 1.05f, 5.4f, 0.25f, 92 + brand);
			for (int j = 0; j < 4; j++) {
				float v = 3.75f - 0.75f * j;
				m.panel(e, -1.0f, v, 1.0f, v + 0.62f, Paint(PLAIN, hex(0x14181a), GLOSS), 0.225f);
				sign(s, e, -0.98f, v + 0.19f, 0.98f, v + 0.435f, 0.23f, 124 + j);
			}
		}
		// Air and water, and a planted edge.
		m.box(L, s.w * 0.5f - 1.6f, 0, street - 5.0f, s.w * 0.5f - 1.0f, 1.4f, street - 4.6f, Paint(PLAIN, hex(0x2a5a9a), GLOSS), OPEN);
		hedge(s, L, -sw * 0.5f - 7.0f < -s.w * 0.5f + 0.3f ? -s.w * 0.5f + 0.3f : -sw * 0.5f - 7.0f, n0, -sw * 0.5f - 1.2f, n0 + 0.8f, 1.2f);
	}
	(void)r;
}

// --- Stops -------------------------------------------------------------------

void build_bus_stop(Site &s) {
	// The lot lies on the pavement; its front is the kerb.
	float back = -s.d * 0.5f;
	Frame w = s.f.moved(-1.0f, 0.0f, std::fmin(back + 1.0f, s.d * 0.5f - 1.4f));
	bus_shelter(s, w, 4.0f);
	bus_flag(s, s.f.at(3.4f, 0, s.d * 0.5f - 0.45f), yaw_of(s.f.r));
	if (s.near()) {
		Keep keep(s, true);
		s.prop(P_BIN, s.f.at(2.2f, 0, back + 0.6f), 0);
	}
}

// The sign over a taxi rank, on its post. The boards look along the frame's n, and back.
void taxi_sign(Site &s, const Frame &q) {
	s.m.rod(q.at(0, 0, 0), q.at(0, 2.9f, 0), 0.045f, 0.045f, 8, Paint(PLAIN, hex(0x24282c), GLOSS), true);
	s.m.box(q, -0.75f, 2.45f, -0.08f, 0.75f, 2.85f, 0.08f, Paint(PLAIN, hex(0x1a1a1a), GLOSS), ALL);
	sign(s, q, -0.72f, 2.56f, 0.72f, 2.74f, 0.085f, 116);
	sign(s, q.turned(2), -0.72f, 2.56f, 0.72f, 2.74f, 0.085f, 116);
	s.solid_box(q, -0.05f, 0, -0.05f, 0.05f, 2.9f, 0.05f);
}

void build_taxi_rank(Site &s) {
	Frame w = s.f.moved(0, 0, -s.d * 0.5f + 0.9f);
	if (s.d > 2.2f) {
		bus_shelter(s, w, 3.0f);
	}
	if (s.lod > 1) {
		return;
	}
	Keep keep_1492(s, false);
	// Close to the middle, where the kerb of a street that bends is where the lot takes it to be.
	Vector3 p = s.f.at(-std::fmin(s.w * 0.5f - 1.0f, 2.4f), 0, s.d * 0.5f - 0.45f);
	taxi_sign(s, Frame{ p, s.f.r, s.f.up, s.f.n });
}

// --- Open spaces -------------------------------------------------------------

static void path(Site &s, const std::vector<Vector2> &p, float wide, const Paint &pt) {
	Mesher &m = s.m;
	float run = 0.0f;
	std::vector<Vector2> side(p.size());
	for (size_t i = 0; i < p.size(); i++) {
		Vector2 d = (p[std::min(i + 1, p.size() - 1)] - p[i ? i - 1 : 0]).normalized();
		side[i] = Vector2(-d.y, d.x) * (wide * 0.5f);
	}
	const float v = 0.035f;
	for (size_t i = 0; i + 1 < p.size(); i++) {
		Vector2 a = p[i] - side[i], b = p[i + 1] - side[i + 1], c = p[i + 1] + side[i + 1], d = p[i] + side[i];
		float len = (p[i + 1] - p[i]).length();
		// (right, out) seen from above turns the other way from (right, up).
		m.quad(s.f.at(d.x, v, d.y), s.f.at(c.x, v, c.y), s.f.at(b.x, v, b.y), s.f.at(a.x, v, a.y), Vector2(run, 0), Vector2(run + len, 0), Vector2(run + len, wide), Vector2(run, wide), pt);
		run += len;
	}
}

static void fountain(Site &s, const Vector3 &at, float r, const Paint &stone) {
	Mesher &m = s.m;
	int n = s.lod ? 10 : 28;
	m.lathe(at, { Vector2(r * 1.12f, 0), Vector2(r * 1.12f, 0.16f), Vector2(r, 0.18f), Vector2(r, 0.5f), Vector2(r * 1.05f, 0.52f), Vector2(r * 1.05f, 0.62f), Vector2(r * 0.88f, 0.62f), Vector2(r * 0.88f, 0.3f) }, n, stone);
	m.lathe(at, { Vector2(r * 0.9f, 0.45f), Vector2(0.0f, 0.45f) }, n, Paint(PLAIN, hex(0x24464c), WATER));
	if (s.lod < 2) {
		Keep keep(s, false);
		m.lathe(at, { Vector2(0.4f, 0.3f), Vector2(0.28f, 0.6f), Vector2(0.2f, 1.2f), Vector2(0.3f, 1.35f), Vector2(r * 0.42f, 1.55f), Vector2(r * 0.45f, 1.68f), Vector2(r * 0.38f, 1.68f), Vector2(0.12f, 1.6f), Vector2(0.1f, 2.1f), Vector2(r * 0.18f, 2.25f), Vector2(r * 0.19f, 2.32f), Vector2(0.05f, 2.35f), Vector2(0.0f, 2.7f) }, n, stone);
		// Falling water.
		Paint water(PLAIN, hex(0xc8dce0));
		s.out.glass.lathe(at, { Vector2(r * 0.55f, 0.46f), Vector2(r * 0.45f, 1.66f) }, n, water);
		s.out.glass.lathe(at, { Vector2(r * 0.24f, 1.62f), Vector2(r * 0.19f, 2.3f) }, n, water);
	}
	s.solid_box(Frame{ at, s.f.r, s.f.up, s.f.n }, -r * 0.8f, 0, -r * 0.8f, r * 0.8f, 0.9f, r * 0.8f);
}

static void stall(Site &s, const Frame &w, float len) {
	Mesher &m = s.m;
	Color c = cloth_colour(s.rng);
	Paint wood(BOARDS, hex(0x9a7850));
	float a = len * 0.5f;
	for (float u : { -a, a }) {
		for (float n : { -0.9f, 0.9f }) {
			m.box(w, u - 0.03f, 0, n - 0.03f, u + 0.03f, n > 0 ? 2.15f : 2.45f, n + 0.03f, wood, SIDES);
		}
	}
	// Striped cloth roof.
	int n = s.near() ? std::max(2, (int)(len / 0.35f)) : 1;
	for (int k = 0; k < n; k++) {
		float x0 = -a - 0.15f + (len + 0.3f) * k / n, x1 = -a - 0.15f + (len + 0.3f) * (k + 1) / n;
		Paint p(PLAIN, k % 2 ? hex(0xf0ece0) : c);
		m.both(w.at(x0, 2.1f, 1.25f), w.at(x1, 2.1f, 1.25f), w.at(x1, 2.75f, 0), w.at(x0, 2.75f, 0), p);
		m.both(w.at(x1, 2.4f, -1.05f), w.at(x0, 2.4f, -1.05f), w.at(x0, 2.75f, 0), w.at(x1, 2.75f, 0), p);
		m.both(w.at(x0, 1.9f, 1.26f), w.at(x1, 1.9f, 1.26f), w.at(x1, 2.1f, 1.25f), w.at(x0, 2.1f, 1.25f), p);
	}
	// A sloping counter with crates of whatever is in season.
	m.both(w.at(-a, 0.72f, 0.95f), w.at(a, 0.72f, 0.95f), w.at(a, 1.0f, -0.05f), w.at(-a, 1.0f, -0.05f), wood);
	// Hung with cloth, which one also sees from behind.
	m.both(w.at(-a, 0.05f, 0.94f), w.at(a, 0.05f, 0.94f), w.at(a, 0.72f, 0.94f), w.at(-a, 0.72f, 0.94f), Paint(PLAIN, c.lerp(hex(0x30261c), 0.5f)), 0.8f);
	if (s.near()) {
		Keep keep(s, true);
		static const uint32_t goods[] = { 0xc83a24, 0xe08a20, 0xd8c030, 0x5a8a34, 0x8a3a5a, 0xe8d8b0, 0x6a3a20, 0xb8c860 };
		int g = std::max(2, (int)(len / 0.5f));
		for (int k = 0; k < g; k++) {
			for (int j = 0; j < 2; j++) {
				float u = -a + len * (k + 0.5f) / g, t = 0.28f + 0.44f * j;
				Vector3 p = w.at(u, 1.0f - 0.28f * t - 0.02f, -0.05f + t);
				Frame q{ p, w.r, (w.up * 1.0f + w.n * 0.28f).normalized(), (w.n - w.up * 0.28f).normalized() };
				m.box(q, -0.22f, 0, -0.19f, 0.22f, 0.11f, 0.19f, wood, SIDES);
				Paint fruit(GRAVEL, hex(s.rng.pick(goods), 1.4f));
				m.box(q, -0.2f, 0.04f, -0.17f, 0.2f, 0.13f, 0.17f, fruit, OPEN);
			}
		}
		s.prop(P_CRATE, w.at(-a + 0.3f, 0, -1.2f), yaw_of(w.n));
	}
	s.solid_box(w, -a, 0, -0.5f, a, 1.1f, 0.95f);
	s.light(w.at(0, 2.2f, 0.3f), Color(1.0f, 0.82f, 0.55f), 5.0f);
	if (s.lod < 2) {
		Keep keep(s, false);
		m.box(w, -0.06f, 2.3f, 0.2f, 0.06f, 2.45f, 0.32f, glow(hex(0xffdca0), 200), ALL);
	}
}

void build_square(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	float hu = s.w * 0.5f, hn = s.d * 0.5f;
	Paint pave = paving_of(s);
	yard(s, pave);
	if (s.lod < 2) {
		Keep keep(s, false);
		// Bands of another stone, laid as a grid.
		Paint line(GRANITE, hex(0x8a8a86));
		for (float u = -hu + 4.0f; u < hu - 2.0f; u += 8.0f) {
			s.m.deck(L, u, -hn, u + 0.5f, hn, 0.034f, line);
		}
		for (float n = -hn + 4.0f; n < hn - 2.0f; n += 8.0f) {
			s.m.deck(L, -hu, n, hu, n + 0.5f, 0.036f, line);
		}
	}
	Paint stone = s.style == 3 || s.style == 1 ? Paint(SANDSTONE, Color(0.55f, 0.52f, 0.46f)) : Paint(ASHLAR);
	float fr = std::fmin(std::fmin(hu, hn) * 0.22f, 3.2f);
	fountain(s, L.at(0, 0.03f, 0), fr, stone);
	bool market = r.chance(0.75f);
	if (market && s.lod < 2) {
		Keep keep(s, false);
		for (int side = 0; side < 2; side++) {
			float n = (side ? 1 : -1) * hn * 0.56f;
			for (float u = -hu + 5.0f; u < hu - 4.0f; u += 4.6f) {
				if (r.chance(0.8f)) {
					stall(s, (side ? L : L.turned(2)).moved(side ? u : -u, 0.03f, std::fabs(n)).turned(0), 3.4f);
				}
			}
		}
	}
	for (int k = 0; k < 4; k++) {
		float u = (k % 2 ? 1 : -1) * hu * 0.42f, n = (k / 2 ? 1 : -1) * hn * 0.2f;
		Frame w = L.moved(u, 0.03f, n);
		planter(s, w, 2.6f, 1.2f, 0.5f, stone);
		if (s.near()) {
			Keep keep(s, true);
			for (const Frame &b : { L.moved(u, 0.03f, n + 1.4f), L.turned(2).moved(-u, 0.03f, -n + 1.4f) }) {
				bench(s.out.loose, b, s.style == 4 ? 2 : 0);
				s.seat(b);
			}
		}
	}
	for (int k = 0; k < 8; k++) {
		float u = -hu + 2.2f + (s.w - 4.4f) * (k % 4) / 3.0f, n = (k / 4 ? 1 : -1) * (hn - 2.0f);
		if (k % 2) {
			lamp_low(s, L.at(u, 0.03f, n), 4.4f, s.style == 4 ? 4 : 1);
		} else {
			s.tree(L.at(u, 0.0f, n), r.f(0.3f, 0.42f), s.style == 3 ? 3 : 1);
			if (s.near()) {
				Keep keep(s, true);
				s.m.lathe(L.at(u, 0.03f, n), { Vector2(0.75f, 0), Vector2(0.75f, 0.02f), Vector2(0.2f, 0.02f) }, 12, Paint(PLAIN, hex(0x2a2c2c), METAL));
			}
		}
	}
	if (s.lod < 2) {
		Keep keep(s, false);
		advert_pillar(s, L.moved(hu * 0.72f, 0.03f, 0), r.i(6));
		kiosk(s, L.moved(-hu * 0.74f, 0.03f, 0).turned(1), r.i(4));
	}
	if (s.near()) {
		Keep keep(s, true);
		for (float u = -hu + 1.0f; u < hu; u += 2.0f) {
			bollard(s.out.loose, L.at(u, 0.03f, hn - 0.4f), s.style == 4 ? 1 : 0);
			s.solid_box(L, u - 0.07f, 0, hn - 0.47f, u + 0.07f, 0.95f, hn - 0.33f);
		}
	}
}

void build_park(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	float hu = s.w * 0.5f, hn = s.d * 0.5f;
	s.ground(L, -hu, -hn, hu, hn, 0.02f, Paint(GRASS, Color(0.42f, 0.8f, 0.55f)));
	Paint gravel = s.style == 3 ? Paint(YARD, hex(0xc8b088)) : r.chance(0.5f) ? Paint(GRAVEL) : Paint(ASPHALT, Color(0.7f, 0.68f, 0.66f));
	// A pond off the middle and paths that go round it.
	float pu = hu * r.f(-0.35f, 0.35f), pn = -hn * 0.18f, pr = std::fmin(hu, hn) * 0.3f;
	bool pond = pr > 3.0f;
	std::vector<Vector2> loop, through;
	int n = 30; // at every distance: the trees keep clear of these points
	for (int k = 0; k <= n; k++) {
		float g = 6.2832f * k / n;
		float wob = 1.0f + 0.12f * std::sin(g * 3.0f + s.seed);
		loop.push_back(Vector2(pu * 0.5f + std::cos(g) * (hu - 4.0f - std::fabs(pu * 0.5f)) * 0.94f * wob, std::sin(g) * (hn - 3.5f) * 0.9f * wob));
	}
	for (int k = 0; k <= 12; k++) {
		float t = k / 12.0f;
		float side = pu > 0 ? -1.0f : 1.0f;
		through.push_back(Vector2(pu + side * (pr * 1.25f + 2.0f) * std::sin(t * 3.1416f) * 1.0f - pu * 0.6f * (1.0f - std::sin(t * 3.1416f)), hn - 2 * hn * t));
	}
	path(s, loop, 2.2f, gravel);
	path(s, through, 2.4f, gravel);
	if (pond) {
		// Stone edge, dark water, reeds.
		int e = s.lod ? 14 : 30;
		Paint water(PLAIN, hex(0x1f3a34), WATER), rim(RUBBLE);
		Vector3 c = L.at(pu, 0.0f, pn);
		auto at = [&](int k, float f) {
			float g = 6.2832f * (k % e) / e;
			float rad = pr * f * (1.0f + 0.16f * std::sin(g * 2.0f + s.seed * 0.7f) + 0.07f * std::sin(g * 5.0f));
			return Vector3(std::sin(g) * rad * 1.25f, 0, std::cos(g) * rad);
		};
		for (int k = 0; k < e; k++) {
			Vector3 a = at(k, 1.0f), b = at(k + 1, 1.0f), a2 = at(k, 1.09f), b2 = at(k + 1, 1.09f);
			s.m.tri(c + Vector3(0, 0.05f, 0), c + a + Vector3(0, 0.05f, 0), c + b + Vector3(0, 0.05f, 0), Vector2(0, 0), Vector2(a.x, a.z), Vector2(b.x, b.z), water);
			s.m.quad(c + a2 + Vector3(0, 0.0f, 0), c + b2 + Vector3(0, 0.0f, 0), c + b + Vector3(0, 0.16f, 0), c + a + Vector3(0, 0.16f, 0), rim);
			s.m.quad(c + b + Vector3(0, 0.03f, 0), c + a + Vector3(0, 0.03f, 0), c + a + Vector3(0, 0.16f, 0), c + b + Vector3(0, 0.16f, 0), rim, 0.7f, 1.0f);
			if (s.near()) {
				Keep keep(s, true);
				if (r.chance(0.45f)) {
					bush(s, c + a2 + Vector3(0, 0.02f, 0), r.f(0.35f, 0.7f), r.chance(0.2f));
				}
			}
		}
		s.solid_box(L, pu - pr, 0, pn - pr * 0.8f, pu + pr, 0.5f, pn + pr * 0.8f);
	}
	// Trees in loose groups, benches along the path, lamps, bins.
	int trees = std::min(26, (int)(s.w * s.d / 110.0f));
	for (int k = 0; k < trees; k++) {
		float u = r.f(-hu + 2.5f, hu - 2.5f), v = r.f(-hn + 2.5f, hn - 2.5f);
		bool clear = !pond || Vector2((u - pu) / 1.25f, v - pn).length() > pr * 1.35f + 1.0f;
		for (const std::vector<Vector2> *p : { &loop, &through }) {
			for (const Vector2 &q : *p) {
				clear = clear && (q - Vector2(u, v)).length() > 2.4f;
			}
		}
		if (clear) {
			s.tree(L.at(u, 0, v), r.f(0.4f, 0.8f), s.style == 3 ? 3 : r.chance(0.75f) ? 1 : 0);
		}
	}
	for (size_t k = 2; k + 1 < loop.size(); k += s.lod > 1 ? 99 : 6) {
		Vector2 p = loop[k], d = (loop[k + 1] - p).normalized();
		Vector2 o(-d.y, d.x);
		if (o.dot(p) > 0) {
			o = -o; // towards the middle
		}
		Vector3 face = L.r * o.x + L.n * o.y;
		Frame w{ L.at(p.x - o.x * 1.7f, 0.02f, p.y - o.y * 1.7f), Vector3(0, 1, 0).cross(face), L.up, face };
		if (s.near()) {
			Keep keep(s, true);
			bench(s.out.loose, w, s.style == 4 ? 2 : 0);
			s.seat(w);
			s.solid_box(w, -0.9f, 0, -0.25f, 0.9f, 0.9f, 0.25f);
			s.prop(P_BIN, w.at(1.4f, 0, 0), 0);
		}
		lamp_low(s, w.at(-1.6f, 0, 0), 4.2f, s.style == 4 ? 4 : 1);
	}
	// A bandstand if there is room.
	if (s.w > 40.0f && s.d > 34.0f && s.lod < 2) {
		Keep keep(s, false);
		Vector3 c = L.at(-pu * 1.3f, 0.02f, hn * 0.42f);
		Paint stone(CONCRETE, hex(0xb8b2a6)), white(PLAIN, hex(0xf0eee6), GLOSS);
		s.m.lathe(c, { Vector2(3.4f, 0), Vector2(3.4f, 0.6f), Vector2(0, 0.6f) }, 8, stone);
		for (int k = 0; k < 8; k++) {
			float g = 0.7854f * k;
			Vector3 p = c + Vector3(std::sin(g) * 3.1f, 0.6f, std::cos(g) * 3.1f);
			s.m.rod(p, p + Vector3(0, 2.7f, 0), 0.06f, 0.05f, 7, white);
		}
		s.m.lathe(c + Vector3(0, 3.3f, 0), { Vector2(0, -0.25f), Vector2(3.5f, -0.25f), Vector2(3.6f, 0), Vector2(1.9f, 1.0f), Vector2(0.5f, 1.5f), Vector2(0.3f, 2.2f), Vector2(0, 2.7f) }, 8, Paint(SEAM, hex(0x5a7a70)));
		s.solid_box(Frame{ c, L.r, L.up, L.n }, -3.0f, 0, -3.0f, 3.0f, 0.7f, 3.0f);
	}
	Color iron = hex(0x18241f);
	fence(s, L, -hu + 0.1f, hn - 0.1f, through.front().x - 1.6f, hn - 0.1f, 1.1f, 2, iron);
	fence(s, L, through.front().x + 1.6f, hn - 0.1f, hu - 0.1f, hn - 0.1f, 1.1f, 2, iron);
	if (s.near()) {
		Keep keep(s, true);
		for (int k = 0; k < 3; k++) {
			// Beds of flowers near the gate.
			float u = through.front().x + (k % 2 ? 1 : -1) * (3.5f + 2.0f * k);
			for (int j = 0; j < 6; j++) {
				bush(s, L.at(u + r.f(-1.2f, 1.2f), 0.02f, hn - 2.4f + r.f(-0.7f, 0.7f)), r.f(0.25f, 0.4f), true);
			}
		}
	}
}

// --- Services by the motorway ------------------------------------------------

// A small plain office on two floors that fills its lot: beside a runway, or at a works.
void build_lodge(Site &s) {
	Facade f = plain_facade(s, W_RIBBON);
	f.wall = Paint(RENDER, hex(0xd8d6cc));
	float a = s.w * 0.5f, b = s.d * 0.5f;
	slab(s, s.f, -a, -b, a, b, 2, 3.2f, 3.0f, f);
	if (s.lod > 1) {
		return;
	}
	Keep keep_1769(s, false);
	Frame q = side_of(s.f, -a, -b, a, b, 0);
	one_window(s, q, { a - 0.95f, 0.1f, a + 0.95f, 2.4f }, -0.03f, W_TALL, F_DARK, 6);
	s.m.box(q, a - 1.5f, 2.6f, 0, a + 1.5f, 2.78f, 1.3f, Paint(PLAIN, hex(0x34383c), GLOSS), ALL);
	s.door(q, a);
	s.light(q.at(a, 2.5f, 0.9f), Color(1.0f, 0.95f, 0.85f), 6.0f);
}

// Garages for racing cars, with rooms and a terrace above them.
void build_pits(Site &s) {
	Facade f = plain_facade(s, W_RIBBON);
	f.wall = Paint(STONE_PANEL, hex(0xb6b8b4));
	Mesher &m = s.m;
	float a = s.w * 0.5f, b = s.d * 0.5f, up = 3.5f;
	Frame q = side_of(s.f, -a, -b, a, b, 0);
	Paint wall(CONCRETE, hex(0xaaaaa4));
	for (int k = 0; k < 4; k++) {
		m.panel(side_of(s.f, -a, -b, a, b, k), 0, -0.4f, k % 2 ? s.d : s.w, up, wall, 0, 0.7f, 1.0f);
	}
	s.solid_box(s.f, -a, 0, -b, a, up, b);
	int n = std::max(1, (int)(s.w / 6.0f));
	static const uint32_t doors[] = { 0x8a1c16, 0xb8bab8, 0x1c3a6e };
	for (int k = 0; k < n; k++) {
		float c = s.w * (k + 0.5f) / n;
		roller_door(s, q, { c - 2.45f, 0.04f, c + 2.45f, 2.95f }, hex(doors[k % 3]));
		if (s.lod < 2) {
			Keep keep(s, false);
			m.box(q, c - s.w / n * 0.5f - 0.16f, 0, 0, c - s.w / n * 0.5f + 0.16f, up, 0.14f, wall.shaded(0.85f), SIDES);
			if (k % 2 == 0) {
				s.light(q.at(c, 3.2f, 1.2f), Color(1.0f, 0.97f, 0.9f), 8.0f);
			}
		}
	}
	// The floor above stands back behind a terrace over the pit lane.
	slab(s, s.f, -a, -b, a, b - 1.6f, 1, 3.2f, 3.0f, f, up);
	m.box(s.f, -a, up, b - 1.8f, a, up + 0.18f, b + 1.4f, Paint(CONCRETE, hex(0xb0b0aa)), ALL);
	if (s.lod < 2) {
		Keep keep(s, false);
		railing(s, q, 0.05f, s.w - 0.05f, up + 0.18f, 1.35f, 1.05f, 0, hex(0x9aa2a6));
	}
}

// A tall shed of iron sheets over a machine.
void build_shed(Site &s) {
	float a = s.w * 0.5f, b = s.d * 0.5f, h = std::fmin(s.w, s.d) * 1.06f;
	big_shed(s, -a, -b, a, b, h, Paint(CLADDING, hex(0x8a8478)), hex(0xb07a1c), false);
	if (s.lod < 2) {
		Keep keep(s, false);
		Frame q = side_of(s.f, -a, -b, a, b, 0);
		roller_door(s, q, { a - 1.9f, 0.04f, a + 1.9f, 4.2f }, hex(0x5a6064));
	}
}

void build_services(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	yard(s, Paint(ASPHALT, Color(0.62f, 0.62f, 0.62f)));
	float street = s.d * 0.5f;
	float w = std::fmin(s.w * 0.5f, 44.0f), d = std::fmin(s.d * 0.26f, 20.0f), n0 = -street + 3.0f, n1 = n0 + d, h = 5.6f;
	// A long low hall of glass and timber under one big leaning roof.
	Paint timber(BOARDS, hex(0xb08a5c)), dark(PLAIN, hex(0x34383c), METAL);
	Frame q = side_of(L, -w * 0.5f, n0, w * 0.5f, n1, 0);
	int n = std::max(3, (int)(w / 9.0f));
	static const uint8_t inside[] = { 7, 12, 0, 13, 7, 14 };
	m.box(q, w - 0.2f, 0, 0, w + 0.2f, h, 0.35f, timber, OPEN);
	for (int k = 0; k < n; k++) {
		Shopfront p;
		p.inside = inside[k % 6];
		p.look = 2;
		p.sign = p.inside * 4 + r.i(4);
		p.paint = hex(0x34383c);
		p.height = 4.3f;
		shopfront(s, q, w * k / n + 0.2f, w * (k + 1) / n - 0.2f, p, timber);
		m.box(q, w * k / n - 0.2f, 0, 0, w * k / n + 0.2f, h, 0.35f, timber, OPEN);
	}
	m.panel(q, 0, 4.3f, w, h, timber);
	for (int k = 1; k < 4; k++) {
		m.panel(side_of(L, -w * 0.5f, n0, w * 0.5f, n1, k), 0, -0.2f, k % 2 ? d : w, h, timber, 0, 0.7f, 1);
	}
	Roof roof;
	roof.top = Paint(SEAM, hex(0x6a7478));
	roof.eave = 2.6f;
	roof.verge = 1.2f;
	roof.thick = 0.35f;
	roof.edge = dark;
	shed_roof(s, L.turned(2), -w * 0.5f, -n1, w * 0.5f, -n0, h, 2.6f, roof, timber);
	s.solid_box(L, -w * 0.5f, 0, n0, w * 0.5f, h, n1);
	m.box(L, -w * 0.5f - 2.0f, 0, n1, w * 0.5f + 2.0f, 0.14f, n1 + 4.0f, Paint(PAVING), OPEN);
	s.light(q.at(w * 0.25f, 4.0f, 2.4f), Color(1.0f, 0.92f, 0.78f), 13.0f);
	s.light(q.at(w * 0.75f, 4.0f, 2.4f), Color(1.0f, 0.92f, 0.78f), 13.0f);
	if (s.near()) {
		Keep keep(s, true);
		for (float u = -w * 0.5f + 1.5f; u < w * 0.5f; u += 5.0f) {
			s.prop(P_TABLE, L.at(u, 0.14f, n1 + 2.4f), 0);
			s.prop(P_CHAIR, L.at(u - 0.6f, 0.14f, n1 + 2.4f), yaw_of(L.r));
			s.prop(P_CHAIR, L.at(u + 0.6f, 0.14f, n1 + 2.4f), yaw_of(-L.r));
		}
	}
	// Tall sign by the road.
	Frame t = L.moved(s.w * 0.5f - 3.0f, 0, street - 3.0f);
	m.box(t, -1.5f, 0, -0.3f, 1.5f, 9.0f, 0.3f, Paint(PLAIN, hex(0x1f4f8a), GLOSS), OPEN);
	s.solid_box(t, -1.5f, 0, -0.3f, 1.5f, 9.0f, 0.3f);
	if (s.lod < 2) {
		Keep keep(s, false);
		for (int k = 0; k < 2; k++) {
			Frame e = k ? t.turned(2) : t;
			sign(s, e, -1.4f, 7.9f, 1.4f, 8.3f, 0.31f, 96 + (s.seed & 3));
			sign(s, e, -1.4f, 6.9f, 1.4f, 7.3f, 0.31f, 7 * 4 + 1);
			sign(s, e, -1.4f, 5.9f, 1.4f, 6.3f, 0.31f, 2);
			sign(s, e, -1.4f, 4.9f, 1.4f, 5.3f, 0.31f, 122);
		}
	}
	// Places for cars, and long ones for lorries.
	if (!s.extra.empty()) {
		Frame g = L.moved(0, 0.036f);
		for (size_t k = 0; k + 5 < s.extra.size(); k += 6) {
			float hw = s.extra[k + 4] * 0.5f, hd = s.extra[k + 5] * 0.5f;
			Frame e = g.moved(s.extra[k], 0, s.extra[k + 2]).spun(s.extra[k + 3]);
			parked_line(s, e, -hw, -hd, -hw, hd);
			parked_line(s, e, hw, -hd, hw, hd);
			parked_line(s, e, -hw, -hd, hw, -hd);
		}
	} else {
		for (float v = n1 + 10.0f; v + 5.0f < street - 3.0f; v += 16.0f) {
			spaces(s, -s.w * 0.5f + 6.0f, v, (int)((s.w * 0.6f) / 2.6f), 2.6f, 5.0f);
		}
		spaces(s, s.w * 0.18f, n1 + 10.0f, (int)(s.w * 0.24f / 4.0f), 4.0f, 17.0f);
	}
	for (int k = 0; k < 3; k++) {
		charger(s, L.moved(-w * 0.5f - 5.0f - 3.0f * k, 0.03f, n1 + 1.0f));
	}
	for (int k = 0; k < 6; k++) {
		lamp_low(s, L.at(-s.w * 0.4f + s.w * 0.8f * (k % 3) / 2.0f, 0.03f, k / 3 ? street - 2.0f : (n1 + street) * 0.5f), 9.0f, 3);
		s.tree(L.at(-s.w * 0.45f + s.w * 0.9f * k / 5.0f, 0, street - 1.4f), r.f(0.35f, 0.5f), s.style == 3 ? 3 : 1);
	}
}

} // namespace kit
