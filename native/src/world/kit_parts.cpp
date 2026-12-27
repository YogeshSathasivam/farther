#include "kit_parts.h"

#include <algorithm>

namespace kit {

//             name             w     h     sill  depth  cols rows bar    frame  room       lit   curt  blind  spand tint  kind  -
const Window WINDOWS[W_COUNT] = {
	{ "sash", 1.05f, 1.75f, 0.75f, 0.13f, 2, 4, 0.022f, 0.06f, ROOM_HOME, 0.62f, 0.5f, 0.25f, 0, 0.0f, 1, 0 },
	{ "sash_small", 0.95f, 1.35f, 0.85f, 0.12f, 2, 2, 0.022f, 0.06f, ROOM_HOME, 0.6f, 0.55f, 0.2f, 0, 0.0f, 1, 0 },
	{ "casement", 1.2f, 1.25f, 0.95f, 0.1f, 2, 1, 0.05f, 0.06f, ROOM_HOME, 0.6f, 0.5f, 0.25f, 0, 0.0f, 0, 0 },
	{ "casement_wide", 1.85f, 1.3f, 0.9f, 0.1f, 3, 1, 0.05f, 0.06f, ROOM_HOME, 0.65f, 0.5f, 0.25f, 0, 0.0f, 0, 0 },
	{ "french", 1.1f, 2.15f, 0.12f, 0.2f, 2, 3, 0.03f, 0.055f, ROOM_HOME, 0.6f, 0.6f, 0.1f, 0, 0.0f, 0, 0 },
	{ "modern", 1.6f, 1.75f, 0.55f, 0.18f, 2, 1, 0.05f, 0.065f, ROOM_HOME, 0.62f, 0.55f, 0.35f, 0, 0.1f, 2, 0 },
	{ "ribbon", 0.0f, 1.65f, 0.95f, 0.16f, 2, 1, 0.045f, 0.05f, ROOM_OFFICE, 0.6f, 0.0f, 0.4f, 0, 0.25f, 2, 0 },
	{ "punched", 1.45f, 1.9f, 0.75f, 0.24f, 1, 1, 0.04f, 0.05f, ROOM_OFFICE, 0.6f, 0.0f, 0.4f, 0, 0.2f, 2, 0 },
	{ "curtain", 0.0f, 0.0f, 0.0f, 0.06f, 1, 1, 0.04f, 0.025f, ROOM_OFFICE, 0.6f, 0.0f, 0.3f, 0.8f, 0.45f, 2, 0 },
	{ "curtain_dark", 0.0f, 0.0f, 0.0f, 0.06f, 1, 1, 0.04f, 0.025f, ROOM_OFFICE, 0.55f, 0.0f, 0.3f, 0.55f, 0.75f, 2, 0 },
	{ "small", 0.9f, 1.05f, 0.95f, 0.18f, 2, 2, 0.035f, 0.06f, ROOM_HOME, 0.6f, 0.5f, 0.1f, 0, 0.0f, 0, 0 },
	{ "bath", 0.6f, 0.7f, 1.35f, 0.1f, 1, 1, 0.03f, 0.05f, ROOM_HOME, 0.3f, 0.0f, 0.7f, 0, 0.0f, 0, 0 },
	{ "dormer", 0.0f, 0.0f, 0.0f, 0.08f, 2, 2, 0.035f, 0.06f, ROOM_HOME, 0.5f, 0.5f, 0.2f, 0, 0.0f, 0, 0 },
	{ "factory", 0.0f, 0.0f, 0.0f, 0.12f, 5, 5, 0.03f, 0.05f, ROOM_WORKS, 0.7f, 0.0f, 0.0f, 0, 0.15f, 2, 0 },
	{ "school", 2.1f, 1.7f, 0.85f, 0.14f, 3, 2, 0.05f, 0.06f, ROOM_SCHOOL, 0.25f, 0.0f, 0.3f, 0, 0.1f, 0, 0 },
	{ "patio", 2.4f, 2.15f, 0.05f, 0.12f, 2, 1, 0.06f, 0.07f, ROOM_HOME, 0.7f, 0.55f, 0.2f, 0, 0.05f, 2, 0 },
	{ "balcony", 1.7f, 2.15f, 0.08f, 0.16f, 2, 1, 0.06f, 0.06f, ROOM_HOME, 0.62f, 0.5f, 0.2f, 0, 0.05f, 2, 0 },
	{ "hotel", 1.6f, 1.8f, 0.6f, 0.18f, 1, 1, 0.04f, 0.05f, ROOM_HOTEL, 0.5f, 0.7f, 0.1f, 0, 0.15f, 2, 0 },
	{ "strip", 0.0f, 0.0f, 0.0f, 0.08f, 1, 1, 0.05f, 0.05f, ROOM_WORKS, 0.7f, 0.0f, 0.0f, 0, 0.2f, 2, 0 },
	{ "ward", 1.9f, 1.6f, 0.85f, 0.14f, 2, 1, 0.045f, 0.05f, ROOM_WARD, 0.8f, 0.2f, 0.4f, 0, 0.15f, 2, 0 },
	{ "bay", 0.0f, 0.0f, 0.0f, 0.06f, 2, 2, 0.03f, 0.06f, ROOM_HOME, 0.68f, 0.5f, 0.2f, 0, 0.0f, 1, 0 },
	{ "tall", 0.0f, 0.0f, 0.0f, 0.1f, 2, 4, 0.04f, 0.05f, ROOM_STAIR, 0.9f, 0.0f, 0.0f, 0, 0.1f, 2, 0 },
};

float yaw_of(const Vector3 &n) {
	return std::atan2(n.x, n.z);
}

void Site::solid_box(const Frame &w, float u0, float v0, float n0, float u1, float v1, float n1) {
	Vector3 c = w.at((u0 + u1) * 0.5f, (v0 + v1) * 0.5f, (n0 + n1) * 0.5f);
	out.boxes.insert(out.boxes.end(), { c.x, c.y, c.z, yaw_of(w.n), std::fabs(u1 - u0), std::fabs(v1 - v0), std::fabs(n1 - n0) });
}

void Site::prop(int kind, const Vector3 &at, float yaw) {
	out.props.insert(out.props.end(), { (float)kind, at.x, at.y, at.z, yaw, rng.f() });
}

void Site::light(const Vector3 &at, Color c, float reach) {
	out.lights.insert(out.lights.end(), { at.x, at.y, at.z, c.r, c.g, c.b, reach });
}

void Site::door(const Frame &w, float u) {
	Vector3 p = w.at(u, 0.0f, 0.6f);
	out.doors.insert(out.doors.end(), { p.x, p.y, p.z, yaw_of(w.n) });
}

void Site::seat(const Frame &w) {
	out.benches.insert(out.benches.end(), { w.o.x, w.o.y, w.o.z, yaw_of(w.n) });
}

void Site::tree(const Vector3 &at, float size, int kind) {
	out.trees.insert(out.trees.end(), { at.x, at.y, at.z, size, (float)kind });
}

// The same curve as WorldGen::road_query gives the ground beside a street.
float Site::lie(float u, float n) const {
	if (!slopes()) {
		return 0.0f;
	}
	float t = std::fmin(std::fmax(u / w + 0.5f, 0.0f), 1.0f), front = t < 0.5f ? fl + (fm - fl) * t * 2.0f : fm + (fr - fm) * (t * 2.0f - 1.0f), back = d * 0.5f - n;
	if (kerbside) {
		return front;
	}
	float g = (back - 0.4f) / std::fmin(std::fmax(std::fabs(front) * 2.2f, 3.0f), 11.0f);
	g = std::fmin(std::fmax(g, 0.0f), 1.0f);
	return front * (1.0f - g * g * (3.0f - 2.0f * g));
}

// Where a piece of ground has to be cut across to follow the way up or down to the pavement.
static std::vector<float> cuts(const Site &s, float n0, float n1) {
	std::vector<float> list = { n0 };
	if (s.slopes() && !s.kerbside && s.lod < 2) {
		float blend = std::fmin(std::fmax(std::fmax(std::fabs(s.fm), std::fmax(std::fabs(s.fl), std::fabs(s.fr))) * 2.2f, 3.0f), 11.0f);
		for (float t : { 1.0f, 0.75f, 0.5f, 0.25f, 0.0f }) {
			float n = s.d * 0.5f - 0.4f - blend * t;
			if (n > n0 + 0.15f && n < n1 - 0.15f) {
				list.push_back(n);
			}
		}
	}
	list.push_back(n1);
	return list;
}

// Whether a piece has to be cut in two, because the pavement before it bends in the middle of the lot.
float Site::under(float u, float n) const {
	const int nu = (int)lay[0], nn = (int)lay[1];
	const float x = std::fmin(std::fmax((u - lay[2]) / lay[4], 0.0f), nu - 1.001f), y = std::fmin(std::fmax((n - lay[3]) / lay[5], 0.0f), nn - 1.001f);
	const int i = (int)x, k = (int)y;
	const float *h = &lay[6 + nu * 6 + k * nu + i];
	const float a = h[0] + (h[1] - h[0]) * (x - i), b = h[nu] + (h[nu + 1] - h[nu]) * (x - i);
	return a + (b - a) * (y - k);
}

float Site::reach(float u, bool pavement) const {
	const int nu = (int)lay[0];
	const float x = std::fmin(std::fmax((u - lay[2]) / lay[4], 0.0f), nu - 1.001f);
	const int i = (int)x;
	const float *e = &lay[6 + (pavement ? 0 : nu) + i];
	if (e[0] > 1e5f || e[1] > 1e5f) {
		return 1e6f;
	}
	return e[0] + (e[1] - e[0]) * (x - i);
}

float Site::edge(float u, int which) const {
	const int nu = (int)lay[0];
	const float x = std::fmin(std::fmax((u - lay[2]) / lay[4], 0.0f), nu - 1.001f);
	const float *e = &lay[6 + (2 + which) * nu + (int)x];
	return e[0] + (e[1] - e[0]) * (x - (int)x);
}

bool Site::drive(float u0, float u1, float n0, const Paint &pt, bool wheels, float stand0, float stand1) {
	const float over = 0.045f, skirt = 0.7f, c = (u0 + u1) * 0.5f, thin = 0.012f;
	// Out to the pavement on foot, and on wheels over it and down its kerb.
	const float paved = reach(c, true), tarmac = reach(c, false);
	const bool kerb = paved < tarmac - 0.3f && tarmac < 1e5f;
	const float n1 = paved > 1e5f ? d * 0.5f : !kerb ? tarmac + 0.06f : wheels ? tarmac + 0.42f : paved + 0.04f;
	std::vector<float> at = { n0 };
	const bool stands = stand1 > stand0;
	for (float n = n0 + 1.0f; n < n1 - 0.4f; n += 1.0f) {
		at.push_back(n);
	}
	at.push_back(n1);
	if (kerb && wheels) {
		at.push_back(paved);
		at.push_back(tarmac - 0.01f);
	} else if (tarmac < 1e5f && !kerb) {
		at.push_back(n1 - 0.6f);
	}
	if (stands) {
		at.push_back(stand0);
		at.push_back(stand1);
	}
	std::sort(at.begin(), at.end());
	at.erase(std::unique(at.begin(), at.end(), [](float a, float b) { return b - a < 0.05f; }), at.end());
	// As high as the ground under it anywhere from side to side near each place, so that no grass comes through.
	std::vector<float> l(at.size()), r(at.size());
	const float middle_paved = paved, middle_tarmac = tarmac;
	// The street may run at an angle to the drive: the rows turn towards it, so that each side comes to the kerb with its own row.
	std::vector<float> ln = at, rn = at;
	if (tarmac < 1e5f) {
		const float start = stands ? std::fmax(n0, stand1) : n0, way = std::fmin(paved, tarmac) - start;
		for (int side = 0; side < 2 && way > 0.5f; side++) {
			const float u = side ? u1 : u0, own = reach(u, true);
			if (own > 1e5f || reach(u, false) > 1e5f) {
				continue;
			}
			const float turn = std::fmin(std::fmax(own - paved, -way * 0.6f), 1.5f);
			for (size_t i = 0; i < at.size(); i++) {
				(side ? rn : ln)[i] += turn * std::fmin(std::fmax((at[i] - start) / way, 0.0f), 1.0f);
			}
		}
	}
	auto top = [&](float u, float n) {
		float paved = reach(u, true), tarmac = reach(u, false);
		if (paved > 1e5f || tarmac > 1e5f) {
			paved = middle_paved;
			tarmac = middle_tarmac;
		}
		// The grid is too wide for a kerb: there the edges say how high it is.
		if (tarmac < 1e5f && n > tarmac) {
			return edge(u, kerb ? 3 : 2) + thin;
		}
		if (kerb && n > paved - 0.01f) {
			return edge(u, 0) + (edge(u, 1) - edge(u, 0)) * std::fmin((n - paved) / (tarmac - paved), 1.0f) + thin;
		}
		return under(u, n) + over;
	};
	for (size_t i = 0; i < at.size(); i++) {
		l[i] = top(u0, ln[i]);
		r[i] = top(u1, rn[i]);
		const float hump = at[i] > std::fmin(paved, tarmac) - 0.02f ? 0.0f : std::fmax(top(c, at[i]) - (l[i] + r[i]) * 0.5f, 0.0f), door = std::fmin(std::fmax(1.0f - (at[i] - n0) / 2.5f, 0.0f), 1.0f);
		l[i] += hump;
		r[i] += hump;
		if (wheels) {
			l[i] += (std::fmax(0.035f, l[i]) - l[i]) * door; // level with the floor of the garage
			r[i] += (std::fmax(0.035f, r[i]) - r[i]) * door;
		}
	}
	// Nor between two places, where the ground may bulge.
	for (size_t i = 0; i + 1 < at.size(); i++) {
		if (at[i + 1] > std::fmin(paved, tarmac) - 0.02f) {
			break;
		}
		float more = 0.0f;
		for (float g : { 0.25f, 0.5f, 0.75f }) {
			const float n = at[i] + (at[i + 1] - at[i]) * g, nl = ln[i] + (ln[i + 1] - ln[i]) * g, nr = rn[i] + (rn[i + 1] - rn[i]) * g, a = l[i] + (l[i + 1] - l[i]) * g, b = r[i] + (r[i + 1] - r[i]) * g;
			more = std::fmax(more, std::fmax(top(u0, nl) - a, std::fmax(top(u1, nr) - b, top(c, n) - (a + b) * 0.5f)));
		}
		l[i] += more;
		r[i] += more;
		l[i + 1] += more;
		r[i + 1] += more;
	}
	bool good = stands;
	if (stands) {
		// One flat piece, level from side to side as far as the ground is.
		float a = 0, b = 0, tilt = 0, n = 0;
		for (size_t i = 0; i < at.size(); i++) {
			if (at[i] > stand0 - 0.02f && at[i] < stand1 + 0.02f) {
				tilt += r[i] - l[i];
				n += 1.0f;
			}
		}
		tilt /= std::fmax(n, 1.0f);
		auto mid = [&](float x) {
			for (size_t i = 0; i + 1 < at.size(); i++) {
				if (x <= at[i + 1] + 0.001f) {
					const float g = std::fmax((x - at[i]) / (at[i + 1] - at[i]), 0.0f);
					return (l[i] + r[i]) * 0.5f + ((l[i + 1] + r[i + 1]) - (l[i] + r[i])) * 0.5f * g;
				}
			}
			return (l.back() + r.back()) * 0.5f;
		};
		a = mid(stand0);
		b = mid(stand1);
		float lift = 0.0f, low = 0.0f;
		for (size_t i = 0; i < at.size(); i++) {
			if (at[i] > stand0 - 0.02f && at[i] < stand1 + 0.02f) {
				const float y = a + (b - a) * (at[i] - stand0) / (stand1 - stand0);
				lift = std::fmax(lift, std::fmax(l[i] - (y - tilt * 0.5f), r[i] - (y + tilt * 0.5f)));
				low = std::fmin(low, std::fmin(l[i] - (y - tilt * 0.5f), r[i] - (y + tilt * 0.5f)));
			}
		}
		const float slope = (b - a) / (stand1 - stand0);
		good = lift - low < 0.3f && std::fabs(slope) < 0.17f && std::fabs(tilt) / (u1 - u0) < 0.1f;
		if (good) {
			for (size_t i = 0; i < at.size(); i++) {
				if (at[i] > stand0 - 0.02f && at[i] < stand1 + 0.02f) {
					const float y = a + slope * (at[i] - stand0) + lift;
					l[i] = y - tilt * 0.5f;
					r[i] = y + tilt * 0.5f;
				}
			}
		}
	}
	const size_t from = m.pos.size();
	for (size_t i = 0; i + 1 < at.size(); i++) {
		const float n = ln[i], k = ln[i + 1], n2 = rn[i], k2 = rn[i + 1];
		const Vector3 a = f.at(u0, l[i + 1], k), b = f.at(u1, r[i + 1], k2), e = f.at(u1, r[i], n2), g = f.at(u0, l[i], n);
		m.quad(a, b, e, g, Vector2(u0, -k), Vector2(u1, -k2), Vector2(u1, -n2), Vector2(u0, -n), pt);
		const Paint side = pt.shaded(0.75f);
		m.quad(f.at(u0, l[i] - skirt, n), f.at(u0, l[i + 1] - skirt, k), a, g, side);
		m.quad(f.at(u1, r[i + 1] - skirt, k2), f.at(u1, r[i] - skirt, n2), e, b, side);
		if (wheels) {
			laid.insert(laid.end(), { a, e, b, a, g, e });
		}
	}
	m.quad(f.at(u0, l.back() - skirt, ln.back()), f.at(u1, r.back() - skirt, rn.back()), f.at(u1, r.back(), rn.back()), f.at(u0, l.back(), ln.back()), pt.shaded(0.75f));
	settled.push_back({ from, m.pos.size() });
	if (wheels && tarmac < 1e5f) {
		const Vector3 a = f.at(c, (l[0] + r[0]) * 0.5f, n0), b = f.at(c, (l.back() + r.back()) * 0.5f, (ln.back() + rn.back()) * 0.5f);
		out.drives.insert(out.drives.end(), { a.x, a.y, a.z, b.x, b.y, b.z });
	}
	return good;
}

static bool bends(const Site &s, float u0, float u1) {
	return s.lod < 2 && u0 < -0.2f && u1 > 0.2f && std::fabs(s.fm - (s.fl + s.fr) * 0.5f) > 0.03f;
}

void Site::paving(float u0, float n0, float u1, float n1, float v, const Paint &pt) {
	if (bends(*this, u0, u1)) {
		paving(u0, n0, 0.0f, n1, v, pt);
		paving(0.0f, n0, u1, n1, v, pt);
		return;
	}
	std::vector<float> at = cuts(*this, n0, n1);
	if (at.size() < 3) {
		m.box(f, u0, -0.05f, n0, u1, v, n1, pt, OPEN);
		return;
	}
	for (size_t i = 0; i + 1 < at.size(); i++) {
		m.box(f, u0, -0.05f, at[i], u1, v, at[i + 1], pt, LEFT | RIGHT | (i + 2 == at.size() ? FRONT : 0));
		m.deck(f, u0, at[i], u1, at[i + 1], v, pt); // so that the pattern runs on
	}
}

void Site::ground(const Frame &w, float u0, float n0, float u1, float n1, float v, const Paint &pt) {
	if (bends(*this, u0, u1) && (w.n - f.n).length_squared() < 1e-6f) {
		ground(w, u0, n0, 0.0f, n1, v, pt);
		ground(w, 0.0f, n0, u1, n1, v, pt);
		return;
	}
	// Only a piece that lies as the lot does reaches the street.
	std::vector<float> at = (w.n - f.n).length_squared() < 1e-6f ? cuts(*this, n0, n1) : std::vector<float>{ n0, n1 };
	for (size_t i = 0; i + 1 < at.size(); i++) {
		m.deck(w, u0, at[i], u1, at[i + 1], v, pt);
		Vector3 a = w.at(u0, v, at[i + 1]), b = w.at(u1, v, at[i + 1]), c = w.at(u1, v, at[i]), e = w.at(u0, v, at[i]);
		out.faces.insert(out.faces.end(), { a, c, b, a, e, c });
	}
}

uint8_t window_code(const Facade &f) {
	return (uint8_t)((f.win & 63) | (f.frame << 6));
}

Frame side_of(const Frame &w, float u0, float n0, float u1, float n1, int which) {
	switch (which & 3) {
		case 0: return { w.at(u0, 0, n1), w.r, w.up, w.n };
		case 1: return { w.at(u1, 0, n1), -w.n, w.up, w.r };
		case 2: return { w.at(u1, 0, n0), -w.r, w.up, -w.n };
	}
	return { w.at(u0, 0, n0), w.n, w.up, -w.r };
}

void band(Site &s, const Frame &w, float u0, float v0, float u1, float v1, const std::vector<Opening> &holes, const Paint &pt, float ao_low, float ao_high) {
	const float lap = 0.002f; // neighbours overlap by a hair, so that no light shows between them
	auto shade = [&](float v) { return ao_low + (ao_high - ao_low) * std::fmin(std::fmax((v - v0) / std::fmax(v1 - v0, 0.01f), 0.0f), 1.0f); };
	float at = u0;
	for (const Opening &o : holes) {
		if (o.u0 > at) {
			s.m.panel(w, at, v0, o.u0, v1, pt, 0.0f, ao_low, ao_high);
		}
		if (o.v0 > v0) {
			s.m.panel(w, o.u0 - lap, v0, o.u1 + lap, o.v0, pt, 0.0f, ao_low, shade(o.v0));
		}
		if (o.v1 < v1) {
			s.m.panel(w, o.u0 - lap, o.v1, o.u1 + lap, v1, pt, 0.0f, shade(o.v1), ao_high);
		}
		at = std::fmax(at, o.u1);
	}
	if (at < u1) {
		s.m.panel(w, at, v0, u1, v1, pt, 0.0f, ao_low, ao_high);
	}
}

void reveal(Site &s, const Frame &w, const Opening &o, float depth, const Paint &pt, bool floor) {
	Mesher &m = s.m;
	float h = o.v1 - o.v0, b = o.u1 - o.u0;
	Vector2 z(0, 0);
	auto q = [&](Vector3 a, Vector3 c, Vector3 d, Vector3 e, float x, float y, float ao) {
		m.quad(a, c, d, e, Vector2(o.u0, o.v0), Vector2(o.u0 + x, o.v0), Vector2(o.u0 + x, o.v0 + y), Vector2(o.u0, o.v0 + y), pt, ao, ao);
	};
	q(w.at(o.u0, o.v0, 0), w.at(o.u0, o.v0, -depth), w.at(o.u0, o.v1, -depth), w.at(o.u0, o.v1, 0), depth, h, 0.8f);
	q(w.at(o.u1, o.v0, -depth), w.at(o.u1, o.v0, 0), w.at(o.u1, o.v1, 0), w.at(o.u1, o.v1, -depth), depth, h, 0.8f);
	q(w.at(o.u0, o.v1, -depth), w.at(o.u1, o.v1, -depth), w.at(o.u1, o.v1, 0), w.at(o.u0, o.v1, 0), b, depth, 0.6f);
	if (floor) {
		q(w.at(o.u0, o.v0, 0), w.at(o.u1, o.v0, 0), w.at(o.u1, o.v0, -depth), w.at(o.u0, o.v0, -depth), b, depth, 0.95f);
	}
	(void)z;
}

static Paint pane(uint8_t code) {
	Paint p(PLAIN);
	p.mode = PANE;
	p.a = code;
	return p;
}

void one_window(Site &s, const Frame &w, const Opening &o, float depth, uint8_t kind, uint8_t frame, uint8_t extra) {
	float b = o.u1 - o.u0, h = o.v1 - o.v0;
	Vector2 size(b, h);
	// Not from the building's own dice: this is not drawn at every distance, and the rest must not change with it.
	Vector2 from(b * extra, h * (1 + Rng((uint64_t)s.seed * 31u + extra).i(9)));
	s.m.quad(w.at(o.u0, o.v0, -depth), w.at(o.u1, o.v0, -depth), w.at(o.u1, o.v1, -depth), w.at(o.u0, o.v1, -depth), from, from + Vector2(b, 0), from + size, from + Vector2(0, h), pane((uint8_t)(kind | (frame << 6))), 1.0f, 1.0f, size);
}

void dress_window(Site &s, const Frame &w, const Opening &o, const Facade &f) {
	Keep keep(s, true);
	Mesher &m = s.m;
	const Paint &t = f.trim;
	if (f.sill) {
		m.box(w, o.u0 - 0.07f, o.v0 - 0.08f, -0.02f, o.u1 + 0.07f, o.v0, 0.07f, t, FRONT | LEFT | RIGHT | TOP | BOTTOM);
	}
	if (f.surround == 1) {
		float b = 0.13f, j = 0.035f;
		m.box(w, o.u0 - b, o.v0, 0, o.u0, o.v1, j, t, FRONT | LEFT);
		m.box(w, o.u1, o.v0, 0, o.u1 + b, o.v1, j, t, FRONT | RIGHT);
		m.box(w, o.u0 - b, o.v1, 0, o.u1 + b, o.v1 + b, j, t, FRONT | LEFT | RIGHT | TOP);
	} else if (f.surround == 2 || f.surround == 3) {
		m.box(w, o.u0 - 0.14f, o.v1, 0, o.u1 + 0.14f, o.v1 + 0.2f, 0.02f, t, FRONT | LEFT | RIGHT | TOP);
		if (f.surround == 3) {
			m.box(w, o.u0 - 0.2f, o.v1 + 0.2f, 0, o.u1 + 0.2f, o.v1 + 0.3f, 0.14f, t, FRONT | LEFT | RIGHT | TOP | BOTTOM);
			m.box(w, o.u0 - 0.13f, o.v0, 0, o.u0, o.v1, 0.03f, t, FRONT | LEFT);
			m.box(w, o.u1, o.v0, 0, o.u1 + 0.13f, o.v1, 0.03f, t, FRONT | RIGHT);
		}
	} else if (f.surround == 4) {
		// Bricks on end over the window: the same bricks, turned.
		float a = o.u0 - 0.1f, b = o.u1 + 0.1f, c = o.v1, d = o.v1 + 0.22f;
		Paint p = f.wall.shaded(0.86f);
		m.quad(w.at(a, c, 0.006f), w.at(b, c, 0.006f), w.at(b, d, 0.006f), w.at(a, d, 0.006f), Vector2(c, a), Vector2(c, b), Vector2(d, b), Vector2(d, a), p);
	}
	if (f.shutters == 1) {
		float b = (o.u1 - o.u0) * 0.5f;
		Paint p(SHUTTER, f.shutter);
		m.box(w, o.u0 - b - 0.03f, o.v0 + 0.02f, 0.01f, o.u0 - 0.03f, o.v1 - 0.02f, 0.05f, p, SIDES);
		m.box(w, o.u1 + 0.03f, o.v0 + 0.02f, 0.01f, o.u1 + b + 0.03f, o.v1 - 0.02f, 0.05f, p, SIDES);
	}
	if (f.flowers > 0.0f && s.rng.chance(f.flowers)) {
		float a = o.u0 + 0.05f, b = o.u1 - 0.05f;
		m.box(w, a, o.v0, 0.02f, b, o.v0 + 0.17f, 0.2f, Paint(PLAIN, hex(0x5a3a28)), SIDES | BOTTOM);
		Paint fl(FLOWERS);
		fl.layer = 0;
		fl.a = FLOWERS;
		static const uint32_t petals[] = { 0xc8283a, 0xd84a7a, 0xe6d8e0, 0xd86a28, 0x8a4ab0 };
		fl.tint = hex(s.rng.pick(petals));
		float off = s.rng.f() * 4.0f;
		for (int k = 0; k < 2; k++) {
			float out = 0.08f + 0.09f * k;
			s.cut.quad(w.at(a, o.v0 + 0.1f, out), w.at(b, o.v0 + 0.1f, out), w.at(b, o.v0 + 0.42f, out + 0.06f * k), w.at(a, o.v0 + 0.42f, out + 0.06f * k), Vector2(off, 0), Vector2(off + b - a, 0), Vector2(off + b - a, 0.32f), Vector2(off, 0.32f), fl, 0.8f, 1.0f);
		}
	}
	if (f.units > 0.0f && s.rng.chance(f.units)) {
		float a = o.u0 + 0.1f;
		m.box(w, a, o.v0 - 0.72f, 0.05f, a + 0.78f, o.v0 - 0.18f, 0.34f, Paint(PLAIN, hex(0xd8d8d2)), ALL);
		m.panel(w, a + 0.08f, o.v0 - 0.66f, a + 0.54f, o.v0 - 0.24f, Paint(SHUTTER, hex(0x606468)), 0.345f);
	}
}

void windows(Site &s, const Frame &w, float u0, float v0, int nx, int ny, float bay, float storey, const Facade &f, float ao_low) {
	if (nx < 1 || ny < 1) {
		return;
	}
	const Window &k = WINDOWS[f.win];
	float u1 = u0 + bay * nx, v1 = v0 + storey * ny;
	Paint grid = f.wall;
	grid.mode = GRID;
	grid.a = window_code(f);
	Vector2 cell(bay, storey);
	if (s.lod > 0 || k.h <= 0.0f) {
		// The shader draws the windows.
		s.m.quad(w.at(u0, v0), w.at(u1, v0), w.at(u1, v1), w.at(u0, v1), Vector2(0, 0), Vector2(u1 - u0, 0), Vector2(u1 - u0, v1 - v0), Vector2(0, v1 - v0), grid, ao_low, 1.0f, cell);
		if (s.lod == 0 && k.h <= 0.0f) {
			Keep keep(s, true);
			// Glass wall: upright and level bars stand out from it.
			Paint bar(PLAIN, f.frame == F_DARK ? hex(0x23272b) : hex(0xb8bcc0), METAL);
			for (int i = 0; i <= nx; i++) {
				float u = u0 + bay * i;
				s.m.box(w, u - 0.03f, v0, 0, u + 0.03f, v1, f.win == W_CURTAIN_DARK ? 0.16f : 0.07f, bar, i == 0 || i == nx ? SIDES : FRONT | LEFT | RIGHT);
			}
			for (int j = 0; j <= ny; j++) {
				float v = v0 + storey * j;
				s.m.box(w, u0, v - 0.03f, 0, u1, v + 0.03f, 0.05f, bar, FRONT | TOP | BOTTOM);
			}
		}
		return;
	}
	bool ribbon = k.w <= 0.0f;
	const float corner = 0.12f; // where two bands of glass meet at a corner stands a post, or one would look through it
	if (ribbon) {
		s.m.panel(w, u0, v0, u0 + corner, v0 + storey * ny, f.wall, 0.0f, ao_low, 1.0f);
		s.m.panel(w, u1 - corner, v0, u1, v0 + storey * ny, f.wall, 0.0f, ao_low, 1.0f);
	}
	float half = ribbon ? bay * 0.5f : std::fmin(k.w, bay - 0.3f) * 0.5f;
	Paint glass = pane(window_code(f));
	Paint side = f.surround == 1 || f.surround == 3 ? f.trim : f.wall;
	for (int j = 0; j < ny; j++) {
		float y = v0 + storey * j;
		float a = y + k.sill, b = std::fmin(y + k.sill + k.h, y + storey - 0.12f);
		float shade = j == 0 ? ao_low : 1.0f;
		s.m.panel(w, u0, y, u1, a + 0.002f, f.wall, 0.0f, shade, 1.0f);
		s.m.panel(w, u0, b - 0.002f, u1, y + storey, f.wall);
		if (ribbon) {
			Opening o{ u0 + corner, a, u1 - corner, b };
			reveal(s, w, o, k.depth, side);
			s.m.quad(w.at(o.u0, a, -k.depth), w.at(o.u1, a, -k.depth), w.at(o.u1, b, -k.depth), w.at(o.u0, b, -k.depth), Vector2(corner, a - v0), Vector2(o.u1 - u0, a - v0), Vector2(o.u1 - u0, b - v0), Vector2(corner, b - v0), glass, 1.0f, 1.0f, cell);
			if (f.sill) {
				s.m.box(w, u0, a - 0.06f, 0, u1, a, 0.05f, f.trim, FRONT | TOP | BOTTOM);
			}
			continue;
		}
		float at = u0;
		for (int i = 0; i < nx; i++) {
			float c = u0 + bay * (i + 0.5f);
			Opening o{ c - half, a, c + half, b };
			s.m.panel(w, at, a, o.u0, b, f.wall);
			at = o.u1;
			reveal(s, w, o, k.depth, side, !f.sill);
			s.m.quad(w.at(o.u0, a, -k.depth), w.at(o.u1, a, -k.depth), w.at(o.u1, b, -k.depth), w.at(o.u0, b, -k.depth), Vector2(o.u0 - u0, a - v0), Vector2(o.u1 - u0, a - v0), Vector2(o.u1 - u0, b - v0), Vector2(o.u0 - u0, b - v0), glass, 1.0f, 1.0f, cell);
			if (f.sill) {
				s.m.quad(w.at(o.u0, a, 0), w.at(o.u1, a, 0), w.at(o.u1, a, -k.depth), w.at(o.u0, a, -k.depth), f.trim, 0.9f, 0.9f);
			}
			dress_window(s, w, o, f);
		}
		s.m.panel(w, at, a, u1, b, f.wall);
	}
}

void wall(Site &s, const Frame &w, float len, float v0, int floors, float storey, float want_bay, const Facade &f, float below, bool blank) {
	float v1 = v0 + floors * storey;
	if (below > 0.0f) {
		s.m.panel(w, 0, v0 - below, len, v0, f.wall, 0.0f, 0.6f, 0.75f);
	}
	int n = blank ? 0 : (int)std::floor(len / want_bay);
	if (n < 1) {
		s.m.panel(w, 0, v0, len, v1, f.wall, 0.0f, 0.75f, 1.0f);
		return;
	}
	float margin = WINDOWS[f.win].w <= 0.0f ? 0.0f : std::fmin((len - n * want_bay) * 0.5f, 0.6f);
	float bay = (len - margin * 2.0f) / n;
	s.m.panel(w, 0, v0, margin, v1, f.wall, 0.0f, 0.75f, 1.0f);
	s.m.panel(w, len - margin, v0, len, v1, f.wall, 0.0f, 0.75f, 1.0f);
	windows(s, w, margin, v0, n, floors, bay, storey, f, 0.75f);
}

std::vector<Vector2> plan_of(float u0, float n0, float u1, float n1) {
	return { Vector2(u0, n1), Vector2(u1, n1), Vector2(u1, n0), Vector2(u0, n0) };
}

void storey(Site &s, const Frame &w, float u0, float u1, float v0, float height, const Facade &f, const std::vector<Item> &items, float ao_low) {
	std::vector<Opening> holes;
	std::vector<const Item *> list;
	for (const Item &it : items) {
		list.push_back(&it);
	}
	std::sort(list.begin(), list.end(), [](const Item *a, const Item *b) { return a->at < b->at; });
	std::vector<const Item *> kept;
	for (const Item *it : list) {
		int kind = it->win < 0 ? f.win : it->win;
		const Window &k = WINDOWS[kind];
		Opening o;
		if (it->door >= 0) {
			o = { it->at - it->w * 0.5f, v0, it->at + it->w * 0.5f, v0 + std::fmin(it->h + it->fan, height - 0.1f) };
		} else {
			o = { it->at - k.w * 0.5f, v0 + k.sill, it->at + k.w * 0.5f, v0 + std::fmin(k.sill + k.h, height - 0.12f) };
		}
		if (o.u0 < u0 + 0.08f || o.u1 > u1 - 0.08f || (!holes.empty() && o.u0 < holes.back().u1 + 0.12f)) {
			continue;
		}
		holes.push_back(o);
		kept.push_back(it);
	}
	bool cut = s.near();
	band(s, w, u0, v0, u1, v0 + height, cut ? holes : std::vector<Opening>(), f.wall, ao_low, 1.0f);
	for (size_t i = 0; i < holes.size(); i++) {
		const Opening &o = holes[i];
		const Item &it = *kept[i];
		if (it.door >= 0) {
			door(s, w, o, it.door, it.c, 0.16f, it.fan);
			if (cut) {
				s.door(w, it.at);
			}
			continue;
		}
		int kind = it.win < 0 ? f.win : it.win;
		const Window &k = WINDOWS[kind];
		float bay = k.w + 0.5f, tall = std::fmax(k.sill + k.h + 0.2f, 2.6f);
		Facade g = f;
		g.win = (uint8_t)kind;
		float in = cut ? k.depth : -0.012f;
		if (cut) {
			reveal(s, w, o, in, f.surround == 1 || f.surround == 3 ? f.trim : f.wall, !(f.sill && k.sill > 0.3f));
			if (f.sill && k.sill > 0.3f) {
				s.m.quad(w.at(o.u0, o.v0, 0), w.at(o.u1, o.v0, 0), w.at(o.u1, o.v0, -in), w.at(o.u0, o.v0, -in), f.trim, 0.9f, 0.9f);
			}
			if (k.sill < 0.3f) {
				g.sill = false;
			}
			dress_window(s, w, o, g);
		}
		Vector2 at(bay * (10 + (int)i) + (bay - k.w) * 0.5f, tall * (1 + (int)(v0 / 2.5f)) + k.sill), b(o.u1 - o.u0, 0), h(0, o.v1 - o.v0);
		s.m.quad(w.at(o.u0, o.v0, -in), w.at(o.u1, o.v0, -in), w.at(o.u1, o.v1, -in), w.at(o.u0, o.v1, -in), at, at + b, at + b + h, at + h, pane(window_code(g)), 1.0f, 1.0f, Vector2(bay, tall));
	}
}

void steps(Site &s, const Frame &w, float at, float width, float v0, const Paint &pt) {
	// Down to the ground before the door, which need not be level with the lot.
	float foot = s.lie_at(w.at(at, 0, 0.7f)), rise = std::fmax(v0 - foot, 0.05f);
	int n = std::max(1, (int)std::round(rise / 0.17f));
	float tread = n > 3 ? std::fmax(0.95f / n, 0.2f) : 0.3f;
	size_t from = s.m.pos.size();
	for (int k = 0; k < n; k++) {
		float top = v0 - rise * k / n;
		float out = 0.35f + tread * k + (k == 0 ? 0.1f : 0.0f);
		s.m.box(w, at - width * 0.5f, k + 1 < n ? v0 - rise * (k + 1) / n : std::fmin(foot, 0.0f) - 0.1f, 0, at + width * 0.5f, top, out, pt, FRONT | LEFT | RIGHT | TOP, 0.8f, 1.0f);
	}
	s.settled.push_back({ from, s.m.pos.size() });
}

void bay_window(Site &s, const Frame &w, float at, float v0, float width, float deep, int floors, float height, const Facade &f, const Paint &roof) {
	float a = at - width * 0.5f, b = at + width * 0.5f, in = deep * 0.75f;
	// Three faces: slanting, front, slanting.
	Vector3 p[4] = { w.at(a, 0, 0), w.at(a + in, 0, deep), w.at(b - in, 0, deep), w.at(b, 0, 0) };
	Mesher &m = s.m;
	Paint white(PLAIN, f.frame == F_WOOD ? hex(0x5a3c28) : f.frame == F_DARK ? hex(0x2c3034) : hex(0xf0eee6), GLOSS);
	float top = v0 + floors * height;
	for (int k = 0; k < 3; k++) {
		Vector3 r = p[k + 1] - p[k];
		float len = r.length();
		r = r / len;
		Frame q{ p[k], r, w.up, r.cross(w.up) };
		m.panel(q, 0, -0.1f, len, v0 + 0.7f, f.wall, 0, 0.7f, 1.0f);
		for (int j = 0; j < floors; j++) {
			float y = v0 + j * height;
			Opening o{ 0.09f, y + 0.78f, len - 0.09f, y + 2.35f };
			if (j) {
				m.panel(q, 0, y - 0.45f, len, y + 0.7f, f.surround ? f.trim : f.wall);
			}
			if (s.near()) {
				Keep keep(s, true);
				m.box(q, 0, o.v0 - 0.08f, 0, len, o.v0, 0.06f, f.trim, FRONT | TOP | BOTTOM);
				m.panel(q, 0, o.v0, 0.09f, o.v1, white);
				m.panel(q, len - 0.09f, o.v0, len, o.v1, white);
				reveal(s, q, o, 0.06f, white);
				one_window(s, q, o, 0.06f, W_BAY, f.frame, (uint8_t)(30 + k + 5 * j));
				m.box(q, 0, o.v1, 0, len, y + height - 0.45f, 0.05f, white, FRONT | TOP | BOTTOM);
			} else {
				m.panel(q, 0, o.v0 - 0.08f, len, y + height - 0.45f, white);
				one_window(s, q, o, -0.01f, W_BAY, f.frame, (uint8_t)(30 + k + 5 * j));
			}
		}
		// Little roof leaning back to the wall.
		Vector3 up = w.up * (top - 0.45f);
		Vector3 lift = w.up * 0.55f;
		Vector3 e0 = p[k] + q.n * (k == 1 ? 0.1f : 0.05f), e1 = p[k + 1] + q.n * (k == 1 ? 0.1f : 0.05f);
		Vector3 t0 = w.at(a + in * 0.6f, 0, 0.01f), t1 = w.at(b - in * 0.6f, 0, 0.01f);
		if (k == 0) {
			m.tri(e0 + up, e1 + up, t0 + up + lift, Vector2(0, 0), Vector2(len, 0), Vector2(len * 0.5f, 0.8f), roof);
		} else if (k == 2) {
			m.tri(e0 + up, e1 + up, t1 + up + lift, Vector2(0, 0), Vector2(len, 0), Vector2(len * 0.5f, 0.8f), roof);
		} else {
			m.quad(e0 + up, e1 + up, t1 + up + lift, t0 + up + lift, roof);
		}
	}
	s.solid_box(w, a + in * 0.5f, 0, 0, b - in * 0.5f, 2.5f, deep);
}

// --- Doors -------------------------------------------------------------------

void door(Site &s, const Frame &w, const Opening &o, int kind, Color c, float depth, float fan) {
	Mesher &m = s.m;
	if (s.lod > 0) {
		m.panel(w, o.u0, o.v0, o.u1, o.v1, kind == D_GLASS || kind == D_GRAND ? Paint(PLAIN, hex(0x10151a), DARK_GLASS) : Paint(PLAIN, c, GLOSS), -0.01f, 0.7f, 0.8f);
		return;
	}
	float top = o.v1 - fan;
	Paint leaf(PLAIN, c, GLOSS);
	Paint frame(PLAIN, kind == D_GLASS ? hex(0x2a2e32) : kind == D_SERVICE ? c : hex(0xf2f0ea), GLOSS);
	reveal(s, w, o, depth, Paint(PLAIN, hex(0xd8d4ca)));
	float j = 0.06f;
	m.box(w, o.u0, o.v0, -depth, o.u0 + j, o.v1, -depth + 0.04f, frame, FRONT | RIGHT);
	m.box(w, o.u1 - j, o.v0, -depth, o.u1, o.v1, -depth + 0.04f, frame, FRONT | LEFT);
	m.box(w, o.u0, o.v1 - j, -depth, o.u1, o.v1, -depth + 0.04f, frame, FRONT | BOTTOM);
	if (fan > 0.0f) {
		m.box(w, o.u0, top, -depth, o.u1, top + j, -depth + 0.045f, frame, FRONT | TOP | BOTTOM);
		one_window(s, w, { o.u0 + j, top + j, o.u1 - j, o.v1 - j }, depth, W_STRIP, F_WHITE, 3);
	}
	float a = o.u0 + j, b = o.u1 - j, f = -depth + 0.02f;
	bool pair = b - a > 1.35f;
	for (int k = 0; k < (pair ? 2 : 1); k++) {
		float x0 = pair ? a + (b - a) * 0.5f * k : a, x1 = pair ? x0 + (b - a) * 0.5f : b;
		float lw = x1 - x0, h = top - o.v0;
		if (kind == D_GLASS || kind == D_GRAND) {
			one_window(s, w, { x0, o.v0, x1, top }, depth - 0.005f, W_TALL, kind == D_GLASS ? F_DARK : F_WOOD, (uint8_t)(5 + k));
			m.box(w, x0, o.v0, f, x1, o.v0 + 0.2f, f + 0.02f, kind == D_GLASS ? frame : leaf, FRONT | TOP);
			m.box(w, k ? x0 + 0.05f : x1 - 0.09f, o.v0 + 0.85f, f, k ? x0 + 0.09f : x1 - 0.05f, o.v0 + 1.35f, f + 0.06f, Paint(PLAIN, hex(0xc8ccd0), METAL), SIDES);
			continue;
		}
		m.panel(w, x0, o.v0, x1, top, leaf, f, 0.75f, 0.9f);
		if (kind == D_SERVICE) {
			m.box(w, x1 - 0.18f, o.v0 + 0.95f, f, x1 - 0.06f, o.v0 + 1.05f, f + 0.05f, Paint(PLAIN, hex(0xb0b4b8), METAL), FRONT | TOP);
			continue;
		}
		// Raised panels: two tall over two short, or glass at the top.
		float g = 0.11f, mid = o.v0 + h * 0.44f;
		Paint raised = leaf.shaded(1.12f);
		for (int q = 0; q < 2; q++) {
			float pu0 = x0 + g + (lw - g) * 0.5f * q, pu1 = pu0 + (lw - g * 3.0f) * 0.5f;
			m.box(w, pu0, o.v0 + 0.16f, f, pu1, mid - 0.08f, f + 0.014f, raised, OPEN);
			if (kind == D_GLAZED) {
				one_window(s, w, { pu0, mid + 0.12f, pu1, top - 0.14f }, -f - 0.004f, W_STRIP, F_WHITE, (uint8_t)(7 + q));
			} else {
				m.box(w, pu0, mid + 0.12f, f, pu1, top - 0.14f, f + 0.014f, raised, OPEN);
			}
		}
		Paint brass(PLAIN, hex(0xb89a50), METAL);
		m.box(w, x0 + lw * 0.5f - 0.13f, mid, f, x0 + lw * 0.5f + 0.13f, mid + 0.05f, f + 0.02f, brass, FRONT | TOP);
		m.box(w, x1 - 0.12f, o.v0 + 1.0f, f, x1 - 0.06f, o.v0 + 1.06f, f + 0.06f, brass, FRONT | TOP | LEFT);
	}
}

void garage_door(Site &s, const Frame &w, const Opening &o, Color c, bool roller) {
	float depth = s.near() ? 0.16f : -0.02f;
	if (s.near()) {
		Keep keep(s, true);
		reveal(s, w, o, depth, Paint(PLAIN, hex(0xc8c4ba)), false);
	}
	Paint p(roller ? SHUTTER : BOARDS, c, GLOSS);
	s.m.panel(w, o.u0, o.v0, o.u1, o.v1, p, -depth, 0.7f, 0.85f);
	if (s.near() && !roller) {
		Keep keep(s, true);
		for (int k = 1; k < 4; k++) {
			float v = o.v0 + (o.v1 - o.v0) * k / 4.0f;
			s.m.panel(w, o.u0, v - 0.012f, o.u1, v + 0.012f, p.shaded(0.35f), -depth + 0.004f);
		}
	}
}

// A roller door that hangs on the face of a wall without a hole in it, as on sheds: slats, guides, a hood.
void roller_door(Site &s, const Frame &w, const Opening &o, Color c) {
	Paint p(SHUTTER, c, GLOSS), steel(PLAIN, hex(0x5a6064), METAL);
	if (s.lod > 1) {
		s.m.panel(w, o.u0, o.v0, o.u1, o.v1, p, 0.04f);
		return;
	}
	s.m.panel(w, o.u0, o.v0, o.u1, o.v1, p, 0.09f, 0.75f, 0.9f);
	for (float u : { o.u0, o.u1 }) {
		s.m.box(w, u - 0.09f, o.v0, 0, u + 0.09f, o.v1, 0.15f, steel, FRONT | LEFT | RIGHT);
	}
	s.m.box(w, o.u0 - 0.09f, o.v1 - 0.02f, 0, o.u1 + 0.09f, o.v1 + 0.4f, 0.42f, steel, ALL);
	if (s.near()) {
		Keep keep(s, true);
		// The rubber along its foot and a handle.
		float c0 = (o.u0 + o.u1) * 0.5f;
		s.m.box(w, o.u0 + 0.09f, o.v0, 0.08f, o.u1 - 0.09f, o.v0 + 0.09f, 0.12f, Paint(PLAIN, hex(0x15171a)), FRONT | TOP);
		s.m.box(w, c0 - 0.12f, o.v0 + 0.3f, 0.09f, c0 + 0.12f, o.v0 + 0.36f, 0.13f, steel, ALL);
	}
}

// --- Shops -------------------------------------------------------------------

void sign(Site &s, const Frame &w, float u0, float v0, float u1, float v1, float out, int number) {
	Paint p(PLAIN);
	p.mode = SIGN;
	p.a = (uint8_t)number;
	if (s.lod < 2 && out > 0.05f) {
		// The back of the board, for whoever looks along the wall or over it.
		s.m.quad(w.at(u1, v0, out - 0.01f), w.at(u0, v0, out - 0.01f), w.at(u0, v1, out - 0.01f), w.at(u1, v1, out - 0.01f), Paint(PLAIN, hex(0x3a3e42)));
	}
	s.m.quad(w.at(u0, v0, out), w.at(u1, v0, out), w.at(u1, v1, out), w.at(u0, v1, out), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), p, 1.0f, 1.0f, Vector2(u1 - u0, v1 - v0));
}

