// The town centre: shops with homes over them, offices, towers, hotels and cafes.
#include "kit_parts.h"

#include <algorithm>

namespace kit {

// How a town building looks. manner: 0 classical stone, 1 plain and old, 2 modern.
Facade city_look(Site &s, int &manner) {
	Rng &r = s.rng;
	Facade f;
	float t = r.f();
	static const float modern[] = { 0.3f, 0.22f, 0.25f, 0.35f, 0.8f, 0.3f };
	// Each quarter keeps a character of its own: nothing new among the old streets, much glass in the middle of a city.
	float share = s.old_quarter() ? 0.03f : s.district == 3 ? std::fmin(modern[s.style % 6] + 0.28f, 0.85f) : modern[s.style % 6];
	manner = t < share ? 2 : t < share + (1.0f - share) * 0.4f ? 0 : 1;
	float g = r.f(0.9f, 1.08f);
	if (manner == 2) {
		static const uint8_t stuff[] = { STONE_PANEL, CONCRETE_SLAB, BRICK_BROWN, RENDER, CLADDING, BRICK_YELLOW, STONE_PANEL };
		uint8_t layer = r.pick(stuff);
		f.wall = Paint(layer);
		if (layer == RENDER) {
			f.wall.tint = hex(0xe8e6e0, g);
		} else if (layer == CLADDING) {
			f.wall.tint = r.chance(0.5f) ? hex(0x54585c, g) : hex(0xb8bcbe, g);
		} else if (layer == STONE_PANEL) {
			f.wall.tint = r.chance(0.5f) ? hex(0xc8c0b0, g) : hex(0x9a9c9c, g);
		} else if (layer == BRICK_BROWN) {
			f.wall.tint = Color(0.75f * g, 0.7f * g, 0.66f * g);
		} else if (layer == CONCRETE_SLAB) {
			f.wall.tint = hex(0xc4c2bc, g);
		}
		f.trim = Paint(PLAIN, hex(0x3a3e42), METAL);
		f.win = r.chance(0.5f) ? W_MODERN : W_PUNCHED;
		f.frame = F_DARK;
		f.sill = false;
		return f;
	}
	f.frame = r.chance(0.75f) ? F_WHITE : r.chance(0.5f) ? F_CREAM : F_WOOD;
	f.win = W_SASH;
	f.surround = manner == 0 ? (r.chance(0.6f) ? 3 : 1) : r.chance(0.5f) ? 2 : 1;
	switch (s.style) {
		case 1: {
			static const uint32_t walls[] = { 0xeee2c8, 0xe6cda2, 0xdfb48c, 0xf0e8d8, 0xd8b8a0, 0xe8d8a8 };
			f.wall = manner == 0 ? Paint(SANDSTONE, Color(0.55f * g, 0.54f * g, 0.52f * g)) : Paint(RENDER, hex(r.pick(walls), g));
			f.trim = Paint(CONCRETE, hex(0xe4dac4));
			f.win = W_FRENCH;
			f.shutters = manner == 0 ? 0 : 1;
			static const uint32_t shutters[] = { 0x5a7284, 0x4a6450, 0x8a8a80, 0x6a5240 };
			f.shutter = hex(r.pick(shutters));
			f.flowers = 0.15f;
			break;
		}
		case 2: {
			static const uint32_t walls[] = { 0xf0e8d4, 0xe8d090, 0xc8d4b8, 0xe0b8a0, 0xd8dce0, 0xf2efe6 };
			f.wall = manner == 0 ? Paint(ASHLAR, Color(0.5f * g, 0.5f * g, 0.5f * g)) : Paint(RENDER, hex(r.pick(walls), g));
			f.win = W_SASH_SMALL;
			f.surround = 1;
			f.shutters = r.chance(0.4f) ? 1 : 0;
			f.shutter = hex(0x4a5a3a);
			f.flowers = 0.35f;
			f.frame = F_WHITE;
			break;
		}
		case 3: {
			static const uint32_t walls[] = { 0xf0e8d6, 0xe4d0ac, 0xd8b48c, 0xeadcc4, 0xc89878 };
			f.wall = manner == 0 ? Paint(SANDSTONE, Color(0.6f * g, 0.54f * g, 0.46f * g)) : Paint(RENDER_ROUGH, hex(r.pick(walls), g));
			f.trim = Paint(RENDER_ROUGH, hex(0xf0e8d8));
			f.win = r.chance(0.5f) ? W_FRENCH : W_CASEMENT;
			f.units = 0.35f;
			f.shutters = r.chance(0.4f) ? 1 : 0;
			f.shutter = hex(0x4a6a72);
			f.surround = manner == 0 ? 1 : 0;
			break;
		}
		case 5: {
			static const uint32_t walls[] = { 0xe8c878, 0x9ab4c0, 0xd88a70, 0xf0ece0, 0x9ab89a, 0xc86a5a, 0x7a94a8, 0xe4b8a8 };
			f.wall = Paint(r.chance(0.7f) ? RENDER : BRICK_PAINTED, hex(r.pick(walls), g));
			f.trim = Paint(PLAIN, hex(0xf2f0ea), GLOSS);
			f.surround = r.chance(0.5f) ? 1 : 3;
			break;
		}
		default: {
			static const uint8_t bricks[] = { BRICK_RED, BRICK_OLD, BRICK_YELLOW, BRICK_BROWN };
			if (manner == 0) {
				f.wall = r.chance(0.6f) ? Paint(ASHLAR, Color(0.5f * g, 0.5f * g, 0.5f * g)) : Paint(SANDSTONE, Color(0.52f * g, 0.5f * g, 0.46f * g));
			} else {
				f.wall = Paint(r.pick(bricks), Color(0.5f * g, 0.5f * g, 0.5f * g));
				if (f.wall.layer == BRICK_BROWN) {
					f.wall.tint = Color(0.72f * g, 0.7f * g, 0.66f * g);
				}
			}
			f.trim = Paint(CONCRETE, hex(0xd8d0be));
			break;
		}
	}
	return f;
}

static const std::vector<Vector2> CORNICE = { Vector2(0, 0), Vector2(0.08f, 0.04f), Vector2(0.1f, 0.18f), Vector2(0.3f, 0.26f), Vector2(0.42f, 0.32f), Vector2(0.46f, 0.46f), Vector2(0, 0.54f) };
static const std::vector<Vector2> COURSE = { Vector2(0, 0), Vector2(0.09f, 0.03f), Vector2(0.09f, 0.2f), Vector2(0, 0.25f) };

// Edges along the open sides only: with neighbours there is nothing to go round.
static void trim_round(Site &s, float u0, float n0, float u1, float n1, float v, const std::vector<Vector2> &profile, const Paint &pt) {
	if (s.lod > 1) {
		return;
	}
	Keep keep_104(s, false);
	std::vector<Vector2> p;
	if (!s.left) {
		p.push_back(Vector2(u0, n0));
	}
	p.push_back(Vector2(u0, n1));
	p.push_back(Vector2(u1, n1));
	if (!s.right) {
		p.push_back(Vector2(u1, n0));
	}
	if (s.lod == 1) {
		// Enough to catch the light: one slope.
		s.m.moulding(s.f, p, false, v, { profile.front(), Vector2(profile[profile.size() - 2].x, profile[profile.size() - 2].y), profile.back() }, pt);
		return;
	}
	s.m.moulding(s.f, p, false, v, profile, pt);
}

static void back_yard(Site &s, float n0) {
	float back = -s.d * 0.5f;
	if (n0 - back < 0.6f) {
		return;
	}
	s.ground(s.f, -s.w * 0.5f, back, s.w * 0.5f, n0, 0.02f, Paint(YARD, hex(0x9a9890)));
	if (s.near() && n0 - back > 3.0f) {
		Keep keep(s, true);
		for (int k = 0; k < 3; k++) {
			s.prop(P_WHEELIE, s.f.at(-s.w * 0.5f + 1.0f + 0.75f * k, 0.02f, n0 - 0.5f), yaw_of(-s.f.n));
		}
		// Bigger bins on wheels.
		for (int k = 0; k < 1 + s.rng.i(2); k++) {
			float u = s.w * 0.5f - 1.4f - 1.7f * k;
			if (u < 0.0f) {
				break;
			}
			Paint p(PLAIN, hex(k ? 0x2a4a6a : 0x2c4a38), GLOSS);
			s.m.box(s.f, u - 0.68f, 0.15f, n0 - 1.2f, u + 0.68f, 1.2f, n0 - 0.2f, p, OPEN, 0.7f, 1.0f);
			s.m.box(s.f, u - 0.72f, 1.2f, n0 - 1.24f, u + 0.72f, 1.32f, n0 - 0.16f, p.shaded(1.4f), ALL);
			s.solid_box(s.f, u - 0.68f, 0, n0 - 1.2f, u + 0.68f, 1.3f, n0 - 0.2f);
		}
	}
	if (s.d > 20.0f && s.lod < 2) {
		Keep keep(s, false);
		Paint cope;
		Paint wall = garden_wall_of(s, cope);
		low_wall(s, s.f, -s.w * 0.5f, back, s.w * 0.5f, back + 0.25f, 2.1f, wall, cope);
	}
}

// Upper floors, roof and trims shared by everything that stands on a street.
struct Block {
	float u0, n0, u1, n1;
	float ground = 3.9f, storey = 3.25f;
	int floors = 3; // above the ground floor
	float bay = 2.6f;
};

// A tall strip of glass with the stairs behind it, standing a little out of the front and above the roof.
void stair_shaft(Site &s, const Frame &L, float u, float n0, float n1, float v0, float top, const Paint &wall_paint) {
	const float half = 1.5f, out = 0.45f, deep = std::fmin(5.0f, n1 - n0 - 0.5f);
	Frame w = L.moved(u - half, 0, n1 + out);
	s.m.box(L, u - half, v0, n1 - deep, u + half, top, n1 + out, wall_paint, SIDES | TOP | BOTTOM);
	Facade g;
	g.win = W_CURTAIN_DARK;
	g.wall = Paint(PLAIN, hex(0x3c4248), METAL);
	g.sill = false;
	int near = s.lod;
	s.lod = std::max(near, 1);
	int floors = std::max(1, (int)((top - 0.8f - v0) / 3.1f));
	wall(s, w.moved(0.35f, 0, 0.02f), half * 2 - 0.7f, v0 + 0.2f, floors, (top - 0.8f - v0) / floors, 1.15f, g);
	s.lod = near;
}

static float upper(Site &s, const Block &b, const Facade &f, int manner, bool balconies) {
	const Frame &L = s.f;
	Rng &r = s.rng;
	float top = b.ground + b.floors * b.storey + 0.3f;
	float w = b.u1 - b.u0, d = b.n1 - b.n0;
	int near = s.lod;
	Frame front = side_of(L, b.u0, b.n0, b.u1, b.n1, 0);
	if (b.floors > 0) {
		wall(s, front, w, b.ground, b.floors, b.storey, b.bay, f);
	}
	s.m.panel(front, 0, top - 0.3f, w, top, f.wall);
	for (int k = 1; k < 4; k++) {
		bool joined = (k == 1 && s.right) || (k == 3 && s.left);
		s.lod = k == 2 ? std::max(near, 1) : near;
		Facade g = f;
		g.shutters = 0;
		g.surround = 0;
		g.flowers = 0;
		if (g.win == W_FRENCH || g.win == W_SASH) {
			g.win = W_SASH_SMALL;
		}
		if (manner != 2 && f.wall.layer != RENDER && f.wall.layer != RENDER_ROUGH && k != 0 && f.wall.layer >= SANDSTONE) {
			g.wall = Paint(BRICK_OLD, Color(0.52f, 0.5f, 0.48f)); // stone is only for the street
		}
		if (joined && k != 2 && f.wall.layer == PLAIN) {
			g.wall = Paint(CONCRETE, hex(0xb4b2ac)); // metal and glass are only for what shows
		}
		Frame q = side_of(L, b.u0, b.n0, b.u1, b.n1, k);
		float len = k % 2 ? d : w;
		if (!joined && k != 2 && manner != 2) {
			open_side(s, q, len, 0.0f, b.ground, b.floors, b.storey, g, k);
		} else {
			if (!joined && k != 2) {
				service_side(s, q, len, b.ground, g.wall, k);
			} else {
				wall(s, q, len, 0.0f, 1, b.ground, 3.4f, g, 0.5f, k != 2);
			}
			wall(s, q, len, b.ground, b.floors, b.storey, 3.4f, g, 0.0f, joined);
			if (joined && k != 2) {
				party_wall(s, q, len, b.ground, top, g, k);
			}
		}
		s.m.panel(q, 0, top - 0.3f, len, top, g.wall);
	}
	s.lod = near;
	if (balconies && b.floors > 1 && s.lod < 2) {
		Keep keep(s, false);
		int n = std::max(1, (int)std::floor(w / b.bay));
		float margin = std::fmin((w - n * b.bay) * 0.5f, 0.6f), bay = (w - margin * 2.0f) / n;
		bool all = r.chance(0.3f);
		int kind = manner == 2 ? R_GLASS : s.style == 2 ? R_TIMBER : R_WROUGHT;
		Color c = manner == 2 ? hex(0x3a3e42) : s.style == 2 ? hex(0x5a3c26) : hex(0x181c1e);
		for (int j = 0; j < b.floors; j++) {
			if (!all && j != 0 && j != b.floors - 1) {
				continue;
			}
			float v = b.ground + j * b.storey + 0.03f;
			if (j == 0 && r.chance(0.5f)) {
				balcony(s, front, margin, w - margin, v, 0.6f, kind, f.trim, c);
				continue;
			}
			for (int i = 0; i < n; i++) {
				float u = margin + bay * (i + 0.5f);
				balcony(s, front, u - bay * 0.38f, u + bay * 0.38f, v, 0.5f, kind, f.trim, c);
			}
		}
	}
	// Corner stones and mouldings.
	if (manner == 0) {
		trim_round(s, b.u0, b.n0, b.u1, b.n1, b.ground - 0.05f, COURSE, f.trim);
		trim_round(s, b.u0, b.n0, b.u1, b.n1, top - 0.45f, CORNICE, f.trim);
		if (s.near() && b.floors > 0) {
			Keep keep(s, true);
			for (int e = 0; e < 2; e++) {
				for (float v = b.ground + 0.25f; v < top - 0.9f; v += 0.62f) {
					float len = (int)((v - b.ground) / 0.62f) % 2 ? 0.34f : 0.5f;
					float a = e ? w - len : 0.0f;
					s.m.box(front, a, v, 0, a + len, v + 0.56f, 0.03f, f.trim, OPEN | BOTTOM);
				}
			}
		}
	} else if (manner == 1) {
		trim_round(s, b.u0, b.n0, b.u1, b.n1, top - 0.3f, { Vector2(0, 0), Vector2(0.1f, 0.06f), Vector2(0.18f, 0.2f), Vector2(0.18f, 0.32f), Vector2(0, 0.36f) }, f.trim);
	}
	s.solid_box(L, b.u0, 0, b.n0, b.u1, top, b.n1);
	// Down the front: a pipe.
	if (s.near() && manner != 2) {
		Keep keep(s, true);
		s.m.rod(front.at(0.1f, 0.1f, 0.09f), front.at(0.1f, top - 0.4f, 0.09f), 0.05f, 0.05f, 6, Paint(PLAIN, hex(0x2a2c2c), GLOSS));
	}
	// A turret at a corner nobody has built against.
	bool cornered = manner != 2 && b.floors > 1 && w > 7.0f && !(s.left && s.right) && r.chance(s.old_quarter() ? 0.6f : s.middle() ? 0.45f : 0.12f);
	float side = s.left ? 1.0f : s.right ? -1.0f : r.chance(0.5f) ? 1.0f : -1.0f;
	int cap = s.style == 2 ? 2 : s.style == 1 || s.style == 3 ? 1 : r.i(2);
	Paint skin = r.chance(0.5f) ? Paint(SEAM, hex(0x6a9a86)) : Paint(SLATE, Color(0.58f, 0.66f, 0.82f));
	if (cornered) {
		float size = std::fmin(1.7f, w * 0.17f);
		float u = side > 0.0f ? b.u1 - size * 0.4f : b.u0 + size * 0.4f;
		turret(s, L, u, b.n1 - size * 0.4f, size, b.ground + 0.45f, top, b.floors, b.storey, f, cap, skin);
	}
	if (manner == 2) {
		bool shaft = b.floors > 1 && w > 9.0f && r.chance(0.35f);
		bool back = b.floors > 1 && r.chance(0.55f);
		int more = 1 + r.i(s.district == 3 ? 3 : 2);
		float at = (r.chance(0.5f) ? 1.0f : -1.0f) * (w * 0.5f - 2.2f);
		if (shaft) {
			stair_shaft(s, L, (b.u0 + b.u1) * 0.5f + at, b.n0, b.n1, b.ground, top + (back ? more * 3.1f + 0.6f : 2.9f), r.chance(0.5f) ? f.wall : Paint(BRICK_BROWN, Color(0.6f, 0.56f, 0.52f)));
		}
		if (back) {
			flat_roof(s, L, b.u0, b.n0, b.u1, b.n1, top, 0.75f, f.wall, f.trim, Paint(BLOCKS, Color(0.5f, 0.48f, 0.46f)));
			float high = set_back(s, L, b.u0, b.n0, b.u1, b.n1, top, more, f, s.left, s.right);
			roof_plant(s, L, b.u0 + 1.8f, b.n0 + 1.0f, b.u1 - 1.8f, b.n1 - 3.0f, high, 0);
			return high;
		}
	}
	// Roof.
	if (manner == 2 || s.style == 3 || r.chance(manner == 0 ? 0.3f : 0.4f)) {
		Paint cope = manner == 2 ? f.trim : Paint(CONCRETE, hex(0xc8c2b4));
		flat_roof(s, L, b.u0, b.n0, b.u1, b.n1, top, r.f(0.6f, 1.1f), f.wall, cope, s.style == 3 ? Paint(YARD, hex(0xccbc9c)) : r.chance(0.5f) ? Paint(FELT) : Paint(GRAVEL, Color(0.45f, 0.45f, 0.45f)));
		roof_plant(s, L, b.u0 + 0.5f, b.n0 + 0.5f, b.u1 - 0.5f, b.n1 - 0.5f, top + 0.02f, s.style == 3 ? 2 : manner == 2 ? 0 : 1);
		return top;
	}
	Roof roof;
	home_look(s, roof, true);
	roof.eave = 0.3f;
	roof.verge = s.left || s.right ? 0.0f : 0.15f;
	if (roof.top.layer == SEAM && s.style != 4) {
		roof.top = Paint(SLATE, Color(0.58f, 0.66f, 0.82f));
	}
	if (r.chance(manner == 0 ? 0.65f : 0.35f) && s.style != 1) {
		roof.top = r.chance(0.7f) ? Paint(SLATE, Color(0.58f, 0.66f, 0.82f)) : Paint(SEAM, hex(0x6a7e78));
		mansard_roof(s, L, b.u0, b.n0, b.u1, b.n1, top, roof, 2.7f, f, !s.left && !s.right);
		return top + 2.7f;
	}
	roof.pitch = std::fmin(roof.pitch, 0.75f);
	bool gabled = r.chance(s.old_quarter() ? 0.7f : 0.35f) && !cornered;
	if (gabled) {
		static const int kinds[6][2] = { { 2, 0 }, { 1, 2 }, { 2, 2 }, { 1, 1 }, { 0, 2 }, { 0, 1 } };
		int kind = kinds[s.style % 6][r.i(2)];
		int n = w > 11.0f ? 2 : 1;
		float wide = std::fmin(w / n - 0.3f, 7.0f);
		for (int k = 0; k < n; k++) {
			street_gable(s, L, b.u0 + w * (k + 0.5f) / n, wide, b.n1 + 0.02f, d * 0.5f, top, f, roof, kind);
		}
	}
	float ridge = gable_roof(s, L, b.u0, b.n0, b.u1, b.n1, top, true, roof, f.wall);
	for (int k = 1; k < 4; k += 2) {
		if (!(k == 1 ? s.right : s.left)) {
			gable_end(s, side_of(L, b.u0, b.n0, b.u1, b.n1, k), d, top, ridge, f, k);
		}
	}
	if (s.lod < 2) {
		Keep keep(s, false);
		float nm = (b.n0 + b.n1) * 0.5f;
		chimney(s, L, b.u1 - 0.4f, nm + 0.8f, top + 1.0f, ridge + 0.8f, f.wall.layer <= BRICK_BROWN ? f.wall : Paint(BRICK_OLD), 3 + r.i(3), false);
		if (!gabled && roof.pitch > 0.55f && r.chance(0.6f)) {
			int n = std::max(1, (int)(w / 3.4f));
			for (int k = 0; k < n; k++) {
				dormer(s, L, b.u0 + w * (k + 0.5f) / n, top + 1.1f * roof.pitch, b.n1 - 0.85f, b.n1 - 3.4f, roof, f, 0.7f);
			}
		}
		aerial(s, L.at(b.u1 - 0.4f, ridge + 0.7f, nm + 0.8f), 1.7f, 0);
	}
	return ridge;
}

// Kinds of shop by what is inside: see tools/art/build_interiors.py.
enum { IN_CAFE, IN_CLOTHES, IN_BOOKS, IN_GROCER, IN_BARBER, IN_PHONES, IN_CHEMIST, IN_MEALS, IN_BAR, IN_FLOWERS, IN_HOME, IN_BIKES, IN_MARKET, IN_NEWS, IN_LOBBY, IN_HALL };

static Shopfront shop_of(Site &s, int inside, int manner, float height) {
	Shopfront p;
	Rng &r = s.rng;
	p.inside = inside;
	p.sign = inside * 4 + r.i(4);
	static const uint32_t paints[] = { 0x1c3028, 0x1f2f45, 0x4a1c1e, 0x202224, 0xd8d0bc, 0x5a7068, 0x7a5a2a, 0x3a2a3a, 0x8aa0a4, 0xe8e6de, 0x204a50 };
	p.paint = hex(r.pick(paints));
	p.look = manner == 2 ? 2 : r.chance(0.6f) ? 0 : 1;
	p.awning = inside == IN_CAFE || inside == IN_GROCER || inside == IN_FLOWERS ? r.chance(0.75f) : r.chance(0.25f);
	p.cloth = cloth_colour(r);
	p.height = height;
	p.door_left = r.chance(0.5f);
	return p;
}

// Things a shop puts out on the pavement.
static void shop_front_things(Site &s, const Frame &w, float u0, float u1, int inside) {
	if (!s.near()) {
		return;
	}
	Keep keep_312(s, true);
	Rng &r = s.rng;
	float len = u1 - u0;
	switch (inside) {
		case IN_CAFE: case IN_MEALS: case IN_BAR: {
			int n = (int)(len / 2.1f);
			for (int k = 0; k < n; k++) {
				float u = u0 + len * (k + 0.5f) / n;
				s.prop(P_TABLE, w.at(u, 0.02f, 1.0f), 0.0f);
				s.prop(P_CHAIR, w.at(u - 0.6f, 0.02f, 1.0f), yaw_of(w.r));
				s.prop(P_CHAIR, w.at(u + 0.6f, 0.02f, 1.0f), yaw_of(-w.r));
				if (inside != IN_CAFE && k % 2 == 0) {
					s.prop(P_PARASOL, w.at(u + 1.0f, 0.02f, 1.0f), 0.0f);
				}
			}
			s.prop(P_BOARD, w.at(u1 - 0.5f, 0.02f, 1.7f), yaw_of(w.n) + 0.4f);
			break;
		}
		case IN_GROCER: case IN_FLOWERS:
			for (float u = u0 + 0.6f; u < u1 - 0.5f; u += 0.72f) {
				if (r.chance(0.7f)) {
					s.prop(inside == IN_GROCER ? P_CRATE : P_POT, w.at(u, 0.02f, 0.45f), yaw_of(w.n));
				}
			}
			break;
		case IN_BOOKS: case IN_HOME: case IN_BARBER:
			if (r.chance(0.6f)) {
				s.prop(P_BOARD, w.at(u0 + 0.6f, 0.02f, 0.9f), yaw_of(w.n) - 0.3f);
			}
			break;
		case IN_NEWS:
			s.prop(P_NEWS, w.at(u0 + 0.5f, 0.02f, 0.5f), yaw_of(w.n));
			break;
		case IN_BIKES:
			for (int k = 0; k < 3; k++) {
				s.prop(P_BICYCLE, w.at(u0 + 0.8f + 0.55f * k, 0.02f, 0.9f), yaw_of(w.n) + 0.2f);
			}
			break;
	}
}

// Small sign that sticks out over the pavement, and flagpoles, clocks and the like.
static void hanging_sign(Site &s, const Frame &w, float u, float v, int number) {
	if (!s.near()) {
		return;
	}
	Keep keep_358(s, true);
	Paint arm(PLAIN, hex(0x181818), METAL);
	s.m.box(w, u - 0.015f, v + 0.5f, 0, u + 0.015f, v + 0.53f, 0.95f, arm, ALL);
	s.m.box(w, u - 0.03f, v, 0.12f, u + 0.03f, v + 0.45f, 0.92f, Paint(PLAIN, hex(0x24302c), GLOSS), ALL);
	// The shop's name on both sides.
	Frame a{ w.at(u, 0, 0.14f), w.n, w.up, -w.r }, b{ w.at(u, 0, 0.9f), -w.n, w.up, w.r };
	sign(s, a, 0, v + 0.12f, 0.76f, v + 0.33f, 0.035f, number);
	sign(s, b, 0, v + 0.12f, 0.76f, v + 0.33f, 0.035f, number);
}

static void side_door(Site &s, const Frame &w, float u0, float u1, float height, const Facade &f, Color c) {
	// The way up to the homes over a shop.
	std::vector<Item> items;
	Item it;
	it.at = (u0 + u1) * 0.5f;
	it.door = D_PANEL;
	it.c = c;
	it.w = 0.95f;
	it.fan = 0.45f;
	items.push_back(it);
	storey(s, w, u0, u1, 0.0f, height, f, items);
	by_the_door(s, w, it.at, true);
}

void build_shop(Site &s) {
	Rng &r = s.rng;
	int manner = 0;
	Facade f = city_look(s, manner);
	Block b;
	b.ground = r.f(3.7f, 4.1f);
	b.storey = manner == 2 ? 3.1f : r.f(3.0f, 3.4f);
	b.floors = s.old_quarter() ? 1 + r.i(3) : s.district == 3 ? 2 + r.i(s.w > 9.0f ? 5 : 3) : 1 + r.i(s.w > 9.0f ? 4 : 3);
	b.bay = manner == 2 ? 3.1f : r.f(2.4f, 2.8f);
	float d = std::fmin(r.f(11.0f, 14.0f), s.d - 0.5f);
	b.u0 = -s.w * 0.5f;
	b.u1 = s.w * 0.5f;
	b.n1 = s.d * 0.5f - 0.25f;
	b.n0 = b.n1 - d;
	s.face = b.n1;
	Frame front = side_of(s.f, b.u0, b.n0, b.u1, b.n1, 0);
	int homes = b.floors > 0 && s.w > 6.5f ? 1 : 0;
	float door_w = homes ? 1.5f : 0.0f;
	float room = s.w - door_w;
	int n = std::max(1, (int)std::round(room / r.f(5.5f, 8.0f)));
	float part = room / n;
	s.m.panel(front, 0, -0.5f, s.w, 0.05f, f.trim.shaded(0.7f), 0.03f, 0.6f, 0.7f);
	bool door_first = r.chance(0.5f);
	float at = door_first ? door_w : 0.0f;
	if (homes) {
		float u = door_first ? 0.0f : room;
		side_door(s, front, u, u + door_w, b.ground, f, door_colour(r));
	}
	static const uint8_t common[] = { IN_CAFE, IN_CLOTHES, IN_BOOKS, IN_GROCER, IN_BARBER, IN_PHONES, IN_CHEMIST, IN_MEALS, IN_BAR, IN_FLOWERS, IN_HOME, IN_BIKES, IN_NEWS, IN_CAFE, IN_CLOTHES };
	for (int k = 0; k < n; k++) {
		int inside = part > 9.0f && r.chance(0.5f) ? (int)IN_MARKET : r.pick(common);
		Shopfront p = shop_of(s, inside, manner, b.ground - 0.12f);
		float u0 = at + part * k, u1 = u0 + part;
		float pier = 0.22f;
		// Stone between one shop and the next.
		s.m.box(front, u0, 0, 0, u0 + pier * 0.5f, b.ground, 0.06f, f.trim.layer == PLAIN ? f.wall : f.trim, FRONT | RIGHT | LEFT, 0.75f, 1.0f);
		s.m.box(front, u1 - pier * 0.5f, 0, 0, u1, b.ground, 0.06f, f.trim.layer == PLAIN ? f.wall : f.trim, FRONT | RIGHT | LEFT, 0.75f, 1.0f);
		s.m.panel(front, u0, p.height, u1, b.ground, f.wall);
		shopfront(s, front, u0 + pier * 0.5f, u1 - pier * 0.5f, p, f.wall);
		shop_front_things(s, front, u0 + 0.3f, u1 - 0.3f, inside);
		if (r.chance(0.6f)) {
			hanging_sign(s, front, u0 + 0.25f, b.ground + 0.3f, p.sign);
		}
		s.light(front.at((u0 + u1) * 0.5f, 2.6f, 1.6f), Color(1.0f, 0.84f, 0.62f), 7.0f);
	}
	if (s.near()) {
		Keep keep(s, true);
		// A hatch for deliveries to the cellar, and a pipe at the other end of the front.
		if (r.chance(0.4f)) {
			float u = r.f(1.2f, std::fmax(1.3f, s.w - 1.6f));
			for (float k : { -0.5f, 0.02f }) {
				s.m.box(front, u + k, 0.0f, 0.2f, u + k + 0.48f, 0.035f, 0.95f, Paint(SHUTTER, hex(0x4c4e4c), METAL), OPEN);
			}
		}
		if (manner != 2) {
			s.m.rod(front.at(s.w - 0.1f, 0.1f, 0.12f), front.at(s.w - 0.1f, b.ground + b.floors * b.storey, 0.12f), 0.045f, 0.045f, 6, Paint(PLAIN, hex(0x2a2c2c), GLOSS));
		}
	}
	upper(s, b, f, manner, manner == 2 ? r.chance(0.4f) : s.style == 1 || s.style == 3 ? r.chance(0.7f) : r.chance(0.3f));
	if (r.chance(0.05f) && s.near()) {
		Keep keep(s, true);
		scaffolding(s, front, s.w, b.ground + b.floors * b.storey);
	}
	back_yard(s, b.n0);
}

void build_cafe(Site &s) {
	Rng &r = s.rng;
	int manner = 1;
	Facade f = city_look(s, manner);
	Block b;
	b.ground = 3.6f;
	b.storey = 2.9f;
	b.floors = r.i(2);
	float d = std::fmin(10.0f, s.d * 0.6f);
	float w = std::fmin(s.w - 1.0f, 14.0f);
	b.u0 = -w * 0.5f;
	b.u1 = w * 0.5f;
	b.n1 = s.d * 0.5f - std::fmin(5.0f, (s.d - d) * 0.6f);
	b.n0 = b.n1 - d;
	s.face = b.n1;
	Frame front = side_of(s.f, b.u0, b.n0, b.u1, b.n1, 0);
	Shopfront p = shop_of(s, s.seed & 4 ? IN_MEALS : IN_CAFE, manner == 2 ? 2 : 0, b.ground - 0.1f);
	p.sign = p.inside * 4 + (s.seed & 3); // the name on the map too: see Places.SIGNS
	p.awning = true;
	s.m.panel(front, 0, p.height, w, b.ground, f.wall);
	shopfront(s, front, 0.12f, w - 0.12f, p, f.wall);
	s.m.panel(front, 0, 0, 0.12f, b.ground, f.wall);
	s.m.panel(front, w - 0.12f, 0, w, b.ground, f.wall);
	upper(s, b, f, manner, false);
	// A terrace with tables, planters round it.
	float street = s.d * 0.5f;
	s.paving(-s.w * 0.5f, b.n1, s.w * 0.5f, street, 0.02f, paving_of(s));
	if (s.lod < 2) {
		Keep keep(s, false);
		float n = street - 0.6f;
		for (float u = -s.w * 0.5f + 1.2f; u < s.w * 0.5f - 1.0f; u += 2.6f) {
			if (std::fabs(u) > 1.6f) {
				planter(s, s.f.moved(u, 0.02f, n), 1.8f, 0.5f, 0.55f, Paint(BOARDS, hex(0x6a4a34)));
			}
		}
	}
	if (s.near()) {
		Keep keep(s, true);
		int rows = std::max(1, (int)((street - b.n1 - 1.4f) / 1.9f));
		for (int j = 0; j < rows; j++) {
			for (float u = b.u0 + 1.0f; u < b.u1 - 0.8f; u += 2.3f) {
				if (std::fabs(u) < 0.9f) {
					continue;
				}
				float n = b.n1 + 1.3f + 1.9f * j;
				s.prop(P_TABLE, s.f.at(u, 0.02f, n), 0);
				s.prop(P_CHAIR, s.f.at(u - 0.6f, 0.02f, n), yaw_of(s.f.r));
				s.prop(P_CHAIR, s.f.at(u + 0.6f, 0.02f, n), yaw_of(-s.f.r));
				if (r.chance(0.5f)) {
					s.prop(P_PARASOL, s.f.at(u + 1.1f, 0.02f, n), 0);
				}
			}
		}
		s.prop(P_BOARD, s.f.at(1.5f, 0.02f, street - 0.5f), yaw_of(s.f.n));
	}
	s.light(front.at(w * 0.5f, 2.6f, 2.0f), Color(1.0f, 0.82f, 0.58f), 9.0f);
	back_yard(s, b.n0);
}

void build_office(Site &s) {
	Rng &r = s.rng;
	int manner = 0;
	Facade f = city_look(s, manner);
	Block b;
	b.ground = r.f(4.2f, 4.8f);
	b.storey = manner == 2 ? 3.7f : 3.6f;
	b.floors = 3 + r.i(s.old_quarter() ? 2 : manner == 2 ? (s.district == 3 ? 8 : 6) : 3);
	b.bay = manner == 2 ? 3.0f : 2.9f;
	float d = std::fmin(r.f(14.0f, 20.0f), s.d - 0.5f);
	b.u0 = -s.w * 0.5f + (s.left || s.w < 14.0f ? 0.0f : 0.8f);
	b.u1 = s.w * 0.5f - (s.right || s.w < 14.0f ? 0.0f : 0.8f);
	b.n1 = s.d * 0.5f - (manner == 2 && s.d > 24.0f ? 2.5f : 0.3f);
	b.n0 = b.n1 - d;
	float w = b.u1 - b.u0;
	bool glassy = manner == 2 && r.chance(0.45f);
	if (glassy) {
		f.win = r.chance(0.5f) ? W_CURTAIN : W_CURTAIN_DARK;
		f.wall = Paint(PLAIN, f.win == W_CURTAIN ? hex(0xa8b0b4) : hex(0x30363c), METAL);
		b.bay = 1.5f;
	} else if (manner == 2) {
		f.win = r.chance(0.5f) ? W_RIBBON : W_PUNCHED;
	}
	s.face = b.n1;
	Frame front = side_of(s.f, b.u0, b.n0, b.u1, b.n1, 0);
	// Ground floor: a hall behind glass, between columns.
	s.m.panel(front, 0, -0.5f, w, 0.02f, Paint(GRANITE, hex(0x6a6c6c)), 0, 0.6f, 0.7f);
	Color stone = hex(0x8a8c8c);
	if (manner == 2) {
		Shopfront p;
		p.inside = IN_LOBBY;
		p.sign = 108 + r.i(4);
		p.look = 2;
		p.paint = hex(0x3a3e42);
		p.height = b.ground - 0.05f;
		shopfront(s, front, 0.4f, w - 0.4f, p, f.wall);
		s.m.panel(front, 0, 0, 0.4f, b.ground, f.wall, 0, 0.7f, 1);
		s.m.panel(front, w - 0.4f, 0, w, b.ground, f.wall, 0, 0.7f, 1);
		s.m.panel(front, 0.4f, p.height, w - 0.4f, b.ground, f.wall);
		int cols = std::max(2, (int)(w / 5.5f));
		for (int k = 0; k <= cols; k++) {
			float u = 0.4f + (w - 0.8f) * k / cols;
			s.m.box(front, u - 0.22f, 0, 0, u + 0.22f, b.ground, 0.35f, Paint(STONE_PANEL, stone), FRONT | LEFT | RIGHT, 0.75f, 1.0f);
		}
	} else {
		std::vector<Item> items;
		Item way;
		way.at = w * 0.5f;
		way.door = D_GRAND;
		way.w = 1.7f;
		way.h = 2.5f;
		way.fan = 0.7f;
		way.c = hex(0x3a2418);
		items.push_back(way);
		int n = std::max(1, (int)((w * 0.5f - 1.6f) / b.bay));
		for (int k = 0; k < n; k++) {
			for (int g = 0; g < 2; g++) {
				Item it;
				float off = 1.6f + (w * 0.5f - 1.6f) * (k + 0.5f) / n;
				it.at = w * 0.5f + (g ? off : -off);
				it.win = W_SASH;
				items.push_back(it);
			}
		}
		Facade low = f;
		low.wall = manner == 0 ? Paint(ASHLAR, Color(0.42f, 0.42f, 0.42f)) : f.wall;
		low.shutters = 0;
		storey(s, front, 0, w, 0, b.ground, low, items);
		// A porch of two columns.
		if (s.lod < 2) {
			Keep keep(s, false);
			float c = w * 0.5f;
			Paint col(RENDER, hex(0xe2dac8));
			for (float u : { c - 1.35f, c + 1.35f }) {
				s.m.lathe(front.at(u, 0, 0.55f), { Vector2(0.26f, 0), Vector2(0.26f, 0.18f), Vector2(0.19f, 0.26f), Vector2(0.165f, 3.3f), Vector2(0.25f, 3.42f), Vector2(0.25f, 3.52f) }, s.lod ? 6 : 14, col);
				s.solid_box(front, u - 0.2f, 0, 0.35f, u + 0.2f, 3.5f, 0.75f);
			}
			s.m.box(front, c - 1.7f, 3.5f, 0, c + 1.7f, 3.95f, 0.85f, col, ALL);
			sign(s, front, c - 1.5f, 3.56f, c + 1.5f, 3.9f, 0.86f, 108 + r.i(4));
		}
	}
	s.light(front.at(w * 0.5f, 3.2f, 1.6f), Color(1.0f, 0.93f, 0.82f), 9.0f);
	if (manner == 2 && s.lod < 2) {
		Keep keep(s, false);
		// A roof of glass over the way in.
		float c = w * 0.5f, half = std::fmin(3.0f, w * 0.3f), out = 1.4f;
		s.m.box(front, c - half, 3.05f, 0, c + half, 3.2f, out, Paint(PLAIN, hex(0x30363a), METAL), ALL);
	}
	upper(s, b, f, manner, false);
	float street = s.d * 0.5f;
	if (street - b.n1 > 1.0f) {
		s.paving(-s.w * 0.5f, b.n1, s.w * 0.5f, street, 0.02f, Paint(STONE_PANEL, hex(0xa8a8a2)));
		for (float u : { -s.w * 0.32f, s.w * 0.32f }) {
			planter(s, s.f.moved(u, 0.02f, street - 1.2f), 3.0f, 0.9f, 0.5f, Paint(GRANITE, hex(0x7a7c7c)));
		}
	}
	back_yard(s, b.n0);
}

void build_tower(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	float side = std::fmin(s.w, s.d);
	float base = std::fmin(side - 3.0f, 40.0f);
	base = std::fmax(base, side * 0.75f);
	float bw = std::fmin(s.w - 3.0f, base * 1.25f), bd = std::fmin(s.d - 3.0f, base);
	float storey_h = 3.9f;
	int floors = 18 + r.i(26);
	floors = std::max(9, std::min(floors, (int)(std::fmin(bw, bd) * 5.5f / storey_h))); // never a needle
	// 0 plain shaft, 1 set back twice, 2 slab with a core, 3 stacked and shifted, 4 eight-sided, 5 round, 6 many steps
	int shape = r.i(7);
	Facade f;
	bool dark = r.chance(0.45f);
	bool stone = r.chance(shape == 6 ? 0.85f : 0.28f);
	int head = r.i(6); // see crown()
	if (stone && head < 3) {
		head += 2;
	}
	static const uint32_t metals[] = { 0x9aa4aa, 0x6a7278, 0xb0a894, 0x4a5258 };
	f.win = stone ? W_PUNCHED : dark ? W_CURTAIN_DARK : W_CURTAIN;
	f.wall = stone ? Paint(STONE_PANEL, r.chance(0.5f) ? hex(0xc8bca4) : hex(0x9a9a98)) : Paint(PLAIN, dark ? hex(0x2a3036) : hex(r.pick(metals)), METAL);
	f.trim = Paint(PLAIN, hex(0x40464a), METAL);
	f.frame = F_DARK;
	f.sill = false;
	float bay = stone ? 3.2f : 1.6f;
	// The foot: a glass hall, wider than the tower.
	float podium = 6.4f;
	float pu = bw * 0.5f, pn1 = s.d * 0.5f - 2.0f, pn0 = std::fmax(pn1 - bd, -s.d * 0.5f + 0.5f);
	s.face = pn1;
	Frame front = side_of(L, -pu, pn0, pu, pn1, 0);
	Shopfront p;
	p.inside = IN_LOBBY;
	p.sign = 108 + r.i(4);
	p.look = 2;
	p.paint = hex(0x2c3034);
	p.height = podium - 0.6f;
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, -pu, pn0, pu, pn1, k);
		float len = k % 2 ? pn1 - pn0 : pu * 2.0f;
		m.panel(q, 0, -0.5f, len, 0.02f, Paint(GRANITE, hex(0x505254)));
		if (k == 0) {
			shopfront(s, q, 0, len, p, f.wall);
		} else {
			Facade g = f;
			g.win = W_CURTAIN_DARK;
			wall(s, q, len, 0, 1, p.height, 1.8f, g);
			// The hall goes round the corners: whoever comes along a side street looks in as well.
			if (s.lod < 2 && len > 5.0f) {
				Paint hall(PLAIN);
				hall.mode = SHOP;
				hall.a = IN_LOBBY;
				float a = 0.4f, b = len - 0.4f, foot = 0.12f, top = p.height - 0.55f;
				m.quad(q.at(a, foot, 0.05f), q.at(b, foot, 0.05f), q.at(b, top, 0.05f), q.at(a, top, 0.05f), Vector2(a, foot), Vector2(b, foot), Vector2(b, top), Vector2(a, top), hall, 1.0f, 1.0f, Vector2(len, p.height));
				int posts = s.lod == 0 ? std::max(1, (int)(len / 2.4f)) : 0;
				for (int i = 1; i < posts; i++) {
					float u = a + (b - a) * i / posts;
					m.box(q, u - 0.03f, foot, 0.05f, u + 0.03f, top, 0.1f, f.trim, FRONT | LEFT | RIGHT);
				}
			}
		}
		m.panel(q, 0, p.height, len, podium, Paint(STONE_PANEL, hex(0x8a8e90)), 0.0f);
		int cols = std::max(2, (int)(len / 7.0f));
		for (int c = 0; c <= cols && s.lod < 2; c++) {
			float u = len * c / cols;
			m.box(q, u - 0.35f, 0, 0, u + 0.35f, podium, 0.5f, Paint(STONE_PANEL, hex(0xb0b0ac)), SIDES, 0.75f, 1.0f);
		}
	}
	m.deck(L, -pu, pn0, pu, pn1, podium, Paint(GRAVEL, Color(0.45f, 0.45f, 0.45f)));
	s.solid_box(L, -pu, 0, pn0, pu, podium, pn1);
	if (s.lod < 2) {
		Keep keep(s, false);
		m.box(front, pu - 4.0f, 4.3f, 0, pu + 4.0f, 4.55f, 3.2f, Paint(PLAIN, hex(0x3a3e42), METAL), ALL);
		s.light(front.at(pu, 4.2f, 2.0f), Color(1.0f, 0.95f, 0.88f), 14.0f);
	}
	// The shaft, in one piece or several.
	struct Part { float u0, n0, u1, n1; int from, to; };
	std::vector<Part> parts;
	float c = (pn0 + pn1) * 0.5f, hu = pu - 1.5f, hn = (pn1 - pn0) * 0.5f - 1.5f;
	if (shape == 1) {
		int a = (int)(floors * r.f(0.35f, 0.5f)), b = (int)(floors * r.f(0.7f, 0.82f));
		parts = { { -hu, c - hn, hu, c + hn, 0, a }, { -hu * 0.82f, c - hn * 0.82f, hu * 0.82f, c + hn * 0.82f, a, b }, { -hu * 0.62f, c - hn * 0.62f, hu * 0.62f, c + hn * 0.62f, b, floors } };
	} else if (shape == 6) {
		static const float IN[] = { 1.0f, 0.88f, 0.74f, 0.6f, 0.46f }, UPTO[] = { 0.0f, 0.38f, 0.58f, 0.75f, 0.89f, 1.0f };
		for (int k = 0; k < 5; k++) {
			parts.push_back({ -hu * IN[k], c - hn * IN[k], hu * IN[k], c + hn * IN[k], (int)(floors * UPTO[k]), (int)(floors * UPTO[k + 1]) });
		}
	} else if (shape == 4 || shape == 5) {
		float k = std::fmin(hu, hn) * 0.98f;
		int a = shape == 4 ? (int)(floors * r.f(0.55f, 0.8f)) : floors;
		parts.push_back({ -k, c - k, k, c + k, 0, a });
		if (a < floors) {
			parts.push_back({ -k * 0.74f, c - k * 0.74f, k * 0.74f, c + k * 0.74f, a, floors });
		}
	} else if (shape == 2) {
		float t = hu * 0.24f;
		parts = { { -hu, c - hn * 0.85f, -t * 0.0f - 0.0f, c + hn * 0.85f, 0, floors }, { 0.0f, c - hn, hu, c + hn, 0, (int)(floors * 0.86f) } };
	} else if (shape == 3) {
		int a = floors / 3, b = floors * 2 / 3;
		float k = hu * 0.14f;
		parts = { { -hu, c - hn, hu - k * 2, c + hn, 0, a }, { -hu + k * 2, c - hn, hu, c + hn - k, a, b }, { -hu + k * 0.5f, c - hn + k, hu - k * 1.5f, c + hn, b, floors } };
	} else {
		parts = { { -hu, c - hn, hu, c + hn, 0, floors } };
	}
	float top = podium;
	for (size_t i = 0; i < parts.size(); i++) {
		const Part &q = parts[i];
		float v0 = podium + q.from * storey_h, v1 = podium + q.to * storey_h;
		int near = s.lod;
		// Up high the bars are drawn by the shader: thousands of them would not be seen.
		s.lod = std::max(near, 1);
		if (shape == 4 || shape == 5) {
			const int sides = shape == 4 ? 8 : 16;
			const float turn = shape == 4 ? 0.0f : 0.19635f, rad = q.u1 / std::cos(3.14159265f / sides);
			round_walls(s, L, 0.0f, c, rad, sides, v0, q.to - q.from, storey_h, bay, f, turn);
			Paint fin = stone ? f.wall : f.trim;
			for (int j = q.from; j <= q.to && near < 2; j += 6) {
				float v = podium + j * storey_h;
				m.lathe(L.at(0, v - 0.25f, c), { Vector2(rad, 0), Vector2(rad + 0.2f, 0.02f), Vector2(rad + 0.2f, 0.48f), Vector2(rad, 0.5f) }, sides, fin, turn - 3.14159265f / sides, turn - 3.14159265f / sides + 6.2831853f);
			}
			s.lod = near;
			round_deck(s, L, 0.0f, c, rad, sides, v1, 1.3f, f.wall, Paint(GRAVEL, Color(0.42f, 0.42f, 0.42f)), turn);
			top = std::fmax(top, v1);
			s.solid_box(L, q.u0, v0, q.n0, q.u1, v1, q.n1);
			continue;
		}
		for (int k = 0; k < 4; k++) {
			Frame w = side_of(L, q.u0, q.n0, q.u1, q.n1, k);
			float len = k % 2 ? q.n1 - q.n0 : q.u1 - q.u0;
			wall(s, w, len, v0, q.to - q.from, storey_h, bay, f);
			if (near < 2) {
				// Fins or belts give the shaft an edge.
				Paint fin = stone ? f.wall : f.trim;
				if (!stone && (shape == 0 || shape == 2)) {
					int n = (int)(len / (near ? 6.4f : 3.2f));
					for (int j = 0; j <= n; j++) {
						float u = len * j / n;
						m.box(w, u - 0.07f, v0, 0, u + 0.07f, v1, 0.32f, fin, j == 0 || j == n ? SIDES : FRONT | LEFT | RIGHT);
					}
				}
				for (int j = q.from; j <= q.to; j += shape == 3 ? 1 : 6) {
					if (near && shape == 3 && j % 3) {
						continue;
					}
					float v = podium + j * storey_h;
					m.box(w, 0, v - 0.2f, 0, len, v + 0.2f, 0.16f, fin, OPEN | BOTTOM);
				}
			}
		}
		s.lod = near;
		if (shape == 3 && i > 0) {
			m.box(L, q.u0, v0, q.n0, q.u1, v1, q.n1, f.trim, BOTTOM); // it reaches out over the piece below
		}
		flat_roof(s, L, q.u0, q.n0, q.u1, q.n1, v1, 1.3f, f.wall, f.trim, Paint(GRAVEL, Color(0.42f, 0.42f, 0.42f)));
		top = std::fmax(top, v1);
		s.solid_box(L, q.u0, v0, q.n0, q.u1, v1, q.n1);
	}
	// The crown.
	const Part &last = shape == 2 ? parts[0] : parts.back();
	float cu = (last.u0 + last.u1) * 0.5f, cn = (last.n0 + last.n1) * 0.5f, k = 1.0f;
	if (shape == 4 || shape == 5) {
		k = 0.68f; // it stands inside the circle
		head = head == 1 || head == 2 ? 5 : head;
	}
	float hk = (last.u1 - last.u0) * 0.5f * k, nk = (last.n1 - last.n0) * 0.5f * k;
	float peak = crown(s, L, cu - hk, cn - nk, cu + hk, cn + nk, top, head, f, p.sign);
	bool with_mast = r.chance(floors > 28 ? 0.75f : 0.3f);
	float tall = r.f(8.0f, 20.0f);
	if (with_mast && (head == 0 || head == 2)) {
		mast(s, L.at(cu, head == 2 ? top + (peak - top) * 0.55f : peak, cn), tall);
	}
	// The space round the foot: paving, trees in boxes, seats.
	m.box(L, -s.w * 0.5f, -0.1f, -s.d * 0.5f, s.w * 0.5f, 0.02f, s.d * 0.5f, Paint(STONE_PANEL, hex(0x9c9c98)), TOP | (s.lod ? 0 : SIDES));
}

