// Railways: where the lines run through the endless land, how high they lie, and how
// roads get across them.
//
// The country is laid out in squares of RAIL_TILE. Two lengths of line cross each square,
// each from the middle of one side to the middle of the side next to it, so that at every
// side exactly one line goes on into the next square, and no two lines ever cross. Which
// two sides belong together changes only slowly over the land, which makes lines hold
// their course for tens of kilometres. The middles of the sides are where trains meet
// (see rail_times.gd), and they move to the town that lies nearest.
//
// Lines come after the land and the choice of settlements, and before all roads:
//   land -> nodes -> lines -> raw roads -> settlements -> cells.
// So nothing in here may ask for a road.

#include "world_gen.h"
#include <chrono> // TEMPORARY
#include "world_rivers.h"

#include "../util/noise.h"

#include <algorithm>
#include <cmath>
#include <mutex>
#include <queue>

namespace godot {

using namespace fnoise;

namespace {

const double TILE_R = WorldGen::RAIL_TILE;
const double RUN = 900.0; // a line is straight this far on both sides of a station
const double STEEP = 0.018; // metres climbed per metre, at most, unless two stops lie too far apart in height
const double GATE = 130.0; // from the middle of the platforms to the road beside them
const double DEEP = 14.0, TALL = 9.5; // cuttings deeper than this become tunnels, banks higher than this bridges

inline int64_t ifloor(double v) { return (int64_t)std::floor(v); }
inline int64_t half_down(int64_t v) { return (v - (v & 1)) / 2; }

} // namespace

// ---------------------------------------------------------------------------
// Which lines there are
// ---------------------------------------------------------------------------

// Whether the lines of a square join its west side with the north one (or the south one instead).
static bool leans(uint64_t seed, int64_t ti, int64_t tj) {
	return perlin(seed + 61, (ti + 0.5) / 5.3, (tj + 0.5) / 5.3) + 0.22 * (hash01(seed, ti, tj, 1500) - 0.5) > 0.0;
}

// The two ends of a length of line, as numbers u and v: half squares from the origin.
void WorldGen::rail_ends(int64_t ti, int64_t tj, int n, int64_t &au, int64_t &av, int64_t &bu, int64_t &bv) const {
	au = 2 * ti + (n == 0 ? 0 : 2);
	av = 2 * tj + 1;
	bu = 2 * ti + 1;
	bv = 2 * tj + (leans(seed, ti, tj) == (n == 0) ? 0 : 2);
}

static void rail_point(uint64_t seed, int64_t u, int64_t v, double &x, double &z) {
	x = (u * 0.5 + 0.17 * (hash01(seed, u, v, 1501) - 0.5)) * TILE_R;
	z = (v * 0.5 + 0.17 * (hash01(seed, u, v, 1502) - 0.5)) * TILE_R;
}

// How high the country lies round a place, without its hills and valleys.
static double lie_of(const Land &land, double x, double z) {
	double sum = 0.0;
	for (int i = 0; i < 13; i++) {
		const double far = i == 0 ? 0.0 : (i < 7 ? 700.0 : 1500.0), a = i * 1.0471976 + (i < 7 ? 0.0 : 0.5236);
		Land::Fields f;
		sum += std::max(land.outlook(x + std::cos(a) * far, z + std::sin(a) * far, f), 2.0);
	}
	return sum / 13.0;
}

// Whether the land allows a line here at all: not across the sea, lakes or high mountains.
bool WorldGen::rail_exists(int64_t ti, int64_t tj, int n) const {
	static const bool off = getenv("RAIL_OFF") != nullptr; // TEMPORARY
	if (off) { return false; } // TEMPORARY
	const uint64_t k = key(ti * 2 + n, tj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = rail_known.find(k);
		if (it != rail_known.end()) {
			return it->second;
		}
	}
	int64_t au, av, bu, bv;
	rail_ends(ti, tj, n, au, av, bu, bv);
	double ax, az, bx, bz;
	rail_point(seed, au, av, ax, az);
	rail_point(seed, bu, bv, bx, bz);
	const double len = std::hypot(bx - ax, bz - az), px = -(bz - az) / len, pz = (bx - ax) / len;
	int bad = 0, run = 0, longest = 0;
	const int PARTS = 16;
	for (int i = 0; i <= PARTS; i++) {
		const double t = (double)i / PARTS;
		bool open = false;
		for (double off : { 0.0, 1100.0, -1100.0 }) {
			Fields f;
			const double h = land->outlook(lerp(ax, bx, t) + px * off, lerp(az, bz, t) + pz * off, f);
			open = h > 2.5 && h < 900.0 && f.mount < 0.62;
			if (open) {
				break;
			}
		}
		run = open ? 0 : run + 1;
		bad += !open;
		longest = std::max(longest, run);
	}
	const bool good = bad <= 3 && longest <= 2 && std::fabs(lie_of(*land, ax, az) - lie_of(*land, bx, bz)) < 0.036 * len && hash01(seed, ti * 2 + n, tj, 1503) > 0.04;
	std::unique_lock<QuickLock> lock(steps_mtx);
	return rail_known.emplace(k, good).first->second;
}

// The two lengths of line that meet at an end, as square and number each.
void WorldGen::rail_sides(int64_t u, int64_t v, int64_t (&t)[2][3]) const {
	const bool upright = (u & 1) == 0; // on the side between two squares lying beside each other
	const int64_t ti = half_down(u), tj = half_down(v);
	t[0][0] = upright ? ti - 1 : ti;
	t[0][1] = upright ? tj : tj - 1;
	t[1][0] = ti;
	t[1][1] = tj;
	for (int k = 0; k < 2; k++) {
		t[k][2] = 0;
		for (int n = 0; n < 2; n++) {
			int64_t au, av, bu, bv;
			rail_ends(t[k][0], t[k][1], n, au, av, bu, bv);
			if ((au == u && av == v) || (bu == u && bv == v)) {
				t[k][2] = n;
			}
		}
	}
}

// ---------------------------------------------------------------------------
// Stations
// ---------------------------------------------------------------------------

static double rail_reach(int type) {
	return type == 3 ? 5300.0 : (type == 2 ? 4000.0 : 2300.0);
}

// A settlement belongs to the nearest point of a line: an end, or the middle of a length. Points
// are told apart by number: ends by u, v and 0, middles by the square and 1 or 2.
bool WorldGen::rail_claim(const NodeInfo &p, int64_t &ku, int64_t &kv, int &kn) const {
	const int64_t ti = ifloor(p.x / TILE_R), tj = ifloor(p.z / TILE_R);
	double best = rail_reach(p.type);
	bool found = false;
	auto look = [&](double x, double z, int64_t u, int64_t v, int n) {
		const double d = std::hypot(x - p.x, z - p.z);
		if (d < best) {
			best = d;
			ku = u;
			kv = v;
			kn = n;
			found = true;
		}
	};
	for (int64_t j = tj - 1; j <= tj + 1; j++) {
		for (int64_t i = ti - 1; i <= ti + 1; i++) {
			for (int n = 0; n < 2; n++) {
				int64_t au, av, bu, bv;
				rail_ends(i, j, n, au, av, bu, bv);
				double ax, az, bx, bz;
				rail_point(seed, au, av, ax, az);
				rail_point(seed, bu, bv, bx, bz);
				const double mx = (ax + bx) * 0.5, mz = (az + bz) * 0.5;
				if (std::min({ std::hypot(ax - p.x, az - p.z), std::hypot(bx - p.x, bz - p.z), std::hypot(mx - p.x, mz - p.z) }) >= best || !rail_exists(i, j, n)) {
					continue;
				}
				look(ax, az, au, av, 0);
				look(bx, bz, bu, bv, 0);
				look(mx, mz, i, j, n + 1);
			}
		}
	}
	return found;
}

// Looks for the settlement that a point of a line serves, and lays the line past it: at right
// angles to one of the roads that come out of it, outside its last houses. want is the way
// the line would like to run.
bool WorldGen::rail_serve(double x, double z, int64_t u, int64_t v, int n, double want_x, double want_z, double keep_from, const RailStop *others, int count, RailStop &out) const {
	NodeInfo best;
	double score = -1e9;
	const double R = 5300.0;
	for (int64_t cj = ifloor((z - R) / CELL); cj <= ifloor((z + R) / CELL); cj++) {
		for (int64_t ci = ifloor((x - R) / CELL); ci <= ifloor((x + R) / CELL); ci++) {
			NodeInfo p = place_at(ci, cj);
			if (!p.exists || p.type < 1 || p.type > 3) {
				continue;
			}
			const double d = std::hypot(p.x - x, p.z - z), worth = p.type * 3000.0 - d;
			int64_t ku = 0, kv = 0;
			int kn = 0;
			if (d >= rail_reach(p.type) || worth <= score || !rail_claim(p, ku, kv, kn) || ku != u || kv != v || kn != n) {
				continue;
			}
			bool clear = true;
			for (int k = 0; k < count; k++) {
				clear = clear && std::hypot(others[k].x - p.x, others[k].z - p.z) > keep_from;
			}
			if (clear) {
				best = p;
				score = worth;
			}
		}
	}
	if (score < -1e8) {
		return false;
	}
	static const double EX[4] = { 1.0, 0.0, 0.70710678, 0.70710678 }, EZ[4] = { 0.0, 1.0, 0.70710678, -0.70710678 };
	static const int DI[4] = { 1, 0, 1, 1 }, DJ[4] = { 0, 1, 1, -1 };
	const double far = place_radius(best.ci, best.cj, best) * 1.22 + 190.0;
	const double lie = lie_of(*land, x, z);
	std::vector<std::pair<double, RailStop>> found;
	for (int dir = 0; dir < 4; dir++) {
		for (int in = 0; in < 2; in++) {
			const int64_t ri = in ? best.ci - DI[dir] : best.ci, rj = in ? best.cj - DJ[dir] : best.cj;
			NodeInfo a, b;
			if (!edge_wanted(ri, rj, dir, a, b)) {
				continue;
			}
			const double sg = in ? -1.0 : 1.0;
			const double dx = sg * (EX[dir] * std::cos(best.turn) - EZ[dir] * std::sin(best.turn)), dz = sg * (EX[dir] * std::sin(best.turn) + EZ[dir] * std::cos(best.turn));
			double tx = -dz, tz = dx;
			if (tx * want_x + tz * want_z < 0.0) {
				tx = -tx;
				tz = -tz;
			}
			const double off = std::acos(std::clamp(tx * want_x + tz * want_z, -1.0, 1.0));
			if (off > 1.15) {
				continue;
			}
			const double cx = best.x + dx * far, cz = best.z + dz * far;
			double lo = 1e9, hi = -1e9, wet = 0.0, rough[2] = { 0.0, 0.0 }, mid = 0.0;
			for (int q = -6; q <= 6; q++) {
				Fields f;
				double gap, lake;
				const double h = land->survey(cx + tx * q * 100.0, cz + tz * q * 100.0, f, gap, lake);
				lo = std::min(lo, h);
				hi = std::max(hi, h);
				wet += h < 3.0 || lake > h - 1.0 ? 1.0 : (gap < 60.0 ? 0.4 : 0.0);
				if (q == 0) {
					mid = h;
				}
			}
			for (int q = -6; q <= 6; q++) {
				Fields f;
				double gap, lake;
				const double h = land->survey(cx + tx * q * 50.0, cz + tz * q * 50.0, f, gap, lake);
				if (q != 0) {
					rough[q > 0] += std::fabs(h - mid) + (gap < 50.0 ? 6.0 : 0.0);
				}
			}
			const double cost = off * 1.3 + std::max(std::fabs(mid - lie) - 25.0, 0.0) / 9.0 + (hi - lo) / 9.0 + wet * 1.5 + (road_class(ri, rj, dir, a, b) == 0 ? 0.7 : 0.0) + ((cx - x) * want_z - (cz - z) * want_x) * ((cx - x) * want_z - (cz - z) * want_x) / 1.2e7;
			if (cost < 7.0) {
				const double way = rough[1] < rough[0] ? 1.0 : -1.0;
				RailStop out;
				out.station = true;
				out.x = cx + tx * GATE * way;
				out.z = cz + tz * GATE * way;
				out.tx = tx;
				out.tz = tz;
				out.gate = -GATE * way;
				out.side = (-dx) * -tz + (-dz) * tx > 0.0 ? 1.0 : -1.0;
				out.ci = best.ci;
				out.cj = best.cj;
				out.type = best.type;
				out.ri = ri;
				out.rj = rj;
				out.dir = dir;
				found.push_back({ cost, out });
			}
		}
	}
	// The best of them beside a road that is there. Whether it is takes long to find out, so the worse ones are not asked.
	std::stable_sort(found.begin(), found.end(), [](const auto &p, const auto &q) { return p.first < q.first; });
	for (const auto &one : found) {
		NodeInfo a, b;
		if (!edge_exists(one.second.ri, one.second.rj, one.second.dir, a, b)) {
			continue;
		}
		out = one.second;
		// Just where the road really runs, and square to it.
		const std::shared_ptr<const Road> road = plain_road(out.ri, out.rj, out.dir);
		const size_t n = road->x.size();
		const bool starts = out.ri == best.ci && out.rj == best.cj;
		size_t i = 0;
		while (i + 1 < n && std::hypot(road->x[starts ? i : n - 1 - i] - best.x, road->z[starts ? i : n - 1 - i] - best.z) < far) {
			i++;
		}
		if (i < 12 || i + 12 >= n) {
			continue;
		}
		const size_t at = starts ? i : n - 1 - i, on = starts ? i + 10 : n - 11 - i, back = starts ? i - 10 : n + 9 - i;
		double dx = road->x[on] - road->x[back], dz = road->z[on] - road->z[back];
		const double l = std::hypot(dx, dz) + 1e-9;
		dx /= l;
		dz /= l;
		const double sg = -dz * out.tx + dx * out.tz < 0.0 ? -1.0 : 1.0;
		const double tx = -dz * sg, tz = dx * sg;
		if (road->tunnel[at] || road->bridge[at] || tx * want_x + tz * want_z < std::cos(1.25)) {
			continue;
		}
		out.x = road->x[at] - tx * out.gate;
		out.z = road->z[at] - tz * out.gate;
		out.tx = tx;
		out.tz = tz;
		out.side = (-dx) * -tz + (-dz) * tx > 0.0 ? 1.0 : -1.0;
		return true;
	}
	return false;
}

// The height of the rails at a stop, the same for the lines on both sides.
void WorldGen::rail_seat(RailStop &s) const {
	double sum = 0.0;
	for (int q = -2; q <= 2; q++) {
		sum += std::max(base_height(s.x + s.tx * q * 60.0, s.z + s.tz * q * 60.0), 2.0);
	}
	s.y = sum / 5.0 + 0.55;
}

// The end of a line with number u, v. It runs from the first square to the second (see rail_sides).
RailStop WorldGen::rail_stop(int64_t u, int64_t v) const {
	const uint64_t k = key(u, v);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = stop_cache.find(k);
		if (it != stop_cache.end()) {
			return it->second;
		}
	}
	RailStop s;
	double x, z, ends[2][2];
	rail_point(seed, u, v, x, z);
	int64_t t[2][3];
	rail_sides(u, v, t);
	for (int q = 0; q < 2; q++) {
		int64_t au, av, bu, bv;
		rail_ends(t[q][0], t[q][1], (int)t[q][2], au, av, bu, bv);
		const bool at_a = au == u && av == v;
		rail_point(seed, at_a ? bu : au, at_a ? bv : av, ends[q][0], ends[q][1]);
	}
	const double wx = ends[1][0] - ends[0][0], wz = ends[1][1] - ends[0][1], wl = std::hypot(wx, wz) + 1e-9;
	if (!rail_serve(x, z, u, v, 0, wx / wl, wz / wl, 0.0, nullptr, 0, s)) {
		s = RailStop();
		s.tx = wx / wl;
		s.tz = wz / wl;
		// Out in the country a line goes round the mountains, not over them: first to where the land is about as high as
		// further along on both sides, then to the driest and most level of a few spots there.
		double like = lie_of(*land, x, z), count = 1.0;
		for (int q = 0; q < 2; q++) {
			if (rail_exists(t[q][0], t[q][1], (int)t[q][2])) {
				like += lie_of(*land, ends[q][0], ends[q][1]) * 3.0;
				count += 3.0;
			}
		}
		like /= count;
		Fields f;
		double gap, lake, least = 1e18;
		std::vector<std::array<double, 3>> spots; // cost, x, z
		for (int q = 0; q < 49; q++) {
			const double px = x + (q % 7 - 3) * 1250.0, pz = z + (q / 7 - 3) * 1250.0, far = std::hypot(px - x, pz - z);
			if (far > 4000.0) {
				continue;
			}
			const double h = land->outlook(px, pz, f);
			spots.push_back({ far * 0.004 + std::max(std::fabs(std::max(h, 2.0) - like) - 12.0, 0.0) + (h < 3.0 ? 90.0 : 0.0) + f.mount * 30.0, px, pz });
		}
		std::sort(spots.begin(), spots.end());
		double cx = spots[0][1], cz = spots[0][2];
		for (size_t q = 0; q < 6; q++) { // the best that is no lake
			const double h = land->survey(spots[q][1], spots[q][2], f, gap, lake);
			if (h > 3.0 && lake < h - 1.0) {
				cx = spots[q][1];
				cz = spots[q][2];
				break;
			}
		}
		for (int q = 0; q < 9; q++) {
			const double px = cx + (q % 3 - 1) * 420.0, pz = cz + (q / 3 - 1) * 420.0;
			double cost = std::hypot(px - cx, pz - cz) * 0.002, mid = 0.0, mean = 0.0;
			for (int i = -3; i <= 3; i++) {
				const double h = land->survey(px + s.tx * i * 60.0, pz + s.tz * i * 60.0, f, gap, lake);
				mid = i == -3 ? h : mid;
				mean += std::max({ h, lake, 2.0 }) / 7.0;
				cost += std::fabs(h - mid) + (h < 3.0 || lake > h - 1.0 ? 60.0 : 0.0) + (gap < 70.0 ? 12.0 : 0.0);
			}
			const NodeInfo near = place_at(ifloor(px / CELL), ifloor(pz / CELL));
			if (near.exists && std::hypot(near.x - px, near.z - pz) < 600.0) {
				cost += 80.0;
			}
			cost += 0.35 * std::max(std::fabs(mean - like) - 6.0, 0.0);
			if (cost < least) {
				least = cost;
				s.y = mean + 0.55;
				s.x = px;
				s.z = pz;
			}
		}
	}
	if (s.station) {
		rail_seat(s);
	}
	std::unique_lock<QuickLock> lock(steps_mtx);
	return stop_cache.emplace(k, s).first->second;
}