void awning(Site &s, const Frame &w, float u0, float u1, float v, float reach, Color cloth, bool stripes) {
	Paint a(PLAIN, cloth), b(PLAIN, stripes ? hex(0xf0ece0) : cloth);
	float drop = reach * 0.42f;
	int n = stripes && s.near() ? std::max(2, (int)((u1 - u0) / 0.32f)) : 1;
	for (int k = 0; k < n; k++) {
		float x0 = u0 + (u1 - u0) * k / n, x1 = u0 + (u1 - u0) * (k + 1) / n;
		const Paint &p = k % 2 ? b : a;
		s.m.both(w.at(x0, v - drop, reach), w.at(x1, v - drop, reach), w.at(x1, v, 0.02f), w.at(x0, v, 0.02f), p, 1.0f);
		s.m.both(w.at(x0, v - drop - 0.22f, reach + 0.01f), w.at(x1, v - drop - 0.22f, reach + 0.01f), w.at(x1, v - drop, reach), w.at(x0, v - drop, reach), p, 0.95f);
	}
	if (s.near()) {
		Keep keep(s, true);
		Paint rod(PLAIN, hex(0x909498), METAL);
		s.m.rod(w.at(u0 + 0.05f, v - 0.9f, 0.02f), w.at(u0 + 0.05f, v - drop, reach - 0.02f), 0.015f, 0.015f, 4, rod);
		s.m.rod(w.at(u1 - 0.05f, v - 0.9f, 0.02f), w.at(u1 - 0.05f, v - drop, reach - 0.02f), 0.015f, 0.015f, 4, rod);
	}
}