void build_hotel(Site &s) {
	Rng &r = s.rng;
	int manner = 0;
	Facade f = city_look(s, manner);
	Block b;
	b.ground = 4.4f;
	b.storey = 3.2f;
	b.floors = manner == 2 ? 5 + r.i(5) : 4 + r.i(2);
	b.bay = manner == 2 ? 3.4f : 2.8f;
	if (manner == 2) {
		f.win = W_HOTEL;
	}
	float d = std::fmin(16.0f, s.d - 3.0f);
	float in = s.left || s.right || s.w < 16.0f ? 0.0f : 1.0f;
	b.u0 = -s.w * 0.5f + in;
	b.u1 = s.w * 0.5f - in;
	b.n1 = s.d * 0.5f - (s.d > 24.0f ? 5.5f : 0.4f);
	b.n0 = b.n1 - d;
	float w = b.u1 - b.u0;
	s.face = b.n1;
	Frame front = side_of(s.f, b.u0, b.n0, b.u1, b.n1, 0);
	s.m.panel(front, 0, -0.5f, w, 0.02f, Paint(GRANITE, hex(0x5a5c5c)), 0, 0.6f, 0.7f);
	// Restaurant windows either side, a way in under a canopy in the middle.
	float mid = std::fmin(7.0f, w * 0.4f), side = (w - mid) * 0.5f;
	for (int k = 0; k < 3; k++) {
		Shopfront p;
		p.inside = k == 1 ? IN_LOBBY : k == 0 ? IN_MEALS : IN_BAR;
		p.look = manner == 2 ? 2 : 0;
		p.paint = manner == 2 ? hex(0x34383c) : hex(0x2a2018);
		p.height = b.ground - 0.1f;
		p.sign = k == 1 ? 104 + r.i(4) : p.inside * 4 + r.i(4);
		float u0 = k == 0 ? 0.0f : k == 1 ? side : side + mid, u1 = k == 0 ? side : k == 1 ? side + mid : w;
		if (u1 - u0 < 3.0f) {
			s.m.panel(front, u0, 0, u1, b.ground, f.wall, 0, 0.7f, 1);
			continue;
		}
		s.m.panel(front, u0, 0, u0 + 0.25f, b.ground, f.wall, 0, 0.7f, 1);
		s.m.panel(front, u1 - 0.25f, 0, u1, b.ground, f.wall, 0, 0.7f, 1);
		s.m.panel(front, u0, p.height, u1, b.ground, f.wall);
		shopfront(s, front, u0 + 0.25f, u1 - 0.25f, p, f.wall);
	}
	float c = w * 0.5f, reach = std::fmin(4.2f, s.d * 0.5f - b.n1 + 1.5f);
	if (s.lod < 2) {
		Keep keep(s, false);
		Paint metal(PLAIN, manner == 2 ? hex(0x34383c) : hex(0x5a1c20), manner == 2 ? METAL : MATT);
		s.m.box(front, c - 3.0f, 3.25f, 0, c + 3.0f, 3.6f, reach, metal, ALL);
		Paint bulbs(PLAIN, hex(0xffe0ac));
		bulbs.mode = GLOW;
		bulbs.a = 170;
		for (int k = 0; k < 6; k++) {
			float u = c - 2.5f + k;
			s.m.quad(front.at(u - 0.12f, 3.24f, reach * 0.4f), front.at(u + 0.12f, 3.24f, reach * 0.4f), front.at(u + 0.12f, 3.24f, reach * 0.4f + 0.24f), front.at(u - 0.12f, 3.24f, reach * 0.4f + 0.24f), bulbs);
		}
		if (reach > 3.0f) {
			for (float u : { c - 2.8f, c + 2.8f }) {
				s.m.rod(front.at(u, 0, reach - 0.25f), front.at(u, 3.25f, reach - 0.25f), 0.06f, 0.06f, 8, Paint(PLAIN, hex(0xc8a860), METAL));
				s.solid_box(front, u - 0.08f, 0, reach - 0.33f, u + 0.08f, 3.2f, reach - 0.17f);
			}
		}
		if (s.near()) {
			Keep keep(s, true);
			// A red carpet, trees in tubs, flags over the way in.
			s.m.box(front, c - 1.0f, 0.02f, 0, c + 1.0f, 0.045f, reach, Paint(PLAIN, hex(0x7a1c22)), OPEN);
			for (float u : { c - 1.7f, c + 1.7f }) {
				s.prop(P_POT, front.at(u, 0.02f, 0.9f), 0);
			}
		}
	}
	s.light(front.at(c, 3.0f, 2.0f), Color(1.0f, 0.86f, 0.62f), 12.0f);
	float top = upper(s, b, f, manner, manner != 2 && r.chance(0.7f));
	// The name, tall on the front or up on the roof.
	if (s.lod < 2) {
		Keep keep(s, false);
		float len = std::fmin(w * 0.6f, 12.0f), v = b.ground + b.floors * b.storey - 0.1f;
		sign(s, front, c - len * 0.5f, v - len / 16.0f, c + len * 0.5f, v + len / 16.0f, 0.12f, 104 + (s.seed & 3));
	}
	(void)top;
	float street = s.d * 0.5f;
	if (street - b.n1 > 3.0f) {
		s.ground(s.f, -s.w * 0.5f, b.n1, s.w * 0.5f, street, 0.02f, Paint(BLOCKS, Color(0.5f, 0.48f, 0.46f)));
		flagpole(s, s.f.at(-s.w * 0.36f, 0, street - 1.0f), 8.0f, hex(0x1f4a7a), hex(0xf0f0ec));
		flagpole(s, s.f.at(s.w * 0.36f, 0, street - 1.0f), 8.0f, hex(0x8a2420), hex(0xf0e0a0));
	}
	back_yard(s, b.n0);
}

} // namespace kit
