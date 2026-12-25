// Meshes of streets and junctions: carriageways, kerbs, pavements, corners,
// roundabouts, turning places and paint, merged into square tiles so that a whole
// city takes few draw calls. Two surfaces: "road" (asphalt and its markings, see
// road.gdshader) and "stone" (kerbs, pavements and islands, see pavement.gdshader).
//
// Everything is made of rows across: a street is a row every few metres, a corner
// is the same strip of kerb and pavement bent round from one street to the next, so
// pavements run on unbroken wherever streets meet.

#include "world_gen.h"

#include "../util/noise.h"

#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>

#include <algorithm>
#include <cmath>

using namespace fnoise;

namespace godot {

namespace {

const double PI = 3.14159265358979323846;
const double KERB = 0.12; // how high a kerb stands
const double KERB_WIDE = 0.16;
const double PAINT_UP = 0.014;

struct P2 {
	double x, z;
};
inline P2 operator+(P2 a, P2 b) { return { a.x + b.x, a.z + b.z }; }
inline P2 operator-(P2 a, P2 b) { return { a.x - b.x, a.z - b.z }; }
inline P2 operator*(P2 a, double k) { return { a.x * k, a.z * k }; }
inline double dot(P2 a, P2 b) { return a.x * b.x + a.z * b.z; }
inline double cross(P2 a, P2 b) { return a.x * b.z - a.z * b.x; }
inline double len(P2 a) { return std::sqrt(a.x * a.x + a.z * a.z); }
inline P2 unit(P2 a) {
	double l = len(a);
	return l > 1e-9 ? P2{ a.x / l, a.z / l } : P2{ 1.0, 0.0 };
}
inline P2 right_of(P2 t) { return { -t.z, t.x }; }

// What a spot of the stone surface is; read by pavement.gdshader from COLOR.r.
enum Stone {
	SLABS = 0,
	KERBSTONE = 1,
	TURF = 2,
	EARTH = 3,
};

// The way a spot of the road surface is painted; read by road.gdshader from CUSTOM0.
struct Lanes {
	float lanes = 0.0f, width = 0.0f, median = 0.0f, park = 0.0f;
};
const Lanes BARE = { -1.0f, 0.0f, 0.0f, 0.0f }; // asphalt with nothing on it
const double PARTING = 60.0; // metres from a junction within which two of its roads may still lie close together
const Lanes PAINT = { -2.0f, 0.0f, 0.0f, 0.0f }; // all paint

struct Surf {
	std::vector<Vector3> v, n;
	std::vector<Vector2> uv, uv2;
	std::vector<Color> c;
	std::vector<float> custom;
	std::vector<int32_t> ind;

	int add(Vector3 p, Vector3 normal, Vector2 a, Vector2 b, Color col, const Lanes &l) {
		v.push_back(p);
		n.push_back(normal);
		uv.push_back(a);
		uv2.push_back(b);
		c.push_back(col);
		custom.insert(custom.end(), { l.lanes, l.width, l.median, l.park });
		return (int)v.size() - 1;
	}
	// Turned so that the side it shows is the one its first corner's normal points to.
	void tri(int a, int b, int d) {
		Vector3 up = (v[(size_t)b] - v[(size_t)a]).cross(v[(size_t)d] - v[(size_t)a]);
		if (up.dot(n[(size_t)a] + n[(size_t)b] + n[(size_t)d]) > 0.0f) {
			std::swap(b, d);
		}
		ind.push_back(a);
		ind.push_back(b);
		ind.push_back(d);
	}
	void quad(int a, int b, int d, int e) { // a-b and e-d are opposite sides
		tri(a, b, d);
		tri(a, d, e);
	}
};

struct Rim { // a point on the edge of a carriageway, and what lies beyond it
	P2 p;
	double y;
	P2 out; // away from the carriageway
	double tilt = 0.0; // climb per metre outwards
	double pave = 0.0;
	double s = 0.0; // metres along
};

struct Mouth { // where a road meets a junction
	const WorldGen::Road *road;
	bool starts;
	P2 c, away; // middle, and the way that leads off
	double angle, half, pave, s;
	double y_at(double side) const { return y + tilt * side; }
	double y = 0.0, tilt = 0.0; // tilt towards the right of the way off
	double climb = 0.0; // along the way off
};

struct Reach { // the carriageway of one road of a junction, from the middle of that outwards
	const WorldGen::Road *road;
	std::vector<P2> line;
	double half;
	bool paved;
};

// How wide a pavement can be at p, on the edge of a carriageway, before it is halfway to that of
// another road of the junction: where two roads part at a sharp angle their pavements end in a point.
double room_for(P2 p, P2 out, double want, const std::vector<Reach> &arms, const WorldGen::Road *own) {
	const double STEP = 0.25;
	auto slack = [&](double w) {
		const P2 q = p + out * w;
		double least = 1e9;
		for (const Reach &a : arms) {
			if (a.road == own) {
				continue;
			}
			double d = 1e18;
			for (size_t i = 0; i + 1 < a.line.size(); i++) {
				const P2 ab = a.line[i + 1] - a.line[i];
				const double f = clamp01(dot(q - a.line[i], ab) / std::max(dot(ab, ab), 1e-9));
				const P2 e = q - (a.line[i] + ab * f);
				d = std::min(d, dot(e, e));
			}
			least = std::min(least, std::sqrt(d) - a.half - (a.paved ? w * 0.96 - 0.2 : -0.08));
		}
		return least;
	};
	double before = slack(0.0);
	for (double w = 0.0; w < want; w += STEP) {
		const double next = std::min(w + STEP, want), now = slack(next);
		if (now < 0.0) {
			return before <= 0.0 ? w : w + (next - w) * before / (before - now);
		}
		before = now;
	}
	return want;
}

struct Tile {
	double ox, oz;
	int lod;
	double drive_side;
	Surf road, stone;
	std::vector<Vector3> laps; // felt but not drawn: see lap()