static RailStop turned(RailStop s) {
	s.tx = -s.tx;
	s.tz = -s.tz;
	s.gate = -s.gate;
	s.side = -s.side;
	return s;
}

// ---------------------------------------------------------------------------
// The way of a line
// ---------------------------------------------------------------------------

namespace {
struct Pt2 {
	double x, z;
};
} // namespace

// The best way over a coarse grid from one point to another, leaving along (tx, tz) and arriving along (ux, uz).
// Each step turns by a sixteenth of a circle at most, so that no bend is sharper than a train can take.
// wet: how much crossing water counts, 1 as a rule.
static void rail_path(const Land &land, const std::vector<std::array<double, 3>> &others, Pt2 p, Pt2 t, Pt2 q, Pt2 u, double wet, std::vector<Pt2> &out) {
	const double G = 176.0, ROOM = 2300.0;
	// The grid is laid so that the start is one of its points.
	const int west = (int)std::ceil((ROOM + std::max(p.x - q.x, 0.0)) / G), north = (int)std::ceil((ROOM + std::max(p.z - q.z, 0.0)) / G);
	const double minx = p.x - west * G, minz = p.z - north * G;
	const int W = west + (int)std::ceil((ROOM + std::max(q.x - p.x, 0.0)) / G) + 1, H = north + (int)std::ceil((ROOM + std::max(q.z - p.z, 0.0)) / G) + 1;
	struct Spot {
		float h, more;
	};
	std::vector<Spot> spots((size_t)W * H, { NAN, 0.0f });
	auto look = [&](int gx, int gz) -> const Spot & {
		Spot &s = spots[(size_t)gz * W + gx];
		if (std::isnan(s.h)) {
			const double x = minx + gx * G, z = minz + gz * G;
			Land::Fields f;
			double gap, lake;
			s.h = (float)land.survey(x, z, f, gap, lake);
			double more = 0.0; // what a metre costs here beyond the usual
			more += s.h < 2.0 || lake > s.h - 1.0 ? 9.0 * wet : 0.0;
			more += 2.2 * wet * (1.0 - smoothstep(30.0, 150.0, gap));
			more += 0.8 * f.mount;
			for (const auto &o : others) {
				const double d2 = (x - o[0]) * (x - o[0]) + (z - o[1]) * (z - o[1]);
				if (d2 < o[2] * o[2]) {
					more += 25.0;
				} else if (d2 < (o[2] + 250.0) * (o[2] + 250.0)) {
					more += 2.0;
				}
			}
			s.more = (float)more;
		}
		return s;
	};
	// Steps in sixteen directions, in order round the circle.
	static const int NB[16][2] = { { 2, 0 }, { 2, 1 }, { 1, 1 }, { 1, 2 }, { 0, 2 }, { -1, 2 }, { -1, 1 }, { -2, 1 }, { -2, 0 }, { -2, -1 }, { -1, -1 }, { -1, -2 }, { 0, -2 }, { 1, -2 }, { 1, -1 }, { 2, -1 } };
	auto nearest = [&](double x, double z) {
		int best = 0;
		double most = -2.0;
		for (int k = 0; k < 16; k++) {
			const double d = (NB[k][0] * x + NB[k][1] * z) / std::hypot((double)NB[k][0], (double)NB[k][1]);
			if (d > most) {
				most = d;
				best = k;
			}
		}
		return best;
	};
	const int gx = std::clamp((int)std::lround((q.x - minx) / G), 0, W - 1), gz = std::clamp((int)std::lround((q.z - minz) / G), 0, H - 1);
	const int start = (north * W + west) * 16 + nearest(t.x, t.z), goal = gz * W + gx, last = nearest(u.x, u.z);
	std::vector<float> cost((size_t)W * H * 16, 1e30f);
	std::vector<int32_t> parent((size_t)W * H * 16, -1);
	std::vector<uint8_t> closed((size_t)W * H * 16, 0);
	typedef std::pair<float, int32_t> QE;
	std::priority_queue<QE, std::vector<QE>, std::greater<QE>> open;
	cost[(size_t)start] = 0.0f;
	open.push({ 0.0f, start });
	int end = -1;
	while (!open.empty()) {
		const int cur = open.top().second;
		open.pop();
		if (closed[(size_t)cur]) {
			continue;
		}
		closed[(size_t)cur] = 1;
		const int place = cur / 16, way = cur % 16;
		if (place == goal && std::min((way - last + 16) % 16, (last - way + 16) % 16) <= 1) {
			end = cur;
			break;
		}
		const int cx = place % W, cz = place / W;
		const float hc = look(cx, cz).h;
		for (int turn = -1; turn <= 1; turn++) {
			const int k = (way + turn + 16) % 16, nx = cx + NB[k][0], nz = cz + NB[k][1];
			if (nx < 0 || nz < 0 || nx >= W || nz >= H) {
				continue;
			}
			const int ni = (nz * W + nx) * 16 + k;
			if (closed[(size_t)ni]) {
				continue;
			}
			const double dist = std::hypot((double)NB[k][0], (double)NB[k][1]) * G;
			const Spot &s = look(nx, nz);
			double more = s.more, slope = std::max(0.0, std::fabs((double)s.h - hc) / dist - 0.012) / 0.03;
			if (k % 2 == 0 && k % 4 == 0) {
				more = (more + look((cx + nx) / 2, (cz + nz) / 2).more) * 0.5;
			}
			const float ng = cost[(size_t)cur] + (float)(dist * (1.0 + 1.3 * std::min(slope * slope, 9.0) + more) + (turn ? 110.0 : 0.0));
			if (ng < cost[(size_t)ni]) {
				cost[(size_t)ni] = ng;
				parent[(size_t)ni] = cur;
				open.push({ ng + (float)(std::hypot((double)(gx - nx), (double)(gz - nz)) * G * 1.15), ni });
			}
		}
	}
	std::vector<Pt2> back;
	for (int cur = end; cur >= 0; cur = parent[(size_t)cur]) {
		back.push_back({ minx + (cur / 16 % W) * G, minz + (cur / 16 / W) * G });
	}
	if (back.size() < 2) {
		out.push_back(p);
		out.push_back(q);
		return;
	}
	std::reverse(back.begin(), back.end());
	// The last point is not quite where it should be: the whole way gives a little.
	const double ex = q.x - back.back().x, ez = q.z - back.back().z;
	for (size_t i = 0; i < back.size(); i++) {
		const double f = smoothstep(0.0, 1.0, (double)i / (double)(back.size() - 1));
		out.push_back({ back[i].x + ex * f, back[i].z + ez * f });
	}
}

