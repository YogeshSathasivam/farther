// What gives a town its outline: turrets, domes, gables to the street, floors set back, the crowns of towers.
// All of it is there at every distance, plainer from afar, or the skyline would change on the way in.
#include "kit_parts.h"

#include <algorithm>

namespace kit {

static const Vector3 UP(0, 1, 0);

static Paint copper_or_slate(Rng &r) {
	return r.chance(0.55f) ? Paint(SEAM, hex(0x6a9a86)) : Paint(SEAM, hex(0x5c666c));
}

void dome(Site &s, const Vector3 &foot, float r, const Paint &skin, const Paint &trim, bool lantern) {
	int n = s.lod == 0 ? 20 : s.lod == 1 ? 10 : 7;
	std::vector<Vector2> rings;
	int steps = s.lod == 0 ? 7 : s.lod == 1 ? 4 : 3;
	for (int k = 0; k <= steps; k++) {
		float g = 1.5f * k / steps;
		rings.push_back(Vector2(std::cos(g) * r, std::sin(g) * r * 1.08f));
	}
	s.m.lathe(foot, rings, n, skin);
	float top = rings.back().y;
	if (lantern) {
		s.m.lathe(foot + UP * (top - 0.1f), { Vector2(r * 0.2f, 0), Vector2(r * 0.2f, r * 0.34f), Vector2(r * 0.27f, r * 0.36f), Vector2(r * 0.1f, r * 0.6f), Vector2(0.03f, r * 0.95f) }, std::max(5, n / 2), s.lod ? skin : trim);
	} else {
		s.m.rod(foot + UP * top, foot + UP * (top + r * 0.5f), 0.07f, 0.02f, 5, trim);
	}
}

// Round, at a corner: it grows out of the wall above the ground floor. v0 is where it begins, v1 the eaves.
void turret(Site &s, const Frame &w, float u, float n, float r, float v0, float v1, int floors, float storey_h, const Facade &f, int cap, const Paint &skin) {
	int sides = s.lod == 0 ? 16 : s.lod == 1 ? 8 : 6;
	Vector3 c = w.at(u, 0, n);
	Paint stone = f.trim;
	float rise = r * 0.5f;
	s.m.lathe(c, { Vector2(r * 0.25f, v0 - r * 1.1f), Vector2(r * 0.7f, v0 - r * 0.55f), Vector2(r, v0) }, sides, stone);
	s.m.lathe(c, { Vector2(r, v0), Vector2(r, v1 + rise) }, sides, f.wall);
	if (s.lod < 2) {
		Keep keep(s, false);
		s.m.lathe(c, { Vector2(r + 0.02f, v0), Vector2(r + 0.12f, v0 + 0.05f), Vector2(r + 0.12f, v0 + 0.22f), Vector2(r, v0 + 0.26f) }, sides, stone);
		s.m.lathe(c, { Vector2(r, v1 + rise - 0.4f), Vector2(r + 0.28f, v1 + rise - 0.12f), Vector2(r + 0.3f, v1 + rise + 0.05f), Vector2(r * 0.8f, v1 + rise + 0.1f) }, sides, stone);
		// Tall narrow windows, on the sides that look at the street.
		for (int j = 0; j < floors; j++) {
			for (int k = -1; k <= 1; k++) {
				float g = (u > 0.0f ? 0.75f : -0.75f) + k * 0.85f;
				Vector3 d = w.r * std::sin(g) + w.n * std::cos(g);
				float half = r * 0.24f, y = v0 + 0.75f + j * storey_h;
				Frame q{ c + d * (r + 0.015f), Vector3(d.z, 0, -d.x), UP, d };
				if (q.r.cross(q.up).dot(d) < 0.0f) {
					q.r = -q.r;
				}
				Opening o{ -half, y, half, y + std::fmin(1.75f, storey_h - 1.1f) };
				if (s.near()) {
					Keep small(s, true);
					s.m.box(q, o.u0 - 0.1f, o.v0 - 0.12f, -0.1f, o.u1 + 0.1f, o.v0, 0.08f, stone, ALL);
					s.m.box(q, o.u0 - 0.1f, o.v1, -0.1f, o.u1 + 0.1f, o.v1 + 0.16f, 0.06f, stone, ALL);
				}
				// The wall bends away behind the flat glass: a frame closes the sides.
				s.m.box(q, o.u0 - 0.05f, o.v0, -0.1f - r * 0.08f, o.u0, o.v1, 0.012f, stone, SIDES);
				s.m.box(q, o.u1, o.v0, -0.1f - r * 0.08f, o.u1 + 0.05f, o.v1, 0.012f, stone, SIDES);
				one_window(s, q, o, -0.005f, W_SASH_SMALL, f.frame, (uint8_t)(60 + j * 3 + k));
			}
		}
	}
	Vector3 head = c + UP * (v1 + rise + 0.05f);
	if (cap == 0) {
		s.m.lathe(head, { Vector2(r + 0.25f, 0), Vector2(r * 0.72f, r * 0.8f), Vector2(0.04f, r * 2.7f) }, sides, skin);
		s.m.rod(head + UP * (r * 2.6f), head + UP * (r * 2.6f + 1.0f), 0.04f, 0.015f, 4, Paint(PLAIN, hex(0xd8b860), GOLD));
	} else if (cap == 1) {
		dome(s, head, r + 0.1f, skin, stone, true);
	} else {
		// An onion.
		s.m.lathe(head, { Vector2(r * 0.85f, 0), Vector2(r * 1.12f, r * 0.45f), Vector2(r * 1.05f, r * 0.85f), Vector2(r * 0.6f, r * 1.4f), Vector2(r * 0.2f, r * 1.8f), Vector2(0.03f, r * 2.5f) }, sides, skin);
	}
}

// The roof turned to the street, behind a gable of steps, curves or a plain slope. c is its middle, v the eaves.
void street_gable(Site &s, const Frame &L, float c, float wide, float n1, float deep, float v, const Facade &f, const Roof &roof, int kind) {
	Mesher &m = s.m;
	Frame w = L.moved(c - wide * 0.5f, 0, n1);
	float pitch = kind == 2 ? std::fmax(roof.pitch, 0.8f) : 1.0f;
	float h = wide * 0.5f * pitch, thick = 0.36f;
	Roof r = roof;
	r.pitch = pitch * 0.94f;
	r.eave = 0.0f;
	r.verge = 0.0f;
	r.gutters = false;
	{
		int near = s.lod;
		s.lod = 2; // the ridge and edges are hidden behind the gable
		gable_roof(s, L, c - wide * 0.5f + 0.05f, n1 - deep, c + wide * 0.5f - 0.05f, n1 - thick, v - 0.1f, false, r, f.wall);
		s.lod = near;
	}
	if (kind == 2) {
		Vector3 a = w.at(0, v, 0), b = w.at(wide, v, 0), t = w.at(wide * 0.5f, v + h, 0), in = -w.n * thick, lift = UP * 0.22f;
		m.tri(a, b, t, Vector2(0, v), Vector2(wide, v), Vector2(wide * 0.5f, v + h), f.wall);
		m.tri(b + in, a + in, t + in, Vector2(wide, v), Vector2(0, v), Vector2(wide * 0.5f, v + h), f.wall);
		m.quad(b, b + in, t + in, t, f.trim);
		m.quad(a + in, a, t, t + in, f.trim);
		if (s.lod < 2) {
			m.quad(a + w.n * 0.06f, a + w.n * 0.06f + w.r * 0.34f, t + w.n * 0.06f - UP * 0.34f, t + w.n * 0.06f, f.trim);
			m.quad(b + w.n * 0.06f - w.r * 0.34f, b + w.n * 0.06f, t + w.n * 0.06f, t + w.n * 0.06f - UP * 0.34f, f.trim);
		}
		(void)lift;
	} else {
		// Curved ones: how wide they are from step to step.
		static const float CURVE[] = { 1.0f, 0.9f, 0.74f, 0.66f, 0.6f, 0.42f, 0.24f };
		int steps = kind == 0 ? std::max(3, (int)(wide / 1.7f)) : 7;
		for (int k = 0; k < steps; k++) {
			float half = wide * 0.5f * (kind == 0 ? 1.0f - (float)k / steps : CURVE[k]);
			float y0 = v + h * k / steps, y1 = v + h * (k + 1) / steps + (kind == 0 ? 0.3f : 0.0f);
			m.box(w, wide * 0.5f - half, y0, -thick, wide * 0.5f + half, y1, 0, f.wall, SIDES);
			if (s.lod < 2 || k == steps - 1) {
				m.box(w, wide * 0.5f - half - 0.05f, y1, -thick - 0.05f, wide * 0.5f + half + 0.05f, y1 + (kind == 0 ? 0.12f : 0.07f), 0.07f, f.trim, OPEN | BOTTOM);
			}
		}
	}
	if (s.lod < 2) {
		Keep keep(s, false);
		float half = std::fmin(0.55f, wide * 0.12f), y = v + h * 0.16f;
		Opening o{ wide * 0.5f - half, y, wide * 0.5f + half, y + std::fmin(1.6f, h * 0.42f) };
		if (s.near()) {
			Keep small(s, true);
			m.box(w, o.u0 - 0.12f, o.v0 - 0.12f, 0, o.u1 + 0.12f, o.v0, 0.1f, f.trim, ALL);
			m.box(w, o.u0 - 0.12f, o.v1, 0, o.u1 + 0.12f, o.v1 + 0.18f, 0.08f, f.trim, ALL);
		}
		one_window(s, w, o, -0.012f, W_SASH_SMALL, f.frame, 77);
	}
}

// One or two floors set back from the front, with a terrace before them.
float set_back(Site &s, const Frame &L, float u0, float n0, float u1, float n1, float v, int floors, const Facade &f, bool left, bool right) {
	float in = 2.4f, a = u0 + (left ? 0.0f : 1.6f), b = u1 - (right ? 0.0f : 1.6f), c = n0 + 0.8f, d = n1 - in;
	float h = 3.1f;
	if (b - a < 3.0f || d - c < 3.0f) {
		return v;
	}
	Facade g = f;
	g.win = W_CURTAIN_DARK;
	g.wall = Paint(PLAIN, hex(0x3c4248), METAL);
	g.shutters = g.surround = 0;
	g.flowers = g.units = g.awnings = 0.0f;
	g.sill = false;
	int near = s.lod;
	s.lod = std::max(near, 1);
	for (int k = 0; k < 4; k++) {
		bool joined = (k == 1 && right) || (k == 3 && left);
		wall(s, side_of(L, a, c, b, d, k), k % 2 ? d - c : b - a, v, floors, h, 1.9f, g, 0.0f, joined);
	}
	s.lod = near;
	float top = v + floors * h;
	// A thin roof that stands out all round.
	s.m.box(L, a - (left ? 0.0f : 0.5f), top, c, b + (right ? 0.0f : 0.5f), top + 0.24f, d + 0.8f, Paint(PLAIN, hex(0x54595d), METAL), ALL);
	if (s.near()) {
		Keep keep(s, true);
		railing(s, side_of(L, u0, n0, u1, n1, 0), 0.2f, u1 - u0 - 0.2f, v + 0.75f, -0.4f, 0.5f, R_BARS, hex(0x3a3e42));
	}
	return top + 0.24f;
}

// Walls round a circle of flat sides, for towers. Its middle is at u, n.
void round_walls(Site &s, const Frame &L, float u, float n, float r, int sides, float v0, int floors, float storey_h, float bay, const Facade &f, float turn) {
	const float step = 6.2831853f / sides;
	auto corner = [&](int k) {
		float g = (k - 0.5f) * step + turn;
		return L.at(u + std::sin(g) * r, 0, n + std::cos(g) * r);
	};
	for (int k = 0; k < sides; k++) {
		Vector3 a = corner(k), b = corner(k + 1), d = b - a;
		float len = d.length();
		d = d / len;
		wall(s, Frame{ a, d, UP, d.cross(UP) }, len, v0, floors, storey_h, bay, f);
	}
}

void round_deck(Site &s, const Frame &L, float u, float n, float r, int sides, float v, float parapet, const Paint &wall_paint, const Paint &top, float turn) {
	const float step = 6.2831853f / sides;
	Vector3 mid = L.at(u, v, n);
	for (int k = 0; k < sides; k++) {
		float g = (k - 0.5f) * step + turn, h = g + step;
		Vector3 a = L.at(u + std::sin(g) * r, v, n + std::cos(g) * r), b = L.at(u + std::sin(h) * r, v, n + std::cos(h) * r);
		s.m.tri(a, b, mid, Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(mid.x, mid.z), top);
		if (parapet > 0.0f) {
			Vector3 p = UP * parapet;
			s.m.quad(a, b, b + p, a + p, wall_paint);
			if (s.lod < 2) {
				s.m.quad(b, a, a + p, b + p, wall_paint.shaded(0.9f));
			}
		}
	}
}

static Paint glow_strip(Rng &r) {
	static const uint32_t lights[] = { 0xdfeaff, 0xffe2b0, 0x9ac4ff, 0xffd0a0 };
	Paint p(PLAIN, hex(r.pick(lights)));
	p.mode = GLOW;
	p.a = 120;
	return p;
}

void mast(Site &s, const Vector3 &q, float h) {
	const Paint pale(PLAIN, hex(0xd8d8d8), METAL);
	s.m.rod(q, q + UP * (h * 0.5f), 0.3f, 0.2f, 6, pale);
	s.m.rod(q + UP * (h * 0.5f), q + UP * h, 0.12f, 0.05f, 5, pale);
	Paint red(PLAIN, hex(0xff2a18));
	red.mode = GLOW;
	red.a = 255;
	s.m.box(Frame{ q, Vector3(1, 0, 0), UP, Vector3(0, 0, 1) }, -0.25f, h, -0.25f, 0.25f, h + 0.5f, 0.25f, red, OPEN);
}

// The head of a tower over the rectangle that is its last floor. Returns how high it reaches.
float crown(Site &s, const Frame &L, float u0, float n0, float u1, float n1, float v, int kind, const Facade &f, int sign_no) {
	Rng &r = s.rng;
	Mesher &m = s.m;
	float cu = (u0 + u1) * 0.5f, cn = (n0 + n1) * 0.5f, hu = (u1 - u0) * 0.5f, hn = (n1 - n0) * 0.5f;
	float small = std::fmin(hu, hn), high = r.f(0.0f, 1.0f);
	Paint strip = glow_strip(r);
	Paint skin = copper_or_slate(r);
	const Paint metal(PLAIN, hex(0x5a6268), METAL);
	auto ring = [&](float a, float b, float y, float t) {
		for (int k = 0; k < 4; k++) {
			m.box(side_of(L, cu - a, cn - b, cu + a, cn + b, k), 0, y, 0, k % 2 ? b * 2 : a * 2, y + 0.35f, t, strip, OPEN | BOTTOM);
		}
	};
	auto name = [&](float a, float b, float y, float room) {
		if (s.lod > 1) {
			return;
		}
		Keep keep(s, false);
		for (int k = 0; k < 4; k += 2) {
			float len = std::fmin(a * 1.4f, std::fmin(14.0f, room * 8.0f));
			sign(s, side_of(L, cu - a, cn - b, cu + a, cn + b, k), a - len * 0.5f, y, a + len * 0.5f, y + len / 8.0f, 0.14f, sign_no);
		}
	};
	float top = v;
	switch (kind) {
		case 1: {
			// One slope of glass, from one side up to the other.
			float rise = small * (0.7f + 0.5f * high);
			Roof slope;
			slope.top = Paint(PLAIN, f.wall.tint.r > 0.2f ? hex(0x8a98a0) : hex(0x3a444c), METAL);
			slope.eave = slope.verge = 0.0f;
			slope.gutters = false;
			slope.edge = metal;
			shed_roof(s, L, u0, n0, u1, n1, v, rise, slope, f.wall);
			top = v + rise;
			ring(hu, hn, v - 0.5f, 0.2f);
			break;
		}
		case 2: {
			// The frame of the walls goes on above the roof.
			float rise = 5.0f + 4.0f * high;
			for (int k = 0; k < 4; k++) {
				Frame w = side_of(L, u0, n0, u1, n1, k);
				float len = k % 2 ? hn * 2 : hu * 2;
				int n = std::max(3, (int)(len / (s.lod == 2 ? 6.5f : 3.2f)));
				for (int j = 0; j <= n; j++) {
					float u = len * j / n;
					m.box(w, u - 0.16f, v, -0.35f, u + 0.16f, v + rise, 0.05f, metal, SIDES);
				}
				m.box(w, 0, v + rise, -0.4f, len, v + rise + 0.5f, 0.1f, metal, s.lod == 2 ? OPEN : ALL);
			}
			m.box(L, cu - hu * 0.6f, v, cn - hn * 0.6f, cu + hu * 0.6f, v + rise * 0.6f, cn + hn * 0.6f, Paint(SHUTTER, hex(0x6a7074)), SIDES | TOP);
			ring(hu * 0.6f, hn * 0.6f, v + rise * 0.6f - 0.4f, 0.08f);
			name(hu, hn, v + rise * 0.35f, rise * 0.5f);
			top = v + rise + 0.5f;
			break;
		}
		case 3: {
			// A steep roof of metal with a spike.
			Roof roof;
			roof.top = skin;
			roof.pitch = 1.1f + 0.7f * high;
			roof.eave = 0.3f;
			roof.gutters = false;
			roof.edge = f.trim;
			top = hip_roof(s, L, u0, n0, u1, n1, v, roof);
			ring(hu, hn, v - 0.6f, 0.12f);
			m.rod(L.at(cu, top - 0.5f, cn), L.at(cu, top + 6.0f, cn), 0.22f, 0.04f, 5, Paint(PLAIN, hex(0xd8b860), GOLD));
			top += 6.0f;
			break;
		}
		case 4: {
			// Steps up to a spire.
			float y = v, k = 0.8f;
			for (int j = 0; j < 3; j++, k *= 0.68f) {
				float h = 3.6f - 0.4f * j;
				m.box(L, cu - hu * k, y, cn - hn * k, cu + hu * k, y + h, cn + hn * k, f.wall, SIDES | TOP);
				ring(hu * k, hn * k, y + h - 0.35f, 0.1f);
				y += h;
			}
			float t = small * (1.1f + 0.7f * high);
			m.lathe(L.at(cu, y, cn), { Vector2(small * 0.26f, 0), Vector2(small * 0.16f, t * 0.35f), Vector2(0.06f, t) }, s.lod ? 6 : 10, Paint(PLAIN, hex(0xb8bec2), METAL));
			top = y + t;
			break;
		}
		case 5: {
			// A drum and a dome.
			float d = small * 0.62f;
			m.lathe(L.at(cu, v, cn), { Vector2(d * 1.08f, 0), Vector2(d * 1.08f, 2.6f) }, s.lod == 0 ? 20 : s.lod == 1 ? 10 : 7, f.wall);
			dome(s, L.at(cu, v + 2.6f, cn), d * 1.1f, skin, f.trim, true);
			top = v + 2.6f + d * 2.1f;
			break;
		}
		default: {
			// Plant behind louvres, a band of light and a name.
			float a = hu * 0.72f, b = hn * 0.72f, h = 4.0f + 4.0f * high;
			m.box(L, cu - a, v, cn - b, cu + a, v + h, cn + b, Paint(SHUTTER, hex(0x6a7074)), SIDES | TOP);
			ring(a, b, v + h - 0.5f, 0.08f);
			name(a, b, v + h * 0.4f, h * 0.5f);
			top = v + h;
		}
	}
	return top;
}

} // namespace kit