	Vector3 at(P2 p, double y) const { return Vector3((float)(p.x - ox), (float)y, (float)(p.z - oz)); }

	// Kerb and pavement, or a grass verge, along a line of rim points.
	void strip(const std::vector<Rim> &line) {
		if (line.size() < 2) {
			return;
		}
		const Vector3 up(0.0f, 1.0f, 0.0f);
		std::vector<std::array<int, 7>> rows;
		std::vector<std::array<int, 3>> verge;
		for (size_t i = 0; i < line.size(); i++) {
			const Rim &r = line[i];
			double paved = clamp01(r.pave / 0.6), kerb = KERB * paved;
			Vector3 out((float)r.out.x, 0.0f, (float)r.out.z);
			auto spot = [&](double d, double dy) { return at(r.p + r.out * d, r.y + r.tilt * d + dy); };
			Vector3 lean = (up - out * (float)r.tilt).normalized();
			auto put = [&](double d, double dy, Vector3 n, int kind) {
				return stone.add(spot(d, dy), n, Vector2((float)d, (float)r.s), Vector2((float)r.pave, 0.0f), Color((float)kind / 4.0f, 0.0f, 0.0f, 1.0f), BARE);
			};
			std::array<int, 7> row;
			row[0] = put(0.0, -0.03, -out, KERBSTONE);
			row[1] = put(0.012, kerb, -out, KERBSTONE);
			row[2] = put(0.012, kerb, lean, KERBSTONE);
			row[3] = put(KERB_WIDE, kerb, lean, KERBSTONE);
			row[4] = put(KERB_WIDE, kerb, lean, SLABS);
			row[5] = put(std::max(r.pave, KERB_WIDE + 0.02), kerb, lean, SLABS);
			row[6] = put(std::max(r.pave, KERB_WIDE + 0.02) + 0.14, kerb - 0.4, lean, EARTH);
			rows.push_back(row);
			// Without a pavement the edge falls away to the ground, as beside an open road.
			auto edge = [&](double d, double dy) {
				return road.add(spot(d, dy), (lean + out * 0.12f).normalized(), Vector2((float)(100.0 + d), (float)r.s), Vector2(100.0f, 1.0f), Color(0.0f, 0.0f, 0.0f, 1.0f), BARE);
			};
			verge.push_back({ edge(0.0, 0.0), edge(0.4, -0.035), edge(1.6, -0.24) });
		}
		for (size_t i = 0; i + 1 < line.size(); i++) {
			const auto &a = rows[i], &b = rows[i + 1];
			if (line[i].pave > 0.05 || line[i + 1].pave > 0.05) {
				if (lod < 2) {
					stone.quad(a[0], a[1], b[1], b[0]);
				}
				stone.quad(a[2], a[3], b[3], b[2]);
				stone.quad(a[4], a[5], b[5], b[4]);
				if (lod < 2) {
					stone.quad(a[5], a[6], b[6], b[5]);
				}
			} else {
				road.quad(verge[i][0], verge[i][1], verge[i + 1][1], verge[i + 1][0]);
				road.quad(verge[i][1], verge[i][2], verge[i + 1][2], verge[i + 1][1]);
			}
		}
	}