// Points along a chain of points, evenly spaced.
static std::vector<Pt2> spread(const std::vector<Pt2> &in, double step, bool whole) {
	std::vector<double> s(in.size(), 0.0);
	for (size_t i = 1; i < in.size(); i++) {
		s[i] = s[i - 1] + std::hypot(in[i].x - in[i - 1].x, in[i].z - in[i - 1].z);
	}
	const size_t n = std::max<size_t>(2, (size_t)std::lround(s.back() / step) + 1);
	const double gap = whole ? s.back() / (double)(n - 1) : step;
	std::vector<Pt2> out;
	size_t k = 0;
	for (size_t i = 0; i < n; i++) {
		const double at = std::min(gap * (double)i, s.back());
		while (k + 2 < in.size() && s[k + 1] < at) {
			k++;
		}
		const double t = clamp01((at - s[k]) / std::max(s[k + 1] - s[k], 1e-9));
		out.push_back({ lerp(in[k].x, in[k + 1].x, t), lerp(in[k].z, in[k + 1].z, t) });
	}
	return out;
}

// The mean over a window, three times over: a curve without corners that never strays far. Ends stay as they are.
template <typename Get, typename Put>
static void soften(size_t n, int half, Get get, Put put) {
	std::vector<double> v(n), sum(n + 1);
	for (size_t i = 0; i < n; i++) {
		v[i] = get(i);
	}
	for (int pass = 0; pass < 3; pass++) {
		sum[0] = 0.0;
		for (size_t i = 0; i < n; i++) {
			sum[i + 1] = sum[i] + v[i];
		}
		for (size_t i = 0; i < n; i++) {
			const size_t w = std::min({ (size_t)half, i, n - 1 - i });
			v[i] = (sum[i + w + 1] - sum[i - w]) / (double)(2 * w + 1);
		}
	}
	for (size_t i = 0; i < n; i++) {
		put(i, v[i]);
	}
}

// Whether a chain of points crosses itself, or comes back close to where it has been.
static bool loops(const std::vector<Pt2> &way) {
	const std::vector<Pt2> p = spread(way, 60.0, true);
	for (size_t i = 0; i < p.size(); i++) {
		for (size_t k = i + 14; k < p.size(); k++) {
			const double d = std::hypot(p[k].x - p[i].x, p[k].z - p[i].z);
			if (d < 150.0) {
				return true;
			}
			k += (size_t)(std::max(d - 150.0, 0.0) / 61.0); // it cannot be back sooner
		}
	}
	return false;
}

// The cheapest way up and down over a row of posts. From one to the next a line may climb by one or two times "rise",
// and it pays for what it digs and heaps up. Bridges and tunnels cost the same however deep the valley is. held: where
// it has to be at the height of the land given, by a stop. first: the height it begins at.
static std::vector<double> climb_over(const std::vector<double> &land_y, const std::vector<double> &floor_y, const std::vector<uint8_t> &held, double rise, double first) {
	const size_t posts = land_y.size();
	double low = first, high = first;
	for (size_t j = 0; j < posts; j++) {
		low = std::min(low, land_y[j]);
		high = std::max({ high, land_y[j], floor_y[j] });
	}
	const int levels = (int)((high - low) / rise) + 4;
	const double base = first - std::ceil((first - low) / rise + 1.0) * rise; // the first stop is on a level
	std::vector<float> sum((size_t)levels, 0.0f), next((size_t)levels);
	std::vector<int8_t> from((size_t)levels * posts, 0);
	auto pays = [&](size_t j, double h) {
		const double off = h - land_y[j];
		if (held[j]) {
			return 40.0 * off * off;
		}
		double c = off > 0.0 ? (off < TALL ? off * off / (TALL * TALL) : 1.35 + 0.02 * (off - TALL)) : (off > -DEEP ? off * off / (DEEP * DEEP) : 1.9 + 0.01 * (-off - DEEP));
		return c + 0.0016 * std::fabs(off) + (h < floor_y[j] ? 30.0 + 8.0 * (floor_y[j] - h) : 0.0);
	};
	for (size_t j = 0; j < posts; j++) {
		for (int k = 0; k < levels; k++) {
			float best = j == 0 ? 0.0f : 1e30f;
			int8_t by = 0;
			for (int d = j == 0 ? 3 : -2; d <= 2; d++) {
				if (k + d >= 0 && k + d < levels) {
					const float c = sum[(size_t)(k + d)] + (d == 0 ? 0.0f : 0.0015f * (float)std::abs(d));
					if (c < best) {
						best = c;
						by = (int8_t)d;
					}
				}
			}
			next[(size_t)k] = best + (float)pays(j, base + k * rise);
			from[j * (size_t)levels + (size_t)k] = by;
		}
		std::swap(sum, next);
	}
	std::vector<double> post(posts);
	for (int j = (int)posts - 1, k = (int)(std::min_element(sum.begin(), sum.end()) - sum.begin()); j >= 0; j--) {
		post[(size_t)j] = base + k * rise;
		k += from[(size_t)j * (size_t)levels + (size_t)k];
	}
	return post;
}

std::shared_ptr<const RailLine> WorldGen::rail_line(int64_t ti, int64_t tj, int n) const {
	const uint64_t k = key(ti * 2 + n, tj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = rail_cache.find(k);
		if (it != rail_cache.end()) {
			return it->second;
		}
	}
	if (!rail_parts(ti, tj, n)) {
		return nullptr;
	}
	if (!rails_made.claim(k)) {
		return rail_line(ti, tj, n); // another thread has just made it
	}
	auto made = std::make_shared<RailLine>(*rail_course(ti, tj, n));
	rail_heights(*made);
	std::shared_ptr<const RailLine> kept;
	{
		std::unique_lock<QuickLock> lock(steps_mtx);
		kept = rail_cache.emplace(k, made).first->second;
	}
	rails_made.done(k);
	return kept;
}

// Only where a line runs, without its heights; null when there is none. That is quick to know, and enough to tell which lines are near.
std::shared_ptr<const RailLine> WorldGen::rail_course(int64_t ti, int64_t tj, int n) const {
	const uint64_t k = key(ti * 2 + n, tj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = course_cache.find(k);
		if (it != course_cache.end()) {
			return it->second;
		}
	}
	if (!courses_made.claim(k)) {
		return rail_course(ti, tj, n); // another thread has just made it
	}
	std::shared_ptr<const RailLine> made = rail_parts(ti, tj, n) ? make_rail(ti, tj, n) : nullptr, kept;
	{
		std::unique_lock<QuickLock> lock(steps_mtx);
		kept = course_cache.emplace(k, made).first->second;
	}
	courses_made.done(k);
	return kept;
}

// How a length and the next ones beyond its a end (or its b end) come to a station, if they do: a railway does not
// end in empty country.
bool WorldGen::rail_leads(int64_t ti, int64_t tj, int n, bool by_b, int more) const {
	const std::shared_ptr<const RailWay> r = rail_way(ti, tj, n);
	if ((by_b ? r->b : r->a).station) {
		return true;
	}
	const int64_t u = by_b ? r->bu : r->au, v = by_b ? r->bv : r->av;
	int64_t t[2][3];
	rail_sides(u, v, t);
	const int64_t *o = t[0][0] == ti && t[0][1] == tj ? t[1] : t[0];
	if (more <= 0 || !rail_exists(o[0], o[1], (int)o[2])) {
		return false;
	}
	const std::shared_ptr<const RailWay> q = rail_way(o[0], o[1], (int)o[2]);
	// Lengths meet a end to a end and b end to b end.
	return q->runs && (q->stops.size() == 3 || rail_leads(o[0], o[1], (int)o[2], !by_b, more - 1));
}

// Which parts of a length there are in the end: 0 none, 1 the one by its a end, 2 the one by its b end, 3 all of it.
// The land has to allow it, and a way has to be found that is neither too steep, nor goes round in a loop, nor
// needs bridges and tunnels all along. Where it would lead nowhere it ends at the station half way.
int WorldGen::rail_parts(int64_t ti, int64_t tj, int n) const {
	if (!rail_exists(ti, tj, n)) {
		return 0;
	}
	const std::shared_ptr<const RailWay> r = rail_way(ti, tj, n);
	if (!r->runs) {
		return 0;
	}
	const int parts = (rail_leads(ti, tj, n, false, 4) ? 1 : 0) + (rail_leads(ti, tj, n, true, 4) ? 2 : 0);
	return parts == 3 || r->stops.size() == 3 ? parts : 0;
}

std::shared_ptr<const RailWay> WorldGen::rail_way(int64_t ti, int64_t tj, int n) const {
	const uint64_t k = key(ti * 2 + n, tj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = way_cache.find(k);
		if (it != way_cache.end()) {
			return it->second;
		}
	}
	if (!ways_made.claim(k)) {
		return rail_way(ti, tj, n); // another thread has just made it
	}
	auto t0 = std::chrono::steady_clock::now(); // TEMPORARY
	std::shared_ptr<const RailWay> made = find_way(ti, tj, n), kept;
	if (getenv("RAIL_WHY")) fprintf(stderr, "TICK way %.1f\n", std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count()); // TEMPORARY
	{
		std::unique_lock<QuickLock> lock(steps_mtx);
		kept = way_cache.emplace(k, made).first->second;
	}
	ways_made.done(k);
	return kept;
}

// The places a line goes by: its two ends, and a town on the way between them. No more than these is needed to tell that a line is far away.
std::shared_ptr<const RailWay> WorldGen::rail_calls(int64_t ti, int64_t tj, int n) const {
	const uint64_t k = key(ti * 2 + n, tj);
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		auto it = calls_cache.find(k);
		if (it != calls_cache.end()) {
			return it->second;
		}
	}
	auto out = std::make_shared<RailWay>();
	RailWay &r = *out;
	rail_ends(ti, tj, n, r.au, r.av, r.bu, r.bv);
	r.a = rail_stop(r.au, r.av);
	r.b = rail_stop(r.bu, r.bv);
	int64_t t[2][3];
	rail_sides(r.au, r.av, t);
	// A stop's own way runs from its first square to its second. This line runs from a to b.
	const bool a_first = t[0][0] == ti && t[0][1] == tj;
	if (a_first) {
		r.a = turned(r.a);
	}
	rail_sides(r.bu, r.bv, t);
	const bool b_first = t[0][0] == ti && t[0][1] == tj;
	if (!b_first) {
		r.b = turned(r.b);
	}

	// A town on the way between them.
	std::vector<RailStop> &stops = r.stops;
	stops.push_back(r.a);
	{
		double ax, az, bx, bz;
		rail_point(seed, r.au, r.av, ax, az);
		rail_point(seed, r.bu, r.bv, bx, bz);
		const double l = std::hypot(bx - ax, bz - az);
		const RailStop ends[2] = { r.a, r.b };
		RailStop mid;
		if (rail_serve((ax + bx) * 0.5, (az + bz) * 0.5, ti, tj, n + 1, (bx - ax) / l, (bz - az) / l, 4600.0, ends, 2, mid)) {
			rail_seat(mid);
			// One that lies too high or too low for the two ends is passed by.
			auto climb = [&](const RailStop &o) { return std::fabs(o.y - mid.y) / std::max(std::hypot(o.x - mid.x, o.z - mid.z) - 900.0, 1.0); };
			if (std::max(climb(r.a), climb(r.b)) < 0.02) {
				stops.push_back(mid);
			}
		}
	}
	stops.push_back(r.b);
	std::unique_lock<QuickLock> lock(steps_mtx);
	return calls_cache.emplace(k, out).first->second;
}