void shopfront(Site &s, const Frame &w, float u0, float u1, const Shopfront &shop, const Paint &wall_paint) {
	Mesher &m = s.m;
	float h = shop.height, wide = u1 - u0;
	Paint wood(PLAIN, shop.paint, GLOSS);
	Paint metal(PLAIN, shop.look == 2 ? hex(0x2b2f33) : shop.paint, METAL);
	const Paint &bars = shop.look == 0 ? wood : metal;
	float fascia = shop.look == 2 ? 0.55f : 0.68f;
	float top = h - fascia - 0.12f; // head of the glass
	float foot = shop.look == 0 ? 0.55f : shop.look == 1 ? 0.3f : 0.08f;
	float side = shop.look == 0 ? 0.32f : 0.2f;
	float g0 = u0 + side, g1 = u1 - side;
	float depth = shop.look == 0 ? 0.1f : 0.16f;
	float dw = wide > 9.0f ? 1.9f : 1.0f;
	float dc = shop.door_left ? g0 + dw * 0.5f + 0.1f : wide > 6.5f ? (g0 + g1) * 0.5f : g1 - dw * 0.5f - 0.1f;
	float d0 = dc - dw * 0.5f, d1 = dc + dw * 0.5f;
	Paint glass(PLAIN);
	glass.mode = SHOP;
	glass.a = (uint8_t)shop.inside;
	Vector2 room(wide, h);
	auto pane_at = [&](float a, float b, float c, float d, float back) {
		m.quad(w.at(a, c, -back), w.at(b, c, -back), w.at(b, d, -back), w.at(a, d, -back), Vector2(a - u0, c), Vector2(b - u0, c), Vector2(b - u0, d), Vector2(a - u0, d), glass, 1.0f, 1.0f, room);
	};
	// Board over the window, with the name on it.
	float f0 = h - fascia;
	if (s.lod > 0) {
		m.panel(w, u0, 0, g0, h, wood, 0.02f, 0.7f, 1.0f);
		m.panel(w, g1, 0, u1, h, wood, 0.02f, 0.7f, 1.0f);
		m.panel(w, g0, 0, g1, foot, wood, 0.02f, 0.7f, 0.8f);
		pane_at(g0, g1, foot, top, 0.0f);
		m.panel(w, g0, top, g1, h, wood, 0.02f);
		if (s.lod == 1) {
			float len = wide - (shop.look == 0 ? side * 2.0f + 0.1f : 0.12f);
			sign(s, w, (u0 + u1 - len) * 0.5f, f0 + 0.03f, (u0 + u1 + len) * 0.5f, h - 0.06f, 0.06f, shop.sign);
			if (shop.awning) {
				awning(s, w, u0 + 0.2f, u1 - 0.2f, f0 - 0.02f, 1.25f, shop.cloth, true);
			}
		}
		return;
	}
	// Uprights at each side.
	m.box(w, u0, 0, -depth, g0, f0, 0.09f, wood, FRONT | LEFT | RIGHT, 0.75f, 1.0f);
	m.box(w, g1, 0, -depth, u1, f0, 0.09f, wood, FRONT | LEFT | RIGHT, 0.75f, 1.0f);
	if (shop.look == 0) {
		for (float u : { u0, g1 }) {
			m.box(w, u - 0.03f, 0, 0.09f, u + side + 0.03f, 0.32f, 0.13f, wood, FRONT | LEFT | RIGHT | TOP, 0.75f, 0.9f);
			m.box(w, u + 0.07f, 0.5f, 0.09f, u + side - 0.07f, f0 - 0.35f, 0.105f, wood.shaded(1.15f), OPEN);
			m.box(w, u - 0.03f, f0 - 0.2f, 0.0f, u + side + 0.03f, h + 0.06f, 0.24f, wood, ALL); // bracket
		}
	}
	// Under the glass.
	for (int k = 0; k < 2; k++) {
		float a = k ? d1 : g0, b = k ? g1 : d0;
		if (b - a < 0.15f) {
			m.panel(w, a, 0, b, top, wood);
			continue;
		}
		m.box(w, a, 0, -depth, b, foot, 0.03f, wood, OPEN, 0.65f, 0.95f);
		if (shop.look == 0) {
			int n = std::max(1, (int)std::round((b - a) / 1.1f));
			for (int i = 0; i < n; i++) {
				float x0 = a + (b - a) * i / n + 0.09f, x1 = a + (b - a) * (i + 1) / n - 0.09f;
				m.box(w, x0, 0.14f, 0.03f, x1, foot - 0.1f, 0.045f, wood.shaded(1.15f), OPEN);
			}
		}
		pane_at(a, b, foot, top, depth);
		float gap = shop.look == 2 ? 2.4f : shop.look == 1 ? 1.7f : 1.05f;
		int n = std::max(1, (int)std::round((b - a) / gap));
		for (int i = 0; i <= n; i++) {
			float x = a + (b - a) * i / n;
			m.box(w, x - 0.03f, foot, -depth, x + 0.03f, top, -depth + 0.07f, bars, FRONT | LEFT | RIGHT);
		}
		if (shop.look == 0) {
			m.box(w, a, top - 0.5f, -depth, b, top - 0.45f, -depth + 0.06f, bars, FRONT | TOP | BOTTOM);
		}
	}
	// The way in, set back.
	float back = shop.look == 2 ? depth : 0.75f;
	Opening way{ d0, 0, d1, top };
	reveal(s, w, way, back, wood);
	// The posts of the way in, seen from beside it: the glass there lies further back than the wall.
	m.quad(w.at(d0, 0, -depth), w.at(d0, 0, 0), w.at(d0, top, 0), w.at(d0, top, -depth), wood);
	m.quad(w.at(d1, 0, 0), w.at(d1, 0, -depth), w.at(d1, top, -depth), w.at(d1, top, 0), wood);
	pane_at(d0, d1, 0.02f, top, back);
	for (float x : { d0 + 0.035f, d1 - 0.035f }) {
		m.box(w, x - 0.035f, 0, -back, x + 0.035f, top, -back + 0.05f, bars, FRONT | LEFT | RIGHT);
	}
	if (dw > 1.5f) {
		m.box(w, dc - 0.05f, 0, -back, dc + 0.05f, 2.15f, -back + 0.05f, bars, FRONT | LEFT | RIGHT);
	}
	m.box(w, d0, 0, -back, d1, 0.18f, -back + 0.045f, bars, FRONT | TOP);
	m.box(w, d0, 2.15f, -back, d1, 2.22f, -back + 0.05f, bars, FRONT | TOP | BOTTOM);
	m.box(w, d1 - 0.2f, 0.85f, -back, d1 - 0.16f, 1.3f, -back + 0.1f, Paint(PLAIN, hex(0xc8ccd0), METAL), SIDES);
	m.box(w, g0, top, -depth, g1, f0, 0.05f, wood, FRONT | BOTTOM);
	// Sign board, with a lip above it and lamps over the older ones.
	m.box(w, u0, f0, 0, u1, h - 0.02f, 0.1f, wood, FRONT | LEFT | RIGHT | BOTTOM);
	float len = wide - (shop.look == 0 ? side * 2.0f + 0.1f : 0.12f);
	sign(s, w, (u0 + u1 - len) * 0.5f, f0 + 0.05f, (u0 + u1 + len) * 0.5f, h - 0.07f, 0.115f, shop.sign);
	m.moulding(w, { Vector2(u0, 0), Vector2(u1, 0) }, false, h - 0.02f, { Vector2(0.0f, 0.0f), Vector2(0.14f, 0.02f), Vector2(0.22f, 0.09f), Vector2(0.22f, 0.13f), Vector2(0.0f, 0.17f) }, wood);
	if (shop.look == 0 && !shop.awning) {
		int n = std::max(2, (int)(len / 1.8f));
		Paint arm(PLAIN, hex(0x1c1c1c), METAL);
		Paint bulb(PLAIN, hex(0xffd9a0));
		bulb.mode = GLOW;
		bulb.a = 120;
		for (int i = 0; i < n; i++) {
			float x = (u0 + u1 - len) * 0.5f + len * (i + 0.5f) / n;
			m.rod(w.at(x, h + 0.16f, 0.12f), w.at(x, h + 0.3f, 0.5f), 0.012f, 0.012f, 4, arm);
			m.rod(w.at(x, h + 0.31f, 0.48f), w.at(x, h + 0.18f, 0.58f), 0.03f, 0.08f, 6, arm);
			m.quad(w.at(x - 0.05f, h + 0.18f, 0.53f), w.at(x + 0.05f, h + 0.18f, 0.53f), w.at(x + 0.05f, h + 0.18f, 0.62f), w.at(x - 0.05f, h + 0.18f, 0.62f), bulb);
		}
	}
	if (shop.awning) {
		Keep keep(s, true);
		awning(s, w, u0 + 0.2f, u1 - 0.2f, f0 - 0.02f, 1.35f, shop.cloth, s.rng.chance(0.6f));
	}
	s.door(w, dc);
	(void)wall_paint;
}

