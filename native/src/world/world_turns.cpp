// The way a vehicle takes through a junction, from its lane on one road to its lane on the next.
//
// The path is that of the middle of the rear axle, because everything else follows from it: the body
// lies along it, and a trailer is pulled round behind it. It begins as the plain curve from lane to
// lane, or the lane round a roundabout, and is then relaxed like a springy strip while whatever part
// of the vehicle would touch a kerb or the island pushes it away. A car hardly moves off the plain
// curve; a bus or a lorry with its trailer swings out as far as it has to.

#include "world_gen.h"
#include "world_town.h"

#include <algorithm>
#include <cmath>
#include <list>
#include <mutex>
#include <queue>
#include <unordered_map>

namespace godot {

namespace {

const double PI = 3.14159265358979323846;

struct P2 {
	double x = 0.0, z = 0.0;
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

// How deep a place lies inside the tarmac of a junction and its roads, metres; negative off it.
struct Field {
	static constexpr double STEP = 0.5;
	double ox = 0.0, oz = 0.0;
	int n = 0;
	std::vector<float> d;

	double at(P2 p) const {
		double fx = std::clamp((p.x - ox) / STEP, 0.0, n - 1.001), fz = std::clamp((p.z - oz) / STEP, 0.0, n - 1.001);
		int i = (int)fx, j = (int)fz;
		double u = fx - i, v = fz - j;
		const float *q = &d[(size_t)(j * n + i)];
		return (q[0] * (1.0 - u) + q[1] * u) * (1.0 - v) + (q[n] * (1.0 - u) + q[n + 1] * u) * v;
	}
	P2 inwards(P2 p) const {
		return unit({ at({ p.x + 0.4, p.z }) - at({ p.x - 0.4, p.z }), at({ p.x, p.z + 0.4 }) - at({ p.x, p.z - 0.4 }) });
	}
};

double to_line(P2 p, const std::vector<P2> &line) {
	double best = 1e18;
	for (size_t i = 0; i + 1 < line.size(); i++) {
		const P2 a = line[i], ab = line[i + 1] - a;
		const double f = std::clamp(dot(p - a, ab) / std::max(dot(ab, ab), 1e-9), 0.0, 1.0);
		const P2 e = p - (a + ab * f);
		best = std::min(best, dot(e, e));
	}
	return std::sqrt(best);
}

// Squared distance to the nearest place that is not marked, along one row or column (Felzenszwalb and Huttenlocher).
void spread(std::vector<float> &g, int start, int stride, int n, std::vector<float> &f, std::vector<int> &v, std::vector<float> &z) {
	for (int i = 0; i < n; i++) {
		f[(size_t)i] = g[(size_t)(start + i * stride)];
	}
	int k = 0;
	v[0] = 0;
	z[0] = -1e20f;
	z[1] = 1e20f;
	for (int q = 1; q < n; q++) {
		float s;
		while (true) {
			const int o = v[(size_t)k];
			s = ((f[(size_t)q] + (float)q * q) - (f[(size_t)o] + (float)o * o)) / (2.0f * (q - o));
			if (s > z[(size_t)k] || k == 0) {
				break;
			}
			k--;
		}
		if (s <= z[(size_t)k]) {
			s = z[(size_t)k];
		}
		k++;
		v[(size_t)k] = q;
		z[(size_t)k] = s;
		z[(size_t)k + 1] = 1e20f;
	}
	k = 0;
	for (int q = 0; q < n; q++) {
		while (z[(size_t)k + 1] < q) {
			k++;
		}
		const int o = v[(size_t)k];
		g[(size_t)(start + q * stride)] = f[(size_t)o] + (float)(q - o) * (q - o);
	}
}

} // namespace

struct TurnFields {
	std::mutex mtx;
	std::list<std::pair<uint64_t, std::shared_ptr<const Field>>> kept;
};

static uint64_t turn_key(int64_t ci, int64_t cj, int k, uint64_t seed) {
	uint64_t h = seed * 0x9E3779B97F4A7C15ull;
	for (uint64_t v : { (uint64_t)ci, (uint64_t)cj, (uint64_t)k }) {
		h = (h ^ v) * 0xBF58476D1CE4E5B9ull;
		h ^= h >> 31;
	}
	return h;
}

// from, to: road keys, and which way along each it goes. lane_in, lane_out: metres to the right of the
// middle of each. body: "base" wheelbase, "front" and "back" from the rear axle to the ends of the body,
// "width", "bend" one over the least radius it can turn; with a trailer also "hitch" ahead of the rear axle, "reach" from there to the trailer's axles,
// "tail" behind those; "run" how much of each road it may use. drive_side: 1 to keep to the right.
// Gives "points" (x, z, of the middle of the rear axle), "lead" and "trail" (metres before the end of the
// first road and into the second where they begin and end) and "clear" (least room to a kerb, metres).
Dictionary WorldGen::plan_turn(Vector3i from, bool from_forward, Vector3i to, bool to_forward, double lane_in, double lane_out, const Dictionary &body, double drive_side) {
	Dictionary out;
	ensure_cell_locked_free(from.x, from.y);
	ensure_cell_locked_free(to.x, to.y);
	std::vector<std::pair<int64_t, int64_t>> around; // the cells of every road at the junction
	{
		std::shared_lock<std::shared_mutex> first(mtx);
		const Road *r = find_road(from.x, from.y, from.z);
		if (!r) {
			return out;
		}
		const NodeInfo &end = from_forward ? r->b : r->a;
		const NodeInfo *n = find_node(end.ci, end.cj, end.k);
		around.push_back({ end.ci, end.cj });
		for (const NodeInfo::Arm &a : (n ? n : &end)->arms) {
			around.push_back({ a.ci, a.cj });
		}
	}
	for (const auto &c : around) {
		ensure_cell_locked_free(c.first, c.second);
	}
	// The junction as it is drawn, if its kerbs are not known yet.
	Dictionary drawn;
	bool known = false;
	{
		int64_t ci = 0, cj = 0, tx = 0, tz = 0;
		{
			std::shared_lock<std::shared_mutex> first(mtx);
			const Road *r = find_road(from.x, from.y, from.z);
			if (!r) {
				return out;
			}
			const NodeInfo &end = from_forward ? r->b : r->a;
			ci = end.ci;
			cj = end.cj;
			tx = (int64_t)std::floor(end.x / TILE);
			tz = (int64_t)std::floor(end.z / TILE);
			const uint64_t id = turn_key(end.ci, end.cj, end.k, seed);
			std::lock_guard<std::mutex> hold(turn_fields->mtx);
			for (const auto &e : turn_fields->kept) {
				known = known || e.first == id;
			}
		}
		if (!known) {
			drawn = build_street_tile(ci, cj, tx, tz, 0, drive_side);
		}
	}
	std::shared_lock<std::shared_mutex> lock(mtx);
	const Road *ra = find_road(from.x, from.y, from.z), *rb = find_road(to.x, to.y, to.z);
	if (!ra || !rb) {
		return out;
	}
	const NodeInfo &short_node = from_forward ? ra->b : ra->a;
	const NodeInfo *np = find_node(short_node.ci, short_node.cj, short_node.k);
	const NodeInfo &node = np ? *np : short_node;
	const P2 c{ node.x, node.z };
	const bool round = node.control == town::ROUNDABOUT && node.ring > 0.0;
	const double outer = node.ring + 3.8, island = round ? node.ring - 3.6 : 0.0;

	const double base = body.get("base", 2.6), front = body.get("front", 3.5), back = body.get("back", 0.9), half_w = (double)body.get("width", 1.8) * 0.5;
	const double hitch = body.get("hitch", 0.0), reach = body.get("reach", 0.0), tail = body.get("tail", 0.0);
	const double run = body.get("run", 8.0);

	// A road from this junction outwards, sampled every half metre.
	struct Way {
		const Road *r;
		bool starts;
		double mouth = 0.0;
		std::vector<P2> mid, dir; // dir leads away
	};
	auto way_of = [&](const Road *r, bool starts, double most) {
		Way w;
		w.r = r;
		w.starts = starts;
		w.mouth = mouth_at(*r, starts);
		const size_t n = r->x.size();
		double s = 0.0, want = 0.0;
		for (size_t i = 0; i + 1 < n && want <= most; i++) {
			const size_t a = starts ? i : n - 1 - i, b = starts ? i + 1 : n - 2 - i;
			const double l = std::hypot(r->x[b] - r->x[a], r->z[b] - r->z[a]);
			while (want <= s + l && want <= most) {
				const double f = l > 1e-9 ? (want - s) / l : 0.0;
				CurvePoint q = road_curve(*r, starts ? (double)a + f : (double)a - f);
				const double sign = starts ? 1.0 : -1.0;
				w.mid.push_back({ q.x, q.z });
				w.dir.push_back(unit({ q.tx * sign, q.tz * sign }));
				want += 0.5;
			}
			s += l;
		}
		return w;
	};

	// --- Where the kerbs are
	std::shared_ptr<const Field> field;
	const uint64_t id = turn_key(node.ci, node.cj, node.k, seed);
	{
		std::lock_guard<std::mutex> hold(turn_fields->mtx);
		auto &kept = turn_fields->kept;
		for (auto it = kept.begin(); it != kept.end(); ++it) {
			if (it->first == id) {
				field = it->second;
				kept.splice(kept.begin(), kept, it);
				break;
			}
		}
	}
	if (!field && drawn.is_empty() && !known) {
		return out; // nothing is drawn there
	}
	if (!field && known) {
		lock.unlock();
		return plan_turn(from, from_forward, to, to_forward, lane_in, lane_out, body, drive_side); // forgotten just now
	}
	if (!field) {
		auto made = std::make_shared<Field>();
		const double size = std::max((double)node.radius, outer) + 42.0;
		made->ox = c.x - size;
		made->oz = c.z - size;
		made->n = (int)std::ceil(size * 2.0 / Field::STEP) + 1;
		std::vector<std::pair<std::vector<P2>, double>> strips;
		std::vector<Way> ways;
		double zone = std::max((double)node.radius, outer);
		for (const NodeInfo::Arm &a : node.arms) {
			const Road *r = find_road(a.ci, a.cj, a.n);
			if (!r) {
				continue;
			}
			Way w = way_of(r, a.starts, size * 1.5);
			std::vector<P2> thin;
			for (size_t i = 0; i < w.mid.size(); i += 6) {
				thin.push_back(w.mid[i]);
			}
			thin.push_back(w.mid.back());
			thin.push_back(w.mid.back() + w.dir.back() * 25.0); // it goes on from there, whatever is at its other end
			strips.push_back({ thin, r->half_width });
			const size_t m = std::min((size_t)std::lround(w.mouth * 2.0), w.mid.size() - 1);
			zone = std::max(zone, len(w.mid[m] - c) + r->half_width);
			ways.push_back(std::move(w));
		}
		// On the roads: how far inside the carriageway, without the strip for parking.
		const int n = made->n;
		made->d.resize((size_t)(n * n));
		for (int j = 0; j < n; j++) {
			for (int i = 0; i < n; i++) {
				const P2 p{ made->ox + i * Field::STEP, made->oz + j * Field::STEP };
				double deep = -30.0;
				for (const auto &s : strips) {
					deep = std::max(deep, s.second - to_line(p, s.first));
				}
				made->d[(size_t)(j * n + i)] = (float)deep;
			}
		}
		// The junction itself, from the triangles that are drawn there, on a grid twice as fine.
		const int fine = n * 2 - 1;
		const double small = Field::STEP * 0.5;
		std::vector<float> in((size_t)(fine * fine), 0.0f);
		if (drawn.has("road")) {
			const Dictionary mesh = drawn["road"];
			const PackedVector3Array vertices = mesh["vertices"];
			const PackedInt32Array indices = mesh["indices"];
			const Vector3 *v = vertices.ptr();
			const int32_t *at = indices.ptr();
			const double mx = (double)drawn["origin_x"] - made->ox, mz = (double)drawn["origin_z"] - made->oz;
			for (int64_t e = 0; e + 2 < indices.size(); e += 3) {
				P2 q[3];
				for (int k = 0; k < 3; k++) {
					q[k] = { (v[at[e + k]].x + mx) / small, (v[at[e + k]].z + mz) / small };
				}
				const double area = cross(q[1] - q[0], q[2] - q[0]);
				if (std::fabs(area) < 1e-6) {
					continue;
				}
				const int i0 = std::max(0, (int)std::ceil(std::min({ q[0].x, q[1].x, q[2].x }))), i1 = std::min(fine - 1, (int)std::floor(std::max({ q[0].x, q[1].x, q[2].x })));
				const int j0 = std::max(0, (int)std::ceil(std::min({ q[0].z, q[1].z, q[2].z }))), j1 = std::min(fine - 1, (int)std::floor(std::max({ q[0].z, q[1].z, q[2].z })));
				for (int j = j0; j <= j1; j++) {
					for (int i = i0; i <= i1; i++) {
						const P2 p{ (double)i, (double)j };
						const double a = cross(q[1] - q[0], p - q[0]) / area, b = cross(q[2] - q[1], p - q[1]) / area, d = cross(q[0] - q[2], p - q[2]) / area;
						if (a >= -1e-6 && b >= -1e-6 && d >= -1e-6) {
							in[(size_t)(j * fine + i)] = 1.0f;
						}
					}
				}
			}
		}
		for (int j = 0; j < fine; j++) {
			for (int i = 0; i < fine; i++) {
				float &m = in[(size_t)(j * fine + i)];
				const P2 p{ made->ox + i * small, made->oz + j * small };
				if (m > 0.0f && len(p - c) > zone) {
					m = 0.0f;
				}
				if (m > 0.0f) {
					// Beyond the mouth of its road that is a strip for parking, or another street altogether.
					double best = 1e18;
					bool beyond = false;
					for (const Way &w : ways) {
						const size_t k = std::min((size_t)std::lround(w.mouth * 2.0), w.mid.size() - 1);
						const P2 r = p - w.mid[k];
						const double off = std::fabs(cross(w.dir[k], r));
						if (dot(w.dir[k], r) > 0.0 && off < best) {
							best = off;
							beyond = off < w.r->half_width + w.r->park + 1.0;
						}
					}
					if (beyond) {
						m = 0.0f;
					}
				}
				if (m == 0.0f && made->at(p) >= 0.0) {
					m = 1.0f;
				}
			}
		}
		std::vector<float> out_of((size_t)(fine * fine)), f((size_t)fine), z((size_t)fine + 1);
		std::vector<int> v((size_t)fine + 1);
		std::vector<float> into((size_t)(fine * fine));
		for (size_t i = 0; i < in.size(); i++) {
			into[i] = in[i] > 0.0f ? 1e9f : 0.0f;
			out_of[i] = in[i] > 0.0f ? 0.0f : 1e9f;
		}
		for (std::vector<float> *g : { &into, &out_of }) {
			for (int i = 0; i < fine; i++) {
				spread(*g, i, fine, fine, f, v, z);
			}
			for (int j = 0; j < fine; j++) {
				spread(*g, j * fine, 1, fine, f, v, z);
			}
		}
		for (int j = 0; j < n; j++) {
			for (int i = 0; i < n; i++) {
				const size_t k = (size_t)(j * 2 * fine + i * 2);
				const double deep = in[k] > 0.0f ? (std::sqrt((double)into[k]) - 0.5) * small : -(std::sqrt((double)out_of[k]) - 0.5) * small;
				float &d = made->d[(size_t)(j * n + i)];
				d = (float)std::max((double)d, std::clamp(deep, -30.0, 30.0));
				if (round) {
					d = (float)std::min((double)d, len(P2{ made->ox + i * Field::STEP, made->oz + j * Field::STEP } - c) - island);
				}
			}
		}
		field = made;
		std::lock_guard<std::mutex> hold(turn_fields->mtx);
		turn_fields->kept.push_front({ id, field });
		while (turn_fields->kept.size() > 64) {
			turn_fields->kept.pop_back();
		}
	}

	// --- The plain way through
	const bool same = ra == rb && from_forward != to_forward;
	const double mouth_a = mouth_at(*ra, !from_forward), mouth_b = mouth_at(*rb, to_forward);
	const double lead = std::min(mouth_a + run, std::max(ra->length * 0.5, mouth_a + 0.5)), trail = std::min(mouth_b + run, std::max(rb->length * 0.5, mouth_b + 0.5));
	const Way wa = way_of(ra, !from_forward, lead + 0.5), wb = way_of(rb, to_forward, trail + 0.5);
	auto lane_at = [](const Way &w, double s, double right) { // right as seen going away
		const size_t i = std::min((size_t)std::max(s * 2.0, 0.0), w.mid.size() - 2);
		const double f = std::clamp(s * 2.0 - (double)i, 0.0, 1.0);
		const P2 t = unit(w.dir[i] * (1.0 - f) + w.dir[i + 1] * f);
		return w.mid[i] * (1.0 - f) + w.mid[i + 1] * f + right_of(t) * right;
	};
	auto dir_at = [](const Way &w, double s) { return w.dir[std::min((size_t)std::max(std::lround(s * 2.0), 0l), w.dir.size() - 1)]; };
	std::vector<P2> rough;
	for (double s = lead; s > mouth_a; s -= 0.5) {
		rough.push_back(lane_at(wa, s, -lane_in));
	}
	const P2 p0 = lane_at(wa, mouth_a, -lane_in), p2 = lane_at(wb, mouth_b, lane_out);
	const P2 t0 = dir_at(wa, mouth_a) * -1.0, t2 = dir_at(wb, mouth_b);
	if (round) {
		const double turn = drive_side < 0.0 ? 1.0 : -1.0;
		const double a0 = std::atan2(p0.z - c.z, p0.x - c.x), a1 = std::atan2(p2.z - c.z, p2.x - c.x);
		double sweep = (a1 - a0) * turn;
		while (sweep < (same ? PI : 0.05)) {
			sweep += 2.0 * PI;
		}
		while (sweep > 2.0 * PI + 0.05) {
			sweep -= 2.0 * PI;
		}
		if ((bool)body.get("around", false)) {
			sweep += 2.0 * PI;
		}
		const double r0 = len(p0 - c), r1 = len(p2 - c), whole = sweep * node.ring;
		const int parts = std::max(8, (int)(whole / 0.8));
		for (int k = 0; k <= parts; k++) {
			const double f = (double)k / parts, g = a0 + turn * sweep * f;
			// In from the mouth to the ring, and out again.
			const double in = std::clamp(f * whole / 9.0, 0.0, 1.0), off = std::clamp((1.0 - f) * whole / 9.0, 0.0, 1.0);
			const double r = node.ring + (r0 - node.ring) * (1.0 - in) * (1.0 - in) + (r1 - node.ring) * (1.0 - off) * (1.0 - off);
			rough.push_back(c + P2{ std::cos(g), std::sin(g) } * r);
		}
	} else if (same || dot(t0, t2) < -0.93) {
		// Turning back: round by the far side of whatever room there is.
		const double r = std::max(node.dead_end ? node.radius - half_w - 0.9 : std::fabs(lane_in) + 1.0, 3.0);
		const double turn = drive_side < 0.0 ? 1.0 : -1.0;
		const double a0 = std::atan2(p0.z - c.z, p0.x - c.x), a1 = std::atan2(p2.z - c.z, p2.x - c.x);
		double sweep = (a1 - a0) * turn;
		while (sweep < PI) {
			sweep += 2.0 * PI;
		}
		rough.push_back(p0);
		for (int k = 2; k <= 22; k++) {
			const double g = a0 + turn * sweep * k / 24.0;
			rough.push_back(c + P2{ std::cos(g), std::sin(g) } * r);
		}
		rough.push_back(p2);
	} else {
		P2 p1 = (p0 + p2) * 0.5;
		const double k = cross(t0, t2);
		bool bent = false;
		if (std::fabs(k) > 0.12) {
			const double a = cross(p2 - p0, t2) / k, b = cross(p2 - p0, t0) / k;
			if (a > 0.5 && b < -0.5 && a < 80.0) {
				p1 = p0 + t0 * a;
				bent = true;
			}
		}
		const double l = len(p2 - p0);
		for (int e = 0; e <= 20; e++) {
			const double f = e / 20.0, g = 1.0 - f;
			if (bent) {
				rough.push_back(p0 * (g * g) + p1 * (2.0 * g * f) + p2 * (f * f));
			} else {
				const double f2 = f * f, f3 = f2 * f;
				rough.push_back(p0 * (2 * f3 - 3 * f2 + 1) + t0 * (l * (f3 - 2 * f2 + f)) + p2 * (-2 * f3 + 3 * f2) + t2 * (l * (f3 - f2)));
			}
		}
	}
	for (double s = mouth_b + 0.5; s < trail; s += 0.5) {
		rough.push_back(lane_at(wb, s, lane_out));
	}
	rough.push_back(lane_at(wb, trail, lane_out));

	auto even = [](const std::vector<P2> &line, double gap, int count = 0) {
		double whole = 0.0;
		for (size_t i = 1; i < line.size(); i++) {
			whole += len(line[i] - line[i - 1]);
		}
		const int parts = count > 0 ? count - 1 : std::max(8, (int)std::lround(whole / gap));
		std::vector<P2> o;
		o.push_back(line.front());
		double s = 0.0;
		size_t i = 1;
		for (int k = 1; k < parts; k++) {
			const double want = whole * k / parts;
			while (i + 1 < line.size() && s + len(line[i] - line[i - 1]) < want) {
				s += len(line[i] - line[i - 1]);
				i++;
			}
			const double l = std::max(len(line[i] - line[i - 1]), 1e-9);
			o.push_back(line[i - 1] + (line[i] - line[i - 1]) * std::min((want - s) / l, 1.0));
		}
		o.push_back(line.back());
		return o;
	};
	const double GAP = 1.0;
	std::vector<P2> home = even(rough, GAP), p = home;
	const bool longer = base > 4.0 || reach > 0.0;

	// --- Relaxed until nothing touches
	// Every point may move sideways by u. Wanted, as least squares: little bending, near the plain way, no sharper
	// than the wheels turn, and every corner of the body and the trailer a hand's width inside the kerbs. Moving one
	// point also turns the body, and the trailer remembers the last few metres, so the system has a band as wide as that.
	struct Touch {
		double f, side; // ahead of the axle, to the right
	};
	const Touch spots[] = { { -back, -half_w }, { -back, half_w }, { 0.0, -half_w }, { 0.0, half_w }, { base * 0.5, -half_w }, { base * 0.5, half_w }, { base, -half_w }, { base, half_w }, { front, -half_w * 0.92 }, { front, half_w * 0.92 } };
	const Touch behind[] = { { -tail, -half_w }, { -tail, half_w }, { 0.0, -half_w }, { 0.0, half_w }, { reach * 0.5, -half_w }, { reach * 0.5, half_w } };
	const double want = 0.4, sharpest = body.get("bend", 0.2), press = 0.8;
	const double hold_road = longer ? 0.004 : 0.03, hold_in = round ? 0.004 : (longer ? 0.0002 : 0.003);
	double clear = 1e9;
	const P2 way_in = dir_at(wa, lead) * -1.0, way_out = dir_at(wb, trail);
	std::vector<P2> t, r, bogie, bt;
	auto look = [&]() {
		const size_t n = p.size();
		t.resize(n);
		r.resize(n);
		for (size_t i = 0; i < n; i++) {
			t[i] = i == 0 ? way_in : (i + 1 == n ? way_out : unit(p[i + 1] - p[i - 1]));
			r[i] = right_of(t[i]);
		}
		if (reach > 0.0) {
			bogie.resize(n);
			bt.resize(n);
			P2 b = p[0] + t[0] * (hitch - reach);
			for (size_t i = 0; i < n; i++) {
				const P2 h = p[i] + t[i] * hitch;
				bt[i] = unit(h - b);
				b = h - bt[i] * reach;
				bogie[i] = b;
			}
		}
	};
	const int band = reach > 0.0 ? (int)std::ceil(reach * 2.0 / GAP) + 2 : 2;
	const int rounds = reach > 0.0 ? 70 : (longer ? 50 : 30);
	std::vector<double> m, v, row;
	for (int it = 0; it < rounds; it++) {
		if (it % 8 == 7) {
			p = even(p, GAP);
			home = even(rough, GAP, (int)p.size());
		}
		look();
		const int n = (int)p.size();
		m.assign((size_t)(n * (band + 1)), 0.0); // m[i * (band + 1) + k] is the entry (i, i + k)
		v.assign((size_t)n, 0.0);
		row.assign((size_t)n, 0.0);
		// One wish: sum of row[j] u[j] = target, over j from lo to hi.
		auto wish = [&](int lo, int hi, double target, double weight) {
			lo = std::max(lo, 0);
			hi = std::min(hi, n - 1);
			for (int i = lo; i <= hi; i++) {
				if (row[(size_t)i] != 0.0) {
					v[(size_t)i] += weight * row[(size_t)i] * target;
					for (int k = i; k <= std::min(hi, i + band); k++) {
						m[(size_t)(i * (band + 1) + k - i)] += weight * row[(size_t)i] * row[(size_t)k];
					}
				}
			}
			for (int i = lo; i <= hi; i++) {
				row[(size_t)i] = 0.0;
			}
		};
		auto put = [&](int i, double x) {
			if (i >= 0 && i < n) {
				row[(size_t)i] += x;
			}
		};
		for (int i = 1; i + 1 < n; i++) {
			const P2 e = p[(size_t)i - 1] - p[(size_t)i] * 2.0 + p[(size_t)i + 1];
			for (const P2 ax : { r[(size_t)i], t[(size_t)i] }) {
				put(i - 1, dot(r[(size_t)i - 1], ax));
				put(i, -2.0 * dot(r[(size_t)i], ax));
				put(i + 1, dot(r[(size_t)i + 1], ax));
				wish(i - 1, i + 1, -dot(e, ax), 1.0);
			}
			const double bends = dot(e, r[(size_t)i]) / (GAP * GAP);
			if (std::fabs(bends) > sharpest) {
				put(i - 1, dot(r[(size_t)i - 1], r[(size_t)i]));
				put(i, -2.0);
				put(i + 1, dot(r[(size_t)i + 1], r[(size_t)i]));
				wish(i - 1, i + 1, (bends > 0.0 ? sharpest : -sharpest) - bends, 4.0);
			}
		}
		for (int i = 0; i < n; i++) {
			const bool on_road = i * GAP < lead - mouth_a || (n - 1 - i) * GAP < trail - mouth_b;
			put(i, 1.0);
			wish(i, i, std::clamp(dot(home[(size_t)i] - p[(size_t)i], r[(size_t)i]), -3.0, 3.0), on_road ? hold_road : hold_in);
			put(i, 1.0);
			wish(i, i, 0.0, 0.02);
			for (const Touch &s : spots) {
				const P2 q = p[(size_t)i] + t[(size_t)i] * s.f + r[(size_t)i] * s.side;
				const double d = field->at(q);
				if (d < want) {
					const P2 in = field->inwards(q);
					const double side = dot(r[(size_t)i], in), turn = (dot(r[(size_t)i], in) * s.f - dot(t[(size_t)i], in) * s.side) / (2.0 * GAP);
					put(i, side);
					put(i + 1, turn);
					put(i - 1, -turn);
					wish(i - 1, i + 1, std::min(want - d, 1.0), press);
				}
			}
		}
		if (reach > 0.0) {
			const int over = band - 2;
			for (int i = 0; i < n; i++) {
				for (const Touch &s : behind) {
					const P2 q = bogie[(size_t)i] + bt[(size_t)i] * s.f + right_of(bt[(size_t)i]) * s.side;
					const double d = field->at(q);
					if (d >= want) {
						continue;
					}
					const double side = dot(right_of(bt[(size_t)i]), field->inwards(q));
					for (int k = std::max(0, i - over); k <= i; k++) {
						const double w = GAP / reach * std::exp(-(i - k) * GAP / reach) * (1.0 - s.f / reach) + (k == i ? s.f / reach : 0.0);
						put(k, side * w * dot(r[(size_t)k], right_of(bt[(size_t)k])));
					}
					wish(i - over, i, std::min(want - d, 1.0), press);
				}
			}
		}
		// Both ends stay in their lanes, pointing along them.
		for (const int i : { 0, 1, n - 2, n - 1 }) {
			const P2 at = i == 0 ? home[0] : (i == 1 ? home[0] + way_in * GAP : (i == n - 1 ? rough.back() : rough.back() - way_out * GAP));
			put(i, 1.0);
			wish(i, i, dot(at - p[(size_t)i], r[(size_t)i]), 1e4);
		}
		// Solved in place, L D Lt within the band.
		const int w = band + 1;
		for (int i = 0; i < n; i++) {
			const double d = m[(size_t)(i * w)];
			for (int k = 1; k <= band && i + k < n; k++) {
				const double a = m[(size_t)(i * w + k)];
				if (a == 0.0) {
					continue;
				}
				const double e = a / d;
				for (int j = k; j <= band && i + j < n; j++) {
					m[(size_t)((i + k) * w + j - k)] -= e * m[(size_t)(i * w + j)];
				}
				v[(size_t)(i + k)] -= e * v[(size_t)i];
			}
		}
		double most = 0.0;
		for (int i = n - 1; i >= 0; i--) {
			double x = v[(size_t)i];
			for (int k = 1; k <= band && i + k < n; k++) {
				x -= m[(size_t)(i * w + k)] * v[(size_t)(i + k)];
			}
			v[(size_t)i] = x / m[(size_t)(i * w)];
			most = std::max(most, std::fabs(v[(size_t)i]));
		}
		const double part = std::min(1.0, 0.7 / std::max(most, 1e-9));
		for (int i = 0; i < n; i++) {
			p[(size_t)i] = p[(size_t)i] + r[(size_t)i] * (v[(size_t)i] * part);
		}
		if (most < 0.004) {
			break;
		}
	}
	look();
	// The room there is, but not where either end is held to its lane and the rest sticks out into a bend of the road.
	for (size_t i = 0; i < p.size(); i++) {
		const double on = i * GAP, left = (p.size() - 1 - i) * GAP;
		for (const Touch &s : spots) {
			if (on + s.f > 0.0 && left > s.f) {
				clear = std::min(clear, field->at(p[i] + t[i] * s.f + r[i] * s.side));
			}
		}
		for (const Touch &s : behind) {
			if (reach > 0.0 && on > reach + tail) {
				clear = std::min(clear, field->at(bogie[i] + bt[i] * s.f + right_of(bt[i]) * s.side));
			}
		}
	}
	if (round && longer && clear < 0.1 && !(bool)body.get("around", false)) {
		// The exit is too sharp for it: once round the island, and then it is not.
		Dictionary again = body.duplicate();
		again["around"] = true;
		lock.unlock();
		const Dictionary other = plan_turn(from, from_forward, to, to_forward, lane_in, lane_out, again, drive_side);
		if ((double)other.get("clear", -99.0) > clear + 0.2) {
			return other;
		}
	}
	PackedFloat64Array points;
	points.resize((int64_t)p.size() * 2);
	double *w = points.ptrw();
	double tight = 0.0;
	for (size_t i = 0; i < p.size(); i++) {
		w[i * 2] = p[i].x;
		w[i * 2 + 1] = p[i].z;
		if (i > 0 && i + 1 < p.size()) {
			const P2 a = p[i] - p[i - 1], b = p[i + 1] - p[i];
			tight = std::max(tight, std::fabs(std::atan2(cross(a, b), dot(a, b))) / std::max((len(a) + len(b)) * 0.5, 0.05));
		}
	}
	out["points"] = points;
	out["lead"] = lead;
	out["trail"] = trail;
	out["mouth_in"] = mouth_a; // where the junction itself begins, metres before the end of the first road
	out["mouth_out"] = mouth_b;
	out["clear"] = clear;
	out["tight"] = tight; // one over the least radius
	out["round"] = round;
	out["back"] = same;
	return out;
}

// How far inside the tarmac of a junction a place lies, metres, negative off it. Only for a junction that plan_turn
// has just been asked about; -99 for any other.
double WorldGen::turn_room(Vector3i node, double x, double z) const {
	const uint64_t id = turn_key(node.x, node.y, node.z, seed);
	std::lock_guard<std::mutex> hold(turn_fields->mtx);
	auto &kept = turn_fields->kept;
	for (auto it = kept.begin(); it != kept.end(); ++it) {
		if (it->first == id) {
			kept.splice(kept.begin(), kept, it);
			return kept.front().second->at({ x, z });
		}
	}
	return -99.0;
}

// Turning round where there is no room for a circle: forward and back on arcs, found by trying them out from where
// the vehicle stands (a search over place, heading and gear) until it is in line with the lane out. `gate` is a
// place on that line at the end of the road, `out` the way the line leads; `room` is what every part of the body
// must keep from the kerb. The kerbs are those of the last plan_turn through this node. Each step of the way is
// x, z of the middle of the rear axle, the way it faces x, z, the gear (1 or -1) and one over the radius with which it
// came there, to the right positive. Empty if there is no such way.
PackedFloat64Array WorldGen::plan_shunt(Vector3i node, Vector2 start, Vector2 facing, Vector2 gate, Vector2 out, const Dictionary &body, double room) const {
	PackedFloat64Array answer;
	std::shared_ptr<const Field> field;
	{
		const uint64_t id = turn_key(node.x, node.y, node.z, seed);
		std::lock_guard<std::mutex> hold(turn_fields->mtx);
		for (auto &one : turn_fields->kept) {
			if (one.first == id) {
				field = one.second;
			}
		}
	}
	if (!field) {
		return answer;
	}
	const double front = body.get("front", 3.4), back = body.get("back", 0.9), half = (double)body.get("width", 1.8) * 0.5;
	const double lock = body.get("bend", 0.2);
	// Everything from here on is measured from the gate, with x along the way out and z to the right of it.
	const P2 g{ gate.x, gate.y }, ahead = unit({ out.x, out.y }), side = right_of(ahead);
	struct Pose {
		double x, z, h; // h: how far it faces to the right of the way out
	};
	struct Step {
		Pose p;
		double cost;
		int from, gear, bend;
	};
	auto fits = [&](const Pose &p, double keep) {
		const double c = std::cos(p.h), s = std::sin(p.h);
		for (double f : { front, (front - back) * 0.5, -back }) {
			for (double r : { -half, half }) {
				const double x = p.x + c * f - s * r, z = p.z + s * f + c * r;
				if (field->at(g + ahead * x + side * z) < keep) {
					return false;
				}
			}
		}
		return true;
	};
	auto wrap = [](double a) { return a - 2.0 * PI * std::floor((a + PI) / (2.0 * PI)); };
	auto left = [&](const Pose &p) {
		return std::max(std::hypot(std::min(p.x, 0.0), p.z), std::abs(p.h) / lock) + 0.3 * std::abs(p.z);
	};
	auto key = [&](const Pose &p, int gear) {
		const int64_t i = (int64_t)std::floor(p.x / 0.5) + 128, j = (int64_t)std::floor(p.z / 0.5) + 128, k = (int64_t)std::floor((p.h + PI) / (PI / 24.0));
		return (((i * 256 + j) * 64 + k) << 1) | (gear > 0 ? 1 : 0);
	};
	const P2 from = P2{ start.x, start.y } - g, face = unit({ facing.x, facing.y });
	const Pose first{ dot(from, ahead), dot(from, side), std::atan2(dot(face, side), dot(face, ahead)) };
	// It may stand nearer to the kerb already than it is meant to come; then no nearer than that, and only where it stands.
	double keep = room;
	while (keep > -1.0 && !fits(first, keep)) {
		keep -= 0.1;
	}
	const double GO = 0.7;
	std::vector<Step> steps;
	std::unordered_map<int64_t, double> done;
	using Entry = std::pair<double, int>;
	std::priority_queue<Entry, std::vector<Entry>, std::greater<Entry>> open;
	steps.push_back({ first, 0.0, -1, 0, 0 });
	open.push({ left(first), 0 });
	int found = -1;
	while (!open.empty() && steps.size() < 400000) {
		const int at = open.top().second;
		open.pop();
		const Step now = steps[(size_t)at];
		if (at > 0) {
			auto have = done.find(key(now.p, now.gear));
			if (have != done.end() && have->second <= now.cost) {
				continue;
			}
			done[key(now.p, now.gear)] = now.cost;
		}
		if (now.gear > 0 && std::abs(now.p.z) < 0.35 && std::abs(now.p.h) < 0.14 && now.p.x > -front) {
			found = at;
			break;
		}
		for (int gear : { 1, -1 }) {
			for (int b : { -2, -1, 0, 1, 2 }) {
				const double k = lock * b * 0.5, go = GO * gear, turn = k * go;
				const double mid = now.p.h + turn * 0.5;
				const Pose p{ now.p.x + std::cos(mid) * go, now.p.z + std::sin(mid) * go, wrap(now.p.h + turn) };
				if (std::abs(p.x) > 60.0 || std::abs(p.z) > 60.0 || !fits(p, std::hypot(p.x - first.x, p.z - first.z) < 3.0 ? keep : room)) {
					continue;
				}
				double cost = now.cost + GO * (gear > 0 ? 1.0 : 1.2) + 0.15 * std::abs(b - now.bend);
				if (gear != now.gear && now.gear != 0) {
					cost += 4.0;
				}
				auto have = done.find(key(p, gear));
				if (have != done.end() && have->second <= cost) {
					continue;
				}
				steps.push_back({ p, cost, at, gear, b });
				open.push({ cost + left(p), (int)steps.size() - 1 });
			}
		}
	}
	std::vector<int> way;
	for (int i = found; i > 0; i = steps[(size_t)i].from) {
		way.push_back(i);
	}
	std::reverse(way.begin(), way.end());
	for (int i : way) {
		const Step &q = steps[(size_t)i];
		const P2 p = g + ahead * q.p.x + side * q.p.z, t = ahead * std::cos(q.p.h) + side * std::sin(q.p.h);
		for (double v : { p.x, p.z, t.x, t.z, (double)q.gear, lock * q.bend * 0.5 }) {
			answer.push_back(v);
		}
	}
	return answer;
}

std::shared_ptr<TurnFields> WorldGen::new_turn_fields() {
	return std::make_shared<TurnFields>();
}

} // namespace godot