// The points a line goes by, from beyond its one end to beyond its other.
std::shared_ptr<const RailWay> WorldGen::find_way(int64_t ti, int64_t tj, int n) const {
	auto out = std::make_shared<RailWay>(*rail_calls(ti, tj, n));
	RailWay &r = *out;
	std::vector<RailStop> stops = r.stops;

	// Keep away from everything that people live in, and from every junction.
	std::vector<std::array<double, 3>> others;
	double minx = 1e18, minz = 1e18, maxx = -1e18, maxz = -1e18;
	for (const RailStop &s : stops) {
		minx = std::min(minx, s.x - 2600.0);
		maxx = std::max(maxx, s.x + 2600.0);
		minz = std::min(minz, s.z - 2600.0);
		maxz = std::max(maxz, s.z + 2600.0);
	}
	for (int64_t cj = ifloor(minz / CELL); cj <= ifloor(maxz / CELL); cj++) {
		for (int64_t ci = ifloor(minx / CELL); ci <= ifloor(maxx / CELL); ci++) {
			NodeInfo o = place_at(ci, cj);
			if (o.exists) {
				others.push_back({ o.x, o.z, std::max(place_radius(ci, cj, o) * 1.22 + 200.0, 380.0) });
			}
		}
	}
	// And from where motorways meet, or begin: they come down to the ground there and cannot rise over a line near by.
	const double WIDE_M = WIDE * CELL;
	for (int64_t sj = ifloor(minz / WIDE_M); sj <= ifloor(maxz / WIDE_M); sj++) {
		for (int64_t si = ifloor(minx / WIDE_M); si <= ifloor(maxx / WIDE_M); si++) {
			const Hub h = hub_at(si, sj);
			if (h.exists && h.count > 0) {
				others.push_back({ h.x, h.z, 900.0 });
			}
		}
	}
	// Whether most of it can lie on the ground, by a quick look at the land.
	auto over_land = [&](const std::vector<Pt2> &way, const std::vector<size_t> &at, const std::vector<RailStop> &by) {
		const double HOP = 120.0;
		const std::vector<Pt2> p = spread(std::vector<Pt2>(way.begin() + 1, way.end() - 1), HOP, false);
		std::vector<double> ground(p.size()), least(p.size(), -1e9);
		std::vector<uint8_t> held(p.size(), 0);
		double wet = 0.0, far = 0.0, steep = STEEP;
		std::vector<double> stop_s(1, 0.0);
		for (size_t i = 0; i + 1 < by.size(); i++) {
			const double before = far;
			for (size_t q = at[i]; q < at[i + 1]; q++) {
				far += std::hypot(way[q + 1].x - way[q].x, way[q + 1].z - way[q].z);
			}
			stop_s.push_back(far);
			steep = std::max(steep, 1.06 * std::fabs(by[i + 1].y - by[i].y) / std::max(far - before - 880.0, 300.0));
		}
		for (size_t j = 0; j < p.size(); j++) {
			Fields f;
			double gap, lake;
			ground[j] = std::max({ land->survey(p[j].x, p[j].z, f, gap, lake), lake, 2.0 });
			wet += lake > ground[j] - 0.5 || ground[j] <= 2.0 ? 1.0 : 0.0;
			for (size_t i = 0; i < by.size(); i++) {
				if (std::fabs(stop_s[i] - (double)j * HOP) < 190.0) {
					ground[j] = by[i].y;
					held[j] = 1;
				}
			}
		}
		const std::vector<double> y = climb_over(ground, least, held, steep * HOP * 0.46, by[0].y);
		double tall = 0.0, deep = 0.0;
		for (size_t j = 0; j < p.size(); j++) {
			tall += y[j] - ground[j] > TALL + 2.0 ? 1.0 : 0.0;
			deep += ground[j] - y[j] > DEEP + 2.0 ? 1.0 : 0.0;
		}
		if (getenv("RAIL_WHY")) fprintf(stderr, "WHY %d %d %d %d stops %d tall %.2f deep %.2f steep %.4f\n", (int)ti, (int)tj, n, 0, (int)by.size(), tall / p.size(), deep / p.size(), steep); // TEMPORARY
		return wet < 0.12 * (double)p.size() && tall < 0.32 * (double)p.size() && tall + deep < 0.46 * (double)p.size();
	};
	for (int go = 0; go < 4 && !r.runs; go++) {
		// Where a line would go round in a loop it rather bridges the water in its way, or passes by the town half way.
		if (go == 2) {
			if (stops.size() < 3) {
				break;
			}
			stops.erase(stops.begin() + 1);
		}
		const double wet = go % 2 == 0 ? 1.0 : 0.2;
		std::vector<Pt2> way;
		std::vector<size_t> at;
		way.push_back({ r.a.x - r.a.tx * (RUN + 100.0), r.a.z - r.a.tz * (RUN + 100.0) });
		for (size_t i = 0; i + 1 < stops.size(); i++) {
			const RailStop &a = stops[i], &b = stops[i + 1];
			const double run = std::min(RUN, std::hypot(b.x - a.x, b.z - a.z) * 0.24);
			at.push_back(way.size());
			way.push_back({ a.x, a.z });
			rail_path(*land, others, { a.x + a.tx * run, a.z + a.tz * run }, { a.tx, a.tz }, { b.x - b.tx * run, b.z - b.tz * run }, { b.tx, b.tz }, wet, way);
		}
		at.push_back(way.size());
		way.push_back({ r.b.x, r.b.z });
		way.push_back({ r.b.x + r.b.tx * (RUN + 100.0), r.b.z + r.b.tz * (RUN + 100.0) });
		double climb = 0.0;
		for (size_t i = 0; i + 1 < stops.size(); i++) {
			double far = 0.0;
			for (size_t q = at[i]; q < at[i + 1]; q++) {
				far += std::hypot(way[q + 1].x - way[q].x, way[q + 1].z - way[q].z);
			}
			climb = std::max(climb, std::fabs(stops[i + 1].y - stops[i].y) / std::max(far - 1000.0, 300.0));
		}
		if (getenv("RAIL_WHY")) fprintf(stderr, "TRY %d %d %d go %d climb %.4f loops %d stations %d%d y %.0f %.0f\n", (int)ti, (int)tj, n, go, climb, (int)loops(way), (int)r.a.station, (int)r.b.station, r.a.y, r.b.y); // TEMPORARY
		r.runs = climb < 0.03 && !loops(way) && over_land(way, at, stops);
		r.x.clear();
		r.z.clear();
		for (const Pt2 &q : way) {
			r.x.push_back(q.x);
			r.z.push_back(q.z);
		}
	}
	return out;
}

std::shared_ptr<const RailLine> WorldGen::make_rail(int64_t ti, int64_t tj, int n) const {
	const std::shared_ptr<const RailWay> from = rail_way(ti, tj, n);
	const int parts = rail_parts(ti, tj, n);
	std::vector<RailStop> stops = from->stops;
	if (parts == 1) {
		stops.pop_back();
	} else if (parts == 2) {
		stops.erase(stops.begin());
	}
	auto out = std::make_shared<RailLine>();
	RailLine &r = *out;
	r.ti = ti;
	r.tj = tj;
	r.n = n;
	r.au = from->au;
	r.av = from->av;
	r.bu = from->bu;
	r.bv = from->bv;
	r.a = stops.front();
	r.b = stops.back();
	auto goes_on = [&](int64_t u, int64_t v) {
		int64_t t[2][3];
		rail_sides(u, v, t);
		const int64_t *o = t[0][0] == ti && t[0][1] == tj ? t[1] : t[0];
		return rail_parts(o[0], o[1], (int)o[2]);
	};
	r.ends_a = parts == 2 || !(goes_on(r.au, r.av) & 1);
	r.ends_b = parts == 1 || !(goes_on(r.bu, r.bv) & 2);
	const double tail_a = r.ends_a ? 150.0 : 0.0, tail_b = r.ends_b ? 150.0 : 0.0;
	std::vector<Pt2> way;
	for (size_t i = 0; i < from->x.size(); i++) {
		way.push_back({ from->x[i], from->z[i] });
	}
	std::vector<Pt2> p = spread(way, 25.0, true);
	soften(p.size(), 12, [&](size_t i) { return p[i].x; }, [&](size_t i, double v) { p[i].x = v; });
	soften(p.size(), 12, [&](size_t i) { return p[i].z; }, [&](size_t i, double v) { p[i].z = v; });

	// From one end to the other, a point every STEP metres.
	auto nearest = [&](const std::vector<Pt2> &line, double x, double z, double &at) {
		double best = 1e18, gone = 0.0;
		for (size_t i = 0; i + 1 < line.size(); i++) {
			const double dx = line[i + 1].x - line[i].x, dz = line[i + 1].z - line[i].z, l2 = dx * dx + dz * dz + 1e-12;
			const double u = clamp01(((x - line[i].x) * dx + (z - line[i].z) * dz) / l2);
			const double d = std::hypot(line[i].x + dx * u - x, line[i].z + dz * u - z);
			if (d < best) {
				best = d;
				at = gone + u * std::sqrt(l2);
			}
			gone += std::sqrt(l2);
		}
	};
	std::vector<Pt2> cut;
	{
		double s0 = 0.0, s1 = 0.0, gone = 0.0;
		nearest(p, r.a.x - r.a.tx * tail_a, r.a.z - r.a.tz * tail_a, s0);
		nearest(p, r.b.x + r.b.tx * tail_b, r.b.z + r.b.tz * tail_b, s1);
		cut.push_back({ r.a.x - r.a.tx * tail_a, r.a.z - r.a.tz * tail_a });
		for (size_t i = 0; i < p.size(); i++) {
			gone += i > 0 ? std::hypot(p[i].x - p[i - 1].x, p[i].z - p[i - 1].z) : 0.0;
			if (gone > s0 + 1.0 && gone < s1 - 1.0) {
				cut.push_back(p[i]);
			}
		}
		cut.push_back({ r.b.x + r.b.tx * tail_b, r.b.z + r.b.tz * tail_b });
	}
	// Through the points in a smooth curve, not along the chords between them.
	std::vector<Pt2> fine;
	for (size_t i = 0; i + 1 < cut.size(); i++) {
		const Pt2 &p1 = cut[i], &p2 = cut[i + 1], &p0 = i > 0 ? cut[i - 1] : p1, &p3 = i + 2 < cut.size() ? cut[i + 2] : p2;
		for (int q = 0; q < 5; q++) {
			const double u = q / 5.0, u2 = u * u, u3 = u2 * u;
			fine.push_back({ 0.5 * (2.0 * p1.x + (p2.x - p0.x) * u + (2.0 * p0.x - 5.0 * p1.x + 4.0 * p2.x - p3.x) * u2 + (3.0 * p1.x - p0.x - 3.0 * p2.x + p3.x) * u3),
					0.5 * (2.0 * p1.z + (p2.z - p0.z) * u + (2.0 * p0.z - 5.0 * p1.z + 4.0 * p2.z - p3.z) * u2 + (3.0 * p1.z - p0.z - 3.0 * p2.z + p3.z) * u3) });
		}
	}
	fine.push_back(cut.back());
	const std::vector<Pt2> line = spread(fine, RailLine::STEP, true);
	const size_t m = line.size();
	r.x.resize(m);
	r.z.resize(m);
	r.s.assign(m, 0.0);
	r.minx = r.minz = 1e18;
	r.maxx = r.maxz = -1e18;
	for (size_t i = 0; i < m; i++) {
		r.x[i] = line[i].x;
		r.z[i] = line[i].z;
		r.s[i] = i > 0 ? r.s[i - 1] + std::hypot(line[i].x - line[i - 1].x, line[i].z - line[i - 1].z) : 0.0;
		r.minx = std::min(r.minx, line[i].x);
		r.maxx = std::max(r.maxx, line[i].x);
		r.minz = std::min(r.minz, line[i].z);
		r.maxz = std::max(r.maxz, line[i].z);
	}
	r.from = tail_a;
	r.to = r.s[m - 1] - tail_b;
	r.calls.push_back({ r.a, r.from });
	if (stops.size() == 3) {
		double at = 0.0;
		nearest(line, stops[1].x, stops[1].z, at);
		r.calls.push_back({ stops[1], at });
	}
	r.calls.push_back({ r.b, r.to });
	return out;
}

// ---------------------------------------------------------------------------
// How high it lies
// ---------------------------------------------------------------------------

