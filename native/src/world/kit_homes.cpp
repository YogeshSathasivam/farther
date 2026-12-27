// Homes: how each region builds, houses with their gardens, terraces, flats and farms.
#include "kit_parts.h"

#include <algorithm>

namespace kit {

Color door_colour(Rng &rng) {
	static const uint32_t c[] = { 0x7a1f1f, 0x1f3d2b, 0x1d3557, 0x20262b, 0xe8e4d8, 0x5a7a8a, 0x3b5a44, 0x8a5a2a, 0xc8a23a, 0x4a2a3a, 0x6a8a7a };
	return hex(rng.pick(c));
}

Color cloth_colour(Rng &rng) {
	static const uint32_t c[] = { 0x8a221e, 0x1f4a34, 0x24406a, 0x3a3a3c, 0xb0762a, 0x5a2a4a, 0x2a6a74 };
	return hex(rng.pick(c));
}

Paint paving_of(Site &s) {
	switch (s.style) {
		case 1: return Paint(COBBLE);
		case 2: return Paint(BLOCKS);
		case 3: return Paint(YARD, hex(0xc8b898));
		case 4: return Paint(STONE_PANEL, hex(0xa8a8a4));
		case 5: return Paint(PAVING, Color(0.6f, 0.6f, 0.6f));
	}
	return Paint(PAVING);
}

Paint garden_wall_of(Site &s, Paint &cope) {
	cope = Paint(CONCRETE, hex(0xb8b4a8));
	switch (s.style) {
		case 1: return Paint(RENDER_ROUGH, hex(0xe0d4b8));
		case 2: return Paint(RUBBLE);
		case 3: cope = Paint(RENDER_ROUGH, hex(0xe6dcc4)); return Paint(RENDER_ROUGH, hex(0xdccdac));
		case 4: return Paint(CONCRETE, hex(0xb4b2ac));
		case 5: return Paint(RUBBLE_WARM, Color(0.42f, 0.44f, 0.46f));
	}
	return Paint(BRICK_OLD);
}

// How a home looks in this region: walls and windows, and the roof to go with them.
Facade home_look(Site &s, Roof &roof, bool rich) {
	Facade f;
	Rng &r = s.rng;
	float g = r.f(0.9f, 1.08f);
	switch (s.style) {
		default: { // northern brick
			static const uint8_t bricks[] = { BRICK_RED, BRICK_RED, BRICK_OLD, BRICK_OLD, BRICK_YELLOW, BRICK_BROWN };
			f.wall = Paint(r.pick(bricks), Color(0.5f * g, 0.5f * g, 0.5f * g));
			if (f.wall.layer == BRICK_BROWN) {
				f.wall.tint = Color(0.72f * g, 0.7f * g, 0.66f * g);
			}
			if (r.chance(0.16f)) {
				f.wall = Paint(RENDER, hex(0xe8e4da, g));
			}
			f.trim = Paint(CONCRETE, hex(0xd6cfbe));
			f.win = r.chance(0.55f) ? W_SASH_SMALL : W_CASEMENT;
			f.surround = f.wall.layer == RENDER ? 0 : r.chance(0.5f) ? 2 : 4;
			roof.top = r.chance(0.6f) ? Paint(SLATE, Color(0.58f, 0.66f, 0.82f)) : Paint(TILE);
			roof.pitch = r.f(0.7f, 0.9f);
			break;
		}
		case 1: { // pale render, shutters, clay tiles
			static const uint32_t walls[] = { 0xf0e6cf, 0xe8d2a8, 0xe9c9a4, 0xf3ede0, 0xe2b98f, 0xdfc6b4, 0xeadfb8 };
			static const uint32_t shutters[] = { 0x3f5a48, 0x5a7284, 0x6a4a34, 0x7a8a7a, 0x8a4a3a, 0x486a7a };
			f.wall = Paint(r.chance(0.7f) ? RENDER : RENDER_ROUGH, hex(r.pick(walls), g));
			f.trim = Paint(CONCRETE, hex(0xe6dcc6));
			f.win = rich || r.chance(0.5f) ? W_FRENCH : W_SMALL;
			f.shutters = 1;
			f.shutter = hex(r.pick(shutters));
			f.flowers = 0.25f;
			f.surround = r.chance(0.35f) ? 1 : 0;
			f.frame = r.chance(0.6f) ? F_WHITE : F_WOOD;
			roof.top = Paint(CLAY, Color(0.62f * g, 0.66f * g, 0.72f * g));
			roof.pitch = r.f(0.38f, 0.5f);
			roof.eave = 0.55f;
			roof.edge = Paint(BOARDS, hex(0x8a6a4a));
			roof.gutter = hex(0x9a6a48);
			break;
		}
		case 2: { // alpine: white below, timber above
			f.wall = Paint(RENDER, hex(0xf2eee4, g));
			f.trim = Paint(BOARDS, hex(0x6a452a));
			f.win = W_SMALL;
			f.shutters = r.chance(0.7f) ? 1 : 0;
			static const uint32_t shutters[] = { 0x3a5a3a, 0x7a2a22, 0x5a3a24, 0x4a3424 };
			f.shutter = hex(r.pick(shutters));
			f.frame = F_WOOD;
			f.flowers = 0.6f;
			f.surround = 1;
			roof.top = r.chance(0.45f) ? Paint(SHINGLE) : r.chance(0.5f) ? Paint(TILE, Color(0.42f, 0.4f, 0.4f)) : Paint(SEAM, hex(0x5a4a44));
			roof.pitch = r.f(0.42f, 0.55f);
			roof.eave = 1.15f;
			roof.verge = 0.95f;
			roof.edge = Paint(BOARDS, hex(0x5a3a24));
			roof.gutter = hex(0x6a4a34);
			break;
		}
		case 3: { // dry country
			static const uint32_t walls[] = { 0xf4efe2, 0xeadcc0, 0xe0c8a0, 0xd8b088, 0xf0e8d6, 0xe6d0b4, 0xcfa07a };
			f.wall = Paint(r.chance(0.75f) ? RENDER_ROUGH : RUBBLE_WARM, hex(r.pick(walls), g));
			if (f.wall.layer == RUBBLE_WARM) {
				f.wall.tint = Color(0.46f, 0.46f, 0.47f);
			}
			f.trim = Paint(RENDER_ROUGH, hex(0xf2ead8));
			f.win = W_SMALL;
			f.shutters = r.chance(0.3f) ? 1 : 0;
			static const uint32_t shutters[] = { 0x2a5a7a, 0x2a6a6a, 0x6a4a30, 0x3a4a5a };
			f.shutter = hex(r.pick(shutters));
			f.frame = r.chance(0.5f) ? F_WOOD : F_WHITE;
			f.units = 0.3f;
			f.sill = r.chance(0.4f);
			roof.top = Paint(CLAY, Color(0.66f, 0.68f, 0.7f));
			roof.pitch = 0.3f;
			break;
		}
		case 4: { // modern
			static const uint32_t walls[] = { 0xf4f3ef, 0xf4f3ef, 0xe4e2dc, 0xc8c6c0, 0x5a5d60 };
			f.wall = Paint(RENDER, hex(r.pick(walls), g));
			f.trim = Paint(PLAIN, hex(0x3a3e42), METAL);
			f.win = W_MODERN;
			f.frame = F_DARK;
			f.sill = false;
			roof.top = Paint(SEAM, r.chance(0.5f) ? hex(0x4a4e52) : hex(0x80868a));
			roof.pitch = r.f(0.45f, 0.75f);
			roof.eave = 0.12f;
			roof.verge = 0.06f;
			roof.edge = Paint(PLAIN, hex(0x34383c), METAL);
			break;
		}
		case 5: { // painted coast
			static const uint32_t walls[] = { 0x9ab8c8, 0xe8d490, 0xd88a78, 0xf2f0ea, 0xa8c4a8, 0xe0a8a0, 0x7a98b0, 0xb0402e, 0xe6c8a0, 0x5a7a90 };
			uint8_t layer = r.chance(0.55f) ? CLAPBOARD : r.chance(0.5f) ? RENDER : BRICK_PAINTED;
			f.wall = Paint(layer, hex(r.pick(walls), g));
			f.trim = Paint(PLAIN, hex(0xf4f2ec), GLOSS);
			f.win = r.chance(0.7f) ? W_SASH_SMALL : W_CASEMENT;
			f.surround = 1;
			roof.top = r.chance(0.5f) ? Paint(SLATE, Color(0.58f, 0.66f, 0.82f)) : r.chance(0.5f) ? Paint(SEAM, hex(0x5a666c)) : Paint(SHINGLE, Color(0.38f, 0.38f, 0.4f));
			roof.pitch = r.f(0.8f, 1.05f);
			roof.edge = Paint(PLAIN, hex(0xf6f4ee), GLOSS);
			roof.gutter = hex(0xe8e8e4);
			break;
		}
	}
	return f;
}

// --- Gardens -----------------------------------------------------------------

static void front_edge(Site &s, float u0, float u1, float n, const std::vector<Vector2> &gaps, int kind) {
	// Runs along the street, open where the path and the drive come through.
	std::vector<Vector2> runs;
	float at = u0;
	std::vector<Vector2> g = gaps;
	std::sort(g.begin(), g.end(), [](const Vector2 &a, const Vector2 &b) { return a.x < b.x; });
	for (const Vector2 &p : g) {
		if (p.x > at + 0.3f) {
			runs.push_back(Vector2(at, std::fmin(p.x, u1)));
		}
		at = std::fmax(at, p.y);
	}
	if (at < u1 - 0.3f) {
		runs.push_back(Vector2(at, u1));
	}
	Paint cope;
	Paint wall = garden_wall_of(s, cope);
	for (const Vector2 &r : runs) {
		switch (kind) {
			case 0: hedge(s, s.f, r.x, n - 0.6f, r.y, n, s.rng.f(0.95f, 1.05f)); break;
			case 1: low_wall(s, s.f, r.x, n - 0.22f, r.y, n, 0.75f, wall, cope); break;
			case 2: fence(s, s.f, r.x, n - 0.05f, r.y, n - 0.05f, 0.95f, 0, s.style == 2 ? hex(0x7a5a3c) : hex(0xf0eee8)); break;
			case 3:
				low_wall(s, s.f, r.x, n - 0.22f, r.y, n, 0.45f, wall, cope);
				fence(s, s.f.moved(0, 0.5f, 0), r.x, n - 0.11f, r.y, n - 0.11f, 0.6f, 2, hex(0x1c2220), false);
				break;
			case 4:
				low_wall(s, s.f, r.x, n - 0.22f, r.y, n, 0.6f, wall, cope);
				hedge(s, s.f, r.x + 0.05f, n - 0.85f, r.y - 0.05f, n - 0.25f, 1.25f);
				break;
		}
	}
}

static void shed(Site &s, float u, float n) {
	Frame w = s.f.moved(u, 0, n).spun(s.rng.f(-0.06f, 0.06f));
	Paint p(BARN, s.rng.chance(0.5f) ? Color(0.62f, 0.55f, 0.45f) : hex(0x5a7a62));
	s.m.box(w, -1.1f, 0, -0.9f, 1.1f, 1.95f, 0.9f, p, SIDES, 0.7f, 1.0f);
	Roof r;
	r.top = Paint(FELT, Color(0.7f, 0.75f, 0.7f));
	r.pitch = 0.4f;
	r.eave = 0.12f;
	r.verge = 0.1f;
	r.thick = 0.05f;
	r.edge = p;
	r.gutters = false;
	gable_roof(s, w, -1.1f, -0.9f, 1.1f, 0.9f, 1.95f, true, r, p);
	if (s.near()) {
		Keep keep(s, true);
		s.m.panel(w, -0.4f, 0.05f, 0.4f, 1.85f, p.shaded(0.75f), 0.91f);
	}
	s.solid_box(w, -1.1f, 0, -0.9f, 1.1f, 2.2f, 0.9f);
}

// The land round a home: fences between neighbours, a shed, a tree or two.
static void back_garden(Site &s, float back) {
	float u0 = -s.w * 0.5f, u1 = s.w * 0.5f, n0 = -s.d * 0.5f;
	if (back - n0 < 3.0f) {
		return;
	}
	static const uint32_t stain[] = { 0x8a6a48, 0x9a7a58, 0x6a5440 };
	Color c = hex(s.rng.pick(stain), 1.6f);
	int kind = s.style == 3 || s.style == 1 ? 9 : s.style == 2 ? 4 : 1;
	Paint cope;
	Paint wall = garden_wall_of(s, cope);
	if (kind == 9) {
		low_wall(s, s.f, u0 + 0.02f, n0 + 0.02f, u1 - 0.02f, n0 + 0.24f, 1.6f, wall, cope);
		low_wall(s, s.f, u0 + 0.02f, n0 + 0.24f, u0 + 0.24f, back, 1.6f, wall, cope);
	} else if (s.rng.chance(0.3f)) {
		hedge(s, s.f, u0 + 0.05f, n0 + 0.05f, u1 - 0.05f, n0 + 0.75f, 1.8f);
		hedge(s, s.f, u0 + 0.05f, n0 + 0.75f, u0 + 0.7f, back, 1.8f);
	} else {
		float h = kind == 4 ? 1.1f : 1.75f;
		fence(s, s.f, u0 + 0.06f, n0 + 0.06f, u1 - 0.06f, n0 + 0.06f, h, kind, c);
		fence(s, s.f, u0 + 0.06f, back, u0 + 0.06f, n0 + 0.06f, h, kind, c);
	}
	if (s.lod > 1) {
		return;
	}
	Keep keep_226(s, false);
	if (back - n0 > 6.0f) {
		if (s.rng.chance(0.55f)) {
			shed(s, s.rng.chance(0.5f) ? u0 + 1.7f : u1 - 1.7f, n0 + 1.6f);
		}
		int trees = 1 + s.rng.i(2);
		for (int k = 0; k < trees; k++) {
			float tu = s.rng.f(u0 + 2.0f, u1 - 2.0f), tn = s.rng.f(n0 + 2.2f, back - 2.5f), size = s.rng.f(0.3f, 0.5f); // never two dice in one call
			s.tree(s.f.at(tu, 0, tn), size, s.style == 3 ? 3 : s.rng.chance(0.8f) ? 1 : 0);
		}
	}
	// Somewhere to sit outside the back door.
	Paint slabs = paving_of(s);
	s.m.box(s.f, -2.2f, -0.05f, back - 2.8f, 2.2f, 0.04f, back, slabs, OPEN);
}

static void front_bed(Site &s, const Frame &w, float u0, float u1) {
	// Bushes and flowers under the windows.
	if (!s.near()) {
		return;
	}
	Keep keep_246(s, true);
	int n = std::max(1, (int)((u1 - u0) / 0.8f));
	for (int k = 0; k < n; k++) {
		if (s.rng.chance(0.75f)) {
			float along = s.rng.f(), out = s.rng.f(0.35f, 0.7f), size = s.rng.f(0.3f, 0.6f);
			bush(s, w.at(u0 + (u1 - u0) * (k + along) / n, 0, out), size, s.rng.chance(0.4f));
		}
	}
}

static void porch(Site &s, const Frame &w, float at, float v0, int kind, const Roof &roof, const Facade &f) {
	Mesher &m = s.m;
	float v = v0 + 2.45f;
	if (kind == 0) {
		// A flat hood on brackets.
		m.box(w, at - 0.85f, v, 0, at + 0.85f, v + 0.12f, 0.8f, f.trim, ALL);
		if (s.near()) {
			Keep keep(s, true);
			for (float u : { at - 0.7f, at + 0.62f }) {
				m.box(w, u, v - 0.4f, 0, u + 0.08f, v, 0.1f, f.trim, ALL);
				m.box(w, u, v - 0.12f, 0, u + 0.08f, v, 0.6f, f.trim, ALL);
			}
		}
		return;
	}
	float deep = kind == 2 ? 1.7f : 1.1f, half = kind == 2 ? 1.5f : 0.95f;
	Roof r = roof;
	r.eave = 0.15f;
	r.verge = 0.15f;
	r.thick = 0.08f;
	r.gutters = false;
	r.pitch = std::fmax(roof.pitch, 0.5f);
	gable_roof(s, w, at - half, -0.05f, at + half, deep, v, false, r, f.trim);
	Paint post = s.style == 2 ? Paint(BOARDS, hex(0x6a452a)) : f.trim;
	for (float u : { at - half + 0.08f, at + half - 0.08f }) {
		m.box(w, u - 0.07f, 0, deep - 0.2f, u + 0.07f, v, deep - 0.06f, post, SIDES);
		s.solid_box(w, u - 0.07f, 0, deep - 0.2f, u + 0.07f, v, deep - 0.06f);
	}
	m.box(w, at - half, v - 0.16f, deep - 0.18f, at + half, v, deep - 0.08f, post, ALL);
}

// Four walls with rows of windows; the front ground floor is left to the caller when own_front is set.
static void body(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v0, int floors, float height, float bay, const Facade &f, bool own_front, bool side_windows = true) {
	int near = s.lod;
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(w, u0, n0, u1, n1, k);
		float len = k % 2 ? n1 - n0 : u1 - u0;
		bool joined = (k == 1 && s.right) || (k == 3 && s.left);
		Facade g = f;
		if (k == 2) {
			// Backs are seen from afar: drawn, not built.
			s.lod = std::max(near, 1);
		}
		if (k == 0 && own_front) {
			s.m.panel(q, 0, -0.5f, len, v0, f.wall, 0.0f, 0.55f, 0.75f);
			if (floors > 1) {
				wall(s, q, len, v0 + height, floors - 1, height, bay, g);
			}
		} else {
			wall(s, q, len, v0, floors, height, k % 2 ? std::fmax(bay, 3.2f) : bay, g, 0.5f, joined || (k % 2 && !side_windows));
			if (joined) {
				party_wall(s, q, len, v0, v0 + floors * height, g, k);
			} else if (k % 2 && len > 5.0f) {
				wall_things(s, q, len, v0, height, floors - 1, height, k + 120, f.wall);
			}
		}
		s.lod = near;
	}
	s.solid_box(w, u0, 0, n0, u1, v0 + floors * height, n1);
}