// --- Rails and balconies -----------------------------------------------------

void railing(Site &s, const Frame &w, float u0, float u1, float v, float out, float h, int kind, Color c) {
	Paint metal(PLAIN, c, kind == R_TIMBER ? MATT : METAL);
	if (kind == R_SOLID) {
		s.m.box(w, u0, v, out - 0.08f, u1, v + h, out, Paint(RENDER, c), FRONT | BACK | TOP | LEFT | RIGHT);
		return;
	}
	if (kind == R_GLASS) {
		Paint g(PLAIN, hex(0xa8c4c0));
		s.out.glass.quad(w.at(u0, v + 0.05f, out), w.at(u1, v + 0.05f, out), w.at(u1, v + h, out), w.at(u0, v + h, out), g);
	} else {
		Paint p(PLAIN, c);
		p.a = kind == R_WROUGHT ? WROUGHT : kind == R_TIMBER ? PICKET : BARS;
		s.cut.quad(w.at(u0, v, out), w.at(u1, v, out), w.at(u1, v + h, out), w.at(u0, v + h, out), Vector2(0, 0), Vector2(u1 - u0, 0), Vector2(u1 - u0, h), Vector2(0, h), p);
	}
	if (s.near()) {
		Keep keep(s, true);
		float t = kind == R_TIMBER ? 0.05f : 0.022f;
		s.m.box(w, u0, v + h - 0.04f, out - t, u1, v + h, out + t, metal, ALL);
		for (float u : { u0, u1 }) {
			s.m.box(w, u - 0.02f, v, out - 0.02f, u + 0.02f, v + h, out + 0.02f, metal, SIDES);
		}
	}
}