void WorldGen::rail_heights(RailLine &r) const {
	const size_t m = r.x.size();
	for (size_t i = 0; i + 1 < m; i += 300) {
		// Only the squares of land that the line goes through.
		const size_t j = std::min(i + 300, m - 1), mid = (i + j) / 2;
		land->prepare(std::min({ r.x[i], r.x[mid], r.x[j] }) - 60.0, std::min({ r.z[i], r.z[mid], r.z[j] }) - 60.0, std::max({ r.x[i], r.x[mid], r.x[j] }) + 60.0, std::max({ r.z[i], r.z[mid], r.z[j] }) + 60.0);
	}
	std::vector<double> ground(m), want(m), least(m, -1e9);
	for (size_t i = 0; i < m; i++) {
		ground[i] = base_height(r.x[i], r.z[i]);
		want[i] = std::max(ground[i], 2.0) + 0.55;
	}
	// Water: the underside of a bridge well over it.
	std::vector<uint8_t> wet(m, 0);
	for (size_t i = 0; i < m; i++) {
		Land::Water w;
		land->water(r.x[i], r.z[i], w);
		if (w.gap < RailLine::HALF + 3.0) {
			wet[i] = 1;
			least[i] = w.level + 4.2;
		}
		if (w.lake > ground[i] - 0.5) {
			wet[i] = 1;
			least[i] = std::max(least[i], w.lake + 4.2);
		}
		if (ground[i] < 1.0) {
			wet[i] = 1;
			least[i] = std::max(least[i], 4.5);
		}
	}
	const double FLAT = 190.0; // level along the platforms and a little beyond
	for (const RailLine::Call &c : r.calls) {
		for (size_t i = 0; i < m; i++) {
			// Water close by a stop is crossed as high as can be climbed from there.
			least[i] = std::min(least[i], c.at.y + 0.8 * STEEP * std::max(std::fabs(r.s[i] - c.s) - FLAT, 0.0));
			if (std::fabs(r.s[i] - c.s) < FLAT) {
				want[i] = c.at.y;
			}
		}
	}
	// As steep as it has to be between the stops, and no steeper than that where the usual climb will do.
	double steep = STEEP;
	for (size_t k = 0; k + 1 < r.calls.size(); k++) {
		const double room = r.calls[k + 1].s - r.calls[k].s - 2.0 * FLAT - 500.0;
		steep = std::max(steep, 1.06 * std::fabs(r.calls[k + 1].at.y - r.calls[k].at.y) / std::max(room, 300.0));
	}
	// It may climb by a little less than that from one post to the next, or half as much.
	const size_t HOP = 10;
	const size_t posts = (m - 1) / HOP + 1;
	const double hop = (r.s[m - 1] - r.s[0]) / (double)(m - 1) * (double)HOP, rise = steep * hop * 0.46;
	std::vector<double> land_y(posts), floor_y(posts, -1e9);
	std::vector<uint8_t> held(posts, 0);
	for (size_t j = 0; j < posts; j++) {
		const size_t i = j * HOP;
		land_y[j] = want[i];
		for (size_t q = i > HOP / 2 ? i - HOP / 2 : 0; q <= std::min(i + HOP / 2, m - 1); q++) {
			floor_y[j] = std::max(floor_y[j], least[q] + 0.6);
		}
		for (const RailLine::Call &c : r.calls) {
			held[j] = held[j] || std::fabs(r.s[i] - c.s) < FLAT;
		}
	}
	const std::vector<double> post = climb_over(land_y, floor_y, held, rise, r.calls[0].at.y);
	std::vector<double> y(m);
	for (size_t i = 0; i < m; i++) {
		const double f = std::min((double)i / (double)HOP, (double)(posts - 1));
		const size_t j = std::min((size_t)f, posts - 1);
		y[i] = lerp(post[j], post[std::min(j + 1, posts - 1)], f - (double)j);
	}
	// Changes of climb are spread over a few hundred metres.
	soften(m, 22, [&](size_t i) { return y[i]; }, [&](size_t i, double v) { y[i] = v; });
	for (const RailLine::Call &c : r.calls) {
		for (size_t i = 0; i < m; i++) {
			y[i] = lerp(c.at.y, y[i], smoothstep(120.0, 420.0, std::fabs(r.s[i] - c.s)));
		}
	}
	r.y.resize(m);
	r.bridge.assign(m, 0);
	r.tunnel.assign(m, 0);
	r.inside.assign(m, 0.0f);
	for (size_t i = 0; i < m; i++) {
		r.y[i] = (float)y[i];
	}
	// A run of points shorter than "shortest" is dropped; gaps shorter than "gap" are filled first.
	auto runs = [&](std::vector<uint8_t> &on, size_t gap, size_t shortest) {
		size_t last = m;
		for (size_t i = 0; i < m; i++) {
			if (on[i]) {
				if (last < i && i - last <= gap) {
					std::fill(on.begin() + (long)last, on.begin() + (long)i, (uint8_t)1);
				}
				last = i;
			}
		}
		for (size_t i = 0; i < m; i++) {
			size_t j = i;
			while (j < m && on[j]) {
				j++;
			}
			if (j > i && j - i < shortest) {
				std::fill(on.begin() + (long)i, on.begin() + (long)j, (uint8_t)0);
			}
			i = std::max(i, j);
		}
	};
	auto side_height = [&](size_t i, double off) {
		const size_t a = i > 0 ? i - 1 : 0, b = std::min(i + 1, m - 1);
		const double dx = r.x[b] - r.x[a], dz = r.z[b] - r.z[a], l = std::hypot(dx, dz) + 1e-9;
		return base_height(r.x[i] - dz / l * off, r.z[i] + dx / l * off);
	};
	std::vector<uint8_t> deep(m, 0), tall(m, 0);
	for (size_t i = 0; i < m; i++) {
		tall[i] = wet[i] && ground[i] < y[i] - 1.6;
		if (ground[i] - y[i] > DEEP) {
			deep[i] = side_height(i, 7.0) - y[i] > TUNNEL_ROOF + 1.0 && side_height(i, -7.0) - y[i] > TUNNEL_ROOF + 1.0;
		} else if (y[i] - ground[i] > TALL) {
			tall[i] = 1;
		}
	}
	// A tunnel goes on as long as there is a roof over it, and a viaduct until the bank is low.
	auto grow = [&](std::vector<uint8_t> &on, auto &&more) {
		for (size_t i = 1; i < m; i++) {
			on[i] = on[i] || (on[i - 1] && more(i));
		}
		for (size_t i = m - 1; i-- > 0;) {
			on[i] = on[i] || (on[i + 1] && more(i));
		}
	};
	grow(deep, [&](size_t i) { return ground[i] - y[i] > TUNNEL_ROOF + 2.0 && side_height(i, 7.0) - y[i] > TUNNEL_ROOF + 1.0 && side_height(i, -7.0) - y[i] > TUNNEL_ROOF + 1.0; });
	runs(deep, 10, 15);
	for (size_t i = 0; i < m; i++) {
		deep[i] = deep[i] && ground[i] - y[i] > TUNNEL_ROOF;
	}
	runs(deep, 0, 15);
	grow(tall, [&](size_t i) { return !deep[i] && y[i] - ground[i] > TALL - 3.0; });
	runs(tall, 8, 1);
	for (size_t i = 0; i < m; i++) {
		size_t j = i;
		while (j + 1 < m && deep[i] && deep[j + 1]) {
			j++;
		}
		if (deep[i]) {
			for (size_t q = i; q <= j; q++) {
				r.tunnel[q] = 1;
				r.inside[q] = (float)std::min(r.s[q] - r.s[i], r.s[j] - r.s[q]);
			}
			i = j;
		}
	}
	for (size_t i = 0; i < m; i++) {
		r.bridge[i] = tall[i] && !r.tunnel[i];
	}
}

// ---------------------------------------------------------------------------
// Finding them
// ---------------------------------------------------------------------------

// Every line that touches a box; only_course leaves out their heights, which take far longer to work out.
void WorldGen::rails_near(double minx, double minz, double maxx, double maxz, std::vector<std::shared_ptr<const RailLine>> &out, bool only_course) const {
	const double WANDER = 5300.0 + 2300.0;
	std::vector<std::array<int64_t, 3>> keys;
	auto t9 = std::chrono::steady_clock::now(); // TEMPORARY
	const int64_t i0 = ifloor((minx - WANDER) / TILE_R), i1 = ifloor((maxx + WANDER) / TILE_R), j0 = ifloor((minz - WANDER) / TILE_R), j1 = ifloor((maxz + WANDER) / TILE_R);
	// First by where it is meant to run, which costs nothing.
	for (int64_t tj = j0; tj <= j1; tj++) {
		for (int64_t ti = i0; ti <= i1; ti++) {
			for (int n = 0; n < 2; n++) {
				int64_t au, av, bu, bv;
				rail_ends(ti, tj, n, au, av, bu, bv);
				double ax, az, bx, bz;
				rail_point(seed, au, av, ax, az);
				rail_point(seed, bu, bv, bx, bz);
				const double px = (minx + maxx) * 0.5, pz = (minz + maxz) * 0.5, dx = bx - ax, dz = bz - az;
				const double t = clamp01(((px - ax) * dx + (pz - az) * dz) / (dx * dx + dz * dz));
				if (std::hypot(ax + dx * t - px, az + dz * t - pz) <= WANDER + std::hypot(maxx - minx, maxz - minz) * 0.5) {
					keys.push_back({ ti, tj, n });
				}
			}
		}
	}
	if (keys.empty()) {
		return;
	}
	// Then by whether the land allows it and by the stops it goes to. Places choose their line among all those round
	// about, so those are asked as well. What is not known yet is worked out on several threads.
	std::vector<std::array<int64_t, 3>> ask;
	std::vector<std::array<int64_t, 2>> stops;
	{
		std::shared_lock<QuickLock> lock(steps_mtx);
		for (const auto &q : keys) {
			int64_t e[4];
			rail_ends(q[0], q[1], (int)q[2], e[0], e[1], e[2], e[3]);
			for (int k = 0; k < 4; k += 2) {
				const std::array<int64_t, 2> at = { e[k], e[k + 1] };
				if (stop_cache.count(key(at[0], at[1])) == 0 && std::find(stops.begin(), stops.end(), at) == stops.end()) {
					stops.push_back(at);
				}
			}
		}
		for (int64_t tj = j0 - 1; tj <= j1 + 1 && !stops.empty(); tj++) {
			for (int64_t ti = i0 - 1; ti <= i1 + 1; ti++) {
				for (int n = 0; n < 2; n++) {
					if (rail_known.count(key(ti * 2 + n, tj)) == 0) {
						ask.push_back({ ti, tj, n });
					}
				}
			}
		}
	}
	Land::share(ask.size(), [&](size_t k) { rail_exists(ask[k][0], ask[k][1], (int)ask[k][2]); });
	stops.erase(std::remove_if(stops.begin(), stops.end(), [&](const std::array<int64_t, 2> &at) {
		int64_t t[2][3];
		rail_sides(at[0], at[1], t);
		return !rail_exists(t[0][0], t[0][1], (int)t[0][2]) && !rail_exists(t[1][0], t[1][1], (int)t[1][2]);
	}), stops.end());
	Land::share(stops.size(), [&](size_t k) { rail_stop(stops[k][0], stops[k][1]); });
	keys.erase(std::remove_if(keys.begin(), keys.end(), [&](const std::array<int64_t, 3> &q) {
		if (!rail_exists(q[0], q[1], (int)q[2])) {
			return true;
		}
		int64_t au, av, bu, bv;
		rail_ends(q[0], q[1], (int)q[2], au, av, bu, bv);
		const RailStop a = rail_stop(au, av), b = rail_stop(bu, bv);
		auto off = [&](const RailStop &p, const RailStop &q, double more) {
			return std::max(p.x, q.x) + more < minx || std::min(p.x, q.x) - more > maxx || std::max(p.z, q.z) + more < minz || std::min(p.z, q.z) - more > maxz;
		};
		if (off(a, b, 5600.0)) {
			return true;
		}
		// rail_path() looks for a way no further out than this, round each two of its stops.
		const double most = RUN + 2300.0 + 2.0 * 176.0;
		const std::vector<RailStop> &by = rail_calls(q[0], q[1], (int)q[2])->stops;
		return off(a, b, most) && (by.size() < 3 || (off(by[0], by[1], most) && off(by[1], by[2], most)));
	}), keys.end());
	std::vector<std::shared_ptr<const RailLine>> found(keys.size());
	{ const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t9).count(); if (ms > 1.0 && getenv("RAIL_WHY")) fprintf(stderr, "TICK near %.1f for %d\n", ms, (int)keys.size()); } // TEMPORARY
	// What is known already is only looked up. The rest is worked out on several threads.
	auto fetch = [&](const std::unordered_map<uint64_t, std::shared_ptr<const RailLine>> &cache, const std::function<void(size_t)> &work) {
		size_t missing = 0;
		{
			std::shared_lock<QuickLock> lock(steps_mtx);
			for (const auto &q : keys) {
				missing += cache.count(key(q[0] * 2 + q[2], q[1])) == 0;
			}
		}
		if (missing > 1) {
			Land::share(keys.size(), work);
		} else {
			for (size_t k = 0; k < keys.size(); k++) {
				work(k);
			}
		}
	};
	auto t0 = std::chrono::steady_clock::now(); // TEMPORARY
	auto tick = [&](const char *w) { const double ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - t0).count(); if (ms > 1.0 && getenv("RAIL_WHY")) fprintf(stderr, "TICK %s %.1f for %d\n", w, ms, (int)keys.size()); t0 = std::chrono::steady_clock::now(); }; // TEMPORARY
	fetch(course_cache, [&](size_t k) { found[k] = rail_course(keys[k][0], keys[k][1], (int)keys[k][2]); });
	tick("courses"); // TEMPORARY
	size_t left = 0;
	for (size_t k = 0; k < keys.size(); k++) {
		const std::shared_ptr<const RailLine> way = found[k];
		if (!way || way->maxx <= minx || way->minx >= maxx || way->maxz <= minz || way->minz >= maxz) {
			continue;
		}
		const double more = 6.0 * RailLine::STEP; // points are looked at twelve apart
		const double lx = way->x.back(), lz = way->z.back();
		bool touches = lx > minx - more && lx < maxx + more && lz > minz - more && lz < maxz + more;
		for (size_t i = 0; i < way->x.size() && !touches; i += 12) {
			touches = way->x[i] > minx - more && way->x[i] < maxx + more && way->z[i] > minz - more && way->z[i] < maxz + more;
		}
		if (touches) {
			keys[left] = keys[k];
			found[left++] = way;
		}
	}
	keys.resize(left);
	found.resize(left);
	if (!only_course) {
		fetch(rail_cache, [&](size_t k) { found[k] = rail_line(keys[k][0], keys[k][1], (int)keys[k][2]); });
	}
	tick("heights"); // TEMPORARY
	out.insert(out.end(), found.begin(), found.end());
}