// --- Houses ------------------------------------------------------------------

void build_house(Site &s, bool semi, bool farm) {
	Rng &r = s.rng;
	Roof roof;
	Facade f = home_look(s, roof, false);
	float w = s.w, d = s.d;
	int homes = semi ? 2 : 1;
	bool garage = !semi && s.foot <= 0.0f && w > 13.5f && r.chance(0.6f);
	float garage_w = garage ? 3.3f : 0.0f;
	float side = semi ? 2.6f : 1.2f;
	float hw = std::fmin(std::fmax(w - side * 2.0f - garage_w, 6.0f), semi ? 13.0f : r.f(9.0f, 12.5f));
	hw = std::fmin(hw, w - 0.6f);
	float hd = std::fmin(r.f(7.2f, 9.0f), std::fmax(d - 3.0f, 4.0f));
	float setback = std::fmin(std::fmax((d - hd) * 0.42f, 0.4f), farm ? 10.0f : r.f(4.5f, 6.5f));
	float n1 = d * 0.5f - setback, n0 = n1 - hd;
	bool drive_right = r.chance(0.5f);
	float shift = garage ? (drive_right ? -garage_w * 0.5f : garage_w * 0.5f) : 0.0f;
	float slack = std::fmax((w - hw - garage_w) * 0.5f - 0.3f, 0.0f);
	if (!semi && !garage) {
		shift = r.f(-slack, slack) * 0.6f + (drive_right ? -1.0f : 1.0f) * std::fmin(slack, 1.0f);
		shift = std::fmin(std::fmax(shift, -slack), slack);
	}
	s.face = n1;
	float u0 = -hw * 0.5f + shift, u1 = hw * 0.5f + shift;
	int floors = s.style == 4 || semi || farm ? 2 : r.chance(s.style == 2 ? 0.8f : 0.7f) ? 2 : 1;
	float height = 2.75f, v0 = s.style == 2 ? 0.45f : r.f(0.18f, 0.42f);
	float top = v0 + floors * height + 0.12f;
	Paint plinth = f.wall.layer <= BRICK_BROWN ? f.wall.shaded(0.75f) : s.style == 2 || s.style == 1 ? Paint(RUBBLE) : f.wall.shaded(0.7f);
	Paint path = s.style == 1 || s.style == 5 ? Paint(GRAVEL) : paving_of(s);
	float street = d * 0.5f;
	std::vector<Vector2> gaps;
	const Frame &L = s.f;
	Mesher &m = s.m;

	bool flat = s.style == 3 ? r.chance(0.8f) : s.style == 4 ? r.chance(0.55f) : false;
	bool upper_timber = s.style == 2 && floors > 1;
	Facade up = f;
	if (upper_timber) {
		up.wall = Paint(TIMBER_DARK, Color(0.75f, 0.68f, 0.6f));
	} else if (s.style == 4 && r.chance(0.5f)) {
		up.wall = r.chance(0.6f) ? Paint(BOARDS, hex(0xa87850)) : Paint(CLADDING, hex(0x4a4e52));
	} else if (s.style == 0 && f.wall.layer != RENDER && r.chance(0.25f)) {
		up.wall = Paint(RENDER, hex(0xe8e2d4));
		up.surround = 0;
	}

	// Walls, storey by storey, so that each can have its own stuff.
	int near = s.lod;
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, u0, n0, u1, n1, k);
		float len = k % 2 ? hd : hw;
		s.lod = k == 2 ? std::max(near, 1) : near;
		for (int j = 0; j < floors; j++) {
			float v = v0 + j * height;
			const Facade &g = j ? up : f;
			if (j == 0 && k == 0) {
				continue;
			}
			if (k == 0 && s.style == 2 && j == 1) {
				// Doors on to the long balcony.
				std::vector<Item> items;
				int n = std::max(2, (int)(len / 2.9f));
				for (int i = 0; i < n; i++) {
					Item it;
					it.at = len * (i + 0.5f) / n;
					it.win = i % 2 ? W_SMALL : W_BALCONY;
					items.push_back(it);
				}
				storey(s, q, 0, len, v, height + 0.12f, g, items, 1.0f);
				continue;
			}
			wall(s, q, len, v, 1, height + (j == floors - 1 ? 0.12f : 0.0f), k % 2 ? 3.6f : s.style == 4 ? 3.2f : 2.7f, g, 0.0f, k % 2 && !r.chance(0.8f));
		}
		if (k % 2 && s.near()) {
			Keep keep(s, true);
			m.rod(q.at(len - 0.14f, 0, 0.07f), q.at(len - 0.14f, v0 + floors * height, 0.07f), 0.038f, 0.038f, 6, Paint(PLAIN, roof.gutter, GLOSS));
		}
		s.lod = near;
	}
	std::vector<Vector2> plan = plan_of(u0, n0, u1, n1);
	if (s.lod < 2) {
		Keep keep(s, false);
		m.moulding(L, plan, true, 0, { Vector2(0.05f, -0.5f), Vector2(0.05f, v0 - 0.02f), Vector2(0.0f, v0 + 0.02f) }, plinth, 0.7f);
	} else {
		m.moulding(L, plan, true, 0, { Vector2(0, -0.5f), Vector2(0, v0) }, plinth, 0.7f);
	}
	if (upper_timber && s.near()) {
		Keep keep(s, true);
		m.moulding(L, plan, true, v0 + height, { Vector2(0.02f, -0.12f), Vector2(0.1f, -0.1f), Vector2(0.1f, 0.08f), Vector2(0.02f, 0.1f) }, f.trim);
	}

	// The front at ground level: a door for each home, windows, perhaps a bay.
	Frame front = side_of(L, u0, n0, u1, n1, 0);
	float part = hw / homes;
	std::vector<Item> items;
	std::vector<Vector2> bays;
	std::vector<float> doors;
	bool has_bay = (s.style == 0 || s.style == 5) && part > 5.0f && r.chance(0.6f);
	Color colour = door_colour(r);
	for (int h = 0; h < homes; h++) {
		bool mirror = h == 1;
		float place = part > 8.0f && r.chance(0.5f) ? 0.5f : 0.22f;
		auto at = [&](float t) { return part * h + part * (mirror ? 1.0f - t : t); };
		Item door_item;
		door_item.at = at(place);
		door_item.door = s.style == 4 ? D_SERVICE : r.chance(0.5f) ? D_PANEL : D_GLAZED;
		door_item.c = h ? door_colour(r) : colour;
		door_item.w = 1.05f;
		door_item.h = 2.12f;
		door_item.fan = s.style == 0 && r.chance(0.5f) ? 0.35f : 0.0f;
		items.push_back(door_item);
		doors.push_back(door_item.at);
		if (has_bay) {
			float c = at(place > 0.4f ? 0.8f : 0.66f);
			bays.push_back(Vector2(c, 0));
			if (place > 0.4f) {
				bays.push_back(Vector2(at(0.2f), 0));
			}
		} else {
			int n = std::max(1, (int)((part - 1.6f) / 2.9f));
			for (int k = 0; k < n; k++) {
				Item it;
				float t = place > 0.4f ? (k % 2 ? 0.8f : 0.2f) : 0.36f + 0.62f * (k + 0.5f) / n;
				it.at = at(t);
				it.win = s.style == 4 ? W_PATIO : s.style == 0 && n == 1 ? W_CASEMENT_WIDE : -1;
				items.push_back(it);
			}
		}
	}
	storey(s, front, 0, hw, v0, height + (floors == 1 ? 0.12f : 0.0f), f, items); // up to where the roof begins
	for (const Vector2 &b : bays) {
		bay_window(s, front, b.x, v0, 2.5f, 0.75f, 1, height, f, roof.top);
	}
	Paint stone(CONCRETE, hex(0xb8b2a4));
	int porch_kind = s.style == 2 ? 2 : s.style == 4 ? 0 : s.style == 5 ? 2 : r.i(3);
	for (float u : doors) {
		steps(s, front, u, 1.5f, v0, stone);
		if (s.lod < 2 && !(s.style == 2 && floors > 1)) {
			Keep keep(s, false);
			porch(s, front, u, v0, semi && porch_kind == 2 ? 1 : porch_kind, roof, f);
		}
		// The way from the gate to the door.
		float x = u0 + u;
		gaps.push_back(Vector2(x - 0.65f, x + 0.65f));
		if (s.lod < 2 && s.foot <= 0.0f) {
			Keep keep(s, false);
			if (s.lay.empty()) {
				s.paving(x - 0.6f, n1 + 0.3f, x + 0.6f, street, 0.04f, path);
			} else {
				s.drive(x - 0.6f, x + 0.6f, n1 + 0.3f, path, false);
			}
		}
	}
	if (s.style == 2 && floors > 1 && s.lod < 2) {
		Keep keep(s, false);
		balcony(s, front, 0.4f, hw - 0.4f, v0 + height + 0.02f, 1.05f, R_TIMBER, Paint(BOARDS, hex(0x6a452a)), hex(0x6a452a));
	}
	front_bed(s, front, doors[0] + 1.2f, hw - 0.3f);

	// Roof.
	float ridge = top;
	if (flat) {
		if (s.style == 4) {
			flat_roof(s, L, u0, n0, u1, n1, top, 0.35f, up.wall, Paint(PLAIN, hex(0x3a3e42), METAL));
		} else {
			flat_roof(s, L, u0, n0, u1, n1, top, r.f(0.5f, 0.95f), up.wall, f.trim, Paint(YARD, hex(0xd8c8a8)));
			if (s.near()) {
				Keep keep(s, true);
				roof_plant(s, L, u0 + 0.5f, n0 + 0.5f, u1 - 0.5f, n1 - 0.5f, top, 2);
			}
		}
	} else {
		bool hip = !farm && (s.style == 0 || s.style == 1) && r.chance(0.35f);
		bool along = s.style == 2 ? false : hw >= hd || semi;
		if (hip) {
			ridge = hip_roof(s, L, u0, n0, u1, n1, top, roof);
		} else {
			ridge = gable_roof(s, L, u0, n0, u1, n1, top, along, roof, up.wall);
			if (along && !semi && r.chance(0.35f) && hw > 8.0f && s.style != 1) {
				// A gable over part of the front.
				float gw = hw * 0.36f, c = doors[0] < hw * 0.5f ? hw - gw * 0.5f - 0.1f : gw * 0.5f + 0.1f;
				gable_roof(s, L, u0 + c - gw * 0.5f, n1 - hd * 0.45f, u0 + c + gw * 0.5f, n1 + 0.02f, top, false, roof, up.wall);
			}
			if (r.chance(0.7f) && s.near() && s.style != 2) {
				Keep keep(s, true);
				// A small window high in the gable.
				for (int k : { 1, 3 }) {
					Frame q = side_of(L, u0, n0, u1, n1, along ? k : k == 1 ? 0 : 2);
					float len = along ? hd : hw;
					if (ridge - top > 2.0f) {
						one_window(s, q, { len * 0.5f - 0.35f, top + 0.5f, len * 0.5f + 0.35f, top + 1.35f }, -0.02f, W_DORMER, f.frame, 40);
					}
				}
			}
			if (along && floors == 1 && s.lod < 2 && roof.pitch > 0.6f) {
				Keep keep(s, false);
				int n = std::max(1, (int)(hw / 4.0f));
				for (int k = 0; k < n; k++) {
					float in = 1.0f;
					dormer(s, L, u0 + hw * (k + 0.5f) / n, top + in * roof.pitch, n1 - in + 0.25f, n1 - in - 2.4f, roof, f, 0.7f);
				}
			}
		}
		if (s.style != 4 && s.lod < 2) {
			Keep keep(s, false);
			Paint stack = s.style == 0 || s.style == 5 ? (f.wall.layer <= BRICK_BROWN ? f.wall : Paint(BRICK_OLD)) : s.style == 2 ? Paint(RUBBLE) : f.wall;
			float c = semi ? 0.5f * (u0 + u1) : r.chance(0.5f) ? u0 + 0.9f : u1 - 0.9f;
			float nm = (n0 + n1) * 0.5f + (hip ? 0.0f : 0.3f);
			chimney(s, L, c, nm, top + 0.3f, ridge + 0.75f, stack, semi ? 4 : 1 + r.i(2), false);
			if (r.chance(0.6f)) {
				aerial(s, L.at(c, ridge + 0.6f, nm), 1.7f, 0);
			}
		}
		if (s.near() && roof.gutters) {
			Keep keep(s, true);
			Paint p(PLAIN, roof.gutter, GLOSS);
			for (float u : { u0 + 0.1f, u1 - 0.1f }) {
				m.rod(L.at(u, 0, n1 + 0.07f), L.at(u, top - 0.15f, n1 + 0.07f), 0.038f, 0.038f, 6, p);
			}
		}
	}
	s.solid_box(L, u0, 0, n0, u1, top, n1);
	if (s.foot > 0.0f) {
		return;
	}

	// Garage and drive.
	float dc = drive_right ? u1 + garage_w * 0.5f : u0 - garage_w * 0.5f;
	bool drive = garage;
	if (!garage && w - hw > 5.2f) {
		drive = true;
		dc = drive_right ? w * 0.5f - 1.7f : -w * 0.5f + 1.7f;
	}
	if (garage) {
		float g0 = dc - garage_w * 0.5f, g1 = dc + garage_w * 0.5f, gn1 = n1 - 0.6f, gn0 = gn1 - 5.6f;
		Frame gf = side_of(L, g0, gn0, g1, gn1, 0);
		Opening o{ 0.35f, 0.02f, garage_w - 0.35f, 2.2f };
		band(s, gf, 0, 0, garage_w, 2.7f, s.near() ? std::vector<Opening>{ o } : std::vector<Opening>(), f.wall, 0.7f, 1.0f);
		Color gc = r.chance(0.6f) ? hex(0xe6e4de) : door_colour(r);
		garage_door(s, gf, o, gc, r.chance(0.3f));
		for (int k = 1; k < 4; k++) {
			s.m.panel(side_of(L, g0, gn0, g1, gn1, k), 0, -0.3f, k % 2 ? 5.6f : garage_w, 2.7f, f.wall, 0, 0.7f, 1.0f);
		}
		if (flat || s.style == 3) {
			flat_roof(s, L, g0, gn0, g1, gn1, 2.7f, 0.2f, f.wall, f.trim);
		} else {
			Roof rr = roof;
			rr.eave = std::fmin(rr.eave, 0.4f);
			rr.verge = 0.1f;
			gable_roof(s, L, g0, gn0, g1, gn1, 2.7f, false, rr, f.wall);
		}
		s.solid_box(L, g0, 0, gn0, g1, 2.7f, gn1);
	}
	if (drive) {
		float from = garage ? n1 - 0.6f : n0 + 1.0f;
		Paint p = r.chance(0.35f) ? Paint(GRAVEL) : r.chance(0.5f) ? Paint(BLOCKS, r.chance(0.5f) ? Color(0.5f, 0.5f, 0.5f) : Color(0.75f, 0.52f, 0.42f)) : Paint(ASPHALT);
		const float stand = std::fmin(from + 2.8f, street - 2.4f);
		const bool room = street - from > 5.2f;
		bool flat_enough = true;
		if (s.lay.empty()) {
			s.paving(dc - 1.45f, from, dc + 1.45f, street, 0.035f, p);
		} else {
			flat_enough = s.drive(dc - 1.45f, dc + 1.45f, from, p, true, room ? stand - 2.3f : 0.0f, room ? stand + 2.3f : 0.0f);
		}
		gaps.push_back(Vector2(dc - 1.6f, dc + 1.6f));
		if (room) {
			Vector3 at = L.at(dc, 0.04f, stand);
			float turn = std::atan2(L.n.x, L.n.z) + (s.own.chance(0.7f) ? 3.14159265f : 0.0f);
			float often = s.own.f(), which = s.own.f();
			if (flat_enough) {
				s.out.cars.insert(s.out.cars.end(), { at.x, at.y, at.z, turn, often, which });
			}
		}
	}

	// The garden in front.
	int edge = s.style == 2 ? 2 : s.style == 3 ? 1 : s.style == 4 ? r.i(2) : r.i(5);
	if (street - n1 > 2.0f && !farm) {
		front_edge(s, -w * 0.5f + 0.05f, w * 0.5f - 0.05f, street - 0.05f, gaps, edge);
		if (r.chance(0.35f) && s.lod < 2) {
			Keep keep(s, false);
			float u = drive_right ? -w * 0.5f + 1.6f : w * 0.5f - 1.6f;
			s.tree(L.at(u, 0, street - 2.0f), r.f(0.24f, 0.36f), s.style == 3 ? 3 : 1);
		}
	}
	if (s.near()) {
		Keep keep(s, true);
		// Bins by the side of the house.
		float u = drive_right ? u0 + 0.6f : u1 - 0.6f;
		if (r.chance(0.6f)) {
			s.prop(P_WHEELIE, L.at(u, 0, n1 + 0.5f), yaw_of(L.n));
			s.prop(P_WHEELIE, L.at(u + (drive_right ? 0.7f : -0.7f), 0, n1 + 0.5f), yaw_of(L.n) + 0.1f);
		}
	}
	back_garden(s, n0);
}