void balcony(Site &s, const Frame &w, float u0, float u1, float v, float depth, int kind, const Paint &slab, Color c) {
	s.m.box(w, u0, v - 0.16f, 0, u1, v, depth, slab, FRONT | LEFT | RIGHT | TOP | BOTTOM, 0.9f, 1.0f);
	if (s.lod > 1) {
		return;
	}
	Keep keep_644(s, false);
	float h = 1.05f;
	railing(s, w, u0 + 0.03f, u1 - 0.03f, v, depth - 0.05f, h, kind, c);
	if (s.near()) {
		Keep keep(s, true);
		// The two short sides, seen as walls of their own.
		Frame r{ w.at(u1 - 0.03f, 0, depth - 0.05f), -w.n, w.up, w.r };
		Frame l{ w.at(u0 + 0.03f, 0, 0), w.n, w.up, -w.r };
		railing(s, r, 0, depth - 0.05f, v, 0, h, kind, c);
		railing(s, l, 0, depth - 0.05f, v, 0, h, kind, c);
		if (s.rng.chance(0.3f)) {
			// Somebody's plants.
			Vector3 p = w.at(s.rng.f(u0 + 0.35f, u1 - 0.35f), v, depth * 0.55f);
			s.m.rod(p, p + Vector3(0, 0.3f, 0), 0.12f, 0.16f, 7, Paint(PLAIN, hex(0xa8603c)));
			bush(s, p + Vector3(0, 0.25f, 0), 0.26f, s.rng.chance(0.5f));
		}
	}
}

// --- Roofs -------------------------------------------------------------------

static void pipe_down(Site &s, const Frame &w, float u, float n, float v, float foot, Color c) {
	Paint p(PLAIN, c, GLOSS);
	s.m.rod(w.at(u, foot, n), w.at(u, v, n), 0.04f, 0.04f, 6, p);
}

float gable_roof(Site &s, const Frame &w0, float u0, float n0, float u1, float n1, float v, bool along, const Roof &r, const Paint &wall_paint) {
	if (!along) {
		return gable_roof(s, w0.turned(1), -n1, u0, -n0, u1, v, true, r, wall_paint);
	}
	if (s.lod == 2 && (r.eave > 0.0f || r.verge > 0.0f)) {
		Roof plain = r; // so far off a roof ends at the walls: nobody could look up under it
		plain.eave = plain.verge = 0.0f;
		return gable_roof(s, w0, u0, n0, u1, n1, v, true, plain, wall_paint);
	}
	const Frame &w = w0;
	Mesher &m = s.m;
	float hs = (n1 - n0) * 0.5f, nm = (n0 + n1) * 0.5f;
	float ye = v - r.eave * r.pitch, yr = v + hs * r.pitch;
	float a = u0 - r.verge, b = u1 + r.verge, e1 = n1 + r.eave, e0 = n0 - r.eave;
	float lift = s.lod == 2 ? 0.0f : r.thick; // a sheet without edges lies on the walls
	float run = (hs + r.eave) * std::sqrt(1.0f + r.pitch * r.pitch);
	auto slope = [&](float x0, float x1, float n) {
		m.quad(w.at(x0, ye + lift, n), w.at(x1, ye + lift, n), w.at(x1, yr + lift, nm), w.at(x0, yr + lift, nm), Vector2(0, 0), Vector2(b - a, 0), Vector2(b - a, run), Vector2(0, run), r.top);
	};
	slope(a, b, e1);
	slope(b, a, e0);
	m.tri(w.at(u1, v, n1), w.at(u1, v, n0), w.at(u1, yr, nm), Vector2(0, v), Vector2(hs * 2, v), Vector2(hs, yr), wall_paint);
	m.tri(w.at(u0, v, n0), w.at(u0, v, n1), w.at(u0, yr, nm), Vector2(0, v), Vector2(hs * 2, v), Vector2(hs, yr), wall_paint);
	if (s.lod == 2) {
		return yr + r.thick;
	}
	Keep keep_691(s, false);
	// Edges: boards along the eaves and up the gables, and the underside.
	m.quad(w.at(a, ye, e1), w.at(b, ye, e1), w.at(b, ye + lift, e1), w.at(a, ye + lift, e1), r.edge);
	m.quad(w.at(b, ye, e0), w.at(a, ye, e0), w.at(a, ye + lift, e0), w.at(b, ye + lift, e0), r.edge);
	m.quad(w.at(b, ye, e1), w.at(b, yr, nm), w.at(b, yr + lift, nm), w.at(b, ye + lift, e1), r.edge);
	m.quad(w.at(b, yr, nm), w.at(b, ye, e0), w.at(b, ye + lift, e0), w.at(b, yr + lift, nm), r.edge);
	m.quad(w.at(a, ye, e0), w.at(a, yr, nm), w.at(a, yr + lift, nm), w.at(a, ye + lift, e0), r.edge);
	m.quad(w.at(a, yr, nm), w.at(a, ye, e1), w.at(a, ye + lift, e1), w.at(a, yr + lift, nm), r.edge);
	Paint under = r.edge.shaded(0.8f);
	m.quad(w.at(b, ye, e1), w.at(a, ye, e1), w.at(a, yr, nm), w.at(b, yr, nm), under, 0.7f, 0.5f);
	m.quad(w.at(a, ye, e0), w.at(b, ye, e0), w.at(b, yr, nm), w.at(a, yr, nm), under, 0.7f, 0.5f);
	if (s.lod == 1) {
		return yr + lift;
	}
	Paint ridge = r.top.shaded(0.85f);
	m.rod(w.at(a, yr + lift - 0.03f, nm), w.at(b, yr + lift - 0.03f, nm), 0.1f, 0.1f, 7, ridge, true);
	m.rod(w.at(a + 0.05f, yr + lift - 0.03f, nm), w.at(a, yr + lift - 0.03f, nm), 0.1f, 0.1f, 7, ridge, true);
	if (r.gutters) {
		Paint g(PLAIN, r.gutter, GLOSS);
		m.box(w, a, ye + lift - 0.12f, e1, b, ye + lift - 0.02f, e1 + 0.11f, g, ALL);
		m.box(w, a, ye + lift - 0.12f, e0 - 0.11f, b, ye + lift - 0.02f, e0, g, ALL);
	}
	return yr + lift;
}