// How close the nearest line is, up to "most" metres.
double WorldGen::rail_gap(double x, double z, double most) const {
	std::vector<std::shared_ptr<const RailLine>> lines;
	rails_near(x - most, z - most, x + most, z + most, lines, true);
	double best = most;
	for (const auto &r : lines) {
		for (size_t i = 0; i < r->x.size(); i++) {
			if (std::fabs(r->x[i] - x) < best && std::fabs(r->z[i] - z) < best) {
				best = std::min(best, std::hypot(r->x[i] - x, r->z[i] - z));
			}
		}
	}
	return best;
}

// Whether a line runs through a box round (x, z) that reaches "along" metres each way in the direction (tx, tz) and
// "across" metres to each side. Asks for no road, so anything that lays out roads or motorways may call it.
bool WorldGen::rail_in_box(double x, double z, double tx, double tz, double along, double across) const {
	const double l = std::hypot(tx, tz) + 1e-9, ux = tx / l, uz = tz / l;
	const double ex = std::fabs(ux) * along + std::fabs(uz) * across, ez = std::fabs(uz) * along + std::fabs(ux) * across;
	std::vector<std::shared_ptr<const RailLine>> lines;
	rails_near(x - ex, z - ez, x + ex, z + ez, lines, true);
	for (const auto &r : lines) {
		for (size_t i = 0; i < r->x.size(); i++) {
			const double dx = r->x[i] - x, dz = r->z[i] - z;
			if (std::fabs(dx * ux + dz * uz) <= along + RailLine::STEP && std::fabs(dz * ux - dx * uz) <= across + RailLine::STEP) {
				return true;
			}
		}
	}
	return false;
}

RailPoint WorldGen::rail_near(double x, double z) const {
	RailPoint out;
	const double most = 400.0;
	std::vector<std::shared_ptr<const RailLine>> lines;
	rails_near(x - most, z - most, x + most, z + most, lines, true);
	for (const auto &r : lines) {
		for (size_t i = 0; i + 1 < r->x.size(); i++) {
			const double d = std::hypot(r->x[i] - x, r->z[i] - z);
			if (d < out.gap) {
				const double dx = r->x[i + 1] - r->x[i], dz = r->z[i + 1] - r->z[i], l = std::hypot(dx, dz) + 1e-9;
				out = { (float)d, (float)(dx / l), (float)(dz / l), false };
			}
		}
	}
	return out;
}

// The lines as a road looking for its way over a grid sees them. The road with this key may cross
// beside the station it leads to; no road crosses the tracks along the platforms. Empty when no line is near.
void WorldGen::rail_grid(double x0, double z0, double step, int w, int h, int64_t ci, int64_t cj, int dir, std::vector<RailPoint> &out) const {
	const double REACH = 60.0;
	std::vector<std::shared_ptr<const RailLine>> lines;
	rails_near(x0 - REACH, z0 - REACH, x0 + w * step + REACH, z0 + h * step + REACH, lines);
	if (lines.empty()) {
		return;
	}
	out.assign((size_t)w * h, RailPoint());
	for (const auto &r : lines) {
		for (size_t i = 0; i + 1 < r->x.size(); i++) {
			const double x = r->x[i] - x0, z = r->z[i] - z0;
			if (r->tunnel[i] || x < -REACH || z < -REACH || x > w * step + REACH || z > h * step + REACH) {
				continue;
			}
			const double dx = r->x[i + 1] - r->x[i], dz = r->z[i + 1] - r->z[i], l = std::hypot(dx, dz) + 1e-9;
			bool keep = false;
			for (const RailLine::Call &c : r->calls) {
				if (!c.at.station) {
					continue;
				}
				const double off = r->s[i] - c.s;
				const bool own = c.at.ri == ci && c.at.rj == cj && c.at.dir == dir;
				keep = keep || (own ? std::fabs(off) < 1500.0 && std::fabs(off - c.at.gate) > 36.0 : std::fabs(off) < 200.0);
			}
			for (int gz = std::max(0, (int)std::ceil((z - REACH) / step)); gz <= std::min(h - 1, (int)std::floor((z + REACH) / step)); gz++) {
				for (int gx = std::max(0, (int)std::ceil((x - REACH) / step)); gx <= std::min(w - 1, (int)std::floor((x + REACH) / step)); gx++) {
					RailPoint &p = out[(size_t)gz * w + gx];
					const float d = (float)std::hypot(gx * step - x, gz * step - z);
					if (d < p.gap) {
						p = { d, (float)(dx / l), (float)(dz / l), keep };
					}
				}
			}
		}
	}
}

// What a step of a road costs beyond the usual close to a line: little straight across, much along it.
double rail_cost(const RailPoint &p, double dx, double dz) {
	if (p.gap > 48.0f && !p.keep) {
		return 0.0;
	}
	const double len = std::sqrt(dx * dx + dz * dz), along = (dx * p.tx + dz * p.tz) / len;
	return len * ((0.4 + 9.0 * along * along) * std::max(1.0 - p.gap / 60.0, 0.0) + (p.keep ? 30.0 : 0.0));
}

static void cross_lines(const std::vector<std::shared_ptr<const RailLine>> &lines, const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, std::vector<RailCross> &out);

// Where a chain of points gets across a line, except over its tunnels.
void WorldGen::find_crosses(const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, std::vector<RailCross> &out) const {
	// Piece by piece: the box round all of a motorway holds many lines that it never meets.
	const size_t PIECE = 400;
	std::vector<std::shared_ptr<const RailLine>> lines;
	for (size_t first = 0; first + 1 < x.size(); first += PIECE) {
		const size_t last = std::min(first + PIECE, x.size() - 1);
		double minx = 1e18, minz = 1e18, maxx = -1e18, maxz = -1e18;
		for (size_t i = first; i <= last; i++) {
			minx = std::min(minx, x[i]);
			maxx = std::max(maxx, x[i]);
			minz = std::min(minz, z[i]);
			maxz = std::max(maxz, z[i]);
		}
		rails_near(minx - 1.0, minz - 1.0, maxx + 1.0, maxz + 1.0, lines, true);
	}
	std::sort(lines.begin(), lines.end(), [](const auto &a, const auto &b) { return std::tie(a->ti, a->tj, a->n) < std::tie(b->ti, b->tj, b->n); });
	lines.erase(std::unique(lines.begin(), lines.end(), [](const auto &a, const auto &b) { return a->ti == b->ti && a->tj == b->tj && a->n == b->n; }), lines.end());
	// The heights only of those it does meet.
	lines.erase(std::remove_if(lines.begin(), lines.end(), [&](const auto &r) {
		std::vector<RailCross> met;
		cross_lines({ r }, x, z, s, met);
		return met.empty();
	}), lines.end());
	Land::share(lines.size(), [&](size_t k) { lines[k] = rail_line(lines[k]->ti, lines[k]->tj, lines[k]->n); });
	cross_lines(lines, x, z, s, out);
}

// The same for lines that are known. Of a course alone it is not known where it is high or underground.
static void cross_lines(const std::vector<std::shared_ptr<const RailLine>> &lines, const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, std::vector<RailCross> &out) {
	for (const auto &r : lines) {
		const size_t m = r->x.size();
		const bool high = !r->y.empty();
		for (size_t i = 0; i + 1 < x.size(); i++) {
			const double px = x[i], pz = z[i], dx = x[i + 1] - px, dz = z[i + 1] - pz;
			for (size_t k = 0; k + 1 < m;) {
				// Points are STEP metres apart, so whatever is far away is far away for a while.
				const double far = std::max(std::fabs(r->x[k] - px), std::fabs(r->z[k] - pz)) - 40.0;
				if (far > 0.0) {
					k += (size_t)(far / (RailLine::STEP + 0.4)) + 1;
					continue;
				}
				const double ex = r->x[k + 1] - r->x[k], ez = r->z[k + 1] - r->z[k], den = dx * ez - dz * ex;
				if (std::fabs(den) > 1e-9 && !(high && r->tunnel[k])) {
					const double u = ((r->x[k] - px) * ez - (r->z[k] - pz) * ex) / den, v = ((r->x[k] - px) * dz - (r->z[k] - pz) * dx) / den;
					if (u >= 0.0 && u < 1.0 && v >= 0.0 && v < 1.0) {
						const double l = std::hypot(ex, ez);
						RailCross c;
						c.at = lerp(s[i], s[i + 1], u);
						c.x = px + dx * u;
						c.z = pz + dz * u;
						c.rail_s = lerp(r->s[k], r->s[k + 1], v);
						c.tx = ex / l;
						c.tz = ez / l;
						if (high) {
							c.y = lerp((double)r->y[k], (double)r->y[k + 1], v);
							c.grade = (r->y[k + 1] - r->y[k]) / l;
							c.high = r->bridge[k] || r->bridge[k + 1];
						}
						c.ti = r->ti;
						c.tj = r->tj;
						c.n = r->n;
						for (const RailLine::Call &q : r->calls) {
							c.gate = c.gate || (q.at.station && std::fabs(c.rail_s - q.s - q.at.gate) < 60.0);
						}
						out.push_back(c);
					}
				}
				k++;
			}
		}
	}
	std::sort(out.begin(), out.end(), [](const RailCross &a, const RailCross &b) { return a.at < b.at; });
}

// How badly a road that was laid out as if there were no railways meets one, so that it had better go another way: it
// runs along the line, crosses it at a poor angle or twice in a row, or crosses the tracks of a station. 0: not at all.
// All other roads stay where they are, and so do the towns they lead to.
double WorldGen::rail_clash(const Road &r) const {
	const size_t n = r.x.size();
	std::vector<double> s(n, 0.0);
	double minx = 1e18, minz = 1e18, maxx = -1e18, maxz = -1e18;
	for (size_t i = 0; i < n; i++) {
		s[i] = i > 0 ? s[i - 1] + std::hypot(r.x[i] - r.x[i - 1], r.z[i] - r.z[i - 1]) : 0.0;
		minx = std::min(minx, r.x[i]);
		maxx = std::max(maxx, r.x[i]);
		minz = std::min(minz, r.z[i]);
		maxz = std::max(maxz, r.z[i]);
	}
	auto clash = [&](const std::vector<std::shared_ptr<const RailLine>> &lines) {
		double bad = 0.0;
		for (const auto &line : lines) {
			std::vector<RailCross> crosses;
			cross_lines({ line }, r.x, r.z, s, crosses);
			bool gate = false, own = false;
			auto mine = [&](const RailLine::Call &c) { return c.at.station && c.at.ri == r.ci && c.at.rj == r.cj && c.at.dir == r.dir; };
			for (const RailLine::Call &c : line->calls) {
				own = own || (mine(c) && c.s + c.at.gate > 0.0 && c.s + c.at.gate < line->s.back()); // or its gate is on the next length
			}
			for (size_t q = 0; q < crosses.size(); q++) {
				const RailCross &c = crosses[q];
				size_t i = 0;
				while (i + 2 < n && s[i + 1] < c.at) {
					i++;
				}
				const double dx = r.x[i + 1] - r.x[i], dz = r.z[i + 1] - r.z[i];
				bad += 10.0 * std::max(0.5 - std::fabs(dx * c.tz - dz * c.tx) / (std::hypot(dx, dz) + 1e-9), 0.0) + (q > 0 && c.at - crosses[q - 1].at < 90.0 ? 3.0 : 0.0);
				for (const RailLine::Call &call : line->calls) {
					const double off = c.rail_s - call.s;
					if (mine(call) && std::fabs(off - call.at.gate) <= 50.0) {
						gate = true;
					} else if (call.at.station && std::fabs(off) < (mine(call) ? 1500.0 : 200.0)) {
						bad += std::fabs(off) < 200.0 ? 10.0 : 2.0;
					}
				}
			}
			bad += own && !gate ? 20.0 : 0.0; // it is the road to the station
			// How much of it runs close beside the line, beyond what crossing it takes.
			double beside = 0.0;
			for (size_t i = 0; i + 1 < n; i++) {
				for (size_t k = 0; k < line->x.size();) {
					const double far = std::hypot(line->x[k] - r.x[i], line->z[k] - r.z[i]) - 30.0;
					if (far <= 0.0 && (line->y.empty() || !line->tunnel[k])) {
						beside += s[i + 1] - s[i];
						break;
					}
					k += far > 0.0 ? (size_t)(far / (RailLine::STEP + 0.4)) + 1 : 1;
				}
			}
			bad += std::max(beside - 60.0 - 120.0 * (double)crosses.size(), 0.0) / 60.0;
		}
		return bad;
	};
	std::vector<std::shared_ptr<const RailLine>> lines;
	rails_near(minx - 30.0, minz - 30.0, maxx + 30.0, maxz + 30.0, lines, true);
	if (lines.empty() || clash(lines) <= 0.0) {
		return 0.0;
	}
	// Above a tunnel nothing is in its way. Where the tunnels are takes longer to find out.
	for (auto &line : lines) {
		line = rail_line(line->ti, line->tj, line->n);
	}
	return clash(lines);
}