// A row of narrow houses, wall to wall.
void build_terrace(Site &s) {
	Rng &r = s.rng;
	int n = std::max(1, (int)std::round(s.w / 5.6f));
	float part = s.w / n;
	Roof roof;
	Facade f = home_look(s, roof, true);
	roof.verge = 0.02f;
	roof.eave = std::fmin(roof.eave, 0.4f);
	float hd = std::fmin(r.f(8.5f, 10.0f), std::fmax(s.d - 1.0f, 5.0f));
	float room = s.d - hd;
	float setback = room > 8.0f ? r.f(2.2f, 3.4f) : room > 3.0f ? 1.4f : 0.0f;
	float n1 = s.d * 0.5f - setback, n0 = n1 - hd;
	s.face = n1;
	int floors = r.chance(0.35f) ? 3 : 2;
	float height = 2.85f, v0 = 0.36f;
	float top = v0 + floors * height + 0.15f;
	bool bays = setback > 1.2f && (s.style == 0 || s.style == 5) && r.chance(0.65f);
	bool flat = s.style == 3 || (s.style == 4 && r.chance(0.6f));
	bool one_colour = s.style == 0 ? true : s.style == 4;
	if (f.win == W_SMALL && s.style != 2) {
		f.win = s.style == 1 ? W_FRENCH : W_SMALL;
	}
	const Frame &L = s.f;
	Mesher &m = s.m;
	Paint stone(CONCRETE, hex(0xb8b2a4));
	float ridge = top;
	for (int h = 0; h < n; h++) {
		float u0 = -s.w * 0.5f + part * h, u1 = u0 + part;
		Facade g = f;
		if (!one_colour) {
			Roof ignored;
			Facade other = home_look(s, ignored, true);
			g.wall = other.wall;
			g.shutter = other.shutter;
			g.shutters = other.shutters;
		}
		bool l = h > 0 || s.left, q = h < n - 1 || s.right;
		int near = s.lod;
		bool mirror = h % 2 == 1;
		auto at = [&](float t) { return part * (mirror ? 1.0f - t : t); };
		Frame front = side_of(L, u0, n0, u1, n1, 0);
		m.panel(front, 0, -0.5f, part, v0, g.wall.shaded(0.75f), 0, 0.6f, 0.8f);
		std::vector<Item> items;
		Item d;
		d.at = at(0.2f);
		d.door = r.chance(0.6f) ? D_PANEL : D_GLAZED;
		d.c = door_colour(r);
		d.fan = 0.38f;
		d.w = 1.0f;
		items.push_back(d);
		if (!bays) {
			Item win;
			win.at = at(0.64f);
			win.win = part > 5.0f && s.style == 0 ? (int)W_CASEMENT_WIDE : -1;
			items.push_back(win);
		}
		// New rows have a ground floor of brick or boards under the plain render.
		Facade low = g;
		if (s.style == 4) {
			low.wall = s.seed % 3 == 0 ? Paint(BRICK_BROWN, Color(0.55f, 0.52f, 0.5f)) : s.seed % 3 == 1 ? Paint(BOARDS, hex(0x9a7450)) : Paint(BRICK_YELLOW, Color(0.5f, 0.49f, 0.47f));
		}
		storey(s, front, 0, part, v0, height, low, items);
		if (bays) {
			bay_window(s, front, at(0.66f), v0, std::fmin(part * 0.46f, 2.4f), 0.7f, r.chance(0.3f) && floors > 2 ? 2 : 1, height, g, roof.top);
		}
		for (int j = 1; j < floors; j++) {
			std::vector<Item> up;
			for (float t : { 0.25f, 0.72f }) {
				Item it;
				it.at = at(t);
				up.push_back(it);
			}
			storey(s, front, 0, part, v0 + j * height, height + (j == floors - 1 ? 0.15f : 0.0f), g, up, 1.0f);
		}
		s.lod = std::max(near, 1);
		wall(s, side_of(L, u0, n0, u1, n1, 2), part, v0, floors, height + 0.15f / floors, 2.7f, g, 0.5f);
		s.lod = near;
		if (!l) {
			open_side(s, side_of(L, u0, n0, u1, n1, 3), hd, v0, height, floors - 1, height + 0.15f / std::max(floors - 1, 1), g, 3);
		}
		if (!q) {
			open_side(s, side_of(L, u0, n0, u1, n1, 1), hd, v0, height, floors - 1, height + 0.15f / std::max(floors - 1, 1), g, 1);
		}
		// Party walls, seen where the next building is lower or stands further back.
		if (h == 0 && s.left) {
			m.panel(side_of(L, u0, n0, u1, n1, 3), 0, -0.5f, hd, top, g.wall.shaded(0.92f));
		}
		if (h == n - 1 && s.right) {
			m.panel(side_of(L, u0, n0, u1, n1, 1), 0, -0.5f, hd, top, g.wall.shaded(0.92f));
		}
		steps(s, front, d.at, 1.3f, v0, stone);
		by_the_door(s, front, d.at, false, v0);
		if (setback > 1.3f && !bays && (s.old_quarter() || s.middle()) && (s.seed + h) % 3) {
			basement(s, front, at(0.66f), std::fmin(part * 0.4f, 2.1f), 0.95f, 0.05f);
		}
		if (s.lod < 2 && s.style != 4) {
			Keep keep(s, false);
			// A stone hood over the door.
			m.box(front, d.at - 0.75f, v0 + 2.62f, 0, d.at + 0.75f, v0 + 2.76f, 0.35f, g.trim, ALL);
		}
		if (s.lod < 2 && s.style == 4) {
			// Light and shade on a new front: a slab over the door on a screen, a band, a fin between two houses.
			Keep keep(s, false);
			const Paint dark(PLAIN, hex(0x3a3e42), METAL);
			const float a = d.at - 0.85f, b = d.at + 0.85f, screen = d.at > part * 0.5f ? b - 0.06f : a;
			m.box(front, a, v0 + 2.66f, 0, b, v0 + 2.78f, 0.95f, dark, ALL);
			m.box(front, screen, v0 - 0.3f, 0, screen + 0.06f, v0 + 2.66f, 0.85f, low.wall.shaded(0.8f), SIDES);
			m.box(front, 0, v0 + height - 0.09f, 0, part, v0 + height + 0.07f, 0.06f, dark, FRONT | TOP | BOTTOM);
			if (h < n - 1) {
				m.box(front, part - 0.1f, v0, 0, part + 0.1f, top, 0.2f, g.wall.shaded(0.9f), ALL);
			}
		} else if (s.lod < 2 && s.style != 2 && g.wall.layer != CLAPBOARD && g.win != W_FRENCH) {
			Keep keep(s, false);
			m.box(front, 0, v0 + height - 0.02f, 0, part, v0 + height + 0.12f, 0.05f, g.trim, FRONT | TOP | BOTTOM);
		}
		// Where one house ends and the next begins: a chimney stack, a pipe.
		if (!flat && s.lod < 2 && s.style != 2 && (h % 2 == 0 || h == n - 1)) {
			Keep keep(s, false);
			float hs = hd * 0.5f;
			ridge = top + hs * roof.pitch;
			chimney(s, L, u1 - (h == n - 1 ? 0.35f : 0.0f), (n0 + n1) * 0.5f + 0.2f, top + 0.8f, ridge + 0.95f, g.wall.layer <= BRICK_BROWN ? g.wall : Paint(BRICK_OLD), 3 + r.i(3), false);
			if (r.chance(0.5f)) {
				aerial(s, L.at(u1 - 0.1f, ridge + 0.7f, (n0 + n1) * 0.5f + 0.2f), 1.6f, 0);
			}
		}
		if (s.near()) {
			Keep keep(s, true);
			m.rod(front.at(0.12f, 0, 0.07f), front.at(0.12f, top - 0.1f, 0.07f), 0.038f, 0.038f, 6, Paint(PLAIN, roof.gutter, GLOSS));
		}
		if (setback > 1.0f && s.lod < 2) {
			Keep keep(s, false);
			// A small yard and a wall to the pavement.
			float street = s.d * 0.5f;
			float x = u0 + d.at;
			s.paving(u0, n1, u1, street, 0.03f, paving_of(s));
			std::vector<Vector2> gap = { Vector2(x - 0.6f, x + 0.6f) };
			front_edge(s, u0 + 0.03f, u1 - 0.03f, street - 0.02f, gap, s.style == 0 || s.style == 5 ? 3 : 1);
			if (s.near()) {
				Keep keep(s, true);
				if (r.chance(0.6f)) {
					bush(s, L.at(u0 + at(0.62f), 0.03f, street - 0.7f), r.f(0.35f, 0.5f), r.chance(0.4f));
				}
				if (r.chance(0.6f)) {
					s.prop(P_WHEELIE, L.at(u0 + at(0.9f), 0.03f, n1 + 0.42f), yaw_of(L.n));
				}
			}
		}
		// A lean-to at the back.
		if (s.d * 0.5f + n0 > 5.0f && s.lod < 2) {
			Keep keep(s, false);
			float e0 = n0 - 3.2f, x0 = mirror ? u0 : u0 + part * 0.45f, x1 = mirror ? u1 - part * 0.45f : u1;
			for (int k = 1; k < 4; k++) {
				Facade e = g;
				e.win = W_CASEMENT;
				int keep = s.lod;
				s.lod = 1;
				wall(s, side_of(L, x0, e0, x1, n0, k), k % 2 ? 3.2f : x1 - x0, 0, 1, 2.5f, 2.4f, e, 0.3f, k % 2);
				s.lod = keep;
			}
			Roof rr = roof;
			rr.eave = 0.15f;
			Frame back = L.turned(2);
			shed_roof(s, back, -x1, -n0, -x0, -e0, 2.5f, 1.0f, rr, g.wall);
		}
	}
	if (flat) {
		flat_roof(s, L, -s.w * 0.5f, n0, s.w * 0.5f, n1, top, 0.6f, f.wall, f.trim, s.style == 3 ? Paint(YARD, hex(0xd8c8a8)) : Paint(FELT));
		if (s.near()) {
			Keep keep(s, true);
			roof_plant(s, L, -s.w * 0.5f, n0, s.w * 0.5f, n1, top, s.style == 3 ? 2 : 0);
		}
	} else {
		// Gables to the street, one for each house or every second one, as a whole row was built.
		int gables = r.chance(s.old_quarter() ? 0.65f : 0.3f) && s.style != 1 ? 1 + r.i(2) : 0, kind = s.style == 5 ? r.i(2) : 2;
		for (int h = 0; gables && h < n; h += gables) {
			street_gable(s, L, -s.w * 0.5f + part * (h + 0.5f), std::fmin(part * (gables == 1 ? 0.72f : 0.9f), 5.0f), n1 + 0.02f, hd * 0.5f, top, f, roof, kind);
		}
		float peak = gable_roof(s, L, -s.w * 0.5f, n0, s.w * 0.5f, n1, top, true, roof, f.wall);
		for (int k = 1; k < 4; k += 2) {
			if (!(k == 1 ? s.right : s.left)) {
				gable_end(s, side_of(L, -s.w * 0.5f, n0, s.w * 0.5f, n1, k), hd, top, peak, f, k);
			}
		}
	}
	s.solid_box(L, -s.w * 0.5f, 0, n0, s.w * 0.5f, top, n1);
	// Yards behind, one for each.
	if (s.d * 0.5f + n0 > 4.0f && s.lod < 2) {
		Keep keep(s, false);
		Color c = hex(0x8a6a48, 1.6f);
		for (int h = 0; h <= n; h++) {
			float u = -s.w * 0.5f + part * h;
			fence(s, L, u, n0, u, -s.d * 0.5f, 1.7f, 1, c);
		}
		fence(s, L, -s.w * 0.5f, -s.d * 0.5f + 0.05f, s.w * 0.5f, -s.d * 0.5f + 0.05f, 1.7f, 1, c);
		for (int h = 0; h < n; h++) {
			if (r.chance(0.35f)) {
				s.tree(L.at(-s.w * 0.5f + part * (h + 0.5f), 0, -s.d * 0.5f + 2.2f), r.f(0.25f, 0.38f), 1);
			}
		}
	}
}