float hip_roof(Site &s, const Frame &w0, float u0, float n0, float u1, float n1, float v, const Roof &r) {
	if (u1 - u0 < n1 - n0) {
		return hip_roof(s, w0.turned(1), -n1, u0, -n0, u1, v, r);
	}
	const Frame &w = w0;
	Mesher &m = s.m;
	float a = u0 - r.eave, b = u1 + r.eave, c = n0 - r.eave, d = n1 + r.eave;
	float hs = (d - c) * 0.5f, nm = (c + d) * 0.5f;
	float ye = v - r.eave * 0.15f + (s.lod == 2 ? 0.0f : r.thick), yr = ye + hs * r.pitch;
	float ra = a + hs, rb = b - hs;
	float k = std::sqrt(1.0f + r.pitch * r.pitch);
	float run = hs * k, len = b - a;
	auto face = [&](Vector3 p0, Vector3 p1, Vector3 p2, Vector3 p3, float l) {
		m.quad(p0, p1, p2, p3, Vector2(0, 0), Vector2(l, 0), Vector2(l - hs, run), Vector2(hs, run), r.top);
	};
	Vector3 A = w.at(a, ye, d), B = w.at(b, ye, d), C = w.at(b, ye, c), D = w.at(a, ye, c), R0 = w.at(ra, yr, nm), R1 = w.at(rb, yr, nm);
	face(A, B, R1, R0, len);
	face(C, D, R0, R1, len);
	m.tri(B, C, R1, Vector2(0, 0), Vector2(hs * 2, 0), Vector2(hs, run), r.top);
	m.tri(D, A, R0, Vector2(0, 0), Vector2(hs * 2, 0), Vector2(hs, run), r.top);
	if (s.lod < 2) {
		Keep keep(s, false);
		std::vector<Vector2> plan = { Vector2(u0, n1), Vector2(u1, n1), Vector2(u1, n0), Vector2(u0, n0) };
		m.moulding(w, plan, true, v - r.eave * 0.15f, { Vector2(0.0f, 0.0f), Vector2(r.eave, 0.0f), Vector2(r.eave, r.thick) }, r.edge, 0.8f);
		if (s.near()) {
			Keep keep(s, true);
			Paint ridge = r.top.shaded(0.85f);
			m.rod(R0, R1, 0.1f, 0.1f, 7, ridge);
			for (int i = 0; i < 4; i++) {
				const Vector3 *from[] = { &A, &B, &C, &D };
				const Vector3 *to[] = { &R0, &R1, &R1, &R0 };
				m.rod(*to[i], *from[i], 0.08f, 0.08f, 5, ridge, true);
			}
			if (r.gutters) {
				m.moulding(w, plan, true, v - r.eave * 0.15f + r.thick - 0.12f, { Vector2(r.eave, 0.0f), Vector2(r.eave + 0.11f, 0.0f), Vector2(r.eave + 0.11f, 0.1f), Vector2(r.eave - 0.02f, 0.1f) }, Paint(PLAIN, r.gutter, GLOSS));
			}
		}
	}
	return s.lod == 2 ? yr + r.thick : yr;
}

float mansard_roof(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, const Roof &r, float h, const Facade &f, bool sides) {
	Mesher &m = s.m;
	float in = h * 0.32f;
	std::vector<Vector2> plan = { Vector2(u0, n1), Vector2(u1, n1), Vector2(u1, n0), Vector2(u0, n0) };
	if (sides) {
		m.moulding(w, plan, true, v, { Vector2(0.02f, 0.0f), Vector2(-in, h) }, r.top);
		m.deck(w, u0 + in, n0 + in, u1 - in, n1 - in, v + h, Paint(SEAM, hex(0x6a7074)));
	} else {
		// Between neighbours: party walls at the sides.
		m.quad(w.at(u0, v, n1 + 0.02f), w.at(u1, v, n1 + 0.02f), w.at(u1, v + h, n1 - in), w.at(u0, v + h, n1 - in), r.top);
		m.quad(w.at(u1, v, n0 - 0.02f), w.at(u0, v, n0 - 0.02f), w.at(u0, v + h, n0 + in), w.at(u1, v + h, n0 + in), r.top);
		m.deck(w, u0, n0 + in, u1, n1 - in, v + h, Paint(SEAM, hex(0x6a7074)));
		for (int k = 0; k < 2; k++) {
			Frame e = side_of(w, u0, n0, u1, n1, k ? 3 : 1);
			m.panel(e, 0, v, n1 - n0, v + h + 0.35f, f.wall);
			Frame q = e.turned(2);
			q.o = e.at(n1 - n0, 0, -0.3f);
			m.panel(q, 0, v, n1 - n0, v + h + 0.35f, f.wall);
			m.quad(e.at(0, v + h + 0.35f, 0), e.at(n1 - n0, v + h + 0.35f, 0), e.at(n1 - n0, v + h + 0.35f, -0.3f), e.at(0, v + h + 0.35f, -0.3f), f.trim);
			m.quad(e.at(0, v, 0), e.at(0, v + h + 0.35f, 0), e.at(0, v + h + 0.35f, -0.3f), e.at(0, v, -0.3f), f.wall);
			m.quad(e.at(n1 - n0, v, 0), e.at(n1 - n0, v, -0.3f), e.at(n1 - n0, v + h + 0.35f, -0.3f), e.at(n1 - n0, v + h + 0.35f, 0), f.wall);
		}
	}
	// A window in the roof over each bay.
	int n = std::max(1, (int)((u1 - u0 - 0.8f) / 2.9f));
	Roof small = r;
	small.gutters = false;
	small.eave = 0.12f;
	small.verge = 0.1f;
	small.thick = 0.07f;
	for (int k = 0; k < n; k++) {
		float u = u0 + (u1 - u0) * (k + 0.5f) / n;
		dormer(s, w, u, v + 0.25f, n1 - 0.08f, n1 - in - 0.2f, small, f, 0.5f);
		if (s.lod < 1) {
			dormer(s, w.turned(2), -u, v + 0.25f, -n0 - 0.08f, -n0 - in - 0.2f, small, f, 0.5f);
		}
	}
	return v + h;
}

void dormer(Site &s, const Frame &w, float u, float v, float out, float back, const Roof &r, const Facade &f, float pitch) {
	float half = 0.72f, h = 1.55f;
	Opening o{ u - half + 0.18f, v + 0.25f, u + half - 0.18f, v + h - 0.08f };
	Paint cheek(r.top.layer == SLATE || r.top.layer == SEAM ? (uint8_t)SEAM : (uint8_t)RENDER, r.top.layer == SLATE || r.top.layer == SEAM ? hex(0x767c82) : hex(0xe8e2d4));
	Frame q = w.moved(0, 0, out);
	int room = 20 + Rng((uint64_t)s.seed * 131u + (uint64_t)(int64_t)(u * 10.0f + 9000.0f)).i(90);
	if (s.near()) {
		Keep keep(s, true);
		band(s, q, u - half, v - 0.3f, u + half, v + h, { o }, Paint(PLAIN, hex(0xece8de)));
		reveal(s, q, o, 0.08f, Paint(PLAIN, hex(0xece8de)));
		one_window(s, q, o, 0.08f, W_DORMER, f.frame, (uint8_t)room);
	} else {
		s.m.panel(q, u - half, v - 0.3f, u + half, v + h, Paint(PLAIN, hex(0xece8de)));
		one_window(s, q, o, -0.01f, W_DORMER, f.frame, (uint8_t)room);
	}
	s.m.box(w, u - half, v - 0.3f, back, u + half, v + h, out, cheek, LEFT | RIGHT);
	Roof small = r;
	small.pitch = pitch;
	small.gutters = false;
	small.eave = 0.12f;
	small.verge = 0.12f;
	small.thick = 0.08f;
	int lod = s.lod;
	s.lod = std::max(lod, 1);
	gable_roof(s, w, u - half, back, u + half, out, v + h, false, small, Paint(PLAIN, hex(0xece8de)));
	s.lod = lod;
}

void flat_roof(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, float parapet, const Paint &wall_paint, const Paint &cope, const Paint &top) {
	Mesher &m = s.m;
	std::vector<Vector2> plan = { Vector2(u0, n1), Vector2(u1, n1), Vector2(u1, n0), Vector2(u0, n0) };
	if (s.lod == 2 || parapet < 0.05f) {
		if (parapet > 0.05f) {
			for (int k = 0; k < 4; k++) {
				m.panel(side_of(w, u0, n0, u1, n1, k), 0, v, k % 2 ? n1 - n0 : u1 - u0, v + parapet, wall_paint);
			}
		}
		m.deck(w, u0, n0, u1, n1, v + parapet, top);
		return;
	}
	const float t = 0.28f;
	m.moulding(w, plan, true, v, { Vector2(0, 0), Vector2(0, parapet) }, wall_paint);
	m.moulding(w, plan, true, v, { Vector2(-t, parapet), Vector2(-t, 0.0f) }, wall_paint.shaded(0.9f), 0.8f);
	m.moulding(w, plan, true, v + parapet, { Vector2(0.05f, -0.03f), Vector2(0.05f, 0.05f), Vector2(-t - 0.05f, 0.05f), Vector2(-t - 0.05f, -0.03f) }, cope);
	m.deck(w, u0 + t, n0 + t, u1 - t, n1 - t, v + 0.02f, top, 0.9f);
}

void shed_roof(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, float rise, const Roof &r, const Paint &wall_paint) {
	Mesher &m = s.m;
	float a = u0 - r.verge, b = u1 + r.verge, e1 = n1 + r.eave, e0 = n0 - r.eave;
	float g = rise / (n1 - n0), y1 = v - r.eave * g, y0 = v + rise + r.eave * g, t = s.lod == 2 ? 0.0f : r.thick;
	float run = Vector2(e1 - e0, y0 - y1).length();
	m.quad(w.at(a, y1 + t, e1), w.at(b, y1 + t, e1), w.at(b, y0 + t, e0), w.at(a, y0 + t, e0), Vector2(0, 0), Vector2(b - a, 0), Vector2(b - a, run), Vector2(0, run), r.top);
	if (s.lod == 2 && r.eave > 1.0f) {
		m.quad(w.at(b, y1, e1), w.at(a, y1, e1), w.at(a, y0, e0), w.at(b, y0, e0), r.edge.shaded(0.7f), 0.7f, 0.7f); // far out over the way in
	}
	m.tri(w.at(u1, v, n1), w.at(u1, v, n0), w.at(u1, v + rise, n0), Vector2(0, v), Vector2(n1 - n0, v), Vector2(n1 - n0, v + rise), wall_paint);
	m.tri(w.at(u0, v, n0), w.at(u0, v, n1), w.at(u0, v + rise, n0), Vector2(0, v), Vector2(n1 - n0, v), Vector2(0, v + rise), wall_paint);
	m.panel(side_of(w, u0, n0, u1, n1, 2), 0, v, u1 - u0, v + rise, wall_paint);
	if (s.lod == 2) {
		return;
	}
	Keep keep_853(s, false);
	m.quad(w.at(a, y1, e1), w.at(b, y1, e1), w.at(b, y1 + t, e1), w.at(a, y1 + t, e1), r.edge);
	m.quad(w.at(b, y0, e0), w.at(a, y0, e0), w.at(a, y0 + t, e0), w.at(b, y0 + t, e0), r.edge);
	m.quad(w.at(b, y1, e1), w.at(b, y0, e0), w.at(b, y0 + t, e0), w.at(b, y1 + t, e1), r.edge);
	m.quad(w.at(a, y0, e0), w.at(a, y1, e1), w.at(a, y1 + t, e1), w.at(a, y0 + t, e0), r.edge);
	m.quad(w.at(b, y1, e1), w.at(a, y1, e1), w.at(a, y0, e0), w.at(b, y0, e0), r.edge.shaded(0.7f), 0.7f, 0.7f);
}

static Rng side_luck(const Site &s, int k) {
	return Rng((uint64_t)s.seed * 7919u + (uint64_t)k * 131u + 5u);
}

bool has_stack(const Site &s, int k) {
	return s.style != 3 && s.style != 4 && side_luck(s, k).chance(0.38f);
}

void wall_picture(Site &s, const Frame &w, float len, float v0, float v1, int number) {
	if (s.lod > 1) {
		return;
	}
	float wide = std::fmin(len * 0.78f, (v1 - v0) * 1.8f), high = wide * 0.5f, c = len * 0.5f, v = (v0 + v1 - high) * 0.5f;
	Paint ad(PLAIN);
	ad.mode = ADVERT;
	ad.a = (uint8_t)(number & 7);
	const float out = 0.03f;
	s.m.panel(w, c - wide * 0.5f - 0.18f, v - 0.18f, c + wide * 0.5f + 0.18f, v + high + 0.18f, Paint(PLAIN, hex(0xd8d0bc)), 0.015f);
	s.m.quad(w.at(c - wide * 0.5f, v, out), w.at(c + wide * 0.5f, v, out), w.at(c + wide * 0.5f, v + high, out), w.at(c - wide * 0.5f, v + high, out), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0), ad);
}