static const double RAIL_CLEAR = 7.4; // from the top of the rails to a road over them
static const double RAIL_UNDER = 6.6; // and down to a road under them: the bridge and room for a lorry

// How far along a road the tracks reach from where the two middles cross.
static double cross_reach(const RailCross &c, const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, double track, double half_width) {
	size_t i = 0;
	while (i + 2 < s.size() && s[i + 1] < c.at) {
		i++;
	}
	const double dx = x[i + 1] - x[i], dz = z[i + 1] - z[i], l = std::hypot(dx, dz) + 1e-9;
	const double sine = std::max(std::fabs(dx * c.tz - dz * c.tx) / l, 0.3), cosine = std::sqrt(std::max(0.0, 1.0 - sine * sine));
	return (track + half_width * cosine) / sine;
}

// Lifts the heights of a motorway over every line it crosses and marks where it needs a bridge. Where it runs in a
// tunnel, or the line high above it, nothing changes. was: the heights before, which tell; the ramps are left to others.
void WorldGen::over_rails(std::vector<RailCross> &crosses, const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, double half_width, const std::vector<double> &ground, const std::vector<double> &was, std::vector<double> &y, std::vector<uint8_t> &over) {
	const double EASE = 80.0; // so far beyond the bridge that smoothing takes nothing off its middle
	for (size_t q = 0; q < crosses.size();) {
		RailCross &c = crosses[q];
		size_t at = 0;
		while (at + 2 < s.size() && s[at + 1] < c.at) {
			at++;
		}
		if (ground[at] - was[at] > 16.0) {
			crosses.erase(crosses.begin() + (long)q);
			continue;
		}
		c.kind = c.high && c.y - RAIL_UNDER > was[at] ? RailCross::UNDER : RailCross::OVER;
		if (c.kind == RailCross::OVER) {
			const double flat = cross_reach(c, x, z, s, 9.0, half_width);
			for (size_t i = 0; i < s.size(); i++) {
				const double d = std::fabs(s[i] - c.at);
				if (d <= flat + EASE) {
					y[i] = std::max(y[i], c.y + RAIL_CLEAR + 0.3);
				}
				over[i] = over[i] || d <= flat + 6.0;
			}
		}
		q++;
	}
}

void WorldGen::lift_over(const RailCross &c, const std::vector<double> &x, const std::vector<double> &z, const std::vector<double> &s, double half_width, double ramp, std::vector<double> &y, std::vector<uint8_t> &over) {
	const double flat = cross_reach(c, x, z, s, 9.0, half_width);
	double need = 0.0;
	for (size_t i = 0; i < s.size(); i++) {
		if (std::fabs(s[i] - c.at) <= flat + 6.0) {
			need = std::max(need, c.y + RAIL_CLEAR - y[i]);
			over[i] = 2; // 2: over a railway, whose cutting must stay open (see road_query)
		}
	}
	for (size_t i = 0; i < s.size(); i++) {
		y[i] += need * (1.0 - smoothstep(flat, flat + ramp, std::fabs(s[i] - c.at)));
	}
}

// Ordinary roads: level crossings where the road is small and meets the line at its own height, bridges elsewhere.
void WorldGen::cross_rails(Road &r, const std::vector<std::array<double, 2>> &keep) const {
	const size_t n = r.x.size();
	std::vector<double> s(n, 0.0), y(r.y.begin(), r.y.end());
	for (size_t i = 1; i < n; i++) {
		s[i] = s[i - 1] + std::hypot(r.x[i] - r.x[i - 1], r.z[i] - r.z[i - 1]);
	}
	find_crosses(r.x, r.z, s, r.crosses);
	if (r.crosses.empty()) {
		return;
	}
	const double length = s[n - 1];
	for (size_t q = 0; q < r.crosses.size();) {
		RailCross &c = r.crosses[q];
		size_t i = 0;
		while (i + 2 < n && s[i + 1] < c.at) {
			i++;
		}
		if (r.tunnel[i] || r.tunnel[i + 1]) {
			r.crosses.erase(r.crosses.begin() + (long)q); // far below it
			continue;
		}
		const double dx = r.x[i + 1] - r.x[i], dz = r.z[i + 1] - r.z[i], l = std::hypot(dx, dz) + 1e-9;
		const double sine = std::fabs(dx * c.tz - dz * c.tx) / l, own = lerp(y[i], y[i + 1], clamp01((c.at - s[i]) / l)), up = own - c.y;
		double room = std::min(c.at - r.a.radius, length - c.at - r.b.radius) - 12.0;
		for (const std::array<double, 2> &k : keep) {
			room = std::min(room, std::fabs(c.at - (k[0] + k[1]) * 0.5) - 34.0); // a bridge over a motorway stays as high as it is
		}
		room = std::max(room, 20.0);
		const bool beside = (q > 0 && c.at - r.crosses[q - 1].at < 70.0) || (q + 1 < r.crosses.size() && r.crosses[q + 1].at - c.at < 70.0);
		bool level = !c.high && sine > 0.62 && std::fabs(up) < 4.5 && !beside && !r.bridge[i] && !r.bridge[i + 1] && (r.cls != 0 || c.gate);
		if (!level && !c.high && up > -5.0 && room < 90.0 && sine > 0.5) {
			level = true; // no room for ramps before the next junction
		}
		const double climb = r.cls == 0 ? 0.045 : (r.cls == 1 ? 0.06 : 0.075);
		if (level) {
			c.kind = RailCross::LEVEL;
			const double flat = cross_reach(c, r.x, r.z, s, 6.0, r.half_width), ramp = std::min(std::clamp(std::fabs(up) * 1.5 / climb, 45.0, 170.0), std::max(room - flat, 25.0));
			for (size_t k = 0; k < n; k++) {
				const double d = std::fabs(s[k] - c.at);
				if (d > flat + ramp) {
					continue;
				}
				const size_t k0 = k > 0 ? k - 1 : 0, k1 = std::min(k + 1, n - 1);
				const double tx = r.x[k1] - r.x[k0], tz = r.z[k1] - r.z[k0], tl = std::hypot(tx, tz) + 1e-9;
				const double plane = c.y - 0.01 + c.grade * ((r.x[k] - c.x) * c.tx + (r.z[k] - c.z) * c.tz);
				const double t = smoothstep(flat, flat + ramp, d);
				y[k] = lerp(plane, y[k], t);
				r.bank[k] = (float)lerp(c.grade * (-tz * c.tx + tx * c.tz) / tl, (double)r.bank[k], t);
			}
		} else if (c.high || up < -2.8) {
			c.kind = RailCross::UNDER;
			const double flat = cross_reach(c, r.x, r.z, s, 7.5, r.half_width);
			double dig = 0.0;
			for (size_t k = 0; k < n; k++) {
				if (std::fabs(s[k] - c.at) <= flat + 6.0) {
					dig = std::max(dig, y[k] - (c.y - RAIL_UNDER));
				}
			}
			const double ramp = std::min(std::clamp(dig * 1.5 / climb, 50.0, 260.0), room);
			for (size_t k = 0; k < n; k++) {
				y[k] -= dig * (1.0 - smoothstep(flat, flat + ramp, std::fabs(s[k] - c.at)));
			}
		} else {
			c.kind = RailCross::OVER;
			const double ramp = std::min(std::clamp((RAIL_CLEAR - up) * 1.5 / climb, 60.0, 270.0), room);
			lift_over(c, r.x, r.z, s, r.half_width, ramp, y, r.bridge);
		}
		q++;
	}
	for (size_t i = 0; i < n; i++) {
		r.y[i] = (float)y[i];
	}
}

// ---------------------------------------------------------------------------
// The ground of a station
// ---------------------------------------------------------------------------

// Measured from the middle of the platforms: along the line away from the road that leads there, and across it
// towards the settlement. The same numbers are in game/world/rail/stations.gd.
static const double PLATFORM_EDGE = 3.65, PLATFORM_BACK = 8.15, HOUSE_D = 24.0, HOUSE_W = 56.0, YARD_END = 52.0;

// The station of the settlement in a cell, if it has one.
bool WorldGen::station_of(int64_t ci, int64_t cj, RailStop &out) const {
	const NodeInfo p = place_at(ci, cj);
	int64_t u = 0, v = 0;
	int n = 0;
	if (!p.exists || p.type < 1 || p.type > 3 || !rail_claim(p, u, v, n)) {
		return false;
	}
	if (n == 0) {
		int64_t t[2][3];
		rail_sides(u, v, t);
		if (!rail_parts(t[0][0], t[0][1], (int)t[0][2]) && !rail_parts(t[1][0], t[1][1], (int)t[1][2])) {
			return false;
		}
		out = rail_stop(u, v);
	} else {
		if (!rail_parts(u, v, n - 1)) {
			return false;
		}
		const std::shared_ptr<const RailWay> r = rail_way(u, v, n - 1);
		if (r->stops.size() < 3) {
			return false;
		}
		out = r->stops[1];
	}
	return out.station && out.ci == ci && out.cj == cj;
}

// Levels the ground for the station beside a road that crosses the line there.
void WorldGen::lay_station(Road &r) const {
	for (const RailCross &c : r.crosses) {
		if (!c.gate) {
			continue;
		}
		std::shared_ptr<const RailLine> line = rail_line(c.ti, c.tj, c.n);
		for (const RailLine::Call &q : line->calls) {
			const RailStop &p = q.at;
			if (!p.station || std::fabs(c.rail_s - q.s - p.gate) > 60.0 || p.ri != r.ci || p.rj != r.cj || p.dir != (r.dir & 3)) {
				continue;
			}
			Site &s = r.station;
			const double away = p.gate > 0.0 ? -1.0 : 1.0; // along the line, away from the road
			s.kind = 20;
			s.vx = p.tx * away;
			s.vz = p.tz * away;
			s.ux = -p.tz * p.side;
			s.uz = p.tx * p.side;
			const double u0 = 7.0, v0 = -GATE + r.half_width + 9.0, v1 = 84.0;
			s.half_u = (YARD_END + 1.0 - u0) * 0.5;
			s.half_v = (v1 - v0) * 0.5;
			s.x = p.x + s.ux * (u0 + YARD_END + 1.0) * 0.5 + s.vx * (v0 + v1) * 0.5;
			s.z = p.z + s.uz * (u0 + YARD_END + 1.0) * 0.5 + s.vz * (v0 + v1) * 0.5;
			s.gate_u = 42.0 - (u0 + YARD_END + 1.0) * 0.5;
			s.road_v = -s.half_v - 9.0;
			s.y = p.y - 0.25;
			s.road_y = p.y - 0.1;
			s.salt = hash_combine(seed, (uint64_t)p.ci, (uint64_t)p.cj, 1510);
			return;
		}
	}
}

// The taxi rank of a station: at the kerb before its building, on the side towards the road. It is reached the same way.
Dictionary WorldGen::station_rank(const Dictionary &station) const {
	Dictionary d;
	const double yaw = station["yaw"], ux = std::sin(yaw), uz = std::cos(yaw), out = 31.3 - (PLATFORM_BACK + HOUSE_D * 0.5), aside = 17.0 * (double)(int64_t)station["gate"];
	for (const char *same : { "yaw", "district", "road", "along", "side", "node" }) {
		d[same] = station[same];
	}
	d["x"] = (double)station["x"] + ux * out + uz * aside;
	d["z"] = (double)station["z"] + uz * out - ux * aside;
	d["y"] = (double)station["rail_y"] - 0.12; // on the pavement of the yard, see kit_rail.cpp
	d["w"] = 18.0;
	d["d"] = 2.2;
	d["use"] = (int64_t)town::TAXI_RANK;
	d["kind"] = (int64_t)town::TAXI_RANK;
	d["seed"] = (int64_t)station["seed"] ^ 1;
	Vector3i id = station["id"];
	id.z += 1;
	d["id"] = id;
	return d;
}