// --- Farms -------------------------------------------------------------------

void build_barn(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	float w = std::fmin(s.w - 1.0f, r.f(13.0f, 20.0f)), d = std::fmin(s.d - 4.0f, r.f(9.0f, 12.0f));
	d = std::fmax(d, 5.0f);
	float n1 = s.d * 0.5f - std::fmin(s.d - d - 0.5f, 4.0f), n0 = n1 - d, u0 = -w * 0.5f, u1 = w * 0.5f;
	int kind = r.i(3); // 0 old timber on stone, 1 steel sheds, 2 stone
	float h = kind == 1 ? r.f(4.6f, 5.6f) : r.f(3.4f, 4.4f);
	Paint wall = kind == 1 ? Paint(CLADDING, r.chance(0.5f) ? hex(0x4a5a4c) : hex(0x8a9096)) : kind == 2 ? Paint(s.style == 3 ? RUBBLE_WARM : RUBBLE) : Paint(BARN, s.style == 5 ? hex(0xb04a3a, 1.6f) : r.chance(0.4f) ? hex(0x9a4a3a, 1.8f) : Color(0.6f, 0.55f, 0.5f));
	Roof roof;
	roof.top = kind == 1 ? Paint(CORRUGATED, hex(0x9aa0a0)) : s.style == 1 || s.style == 3 ? Paint(CLAY, Color(0.62f, 0.66f, 0.7f)) : r.chance(0.5f) ? Paint(CORRUGATED, hex(0x7a5a4a)) : Paint(SLATE, Color(0.58f, 0.66f, 0.82f));
	roof.pitch = kind == 1 ? 0.3f : 0.75f;
	roof.eave = 0.35f;
	roof.edge = Paint(PLAIN, hex(0x4a4a46));
	float base = kind == 0 ? 0.9f : 0.0f;
	for (int k = 0; k < 4; k++) {
		Frame q = side_of(L, u0, n0, u1, n1, k);
		float len = k % 2 ? d : w;
		if (base > 0) {
			m.panel(q, 0, -0.4f, len, base, Paint(RUBBLE), 0.04f, 0.6f, 1.0f);
		}
		if (k == 0) {
			float half = 1.9f, c = len * 0.5f;
			Opening o{ c - half, 0.0f, c + half, std::fmin(h - 0.4f, 3.9f) };
			band(s, q, 0, base > 0 ? 0.0f : -0.4f, len, h, s.near() ? std::vector<Opening>{ o } : std::vector<Opening>(), wall, 0.65f, 1.0f);
			if (s.near()) {
				Keep keep(s, true);
				bool open = r.chance(0.4f);
				reveal(s, q, o, 0.25f, wall, false);
				m.panel(q, o.u0, 0, o.u1, o.v1, open ? Paint(PLAIN, Color(0.01f, 0.01f, 0.012f)) : Paint(BARN, Color(0.5f, 0.45f, 0.4f)), -0.25f);
				Paint brace(BARN, hex(0xd8d4c8));
				for (int e = 0; e < 2; e++) {
					float x0 = open ? (e ? o.u1 : o.u0 - half) : o.u0 + half * e, x1 = x0 + half;
					float z = open ? 0.06f : -0.2f;
					m.box(q, x0 + 0.03f, 0.1f, z, x1 - 0.03f, o.v1 - 0.05f, z + 0.05f, wall.shaded(0.9f), OPEN);
					for (float v : { 0.2f, o.v1 * 0.5f, o.v1 - 0.25f }) {
						m.box(q, x0 + 0.05f, v, z + 0.05f, x1 - 0.05f, v + 0.14f, z + 0.08f, brace, OPEN);
					}
				}
			} else {
				m.panel(q, o.u0, 0, o.u1, o.v1, wall.shaded(0.5f), 0.02f);
			}
		} else {
			m.panel(q, 0, base > 0 ? 0.0f : -0.4f, len, h, wall, 0, 0.65f, 1.0f);
			if (s.near() && k != 2) {
				Keep keep(s, true);
				one_window(s, q, { len * 0.5f - 0.6f, h - 1.3f, len * 0.5f + 0.6f, h - 0.5f }, -0.02f, W_FACTORY, F_DARK, 4);
			}
		}
	}
	gable_roof(s, L, u0, n0, u1, n1, h, true, roof, wall);
	s.solid_box(L, u0, 0, n0, u1, h, n1);
	// The yard.
	Paint yard = r.chance(0.5f) ? Paint(GRAVEL, Color(0.42f, 0.38f, 0.33f)) : Paint(YARD, hex(0x9a968c));
	if (s.d * 0.5f - n1 > 1.0f && s.foot <= 0.0f) {
		m.box(L, u0 - 1.0f, -0.05f, n1, u1 + 1.0f, 0.03f, s.d * 0.5f, yard, OPEN);
	}
	if (s.lod < 2 && s.foot <= 0.0f) {
		Keep keep(s, false);
		// Round bales, a trough, a tank.
		int bales = 2 + r.i(4);
		Paint straw(THATCH, Color(1.0f, 0.86f, 0.5f));
		straw.tint = Color(0.99f, 0.85f, 0.45f);
		for (int k = 0; k < bales; k++) {
			Vector3 c = L.at(u1 - 1.0f - 1.35f * k, 0.62f, n1 + 1.1f);
			m.rod(c - L.n * 0.6f, c + L.n * 0.6f, 0.62f, 0.62f, s.lod ? 6 : 14, straw, true);
			m.rod(c, c - L.n * 0.6f, 0.61f, 0.62f, s.lod ? 6 : 14, straw, true);
		}
		if (bales > 0) {
			s.solid_box(L, u1 - 1.0f - 1.35f * bales + 0.7f, 0, n1 + 0.5f, u1 - 0.3f, 1.2f, n1 + 1.7f);
		}
		if (r.chance(0.5f) && s.w - w > 3.0f) {
			Vector3 p = L.at(u0 - 1.6f, 0, n0 + 2.0f);
			float t = r.f(5.5f, 8.0f);
			m.lathe(p, { Vector2(1.5f, 0), Vector2(1.5f, t), Vector2(0.4f, t + 0.9f), Vector2(0, t + 0.95f) }, s.lod ? 8 : 18, Paint(SEAM, hex(0xb8bcb8)));
			s.solid_box(L, u0 - 2.8f, 0, n0 + 0.8f, u0 - 0.4f, t, n0 + 3.2f);
		}
	}
}