void ivy(Site &s, const Frame &w, float u0, float u1, float v1, int salt) {
	if (s.lod > 1) {
		return;
	}
	// Strips of leaves of uneven height, the middle ones the tallest.
	Rng luck = side_luck(s, salt);
	Paint leaves(HEDGE, Color(0.62f, 0.7f, 0.5f));
	const int n = std::max(5, (int)((u1 - u0) / (s.lod ? 0.6f : 0.32f)));
	const float wide = (u1 - u0) / n, phase = luck.f(0.0f, 6.0f);
	for (int k = 0; k < n; k++) {
		const float a = u0 + wide * k, b = a + wide, t = std::fabs((k + 0.5f) / n - 0.5f) * 2.0f;
		const float top = std::fmax(v1 * (1.0f - 0.75f * t * t) * (0.86f + 0.1f * std::sin(k * 1.1f + phase)) * luck.f(0.86f, 1.0f), 0.5f), out = 0.05f + 0.1f * luck.f();
		s.m.box(w, a, 0, 0, b, top, out, leaves, s.lod ? FRONT : FRONT | LEFT | RIGHT, 0.7f, 1.0f);
		// Up to a point, leaning back to the wall.
		const float tip = top + wide * luck.f(0.7f, 1.6f), at = a + wide * luck.f(0.2f, 0.8f);
		const Vector3 p = w.at(a, top, out), q = w.at(b, top, out), r = w.at(at, tip, 0.01f);
		s.m.tri(p, q, r, Vector2(a, top), Vector2(b, top), Vector2(at, tip), leaves);
		if (s.near()) {
			s.m.tri(w.at(a, top, 0), p, r, Vector2(0, top), Vector2(out, top), Vector2(out, tip), leaves);
			s.m.tri(q, w.at(b, top, 0), r, Vector2(0, top), Vector2(out, top), Vector2(out, tip), leaves);
		}
	}
}

// What hangs on the side of a building: a downpipe with a waste pipe, meter boxes, vents.
// A bed along the foot of an open side wall: a low hedge, or bushes with flowers between. Only on the plot's own ground.
static void wall_bed(Site &s, const Frame &w, float len, int salt) {
	Rng luck = side_luck(s, salt);
	const float deep = std::fmin(s.w * 0.5f - std::fabs((w.at(0, 0, 0) - s.f.at(0, 0, 0)).dot(s.f.r)) - 0.05f, 0.75f);
	if (deep < 0.4f || len < 4.0f || std::fabs(w.n.dot(s.f.r)) < 0.9f) {
		return;
	}
	const float a = 0.35f, b = len - 0.35f;
	s.m.box(w, a, -0.3f, 0, b, 0.12f, deep, Paint(CONCRETE_SLAB, hex(0xa09c92)), OPEN);
	if (luck.chance(0.45f)) {
		hedge(s, w, a + 0.08f, 0.1f, b - 0.08f, deep - 0.08f, luck.f(0.5f, 0.9f));
		return;
	}
	s.m.box(w, a + 0.07f, 0.1f, 0, b - 0.07f, 0.13f, deep - 0.07f, Paint(PLAIN, hex(0x3a2c20)), TOP);
	const float step = luck.f(0.9f, 1.3f);
	const bool gay = luck.chance(0.7f);
	int n = 0;
	for (float u = a + 0.45f; u < b - 0.3f; u += step) {
		bush(s, w.at(u, 0.26f, deep * 0.5f), std::fmin(deep * 0.5f, 0.3f) + 0.05f * luck.f(), gay && n++ % 2 == 0);
	}
}

void wall_things(Site &s, const Frame &w, float len, float v0, float first, int floors, float each, int salt, const Paint &face) {
	Rng luck = side_luck(s, salt);
	if (s.lod < 2) {
		// A course of stone at each floor, which divides a long plain wall.
		for (int j = 0; j < floors && !s.out.unseen; j++) {
			const float v = v0 + first + j * each;
			s.m.box(w, 0, v - 0.08f, 0, len, v + 0.08f, 0.015f, face.shaded(0.8f), FRONT | LEFT | RIGHT);
		}
		// And the stone it stands on.
		if (!s.out.unseen) {
			s.m.box(w, 0, -0.3f, 0, len, v0 + 0.42f, 0.015f, face.shaded(0.7f), FRONT | LEFT | RIGHT);
		}
	}
	if (!s.near()) {
		return;
	}
	Keep keep_902(s, true);
	const int small = s.small;
	wall_bed(s, w, len, salt + 200);
	s.small = small; // whatever is built after it looks the same with a bed and without
	float top = v0 + first + floors * each;
	Paint pipe(PLAIN, luck.chance(0.5f) ? hex(0x2a2c2c) : hex(0x6a6e6c), GLOSS), box(PLAIN, hex(0xcfcfc8));
	float u = len * 0.93f;
	s.m.rod(w.at(u, 0.05f, 0.08f), w.at(u, top - 0.15f, 0.08f), 0.045f, 0.045f, 6, pipe);
	s.m.box(w, u - 0.13f, top - 0.35f, 0, u + 0.13f, top - 0.1f, 0.2f, pipe, ALL);
	for (float v = 1.2f; v < top - 0.6f; v += 2.4f) {
		s.m.box(w, u - 0.08f, v, 0, u + 0.08f, v + 0.05f, 0.13f, pipe, ALL);
	}
	if (floors > 0 && luck.chance(0.6f)) {
		// The waste of the bathroom joins it.
		float a = len * 0.7f, v = v0 + first + 0.25f;
		s.m.rod(w.at(a, v + 0.12f, 0.07f), w.at(u, v, 0.07f), 0.035f, 0.035f, 5, pipe);
	}
	float m = len * 0.1f;
	s.m.box(w, m, 0.55f, 0, m + 0.42f, 1.15f, 0.17f, box, OPEN);
	if (luck.chance(0.5f)) {
		s.m.box(w, m + 0.6f, 0.6f, 0, m + 0.9f, 1.05f, 0.14f, box.shaded(0.8f), OPEN);
	}
	for (int j = 0; j <= floors; j++) {
		if (luck.chance(0.5f)) {
			float a = len * luck.f(0.38f, 0.45f), v = (j ? v0 + first + (j - 1) * each : v0) + 2.1f;
			s.m.panel(w, a, v, a + 0.22f, v + 0.16f, Paint(SHUTTER, hex(0x8a8a84)), 0.015f);
		}
	}
}

void open_side(Site &s, const Frame &w, float len, float v0, float first, int floors, float each, const Facade &f, int k) {
	Rng luck = side_luck(s, k + 10);
	bool stack = has_stack(s, k);
	s.m.panel(w, 0, -0.5f, len, v0, f.wall, 0.0f, 0.6f, 0.75f);
	// Rows of windows, each with its place along the wall and its kind.
	std::vector<Item> columns;
	Item it;
	it.at = len * luck.f(0.2f, 0.3f);
	columns.push_back(it);
	if (len > 6.0f) {
		it.at = len * luck.f(0.6f, 0.68f);
		it.win = luck.chance(0.6f) ? (int)W_BATH : -1; // a bathroom or the stairs
		columns.push_back(it);
	}
	if (len > 10.0f) {
		it.at = len * luck.f(0.82f, 0.86f);
		it.win = -1;
		columns.push_back(it);
	}
	// Some have no windows above the ground, but a picture painted there; ivy climbs up others.
	Rng more = side_luck(s, k + 40);
	bool town = s.middle() || s.old_quarter();
	bool painted = floors > 1 && len > 7.0f && !stack && more.chance(town ? 0.4f : 0.0f);
	if (painted) {
		wall_picture(s, w, len, v0 + first + 0.2f, v0 + first + floors * each - 0.2f, more.i(8));
	} else if (more.chance(0.2f)) {
		float a = len * more.f(0.3f, 0.42f);
		ivy(s, w, a, a + more.f(1.4f, 2.6f), v0 + first + floors * each * more.f(0.3f, 0.95f), k + 60);
	}
	for (int j = 0; j <= floors; j++) {
		float v = j ? v0 + first + (j - 1) * each : v0;
		if (painted && j) {
			storey(s, w, 0, len, v, each, f, {}, 1.0f);
			continue;
		}
		std::vector<Item> row;
		for (const Item &c : columns) {
			bool there = luck.chance(j ? 0.88f : 0.55f);
			if (there && !(stack && std::fabs(c.at - len * 0.5f) < 1.3f)) {
				row.push_back(c);
			}
		}
		storey(s, w, 0, len, v, j ? each : first, f, row, j ? 1.0f : 0.75f);
	}
	wall_things(s, w, len, v0, first, floors, each, k + 100, f.wall);
}

void party_wall(Site &s, const Frame &w, float len, float v0, float v1, const Facade &f, int k) {
	if (s.lod > 1 || len < 5.0f || v1 - v0 < 6.0f || !(s.middle() || s.old_quarter())) {
		return;
	}
	Keep keep(s, false);
	Rng luck = side_luck(s, k + 80);
	const float high = v1 - v0, low = v1 - std::fmin(high * 0.55f, 7.5f), pick = luck.f();
	if (pick < 0.35f) {
		wall_picture(s, w, len, low, v1 - 0.3f, luck.i(8));
	} else if (pick < 0.7f) {
		// Small windows of bathrooms and stairs, looking over the roofs.
		const float at = len * luck.f(0.2f, 0.32f);
		int n = 0;
		for (float v = v1 - 2.0f; v > low; v -= 3.0f) {
			for (float u : { at, len - at * 1.2f }) {
				Opening o{ u - 0.4f, v - 0.5f, u + 0.4f, v + 0.5f };
				one_window(s, w, o, -0.02f, W_BATH, f.frame, (uint8_t)(90 + n++));
				if (s.near()) {
					s.m.box(w, o.u0 - 0.06f, o.v0 - 0.08f, 0, o.u1 + 0.06f, o.v0, 0.08f, f.trim, OPEN | BOTTOM);
				}
			}
		}
	} else {
		// What is left of a house that once stood against it: its gable in another colour, and its chimney breast.
		Paint old = luck.chance(0.5f) ? Paint(BRICK_OLD, Color(0.62f, 0.58f, 0.54f)) : Paint(RENDER, hex(0xc9bda4));
		const float half = len * luck.f(0.3f, 0.4f), c = len * 0.5f, eaves = v0 + high * 0.55f, tip = std::fmin(eaves + half * 0.8f, v1 - 0.5f);
		s.m.panel(w, c - half, v0, c + half, eaves, old, 0.012f);
		s.m.tri(w.at(c - half, eaves, 0.012f), w.at(c + half, eaves, 0.012f), w.at(c, tip, 0.012f), Vector2(c - half, eaves), Vector2(c + half, eaves), Vector2(c, tip), old);
		s.m.box(w, c - 0.55f, v0, 0, c + 0.55f, v1 + 0.9f, 0.22f, f.wall.shaded(0.9f), OPEN);
	}
	if (s.near()) {
		s.m.rod(w.at(len * 0.95f, v0, 0.08f), w.at(len * 0.95f, v1 - 0.2f, 0.08f), 0.045f, 0.045f, 6, Paint(PLAIN, hex(0x3a3e3e), GLOSS));
	}
}

void service_side(Site &s, const Frame &w, float len, float height, const Paint &wall_paint, int k) {
	Rng luck = side_luck(s, k + 20);
	s.m.panel(w, 0, -0.5f, len, height, wall_paint, 0.0f, 0.65f, 1.0f);
	if (s.lod > 1 || height < 3.0f) {
		return;
	}
	Keep keep_935(s, false);
	int n = std::max(1, (int)(len / 4.4f));
	float bay = len / n;
	for (int i = 0; i < n; i++) {
		float a = bay * i + 0.6f, b = bay * (i + 1) - 0.6f;
		if (luck.chance(0.1f)) {
			s.m.panel(w, a, 0.5f, b, height - 0.7f, Paint(SHUTTER, hex(0x4a5054), METAL), 0.03f, 0.8f, 1.0f);
		} else {
			// A window onto what goes on inside, in panes.
			static const uint8_t rooms[] = { 14, 15, 2, 10, 14 };
			Paint glass(PLAIN);
			glass.mode = SHOP;
			glass.a = rooms[luck.i(5)];
			float wide = b - a, tall = height - 1.3f;
			s.m.quad(w.at(a, 0.75f, 0.02f), w.at(b, 0.75f, 0.02f), w.at(b, height - 0.55f, 0.02f), w.at(a, height - 0.55f, 0.02f), Vector2(0, 0), Vector2(wide, 0), Vector2(wide, tall), Vector2(0, tall), glass, 1.0f, 1.0f, Vector2(wide, tall));
			int parts = std::max(2, (int)std::round(wide / 1.1f));
			for (int j = 0; j <= parts; j++) {
				float u = a + wide * j / parts;
				s.m.box(w, u - 0.035f, 0.75f, 0, u + 0.035f, height - 0.55f, 0.07f, Paint(PLAIN, hex(0x2c3034), METAL), FRONT | LEFT | RIGHT);
			}
			s.m.box(w, a, height - 0.6f, 0, b, height - 0.5f, 0.09f, Paint(PLAIN, hex(0x2c3034), METAL), FRONT | TOP | BOTTOM);
			s.m.box(w, a - 0.06f, 0.55f, 0, b + 0.06f, 0.75f, 0.12f, wall_paint.shaded(0.8f), OPEN | BOTTOM);
		}
		s.m.box(w, bay * i - 0.06f, 0, 0, bay * i + 0.06f, height, 0.05f, wall_paint.shaded(0.8f), SIDES);
	}
	s.m.box(w, 0, height - 0.2f, 0, len, height, 0.1f, wall_paint.shaded(0.75f), OPEN | BOTTOM);
}