// The station as one of the places where something happens: it belongs to the settlement's own cell.
Dictionary WorldGen::station_dict(int64_t ci, int64_t cj, const Cell &cell) const {
	Dictionary d;
	RailStop p;
	if (!station_of(ci, cj, p)) {
		return d;
	}
	const double away = p.gate > 0.0 ? -1.0 : 1.0;
	const double vx = p.tx * away, vz = p.tz * away, ux = -p.tz * p.side, uz = p.tx * p.side;
	const double yaw = std::atan2(ux, uz), off = PLATFORM_BACK + HOUSE_D * 0.5;
	d["x"] = p.x + ux * off;
	d["z"] = p.z + uz * off;
	d["y"] = p.y - 0.2;
	d["yaw"] = yaw;
	d["w"] = HOUSE_W;
	d["d"] = HOUSE_D;
	d["use"] = (int64_t)town::STATION;
	d["kind"] = (int64_t)town::STATION;
	d["seed"] = (int64_t)(hash_combine(seed, (uint64_t)ci, (uint64_t)cj, 1511) >> 2);
	d["district"] = (int64_t)town::OPEN;
	d["id"] = Vector3i((int32_t)ci, (int32_t)cj, 8000);
	// Where the road to it crosses the line, and how far along that road it is.
	const std::shared_ptr<const Eased> eased = eased_road(p.ri, p.rj, p.dir);
	const std::shared_ptr<const Road> &raw = eased->road;
	const bool starts = p.ri == ci && p.rj == cj;
	double at = 0.0, from = 0.0, to = raw ? raw->length : 0.0;
	if (raw) {
		std::vector<double> s(raw->x.size(), 0.0);
		for (size_t i = 1; i < s.size(); i++) {
			s[i] = s[i - 1] + std::hypot(raw->x[i] - raw->x[i - 1], raw->z[i] - raw->z[i - 1]);
		}
		const double gx = p.x + p.tx * p.gate, gz = p.z + p.tz * p.gate;
		double best = 1e18;
		for (size_t i = 0; i < s.size(); i++) {
			const double g = std::hypot(raw->x[i] - gx, raw->z[i] - gz);
			if (g < best) {
				best = g;
				at = s[i];
			}
		}
	}
	const bool second = !starts && has_hamlet(p.ri, p.rj, p.dir);
	std::shared_ptr<const Settlements> there = starts ? cell.places : settlements(p.ri, p.rj);
	const Settlement *other = (*there)[second ? (size_t)p.dir + 1 : 0].get();
	for (size_t k = 0; other && k < other->ways.size(); k++) {
		const Settlement::Way &o = other->ways[k];
		if (o.ci == p.ri && o.cj == p.rj && o.dir == p.dir && o.starts) {
			from = o.at + (other->plan.pieces[k].empty() ? 0.0 : other->plan.pieces[k].back().s1);
		}
	}
	from = eased->ease.along(from);
	d["road"] = Vector3i((int32_t)p.ri, (int32_t)p.rj, second ? p.dir + 4 : p.dir);
	d["along"] = std::clamp(at - from + (starts ? -42.0 : 42.0), 0.0, std::max(to - from, 0.0));
	// Right of the way the road is drawn, or left. The road leaves the town at its start, across the line.
	const double rx = starts ? -ux : ux, rz = starts ? -uz : uz;
	d["side"] = vx * -rz + vz * rx > 0.0 ? 1 : -1;
	d["node"] = Vector3i((int32_t)ci, (int32_t)cj, 0);
	Array platforms;
	for (int k = 0; k < 2; k++) {
		const double w = (PLATFORM_EDGE + PLATFORM_BACK) * (k ? -0.5 : 0.5);
		Dictionary q;
		q["x"] = p.x + ux * w;
		q["z"] = p.z + uz * w;
		q["y"] = p.y + 0.76;
		q["yaw"] = k ? yaw + 3.14159265358979 : yaw;
		q["w"] = 150.0;
		q["d"] = PLATFORM_BACK - PLATFORM_EDGE;
		platforms.push_back(q);
	}
	d["platforms"] = platforms;
	// For the building kit (see build_platforms in kit_rail.cpp).
	d["rail_y"] = p.y;
	d["gate"] = -vx * uz + vz * ux > 0.0 ? 1 : -1;
	d["big"] = p.type >= 2;
	return d;
}

// The pieces of railway in a cell's own square, ready for the same indexes as roads.
void WorldGen::cut_rails(int64_t ci, int64_t cj, Cell &out) const {
	const double x0 = ci * CELL, z0 = cj * CELL;
	std::vector<std::shared_ptr<const RailLine>> lines;
	rails_near(x0, z0, x0 + CELL, z0 + CELL, lines);
	for (const auto &line : lines) {
		const size_t m = line->x.size();
		auto inside = [&](size_t i) {
			const double x = (line->x[i] + line->x[i + 1]) * 0.5, z = (line->z[i] + line->z[i + 1]) * 0.5;
			return x >= x0 && x < x0 + CELL && z >= z0 && z < z0 + CELL;
		};
		for (size_t i = 0; i + 1 < m; i++) {
			if (!inside(i)) {
				continue;
			}
			size_t j = i + 1;
			while (j + 1 < m && inside(j)) {
				j++;
			}
			auto r = std::make_unique<Road>();
			r->ci = ci;
			r->cj = cj;
			r->dir = (int)out.rails.size();
			r->kind = RAIL;
			r->half_width = RailLine::HALF;
			r->line = line;
			r->line_at = i;
			for (size_t k = i; k <= j; k++) {
				r->x.push_back(line->x[k]);
				r->z.push_back(line->z[k]);
				r->y.push_back((float)(line->y[k] - RailLine::BED));
				r->bridge.push_back(line->bridge[k]);
				r->tunnel.push_back(line->tunnel[k]);
				r->inside.push_back(line->inside[k]);
			}
			r->length = line->s[j] - line->s[i];
			const size_t n = r->x.size();
			r->bank.assign(n, 0.0f);
			r->drop_l.assign(n, 0.0f);
			r->drop_r.assign(n, 0.0f);
			r->built.assign(n, 0);
			r->extra.assign(n, 0.0f);
			out.rails.push_back(std::move(r));
			i = j - 1;
		}
	}
}

// ---------------------------------------------------------------------------
// For the game
// ---------------------------------------------------------------------------

static Dictionary stop_dict(const RailStop &s) {
	Dictionary d;
	d["x"] = s.x;
	d["z"] = s.z;
	d["y"] = s.y;
	d["tx"] = s.tx;
	d["tz"] = s.tz;
	d["station"] = s.station;
	d["cell"] = Vector2i((int32_t)s.ci, (int32_t)s.cj);
	d["type"] = s.type;
	d["road"] = Vector3i((int32_t)s.ri, (int32_t)s.rj, s.dir);
	d["gate"] = s.gate;
	d["side"] = s.side;
	return d;
}

// The pieces of line in a cell, as get_cell gives them. Each lies in one cell only, and the next
// begins with the point it ends with.
Array WorldGen::rail_dicts(const Cell &cell) {
	Array out;
	for (const auto &r : cell.rails) {
		Dictionary d;
		const int64_t m = (int64_t)r->x.size();
		PackedFloat64Array points;
		PackedByteArray bridge, tunnel;
		points.resize(m * 2);
		bridge.resize(m);
		tunnel.resize(m);
		for (int64_t i = 0; i < m; i++) {
			points.set(i * 2, r->x[(size_t)i]);
			points.set(i * 2 + 1, r->z[(size_t)i]);
			bridge.set(i, r->bridge[(size_t)i]);
			tunnel.set(i, r->tunnel[(size_t)i]);
		}
		d["key"] = Vector3i((int32_t)r->line->ti, (int32_t)r->line->tj, r->line->n);
		d["first"] = (int64_t)r->line_at;
		d["points"] = points;
		d["bridge"] = bridge;
		d["tunnel"] = tunnel;
		d["half_width"] = 3.4;
		out.push_back(d);
	}
	return out;
}

// The level crossings on a cell's roads, for the map. yaw is the way the rails run.
Array WorldGen::level_dicts(const Cell &cell) {
	Array out;
	for (const auto &r : cell.roads) {
		for (const RailCross &c : r->crosses) {
			if (c.kind == RailCross::LEVEL) {
				Dictionary d;
				d["x"] = c.x;
				d["z"] = c.z;
				d["yaw"] = std::atan2(c.tx, c.tz);
				out.push_back(d);
			}
		}
	}
	return out;
}

Array WorldGen::cross_dicts(const Road &r) {
	Array out;
	for (const RailCross &c : r.crosses) {
		Dictionary d;
		d["kind"] = c.kind;
		d["at"] = c.at;
		d["x"] = c.x;
		d["z"] = c.z;
		d["y"] = c.y;
		d["rail"] = Vector3i((int32_t)c.ti, (int32_t)c.tj, c.n);
		d["rail_s"] = c.rail_s;
		d["tx"] = c.tx;
		d["tz"] = c.tz;
		d["gate"] = c.gate;
		out.push_back(d);
	}
	return out;
}

// A whole length of line, from stop to stop: what trains and their timetable need.
Dictionary WorldGen::get_rail(int64_t ti, int64_t tj, int64_t n) const {
	Dictionary d;
	std::shared_ptr<const RailLine> r = rail_line(ti, tj, (int)n);
	d["exists"] = r != nullptr;
	if (!r) {
		return d;
	}
	const int64_t m = (int64_t)r->x.size();
	PackedFloat64Array points;
	PackedFloat32Array y, s, inside;
	PackedByteArray bridge, tunnel;
	points.resize(m * 2);
	y.resize(m);
	s.resize(m);
	inside.resize(m);
	bridge.resize(m);
	tunnel.resize(m);
	for (int64_t i = 0; i < m; i++) {
		points.set(i * 2, r->x[(size_t)i]);
		points.set(i * 2 + 1, r->z[(size_t)i]);
		y.set(i, r->y[(size_t)i]);
		s.set(i, (float)r->s[(size_t)i]);
		inside.set(i, r->inside[(size_t)i]);
		bridge.set(i, r->bridge[(size_t)i]);
		tunnel.set(i, r->tunnel[(size_t)i]);
	}
	Array calls;
	for (const RailLine::Call &c : r->calls) {
		Dictionary q = stop_dict(c.at);
		q["s"] = c.s;
		calls.push_back(q);
	}
	d["key"] = Vector3i((int32_t)ti, (int32_t)tj, (int32_t)n);
	d["points"] = points;
	d["y"] = y;
	d["s"] = s;
	d["inside"] = inside;
	d["bridge"] = bridge;
	d["tunnel"] = tunnel;
	d["calls"] = calls;
	d["from"] = r->from;
	d["to"] = r->to;
	d["a"] = Vector2i((int32_t)r->au, (int32_t)r->av);
	d["b"] = Vector2i((int32_t)r->bu, (int32_t)r->bv);
	// The lengths that go on from its two ends, each meeting it with the same end of its own (see make_rail_path).
	int64_t t[2][3];
	for (int e = 0; e < 2; e++) {
		rail_sides(e ? r->bu : r->au, e ? r->bv : r->av, t);
		const int64_t *o = t[0][0] == ti && t[0][1] == tj ? t[1] : t[0];
		d[e ? "next_b" : "next_a"] = Vector3i((int32_t)o[0], (int32_t)o[1], (int32_t)o[2]);
	}
	d["ends_a"] = r->ends_a;
	d["ends_b"] = r->ends_b;
	return d;
}

// The same length for trains, going on a little way into the next at both ends, so that a train may stand across
// a seam. Every length has its a end on an upright side of its square and its b end on a level one, so the next
// one always meets it with the same end: a to a and b to b.
Ref<RailPath> WorldGen::make_rail_path(int64_t ti, int64_t tj, int64_t n) const {
	Ref<RailPath> out;
	std::shared_ptr<const RailLine> r = rail_line(ti, tj, (int)n);
	if (!r) {
		return out;
	}
	out.instantiate();
	RailPath &p = **out;
	p.from = r->from;
	p.to = r->to;
	p.ends_a = r->ends_a;
	p.ends_b = r->ends_b;
	const double MORE = 420.0;
	auto beyond = [&](int64_t u, int64_t v) {
		int64_t t[2][3];
		rail_sides(u, v, t);
		const int64_t *o = t[0][0] == ti && t[0][1] == tj ? t[1] : t[0];
		return rail_line(o[0], o[1], (int)o[2]);
	};
	auto add = [&](const RailLine &q, size_t i, double at) {
		p.x.push_back(q.x[i]);
		p.y.push_back(q.y[i]);
		p.z.push_back(q.z[i]);
		p.s.push_back(at);
	};
	if (!r->ends_a) {
		if (std::shared_ptr<const RailLine> q = beyond(r->au, r->av)) {
			size_t k = 0;
			while (k + 1 < q->s.size() && q->s[k] < MORE) {
				k++;
			}
			for (; k > 0; k--) {
				add(*q, k, r->from - (q->s[k] - q->from));
			}
		}
	}
	for (size_t i = 0; i < r->x.size(); i++) {
		add(*r, i, r->s[i]);
	}
	if (!r->ends_b) {
		if (std::shared_ptr<const RailLine> q = beyond(r->bu, r->bv)) {
			for (size_t k = q->s.size() - 1; k-- > 0 && q->s.back() - q->s[k] < MORE;) {
				add(*q, k, r->to + (q->to - q->s[k]));
			}
		}
	}
	return out;
}

// The keys of the lines that touch a box.
Array WorldGen::get_rails_near(double minx, double minz, double maxx, double maxz) const {
	std::vector<std::shared_ptr<const RailLine>> found;
	rails_near(minx, minz, maxx, maxz, found, true);
	Array out;
	for (const auto &r : found) {
		out.push_back(Vector3i((int32_t)r->ti, (int32_t)r->tj, r->n));
	}
	return out;
}

} // namespace godot