// --- Flats -------------------------------------------------------------------

void build_flats(Site &s) {
	Rng &r = s.rng;
	const Frame &L = s.f;
	Mesher &m = s.m;
	int manner = 0;
	Facade f = city_look(s, manner);
	f.win = manner == 2 ? W_MODERN : f.win == W_PUNCHED ? W_CASEMENT : f.win;
	if (manner == 2 && r.chance(0.4f)) {
		f.wall = r.chance(0.5f) ? Paint(BRICK_BROWN, Color(0.8f, 0.76f, 0.7f)) : Paint(BRICK_YELLOW);
	}
	int floors = s.extra.empty() ? 3 + r.i(manner == 2 ? 5 : 3) : (int)s.extra[0];
	float height = 2.95f, v0 = 0.45f;
	float side = s.w > 16.0f ? r.f(1.2f, 2.4f) : 0.0f;
	if (s.left || s.right) {
		side = 0.0f;
	}
	float d = std::fmin(r.f(11.0f, 13.5f), std::fmax(s.d - 2.0f, 6.0f));
	float setback = s.d - d > 9.0f ? r.f(3.0f, 4.5f) : 0.4f;
	int head = r.i(3), more = 1 + r.i(2); // what stands on its roof
	bool cornered = r.chance(s.old_quarter() || s.middle() ? 0.5f : 0.2f);
	float n1 = s.d * 0.5f - setback, n0 = n1 - d, u0 = -s.w * 0.5f + side, u1 = s.w * 0.5f - side, w = u1 - u0;
	s.face = n1;
	float top = v0 + floors * height + 0.2f;
	Frame front = side_of(L, u0, n0, u1, n1, 0);
	int rail = manner == 2 ? (r.chance(0.5f) ? R_GLASS : R_BARS) : s.style == 2 ? R_TIMBER : s.style == 3 ? R_SOLID : R_WROUGHT;
	Color rail_colour = manner == 2 ? hex(0x3a3e42) : s.style == 3 ? hex(0xe8dcc4) : s.style == 2 ? hex(0x6a452a) : hex(0x1a2020);
	body(s, L, u0, n0, u1, n1, v0, floors, height, manner == 2 ? 3.4f : 2.9f, f, true);
	for (int k = 0; k < 4; k++) {
		m.panel(side_of(L, u0, n0, u1, n1, k), 0, v0 + floors * height, k % 2 ? d : w, top, f.wall); // up to where the roof begins
	}
	// Ground floor: the way in, with windows either side.
	std::vector<Item> items;
	Item way;
	way.at = w * 0.5f;
	way.door = manner == 2 ? D_GLASS : D_GRAND;
	way.w = 1.9f;
	way.h = 2.25f;
	way.fan = manner == 2 ? 0.3f : 0.4f;
	way.c = hex(0x4a3020);
	items.push_back(way);
	int n = std::max(1, (int)((w * 0.5f - 1.5f) / 3.0f));
	for (int k = 0; k < n; k++) {
		for (int g = 0; g < 2; g++) {
			Item it;
			float off = 1.5f + (w * 0.5f - 1.5f) * (k + 0.5f) / n;
			it.at = w * 0.5f + (g ? off : -off);
			items.push_back(it);
		}
	}
	// The ground floor is built of something else than the floors above.
	Facade low = f;
	low.shutters = 0;
	low.flowers = 0.0f;
	if (manner == 2) {
		low.wall = s.seed % 3 == 0 ? Paint(STONE_PANEL, hex(0x8a8c8c)) : s.seed % 3 == 1 ? Paint(BRICK_BROWN, Color(0.5f, 0.47f, 0.44f)) : Paint(PLAIN, hex(0x4a5056), METAL);
	} else if (f.wall.layer != ASHLAR) {
		low.wall = f.wall.layer <= BRICK_BROWN ? Paint(RENDER, hex(0xded6c4)) : Paint(ASHLAR, Color(0.42f, 0.42f, 0.42f));
	}
	storey(s, front, 0, w, v0, height, low, items);
	by_the_door(s, front, w * 0.5f + 0.7f, true, v0);
	steps(s, front, w * 0.5f, 2.8f, v0, Paint(GRANITE, hex(0xa8a6a0)));
	m.box(front, w * 0.5f - 1.7f, v0 + 2.75f, 0, w * 0.5f + 1.7f, v0 + 2.92f, 1.5f, manner == 2 ? Paint(PLAIN, hex(0x3a3e42), METAL) : f.trim, ALL);
	if (s.near()) {
		Keep keep(s, true);
		// House number and a light over the door.
		Paint lamp(PLAIN, hex(0xffe0b0));
		lamp.mode = GLOW;
		lamp.a = 150;
		m.quad(front.at(w * 0.5f - 0.5f, v0 + 2.74f, 0.5f), front.at(w * 0.5f + 0.5f, v0 + 2.74f, 0.5f), front.at(w * 0.5f + 0.5f, v0 + 2.74f, 0.7f), front.at(w * 0.5f - 0.5f, v0 + 2.74f, 0.7f), lamp);
	}
	s.light(front.at(w * 0.5f, v0 + 2.6f, 0.9f), Color(1.0f, 0.82f, 0.6f), 6.0f);
	// Balconies, in stacks.
	if (floors > 2 && s.lod < 2) {
		Keep keep(s, false);
		int stacks = std::max(1, (int)(w / 7.5f));
		for (int k = 0; k < stacks; k++) {
			float c = w * (k + 0.5f) / stacks;
			if (std::fabs(c - w * 0.5f) < 1.2f && stacks > 1) {
				continue;
			}
			float half = manner == 2 ? 1.9f : 1.35f;
			for (int j = 1; j < floors; j++) {
				balcony(s, front, c - half, c + half, v0 + j * height + 0.02f, manner == 2 ? 1.45f : 0.95f, rail, manner == 2 ? Paint(CONCRETE, hex(0xc8c6c0)) : f.trim, rail_colour);
			}
		}
	}
	// Long new fronts: a stairwell of glass standing out, and a frame round every few windows, for light and shade.
	if (manner == 2 && w > 13.0f && floors > 2) {
		bool shaft = s.seed % 5 < 3;
		if (shaft) {
			stair_shaft(s, L, (u0 + u1) * 0.5f, n0, n1, v0 + height + 0.15f, top + 1.9f, s.seed % 2 ? Paint(PLAIN, hex(0x3c4248), METAL) : Paint(BRICK_BROWN, Color(0.55f, 0.5f, 0.46f)));
		}
		if (s.lod < 2) {
			Keep keep(s, false);
			int parts = std::max(2, (int)std::round(w / 7.5f));
			Paint edge = s.seed % 3 == 0 ? Paint(PLAIN, hex(0x50565a), METAL) : f.wall.shaded(0.86f);
			for (int k = 0; k <= parts; k++) {
				float u = 0.15f + (w - 0.3f) * k / parts;
				if (!shaft || std::fabs(u - w * 0.5f) > 1.9f) {
					m.box(front, u - 0.15f, v0 + height, 0, u + 0.15f, top, 0.32f, edge, FRONT | LEFT | RIGHT | BOTTOM);
				}
			}
			for (float v : { v0 + height - 0.12f, top - 0.14f }) {
				m.box(front, 0, v, 0, w, v + 0.24f, 0.36f, edge, FRONT | TOP | BOTTOM | LEFT | RIGHT);
				for (int k = 1; k < 4; k += 2) {
					if (!(k == 1 ? s.right : s.left)) {
						m.box(side_of(L, u0, n0, u1, n1, k), 0, v, 0, d, v + 0.24f, 0.12f, edge, FRONT | TOP | BOTTOM | LEFT | RIGHT);
					}
				}
			}
		}
	}
	// Bands and cornice.
	std::vector<Vector2> plan = plan_of(u0, n0, u1, n1);
	if (s.lod < 2) {
		Keep keep(s, false);
		if (manner != 2) {
			m.moulding(L, plan, true, v0 + height - 0.1f, { Vector2(0, 0), Vector2(0.08f, 0.02f), Vector2(0.08f, 0.2f), Vector2(0, 0.24f) }, f.trim);
			m.moulding(L, plan, true, top - 0.35f, { Vector2(0, 0), Vector2(0.1f, 0.05f), Vector2(0.14f, 0.16f), Vector2(0.36f, 0.24f), Vector2(0.4f, 0.35f), Vector2(0, 0.42f) }, f.trim);
		}
		m.moulding(L, plan, true, 0, { Vector2(0.04f, -0.5f), Vector2(0.04f, v0 - 0.02f), Vector2(0, v0 + 0.02f) }, manner == 2 ? Paint(GRANITE, hex(0x5a5c5e)) : f.trim.shaded(0.8f), 0.7f);
	}
	if (manner == 2 || s.style == 3 || r.chance(0.4f)) {
		flat_roof(s, L, u0, n0, u1, n1, top, 0.8f, f.wall, manner == 2 ? Paint(PLAIN, hex(0x4a4e52), METAL) : f.trim, s.style == 3 ? Paint(YARD, hex(0xd0c0a0)) : Paint(FELT));
		if (head > 0 && floors > 2 && manner == 2) {
			// Fewer homes on top, set back behind a terrace over a part of the length or all of it.
			float a = head == 1 ? u0 : u0 + w * (s.seed & 1 ? 0.0f : 0.42f), b = head == 1 ? u1 : a + w * 0.58f;
			float high = set_back(s, L, a, n0, b, n1, top, more, f, false, false);
			roof_plant(s, L, a + 1.8f, n0 + 1.0f, b - 1.8f, n1 - 3.0f, high, 0);
		} else {
			roof_plant(s, L, u0 + 0.6f, n0 + 0.6f, u1 - 0.6f, n1 - 0.6f, top, s.style == 3 ? 2 : 0);
		}
	} else {
		if (cornered && !(s.left && s.right)) {
			float size = 1.8f, u = s.left ? u1 - size * 0.4f : u0 + size * 0.4f;
			turret(s, L, u, n1 - size * 0.4f, size, v0 + height + 0.4f, top, floors - 1, height, f, s.style == 2 ? 2 : more - 1, Paint(SEAM, hex(more == 1 ? 0x5c666c : 0x6a9a86)));
		}
		Roof roof;
		Facade ignored = home_look(s, roof, true);
		roof.eave = 0.5f;
		if (r.chance(0.5f) && s.style != 1) {
			mansard_roof(s, L, u0, n0, u1, n1, top, roof, 2.6f, f, true);
		} else {
			if (head > 0) {
				street_gable(s, L, (u0 + u1) * 0.5f, std::fmin(w * 0.34f, 7.0f), n1 + 0.02f, d * 0.5f, top, f, roof, s.style == 0 || s.style == 2 ? 2 : head - 1);
			}
			float ridge = hip_roof(s, L, u0, n0, u1, n1, top, roof);
			if (s.lod < 2) {
				Keep keep(s, false);
				for (float t : { 0.28f, 0.72f }) {
					chimney(s, L, u0 + w * t, (n0 + n1) * 0.5f + 0.6f, top + 1.0f, ridge + 0.8f, f.wall.layer <= BRICK_BROWN ? f.wall : Paint(BRICK_OLD), 4, true);
				}
			}
		}
	}
	// Grass, hedges and a path in front; bicycles; a yard with cars behind.
	float street = s.d * 0.5f;
	if (setback > 2.0f && s.lod < 2) {
		Keep keep(s, false);
		s.paving(-1.4f, n1, 1.4f, street, 0.04f, paving_of(s));
		hedge(s, L, -s.w * 0.5f + 0.1f, street - 0.8f, -1.9f, street - 0.15f, 0.9f);
		hedge(s, L, 1.9f, street - 0.8f, s.w * 0.5f - 0.1f, street - 0.15f, 0.9f);
		bicycle_stand(s, L.moved(3.6f, 0.0f, n1 + 1.2f), 4);
		if (s.near()) {
			Keep small(s, true);
			// Beds along the wall.
			for (float u = u0 + 0.9f; u < u1 - 0.6f; u += 1.15f) {
				if (std::fabs(u - (u0 + u1) * 0.5f) > 2.2f && r.chance(0.7f)) {
					bush(s, L.at(u, 0.02f, n1 + 0.55f), r.f(0.28f, 0.45f), r.chance(0.45f));
				}
			}
		}
		for (int k = 0; k < 2; k++) {
			if (s.w > 18.0f) {
				s.tree(L.at((k ? 1 : -1) * s.w * 0.33f, 0, street - 2.2f), r.f(0.3f, 0.42f), s.style == 3 ? 3 : 1);
			}
		}
	} else if (s.lod < 2) {
		Keep keep(s, false);
		s.paving(-s.w * 0.5f, n1, s.w * 0.5f, street, 0.03f, paving_of(s));
	}
	float back = n0 + s.d * 0.5f;
	if (back > 5.0f) {
		s.ground(L, -s.w * 0.5f + 0.2f, -s.d * 0.5f + 0.2f, s.w * 0.5f - 0.2f, n0, 0.03f, Paint(ASPHALT, Color(0.62f, 0.62f, 0.62f)));
		if (s.lod < 2) {
			Keep keep(s, false);
			for (float u = -s.w * 0.5f + 1.0f; u < s.w * 0.5f - 0.5f; u += 2.5f) {
				parked_line(s, L.moved(0, 0.036f), u, -s.d * 0.5f + 0.4f, u, -s.d * 0.5f + 5.0f);
			}
		}
	}
}

} // namespace kit