void gable_end(Site &s, const Frame &w, float len, float top, float ridge, const Facade &f, int k) {
	float c = len * 0.5f;
	if (!has_stack(s, k)) {
		if (ridge - top > 2.4f && s.lod < 2) {
			Keep keep(s, false);
			Opening o{ c - 0.4f, top + 0.45f, c + 0.4f, top + 1.45f };
			one_window(s, w, o, -0.02f, W_DORMER, f.frame, (uint8_t)(50 + k));
			s.m.box(w, o.u0 - 0.1f, o.v0 - 0.08f, 0, o.u1 + 0.1f, o.v0, 0.09f, f.trim, OPEN | BOTTOM);
			s.m.box(w, o.u0 - 0.1f, o.v1, 0, o.u1 + 0.1f, o.v1 + 0.14f, 0.04f, f.trim, OPEN | BOTTOM);
		}
		return;
	}
	Paint pt = f.wall.layer <= BRICK_BROWN ? f.wall : Paint(BRICK_OLD);
	s.m.box(w, c - 0.75f, -0.5f, -0.05f, c + 0.75f, 2.6f, 0.42f, pt, OPEN, 0.65f, 1.0f);
	// Sloping shoulders, then the flue.
	s.m.quad(w.at(c - 0.75f, 2.6f, 0.42f), w.at(c + 0.75f, 2.6f, 0.42f), w.at(c + 0.42f, 3.3f, 0.42f), w.at(c - 0.42f, 3.3f, 0.42f), pt);
	s.m.quad(w.at(c - 0.75f, 2.6f, 0.0f), w.at(c - 0.75f, 2.6f, 0.42f), w.at(c - 0.42f, 3.3f, 0.42f), w.at(c - 0.42f, 3.3f, 0.0f), pt);
	s.m.quad(w.at(c + 0.75f, 2.6f, 0.42f), w.at(c + 0.75f, 2.6f, 0.0f), w.at(c + 0.42f, 3.3f, 0.0f), w.at(c + 0.42f, 3.3f, 0.42f), pt);
	s.m.box(w, c - 0.42f, 3.3f, -0.25f, c + 0.42f, ridge + 0.9f, 0.42f, pt, SIDES | TOP);
	if (s.near()) {
		Keep keep(s, true);
		s.m.box(w, c - 0.48f, ridge + 0.62f, -0.31f, c + 0.48f, ridge + 0.74f, 0.48f, pt.shaded(0.9f), ALL);
		for (float e : { -0.2f, 0.2f }) {
			Vector3 p = w.at(c + e, ridge + 0.9f, 0.08f);
			s.m.rod(p, p + Vector3(0, 0.4f, 0), 0.11f, 0.09f, 8, Paint(PLAIN, hex(0xb5714a)), true);
		}
	}
}

void chimney(Site &s, const Frame &w, float u, float n, float v0, float v1, const Paint &pt, int pots, bool across) {
	float a = 0.28f, b = 0.22f + 0.17f * pots;
	float hu = across ? b : a, hn = across ? a : b;
	s.m.box(w, u - hu, v0, n - hn, u + hu, v1, n + hn, pt, SIDES | TOP);
	if (s.lod > 0) {
		return;
	}
	Keep keep_986(s, true);
	s.m.box(w, u - hu - 0.05f, v1 - 0.22f, n - hn - 0.05f, u + hu + 0.05f, v1 - 0.12f, n + hn + 0.05f, pt.shaded(0.9f), ALL);
	s.m.box(w, u - hu - 0.04f, v1, n - hn - 0.04f, u + hu + 0.04f, v1 + 0.06f, n + hn + 0.04f, Paint(CONCRETE, hex(0xa8a49a)), ALL);
	for (int k = 0; k < pots; k++) {
		float t = (k + 0.5f) / pots * 2.0f - 1.0f;
		Vector3 p = w.at(u + (across ? t * (hu - 0.06f) : 0.0f), v1 + 0.06f, n + (across ? 0.0f : t * (hn - 0.06f)));
		s.m.rod(p, p + Vector3(0, 0.42f, 0), 0.12f, 0.095f, 8, Paint(PLAIN, hex(0xb5714a)), true);
	}
}

// What gathers round a door: a step, a lamp, bells, letters, a mat, a pot.
void by_the_door(Site &s, const Frame &w, float u, bool homes, float v) {
	if (!s.near()) {
		return;
	}
	Keep keep(s, true);
	Rng &r = s.rng;
	Mesher &m = s.m;
	if (v < 0.05f) {
		m.box(w, u - 0.62f, 0, 0, u + 0.62f, 0.07f, 0.24f, Paint(CONCRETE, hex(0xb4aea2)), OPEN);
	}
	Paint lamp(PLAIN, hex(0xffd8a0));
	lamp.mode = GLOW;
	lamp.a = 130;
	float side = r.chance(0.5f) ? 1.0f : -1.0f;
	m.box(w, u + side * 0.66f - 0.05f, v + 2.15f, 0, u + side * 0.66f + 0.05f, v + 2.4f, 0.13f, lamp, ALL);
	m.box(w, u + side * 0.66f - 0.07f, v + 2.4f, 0, u + side * 0.66f + 0.07f, v + 2.45f, 0.17f, Paint(PLAIN, hex(0x1c1e20), METAL), ALL);
	if (homes) {
		m.box(w, u - side * 0.64f - 0.07f, v + 1.25f, 0, u - side * 0.64f + 0.07f, v + 1.58f, 0.03f, Paint(PLAIN, hex(0xa8acb0), METAL), OPEN | BOTTOM);
	}
	if (r.chance(0.4f)) {
		s.prop(P_POT, w.at(u - side * 0.95f, 0.02f, 0.26f), yaw_of(w.n));
	}
}

// Steps down to a basement before the wall, behind railings: the hole is only dark, for nobody sees to its foot from the street.
void basement(Site &s, const Frame &w, float u, float wide, float deep, float v) {
	if (!s.near()) {
		return;
	}
	Keep keep(s, true);
	Mesher &m = s.m;
	float a = u - wide * 0.5f, b = u + wide * 0.5f;
	Paint dark(CONCRETE, hex(0x1c1c1e));
	m.box(w, a, 0.0f, 0, b, v, deep, dark, TOP);
	for (int k = 0; k < 3; k++) {
		float x = a + 0.05f + 0.27f * k; // the first steps are light, the next ones already in shade
		m.box(w, x, v, 0.12f, x + 0.25f, v + 0.012f, deep - 0.12f, Paint(CONCRETE, hex(0xa09a90)).shaded(1.0f - 0.32f * k), TOP);
	}
	Paint kerb(CONCRETE, hex(0xb0aa9c));
	m.box(w, a, 0, deep, b, v + 0.12f, deep + 0.14f, kerb, OPEN | BOTTOM);
	m.box(w, b, 0, 0, b + 0.14f, v + 0.12f, deep + 0.14f, kerb, OPEN | BOTTOM);
	Color iron = hex(0x181c1e);
	railing(s, w, a, b + 0.1f, v + 0.12f, deep + 0.07f, 0.9f, R_BARS, iron);
	railing(s, Frame{ w.at(b + 0.07f, 0, deep), -w.n, w.up, w.r }, 0, deep, v + 0.12f, 0, 0.9f, R_BARS, iron);
	s.solid_box(w, a, 0, 0, b + 0.14f, v + 1.0f, deep + 0.14f);
}

void aerial(Site &s, const Vector3 &at, float h, int kind) {
	if (s.lod > 0) {
		return;
	}
	Keep keep_1000(s, true);
	Paint p(PLAIN, hex(0x9a9ea2), METAL);
	if (kind == 0) {
		// A television aerial: a mast and a row of short rods.
		s.m.rod(at, at + Vector3(0, h, 0), 0.018f, 0.014f, 5, p);
		float g = s.rng.f() * 6.28f;
		Vector3 d(std::cos(g), 0, std::sin(g)), e(-d.z, 0, d.x);
		Vector3 c = at + Vector3(0, h - 0.1f, 0);
		s.m.rod(c - d * 0.5f, c + d * 0.6f, 0.01f, 0.01f, 4, p);
		for (int k = 0; k < 7; k++) {
			Vector3 q = c + d * (-0.45f + 0.16f * k);
			float l = 0.24f - 0.018f * k;
			s.m.rod(q - e * l, q + e * l, 0.006f, 0.006f, 3, p);
		}
	} else {
		// A dish.
		float g = 2.4f;
		Vector3 d(std::sin(g), 0.5f, std::cos(g));
		d = d.normalized();
		s.m.rod(at, at + Vector3(0, h * 0.4f, 0), 0.02f, 0.02f, 5, p);
		Vector3 c = at + Vector3(0, h * 0.4f + 0.1f, 0);
		s.m.rod(c, c + d * 0.1f, 0.05f, 0.34f, 12, Paint(PLAIN, hex(0xc8c8c4)));
		s.m.rod(c + d * 0.1f, c, 0.34f, 0.05f, 12, Paint(PLAIN, hex(0xd8d8d4)));
		s.m.rod(c, c + d * 0.38f, 0.012f, 0.02f, 4, p);
	}
}

void roof_plant(Site &s, const Frame &w, float u0, float n0, float u1, float n1, float v, int kind) {
	if (s.lod > 1 || u1 - u0 < 3.0f || n1 - n0 < 3.0f) {
		return;
	}
	Keep keep(s, false);
	Keep keep_1031(s, false);
	Mesher &m = s.m;
	Rng &rng = s.rng;
	Paint grey(CLADDING, hex(0xa8adb0)), pale(PLAIN, hex(0xc4c8c8)), dark(SHUTTER, hex(0x585e62));
	float um = (u0 + u1) * 0.5f;
	// Stair head or lift room.
	float a = rng.f(3.0f, 4.5f), b = rng.f(3.0f, 4.0f), h = rng.f(2.4f, 3.0f);
	float x = u0 + (u1 - u0 - a) * rng.f(0.2f, 0.8f), z = n0 + (n1 - n0 - b) * rng.f(0.1f, 0.4f);
	m.box(w, x, v, z, x + a, v + h, z + b, kind == 1 ? Paint(BRICK_BROWN) : kind == 2 ? Paint(RENDER_ROUGH, hex(0xd8cdb8)) : grey, SIDES | TOP, 0.8f, 1.0f);
	if (s.lod == 1) {
		return;
	}
	m.box(w, x - 0.12f, v + h, z - 0.12f, x + a + 0.12f, v + h + 0.12f, z + b + 0.12f, pale, ALL);
	m.panel(w, x + 0.5f, v, x + 1.4f, v + 2.05f, Paint(PLAIN, hex(0x4a5258), GLOSS), z + b + 0.01f);
	int units = std::min(6, (int)((u1 - u0) * (n1 - n0) / 45.0f) + 1);
	for (int k = 0; k < units; k++) {
		float p = rng.f(u0 + 0.8f, u1 - 2.4f), q = rng.f(n0 + 0.8f, n1 - 1.8f);
		if (p + 1.7f > x && p < x + a && q + 1.2f > z && q < z + b) {
			continue;
		}
		float uw = rng.f(1.0f, 1.7f), uh = rng.f(0.8f, 1.4f), ud = rng.f(0.8f, 1.1f);
		m.box(w, p, v + 0.15f, q, p + uw, v + 0.15f + uh, q + ud, pale, SIDES | TOP);
		m.panel(w, p + 0.08f, v + 0.25f, p + uw - 0.08f, v + uh, dark, q + ud + 0.01f);
		Vector3 fan = w.at(p + uw * 0.5f, v + 0.15f + uh, q + ud * 0.5f);
		m.rod(fan, fan + Vector3(0, 0.12f, 0), 0.34f, 0.34f, 12, dark, true);
	}
	for (int k = 0; k < 3; k++) {
		float pu = rng.f(u0 + 0.6f, u1 - 0.6f), pn = rng.f(n0 + 0.6f, n1 - 0.6f); // never two dice in one call
		Vector3 p = w.at(pu, v, pn);
		m.rod(p, p + Vector3(0, rng.f(0.5f, 1.0f), 0), 0.07f, 0.07f, 6, pale, true);
	}
	if (rng.chance(0.4f)) {
		// A run of duct.
		float q = rng.f(n0 + 1.0f, n1 - 1.6f);
		m.box(w, u0 + 1.0f, v + 0.35f, q, um, v + 0.8f, q + 0.5f, Paint(PLAIN, hex(0xb0b6ba), METAL), SIDES | TOP);
	}
	if (kind == 2) {
		// Water tanks, as roofs in dry country have.
		for (int k = 0; k < 2; k++) {
			float pu = rng.f(u0 + 1.0f, u1 - 1.0f), pn = rng.f(n0 + 1.0f, n1 - 1.0f);
			Vector3 p = w.at(pu, v + 0.35f, pn);
			m.lathe(p, { Vector2(0.62f, 0), Vector2(0.62f, 1.15f), Vector2(0.45f, 1.35f), Vector2(0.18f, 1.42f), Vector2(0.0f, 1.42f) }, 12, Paint(PLAIN, rng.chance(0.5f) ? hex(0x20242a) : hex(0xe0e0dc), GLOSS));
			m.box(Frame{ p, w.r, w.up, w.n }, -0.5f, -0.35f, -0.5f, 0.5f, 0, 0.5f, Paint(CONCRETE, hex(0xb0aca0)), SIDES);
		}
	}
	aerial(s, w.at(x + a * 0.5f, v + h, z + b * 0.5f), rng.f(1.8f, 3.2f), 0);
	if (rng.chance(0.6f)) {
		aerial(s, w.at(u0 + 1.0f, v, n1 - 1.0f), 1.6f, 1);
	}
}

} // namespace kit