	// Two pieces of road that meet may lie in different tiles, whose corners are rounded each in
	// their own way. So that no wheel finds the hair's breadth between them, what is felt of a
	// junction reaches a little way out over each of its roads.
	void lap(const Mouth &m) {
		const double OVER = 0.05, IN = 0.01;
		const P2 side = right_of(m.away);
		const P2 a = m.c - side * m.half, b = m.c + side * m.half, on = m.away * OVER, back = m.away * IN;
		const double ya = m.y_at(-m.half), yb = m.y_at(m.half), up = m.climb * OVER, down = m.climb * IN;
		const Vector3 q[4] = { at(a - back, ya - down), at(b - back, yb - down), at(b + on, yb + up), at(a + on, ya + up) };
		const bool turned = (q[1] - q[0]).cross(q[2] - q[0]).y > 0.0f; // as Surf::tri has it
		for (int k : { 0, turned ? 2 : 1, turned ? 1 : 2, 0, turned ? 3 : 2, turned ? 2 : 3 }) {
			laps.push_back(q[k]);
		}
	}

	void paint(P2 a, double ya, P2 b, double yb, P2 c, double yc, P2 d, double yd) {
		const Vector3 up(0.0f, 1.0f, 0.0f);
		int k[4], i = 0;
		for (auto &q : { std::make_pair(a, ya), std::make_pair(b, yb), std::make_pair(c, yc), std::make_pair(d, yd) }) {
			k[i++] = road.add(at(q.first, q.second + PAINT_UP), up, Vector2(0.0f, 0.0f), Vector2(100.0f, 1.0f), Color(0.0f, 0.0f, 1.0f, 1.0f), PAINT);
		}
		road.quad(k[0], k[1], k[2], k[3]);
	}
};

Dictionary arrays_of(const Surf &s) {
	Dictionary d;
	PackedVector3Array v, n;
	PackedVector2Array a, b;
	PackedColorArray c;
	PackedFloat32Array f;
	PackedInt32Array i;
	v.resize((int64_t)s.v.size());
	n.resize((int64_t)s.n.size());
	a.resize((int64_t)s.uv.size());
	b.resize((int64_t)s.uv2.size());
	c.resize((int64_t)s.c.size());
	f.resize((int64_t)s.custom.size());
	i.resize((int64_t)s.ind.size());
	std::copy(s.v.begin(), s.v.end(), v.ptrw());
	std::copy(s.n.begin(), s.n.end(), n.ptrw());
	std::copy(s.uv.begin(), s.uv.end(), a.ptrw());
	std::copy(s.uv2.begin(), s.uv2.end(), b.ptrw());
	std::copy(s.c.begin(), s.c.end(), c.ptrw());
	std::copy(s.custom.begin(), s.custom.end(), f.ptrw());
	std::copy(s.ind.begin(), s.ind.end(), i.ptrw());
	d["vertices"] = v;
	d["normals"] = n;
	d["uvs"] = a;
	d["uv2s"] = b;
	d["colors"] = c;
	d["custom"] = f;
	d["indices"] = i;
	return d;
}

std::vector<double> lengths(const WorldGen::Road &r) {
	std::vector<double> s(r.x.size(), 0.0);
	for (size_t i = 1; i < s.size(); i++) {
		s[i] = s[i - 1] + std::hypot(r.x[i] - r.x[i - 1], r.z[i] - r.z[i - 1]);
	}
	return s;
}

} // namespace

// How far from its end a road gives way to the surface of its junction.
double WorldGen::mouth_at(const Road &r, bool start) {
	const NodeInfo &n = start ? r.a : r.b;
	double m = n.radius;
	if (n.dead_end) {
		double half = r.half_width + r.park;
		m = std::sqrt(std::max(n.radius * n.radius - half * half, 4.0));
	}
	return std::min(m, r.length * 0.45);
}

// The squares of ground, TILE metres wide, in which a cell has streets or junctions.
PackedInt32Array WorldGen::get_street_tiles(int64_t ci, int64_t cj) {
	ensure_cell_locked_free(ci, cj);
	std::shared_lock<std::shared_mutex> lock(mtx);
	PackedInt32Array out;
	auto it = cells.find(key(ci, cj));
	if (it == cells.end()) {
		return out;
	}
	std::vector<std::pair<int64_t, int64_t>> list;
	for (const auto &r : it->second.roads) {
		if (r->in_town) {
			list.push_back({ (int64_t)std::floor(r->x[r->x.size() / 2] / TILE), (int64_t)std::floor(r->z[r->x.size() / 2] / TILE) });
		}
	}
	for (const auto &n : it->second.nodes) {
		if (!n->arms.empty()) {
			list.push_back({ (int64_t)std::floor(n->x / TILE), (int64_t)std::floor(n->z / TILE) });
		}
	}
	std::sort(list.begin(), list.end());
	list.erase(std::unique(list.begin(), list.end()), list.end());
	for (auto &t : list) {
		out.push_back((int32_t)t.first);
		out.push_back((int32_t)t.second);
	}
	return out;
}

Dictionary WorldGen::build_street_tile(int64_t ci, int64_t cj, int64_t tx, int64_t tz, int64_t lod, double drive_side) {
	Dictionary out;
	ensure_cell_locked_free(ci, cj);
	// The roads that come in from other cells.
	std::vector<std::pair<int64_t, int64_t>> need;
	{
		std::shared_lock<std::shared_mutex> lock(mtx);
		auto it = cells.find(key(ci, cj));
		if (it == cells.end()) {
			return out;
		}
		for (const auto &n : it->second.nodes) {
			for (const NodeInfo::Arm &a : n->arms) {
				if (a.ci != ci || a.cj != cj) {
					need.push_back({ a.ci, a.cj });
				}
			}
		}
	}
	for (auto &c : need) {
		ensure_cell_locked_free(c.first, c.second);
	}
	std::shared_lock<std::shared_mutex> lock(mtx);
	auto it = cells.find(key(ci, cj));
	if (it == cells.end()) {
		return out;
	}
	Tile t;
	t.ox = ((double)tx + 0.5) * TILE;
	t.oz = ((double)tz + 0.5) * TILE;
	t.lod = (int)lod;
	t.drive_side = drive_side;
	const Vector3 up(0.0f, 1.0f, 0.0f);
	const double row_gap = lod == 0 ? 3.0 : (lod == 1 ? 9.0 : 26.0);
	auto reaches = [&](const NodeInfo &n) {
		std::vector<Reach> all;
		for (const NodeInfo::Arm &a : n.arms) {
			const Road *r = find_road(a.ci, a.cj, a.n);
			if (!r) {
				continue;
			}
			Reach e;
			e.road = r;
			e.half = r->half_width + (r->in_town ? r->park : 0.0);
			e.paved = r->in_town && r->pave > 0.05;
			const size_t count = r->x.size();
			double gone = 0.0;
			for (size_t i = 0; i < count && gone < PARTING; i++) {
				const size_t k = a.starts ? i : count - 1 - i;
				const P2 p{ r->x[k], r->z[k] };
				gone += e.line.empty() ? 0.0 : len(p - e.line.back());
				e.line.push_back(p);
			}
			all.push_back(e);
		}
		return all;
	};

	// --- Streets
	for (const auto &rp : it->second.roads) {
		const Road &r = *rp;
		if (!r.in_town || (int64_t)std::floor(r.x[r.x.size() / 2] / TILE) != tx || (int64_t)std::floor(r.z[r.x.size() / 2] / TILE) != tz) {
			continue;
		}
		const std::vector<double> s = lengths(r);
		const double from = mouth_at(r, true), to = r.length - mouth_at(r, false);
		if (to - from < 0.5) {
			continue;
		}
		const int rows = std::max(1, (int)std::ceil((to - from) / row_gap));
		const double half = r.half_width, edge = half + r.park;
		std::vector<double> lat;
		if (lod == 2) {
			lat = { -edge, 0.0, edge };
		} else if (r.park > 0.0) {
			lat = { -edge, -half, 0.0, half, edge };
		} else {
			lat = { -half, 0.0, half };
		}
		const Lanes lanes = { (float)r.lanes, (float)r.lane_width, (float)r.median, (float)r.park };
		std::vector<Rim> left, right, island_l, island_r;
		std::vector<int> before, here;
		std::vector<Reach> beside[2]; // the other roads at each end
		for (int end = 0; end < 2; end++) {
			const NodeInfo *node = find_node(ci, cj, end == 0 ? r.a.k : r.b.k);
			if (node && node->arms.size() > 1) {
				beside[end] = reaches(*node);
			}
		}
		size_t seg = 0;
		for (int k = 0; k <= rows; k++) {
			double d = lerp(from, to, (double)k / rows);
			while (seg + 2 < s.size() && s[seg + 1] < d) {
				seg++;
			}
			CurvePoint c = road_curve(r, (double)seg + clamp01((d - s[seg]) / std::max(s[seg + 1] - s[seg], 1e-6)));
			P2 p{ c.x, c.z }, side{ -c.tz, c.tx };
			Vector3 nrm = Vector3((float)side.x, (float)c.bank, (float)side.z).cross(Vector3((float)c.tx, (float)c.grade, (float)c.tz)).normalized();
			nrm = nrm.y < 0.0f ? -nrm : nrm;
			double fade = std::min(smoothstep(from + 0.5, from + 1.0, d), smoothstep(from + 0.5, from + 1.0, r.length - d + from - (r.length - to)));
			here.clear();
			for (double l : lat) {
				here.push_back(t.road.add(t.at(p + side * l, c.y + c.bank * l), nrm, Vector2((float)l, (float)d), Vector2((float)half, (float)std::min(r.cls, 1)), Color((float)fade, 0.0f, 1.0f, 1.0f), lanes));
			}
			for (size_t q = 0; k > 0 && q + 1 < here.size(); q++) {
				t.road.quad(before[q], before[q + 1], here[q + 1], here[q]);
			}
			before = here;
			for (int hand = 0; hand < 2; hand++) {
				const double sign = hand == 0 ? 1.0 : -1.0;
				double pave = r.pave;
				for (int end = 0; end < 2; end++) {
					if ((end == 0 ? d : r.length - d) < PARTING - 5.0) {
						pave = room_for(p + side * (edge * sign), side * sign, pave, beside[end], &r);
					}
				}
				(hand == 0 ? right : left).push_back({ p + side * (edge * sign), c.y + c.bank * edge * sign, side * sign, c.bank * sign, pave, d });
			}
			if (r.median > 1.0 && d > from + 5.0 && d < to - 5.0) {
				double m = r.median * 0.5 - 0.3;
				// Seen from the carriageway on each side, up to the middle.
				island_r.push_back({ p + side * m, c.y + c.bank * m, side * -1.0, -c.bank, m, d });
				island_l.push_back({ p - side * m, c.y - c.bank * m, side, c.bank, m, d });
			}
		}
		t.strip(left);
		t.strip(right);
		if (lod < 2) {
			for (const auto *line : { &island_l, &island_r }) {
				if (line->size() < 2) {
					continue;
				}
				t.strip(*line);
				// Noses.
				for (size_t end : { (size_t)0, line->size() - 1 }) {
					const Rim &a = (*line)[end];
					P2 mid = a.p + a.out * a.pave;
					P2 on = unit(right_of(a.out)) * (end == 0 ? -1.0 : 1.0);
					P2 along = (*line)[1].p - (*line)[0].p;
					if (dot(on, along) * (end == 0 ? 1.0 : -1.0) > 0.0) {
						on = on * -1.0;
					}
					Vector3 n3((float)on.x, 0.0f, (float)on.z);
					Color stone_col(0.25f, 0.0f, 0.0f, 1.0f);
					int q0 = t.stone.add(t.at(a.p, a.y - 0.03), n3, Vector2(), Vector2(), stone_col, BARE), q1 = t.stone.add(t.at(mid, a.y + a.tilt * a.pave - 0.03), n3, Vector2(), Vector2(), stone_col, BARE);
					int q2 = t.stone.add(t.at(mid, a.y + a.tilt * a.pave + KERB), n3, Vector2(), Vector2(), stone_col, BARE), q3 = t.stone.add(t.at(a.p, a.y + KERB), n3, Vector2(), Vector2(), stone_col, BARE);
					t.stone.quad(q0, q1, q2, q3);
				}
			}
		}
		// --- Paint at each end: where to stop, where to give way, where to walk across.
		if (lod > 1) {
			continue;
		}
		for (int end = 0; end < 2; end++) {
			const NodeInfo &n = end == 0 ? r.a : r.b;
			const NodeInfo *node = find_node(ci, cj, n.k);
			if (!node || node->arms.size() < 3 || to - from < 26.0) {
				continue;
			}
			auto frame = [&](double d, P2 &p, P2 &side, double &y, double &bank) {
				double q = end == 0 ? from + d : to - d;
				size_t k = 0;
				while (k + 2 < s.size() && s[k + 1] < q) {
					k++;
				}
				CurvePoint c = road_curve(r, (double)k + clamp01((q - s[k]) / std::max(s[k + 1] - s[k], 1e-6)));
				double sign = end == 0 ? -1.0 : 1.0; // to the right of a driver who comes up to the junction
				p = { c.x, c.z };
				side = P2{ -c.tz, c.tx } * sign;
				y = c.y;
				bank = c.bank * sign;
			};
			auto band = [&](double d0, double d1, double l0, double l1) {
				P2 p0, p1, s0, s1;
				double y0, y1, b0, b1;
				frame(d0, p0, s0, y0, b0);
				frame(d1, p1, s1, y1, b1);
				t.paint(p0 + s0 * l0, y0 + b0 * l0, p0 + s0 * l1, y0 + b0 * l1, p1 + s1 * l1, y1 + b1 * l1, p1 + s1 * l0, y1 + b1 * l0);
			};
			int least = 9;
			for (const NodeInfo::Arm &a : node->arms) {
				const Road *o = find_road(a.ci, a.cj, a.n);
				least = std::min(least, o ? (o->in_town ? o->rank : 0) : 0);
			}
			const bool centre = r.district >= town::TOWN_CENTRE && r.district <= town::FLATS;
			const bool walk = r.pave > 1.5 && (node->control == town::SIGNALS || (node->control == town::ROUNDABOUT && centre) || (centre && ((r.dir * 7 + end) % 5) < 2));
			const double stop = walk ? 5.0 : 0.6;
			if (walk) {
				for (double l = -edge + 0.45; l + 0.5 < edge; l += 1.0) {
					if (r.median > 1.0 && std::fabs(l + 0.25) < r.median * 0.5) {
						continue;
					}
					band(1.0, 4.0, l, l + 0.5);
				}
			}
			double l0 = r.median * 0.5 + 0.12, l1 = half - 0.1;
			if (drive_side < 0.0) {
				std::swap(l0, l1);
				l0 = -l0;
				l1 = -l1;
			}
			if (node->control == town::SIGNALS) {
				band(stop, stop + 0.35, l0, l1);
			} else if (node->control == town::ROUNDABOUT || r.rank > least) {
				for (double l = l0; l + 0.5 <= l1 + 0.01; l += 0.8) {
					band(stop, stop + 0.32, l, l + 0.5);
				}
			}
		}
	}

	// --- Junctions
	for (const auto &np : it->second.nodes) {
		const NodeInfo &n = *np;
		if (n.arms.empty() || (int64_t)std::floor(n.x / TILE) != tx || (int64_t)std::floor(n.z / TILE) != tz) {
			continue;
		}
		const P2 c{ n.x, n.z };
		std::vector<Mouth> arms;
		for (const NodeInfo::Arm &a : n.arms) {
			const Road *r = find_road(a.ci, a.cj, a.n);
			if (!r) {
				continue;
			}
			double m = mouth_at(*r, a.starts), d = a.starts ? m : r->length - m;
			const std::vector<double> s = lengths(*r);
			size_t k = 0;
			while (k + 2 < s.size() && s[k + 1] < d) {
				k++;
			}
			CurvePoint q = road_curve(*r, (double)k + clamp01((d - s[k]) / std::max(s[k + 1] - s[k], 1e-6)));
			Mouth e;
			double sign = a.starts ? 1.0 : -1.0;
			e.road = r;
			e.starts = a.starts;
			e.c = { q.x, q.z };
			e.away = { q.tx * sign, q.tz * sign };
			e.angle = std::atan2(q.z - n.z, q.x - n.x);
			e.half = r->half_width + (r->in_town ? r->park : 0.0);
			e.pave = r->in_town ? r->pave : 0.0;
			e.s = d;
			e.y = q.y;
			e.tilt = q.bank * sign;
			e.climb = q.grade * sign;
			arms.push_back(e);
		}
		if (lod == 0) {
			for (const Mouth &a : arms) {
				t.lap(a);
			}
		}
		std::sort(arms.begin(), arms.end(), [](const Mouth &a, const Mouth &b) { return a.angle < b.angle; });
		const bool round = n.control == town::ROUNDABOUT && n.ring > 0.0;
		const double outer = n.dead_end ? n.radius : n.ring + 3.8, inner = round ? n.ring - 3.6 : 0.0;
		const int bends = lod == 0 ? 8 : (lod == 1 ? 4 : 2);
		const std::vector<Reach> near = reaches(n);
		std::vector<P2> rim_all;
		std::vector<double> rim_y;
		auto level = [&](P2 p) { return n.level(p.x, p.z); };
		for (size_t i = 0; i < arms.size(); i++) {
			const Mouth &a = arms[i], &b = arms[(i + 1) % arms.size()];
			P2 ra = right_of(a.away), rb = right_of(b.away);
			P2 p0 = a.c + ra * a.half, p1 = b.c - rb * b.half;
			// Across the mouth, at the same points as the first row of its street.
			std::vector<double> lat;
			double half = a.road->half_width;
			if (a.road->in_town && a.road->park > 0.0 && lod < 2) {
				lat = { -a.half, -half, 0.0, half, a.half };
			} else {
				lat = { -a.half, 0.0, a.half };
			}
			for (double l : lat) {
				rim_all.push_back(a.c + ra * l);
				rim_y.push_back(a.y_at(l));
			}
			std::vector<P2> line;
			line.push_back(p0);
			double turn = b.angle - a.angle;
			while (turn <= 1e-6) {
				turn += 2.0 * PI;
			}
			if (round || (n.dead_end && arms.size() == 1)) {
				double t0 = a.angle + std::asin(std::min(0.95, (a.half + (round ? 3.0 : 0.0)) / outer)), t1 = a.angle + turn - std::asin(std::min(0.95, (b.half + (round ? 3.0 : 0.0)) / outer));
				if (t1 > t0 + 0.02) {
					P2 q0 = c + P2{ std::cos(t0), std::sin(t0) } * outer;
					if (round) {
						P2 h = (p0 + q0) * 0.5 + (c - (p0 + q0) * 0.5) * 0.06;
						line.push_back(h);
					}
					int parts = std::max(2, (int)std::ceil((t1 - t0) * outer / (lod == 0 ? 2.5 : (lod == 1 ? 6.0 : 14.0))));
					for (int k = 0; k <= parts; k++) {
						double g = lerp(t0, t1, (double)k / parts);
						line.push_back(c + P2{ std::cos(g), std::sin(g) } * outer);
					}
					if (round) {
						P2 q1 = c + P2{ std::cos(t1), std::sin(t1) } * outer;
						line.push_back((p1 + q1) * 0.5 + (c - (p1 + q1) * 0.5) * 0.06);
					}
				}
			} else {
				double k = cross(a.away, b.away);
				double u = 0.0, v = 0.0;
				bool meet = std::fabs(k) > 0.12 && turn < 2.9;
				if (meet) {
					// p0 - away_a * u == p1 - away_b * v
					P2 d = p0 - p1;
					u = cross(d, b.away) / k;
					v = cross(d, a.away) / k;
					meet = u > 0.05 && v > 0.05;
				}
				if (meet) {
					P2 x = p0 - a.away * u;
					double cut = std::min(std::min(u, v), 9.0 / std::max(std::tan(turn * 0.5), 0.3));
					P2 q0 = x + a.away * cut, q1 = x + b.away * cut;
					if (u - cut > 0.4) {
						line.push_back(q0);
					}
					for (int e = 1; e < bends; e++) {
						double f = (double)e / bends;
						line.push_back(q0 * ((1.0 - f) * (1.0 - f)) + x * (2.0 * f * (1.0 - f)) + q1 * (f * f));
					}
					if (v - cut > 0.4) {
						line.push_back(q1);
					}
				} else {
					double l = len(p1 - p0) * 0.4;
					for (int e = 1; e < bends; e++) {
						double f = (double)e / bends, f2 = f * f, f3 = f2 * f;
						line.push_back(p0 * (2 * f3 - 3 * f2 + 1) - a.away * (l * 2.0 * (f3 - 2 * f2 + f)) + p1 * (-2 * f3 + 3 * f2) + b.away * (l * 2.0 * (f3 - f2)));
					}
				}
			}
			line.push_back(p1);
			std::vector<Rim> rim;
			double gone = 0.0, total = 0.0;
			for (size_t q = 1; q < line.size(); q++) {
				total += len(line[q] - line[q - 1]);
			}
			for (size_t q = 0; q < line.size(); q++) {
				if (q > 0) {
					gone += len(line[q] - line[q - 1]);
				}
				P2 way = q == 0 ? a.away * -1.0 : (q + 1 == line.size() ? b.away : unit(unit(line[q] - line[q - 1]) + unit(line[q + 1] - line[q])));
				P2 off = right_of(way) * -1.0; // the junction lies to the right of the way round
				if (dot(off, q == 0 ? ra : (q + 1 == line.size() ? rb * -1.0 : off)) < 0.0) {
					off = off * -1.0;
				}
				double f = total > 0.0 ? gone / total : 0.0;
				double y = q == 0 ? a.y_at(a.half) : (q + 1 == line.size() ? b.y_at(-b.half) : level(line[q]));
				Rim e;
				e.p = line[q];
				e.y = y;
				e.out = off;
				e.tilt = q == 0 ? a.tilt : (q + 1 == line.size() ? -b.tilt : n.gx * off.x + n.gz * off.z);
				e.pave = lerp(a.pave, b.pave, smoothstep(0.0, 1.0, f));
				if (!n.dead_end) {
					e.pave = room_for(e.p, off, e.pave, near, q == 0 ? a.road : (q + 1 == line.size() ? b.road : nullptr));
				}
				e.s = gone;
				rim.push_back(e);
				if (q > 0 && q + 1 < line.size()) {
					rim_all.push_back(line[q]);
					rim_y.push_back(y);
				}
			}
			t.strip(rim);
		}
		// The asphalt between: a fan from the middle, or from the island.
		const Vector3 nrm = Vector3((float)-n.gx, 1.0f, (float)-n.gz).normalized();
		auto tar = [&](P2 p, double y) {
			return t.road.add(t.at(p, y), nrm, Vector2(0.0f, 0.0f), Vector2(100.0f, 1.0f), Color(0.0f, 0.0f, 1.0f, 1.0f), BARE);
		};
		// Round a roundabout the ring itself is one even plane; what is left of the way up or down to
		// each road is made between the ring and the road's mouth.
		std::vector<int> edge_i, mid_i, ring_i;
		int heart = round ? -1 : tar(c, n.y);
		for (size_t i = 0; i < rim_all.size(); i++) {
			edge_i.push_back(tar(rim_all[i], rim_y[i]));
			if (round) {
				P2 way = unit(rim_all[i] - c), p = c + way * (inner - 0.3), q = c + way * outer;
				mid_i.push_back(tar(p, level(p)));
				ring_i.push_back(len(rim_all[i] - c) < outer + 0.02 ? edge_i.back() : tar(q, level(q)));
			}
		}
		for (size_t i = 0; i < edge_i.size(); i++) {
			size_t j = (i + 1) % edge_i.size();
			if (round) {
				t.road.quad(mid_i[i], ring_i[i], ring_i[j], mid_i[j]);
				if (ring_i[i] != edge_i[i] || ring_i[j] != edge_i[j]) {
					t.road.quad(ring_i[i], edge_i[i], edge_i[j], ring_i[j]);
				}
			} else {
				t.road.tri(heart, edge_i[i], edge_i[j]);
			}
		}
		if (round) {
			// Kerb, an apron of setts, and a low mound of grass.
			const int parts = lod == 0 ? 28 : (lod == 1 ? 14 : 8);
			std::vector<Rim> rim;
			std::vector<int> foot, top;
			for (int k = 0; k <= parts; k++) {
				double g = 2.0 * PI * k / parts;
				P2 d{ std::cos(g), std::sin(g) }, p = c + d * inner;
				rim.push_back({ p, level(p), d * -1.0, -(n.gx * d.x + n.gz * d.z), 1.3, g * inner });
				Vector3 slope = Vector3((float)d.x * 0.12f, 1.0f, (float)d.z * 0.12f).normalized();
				Color turf(0.5f, 0.0f, 0.0f, 1.0f);
				P2 a = c + d * (inner - 1.3), b = c + d * ((inner - 1.3) * 0.5);
				foot.push_back(t.stone.add(t.at(a, level(a) + KERB), slope, Vector2(), Vector2(), turf, BARE));
				top.push_back(t.stone.add(t.at(b, level(b) + KERB + 0.55), slope, Vector2(), Vector2(), turf, BARE));
			}
			t.strip(rim);
			int peak = t.stone.add(t.at(c, n.y + KERB + 0.72), up, Vector2(), Vector2(), Color(0.5f, 0.0f, 0.0f, 1.0f), BARE);
			for (int k = 0; k < parts; k++) {
				t.stone.quad(foot[(size_t)k], foot[(size_t)k + 1], top[(size_t)k + 1], top[(size_t)k]);
				t.stone.tri(peak, top[(size_t)k], top[(size_t)k + 1]);
			}
			if (lod < 2) {
				// A broken line where each road gives way to those already going round.
				for (const Mouth &a : arms) {
					double g0 = std::asin(std::min(0.9, (a.road->median * 0.5 + 0.2) / outer)), g1 = std::asin(std::min(0.95, (a.half + 1.0) / outer));
					double sign = drive_side < 0.0 ? 1.0 : -1.0; // those coming in keep to this side of the arm, as seen going out
					for (double g = g0; g + 0.6 / outer < g1; g += 1.0 / outer) {
						P2 q[4];
						double w[4] = { g, g + 0.6 / outer, g + 0.6 / outer, g }, rr[4] = { outer - 0.1, outer - 0.1, outer + 0.25, outer + 0.25 };
						for (int e = 0; e < 4; e++) {
							double h = a.angle + sign * w[e];
							q[e] = c + P2{ std::cos(h), std::sin(h) } * rr[e];
						}
						t.paint(q[0], level(q[0]), q[1], level(q[1]), q[2], level(q[2]), q[3], level(q[3]));
					}
				}
			}
		}
	}
	if (t.road.ind.empty() && t.stone.ind.empty()) {
		return out;
	}
	out["road"] = arrays_of(t.road);
	if (!t.stone.ind.empty()) {
		out["stone"] = arrays_of(t.stone);
	}
	out["origin_x"] = t.ox;
	out["origin_z"] = t.oz;
	if (lod == 0) {
		PackedVector3Array faces;
		faces.resize((int64_t)(t.road.ind.size() + t.stone.ind.size() + t.laps.size()));
		Vector3 *w = faces.ptrw();
		int64_t count = 0;
		for (const Surf *s : { &t.road, &t.stone }) {
			for (size_t i = 0; i < s->ind.size(); i += 3) {
				if (s == &t.road && s->custom[(size_t)s->ind[i] * 4] < -1.5f) {
					continue; // paint has no thickness
				}
				for (size_t k = 0; k < 3; k++) {
					w[count++] = s->v[(size_t)s->ind[i + k]];
				}
			}
		}
		for (const Vector3 &v : t.laps) {
			w[count++] = v;
		}
		faces.resize(count);
		out["faces"] = faces;
	}
	return out;
}

} // namespace godot
